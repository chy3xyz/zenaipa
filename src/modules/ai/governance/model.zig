//! Governance subdomain schema: human approvals and durable run records.

const zent = @import("zent");
const field = zent.core.field;
const Schema = zent.core.schema.Schema;

/// Human-in-the-loop approval queue for write skills (e.g. notify.send).
pub const AiApproval = Schema("AiApproval", .{
    .fields = &.{
        field.Int("session_id"),
        field.Int("requested_by"),
        field.String("skill_name").Default(""),
        field.String("args").Default(""),
        field.String("status").Default("pending"),
        field.Int("approved_by").Default(0),
        field.Int("approved_at").Default(0),
    },
    .mixins = &.{zent.core.mixin.TimeMixin},
});

/// Durable record of every agent/workflow run (metrics & audit).
pub const AiRun = Schema("AiRun", .{
    .fields = &.{
        field.Int("session_id").Default(0),
        field.Int("user_id"),
        field.Int("tenant_id").Default(1),
        field.String("kind").Default("chat"),
        field.String("prompt").Default(""),
        field.String("model").Default(""),
        field.Int("tokens_in").Default(0),
        field.Int("tokens_out").Default(0),
        // zmodu v0.15.17 AgentMetrics.toStats() 快照增量(本次 run 的用量)。
        field.Int("steps").Default(0),
        field.Int("tool_calls").Default(0),
        field.Int("tool_errors").Default(0),
        field.String("status").Default("ok"),
        field.String("err_msg").Default(""),
    },
    .mixins = &.{zent.core.mixin.TimeMixin},
});
