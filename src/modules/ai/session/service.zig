//! Session subdomain service: session and message reads and writes.

const persist = @import("persistence.zig");

pub const SessionRow = persist.SessionRow;
pub const MessageRow = persist.MessageRow;
pub const SessionListResult = persist.SessionListResult;
pub const MessageListResult = persist.MessageListResult;

pub const SessionService = struct {
    store: *persist.SessionStore,

    pub fn init(store: *persist.SessionStore) SessionService {
        return .{ .store = store };
    }

    pub fn createSession(self: *SessionService, user_id: i64, tenant_id: i64, title: []const u8, now: i64) !i64 {
        return self.store.createSession(user_id, tenant_id, title, now);
    }

    pub fn listSessions(self: *SessionService, user_id: i64, tenant_id: i64, page: usize, page_size: usize) !SessionListResult {
        return self.store.listSessions(user_id, tenant_id, page, page_size);
    }

    pub fn getSession(self: *SessionService, id: i64, user_id: i64, tenant_id: i64) !?SessionRow {
        return self.store.getSession(id, user_id, tenant_id);
    }

    pub fn touchSession(self: *SessionService, id: i64, user_id: i64, tenant_id: i64, now: i64) !void {
        return self.store.touchSession(id, user_id, tenant_id, now);
    }

    pub fn deleteSession(self: *SessionService, id: i64, user_id: i64, tenant_id: i64) !bool {
        return self.store.deleteSession(id, user_id, tenant_id);
    }

    pub fn addMessage(self: *SessionService, session_id: i64, role: []const u8, content: []const u8, reasoning: []const u8, now: i64) !i64 {
        return self.store.addMessage(session_id, role, content, reasoning, now);
    }

    pub fn listMessages(self: *SessionService, session_id: i64) !MessageListResult {
        return self.store.listMessages(session_id);
    }
};
