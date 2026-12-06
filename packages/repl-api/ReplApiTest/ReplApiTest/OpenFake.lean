import ReplApiTest.Check
import ReplApiTest.OpenFake

/-!
# Model tests: `ReplApiTest/OpenFake.lean`

`openFakeChecks`: the open fake's bookkeeping of a buffer, pure
(`OpenFake.Opened`): a first input waits for the start and is ordered once
it answers; a send with the session idle is ordered at once, and one
mid-turn queued and ordered once the turn ends, once; a refused input
idles the buffer; a send once the session has ended is refused; and a
buffer's record reads back from its arguments as itself. The test
driver's root, `ReplApiTest/Model.lean`, runs them.
-/

namespace ReplApiTest

open ReplApi
open ReplApiTest.OpenFake

/-- A request with a first input. -/
def openWithInput : Open :=
  { backend := "fake-agent", context := .workspace "/work/example", input := some "first" }

/-- The checks of the open fake's bookkeeping. -/
def openFakeChecks : List Check :=
  [{  name := "a first input waits for the start, and is ordered once the start answers, once"
      run := do
        let opening := Opened.opening 3 openWithInput
        let (waiting, early) := opening.advance
        let (started, now) := opening.started 1
        let (again, twice) := started.advance
        saw
            (early.isNone && now == some "first" && twice.isNone && waiting.queued == #["first"] &&
              again.busy)
            s!"{early} {now} {twice}" },
    { name :=
        "a send with the session idle is ordered at once; one mid-turn is queued and ordered once the turn ends, once"
      run := do
        let (idle, _) := (Opened.opening 3 { openWithInput with input := none }).started 1
        let sent := idle.send "one"
        let ordered := sent.toOption.bind (·.2)
        let mid := sent.toOption.map (·.1) |>.getD idle
        let queued := mid.send "two"
        let held := queued.toOption.bind (·.2)
        let midQueued := queued.toOption.map (·.1) |>.getD mid
        let (streaming, during) := midQueued.applied #[.turnStarted]
        let (ended, after) := streaming.applied #[.turnEnded .completed]
        let (_, more) := ended.applied #[.turnStarted, .turnEnded .completed]
        saw
            (ordered == some "one" && held.isNone && during.isNone && after == some "two" &&
              more.isNone &&
              ended.queued.isEmpty)
            s!"{ordered} {held} {during} {after} {more}" },
    { name := "a refused input idles the buffer, and a send once the session has ended is refused"
      run := do
        let (busy, _) := (Opened.opening 3 openWithInput).started 1
        let refused := busy.ordered (.input "first") false
        let (ended, _) := refused.applied #[.ended .stopped]
        let late := ended.send "late"
        saw (busy.busy && !refused.busy && ended.ended && (late matches .error _))
            s!"{repr refused}" },
    { name := "a buffer's record reads back from its arguments as itself"
      run := do
        let (opened, _) := (Opened.opening 3 openWithInput).started 1
        let record := { opened with queued := #["a", "b"] }
        let back := Opened.ofArguments? record.toArguments
        saw (back == some record) (repr back).pretty }]

end ReplApiTest
