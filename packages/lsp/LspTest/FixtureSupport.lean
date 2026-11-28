import Editor.Test.Fixture.Support
import Lsp.Lean

/-!
# The fixture support of `lsp`

What `lsp` brings to the stepped fixture harness of a set that holds it
(`Editor.Test.Fixture.Support`, `lean/Editor/Test/Fixture/Support.lean`):
the setup of its server-table fixture (`tests/headless/server-table/`),
whose git answers as outside a repository in the run's working directory,
`/work/lean`, which holds `lakefile.lean`, Lean's root marker, and
`taplo.toml`, the root marker of the TOML server the fixture's config
registers, beside `Main.lean` and `notes.toml`; and whose servers' children
are the process fake's, started with exactly the commands the session job
starts there (Lean's `lake serve`, `Lsp.leanServer.command`, and config's
`taplo lsp stdio`), each paused for ever, as a server lives until it is
ended. The session's service is `lsp-api`'s support's fake. The
package-set build finds this module by its name and only the fixture
harness's root imports it.
-/

namespace LspTest.FixtureSupport

open Editor
open Editor.Test.Fixture

/-- The server-table fixture's script, from the repository's root. -/
def serverTableScript : String :=
  "packages/lsp/tests/headless/server-table/script"

/-- A server's child of the server-table fixture, paused for ever. -/
def childOf (command : Process.Command) : Process.StreamScript :=
  { command, steps := #[.pause 1000000000] }

/-- The command the fixture's config registers for TOML, run in the
working directory. -/
def tomlCommand : Process.Command :=
  { program := "taplo", arguments := #["lsp", "stdio"], directory := defaultWorkingDirectory }

/-- The setup of the server-table fixture. -/
def support : Support :=
  { name := "lsp"
    setups :=
      #[(serverTableScript,
          { processes :=
              { gitOutside defaultWorkingDirectory with
                streams :=
                  #[childOf (Lsp.leanServer.command defaultWorkingDirectory), childOf tomlCommand] }
            workingEntries := #["lakefile.lean", "taplo.toml", "Main.lean", "notes.toml"] })] }

end LspTest.FixtureSupport
