import Editor.Test.Fixture.Support
import ReplApiTest.Fake.Service
import ReplApiTest.ReplApi.Backend

/-!
# The fixture support of `repl-fakes`

What `repl-fakes` brings to the stepped fixture harness of a set that holds
it (`Editor.Test.Fixture.Support`, `lean/Editor/Test/Fixture/Support.lean`):
repl-api's fake service, `repl-fake`, made afresh for each run
(`ReplApiTest.Fake.fresh`), whose `fake-lean` plays `lines` and whose
`fake-agent` plays repl-api's `echo`. So a fixture's REPL session runs on
the fake as a stepped check's does, and its turn streams a row a step. The
package-set build finds this module by its name and only the fixture
harness's root imports it, so no editor links the fake service.
-/

namespace ReplFakesTest.FixtureSupport

open ReplApi
open ReplApiTest

/-- `lines`: an input's turn adds the output item `out-<turn>`, `line 1`,
then appends `line 2` and `line 3`, one a step, and ends on the step
after. -/
def lines : Fake.Script where
  onInput turn _ :=
    let id := s!"out-{turn}"
    [#[.turnStarted, .add (Fake.plainItem id .output "line 1\n")], #[.append id "line 2\n"],
      #[.append id "line 3\n"], #[.turnEnded .completed]]

/-- The scripts the fake plays, by backend. -/
def scripts : Array (String × Fake.Script) :=
  #[(fakeLean.name, lines), (fakeAgent.name, Fake.echo)]

/-- The fake of `repl-fake`, over `scripts`, for each run. -/
def support : Editor.Test.Fixture.Support :=
  { name := "repl-fakes", fakes := #[Fake.fresh scripts] }

end ReplFakesTest.FixtureSupport
