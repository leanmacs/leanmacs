import Editor
import Acp.Repl
open Editor

-- `claude-code-resumed`: acp's REPL backend for Claude Code whose start
-- resumes the agent's session `sess-0001`, standing in for repl's own
-- resume route, which repl-mode phase 6 adds.
def setup : SetupM Unit := do
  let backend := Acp.Repl.backend "claude-code"
  Extension.add
    { backend with
      name := "claude-code-resumed"
      start := fun start => backend.start { start with resume := some "sess-0001" } }
