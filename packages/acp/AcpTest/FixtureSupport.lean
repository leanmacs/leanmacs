import Acp.ClaudeCode
import Editor.Test.Fixture.Support

/-!
# The fixture support of `acp`

What `acp` brings to the stepped fixture harness of a set that holds it
(`Editor.Test.Fixture.Support`, `lean/Editor/Test/Fixture/Support.lean`):
the setup of its conversation fixture (`tests/headless/conversation/`) and
of its REPL fixtures (`tests/headless/repl-*/`, a REPL buffer on acp's
backend), each of whose git answers as outside a repository in the run's working directory,
`/work/lean`, which is a workspace by its marker `lakefile.lean` and holds
`notes.txt`, the file the fixture opens, and whose
agent's child is the process fake's, started with exactly the command the
session job starts (`Acp.claudeCode.command`) and paused for ever, as an
agent lives until it is ended. The session's service is `agents-api`'s
support's fake. The file opened is a text file, of no language, so no
other package of the set follows it: in the fixture set, `lsp` would start
a Lean server for a shown `.lean` file. The package-set build finds this module by its name and
only the fixture harness's root imports it.
-/

namespace AcpTest.FixtureSupport

open Editor
open Editor.Test.Fixture

/-- The conversation fixture's script, from the repository's root. -/
def conversationScript : String :=
  "packages/acp/tests/headless/conversation/script"

/-- The agent's child of the conversation fixture, paused for ever. -/
def agentChild : Process.StreamScript :=
  { command := Acp.claudeCode.command defaultWorkingDirectory, steps := #[.pause 1000000000] }

/-- The REPL fixtures' scripts, from the repository's root: a REPL buffer
on acp's backend for Claude Code, answering, asking permission, interrupted
and resumed; and the chat on the REPL (repl-mode phase 6) under the Vim
scheme, queueing a prompt mid-turn, and closed then resumed. -/
def replScripts : Array String :=
  #["repl-reply", "repl-permission", "repl-interrupt", "repl-resume", "chat-vim", "chat-queue",
        "chat-resume"].map
    fun name => s!"packages/acp/tests/headless/{name}/script"

/-- The setup each fixture of acp's shares: git outside a repository, the
agent's child paused for ever, and the workspace's marker and `notes.txt`
in the working directory. -/
def setup : Setup :=
  { processes := { gitOutside defaultWorkingDirectory with streams := #[agentChild] }
    workingEntries := #["lakefile.lean", "notes.txt"] }

/-- The setups of the conversation fixture and the REPL fixtures. -/
def support : Support :=
  { name := "acp", setups := #[(conversationScript, setup)] ++ replScripts.map (·, setup) }

end AcpTest.FixtureSupport
