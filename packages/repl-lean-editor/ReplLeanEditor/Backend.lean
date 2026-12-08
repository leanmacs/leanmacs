import Editor.Evaluation
import Editor.Invocation
import Editor.Job
import ReplApi.Backend
import ReplLeanEditor.Service

/-!
# The backend `lean-editor`

The REPL backend that evaluates Lean inside the editor's own interpreter,
against the running editor (docs/design/repl.md, "The Lean editor
backend"): its registration and its four operations, each a job's request
of the service `repl-lean-editor` (`ReplLeanEditor/Service.lean`) and of
the core's evaluation port (`Editor/Evaluation.lean`).

- **The registration**: the name `lean-editor`, the language `lean`,
  sessions started in the editor, no minor mode, no completion triggers
  and no URL command; it serves the source buffers under the config
  directory (`serves`), so the REPL's send commands route a config file's
  text here, never to a project's backend (docs/design/repl.md, "Send to
  the REPL").
- **`start`** refuses a resume (`cannotResume`): an environment is not
  kept across sessions. Otherwise it starts a slot holding the environment
  of the config in force and makes a session over it; a start the port
  refuses, before the host has handed an environment, is refused with the
  port's words.
- **`next`** is the service's long poll.
- **`order`**: an input is the service's transition, and when it says to
  evaluate now, the job posts `repl-lean-evaluate <session> <turn>
  <input>` (`evaluateName`), whose command starts the evaluation job on
  the editor thread (`ReplLeanEditor/Evaluate.lean`). An interrupt is the
  service's alone. A stop is the service's, and the slot it hands back is
  released.
- **`ask`** answers no completion, `.ok none`, and sends nothing.
-/

namespace ReplLeanEditor

open Editor

/-- The backend's name. -/
def backendName : String :=
  "lean-editor"

/-- The name of the command an input's evaluation is posted to, with its
session, its turn and its text. -/
def evaluateName : String :=
  "repl-lean-evaluate"

/-- The post that evaluates `text`, the input of `turn` of `session`. -/
def evaluateInvocation (session turn : Nat) (text : String) : Invocation :=
  { command := evaluateName, arguments := [.nat session, .nat turn, .str text] }

/-- Does what `step` asks of a job: releases its slots, and posts the input
it hands on. -/
def perform (session : Nat) (step : Step) : JobM Unit := do
  for slot in step.release do
    discard <| Evaluation.release slot
  if let some (turn, text) := step.evaluate then
    post (evaluateInvocation session turn text)

/-- Starts a session: a slot of the config in force, and the session over
it. -/
def start (request : ReplApi.Start) : JobM (Except ReplApi.Refusal ReplApi.Started) := do
  if let some id := request.resume then
    return .error (.cannotResume id)
  match ← Evaluation.start with
  | .error reason =>
    return .error (.refused reason)
  | .ok started =>
    match ← Ask.create started.slot started.generation with
    | .ok session =>
      return .ok { session }
    | .error refusal =>
      discard <| Evaluation.release started.slot
      return .error refusal

/-- Hands `session` an order. -/
def order (session : Nat) : ReplApi.Order → JobM (Except ReplApi.Refusal Unit)
  | .input text => do
    match ← Ask.step (.input session text) with
    | .ok step =>
      perform session step
      return .ok ()
    | .error refusal =>
      return .error refusal
  | .interrupt => Ask.done (.interrupt session)
  | .stop => do
    match ← Ask.step (.stop session) with
    | .ok step =>
      perform session step
      return .ok ()
    | .error refusal =>
      return .error refusal

/-- The backend `lean-editor`. -/
def backend : ReplApi.Backend :=
  { name := backendName, language := "lean", startsIn := .editor, serves := some .configDirectory
    start
    next := Ask.next
    order
    ask := fun _ query =>
      match query with
      | .complete .. => pure (.ok none) }

end ReplLeanEditor
