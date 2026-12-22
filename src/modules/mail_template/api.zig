//! Admin email-template API — list and upsert customizable templates.

const std = @import("std");
const zmodu = @import("zmodu");
const http = zmodu.http;
const mw = @import("../../middleware/auth.zig");
const service = @import("service.zig");

const TemplateDto = struct {
    code: []const u8,
    subject: []const u8,
    body: []const u8,
    updated_at: i64,
};

fn toDto(row: service.TemplateRow) TemplateDto {
    return .{
        .code = row.code,
        .subject = row.subject,
        .body = row.body,
        .updated_at = row.updated_at,
    };
}

const UpsertTemplateReq = struct {
    subject: []const u8,
    body: []const u8,
};

pub fn MailTemplateApi(comptime TemplateServiceT: type) type {
    return struct {
        const Self = @This();
        svc: *TemplateServiceT,

        pub const module_name = "mail_template";
        pub const nest = .{ "api", "v1" };
        pub const State = Self;

        pub const routes = [_]http.RouteSpec(State){
            .{ .method = .GET, .path = "email-templates", .handler = listTemplates, .meta = .{ .auth = .jwt } },
            .{ .method = .PUT, .path = "email-templates/{code}", .handler = upsertTemplate, .meta = .{ .auth = .jwt } },
        };

        pub fn init(svc: *TemplateServiceT) Self {
            return .{ .svc = svc };
        }

        fn requireAdmin(ctx: *http.Context, self: *Self) !?i64 {
            _ = self;
            return mw.requireAdmin(ctx);
        }

        fn listTemplates(ctx: *http.Context, self: *Self) !void {
            _ = (try requireAdmin(ctx, self)) orelse return;

            const params = zmodu.http.PageParams.parse(ctx, .{ .max_page_size = 100 });
            var result = self.svc.list(params.page, params.page_size) catch |err| {
                std.log.err("internal error: {s}", .{@errorName(err)});
                try ctx.sendErrorResponse(500, 500, "服务器内部错误");
                return;
            };
            defer result.free(self.svc.allocator);

            const dtos = try zmodu.http.Extract.toDtoList(ctx.allocator, result.items, TemplateDto, toDto);
            try zmodu.http.sendPaged(ctx, dtos, @intCast(result.total), params, .ruoyi);
        }

        fn upsertTemplate(ctx: *http.Context, self: *Self) !void {
            _ = (try requireAdmin(ctx, self)) orelse return;

            const code = ctx.param("code") orelse {
                try ctx.sendErrorResponse(400, 400, "缺少模板 code");
                return;
            };
            const req = ctx.bindJsonLoose(UpsertTemplateReq) catch {
                try ctx.sendErrorResponse(400, 400, "请求体格式错误");
                return;
            };
            defer {
                ctx.allocator.free(req.subject);
                ctx.allocator.free(req.body);
            }
            if (std.mem.trim(u8, req.subject, " \t").len == 0 or std.mem.trim(u8, req.body, " \t").len == 0) {
                try ctx.sendErrorResponse(400, 400, "主题和正文不能为空");
                return;
            }
            self.svc.upsert(code, req.subject, req.body) catch |err| {
                std.log.err("internal error: {s}", .{@errorName(err)});
                try ctx.sendErrorResponse(500, 500, "服务器内部错误");
                return;
            };
            try ctx.jsonStruct(200, .{ .code = 0, .msg = "模板已保存", .data = null });
        }
    };
}

pub const DefaultMailTemplateApi = MailTemplateApi(service.MailTemplateService);
