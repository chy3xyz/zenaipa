//! Auth helpers for zenaipa HTTP handlers.
//!
//! JWT verification is installed once in `main` via
//! `jwtAuthFromCatalogWithPermissions`. The helpers here read the context
//! attributes that middleware sets: `user_id` (JWT `sub`) and `tenant_id`
//! (JWT `aud`). Admin checks live here so modules that must not import
//! `user` (audit, mail templates) can still enforce the DB admin flag
//! without creating a dependency cycle.

const std = @import("std");
const zmodu = @import("zmodu");
const http = zmodu.http;
const user_service = @import("../modules/user/service.zig");

/// Context attribute names set by zmodu's catalog JWT middleware.
pub const user_id_attr = "user_id";
pub const tenant_id_attr = "tenant_id";

/// Bound once at startup. `requireAdmin` reads the DB admin flag through
/// the user service so audit and mail-template modules stay acyclic.
var bound_users: ?*user_service.UserService = null;

pub fn bindUserService(users: *user_service.UserService) void {
    bound_users = users;
}

/// The authenticated user id, or null when the JWT middleware did not run.
pub fn authUserId(ctx: *http.Context) ?i64 {
    const id_str = ctx.getAttr(user_id_attr) orelse return null;
    return std.fmt.parseInt(i64, id_str, 10) catch null;
}

/// The authenticated user's tenant id (from the JWT `aud` claim), or null
/// when the token predates tenant support.
pub fn authTenantId(ctx: *http.Context) ?i64 {
    const id_str = ctx.getAttr(tenant_id_attr) orelse return null;
    return std.fmt.parseInt(i64, id_str, 10) catch null;
}

/// Returns the authenticated admin user id, or null after responding.
/// Admin is the database flag, not the JWT role claim.
pub fn requireAdmin(ctx: *http.Context) !?i64 {
    const users = bound_users orelse {
        try ctx.sendErrorResponse(401, 401, "未登录或登录已过期");
        return null;
    };
    const uid = authUserId(ctx) orelse {
        try ctx.sendErrorResponse(401, 401, "未登录或登录已过期");
        return null;
    };
    const row_opt = users.getUserById(uid) catch {
        try ctx.sendErrorResponse(401, 401, "未登录或登录已过期");
        return null;
    };
    const row = row_opt orelse {
        try ctx.sendErrorResponse(401, 401, "未登录或登录已过期");
        return null;
    };
    defer users.freeUserRow(row);
    if (!row.admin) {
        try ctx.sendErrorResponse(403, 403, "需要管理员权限");
        return null;
    }
    try ctx.setAttr("audit_actor", row.name);
    return uid;
}

/// 挂在 catalog JWT 之后:比对 JWT 的 `ver` claim 与数据库中的用户凭证
/// 版本;改密/踢下线(版本递增)后旧 token 立即失效(401)。公开路由和
/// 健康检查没有 `user_id`,直接放行。
pub fn tokenVersionGuard(sec: *zmodu.security.AppSecurity, users: *user_service.UserService) http.Middleware {
    const S = struct {
        var stored_sec: *zmodu.security.AppSecurity = undefined;
        var stored_users: *user_service.UserService = undefined;
    };
    S.stored_sec = sec;
    S.stored_users = users;
    return .{
        .func = struct {
            fn mw(ctx: *http.Context, next: http.HandlerFn, _: ?*anyopaque) anyerror!void {
                const uid = authUserId(ctx) orelse {
                    try next(ctx);
                    return;
                };
                const hdr = ctx.header("authorization") orelse {
                    try ctx.sendErrorResponse(401, 401, "未登录或登录已过期");
                    return;
                };
                const token = zmodu.security.SecurityModule.extractBearerToken(hdr) orelse {
                    try ctx.sendErrorResponse(401, 401, "未登录或登录已过期");
                    return;
                };
                const payload = S.stored_sec.module.verifyToken(token) catch {
                    try ctx.sendErrorResponse(401, 401, "未登录或登录已过期");
                    return;
                };
                defer S.stored_sec.module.freePayload(payload);
                const ver_opt = S.stored_users.getTokenVersion(uid) catch {
                    try ctx.sendErrorResponse(401, 401, "未登录或登录已过期");
                    return;
                };
                const ver = ver_opt orelse {
                    try ctx.sendErrorResponse(401, 401, "未登录或登录已过期");
                    return;
                };
                if (payload.ver != ver) {
                    try ctx.sendErrorResponse(401, 401, "登录已失效,请重新登录");
                    return;
                }
                try next(ctx);
            }
        }.mw,
    };
}
