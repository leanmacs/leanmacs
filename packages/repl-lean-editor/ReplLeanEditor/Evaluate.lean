import Editor.Api
import Editor.Evaluation
import Editor.Job
import ReplLeanEditor.Backend
import ReplLeanEditor.Service

/-!
# An input's evaluation, and its program on the editor thread

What runs an input of the backend `lean-editor` once a job of the REPL has
posted it (`ReplLeanEditor/Backend.lean`), as docs/design/repl.md, "The
Lean editor backend", draws it:

- **The command `repl-lean-evaluate <session> <turn> <input>`** starts the
  job `repl-lean-evaluate` with those arguments. It is the package's, so a
  config reload does not cancel it, and it is keyed by nothing: a second
  input's evaluation, handed on while the first's job is still ending, must
  not cancel the first.
- **The job** reads the generation in force, asks the service to `begin`
  the turn, starts a fresh slot first when the service says the config was
  reloaded (`restarted`), runs the input on the slot it is told, asks the
  service to `settle` with what the port answered, releases what the
  service hands back and posts the input it hands on. Its value is the
  program of an `EditorM` term, when the service says to hand it over.
- **Its handler**, on the editor thread, runs that program against the
  editor's port, exactly as a registered command runs, and starts the job
  `repl-lean-result <session> <turn> …` with what it printed or why it was
  refused, which tells the service (`result`).
- **A program that does not run to its end still ends its turn.** One that
  gives up or breaks off, itself or in a command it runs, or that is
  refused inside a command it runs or interrupted, ends the handler where
  it stands: nothing after it runs, and nothing can catch it. So the
  handler asks first for the result job in that case
  (`startJobIfUnfinished`, `Editor/Api.lean`), as a refusal: the loop
  starts it with what became of the command, the reason the echo area
  says, and the turn ends failed with that reason as its error item.
- **An interrupt does not cancel the job.** It ends the turn at once, and
  the late outcome is dropped by `settle` or `result`, which keeps every
  slot's release exact.
-/

namespace ReplLeanEditor

open Editor

/-- The name of the job that evaluates an input. -/
def evaluateJob : String :=
  "repl-lean-evaluate"

/-- The name of the job that tells the service what a program printed. -/
def resultJob : String :=
  "repl-lean-result"

/-- What the evaluation job hands its handler: the session, the turn and
the program, when it is to run on the editor thread. -/
abbrev HandOver :=
  Option (Nat × Nat × EditorM (Option String))

/-- The settled outcome the service is told of an answer of the port's
`run`. -/
def settledOf : Except String Evaluation.Outcome → Settled
  | .ok outcome => .ran outcome.messages outcome.after outcome.program.isSome
  | .error reason => .refused reason

/-- The slot to run the input of `turn` of `session` on, after `step`'s
restart when it asks for one, with what each step hands the job done:
none when the turn is dropped or failed. -/
def slotFor (session turn : Nat) (step : Step) : JobM (Option Evaluation.Slot) := do
  perform session step
  if !step.restart then
    return step.run
  let started ← Evaluation.start
  match ← Ask.step (.restarted session turn started) with
  | .ok next =>
    perform session next
    return next.run
  | .error _ =>
    if let .ok fresh := started then
      discard <| Evaluation.release fresh.slot
    return none

/-- The evaluation of `text`, the input of `turn` of `session`. -/
def evaluate (session turn : Nat) (text : String) : JobM HandOver := do
  let generation := (← Evaluation.generation).toOption.getD 0
  let .ok begun ← Ask.step (.begin session turn generation) | return none
  let some slot ← slotFor session turn begun | return none
  let ran ← Evaluation.run slot text
  match ← Ask.step (.settle session turn (settledOf ran)) with
  | .error _ =>
    if let .ok outcome := ran then
      discard <| Evaluation.release outcome.after
    return none
  | .ok settled =>
    perform session settled
    match ran, settled.handOver with
    | .ok { program := some program, .. }, true =>
      return some (session, turn, program)
    | _, _ =>
      return none

/-- The evaluation job's work from its arguments. -/
def evaluateWork : List Argument → JobM HandOver
  | [.nat session, .nat turn, .str text] => evaluate session turn text
  | _ => return none

/-- Runs `program` on the editor thread, as a registered command runs: what
it printed, or the refusal it was refused with. -/
def runProgram (program : EditorM (Option String)) : EditorM (Except String (Option String)) := do
  match ← ExceptT.lift program.run with
  | .ok printed =>
    return .ok printed
  | .error refusal =>
    return .error refusal.describe

/-- The evaluation job's handler, on the editor thread: the program handed
over is run, and what it printed is told by the result job; or, when the
program does not run to its end, the reason it did not, as a refusal. -/
def evaluateHandler : HandOver → EditorM Unit
  | none => pure ()
  | some (session, turn, program) => do
    -- The loop appends the reason the handler did not run to its end.
    discard <| startJobIfUnfinished resultJob ([.nat session, .nat turn] ++ Arguments.refusal)
    let printed ← runProgram program
    discard <| startJob resultJob ([.nat session, .nat turn] ++ Arguments.printed printed)

/-- The result job's work from its arguments. -/
def resultWork : List Argument → JobM Unit
  | .nat session :: .nat turn :: rest =>
    match Arguments.printed? rest with
    | some printed => discard <| Ask.done (.result session turn printed)
    | none => pure ()
  | _ => pure ()

/-- The command `repl-lean-evaluate`: starts the evaluation job with its
arguments. -/
def evaluateCommand (call : Call) : EditorM Unit :=
  discard <| startJob evaluateJob call.arguments

end ReplLeanEditor
