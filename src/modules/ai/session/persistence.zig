//! Persistence for the session subdomain.

const std = @import("std");
const zent = @import("zent");
const crud = zent.crud_helpers;
const model = @import("model.zig");
const schema = @import("../../../schema.zig");

const graph = zent.codegen.graph.buildGraph(&.{ model.AiSession, model.AiMessage });
pub const infos = graph.types;
pub const Client = schema.Client;
pub const SessionInfo = infos[0];
pub const MessageInfo = infos[1];

pub const session_infos = zent.codegen.graph.buildGraph(&.{model.AiSession}).types;
pub const message_infos = zent.codegen.graph.buildGraph(&.{model.AiMessage}).types;

pub const SessionRow = struct {
    id: i64,
    user_id: i64,
    tenant_id: i64,
    title: []const u8,
    created_at: i64,
    updated_at: i64,

    pub fn free(self: SessionRow, allocator: std.mem.Allocator) void {
        allocator.free(self.title);
    }
};

pub const MessageRow = struct {
    id: i64,
    session_id: i64,
    role: []const u8,
    content: []const u8,
    reasoning_content: []const u8,
    created_at: i64,

    pub fn free(self: MessageRow, allocator: std.mem.Allocator) void {
        allocator.free(self.role);
        allocator.free(self.content);
        allocator.free(self.reasoning_content);
    }
};

pub const SessionListResult = struct {
    items: []SessionRow,
    total: i64,
    pub fn free(self: *SessionListResult, allocator: std.mem.Allocator) void {
        for (self.items) |r| r.free(allocator);
        allocator.free(self.items);
    }
};

pub const MessageListResult = struct {
    items: []MessageRow,
    total: i64,
    pub fn free(self: *MessageListResult, allocator: std.mem.Allocator) void {
        for (self.items) |r| r.free(allocator);
        allocator.free(self.items);
    }
};

pub const SessionStore = struct {
    allocator: std.mem.Allocator,
    client: Client,

    pub fn init(allocator: std.mem.Allocator, client: Client) SessionStore {
        return .{ .allocator = allocator, .client = client };
    }

    fn dupSession(self: *SessionStore, e: anytype) !SessionRow {
        const title = try self.allocator.dupe(u8, e.title);
        errdefer self.allocator.free(title);
        return .{
            .id = e.id,
            .user_id = e.user_id,
            .tenant_id = e.tenant_id,
            .title = title,
            .created_at = e.created_at orelse 0,
            .updated_at = e.updated_at orelse 0,
        };
    }

    fn dupMessage(self: *SessionStore, e: anytype) !MessageRow {
        const role = try self.allocator.dupe(u8, e.role);
        errdefer self.allocator.free(role);
        const content = try self.allocator.dupe(u8, e.content);
        errdefer self.allocator.free(content);
        const reasoning = try self.allocator.dupe(u8, e.reasoning_content);
        errdefer self.allocator.free(reasoning);
        return .{
            .id = e.id,
            .session_id = e.session_id,
            .role = role,
            .content = content,
            .reasoning_content = reasoning,
            .created_at = e.created_at orelse 0,
        };
    }

    pub fn createSession(self: *SessionStore, user_id: i64, tenant_id: i64, title: []const u8, now: i64) !i64 {
        var b = try self.client.ai_session.Create();
        defer b.deinit();
        _ = try b.setFieldValue("user_id", user_id);
        _ = try b.setFieldValue("tenant_id", tenant_id);
        _ = try b.setFieldValue("title", title);
        _ = try b.setFieldValue("created_at", now);
        _ = try b.setFieldValue("updated_at", now);
        var row = try b.Save();
        defer zent.codegen.deinitEntity(infos, SessionInfo, &row, self.allocator);
        return row.id;
    }

    pub fn listSessions(self: *SessionStore, user_id: i64, tenant_id: i64, page: usize, page_size: usize) !SessionListResult {
        const preds = self.client.ai_session.predicates;
        const filters = [_]zent.sql.Predicate{
            preds.user_idEQ(.{ .int = user_id }),
            preds.tenant_idEQ(.{ .int = tenant_id }),
        };
        var result = try crud.paginatedWithOptions(self.client.ai_session, &filters, .{ .sort_col = "updated_at", .desc = true }, page, page_size);
        defer result.deinit(infos, SessionInfo, self.allocator);
        var out = try self.allocator.alloc(SessionRow, result.items.items.len);
        var n: usize = 0;
        errdefer {
            for (out[0..n]) |r| r.free(self.allocator);
            self.allocator.free(out);
        }
        for (result.items.items) |e| {
            out[n] = try self.dupSession(e);
            n += 1;
        }
        return .{ .items = out, .total = result.total };
    }

    pub fn getSession(self: *SessionStore, id: i64, user_id: i64, tenant_id: i64) !?SessionRow {
        const preds = self.client.ai_session.predicates;
        var q = self.client.ai_session.Query();
        defer q.deinit();
        _ = try q.Where(.{preds.idEQ(.{ .int = id })});
        _ = try q.Where(.{preds.user_idEQ(.{ .int = user_id })});
        _ = try q.Where(.{preds.tenant_idEQ(.{ .int = tenant_id })});
        _ = q.Limit(1);
        var rows = try q.All();
        defer {
            for (rows.items) |*e| zent.codegen.deinitEntity(infos, SessionInfo, e, self.allocator);
            rows.deinit();
        }
        if (rows.items.len == 0) return null;
        return try self.dupSession(rows.items[0]);
    }

    pub fn touchSession(self: *SessionStore, id: i64, user_id: i64, tenant_id: i64, now: i64) !void {
        const preds = self.client.ai_session.predicates;
        var upd = self.client.ai_session.Update();
        defer upd.deinit();
        _ = try upd.setFieldValue("updated_at", now);
        _ = try upd.Where(.{preds.idEQ(.{ .int = id })});
        _ = try upd.Where(.{preds.user_idEQ(.{ .int = user_id })});
        _ = try upd.Where(.{preds.tenant_idEQ(.{ .int = tenant_id })});
        _ = try upd.Save();
    }

    pub fn deleteSession(self: *SessionStore, id: i64, user_id: i64, tenant_id: i64) !bool {
        // 级联删除消息+会话:同一事务,避免中途失败产生孤儿数据。
        // 先删会话并校验 owner(0 行 → 非 owner/不存在 → 回滚返回 false,
        // 避免先删消息造成越权删除他人会话的消息)。
        var tx = try zent.codegen.beginTx(schema.infos, self.client);
        defer tx.deinit();
        {
            const preds = tx.client.ai_session.predicates;
            var d = tx.client.ai_session.Delete();
            defer d.deinit();
            _ = try d.Where(.{preds.idEQ(.{ .int = id })});
            _ = try d.Where(.{preds.user_idEQ(.{ .int = user_id })});
            _ = try d.Where(.{preds.tenant_idEQ(.{ .int = tenant_id })});
            const removed = try d.Exec();
            if (removed == 0) return false; // defer tx.deinit() → ROLLBACK

            const mpreds = tx.client.ai_message.predicates;
            var dm = tx.client.ai_message.Delete();
            defer dm.deinit();
            _ = try dm.Where(.{mpreds.session_idEQ(.{ .int = id })});
            _ = try dm.Exec();
        }
        try tx.commit();
        return true;
    }

    pub fn addMessage(self: *SessionStore, session_id: i64, role: []const u8, content: []const u8, reasoning: []const u8, now: i64) !i64 {
        var b = try self.client.ai_message.Create();
        defer b.deinit();
        _ = try b.setFieldValue("session_id", session_id);
        _ = try b.setFieldValue("role", role);
        _ = try b.setFieldValue("content", content);
        _ = try b.setFieldValue("reasoning_content", reasoning);
        _ = try b.setFieldValue("created_at", now);
        var row = try b.Save();
        defer zent.codegen.deinitEntity(infos, MessageInfo, &row, self.allocator);
        return row.id;
    }

    pub fn listMessages(self: *SessionStore, session_id: i64) !MessageListResult {
        const preds = self.client.ai_message.predicates;
        var q = self.client.ai_message.Query();
        defer q.deinit();
        _ = try q.Where(.{preds.session_idEQ(.{ .int = session_id })});
        _ = try q.OrderBy(&[_]zent.sql.Order{.{ .column = .{ .name = "created_at", .desc = false } }});
        var paged = try q.paged(1, 500);
        defer paged.deinit();
        var out = try self.allocator.alloc(MessageRow, paged.items.items.len);
        var n: usize = 0;
        errdefer {
            for (out[0..n]) |r| r.free(self.allocator);
            self.allocator.free(out);
        }
        for (paged.items.items) |e| {
            out[n] = try self.dupMessage(e);
            n += 1;
        }
        return .{ .items = out, .total = paged.total };
    }
};
