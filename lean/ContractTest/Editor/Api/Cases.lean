import ContractTest.Check
import ContractTest.Support.Displays
import Editor.Api.Cases
import Editor.Clipboard
import Editor.Command
import Editor.Command.Real
import Editor.Display.Recorder
import Editor.Ffi.Document
import Editor.Ffi.Snapshot
import Editor.SyntaxTree
import Editor.Test.Linked.Jobs
import Editor.Text
import Editor.Text.Real
import Editor.Watch

/-!
# Contract tests: `Editor/Api/Cases.lean`

The tests of `Editor/Api/Cases.lean`: `apiFailures`, the cases of the editor API
against the real text binding. The root module `ContractTest` runs them; its
module doc says what each shows.
-/

namespace ContractTest

open Editor

/-- What must hold of the library's objects once the cases of the editor API
have run. -/
def apiLeakName : String :=
  "the cases of the editor API leave nothing behind: each table is dropped with its case, and the library holds the documents and the snapshots it held before"

/-- The names of the cases of the editor API (`Editor/Api/Cases.lean`) that
do not hold of the real text binding, each played from a table with no
texts, with a recorder over that table as the display and nothing watched.
`apiLeakName` is among them if the library then holds more documents or
snapshots than before, once the frees of what the cases dropped are waited
for. `cases` are the cases played, all of them by default, and `during`
runs once after the counts before are read and before the cases are played:
for a check that frees a snapshot there. -/
def apiFailures (cases := ApiCases.cases) (during : IO Unit := pure ()) : IO (List String) := do
  let before := (← Ffi.Document.live, ← Ffi.Snapshot.live)
  during
  let failed ←
    ApiCases.failures
        (fun play => do
          let table ← Snapshots.new
          return (← play.runReal (.over table) (← recorderOf table).handle).1)
        cases
  -- The live documents and snapshots are freed by finalisers on other
  -- threads: each is waited for on the frees themselves (`awaitLive`),
  -- `patience` a hang guard, and the counts are read once then. Other
  -- checks' finalisers can only lower the counts, so each is judged as no
  -- more than before.
  let documentsFreed ← Ffi.Document.awaitLive before.1 Editor.Test.Linked.patience
  let snapshotsFreed ← Ffi.Snapshot.awaitLive before.2 Editor.Test.Linked.patience
  let after := (← Ffi.Document.live, ← Ffi.Snapshot.live)
  let freed := documentsFreed && snapshotsFreed && after.1 <= before.1 && after.2 <= before.2
  return failed.map (s!"the real text binding: {·}") ++
      if freed then []
      else
        [s!"{apiLeakName} ({before.1} documents and {before.2} snapshots before, {after.1} and {after.2} after)"]

/-- The checks of `apiFailures`' judgement of the library's counts: a
snapshot an earlier check held, freed while the cases are played, is no leak
of theirs. -/
def apiLeakChecks : List Check :=
  [{  name :=
        "a snapshot held across the editor API cases' baseline read and freed while they are played is no leak: the live count ends below the baseline, and apiFailures names nothing"
      run := do
        let heldSnapshot ← IO.mkRef (some (← (← Ffi.Document.new "held").snapshot))
        let baseline ← Ffi.Snapshot.live
        let failed ← apiFailures (cases := ApiCases.cases.take 1) (during := heldSnapshot.set none)
        -- The count went below the baseline `apiFailures` read: the scenario
        -- was forced. Waited for on the free, `patience` a hang guard.
        return failed.isEmpty &&
            (← Ffi.Snapshot.awaitLive (baseline - 1) Editor.Test.Linked.patience) }]

end ContractTest
