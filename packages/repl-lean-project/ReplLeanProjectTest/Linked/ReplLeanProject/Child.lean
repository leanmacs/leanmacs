import ReplLeanProject.Session
import ReplLeanProjectTest.Check
import ReplLeanProjectTest.Linked.Support.Stage
import ReplLeanProjectTest.Support.Replies

/-!
# Linked tests: `ReplLeanProject/Child.lean`, over a scripted repl

The job that owns a session's child, through jobs on a host stepped on the
check's thread over the file and process fakes
(`ReplLeanProjectTest/Linked/Support/Stage.lean`). Each step of a check is
a job of its own package's over the backend by name (`steps`), on the
session the first of them starts, session 1, so the check can hold the
process fake between them: while it is held, a child's start and its
writes wait for the let-go, so an input's turn is in flight, its command
being written, when the interrupt or the stop comes.

- **AC6** (repl-mode phase 9; `childChecks`): an interrupt while the input
  is written kills the child, as the process fake's record of kills shows.
- **AC7**: the next input goes to a newly started child: the command is
  started twice, and the next input's command, with no env, is written to
  the second child and answered by it.
- **AC8**: the interrupted turn's events are the reset note, then its end,
  interrupted.
- **AC9**: a stop of a session whose child is ready, and one with a turn in
  flight, ends the session (the turn interrupted first), kills the child,
  and no child is started after it.
- **A ready child that fails** (`lostChecks`, each on a stage of its own
  over one scripted child that answers the probe): one that exits partway
  through a turn (`exitsMidTurn`), one whose read the process fake fails
  (`readFailsMidTurn`), and one that refuses the command's write, which the
  job reads on past to the child's end (`refusesWrite`). Each ends the turn
  failed and then the session failed, with an error item, all three in the
  same words, `ReplLeanProject.lost`'s over how the child ended (its exit
  status, or the read's failure) and its standard error's tail; the process
  fake started the command once and holds no child after. The scripted repl
  reads a command by echoing it to its standard error (`awaitCommand`), so
  the tail the user is shown holds each command it read, its JSON line and
  the blank line after it (`echoedProbe`, `echoedEval`), before the child's
  own line: the checks pin that, as the tail really holds it.
-/

namespace ReplLeanProjectTest.Linked

open Editor
open Editor.Test.Linked
open ReplLeanProjectTest.Replies

/-- The jobs a check steps one session with, each by name: open it in the
project, send `#eval 1` or `#eval 2`, interrupt, read its events to a turn's
end, send `#eval 2` and read its turn, and stop it and read to its end. -/
def steps : List (String × (ReplApi.Backend → JobM String)) :=
  [("test-open", fun backend => return s!"session {← started backend}"),
    ("test-send-1", fun backend => do
      match ← backend.order 1 (.input "#eval 1") with
      | .ok () =>
        return "sent"
      | .error refusal =>
        return refusal.describe),
    ("test-interrupt", fun backend => do
      match ← backend.order 1 .interrupt with
      | .ok () =>
        return "interrupted"
      | .error refusal =>
        return refusal.describe),
    ("test-read", fun backend => do
      return described (← takeUntil backend 1 fun event => event matches .turnEnded _)),
    ("test-turn-2", fun backend => do
      return described (← turnOf backend 1 "#eval 2")),
    ("test-stop", fun backend => do
      return described (← stopped backend 1))]

/-- The child every check here starts: it answers the probe and then
`#eval 2` with the output `2`. -/
def restartable : Process.StreamScript :=
  answering project #[probeReply, messageReply 1 "info" 1 0 "2"]

/-- Runs `check` on a stage of `steps` whose children are `restartable`. -/
def onSteps (context : HostContext) (check : Session → Stage.Fakes → IO Bool) : IO Bool :=
  withProjectStage context steps #[restartable] check

/-- The wait ids of the children the process fake started, oldest first. -/
def childIds (fakes : Stage.Fakes) : IO (Array Nat) := do
  let state ← fakes.services.processes.state.get
  return state.started.filterMap fun
      | (id, .start ..) => some id.toNat
      | _ => none

/-- The child each write of `text` went to, oldest first. -/
def writtenTo (fakes : Stage.Fakes) (text : String) : IO (Array Nat) := do
  let state ← fakes.services.processes.state.get
  return state.started.filterMap fun
      | (_, .write child bytes) =>
        if String.fromUTF8? bytes == some text then some child.number else none
      | _ => none

/-- An event in words as `describedEvent` says it, a failed turn's end and a
failed session's end with the words they carry. -/
def withWords : ReplApi.Event → String
  | .turnEnded (.failed words) => s!"failed {words}"
  | .ended (.failed words) => s!"ended failed {words}"
  | event => describedEvent event

/-- Starts a session in the project, sends it `#eval 1`, and reads its events
to the session's end, which it reaches by itself, each with its words
(`withWords`). -/
def lostTurn (backend : ReplApi.Backend) : JobM String := do
  let session ← started backend
  match ← backend.order session (.input "#eval 1") with
  | .error refusal =>
    throw s!"the input was refused: {refusal.describe}"
  | .ok () =>
    let events ← takeUntil backend session fun event => event matches .ended _
    return "; ".intercalate (events.map withWords).toList

/-- The lines a scripted child's `awaitCommand` echoes to its standard error
as it reads the probe: the command's line and the blank line after it
(`ReplLeanProjectTest/Support/Replies.lean`). -/
def echoedProbe : List String :=
  ["{\"cmd\":\"\"}", ""]

/-- The lines `awaitCommand` echoes for `#eval 1`. -/
def echoedEval : List String :=
  ["{\"cmd\":\"#eval 1\"}", ""]

/-- A repl that answers the probe, reads `#eval 1`, writes
`repl: out of memory` to its standard error and exits with status 134,
before it answers. -/
def exitsMidTurn : Process.StreamScript :=
  { command := ReplLeanProject.command project
    steps :=
      (awaitCommand.push (.write .out probeReply.toUTF8) ++ awaitCommand).push
        (.write .err "repl: out of memory\n".toUTF8)
    exit := .code 134 }

/-- A repl that answers the probe, reads `#eval 1`, writes `elaborating` to
its standard error, then waits for a second command that is never written:
the process fake answers the job's next read with a failure, as nothing can
ever answer it. -/
def readFailsMidTurn : Process.StreamScript :=
  { command := ReplLeanProject.command project
    steps :=
      ((awaitCommand.push (.write .out probeReply.toUTF8) ++ awaitCommand).push
          (.write .err "elaborating\n".toUTF8)) ++
        awaitCommand }

/-- A repl that answers the probe, closes its own standard input, pauses,
then writes `closing` to its standard error and exits with status 2: the
write of `#eval 1` is refused while it pauses, and the job reads on to its
end. -/
def refusesWrite : Process.StreamScript :=
  { command := ReplLeanProject.command project
    steps :=
      awaitCommand ++
        #[.write .out probeReply.toUTF8, .closesInput, .pause 1, .write .err "closing\n".toUTF8]
    exit := .code 2 }

/-- Runs `lostTurn` on a stage whose one child is `child`, steps to rest, and
hands `check` what it said, unquoted, with every command the process fake
started and every child it still holds. -/
def onLost (context : HostContext) (child : Process.StreamScript)
    (check : String → Array Process.Command → Nat → IO Bool) : IO Bool :=
  withProjectStage context [(checkName, lostTurn)] #[child] fun session fakes => do
    let echo ← ranAfter session checkName
    session.step
    let model ← fakes.services.processes.model
    check echo model.started model.children.size

/-- What `lostTurn` says of a session whose ready child ended, for `words`:
the turn starts, then the error item, the turn's end and the session's end,
each with the words `lost` builds from `words`. -/
def lostEvents (words : String) : String :=
  let text := ReplLeanProject.lost project words
  s!"{checkName}: started; error {text}; failed {text}; ended failed {text}"

/-- The checks of the job that owns a session's child once it is ready and
then fails: the pump's failure branches after `ready`. -/
def lostChecks (context : HostContext) : List Check :=
  let command := ReplLeanProject.command project
  [{  name :=
        "repl-mode phase 9: a ready child that exits partway through a turn ends the turn and the session lost, in words built from its exit status and its standard error's tail (the echoed probe and command, then its own line), and nothing else starts"
      run :=
        onLost context exitsMidTurn fun echo starts live => do
          let tail := "\n".intercalate (echoedProbe ++ echoedEval ++ ["repl: out of memory"])
          let expected := lostEvents s!"it exited with status 134; its standard error ended: {tail}"
          saw (echo == expected && starts == #[command] && live == 0)
              s!"{echo}, started {repr starts}, live {live}" },
    { name :=
        "repl-mode phase 9: a read of a ready child that fails partway through a turn ends the turn and the session lost, in the read's failure and its standard error's tail, and nothing else starts"
      run :=
        onLost context readFailsMidTurn fun echo starts live => do
          let tail := "\n".intercalate (echoedProbe ++ echoedEval ++ ["elaborating"])
          let failure :=
            (ProcessError.failed "the model's child waits for input that is never written").describe
          let expected := lostEvents s!"{failure}; its standard error ended: {tail}"
          saw (echo == expected && starts == #[command] && live == 0)
              s!"{echo}, started {repr starts}, live {live}" },
    { name :=
        "repl-mode phase 9: a write a ready child refuses reads on to the child's end, and ends the turn and the session lost, in words built from its exit status and its standard error's tail (the echoed probe, then its own line), and nothing else starts"
      run :=
        onLost context refusesWrite fun echo starts live => do
          let tail := "\n".intercalate (echoedProbe ++ ["closing"])
          let expected := lostEvents s!"it exited with status 2; its standard error ended: {tail}"
          saw (echo == expected && starts == #[command] && live == 0)
              s!"{echo}, started {repr starts}, live {live}" }]

/-- The checks of the job that owns a session's child. -/
def childChecks (context : HostContext) : List Check :=
  [{  name :=
        "repl-mode phase 9 AC6, AC7 and AC8: an interrupt while the input is written kills the child, the interrupted turn ends with the reset note, and the next input goes, with no env, to a newly started child that answers it"
      run :=
        onSteps context fun session fakes => do
          let opened ← ranAfter session "test-open"
          fakes.services.processes.holdCompletions
          let sent ← ranAfter session "test-send-1"
          let interrupted ← ranAfter session "test-interrupt"
          let killedAtInterrupt ← killedCommands fakes
          fakes.services.processes.letGo
          session.step
          let read ← ranAfter session "test-read"
          let second ← ranAfter session "test-turn-2"
          let starts ← startedCommands fakes
          let ids ← childIds fakes
          let written ← writtenTo fakes "{\"cmd\":\"#eval 2\"}\n\n"
          let stopped ← ranAfter session "test-stop"
          let command := ReplLeanProject.command project
          saw
              (opened == "test-open: session 1" && sent == "test-send-1: sent" &&
                interrupted == "test-interrupt: interrupted" &&
                killedAtInterrupt == #[command] &&
                read ==
                  s!"test-read: started; note {ReplLeanProject.resetNote project}; interrupted" &&
                second == "test-turn-2: started; output 2; completed" &&
                starts == #[command, command] &&
                ids.size == 2 &&
                written == #[ids[1]!] &&
                stopped == "test-stop: ended stopped")
              s!"{opened}, {sent}, {interrupted}, killed {repr killedAtInterrupt}, {read}, {second}, started {repr starts}, ids {ids}, written to {written}, {stopped}" },
    { name :=
        "repl-mode phase 9 AC9: a stop of a session whose child is ready ends the session, kills the child, and starts no other"
      run :=
        onSteps context fun session fakes => do
          let opened ← ranAfter session "test-open"
          let stopped ← ranAfter session "test-stop"
          session.step
          let command := ReplLeanProject.command project
          let killed ← killedCommands fakes
          let starts ← startedCommands fakes
          saw
              (opened == "test-open: session 1" && stopped == "test-stop: ended stopped" &&
                killed == #[command] &&
                starts == #[command])
              s!"{stopped}, killed {repr killed}, started {repr starts}" },
    { name :=
        "repl-mode phase 9 AC9: a stop with a turn in flight ends the turn interrupted, then the session, kills the child, and starts no other"
      run :=
        onSteps context fun session fakes => do
          discard <| ranAfter session "test-open"
          fakes.services.processes.holdCompletions
          discard <| ranAfter session "test-send-1"
          let stopped ← ranAfter session "test-stop"
          let killedAtStop ← killedCommands fakes
          fakes.services.processes.letGo
          session.step
          let command := ReplLeanProject.command project
          let starts ← startedCommands fakes
          saw
              (stopped == "test-stop: started; interrupted; ended stopped" &&
                killedAtStop == #[command] &&
                starts == #[command])
              s!"{stopped}, killed {repr killedAtStop}, started {repr starts}" }]

end ReplLeanProjectTest.Linked
