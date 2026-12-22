//! ZigModu module `ai` — agentic assistant over platform skills.
const zmodu = @import("zmodu");

pub const info = zmodu.api.Module{
    .name = "ai",
    .description = "agentic assistant: providers, skills, chat, approvals, workflow",
    .dependencies = &.{ "user", "task", "audit", "tenant", "notify" },
    .is_internal = false,
    .domains = &.{
        .{
            .name = "provider",
            .path = "provider",
            .public = &.{ "service.zig", "model.zig" },
            .owns = &.{"AiProvider"},
        },
        .{
            .name = "session",
            .path = "session",
            .public = &.{ "service.zig", "model.zig" },
            .owns = &.{ "AiSession", "AiMessage" },
        },
        .{
            .name = "governance",
            .path = "governance",
            .public = &.{ "service.zig", "model.zig" },
            .owns = &.{ "AiApproval", "AiRun" },
        },
    },
};

pub fn init() !void {}
pub fn deinit() void {}
