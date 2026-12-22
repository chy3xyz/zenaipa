//! Session subdomain schema: chat sessions and their messages.

const zent = @import("zent");
const field = zent.core.field;
const Schema = zent.core.schema.Schema;

/// A chat session owned by one user (tenant-scoped).
pub const AiSession = Schema("AiSession", .{
    .fields = &.{
        field.Int("user_id"),
        field.Int("tenant_id").Default(1),
        field.String("title").Default(""),
    },
    .mixins = &.{zent.core.mixin.TimeMixin},
});

/// One message in a session (role: user / assistant / tool).
pub const AiMessage = Schema("AiMessage", .{
    .fields = &.{
        field.Int("session_id"),
        field.String("role").Default("user"),
        field.String("content").Default(""),
        field.String("reasoning_content").Default(""),
    },
    .mixins = &.{zent.core.mixin.TimeMixin},
});
