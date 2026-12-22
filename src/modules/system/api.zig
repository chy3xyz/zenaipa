//! Admin diagnostics API — real runtime state, no hardcoded counters.

const std = @import("std");
const zmodu = @import("zmodu");
const http = zmodu.http;
const mw = @import("../../middleware/auth.zig");
const user_svc = @import("../user/service.zig");
const task_svc = @import("../task/service.zig");
const file_svc = @import("../file/service.zig");
const notify_svc = @import("../notify/service.zig");
const tenant_svc = @import("../tenant/service.zig");

pub fn SystemApi(comptime CacheT: type, comptime TaskSvcT: type) type {
    return struct {
        const Self = @This();
        cache: *CacheT,
        tasks: *TaskSvcT,
        users_svc: *user_svc.UserService,
        files: *file_svc.FileService,
        notifications: *notify_svc.NotificationService,
        tenants: *tenant_svc.TenantService,
        io: std.Io,
        started_at: i64,
        db_kind: []const u8,
        smtp_enabled: bool,
        mail_console: bool,
        module_count: usize,

        pub const module_name = "system";
        pub const nest = .{ "api", "v1" };
        pub const State = Self;

        pub const routes = [_]http.RouteSpec(State){
            .{ .method = .GET, .path = "system/info", .handler = info, .meta = .{ .auth = .jwt } },
            .{ .method = .GET, .path = "system/dashboard", .handler = dashboard, .meta = .{ .auth = .jwt } },
        };

        pub fn init(
            cache: *CacheT,
            tasks: *TaskSvcT,
            users_svc: *user_svc.UserService,
            files: *file_svc.FileService,
            notifications: *notify_svc.NotificationService,
            tenants: *tenant_svc.TenantService,
            io: std.Io,
            started_at: i64,
            db_kind: []const u8,
            smtp_enabled: bool,
            mail_console: bool,
            module_count: usize,
        ) Self {
            return .{
                .cache = cache,
                .tasks = tasks,
                .users_svc = users_svc,
                .files = files,
                .notifications = notifications,
                .tenants = tenants,
                .io = io,
                .started_at = started_at,
                .db_kind = db_kind,
                .smtp_enabled = smtp_enabled,
                .mail_console = mail_console,
                .module_count = module_count,
            };
        }

        /// Returns the authenticated admin user id, or null after responding.
        fn requireAdmin(ctx: *http.Context, self: *Self) !?i64 {
            _ = self;
            return mw.requireAdmin(ctx);
        }

        fn info(ctx: *http.Context, self: *Self) !void {
            _ = (try requireAdmin(ctx, self)) orelse return;

            const now = zmodu.time.wallClockSeconds(self.io);
            const task_counts = self.tasks.counts() catch task_svc.StatusCounts{};
            try ctx.jsonStruct(200, .{
                .code = 0,
                .msg = "",
                .data = .{
                    .app = "zenaipa",
                    .version = @import("build_info").version,
                    .uptime_seconds = now - self.started_at,
                    .db = self.db_kind,
                    .mail = .{ .smtp = self.smtp_enabled, .console = self.mail_console },
                    .cache_entries = self.cache.count(),
                    .modules = self.module_count,
                    .tasks = task_counts,
                },
            });
        }

        fn dashboard(ctx: *http.Context, self: *Self) !void {
            _ = (try requireAdmin(ctx, self)) orelse return;

            const now = zmodu.time.wallClockSeconds(self.io);
            const day: i64 = 24 * 3600;

            // Last 7 days of registrations, oldest day first.
            var trend: [7]i64 = undefined;
            var i: usize = 0;
            while (i < 7) : (i += 1) {
                const start = now - @as(i64, @intCast(7 - @as(usize, i))) * day;
                const end = start + day;
                trend[i] = self.users_svc.countRegisteredBetween(start, end) catch 0;
            }

            const total_users = self.users_svc.countAll() catch 0;
            const total_files = self.files.countAll() catch 0;
            const total_notifications = self.notifications.countAll() catch 0;
            const total_tenants = self.tenants.countAll() catch 0;
            const task_counts = self.tasks.counts() catch task_svc.StatusCounts{};

            try ctx.jsonStruct(200, .{
                .code = 0,
                .msg = "",
                .data = .{
                    .users = .{ .total = total_users, .registered_last_7d = trend },
                    .tasks = task_counts,
                    .files = total_files,
                    .notifications = total_notifications,
                    .tenants = total_tenants,
                    .cache_entries = self.cache.count(),
                },
            });
        }
    };
}
