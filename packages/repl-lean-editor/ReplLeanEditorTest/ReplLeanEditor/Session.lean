import ReplLeanEditor.Session
import ReplLeanEditorTest.Check

/-!
# Tests: `ReplLeanEditor/Session.lean`

`sessionChecks`: each rule of a session of the backend `lean-editor`, one
check a rule, on its pure transitions. The test driver
(`ReplLeanEditorTest/Model.lean`) runs them.
-/

namespace ReplLeanEditorTest

open ReplLeanEditor
open Editor

/-- The slot numbered `number`. -/
def slot (number : Nat) : Evaluation.Slot :=
  { number }

/-- A fresh session 1 on slot 1, of generation 1. -/
def fresh : Session :=
  Session.new 1 (slot 1) 1

/-- A message of `severity` at `line` and `column` saying `text`. -/
def said (severity : Evaluation.Severity) (line column : Nat) (text : String) :
    Evaluation.Message :=
  { severity, line, column, text }

/-- `session` given `text`, or the session unchanged and no step when it is
refused. -/
def given (session : Session) (text : String) : Session × Step :=
  match session.input text with
  | .ok result => result
  | .error _ => (session, {})

/-- The plain item `id` of `kind` holding `text`, added. -/
def added (id : String) (kind : ReplApi.Kind) (text : String) : ReplApi.Event :=
  .add { id, kind, content := .plain text }

/-- `session` with its input `text` taken as turn 1 and begun with the
generation unchanged. -/
def begun (text : String) : Session :=
  ((given fresh text).1.begin 1 1).1

/-- The checks of a session's rules. -/
def sessionChecks : List Check :=
  [{  name := "an input starts its turn at once and is evaluated now when nothing is out, as turn 1"
      run := do
        let (session, step) := given fresh "#eval 1"
        saw
            (session.queue == #[.turnStarted] && step == { evaluate := some (1, "#eval 1") } &&
              session.out == some 1)
            s!"{repr session.queue}, {repr step}" },
    { name :=
        "an input while a turn is in flight is refused, and one after the end is refused as ended"
      run := do
        let (session, _) := given fresh "a"
        let inFlight := session.input "b"
        let (stopped, _) := fresh.stop
        let afterEnd := stopped.input "c"
        saw
            ((match inFlight with
              | .error (.refused _) => true
              | _ => false) &&
              match afterEnd with
              | .error .ended => true
              | _ => false)
            s!"{repr (inFlight.map (·.2))}, {repr (afterEnd.map (·.2))}" },
    { name :=
        "at most one evaluation is out: an input whose turn starts while one is out waits, and is handed on when it settles"
      run := do
        let (session, _) := given fresh "slow"
        let session := session.interrupt
        let (session, waiting) := given session "next"
        let (session, settled) := session.settle 1 (.ran #[] (slot 2) false)
        saw
            (waiting == {} && session.waiting.isNone && settled.evaluate == some (2, "next") &&
              settled.release == #[slot 2] &&
              session.out == some 2)
            s!"{repr waiting}, {repr settled}" },
    { name := "a begin with the generation unchanged runs on the session's slot"
      run := do
        let (session, _) := given fresh "x"
        let (_, step) := session.begin 1 1
        saw (step == { run := some (slot 1) }) s!"{repr step}" },
    { name :=
        "a begin with another generation starts afresh first; the start keeps the new slot and generation, releases the old slot and makes the note the turn's first item"
      run := do
        let (session, _) := given fresh "x"
        let (session, begun) := session.begin 1 2
        let (session, restarted) := session.restarted 1 (.ok { slot := slot 5, generation := 2 })
        saw
            (begun == { restart := true } &&
              restarted == { release := #[slot 1], run := some (slot 5) } &&
              session.slot == slot 5 &&
              session.generation == 2 &&
              session.queue == #[.turnStarted, added "1/1" .note reloadNote])
            s!"{repr begun}, {repr restarted}, {repr session.queue}" },
    { name :=
        "a restart the port refuses ends the turn failed with its words, and keeps the old slot"
      run := do
        let (session, _) := given fresh "x"
        let (session, _) := session.begin 1 2
        let (session, step) := session.restarted 1 (.error "no config environment yet")
        saw
            (step == {} && session.slot == slot 1 &&
              session.queue == #[.turnStarted, .turnEnded (.failed "no config environment yet")])
            s!"{repr step}, {repr session.queue}" },
    { name :=
        "an outcome with no error keeps its after slot and releases the old one; information is output, a warning a diagnostic at its line and column, and the turn ends completed"
      run := do
        let session := begun "#eval 2"
        let (session, step) :=
          session.settle 1
            (.ran #[said .information 1 0 "2", said .warning 2 4 "careful"] (slot 2) false)
        saw
            (step == { release := #[slot 1] } && session.slot == slot 2 &&
              session.queue ==
                #[.turnStarted, added "1/1" .output "2", added "1/2" (.diagnostic 2 4) "careful",
                  .turnEnded .completed])
            s!"{repr step}, {repr session.queue}" },
    { name :=
        "an outcome with an error keeps the old slot and releases its after slot, and the turn ends failed, the environment unchanged"
      run := do
        let session := begun "def b : Nat := \"x\""
        let (session, step) := session.settle 1 (.ran #[said .error 1 15 "mismatch"] (slot 2) false)
        saw
            (step == { release := #[slot 2] } && session.slot == slot 1 &&
              session.queue ==
                #[.turnStarted, added "1/1" (.diagnostic 1 15) "mismatch",
                  .turnEnded (.failed didNotElaborate)])
            s!"{repr step}, {repr session.queue}" },
    { name := "a run the port refuses ends the turn failed with its words"
      run := do
        let session := begun "x"
        let (session, step) := session.settle 1 (.refused "no slot 1")
        saw (step == {} && session.queue == #[.turnStarted, .turnEnded (.failed "no slot 1")])
            s!"{repr step}, {repr session.queue}" },
    { name :=
        "an outcome with a program is handed over with the turn live, and its printed value is a result that ends the turn completed"
      run := do
        let session := begun "editor"
        let (session, step) := session.settle 1 (.ran #[] (slot 2) true)
        let live := session.live
        let session := session.result 1 (.ok (some "notes.txt"))
        saw
            (step == { release := #[slot 1], handOver := true } && live == some 1 &&
              session.queue ==
                #[.turnStarted, added "1/1" .result "notes.txt", .turnEnded .completed])
            s!"{repr step}, {repr session.queue}" },
    { name :=
        "a program that prints nothing ends the turn with no item, and one refused is an error item and a failed turn"
      run := do
        let (quiet, _) := (begun "unit").settle 1 (.ran #[] (slot 2) true)
        let quiet := quiet.result 1 (.ok none)
        let (refused, _) := (begun "refused").settle 1 (.ran #[] (slot 2) true)
        let refused := refused.result 1 (.error "no such text")
        saw
            (quiet.queue == #[.turnStarted, .turnEnded .completed] &&
              refused.queue ==
                #[.turnStarted, added "1/1" .error "no such text",
                  .turnEnded (.failed "no such text")])
            s!"{repr quiet.queue}, {repr refused.queue}" },
    { name :=
        "an interrupt ends the turn at once; the outcome that settles after it adds no event and releases its after slot, and its result is dropped"
      run := do
        let session := (begun "slow").interrupt
        let ended := session.queue
        let (session, step) := session.settle 1 (.ran #[said .information 1 0 "late"] (slot 2) true)
        let session := session.result 1 (.ok (some "late"))
        saw
            (ended == #[.turnStarted, .turnEnded .interrupted] &&
              step == { release := #[slot 2] } &&
              session.queue == ended &&
              session.slot == slot 1 &&
              session.out.isNone)
            s!"{repr ended}, {repr step}, {repr session.queue}" },
    { name :=
        "a begin of a turn no longer in flight is dropped, and so is a restart's fresh slot, released"
      run := do
        let (session, _) := given fresh "x"
        let session := session.interrupt
        let (session, begun') := session.begin 1 2
        let (_, restarted) := session.restarted 1 (.ok { slot := slot 7, generation := 2 })
        saw (begun' == {} && restarted == { release := #[slot 7] })
            s!"{repr begun'}, {repr restarted}" },
    { name :=
        "a stop ends a turn in flight interrupted, then the session, and hands back its slot; an outcome out then releases its after slot and adds no event"
      run := do
        let session := begun "slow"
        let (session, stopped) := session.stop
        let (session, settled) := session.settle 1 (.ran #[] (slot 2) false)
        let (again, twice) := session.stop
        saw
            (stopped == { release := #[slot 1] } && settled == { release := #[slot 2] } &&
              session.queue == #[.turnStarted, .turnEnded .interrupted, .ended .stopped] &&
              twice == {} &&
              again == session)
            s!"{repr stopped}, {repr settled}, {repr session.queue}" },
    { name := "item ids are <turn>/<n>, n from 1 in each turn"
      run := do
        let session := begun "a"
        let (session, _) :=
          session.settle 1
            (.ran #[said .information 1 0 "x", said .information 1 0 "y"] (slot 2) false)
        let (_, session) := session.take
        let (session, _) := given session "b"
        let (session, _) := session.begin 2 1
        let (session, _) := session.settle 2 (.ran #[said .information 1 0 "z"] (slot 3) false)
        saw (session.queue == #[.turnStarted, added "2/1" .output "z", .turnEnded .completed])
            s!"{repr session.queue}" },
    { name := "a take hands over every queued event, oldest first, and leaves none"
      run := do
        let (session, _) := given fresh "a"
        let (events, session) := session.take
        saw (events == #[.turnStarted] && session.queue.isEmpty) s!"{repr events}" }]

end ReplLeanEditorTest
