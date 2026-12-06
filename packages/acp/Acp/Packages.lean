import Acp.Conversation
import Acp.Real
import Acp.Repl.Service
import Editor.Package

/-!
# The packages of the Lake package `acp`

One, `acp`, which brings the service `agents` (`agents-api`'s, over the
crate, `Acp.Real.service`), which the program's edge hands the job runner
(`Package.services`, `Headless.shipped`), and the service `acp-repl`
written in Lean (`Package.leanServices`, `Acp/Repl/Service.lean`), which
holds the sessions of its REPL backend and which each host makes over its
runner's completions, and registers the conversation
(`Acp.setup`, `Acp/Conversation.lean`): Claude Code's adapter at
`AgentsApi.Agent`, the default view at `AgentsApi.ConversationView`, the
default policy, which asks, at `AgentsApi.PermissionPolicy`, the session
and queue commands, their jobs, the conversation buffer's and the queue
buffer's modes, the closing hook and the ex names. A consumer reaches the service through
`agents-api`'s job wrappers (`AgentsApi.Job`), by the service's name, and
never imports this package (owner decision).

The module imports the Rust-backed binding, `Acp.Real`, so that the editor
of a set that holds this package links the binding, the package's glue and
the crate, and its link fails if the Rust archive does not hold the crate.
-/

namespace Acp

/-- The package `acp`. -/
def package : Editor.Package :=
  { name := "acp", setup := Acp.setup, services := #[Real.service]
    leanServices := #[Repl.Service.maker] }

/-- The packages of the Lake package `acp`: `acp`. -/
def packages : Array Editor.Package :=
  #[package]

end Acp
