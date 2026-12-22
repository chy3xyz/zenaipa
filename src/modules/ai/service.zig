//! AI composition service — skills, agentic chat, approvals, and workflow.
//!
//! Provider, session, and governance subdomains own their tables. This file
//! orchestrates those public services and the cross-module skills.

const std = @import("std");
const zmodu = @import("zmodu");

const ai = zmodu.ai;
const url_guard = @import("../../http/url_guard.zig");
const provider_svc = @import("provider/service.zig");
const session_svc = @import("session/service.zig");
const governance_svc = @import("governance/service.zig");
const user_svc_mod = @import("../user/service.zig");
const task_svc_mod = @import("../task/service.zig");
const audit_svc_mod = @import("../audit/service.zig");
const tenant_svc_mod = @import("../tenant/service.zig");
const notify_svc_mod = @import("../notify/service.zig");

pub const ProviderRow = provider_svc.ProviderRow;
pub const SessionRow = session_svc.SessionRow;
pub const MessageRow = session_svc.MessageRow;
pub const ApprovalRow = governance_svc.ApprovalRow;
pub const RunRow = governance_svc.RunRow;
pub const ProviderListResult = provider_svc.ProviderListResult;
pub const SessionListResult = session_svc.SessionListResult;
pub const MessageListResult = session_svc.MessageListResult;
pub const ApprovalListResult = governance_svc.ApprovalListResult;
pub const RunListResult = governance_svc.RunListResult;

/// Permission code granted to admin users (checked by skills).
pub const PERM_ADMIN = "admin";

pub const AiConfig = struct {
    /// Master key (ZENAIPA_AI_KEY_SECRET) used to encrypt stored API keys.
    key_secret: []const u8,
    /// Max agent runs per user per rolling 24h (quota).
    daily_run_limit: i64 = 100,
    default_max_steps: usize = 5,
    tool_timeout_ms: u64 = 10_000,
};

/// Business-store references injected into skill handlers via `SkillContext.userdata`.
pub const SkillsRefs = struct {
    user_svc: *user_svc_mod.UserService,
    task_svc: *task_svc_mod.TaskService,
    audit_svc: *audit_svc_mod.AuditService,
    tenant_svc: *tenant_svc_mod.TenantService,
    governance: *governance_svc.GovernanceService,
    notify_svc: *notify_svc_mod.NotificationService,
};

pub const ChatOutcome = struct {
    answer: []u8,
    reasoning: []u8,
    budget_exhausted: bool,

    pub fn free(self: ChatOutcome, allocator: std.mem.Allocator) void {
        allocator.free(self.answer);
        allocator.free(self.reasoning);
    }
};

/// 本次 run 的 Agent 用量增量(由前后两次 `AgentMetrics.toStats()` 快照相减)。
pub const UsageDelta = struct {
    runs: usize = 0,
    steps: usize = 0,
    tool_calls: usize = 0,
    tool_errors: usize = 0,
    tool_denied: usize = 0,
    max_steps_hits: usize = 0,
    budget_exhausted: usize = 0,
    canceled: usize = 0,
};

/// 纯函数:本次 run 用量 = 运行后累计快照 − 运行前累计快照。
pub fn usageDelta(before: ai.AgentMetrics.Stats, after: ai.AgentMetrics.Stats) UsageDelta {
    return .{
        .runs = after.runs - before.runs,
        .steps = after.steps - before.steps,
        .tool_calls = after.tool_calls - before.tool_calls,
        .tool_errors = after.tool_errors - before.tool_errors,
        .tool_denied = after.tool_denied - before.tool_denied,
        .max_steps_hits = after.max_steps_hits - before.max_steps_hits,
        .budget_exhausted = after.budget_exhausted - before.budget_exhausted,
        .canceled = after.canceled - before.canceled,
    };
}

pub const AiService = struct {
    allocator: std.mem.Allocator,
    io: std.Io,
    providers: *provider_svc.ProviderService,
    sessions: *session_svc.SessionService,
    governance: *governance_svc.GovernanceService,
    cfg: AiConfig,
    registry: ai.SkillRegistry,
    agent_metrics: ai.AgentMetrics,
    bulkhead: zmodu.Bulkhead,
    /// AI provider 熔断:连续失败达到阈值后快速失败,避免拖垮上游。
    breaker: zmodu.CircuitBreaker,
    refs: SkillsRefs,

    pub fn currentAgentMetrics(self: *AiService) ai.AgentMetrics {
        const s = self.agent_metrics.toStats();
        return .{
            .runs = .init(s.runs),
            .steps = .init(s.steps),
            .tool_calls = .init(s.tool_calls),
            .tool_errors = .init(s.tool_errors),
            .tool_denied = .init(s.tool_denied),
            .max_steps_hits = .init(s.max_steps_hits),
            .budget_exhausted = .init(s.budget_exhausted),
            .canceled = .init(s.canceled),
        };
    }

    pub fn addAgentMetrics(self: *AiService, d: UsageDelta) void {
        _ = self.agent_metrics.runs.fetchAdd(d.runs, .monotonic);
        _ = self.agent_metrics.steps.fetchAdd(d.steps, .monotonic);
        _ = self.agent_metrics.tool_calls.fetchAdd(d.tool_calls, .monotonic);
        _ = self.agent_metrics.tool_errors.fetchAdd(d.tool_errors, .monotonic);
        _ = self.agent_metrics.tool_denied.fetchAdd(d.tool_denied, .monotonic);
        _ = self.agent_metrics.max_steps_hits.fetchAdd(d.max_steps_hits, .monotonic);
        _ = self.agent_metrics.budget_exhausted.fetchAdd(d.budget_exhausted, .monotonic);
        _ = self.agent_metrics.canceled.fetchAdd(d.canceled, .monotonic);
    }

    pub fn init(
        allocator: std.mem.Allocator,
        io: std.Io,
        providers: *provider_svc.ProviderService,
        sessions: *session_svc.SessionService,
        governance: *governance_svc.GovernanceService,
        cfg: AiConfig,
        refs: SkillsRefs,
    ) !AiService {
        var self = AiService{
            .allocator = allocator,
            .io = io,
            .providers = providers,
            .sessions = sessions,
            .governance = governance,
            .cfg = cfg,
            .registry = ai.SkillRegistry.init(allocator, io),
            .agent_metrics = .{},
            .bulkhead = try zmodu.Bulkhead.init(allocator, "ai-chat", 4, 16),
            .breaker = try zmodu.CircuitBreaker.init(allocator, "ai-provider", .{
                .failure_threshold = 5,
                .success_threshold = 2,
                .timeout_seconds = 60,
                .half_open_max_calls = 2,
            }),
            .refs = refs,
        };
        errdefer self.registry.deinit();
        try self.registerSkills();
        return self;
    }

    pub fn deinit(self: *AiService) void {
        self.registry.deinit();
        self.bulkhead.deinit();
        self.breaker.deinit();
    }

    pub fn encryptKeys(self: *AiService, allocator: std.mem.Allocator, plain: []const u8) ![]u8 {
        return self.providers.encryptKeys(allocator, plain);
    }

    pub fn decryptKeys(self: *AiService, allocator: std.mem.Allocator, cipher_b64: []const u8) ![]u8 {
        return self.providers.decryptKeys(allocator, cipher_b64);
    }

    pub fn listProviders(self: *AiService, page: usize, page_size: usize) !ProviderListResult {
        return self.providers.listProviders(page, page_size);
    }

    pub fn getProvider(self: *AiService, id: i64) !?ProviderRow {
        return self.providers.getProvider(id);
    }

    pub fn createProvider(self: *AiService, allocator: std.mem.Allocator, name: []const u8, endpoint: []const u8, api_keys: []const u8, models: []const u8, fallback_providers: []const u8, enabled: bool) !i64 {
        return self.providers.createProvider(allocator, name, endpoint, api_keys, models, fallback_providers, enabled);
    }

    pub fn updateProvider(self: *AiService, allocator: std.mem.Allocator, id: i64, name: ?[]const u8, endpoint: ?[]const u8, api_keys: ?[]const u8, models: ?[]const u8, fallback_providers: ?[]const u8, enabled: ?bool) !void {
        return self.providers.updateProvider(allocator, id, name, endpoint, api_keys, models, fallback_providers, enabled);
    }

    pub fn deleteProvider(self: *AiService, id: i64) !void {
        return self.providers.deleteProvider(id);
    }

    pub fn checkProvider(self: *AiService, allocator: std.mem.Allocator, id: i64) ![]const u8 {
        return self.providers.checkProvider(allocator, id);
    }

    pub fn listSessions(self: *AiService, user_id: i64, tenant_id: i64, page: usize, page_size: usize) !SessionListResult {
        return self.sessions.listSessions(user_id, tenant_id, page, page_size);
    }

    pub fn createSession(self: *AiService, user_id: i64, tenant_id: i64, title: []const u8) !i64 {
        const now = zmodu.time.wallClockSeconds(self.io);
        return self.sessions.createSession(user_id, tenant_id, title, now);
    }

    pub fn getSession(self: *AiService, id: i64, user_id: i64, tenant_id: i64) !?SessionRow {
        return self.sessions.getSession(id, user_id, tenant_id);
    }

    pub fn listMessages(self: *AiService, session_id: i64) !MessageListResult {
        return self.sessions.listMessages(session_id);
    }

    pub fn addMessage(self: *AiService, session_id: i64, role: []const u8, content: []const u8, reasoning: []const u8, now: i64) !i64 {
        return self.sessions.addMessage(session_id, role, content, reasoning, now);
    }

    pub fn touchSession(self: *AiService, id: i64, user_id: i64, tenant_id: i64, now: i64) !void {
        return self.sessions.touchSession(id, user_id, tenant_id, now);
    }

    pub fn deleteSession(self: *AiService, id: i64, user_id: i64, tenant_id: i64) !bool {
        return self.sessions.deleteSession(id, user_id, tenant_id);
    }

    pub fn listApprovals(self: *AiService, status: ?[]const u8, page: usize, page_size: usize) !ApprovalListResult {
        return self.governance.listApprovals(status, page, page_size);
    }

    pub fn listRuns(self: *AiService, user_id: ?i64, page: usize, page_size: usize) !RunListResult {
        return self.governance.listRuns(user_id, page, page_size);
    }

    // ── Skills ─────────────────────────────────────────────────────────────

    fn registerSkills(self: *AiService) !void {
        const tools = [_]ai.Tool{
            .{
                .name = "zenaipa.user.search",
                .description = "按关键词搜索平台用户,返回 ID/姓名/邮箱/角色/租户",
                .parameters = &.{
                    .{ .name = "keyword", .type = .string, .description = "姓名或邮箱关键词", .required = true },
                },
                .required_permission = PERM_ADMIN,
                .handler = skillUserSearch,
            },
            .{
                .name = "zenaipa.task.stats",
                .description = "获取后台任务队列统计(pending/claimed/done/failed/canceled)",
                .parameters = &.{},
                .required_permission = PERM_ADMIN,
                .handler = skillTaskStats,
            },
            .{
                .name = "zenaipa.audit.search",
                .description = "按操作类型/关键词检索审计日志(最近 limit 条)",
                .parameters = &.{
                    .{ .name = "action", .type = .string, .description = "操作类型前缀,如 user.", .required = false },
                    .{ .name = "keyword", .type = .string, .description = "详情关键词", .required = false },
                    .{ .name = "limit", .type = .number, .description = "返回条数(1-50,默认10)", .required = false },
                },
                .required_permission = PERM_ADMIN,
                .handler = skillAuditSearch,
            },
            .{
                .name = "zenaipa.tenant.list",
                .description = "列出全部租户(ID/名称/状态)",
                .parameters = &.{},
                .required_permission = PERM_ADMIN,
                .handler = skillTenantList,
            },
            .{
                .name = "zenaipa.notify.send",
                .description = "向指定用户发送站内通知(需管理员审批)",
                .parameters = &.{
                    .{ .name = "user_id", .type = .number, .description = "目标用户 ID", .required = true },
                    .{ .name = "title", .type = .string, .description = "标题", .required = true },
                    .{ .name = "body", .type = .string, .description = "正文", .required = true },
                    .{ .name = "kind", .type = .string, .description = "info/success/warning/error", .required = false },
                },
                .required_permission = PERM_ADMIN,
                .handler = skillNotifySend,
            },
        };
        for (tools) |t| try self.registry.register(t);
    }

    fn refsOf(ctx: *ai.SkillContext) !*SkillsRefs {
        return @ptrCast(@alignCast(ctx.userdata orelse return error.MissingSkillContext)); // audit: ignore b21
    }

    fn objString(args: std.json.Value, key: []const u8) ?[]const u8 {
        const v = args.object.get(key) orelse return null;
        return if (v == .string) v.string else null;
    }

    fn objInt(args: std.json.Value, key: []const u8) ?i64 {
        const v = args.object.get(key) orelse return null;
        return if (v == .integer) v.integer else null;
    }

    fn skillUserSearch(ctx: *ai.SkillContext, args: std.json.Value) anyerror!std.json.Value {
        try ctx.checkDeadline();
        const refs = try refsOf(ctx);
        const kw = objString(args, "keyword") orelse return error.InvalidArgs;
        var result = try refs.user_svc.listUsers(1, 20, kw, null, null, false);
        defer result.free(ctx.allocator);

        var arr = std.json.Array.init(ctx.allocator);
        for (result.items) |u| {
            var o = std.json.ObjectMap{};
            try o.put(ctx.allocator, try ctx.allocator.dupe(u8, "id"), .{ .integer = u.id });
            try o.put(ctx.allocator, try ctx.allocator.dupe(u8, "name"), .{ .string = try ctx.allocator.dupe(u8, u.name) });
            try o.put(ctx.allocator, try ctx.allocator.dupe(u8, "email"), .{ .string = try ctx.allocator.dupe(u8, u.email) });
            try o.put(ctx.allocator, try ctx.allocator.dupe(u8, "admin"), .{ .bool = u.admin });
            try o.put(ctx.allocator, try ctx.allocator.dupe(u8, "tenant_id"), .{ .integer = u.tenant_id });
            try arr.append(.{ .object = o });
        }
        var obj = std.json.ObjectMap{};
        try obj.put(ctx.allocator, try ctx.allocator.dupe(u8, "total"), .{ .integer = result.total });
        try obj.put(ctx.allocator, try ctx.allocator.dupe(u8, "users"), .{ .array = arr });
        return .{ .object = obj };
    }

    fn skillTaskStats(ctx: *ai.SkillContext, _: std.json.Value) anyerror!std.json.Value {
        try ctx.checkDeadline();
        const refs = try refsOf(ctx);
        const c = try refs.task_svc.counts();
        var obj = std.json.ObjectMap{};
        try obj.put(ctx.allocator, try ctx.allocator.dupe(u8, "pending"), .{ .integer = c.pending });
        try obj.put(ctx.allocator, try ctx.allocator.dupe(u8, "claimed"), .{ .integer = c.claimed });
        try obj.put(ctx.allocator, try ctx.allocator.dupe(u8, "done"), .{ .integer = c.done });
        try obj.put(ctx.allocator, try ctx.allocator.dupe(u8, "failed"), .{ .integer = c.failed });
        try obj.put(ctx.allocator, try ctx.allocator.dupe(u8, "canceled"), .{ .integer = c.canceled });
        return .{ .object = obj };
    }

    fn skillAuditSearch(ctx: *ai.SkillContext, args: std.json.Value) anyerror!std.json.Value {
        try ctx.checkDeadline();
        const refs = try refsOf(ctx);
        const action = objString(args, "action");
        const keyword = objString(args, "keyword");
        var limit: usize = 10;
        if (objInt(args, "limit")) |n| {
            if (n > 0) limit = @intCast(@min(n, 50));
        }
        var result = try refs.audit_svc.list(1, limit, .{ .action = action, .keyword = keyword });
        defer result.free(ctx.allocator);

        var arr = std.json.Array.init(ctx.allocator);
        for (result.items) |r| {
            var o = std.json.ObjectMap{};
            try o.put(ctx.allocator, try ctx.allocator.dupe(u8, "id"), .{ .integer = r.id });
            try o.put(ctx.allocator, try ctx.allocator.dupe(u8, "action"), .{ .string = try ctx.allocator.dupe(u8, r.action) });
            try o.put(ctx.allocator, try ctx.allocator.dupe(u8, "actor"), .{ .string = try ctx.allocator.dupe(u8, r.actor_name) });
            try o.put(ctx.allocator, try ctx.allocator.dupe(u8, "detail"), .{ .string = try ctx.allocator.dupe(u8, r.detail) });
            try arr.append(.{ .object = o });
        }
        var obj = std.json.ObjectMap{};
        try obj.put(ctx.allocator, try ctx.allocator.dupe(u8, "total"), .{ .integer = result.total });
        try obj.put(ctx.allocator, try ctx.allocator.dupe(u8, "entries"), .{ .array = arr });
        return .{ .object = obj };
    }

    fn skillTenantList(ctx: *ai.SkillContext, _: std.json.Value) anyerror!std.json.Value {
        try ctx.checkDeadline();
        const refs = try refsOf(ctx);
        var result = try refs.tenant_svc.list(1, 100);
        defer result.free(ctx.allocator);

        var arr = std.json.Array.init(ctx.allocator);
        for (result.items) |t| {
            var o = std.json.ObjectMap{};
            try o.put(ctx.allocator, try ctx.allocator.dupe(u8, "id"), .{ .integer = t.id });
            try o.put(ctx.allocator, try ctx.allocator.dupe(u8, "name"), .{ .string = try ctx.allocator.dupe(u8, t.name) });
            try o.put(ctx.allocator, try ctx.allocator.dupe(u8, "status"), .{ .string = try ctx.allocator.dupe(u8, t.status) });
            try arr.append(.{ .object = o });
        }
        var obj = std.json.ObjectMap{};
        try obj.put(ctx.allocator, try ctx.allocator.dupe(u8, "tenants"), .{ .array = arr });
        return .{ .object = obj };
    }

    /// Write skill: enqueue a human approval instead of executing directly.
    fn skillNotifySend(ctx: *ai.SkillContext, args: std.json.Value) anyerror!std.json.Value {
        try ctx.checkDeadline();
        const refs = try refsOf(ctx);
        if (objInt(args, "user_id") == null) return error.InvalidArgs;
        if (objString(args, "title") == null) return error.InvalidArgs;
        if (objString(args, "body") == null) return error.InvalidArgs;
        const kind = objString(args, "kind");
        if (kind) |k| {
            if (!std.mem.eql(u8, k, "info") and !std.mem.eql(u8, k, "success") and !std.mem.eql(u8, k, "warning") and !std.mem.eql(u8, k, "error")) return error.InvalidArgs;
        }

        const args_json = try std.json.Stringify.valueAlloc(ctx.allocator, args, .{});
        defer ctx.allocator.free(args_json);
        const session_id = ctx.run_id orelse "0";
        const sid = std.fmt.parseInt(i64, session_id, 10) catch 0;
        const now_sec = @divTrunc(zmodu.time.monotonicNowMilliseconds(), 1000);
        const approval_id = try refs.governance.createApproval(sid, ctx.user_id orelse 0, "zenaipa.notify.send", args_json, now_sec);

        var obj = std.json.ObjectMap{};
        try obj.put(ctx.allocator, try ctx.allocator.dupe(u8, "status"), .{ .string = try ctx.allocator.dupe(u8, "pending_approval") });
        try obj.put(ctx.allocator, try ctx.allocator.dupe(u8, "approval_id"), .{ .integer = approval_id });
        try obj.put(ctx.allocator, try ctx.allocator.dupe(u8, "message"), .{ .string = try ctx.allocator.dupe(u8, "操作已提交审批,等待管理员批准") });
        return .{ .object = obj };
    }

    // ── Chat ───────────────────────────────────────────────────────────────

    pub fn chat(
        self: *AiService,
        allocator: std.mem.Allocator,
        session_id: i64,
        user_id: i64,
        tenant_id: i64,
        prompt: []const u8,
        on_delta: ?*const fn (?*anyopaque, ai.AiProvider.StreamDelta) anyerror!void,
        delta_ctx: ?*anyopaque,
    ) !ChatOutcome {
        const now = zmodu.time.wallClockSeconds(self.io);
        const used = try self.governance.runCountForUser(user_id, now - 24 * 3600);
        if (used >= self.cfg.daily_run_limit) return error.QuotaExceeded;

        if (!self.bulkhead.tryAcquire()) return error.AiBusy;
        defer self.bulkhead.release();

        var permissions: []const []const u8 = &.{};
        if (try self.refs.user_svc.getUserById(user_id)) |row| {
            defer self.refs.user_svc.freeUserRow(row);
            if (row.admin) permissions = &.{PERM_ADMIN};
        }

        const resolved = (try self.providers.resolveProvider(allocator)) orelse return error.NoAiProvider;
        defer {
            resolved.row.free(allocator);
            allocator.free(resolved.keys_json);
            allocator.free(resolved.key);
        }
        if (!url_guard.isAcceptableOutboundUrl(resolved.row.endpoint)) {
            std.log.err("[ai] 拒绝出站:provider #{d} endpoint 未通过 SSRF 基线校验", .{resolved.row.id});
            return error.EndpointNotAllowed;
        }

        var provider = ai.AiProvider{
            .allocator = allocator,
            .http = &self.providers.http,
            .endpoint = resolved.row.endpoint,
            .api_key = resolved.key,
            .model = resolved.model,
        };

        var budget = ai.Budget.init(4000);
        var skill_ctx = ai.SkillContext{
            .allocator = allocator,
            .tenant_id = tenant_id,
            .user_id = user_id,
            .run_id = try std.fmt.allocPrint(allocator, "{d}", .{session_id}),
            .userdata = &self.refs,
            .permissions = permissions,
        };
        defer allocator.free(skill_ctx.run_id.?);

        const start_metrics = self.currentAgentMetrics();
        const agent_stats_before = start_metrics.toStats();

        var agent = ai.Agent{
            .provider = &provider,
            .registry = &self.registry,
            .allowlist = &.{ "zenaipa.user.search", "zenaipa.task.stats", "zenaipa.audit.search", "zenaipa.tenant.list", "zenaipa.notify.send" },
            .tool_timeout_ms = self.cfg.tool_timeout_ms,
            .budget = &budget,
            .metrics = start_metrics,
            .hooks = .{ .ctx = delta_ctx, .on_delta = on_delta },
        };

        const RunCtx = struct {
            agent: *ai.Agent,
            allocator: std.mem.Allocator,
            prompt: []const u8,
            skill_ctx: *ai.SkillContext,
            max_steps: usize,
            result: ?ai.AgentResult = null,
        };
        var run_ctx = RunCtx{
            .agent = &agent,
            .allocator = allocator,
            .prompt = prompt,
            .skill_ctx = &skill_ctx,
            .max_steps = self.cfg.default_max_steps,
        };
        const br = self.breaker.callWithContext(&run_ctx, struct {
            fn op(c: ?*anyopaque) anyerror!void {
                const r: *RunCtx = @ptrCast(@alignCast(c.?)); // audit: ignore b21
                r.result = r.agent.run(r.allocator, r.prompt, r.skill_ctx, r.max_steps) catch return;
            }
        }.op);
        var result: ai.AgentResult = undefined;
        switch (br) {
            .circuit_open => return error.AiCircuitOpen,
            .failure => |e| {
                const f_stats = agent.metrics.toStats();
                const f_prov = provider.metrics.toStats();
                const fd = usageDelta(agent_stats_before, f_stats);
                self.addAgentMetrics(fd);
                _ = self.governance.createRun(session_id, user_id, tenant_id, "chat", prompt, "", @intCast(f_prov.total_prompt_tokens), @intCast(f_prov.total_completion_tokens), @intCast(fd.steps), @intCast(fd.tool_calls), @intCast(fd.tool_errors), "error", @errorName(e), now) catch |rerr| {
                    std.log.err("[ai] 失败 run 落库失败: {s}", .{@errorName(rerr)});
                };
                return e;
            },
            .success => result = run_ctx.result orelse return error.AiRunFailed,
        }
        defer result.deinit(allocator);
        const d = usageDelta(agent_stats_before, agent.metrics.toStats());
        self.addAgentMetrics(d);
        const provider_stats = provider.metrics.toStats();
        const status: []const u8 = if (result.budget_exhausted) "budget" else "ok";
        _ = try self.governance.createRun(session_id, user_id, tenant_id, "chat", prompt, result.model, @intCast(provider_stats.total_prompt_tokens), @intCast(provider_stats.total_completion_tokens), @intCast(d.steps), @intCast(d.tool_calls), @intCast(d.tool_errors), status, "", now);
        const answer = try allocator.dupe(u8, result.answer);
        const reasoning = try allocator.dupe(u8, result.reasoning);
        return .{ .answer = answer, .reasoning = reasoning, .budget_exhausted = result.budget_exhausted };
    }

    // ── Workflow ───────────────────────────────────────────────────────────

    pub fn runHealthWorkflow(self: *AiService, allocator: std.mem.Allocator, user_id: i64, tenant_id: i64) !ai.workflow.WorkflowResult {
        var workflow = ai.workflow.Workflow.init(&self.registry, &.{
            .{ .name = "task_stats", .kind = .{ .skill = .{ .name = "zenaipa.task.stats", .args = .{ .object = .{} } } } },
            .{ .name = "tenant_list", .kind = .{ .skill = .{ .name = "zenaipa.tenant.list", .args = .{ .object = .{} } } } },
        });
        var skill_ctx = ai.SkillContext{
            .allocator = allocator,
            .tenant_id = tenant_id,
            .user_id = user_id,
            .userdata = &self.refs,
            .permissions = &.{PERM_ADMIN},
        };
        return workflow.run(allocator, &skill_ctx);
    }

    // ── Quota / approvals ──────────────────────────────────────────────────

    pub fn runCountToday(self: *AiService, user_id: i64) !i64 {
        const now = zmodu.time.wallClockSeconds(self.io);
        return self.governance.runCountForUser(user_id, now - 24 * 3600);
    }

    /// Approve a pending approval. For `zenaipa.notify.send` this performs
    /// the actual notification. Returns false when already resolved.
    pub fn approve(self: *AiService, allocator: std.mem.Allocator, id: i64, approved_by: i64, do_approve: bool) !bool {
        const row_opt = try self.governance.getApproval(id);
        const row = row_opt orelse return false;
        defer row.free(allocator);
        if (!std.mem.eql(u8, row.status, "pending")) return false;

        const now = zmodu.time.wallClockSeconds(self.io);
        const new_status: []const u8 = if (do_approve) "approved" else "rejected";
        const affected = try self.governance.resolveApproval(id, new_status, approved_by, now);
        if (affected == 0) return false;

        var detail_buf: [160]u8 = undefined;
        const detail = try std.fmt.bufPrint(&detail_buf, "AI 审批 {s}: {s} #{d}", .{ if (do_approve) "批准" else "拒绝", row.skill_name, id });
        self.refs.audit_svc.log(approved_by, "", "ai.approval", "ai_approval", id, detail, "", true, 0);

        if (do_approve and std.mem.eql(u8, row.skill_name, "zenaipa.notify.send")) {
            const parsed = try std.json.parseFromSlice(std.json.Value, allocator, row.args, .{});
            defer parsed.deinit();
            const uid = objInt(parsed.value, "user_id") orelse return error.InvalidArgs;
            const title = objString(parsed.value, "title") orelse return error.InvalidArgs;
            const body = objString(parsed.value, "body") orelse return error.InvalidArgs;
            const kind = objString(parsed.value, "kind") orelse "info";
            const target = (try self.refs.user_svc.getUserById(uid)) orelse return error.UserNotFound;
            defer self.refs.user_svc.freeUserRow(target);
            _ = try self.refs.notify_svc.notify(uid, title, body, kind);
        }
        return true;
    }
};
