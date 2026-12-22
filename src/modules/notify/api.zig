//! Notification HTTP API — any authenticated user manages their own inbox.

const std = @import("std");
const zmodu = @import("zmodu");
const http = zmodu.http;
const mw = @import("../../middleware/auth.zig");
const service = @import("service.zig");

const NotificationDto = struct {
    id: i64,
    title: []const u8,
    body: []const u8,
    read: bool,
    kind: []const u8,
    created_at: i64,
};

fn toDto(row: service.NotificationRow) NotificationDto {
    return .{
        .id = row.id,
        .title = row.title,
        .body = row.body,
        .read = row.read,
        .kind = row.kind,
        .created_at = row.created_at,
    };
}

pub fn NotificationApi(comptime Service: type) type {
    return struct {
        const Self = @This();
        svc: *Service,

        pub const module_name = "notify";
        pub const nest = .{ "api", "v1" };
        pub const State = Self;

        pub const routes = [_]http.RouteSpec(State){
            .{ .method = .GET, .path = "notifications/unread-count", .handler = unreadCount, .meta = .{ .auth = .jwt } },
            .{ .method = .GET, .path = "notifications", .handler = list, .meta = .{ .auth = .jwt } },
            .{ .method = .POST, .path = "notifications/read-all", .handler = markAllRead, .meta = .{ .auth = .jwt } },
            .{ .method = .POST, .path = "notifications/{id}/read", .handler = markRead, .meta = .{ .auth = .jwt } },
            .{ .method = .DELETE, .path = "notifications/{id}", .handler = delete, .meta = .{ .auth = .jwt } },
        };

        pub fn init(svc: *Service) Self {
            return .{ .svc = svc };
        }

        fn authUserId(ctx: *http.Context) ?i64 {
            return mw.authUserId(ctx);
        }

        fn list(ctx: *http.Context, self: *Self) !void {
            const uid = authUserId(ctx) orelse {
                try ctx.sendErrorResponse(401, 401, "未登录或登录已过期");
                return;
            };
            const params = zmodu.http.PageParams.parse(ctx, .{ .max_page_size = 100 });
            const unread = ctx.queryInt(usize, "unread", 0) == 1;

            var result = self.svc.list(uid, params.page, params.page_size, unread) catch |err| {
                std.log.err("internal error: {s}", .{@errorName(err)});
                try ctx.sendErrorResponse(500, 500, "服务器内部错误");
                return;
            };
            defer result.free(self.svc.allocator);

            const dtos = try zmodu.http.Extract.toDtoList(ctx.allocator, result.items, NotificationDto, toDto);
            try zmodu.http.sendPaged(ctx, dtos, @intCast(result.total), params, .ruoyi);
        }

        fn unreadCount(ctx: *http.Context, self: *Self) !void {
            const uid = authUserId(ctx) orelse {
                try ctx.sendErrorResponse(401, 401, "未登录或登录已过期");
                return;
            };
            const count = self.svc.unreadCount(uid) catch |err| {
                std.log.err("internal error: {s}", .{@errorName(err)});
                try ctx.sendErrorResponse(500, 500, "服务器内部错误");
                return;
            };
            try ctx.jsonStruct(200, .{ .code = 0, .msg = "", .data = .{ .unread = count } });
        }

        fn markRead(ctx: *http.Context, self: *Self) !void {
            const uid = authUserId(ctx) orelse {
                try ctx.sendErrorResponse(401, 401, "未登录或登录已过期");
                return;
            };
            const id = ctx.paramInt(i64, "id") catch {
                try ctx.sendErrorResponse(400, 400, "无效的通知 ID");
                return;
            };
            _ = self.svc.markRead(id, uid) catch |err| {
                std.log.err("internal error: {s}", .{@errorName(err)});
                try ctx.sendErrorResponse(500, 500, "服务器内部错误");
                return;
            };
            try ctx.jsonStruct(200, .{ .code = 0, .msg = "ok", .data = null });
        }

        fn markAllRead(ctx: *http.Context, self: *Self) !void {
            const uid = authUserId(ctx) orelse {
                try ctx.sendErrorResponse(401, 401, "未登录或登录已过期");
                return;
            };
            self.svc.markAllRead(uid) catch |err| {
                std.log.err("internal error: {s}", .{@errorName(err)});
                try ctx.sendErrorResponse(500, 500, "服务器内部错误");
                return;
            };
            try ctx.jsonStruct(200, .{ .code = 0, .msg = "ok", .data = null });
        }

        fn delete(ctx: *http.Context, self: *Self) !void {
            const uid = authUserId(ctx) orelse {
                try ctx.sendErrorResponse(401, 401, "未登录或登录已过期");
                return;
            };
            const id = ctx.paramInt(i64, "id") catch {
                try ctx.sendErrorResponse(400, 400, "无效的通知 ID");
                return;
            };
            _ = self.svc.delete(id, uid) catch |err| {
                std.log.err("internal error: {s}", .{@errorName(err)});
                try ctx.sendErrorResponse(500, 500, "服务器内部错误");
                return;
            };
            try ctx.jsonStruct(200, .{ .code = 0, .msg = "ok", .data = null });
        }
    };
}

pub const DefaultNotificationApi = NotificationApi(service.NotificationService);
