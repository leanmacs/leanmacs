import ReplLeanProject.Session
import ReplLeanProjectTest.Check

/-!
# Tests: `ReplLeanProject/Session.lean`

`sessionChecks`: each rule of a session of the backend `lean-project`, one
check a rule, on its pure transitions, each with the trace that keeps it.
The test driver (`ReplLeanProjectTest/Model.lean`) runs them.
-/

namespace ReplLeanProjectTest

open ReplLeanProject
open ReplLeanProject.Protocol (Message Reply)

/-- The project directory of every session here. -/
def projectDir : String :=
  "/work/p"

/-- A fresh session 1 in `projectDir`. -/
def fresh : Session :=
  Session.new 1 projectDir

/-- `fresh` with its first child ready. -/
def readied : Session :=
  fresh.ready 1

/-- `session` given `text`, or unchanged when it is refused. -/
def given (session : Session) (text : String) : Session :=
  match session.input text with
  | .ok session => session
  | .error _ => session

/-- `session`'s take of `epoch`, and the session after it. -/
def took (session : Session) (epoch : Nat := 1) : Option Taken × Session :=
  session.take epoch

/-- `session` handed its held input by a take of `epoch`. -/
def handed (session : Session) (epoch : Nat := 1) : Session :=
  (session.take epoch).2

/-- `session`'s queue, drained. -/
def events (session : Session) : Array ReplApi.Event :=
  session.drain.1

/-- The plain item `id` of `kind` holding `text`, added. -/
def added (id : String) (kind : ReplApi.Kind) (text : String) : ReplApi.Event :=
  .add { id, kind, content := .plain text }

/-- A message of `severity` at `line` and `column` saying `text`. -/
def said (severity : Protocol.Severity) (line column : Nat) (text : String) : Message :=
  { severity, line, column, text }

/-- `session` with `text` given, handed to the child of `epoch` and
answered `reply`. -/
def turnOf (session : Session) (text : String) (reply : Except String Reply) (epoch : Nat := 1) :
    Session :=
  (handed (given session text) epoch).answered epoch reply

/-- The checks of a session's rules. -/
def sessionChecks : List Check :=
  [{  name := "an input starts its turn at once and is held for the child"
      run := do
        let session := given readied "#eval 1"
        saw
            (session.queue == #[.turnStarted] &&
              session.live == some { number := 1, input := "#eval 1" })
            s!"{repr session.queue}" },
    { name :=
        "an input while a turn is in flight is refused, and one after the end is refused as ended"
      run := do
        let inFlight := (given readied "a").input "b"
        let (stopped, _) := readied.stop
        let afterEnd := stopped.input "c"
        saw
            ((match inFlight with
              | .error (.refused _) => true
              | _ => false) &&
              (match afterEnd with
              | .error .ended => true
              | _ => false))
            "not refused" },
    { name :=
        "a take waits while the child starts or no input is held, and once ready hands the held input's command with no env, once"
      run := do
        let (starting, _) := took (given fresh "import Fixture")
        let (idle, _) := took readied
        let (first, after) := took (given readied "import Fixture")
        let (again, _) := took after
        saw
            (starting.isNone && idle.isNone &&
              first == some (.command "{\"cmd\":\"import Fixture\"}\n\n") &&
              again.isNone)
            s!"{repr first} {repr again}" },
    { name := "an input given while the child starts is handed once its probe is answered"
      run := do
        let session := given fresh "#eval 1"
        let (taken, _) := took (session.ready 1)
        saw (taken == some (.command "{\"cmd\":\"#eval 1\"}\n\n")) s!"{repr taken}" },
    { name :=
        "an answer with no error ends its turn completed, an info an output item, and the next input's command carries its env"
      run := do
        let session := turnOf readied "#eval 1" (.ok (.answered 4 #[said .info 1 0 "1"]))
        let (taken, _) := took (given session.drain.2 "#eval 2")
        saw
            (events session == #[.turnStarted, added "1/1" .output "1", .turnEnded .completed] &&
              taken == some (.command "{\"cmd\":\"#eval 2\",\"env\":4}\n\n"))
            s!"{repr (events session)} {repr taken}" },
    { name :=
        "a warning or an error is a diagnostic at its line and column; with an error the turn ends failed and the next command carries the env before it"
      run := do
        let first := turnOf readied "def x := 2" (.ok (.answered 1 #[]))
        let second :=
          turnOf first.drain.2 "#eval y\n#eval z"
            (.ok (.answered 2 #[said .warning 1 0 "careful", said .error 2 9 "unknown"]))
        let (taken, _) := took (given second.drain.2 "#eval x")
        saw
            (events second ==
                #[.turnStarted, added "2/1" (.diagnostic 1 0) "careful",
                  added "2/2" (.diagnostic 2 9) "unknown", .turnEnded (.failed didNotElaborate)] &&
              taken == some (.command "{\"cmd\":\"#eval x\",\"env\":1}\n\n"))
            s!"{repr (events second)} {repr taken}" },
    { name :=
        "the repl's refusal and a block that is not a reply are each an error item, the turn ends failed, and the env is kept"
      run := do
        let first := turnOf readied "def x := 2" (.ok (.answered 1 #[]))
        let refused := turnOf first.drain.2 "#eval x" (.ok (.refused "Unknown environment."))
        let garbled := turnOf refused.drain.2 "#eval x" (.error "not a reply")
        saw
            (events refused ==
                #[.turnStarted, added "2/1" .error "Unknown environment.",
                  .turnEnded (.failed "Unknown environment.")] &&
              events garbled ==
                #[.turnStarted, added "3/1" .error "not a reply",
                  .turnEnded (.failed "not a reply")] &&
              garbled.env == some 1)
            s!"{repr (events refused)} {repr (events garbled)}" },
    { name := "an answer of an earlier epoch, or with no turn handed, is dropped"
      run := do
        let stale := (handed (given readied "#eval 1")).answered 2 (.ok (.answered 1 #[]))
        let unhanded := (given readied "#eval 1").answered 1 (.ok (.answered 1 #[]))
        saw (events stale == #[.turnStarted] && events unhanded == #[.turnStarted])
            s!"{repr (events stale)} {repr (events unhanded)}" },
    { name :=
        "a child that fails before it is ready, before the first turn, ends the session with one error item naming the directory and saying to add the repl"
      run := do
        let session := fresh.childFailed 1 "lake's words"
        let words := didNotStart projectDir "lake's words"
        saw
            (events session == #[added "0/1" .error words, .ended (.failed words)] &&
              session.ended &&
              session.child == .gone &&
              (words.splitOn "/work/p").length > 1 &&
              (words.splitOn "leanprover-community/repl").length > 1)
            s!"{repr (events session)}" },
    { name :=
        "a child that fails with a turn in flight puts the words in that turn, which ends failed, then the session ends"
      run := do
        let session := (given fresh "import Fixture").childFailed 1 "lake's words"
        let words := didNotStart projectDir "lake's words"
        saw
            (events session ==
              #[.turnStarted, added "1/1" .error words, .turnEnded (.failed words),
                .ended (.failed words)])
            s!"{repr (events session)}" },
    { name :=
        "a ready child that ends between turns after the first ends the session with its words alone, and no restart"
      run := do
        let first := turnOf readied "#eval 1" (.ok (.answered 1 #[]))
        let session := first.drain.2.childFailed 1 "it exited with status 1"
        let words := lost projectDir "it exited with status 1"
        let (taken, _) := took session
        saw
            (events session == #[.ended (.failed words)] && taken == some .done &&
              session.begin 1 == none)
            s!"{repr (events session)}" },
    { name := "a failure of an earlier epoch is dropped"
      run := do
        let session := readied.childFailed 2 "late"
        saw (events session == #[] && !session.ended) s!"{repr (events session)}" },
    { name :=
        "an interrupt with a turn in flight ends it with the reset note then interrupted, raises the epoch, drops the env and says to start the new epoch's child"
      run := do
        let first := turnOf readied "def x := 2" (.ok (.answered 1 #[]))
        let (session, step) := (handed (given first.drain.2 "#eval 1")).interrupt
        saw
            (events session ==
                #[.turnStarted, added "2/1" .note (resetNote projectDir),
                  .turnEnded .interrupted] &&
              step == { start := some (2, projectDir) } &&
              session.epoch == 2 &&
              session.child == .starting &&
              session.env == none)
            s!"{repr (events session)} {repr step}" },
    { name :=
        "an interrupt resets a turn not yet handed to the child too, and with no turn in flight changes nothing"
      run := do
        let (unhanded, step) := (given fresh "#eval 1").interrupt
        let (idle, idleStep) := readied.interrupt
        saw
            (step == { start := some (2, projectDir) } && unhanded.epoch == 2 && idle == readied &&
              idleStep == {})
            s!"{repr step} {repr idleStep}" },
    { name :=
        "after an interrupt the old epoch's take is done and its answer dropped, and the next input goes to the new child with no env"
      run := do
        let first := turnOf readied "def x := 2" (.ok (.answered 1 #[]))
        let (reset, _) := (handed (given first.drain.2 "#eval 1")).interrupt
        let late := reset.drain.2.answered 1 (.ok (.answered 2 #[said .info 1 0 "1"]))
        let (oldTake, _) := took late 1
        let (newTake, _) := took (given (late.ready 2) "#eval 2") 2
        saw
            (events late == #[] && oldTake == some .done &&
              newTake == some (.command "{\"cmd\":\"#eval 2\"}\n\n"))
            s!"{repr (events late)} {repr oldTake} {repr newTake}" },
    { name :=
        "a stop ends a turn in flight interrupted, then the session, says to kill the child and start none; begin and take after it are done"
      run := do
        let (session, step) := (handed (given readied "#eval 1")).stop
        let (taken, _) := took session
        let (again, againStep) := session.stop
        saw
            (events session == #[.turnStarted, .turnEnded .interrupted, .ended .stopped] &&
              step == { kill := true } &&
              taken == some .done &&
              session.begin 1 == none &&
              again == session &&
              againStep == {})
            s!"{repr (events session)} {repr step}" },
    { name := "begin answers the directory for the current epoch and none for another"
      run := do
        saw (fresh.begin 1 == some projectDir && fresh.begin 2 == none) "begin" }]

end ReplLeanProjectTest
