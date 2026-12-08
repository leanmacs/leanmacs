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
