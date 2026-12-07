import Editor
import Repl
open Editor

-- The REPL, so `agent-start` opens the chat in a REPL buffer on acp's
-- backend for Claude Code, drawn by the default view (repl-mode phase 6).
-- `repl-status` says the focused REPL's status fields, which the REPL
-- keeps and draws no header for yet.
def setup : SetupM Unit :=
  commandWith "repl-status" fun call => do
    let some record ← Repl.ofBuffer? call.target.window.buffer | message "status: none"
    message
        s!"status: {", ".intercalate (record.status.toList.map fun field => s!"{field.name} {field.value}")}"
