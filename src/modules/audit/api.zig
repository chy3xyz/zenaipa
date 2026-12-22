//! Admin audit-log API — query the audit trail (write side is the service).

const std = @import("std");
const zmodu = @import("zmodu");
const http = zmodu.http;
const mw = @import("../../middleware/auth.zig");
const service = @import("service.zig");

const AuditDto = struct {
    id: i64,
    actor_user_id: i64,
    actor_name: []const u8,
    action: []const u8,
    target_type: []const u8,
    target_id: i64,
    detail: []const u8,
    ip: []const u8,
    success: bool,
    created_at: i64,
};

fn toDto(row: service.AuditRow) AuditDto {
    return .{
        .id = row.id,
        .actor_user_id = row.actor_user_id,
        .actor_name = row.actor_name,
        .action = row.action,
        .target_type = row.target_type,
        .target_id = row.target_id,
        .detail = row.detail,
        .ip = row.ip,
        .success = row.success,
        .created_at = row.created_at,
    };
}

pub fn AuditApi(comptime AuditServiceT: type) type {
    return struct {
        const Self = @This();
        svc: *AuditServiceT,

        pub const module_name = "audit";
        pub const nest = .{ "api", "v1" };
        pub const State = Self;

        pub const routes = [_]http.RouteSpec(State){
            .{ .method = .GET, .path = "audit-logs", .handler = listLogs, .meta = .{ .auth = .jwt } },
            .{ .method = .GET, .path = "audit-logs/export", .handler = exportLogs, .meta = .{ .auth = .jwt } },
        };

        pub fn init(svc: *AuditServiceT) Self {
            return .{ .svc = svc };
        }

        /// Returns the authenticated admin user id, or null after responding.
        fn requireAdmin(ctx: *http.Context, self: *Self) !?i64 {
            _ = self;
            return mw.requireAdmin(ctx);
        }

        fn exportLogs(ctx: *http.Context, self: *Self) !void {
            _ = (try requireAdmin(ctx, self)) orelse return;

            var result = self.svc.list(1, 10000, .{}) catch |err| {
                std.log.err("internal error: {s}", .{@errorName(err)});
                try ctx.sendErrorResponse(500, 500, "服务器内部错误");
                return;
            };
            defer result.free(ctx.allocator);

            var csv = zmodu.csv.Writer.init(ctx.allocator);
            defer csv.deinit();
            try csv.writeHeader(&.{ "id", "action", "actor_user_id", "actor_name", "target_type", "target_id", "detail", "ip", "success", "created_at" });
            for (result.items) |r| {
                var buf: [64]u8 = undefined;
                const id_s = try std.fmt.bufPrint(&buf, "{d}", .{r.id});
                const aid_s = try std.fmt.bufPrint(&buf, "{d}", .{r.actor_user_id});
                const tid_s = try std.fmt.bufPrint(&buf, "{d}", .{r.target_id});
                const ts_s = try std.fmt.bufPrint(&buf, "{d}", .{r.created_at});
                const ok_s = if (r.success) "true" else "false";
                try csv.writeRow(&.{ id_s, r.action, aid_s, r.actor_name, r.target_type, tid_s, r.detail, r.ip, ok_s, ts_s });
            }
            try ctx.setHeader("Content-Type", "text/csv; charset=utf-8");
            try ctx.setHeader("Content-Disposition", "attachment; filename=audit-logs.csv");
            try ctx.text(200, csv.buf.items);
        }

        fn listLogs(ctx: *http.Context, self: *Self) !void {
            const admin_id = (try requireAdmin(ctx, self)) orelse return;
            _ = admin_id;

            const params = zmodu.http.PageParams.parse(ctx, .{ .max_page_size = 200 });
            const actor = ctx.queryInt(i64, "actor", 0);
            const action_raw = ctx.queryParam("action");
            const keyword_raw = ctx.queryParam("keyword");

            // zmodu percent-decodes query values at parse time — do not
            // decode again here (would corrupt literal %XX sequences).
            const filters: service.AuditFilters = .{
                .actor_user_id = if (actor > 0) actor else null,
                .action = action_raw,
                .keyword = keyword_raw,
            };
            var result = self.svc.list(params.page, params.page_size, filters) catch |err| {
                std.log.err("internal error: {s}", .{@errorName(err)});
                try ctx.sendErrorResponse(500, 500, "服务器内部错误");
                return;
            };
            defer result.free(self.svc.allocator);

            const dtos = try zmodu.http.Extract.toDtoList(ctx.allocator, result.items, AuditDto, toDto);
            try zmodu.http.sendPaged(ctx, dtos, @intCast(result.total), params, .ruoyi);
        }
    };
}

pub const DefaultAuditApi = AuditApi(service.AuditService);
