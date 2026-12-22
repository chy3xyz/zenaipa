//! Provider subdomain schema: OpenAI-compatible endpoints and encrypted keys.

const zent = @import("zent");
const field = zent.core.field;
const Schema = zent.core.schema.Schema;

/// OpenAI-compatible provider configuration (admin-managed; keys encrypted).
pub const AiProvider = Schema("AiProvider", .{
    .fields = &.{
        field.String("name").Unique(),
        field.String("endpoint"),
        field.String("api_keys_encrypted").Default(""),
        field.String("models").Default(""),
        field.String("fallback_providers").Default(""),
        field.Bool("enabled").Default(true),
    },
    .mixins = &.{zent.core.mixin.TimeMixin},
});
