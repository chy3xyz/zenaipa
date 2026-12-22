//! Persistence for the governance subdomain.

const std = @import("std");
const zent = @import("zent");
const crud = zent.crud_helpers;
const model = @import("model.zig");
const schema = @import("../../../schema.zig");

const graph = zent.codegen.graph.buildGraph(&.{ model.AiApproval, model.AiRun });
pub const infos = graph.types;
pub const Client = schema.Client;
pub const ApprovalInfo = infos[0];
pub const RunInfo = infos[1];

pub const approval_infos = zent.codegen.graph.buildGraph(&.{model.AiApproval}).types;
pub const run_infos = zent.codegen.graph.buildGraph(&.{model.AiRun}).types;

pub const ApprovalRow = struct {
    id: i64,
    session_id: i64,
    requested_by: i64,
    skill_name: []const u8,
    args: []const u8,
    status: []const u8,
    approved_by: i64,
    approved_at: i64,
    created_at: i64,

    pub fn free(self: ApprovalRow, allocator: std.mem.Allocator) void {
        allocator.free(self.skill_name);
        allocator.free(self.args);
        allocator.free(self.status);
    }
};

pub const RunRow = struct {
    id: i64,
    session_id: i64,
    user_id: i64,
    tenant_id: i64,
    kind: []const u8,
    prompt: []const u8,
    model: []const u8,
    tokens_in: i64,
    tokens_out: i64,
    steps: i64,
    tool_calls: i64,
    tool_errors: i64,
    status: []const u8,
    err: []const u8,
    created_at: i64,

    pub fn free(self: RunRow, allocator: std.mem.Allocator) void {
        allocator.free(self.kind);
        allocator.free(self.prompt);
        allocator.free(self.model);
        allocator.free(self.status);
        allocator.free(self.err);
    }
};

pub const ApprovalListResult = struct {
    items: []ApprovalRow,
    total: i64,
    pub fn free(self: *ApprovalListResult, allocator: std.mem.Allocator) void {
        for (self.items) |r| r.free(allocator);
        allocator.free(self.items);
    }
};

pub const RunListResult = struct {
    items: []RunRow,
    total: i64,
    pub fn free(self: *RunListResult, allocator: std.mem.Allocator) void {
        for (self.items) |r| r.free(allocator);
        allocator.free(self.items);
    }
};

/// Daily token usage for quota checks (sum by user).
pub const QuotaAgg = struct {
    tokens_in: i64 = 0,
    tokens_out: i64 = 0,
};

pub const GovernanceStore = struct {
    allocator: std.mem.Allocator,
    client: Client,

    pub fn init(allocator: std.mem.Allocator, client: Client) GovernanceStore {
        return .{ .allocator = allocator, .client = client };
    }

    fn dupApproval(self: *GovernanceStore, e: anytype) !ApprovalRow {
        const skill_name = try self.allocator.dupe(u8, e.skill_name);
        errdefer self.allocator.free(skill_name);
        const args = try self.allocator.dupe(u8, e.args);
        errdefer self.allocator.free(args);
        const status = try self.allocator.dupe(u8, e.status);
        errdefer self.allocator.free(status);
        return .{
            .id = e.id,
            .session_id = e.session_id,
            .requested_by = e.requested_by,
            .skill_name = skill_name,
            .args = args,
            .status = status,
            .approved_by = e.approved_by,
            .approved_at = e.approved_at,
            .created_at = e.created_at orelse 0,
        };
    }

    fn dupRun(self: *GovernanceStore, e: anytype) !RunRow {
        const kind = try self.allocator.dupe(u8, e.kind);
        errdefer self.allocator.free(kind);
        const prompt = try self.allocator.dupe(u8, e.prompt);
        errdefer self.allocator.free(prompt);
        const model_name = try self.allocator.dupe(u8, e.model);
        errdefer self.allocator.free(model_name);
        const status = try self.allocator.dupe(u8, e.status);
        errdefer self.allocator.free(status);
        const err = try self.allocator.dupe(u8, e.err_msg);
        errdefer self.allocator.free(err);
        return .{
            .id = e.id,
            .session_id = e.session_id,
            .user_id = e.user_id,
            .tenant_id = e.tenant_id,
            .kind = kind,
            .prompt = prompt,
            .model = model_name,
            .tokens_in = e.tokens_in,
            .tokens_out = e.tokens_out,
            .steps = e.steps,
            .tool_calls = e.tool_calls,
            .tool_errors = e.tool_errors,
            .status = status,
            .err = err,
            .created_at = e.created_at orelse 0,
        };
    }

    pub fn createApproval(self: *GovernanceStore, session_id: i64, requested_by: i64, skill_name: []const u8, args: []const u8, now: i64) !i64 {
        var b = try self.client.ai_approval.Create();
        defer b.deinit();
        _ = try b.setFieldValue("session_id", session_id);
        _ = try b.setFieldValue("requested_by", requested_by);
        _ = try b.setFieldValue("skill_name", skill_name);
        _ = try b.setFieldValue("args", args);
        _ = try b.setFieldValue("status", "pending");
        _ = try b.setFieldValue("approved_by", 0);
        _ = try b.setFieldValue("approved_at", 0);
        _ = try b.setFieldValue("created_at", now);
        var row = try b.Save();
        defer zent.codegen.deinitEntity(infos, ApprovalInfo, &row, self.allocator);
        return row.id;
    }

    pub fn listApprovals(self: *GovernanceStore, status: ?[]const u8, page: usize, page_size: usize) !ApprovalListResult {
        var preds_buf: [1]zent.sql.Predicate = undefined;
        var n_preds: usize = 0;
        if (status) |s| {
            if (s.len > 0) {
                preds_buf[n_preds] = self.client.ai_approval.predicates.statusEQ(.{ .string = s });
                n_preds += 1;
            }
        }
        var result = try crud.paginatedWithOptions(self.client.ai_approval, preds_buf[0..n_preds], .{ .sort_col = "created_at", .desc = true }, page, page_size);
        defer result.deinit(infos, ApprovalInfo, self.allocator);
        var out = try self.allocator.alloc(ApprovalRow, result.items.items.len);
        var n: usize = 0;
        errdefer {
            for (out[0..n]) |r| r.free(self.allocator);
            self.allocator.free(out);
        }
        for (result.items.items) |e| {
            out[n] = try self.dupApproval(e);
            n += 1;
        }
        return .{ .items = out, .total = result.total };
    }

    pub fn getApproval(self: *GovernanceStore, id: i64) !?ApprovalRow {
        const preds = self.client.ai_approval.predicates;
        var q = self.client.ai_approval.Query();
        defer q.deinit();
        _ = try q.Where(.{preds.idEQ(.{ .int = id })});
        _ = q.Limit(1);
        var rows = try q.All();
        defer {
            for (rows.items) |*e| zent.codegen.deinitEntity(infos, ApprovalInfo, e, self.allocator);
            rows.deinit();
        }
        if (rows.items.len == 0) return null;
        return try self.dupApproval(rows.items[0]);
    }

    /// 乐观锁:仅当仍为 pending 时更新,返回受影响行数(0 = 已被并发处理)。
    pub fn resolveApproval(self: *GovernanceStore, id: i64, status: []const u8, approved_by: i64, now: i64) !usize {
        const preds = self.client.ai_approval.predicates;
        var upd = self.client.ai_approval.Update();
        defer upd.deinit();
        _ = try upd.setFieldValue("status", status);
        _ = try upd.setFieldValue("approved_by", approved_by);
        _ = try upd.setFieldValue("approved_at", now);
        _ = try upd.Where(.{preds.idEQ(.{ .int = id })});
        _ = try upd.Where(.{preds.statusEQ(.{ .string = "pending" })});
        return try upd.Save();
    }

    pub fn createRun(self: *GovernanceStore, session_id: i64, user_id: i64, tenant_id: i64, kind: []const u8, prompt: []const u8, model_name: []const u8, tokens_in: i64, tokens_out: i64, steps: i64, tool_calls: i64, tool_errors: i64, status: []const u8, err: []const u8, now: i64) !i64 {
        var b = try self.client.ai_run.Create();
        defer b.deinit();
        _ = try b.setFieldValue("session_id", session_id);
        _ = try b.setFieldValue("user_id", user_id);
        _ = try b.setFieldValue("tenant_id", tenant_id);
        _ = try b.setFieldValue("kind", kind);
        _ = try b.setFieldValue("prompt", prompt);
        _ = try b.setFieldValue("model", model_name);
        _ = try b.setFieldValue("tokens_in", tokens_in);
        _ = try b.setFieldValue("tokens_out", tokens_out);
        _ = try b.setFieldValue("steps", steps);
        _ = try b.setFieldValue("tool_calls", tool_calls);
        _ = try b.setFieldValue("tool_errors", tool_errors);
        _ = try b.setFieldValue("status", status);
        _ = try b.setFieldValue("err_msg", err);
        _ = try b.setFieldValue("created_at", now);
        var row = try b.Save();
        defer zent.codegen.deinitEntity(infos, RunInfo, &row, self.allocator);
        return row.id;
    }

    pub fn listRuns(self: *GovernanceStore, user_id: ?i64, page: usize, page_size: usize) !RunListResult {
        var preds_buf: [1]zent.sql.Predicate = undefined;
        var n_preds: usize = 0;
        if (user_id) |uid| {
            preds_buf[n_preds] = self.client.ai_run.predicates.user_idEQ(.{ .int = uid });
            n_preds += 1;
        }
        var result = try crud.paginatedWithOptions(self.client.ai_run, preds_buf[0..n_preds], .{ .sort_col = "created_at", .desc = true }, page, page_size);
        defer result.deinit(infos, RunInfo, self.allocator);
        var out = try self.allocator.alloc(RunRow, result.items.items.len);
        var n: usize = 0;
        errdefer {
            for (out[0..n]) |r| r.free(self.allocator);
            self.allocator.free(out);
        }
        for (result.items.items) |e| {
            out[n] = try self.dupRun(e);
            n += 1;
        }
        return .{ .items = out, .total = result.total };
    }

    pub fn runCountForUser(self: *GovernanceStore, user_id: i64, since: i64) !i64 {
        const preds = self.client.ai_run.predicates;
        return try crud.count(self.client.ai_run, .{
            preds.user_idEQ(.{ .int = user_id }),
            preds.created_atGTE(.{ .int = since }),
        });
    }

    /// Sum of tokens consumed by `user_id` since `since` (daily quota).
    /// zent v0.34 `SumOrZero`:空窗口(无任何 run)时 COALESCE 回 0。
    pub fn quotaForUser(self: *GovernanceStore, user_id: i64, since: i64) !QuotaAgg {
        const preds = self.client.ai_run.predicates;
        var q = self.client.ai_run.Query();
        defer q.deinit();
        _ = try q.Where(.{preds.user_idEQ(.{ .int = user_id })});
        _ = try q.Where(.{preds.created_atGTE(.{ .int = since })});
        return .{
            .tokens_in = @intFromFloat(try q.SumOrZero("tokens_in")),
            .tokens_out = @intFromFloat(try q.SumOrZero("tokens_out")),
        };
    }
};
