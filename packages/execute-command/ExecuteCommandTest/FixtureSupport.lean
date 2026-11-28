import Editor.Test.Fixture.Support

/-!
# The command prompt's fixture support

What the package `execute-command` brings to the stepped fixture harness
of a set that holds it (`Editor.Test.Fixture.Support`,
`lean/Editor/Test/Fixture/Support.lean`): the setup of its fixture,
`tests/headless/command-prompt`. The package-set build finds this module by
its name and only the fixture harness's root imports it, handing `support`
to the harness after the core's setups (`fixturesRootSource` in
`lean/lakefile.lean`; `docs/dev-practices/headless-mode.md`, "How the gate
runs a fixture").

The fixture's prompt lists every registered command, and the gate runs it
on two sets that register different numbers of them: the default set's and
the fixture set's, which holds every default package and more. At or under
`Loop.inlineMatches` the loop matches the prompt inline, and above it in a
match job, `completion-match`, whose lines the output then holds. The
script's `join` after the typed text waits for that job, and for nothing
where none ran, so the scene it prints holds the listing either way; the
setup drops the `job ` lines, so the output is the same on both sets and
the expected file is the CLI's, which on the default set prints none.

Pinned by `ExecuteCommandTest.fixtureSupportChecks`
(`ExecuteCommandTest/ExecuteCommandTest/FixtureSupport.lean`).
-/

namespace ExecuteCommandTest.FixtureSupport

open Editor.Test.Fixture

/-- The command prompt's fixture's script, from the repository's root. -/
def commandPromptScript : String :=
  "packages/execute-command/tests/headless/command-prompt/script"

/-- The setups of the package's fixtures, keyed by their scripts' paths
from the repository's root: the command prompt's drops its job lines. -/
def setups : Array (String × Setup) :=
  #[(commandPromptScript, { dropJobLines := true })]

/-- The package's fixture support: its setups. -/
def support : Support :=
  { name := "execute-command", setups }

end ExecuteCommandTest.FixtureSupport
