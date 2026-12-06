import Editor.Test.AtPoint
import Editor.Test.Linked.Keys
import ReplTest.Linked.Support.Stage

/-!
# Linked tests: `Repl/Complete/Listed.lean`

`completionChecks`: completion at point in a REPL buffer's input region
(the at-point source `repl`, the jobs `repl-complete` and `repl-ask`), on
the stepped stage of `ReplTest/Linked/Support/Stage.lean` over repl-api's
fake, under the test scheme, each check handed the kit's at-point package
and the stage's at-point probe (`completionPackages`).

- **Criterion 5**: in `fake-agent`'s buffer over `slashes`, typing `/` in
  the region asks the backend once, `complete "/" 1`, with no key of
  completion pressed, and a silent session of the source `repl` lists
  `/review` and `/run` with their annotations; accepting `/review` leaves
  it in the region. The trigger is the registration's: in `fake-lean`'s
  buffer, which lists none, typing `/` asks nothing and opens no session.
- **Criterion 6**: with the cursor on the transcript, `at-point-complete`
  opens no session and asks nothing; in the region of a backend that
  answers no completion, it asks once and the session closes, saying
  `no completions`.

Each reads once the stage is at rest. None is of the wiring set: the root
runs them in a plain group.
-/

namespace ReplTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open ReplApi
open ReplApiTest

/-- The session at point, as `test-at-point-probe` says it. -/
def atPointProbe (session : Session) : IO String :=
  probed session atPointProbeName

/-- Puts the cursor at the region's end, presses the keys `text` names one by
one, and steps to rest. -/
def typedKeys (session : Session) (text : String) : IO Bool := do
  unless ← exStepped session s!"{cursorToRow} input" do
    return false
  session.pressKeys (keysOf text)
  discard <| session.handled
  session.step
  return true

/-- The checks of completion at point in the input region. -/
def completionChecks (context : HostContext) : List Check :=
  [{  name :=
        "phase 3 criterion 5: with the fake scripted to complete, typing its trigger / in the input region offers its candidates with their annotations, asked once, and accepting one puts it in the region"
      run :=
        withRepl context Fake.echo (agent := slashes) (extra := completionPackages)
          fun session fake => do
          unless ← openedRepl session "fake-agent" do
            return false
          unless ← typedKeys session "/" do
            return false
          let probe ← atPointProbe session
          let asks ← asksOf fake
          session.ask [.run Editor.Test.AtPoint.nextName]
          session.step
          session.ask [.run Editor.Test.AtPoint.returnName]
          session.step
          let input ← inputOf session
          saw
              (says probe "at-point: source repl; silent yes" &&
                says probe "rows [/review|/review|review a change, /run|/run|run a command]" &&
                asks == #[.complete "/" 1] &&
                says input "text [/review], ")
              s!"{probe}; {repr asks}; {input}" },
    { name :=
        "phase 3 criterion 5: the trigger comes from the backend's registration: typing / in fake-lean's region, which lists no trigger, asks nothing"
      run :=
        withRepl context slashes (extra := completionPackages) fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          unless ← typedKeys session "/" do
            return false
          let probe ← atPointProbe session
          let asks ← asksOf fake
          let input ← inputOf session
          saw (probe == "at-point: none" && asks.isEmpty && says input "text [/], ")
              s!"{probe}; {repr asks}; {input}" },
    { name :=
        "phase 3 criterion 6: in the transcript the completion source offers nothing and asks the backend nothing"
      run :=
        withRepl context Fake.echo (agent := slashes) (extra := completionPackages)
          fun session fake => do
          unless ← openedRepl session "fake-agent" do
            return false
          unless ← sent session "go" do
            return false
          stepTurn session fake (backend := fakeAgent.name)
          unless ← exStepped session s!"{cursorToRow} 0" do
            return false
          session.ask [.run Editor.Test.AtPoint.completeName]
          session.step
          let probe ← atPointProbe session
          saw (probe == "at-point: none" && (← asksOf fake).isEmpty)
              s!"{probe}; {repr (← asksOf fake)}" },
    { name :=
        "phase 3 criterion 6: in the region of a backend that answers no completion, the source asks once and the session closes saying no completions"
      run :=
        withRepl context Fake.echo (extra := completionPackages) fun session fake => do
          unless ← openedRepl session "fake-lean" do
            return false
          unless ← typed session "1 +" do
            return false
          session.ask [.run Editor.Test.AtPoint.completeName]
          session.step
          let echo ← echoed session
          let probe ← atPointProbe session
          let asks ← asksOf fake
          saw
              (probe == "at-point: none" && asks == #[.complete "1 +" 3] &&
                says echo Editor.Completion.AtPoint.noCompletions)
              s!"{probe}; {echo}; {repr asks}" }]

end ReplTest.Linked
