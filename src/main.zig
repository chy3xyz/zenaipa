//! zenaipa — a production-grade admin framework built on zmodu + zent.
//!
//! Single binary serves the JSON admin API; the Solid SPA in `web/`
//! talks to it over `/api/v1`. Run:
//!   zig build run                          # sqlite (zenaipa.db)
//!   ZENAIPA_DB_DRIVER=postgres ZENAIPA_PG_CONNINFO='host=... dbname=zenaipa user=postgres password=...' zig build run
//!   zig build admin -- --email you@example.com   # create the first admin
//!
//! Feature surface:
//!   auth (register/login/logout/reset/verify/me/profile/password), user CRUD,
//!   durable background tasks + dispatcher, email (SMTP + console), cache,
//!   file uploads, notifications, cron housekeeping, access logs, security
//!   headers, health/ready probes, runtime diagnostics.

const std = @import("std");
const builtin = @import("builtin");
const zmodu = @import("zmodu");
const zent = @import("zent");
const build_info = @import("build_info");
const config_mod = @import("config.zig");
const db_mod = @import("db.zig");
const schema = @import("schema.zig");
const access_log_mod = @import("middleware/access_log.zig");
const sec_headers = @import("middleware/security_headers.zig");
const metrics_mod = @import("middleware/metrics.zig");
const mail = @import("services/mail.zig");
const cache_svc = @import("services/cache.zig");
const jobs = @import("jobs.zig");
const scheduled = @import("scheduled.zig");
const user = @import("modules/user/root.zig");
const auth = @import("modules/auth/root.zig");
const task = @import("modules/task/root.zig");
const file = @import("modules/file/root.zig");
const notify = @import("modules/notify/root.zig");
const system = @import("modules/system/root.zig");
const tenant = @import("modules/tenant/root.zig");
const audit = @import("modules/audit/root.zig");
const mail_template = @import("modules/mail_template/root.zig");
const ai = @import("modules/ai/root.zig");

/// Panic stderr includes the in-flight METHOD /path.
pub const panic = zmodu.panicHook;

/// Set by SIGINT/SIGTERM so the main thread can stop the server gracefully.
const ShutdownFlag = struct {
    var requested = std.atomic.Value(bool).init(false);
};

fn onShutdownSignal(_: std.posix.SIG) callconv(.c) void {
    ShutdownFlag.requested.store(true, .release);
}

/// Shared state for scheduled housekeeping jobs (single background thread —
/// zent's SQLite driver is a single connection).
const CleanupCtx = struct {
    io: std.Io,
    user_store: *user.persistence.UserStore,
    notify_store: *notify.persistence.NotificationStore,
    audit_store: *audit.persistence.AuditStore,
    password_token_max_age: i64,
    verification_token_max_age: i64,
    notification_max_age: i64,
    audit_retention_seconds: i64,
};

fn jobTokensCleanup(ctx: ?*anyopaque) void {
    const c: *CleanupCtx = @ptrCast(@alignCast(ctx orelse return));
    const now = zmodu.time.wallClockSeconds(c.io);
    _ = c.user_store.purgeExpiredPasswordTokens(now, c.password_token_max_age) catch |err| {
        std.log.err("[cleanup] tokens.cleanup 清理过期密码重置令牌失败: {s}", .{@errorName(err)});
    };
    _ = c.user_store.purgeExpiredEmailVerifications(now, c.verification_token_max_age) catch |err| {
        std.log.err("[cleanup] tokens.cleanup 清理过期邮箱验证令牌失败: {s}", .{@errorName(err)});
    };
}

fn jobNotifyPrune(ctx: ?*anyopaque) void {
    const c: *CleanupCtx = @ptrCast(@alignCast(ctx orelse return));
    const now = zmodu.time.wallClockSeconds(c.io);
    _ = c.notify_store.purgeOlderThan(now, c.notification_max_age) catch |err| {
        std.log.err("[cleanup] notify.prune 清理过期通知失败: {s}", .{@errorName(err)});
    };
}

fn jobAuditPrune(ctx: ?*anyopaque) void {
    const c: *CleanupCtx = @ptrCast(@alignCast(ctx orelse return));
    const now = zmodu.time.wallClockSeconds(c.io);
    _ = c.audit_store.purgeOlderThan(now, c.audit_retention_seconds) catch |err| {
        std.log.err("[cleanup] audit.prune 清理过期审计日志失败: {s}", .{@errorName(err)});
    };
}

pub fn main(init: std.process.Init) !void {
    // Debug keeps the leak-checking GPA so the e2e shutdown gate still sees
    // leaked allocations. Release uses the SMP allocator under concurrent fibers.
    const allocator = if (builtin.mode == .debug) init.gpa else std.heap.smp_allocator;
    const io = init.io;

    const cfg = config_mod.Config.fromEnv(init.environ_map);
    // 生产形态(postgres / ZENAIPA_ENV=production)启动预检 fail-closed:
    // 默认 JWT 密钥 = 完全认证绕过;默认 CORS "*" 暴露全接口。拒绝启动而非降级。
    if (cfg.isProdLike()) {
        var env_ctx = zmodu.Preflight.EnvCheck.fromMap(init.environ_map, &.{"ZENAIPA_JWT_SECRET"});
        var secret_ctx = zmodu.Preflight.SecretCheck{ .secret = cfg.jwt_secret, .min_len = 16 };
        var report = zmodu.Preflight.run(allocator, &.{
            zmodu.Preflight.envCheck(&env_ctx),
            zmodu.Preflight.secretCheck(&secret_ctx),
        });
        defer report.deinit();
        report.log();
        if (!report.ok() or !cfg.jwt_secret_explicit) {
            std.log.err("ZENAIPA_JWT_SECRET must be set explicitly (>=16 chars, non-placeholder) in production. Refusing to start.", .{});
            return error.PreflightFailed;
        }
        if (std.mem.eql(u8, cfg.cors_origins, "*")) {
            std.log.err("ZENAIPA_CORS_ORIGINS=* is not allowed in production. Set an explicit origin allow-list.", .{});
            return error.PreflightFailed;
        }
    }
    std.log.info("zenaipa starting (db={s}, port={d}, env={s})", .{ cfg.db_driver, cfg.http_port, cfg.env });

    // zent 库级诊断(扫描/迁移/连接池的内部 err/warn)接入 std.log,不再静默。
    zent.runtime.log.setSink(struct {
        fn sink(level: zent.runtime.log.Level, message: []const u8) void {
            switch (level) {
                .err => std.log.err("[zent] {s}", .{message}),
                .warn => std.log.warn("[zent] {s}", .{message}),
                .info => std.log.info("[zent] {s}", .{message}),
                .debug => std.log.debug("[zent] {s}", .{message}),
            }
        }
    }.sink);

    // ── Data store: zent driver + schema-as-code migration ──
    const kind: db_mod.DriverKind = if (std.mem.eql(u8, cfg.db_driver, "postgres")) .postgres else .sqlite;
    const dsn = if (kind == .postgres) cfg.pg_conninfo else cfg.sqlite_path;
    var store_env = try db_mod.StoreEnv(schema.infos, .{
        tenant.persistence.infos,
        user.persistence.infos,
        task.persistence.infos,
        file.persistence.infos,
        notify.persistence.infos,
        audit.persistence.infos,
        mail_template.persistence.infos,
        ai.persistence.provider_infos,
        ai.persistence.session_infos,
        ai.persistence.message_infos,
        ai.persistence.approval_infos,
        ai.persistence.run_infos,
    }).open(allocator, kind, dsn);
    defer store_env.deinit();
    std.log.info("[zent] migrated schema via {s} ({s})", .{ @tagName(kind), dsn });

    // ── Domain services ──
    var store = user.persistence.UserStore.init(allocator, store_env.client);
    var sec = zmodu.security.AppSecurity.init(allocator, io, .{
        .jwt_secret = cfg.jwt_secret,
        .token_expiry_seconds = cfg.token_expiry_seconds,
    });
    var mailer = mail.Mailer.init(
        allocator,
        io,
        cfg.smtp_host,
        cfg.smtp_port,
        cfg.smtp_username,
        cfg.smtp_password,
        cfg.smtp_from,
        cfg.smtp_starttls,
        cfg.mail_console,
    );
    defer mailer.deinit();
    var cache = cache_svc.CacheService.init(allocator, io, cfg.cache_max_entries, cfg.cache_ttl_seconds);
    defer cache.deinit();

    var user_svc = user.service.UserService.init(
        &store,
        &sec,
        io,
        cfg.password_token_expiration_seconds,
        cfg.verification_token_expiration_seconds,
    );
    var task_store = task.persistence.TaskStore.init(allocator, store_env.client);
    var task_svc = task.service.TaskService.init(&task_store, io, cfg.task_max_attempts);
    var notify_store = notify.persistence.NotificationStore.init(allocator, store_env.client);
    var notify_svc = notify.service.NotificationService.init(allocator, io, &notify_store);
    var file_store = file.persistence.FileStore.init(allocator, store_env.client);
    var file_svc = file.service.FileService.init(allocator, io, &file_store, cfg.upload_dir, cfg.upload_max_bytes);
    try file_svc.ensureDir();
    var tenant_store = tenant.persistence.TenantStore.init(allocator, store_env.client);
    var tenant_svc = tenant.service.TenantService.init(allocator, io, &tenant_store);
    const default_tenant_id = try tenant_svc.ensureDefault();
    std.log.info("[tenant] default tenant ready (id={d})", .{default_tenant_id});

    var audit_store = audit.persistence.AuditStore.init(allocator, store_env.client);
    var audit_svc = audit.service.AuditService.init(allocator, io, &audit_store);

    var template_store = mail_template.persistence.TemplateStore.init(allocator, store_env.client);
    var template_svc = mail_template.service.MailTemplateService.init(allocator, io, &template_store);

    var provider_store = ai.persistence.ProviderStore.init(allocator, store_env.client);
    var session_store = ai.persistence.SessionStore.init(allocator, store_env.client);
    var governance_store = ai.persistence.GovernanceStore.init(allocator, store_env.client);
    var provider_svc = ai.provider_service.ProviderService.init(allocator, io, &provider_store, cfg.ai_key_secret);
    defer provider_svc.deinit();
    var session_svc = ai.session_service.SessionService.init(&session_store);
    var governance_svc = ai.governance_service.GovernanceService.init(&governance_store);
    var ai_svc = try ai.service.AiService.init(allocator, io, &provider_svc, &session_svc, &governance_svc, .{
        .key_secret = cfg.ai_key_secret,
        .daily_run_limit = cfg.ai_daily_run_limit,
    }, .{
        .user_svc = &user_svc,
        .task_svc = &task_svc,
        .audit_svc = &audit_svc,
        .tenant_svc = &tenant_svc,
        .governance = &governance_svc,
        .notify_svc = &notify_svc,
    });
    defer ai_svc.deinit();

    // ── ZigModu module lifecycle (Application API: scan + validate + start/stop) ──
    var app = try zmodu.Application.init(io, allocator, "zenaipa", .{
        tenant.module,
        user.module,
        auth.module,
        task.module,
        file.module,
        notify.module,
        system.module,
        audit.module,
        mail_template.module,
        ai.module,
    }, .{});
    defer app.deinit();
    try app.start();
    defer app.stop();
    const module_count = app.modules.modules.count();

    // ── Background: task dispatcher + scheduled housekeeping ──
    var cleanup_ctx = CleanupCtx{
        .io = io,
        .user_store = &store,
        .notify_store = &notify_store,
        .audit_store = &audit_store,
        .password_token_max_age = cfg.password_token_expiration_seconds,
        .verification_token_max_age = cfg.verification_token_expiration_seconds,
        .notification_max_age = 30 * 24 * 3600,
        .audit_retention_seconds = cfg.audit_retention_days * 24 * 3600,
    };
    var scheduled_jobs = [_]scheduled.ScheduledJob{
        .{
            .name = "tokens.cleanup",
            .interval_seconds = 3600,
            .run = jobTokensCleanup,
            .ctx = &cleanup_ctx,
        },
        .{
            .name = "notify.prune",
            .interval_seconds = 24 * 3600,
            .run = jobNotifyPrune,
            .ctx = &cleanup_ctx,
        },
        .{
            .name = "audit.prune",
            .interval_seconds = 24 * 3600,
            .run = jobAuditPrune,
            .ctx = &cleanup_ctx,
        },
    };
    var scheduled_runner = scheduled.ScheduledRunner{ .jobs = &scheduled_jobs };

    const handler_registry = jobs.handlers(&mailer);
    var dispatcher = task.service.Dispatcher.init(
        allocator,
        io,
        &task_store,
        &handler_registry,
        cfg.task_retry_interval_seconds,
        300, // stale claim threshold (seconds)
    );
    dispatcher.scheduled = &scheduled_runner;
    try dispatcher.start();
    defer dispatcher.deinit();

    // ── HTTP API ──
    // per-IP 登录限流(而非全局单桶):每个客户端独立 20 token / 1 补。
    var login_registry = zmodu.RateLimiterRegistry.init(allocator, 20, 1);
    defer login_registry.deinit();

    var user_api = user.api.UserApi(@TypeOf(user_svc)).init(&user_svc, default_tenant_id, &audit_svc);
    var auth_api = auth.api.AuthApi(@TypeOf(user_svc)).init(&user_svc, cfg.app_host, &login_registry, &mailer, &task_svc, &notify_svc, &audit_svc, &template_svc, default_tenant_id);
    var task_api = task.api.TaskApi(@TypeOf(task_svc), @TypeOf(user_svc)).init(&task_svc, &user_svc, &audit_svc);
    var file_api = file.api.FileApi(@TypeOf(file_svc), @TypeOf(user_svc)).init(&file_svc, &user_svc, &audit_svc, default_tenant_id);
    var notify_api = notify.api.NotificationApi(@TypeOf(notify_svc)).init(&notify_svc);
    var tenant_api = tenant.api.TenantApi(@TypeOf(tenant_svc), @TypeOf(user_svc)).init(&tenant_svc, &user_svc, &audit_svc);
    var audit_api = audit.api.AuditApi(@TypeOf(audit_svc)).init(&audit_svc);
    var mail_template_api = mail_template.api.MailTemplateApi(@TypeOf(template_svc)).init(&template_svc);
    @import("middleware/auth.zig").bindUserService(&user_svc);
    var ai_api = ai.api.AiApi(@TypeOf(ai_svc), @TypeOf(user_svc)).init(&ai_svc, &user_svc);
    var system_api = system.api.SystemApi(@TypeOf(cache), @TypeOf(task_svc)).init(
        &cache,
        &task_svc,
        &user_svc,
        &file_svc,
        &notify_svc,
        &tenant_svc,
        io,
        zmodu.time.wallClockSeconds(io),
        @tagName(kind),
        cfg.smtp_host.len > 0,
        cfg.mail_console,
        module_count,
    );

    // Profile state must outlive the server: declare it first so `defer`
    // runs server.deinit before profile.deinit.
    var profile = zmodu.http.ProductionProfileState.init(allocator);
    defer profile.deinit(allocator);

    var server = zmodu.http.Server.initWithConfig(io, allocator, .{
        .port = cfg.http_port,
        .name = "zenaipa",
        .max_body_size = cfg.upload_max_bytes + 64 * 1024,
        // accept 背压:超限即时 503(防 accept 洪泛耗尽 fd/内存),请求带超时兜底。
        .max_connections = cfg.http_max_connections,
        .over_limit_response = .unavailable,
        .request_timeout_ms = cfg.http_request_timeout_ms,
    });
    defer server.deinit();

    const origins = try parseCorsOrigins(allocator, cfg.cors_origins);
    defer allocator.free(origins);

    // Connection caps and deadlines come from the production profile.
    // Custom metrics, DB readiness, multi-origin CORS and the access log stay
    // on the existing middleware; the profile copies would duplicate them.
    try zmodu.http.productionProfile(&server, .{
        .max_connections = cfg.http_max_connections,
        .over_limit_response = .unavailable,
        .request_timeout_ms = cfg.http_request_timeout_ms,
        .max_body_size = cfg.upload_max_bytes + 64 * 1024,
        .prometheus = false,
        .health = false,
        .tracing = false,
        .dashboard = false,
        .http = .{
            .security_basics = false,
            .access_log = false,
            .metrics = false,
        },
    }, &profile);

    var access_log = access_log_mod.AccessLog.init(allocator, 4096);
    defer access_log.deinit();
    var metrics = metrics_mod.Metrics.init(io);
    try server.addMiddleware(zmodu.http.tracingMiddleware());
    try server.addMiddleware(metrics.middleware());
    try server.addMiddleware(try sec_headers.securityHeaders());
    try server.addMiddleware(access_log.middleware());
    try server.addMiddleware(try zmodu.http.http_middleware.cors(.{ .allow_origins = origins }));

    var catalog_slot = zmodu.http.CatalogSlot{};
    defer catalog_slot.deinit();
    const role_table = zmodu.security.RolePermissionTable{ .rows = &.{} };
    try server.addMiddleware(try zmodu.http.jwtAuthFromCatalogWithPermissions(
        &sec.module,
        &catalog_slot,
        try zmodu.http.catalogLoaderFromTable(&role_table),
        .{ .skip_prefixes = &.{ "health", "api/v1/health", "metrics" } },
    ));
    try server.addMiddleware(try zmodu.http.permissionGateWith(&catalog_slot, .{ .mode = .rbac }));
    try server.addMiddleware(@import("middleware/auth.zig").tokenVersionGuard(&sec, &user_svc));

    var app_state: void = {};
    var router = zmodu.http.Router(void).init(io, allocator, &server, &app_state);
    defer router.deinit();
    comptime zmodu.http.assertNoDupes(.{
        @TypeOf(auth_api),
        @TypeOf(user_api),
        @TypeOf(task_api),
        @TypeOf(file_api),
        @TypeOf(notify_api),
        @TypeOf(tenant_api),
        @TypeOf(audit_api),
        @TypeOf(mail_template_api),
        @TypeOf(ai_api),
        @TypeOf(system_api),
    });
    var api = router.scope("");
    try api.mountAll(.{
        .{ .Mod = @TypeOf(auth_api), .state = &auth_api },
        .{ .Mod = @TypeOf(user_api), .state = &user_api },
        .{ .Mod = @TypeOf(task_api), .state = &task_api },
        .{ .Mod = @TypeOf(file_api), .state = &file_api },
        .{ .Mod = @TypeOf(notify_api), .state = &notify_api },
        .{ .Mod = @TypeOf(tenant_api), .state = &tenant_api },
        .{ .Mod = @TypeOf(audit_api), .state = &audit_api },
        .{ .Mod = @TypeOf(mail_template_api), .state = &mail_template_api },
        .{ .Mod = @TypeOf(ai_api), .state = &ai_api },
        .{ .Mod = @TypeOf(system_api), .state = &system_api },
    });
    catalog_slot.set(try router.finish());

    // Health: liveness at the server root (probe convention) and readiness
    // under the API prefix (checks the data store).
    const Ready = struct {
        var user_store_ref: *user.persistence.UserStore = undefined;
    };
    Ready.user_store_ref = &store;
    try server.addRoute(.{
        .method = .GET,
        .path = "health/live",
        .handler = struct {
            fn handle(ctx: *zmodu.http.Context) !void {
                try ctx.json(200, "{\"code\":0,\"msg\":\"ok\",\"data\":{\"status\":\"UP\"}}");
            }
        }.handle,
    });
    try server.addRoute(.{
        .method = .GET,
        .path = "api/v1/health/live",
        .handler = struct {
            fn handle(ctx: *zmodu.http.Context) !void {
                try ctx.json(200, "{\"code\":0,\"msg\":\"ok\",\"data\":{\"status\":\"UP\"}}");
            }
        }.handle,
    });
    try server.addRoute(.{
        .method = .GET,
        .path = "api/v1/health/ready",
        .handler = struct {
            fn handle(ctx: *zmodu.http.Context) !void {
                var probe = Ready.user_store_ref.listUsers(1, 1, null, null, null, false) catch {
                    try ctx.sendErrorResponse(503, 503, "数据库不可用");
                    return;
                };
                // 行由 store 的分配器产出,由所有者释放(而非 ctx.allocator)。
                Ready.user_store_ref.freeList(&probe);
                try ctx.json(200, "{\"code\":0,\"msg\":\"ok\",\"data\":{\"status\":\"READY\"}}");
            }
        }.handle,
    });
    // Prometheus metrics (public, like the health probes).
    const MetricsRoute = struct {
        var metrics_ref: *metrics_mod.Metrics = undefined;
        var allow_ips: []const u8 = "";
        var dispatcher_ref: *task.service.Dispatcher = undefined;
    };
    MetricsRoute.metrics_ref = &metrics;
    MetricsRoute.allow_ips = cfg.metrics_allow_ips;
    MetricsRoute.dispatcher_ref = &dispatcher;
    try server.addRoute(.{
        .method = .GET,
        .path = "metrics",
        .handler = struct {
            fn handle(ctx: *zmodu.http.Context) !void {
                // /metrics IP 白名单(空 = 允许全部;生产建议限制到监控网段)。
                if (MetricsRoute.allow_ips.len > 0) {
                    const ip = zmodu.http.RequestUtil.getRealIp(ctx);
                    var allowed = false;
                    var it = std.mem.splitScalar(u8, MetricsRoute.allow_ips, ',');
                    while (it.next()) |a| {
                        if (std.mem.eql(u8, std.mem.trim(u8, a, " \t"), ip)) {
                            allowed = true;
                            break;
                        }
                    }
                    if (!allowed) {
                        try ctx.sendErrorResponse(403, 403, "forbidden");
                        return;
                    }
                }
                const body = try MetricsRoute.metrics_ref.renderPrometheus(ctx.allocator, zmodu.time.wallClockSeconds(ctx.io orelse return error.InternalError));
                defer ctx.allocator.free(body);
                // Dispatcher 计数导出(此前仅内部自增,从未对外可见)。
                const full = try std.fmt.allocPrint(ctx.allocator, "{s}" ++
                    "# HELP zenaipa_task_processed_total Background tasks completed by the dispatcher.\n" ++
                    "# TYPE zenaipa_task_processed_total counter\n" ++
                    "zenaipa_task_processed_total {d}\n" ++
                    "# HELP zenaipa_task_failed_total Background tasks that ended failed.\n" ++
                    "# TYPE zenaipa_task_failed_total counter\n" ++
                    "zenaipa_task_failed_total {d}\n", .{
                    body,
                    MetricsRoute.dispatcher_ref.processed.load(.monotonic),
                    MetricsRoute.dispatcher_ref.failed.load(.monotonic),
                });
                defer ctx.allocator.free(full);
                try ctx.text(200, full);
            }
        }.handle,
    });

    std.log.info("zenaipa listening on http://127.0.0.1:{d} (admin CLI: zig build admin -- --help)", .{cfg.http_port});

    // 优雅关闭:SIGINT/SIGTERM → 停止 accept → 排空在途请求 → 停 modules。
    const sig = std.posix.Sigaction{
        .handler = .{ .handler = onShutdownSignal },
        .mask = std.posix.sigemptyset(),
        .flags = 0,
    };
    std.posix.sigaction(std.posix.SIG.INT, &sig, null);
    std.posix.sigaction(std.posix.SIG.TERM, &sig, null);

    const ServerThread = struct {
        fn run(s: *zmodu.http.Server) !void {
            try s.start(); // 阻塞;stop() 后返回(内部 await 在途请求)
        }
    };
    const server_handle = try std.Thread.spawn(.{ .stack_size = 4 * 1024 * 1024 }, ServerThread.run, .{&server});
    // 单次 join:显式 join 后置位,defer 只兜错误路径(双重 join 已 join 的
    // pthread 会 ESRCH → panic,zweq 86bc01e 同修法)。
    var server_joined = false;
    defer if (!server_joined) server_handle.join();

    const poll = std.posix.timespec{ .sec = 0, .nsec = 100 * std.time.ns_per_ms };
    while (!ShutdownFlag.requested.load(.acquire)) {
        _ = std.c.nanosleep(&poll, null);
    }
    std.log.info("shutdown signal received, draining in-flight requests...", .{});
    server.stop();
    server_handle.join();
    server_joined = true;
    std.log.info("server stopped gracefully (zenaipa {s})", .{build_info.version});
}

/// Parse `ZENAIPA_CORS_ORIGINS` ("*" or a comma-separated allow-list) into
/// the `[]const []const u8` slice the CORS middleware expects.
fn parseCorsOrigins(allocator: std.mem.Allocator, spec: []const u8) ![]const []const u8 {
    const trimmed = std.mem.trim(u8, spec, " \t");
    if (std.mem.eql(u8, trimmed, "*") or trimmed.len == 0) {
        return allocator.dupe([]const u8, &.{"*"});
    }
    var out = std.ArrayList([]const u8).empty;
    errdefer out.deinit(allocator);
    var it = std.mem.splitScalar(u8, trimmed, ',');
    while (it.next()) |raw| {
        const origin = std.mem.trim(u8, raw, " \t");
        if (origin.len > 0) try out.append(allocator, origin);
    }
    if (out.items.len == 0) return allocator.dupe([]const u8, &.{"*"});
    return out.toOwnedSlice(allocator);
}
