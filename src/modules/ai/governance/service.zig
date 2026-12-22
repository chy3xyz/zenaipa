//! Governance subdomain service: approvals, run records, and quota counts.

const persist = @import("persistence.zig");

pub const ApprovalRow = persist.ApprovalRow;
pub const RunRow = persist.RunRow;
pub const ApprovalListResult = persist.ApprovalListResult;
pub const RunListResult = persist.RunListResult;
pub const QuotaAgg = persist.QuotaAgg;

pub const GovernanceService = struct {
    store: *persist.GovernanceStore,

    pub fn init(store: *persist.GovernanceStore) GovernanceService {
        return .{ .store = store };
    }

    pub fn createApproval(self: *GovernanceService, session_id: i64, requested_by: i64, skill_name: []const u8, args: []const u8, now: i64) !i64 {
        return self.store.createApproval(session_id, requested_by, skill_name, args, now);
    }

    pub fn listApprovals(self: *GovernanceService, status: ?[]const u8, page: usize, page_size: usize) !ApprovalListResult {
        return self.store.listApprovals(status, page, page_size);
    }

    pub fn getApproval(self: *GovernanceService, id: i64) !?ApprovalRow {
        return self.store.getApproval(id);
    }

    pub fn resolveApproval(self: *GovernanceService, id: i64, status: []const u8, approved_by: i64, now: i64) !usize {
        return self.store.resolveApproval(id, status, approved_by, now);
    }

    pub fn createRun(self: *GovernanceService, session_id: i64, user_id: i64, tenant_id: i64, kind: []const u8, prompt: []const u8, model_name: []const u8, tokens_in: i64, tokens_out: i64, steps: i64, tool_calls: i64, tool_errors: i64, status: []const u8, err: []const u8, now: i64) !i64 {
        return self.store.createRun(session_id, user_id, tenant_id, kind, prompt, model_name, tokens_in, tokens_out, steps, tool_calls, tool_errors, status, err, now);
    }

    pub fn listRuns(self: *GovernanceService, user_id: ?i64, page: usize, page_size: usize) !RunListResult {
        return self.store.listRuns(user_id, page, page_size);
    }

    pub fn runCountForUser(self: *GovernanceService, user_id: i64, since: i64) !i64 {
        return self.store.runCountForUser(user_id, since);
    }

    pub fn quotaForUser(self: *GovernanceService, user_id: i64, since: i64) !QuotaAgg {
        return self.store.quotaForUser(user_id, since);
    }
};
