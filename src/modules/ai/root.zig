//! Barrel re-exports for module `ai`.
//! `main` and tests construct subdomain stores through this barrel.
pub const model = @import("model.zig");
pub const service = @import("service.zig");
pub const api = @import("api.zig");
pub const module = @import("module.zig");

pub const provider_persistence = @import("provider/persistence.zig");
pub const session_persistence = @import("session/persistence.zig");
pub const governance_persistence = @import("governance/persistence.zig");
pub const provider_service = @import("provider/service.zig");
pub const session_service = @import("session/service.zig");
pub const governance_service = @import("governance/service.zig");

/// Migration graphs, kept under the names `main` and tests already use.
pub const persistence = struct {
    pub const provider_infos = provider_persistence.provider_infos;
    pub const session_infos = session_persistence.session_infos;
    pub const message_infos = session_persistence.message_infos;
    pub const approval_infos = governance_persistence.approval_infos;
    pub const run_infos = governance_persistence.run_infos;
    pub const ProviderStore = provider_persistence.ProviderStore;
    pub const SessionStore = session_persistence.SessionStore;
    pub const GovernanceStore = governance_persistence.GovernanceStore;
};
