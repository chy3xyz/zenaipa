//! AI schema re-exports. Each subdomain owns its tables; the application
//! schema graph imports this composition file.

const provider = @import("provider/model.zig");
const session = @import("session/model.zig");
const governance = @import("governance/model.zig");

pub const AiProvider = provider.AiProvider;
pub const AiSession = session.AiSession;
pub const AiMessage = session.AiMessage;
pub const AiApproval = governance.AiApproval;
pub const AiRun = governance.AiRun;
