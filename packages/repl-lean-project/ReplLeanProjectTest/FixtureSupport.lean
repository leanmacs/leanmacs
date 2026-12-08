import Editor.Test.Fixture.Support
import ReplLeanProjectTest.Support.Replies

/-!
# The fixture support of `repl-lean-project`

What `repl-lean-project` brings to the stepped fixture harness of a set
that holds it (`Editor.Test.Fixture.Support`,
`lean/Editor/Test/Fixture/Support.lean`): the setup of its project-eval
fixture (`tests/headless/project-eval/`), whose script's `@DIR@` is
`/fixture`, under which the checked-in Lake project `project/` is seeded;
whose git answers as outside a repository there; whose job lines are
dropped; and whose `lake env repl` in the project is the process fake's
scripted repl (`ReplLeanProjectTest/Support/Replies.lean`), started with
exactly the command the backend starts there
(`ReplLeanProject.command`), playing the replies a real one printed to the
probe, `import Fixture` and `#eval foo` (docs/design/repl.md, "The real
repl"). The package-set build finds this module by its name and only the
fixture harness's root imports it.
-/

namespace ReplLeanProjectTest.FixtureSupport

open Editor
open Editor.Test.Fixture
open ReplLeanProjectTest.Replies

/-- The project-eval fixture's script, from the repository's root. -/
def projectEvalScript : String :=
  "packages/repl-lean-project/tests/headless/project-eval/script"

/-- The fixture's project, from the repository's root. -/
def projectSource : String :=
  "packages/repl-lean-project/tests/headless/project-eval/project"

/-- Where the project is in the file fake's model. -/
def projectDirectory : String :=
  s!"{fixtureDirectory}/project"

/-- The setup of the project-eval fixture. -/
def support : Support :=
  { name := "repl-lean-project"
    setups :=
      #[(projectEvalScript,
          { directory := some fixtureDirectory, seeds := #[.tree projectSource projectDirectory]
            dropJobLines := true
            processes :=
              { gitOutside projectDirectory with
                streams :=
                  #[answering projectDirectory #[probeReply, importReply, evalFooReply]] } })] }

end ReplLeanProjectTest.FixtureSupport
