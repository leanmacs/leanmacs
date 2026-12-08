import Editor.Job
import ReplApi.Backend
import ReplLeanProject.Child
import ReplLeanProject.Lakefile
import ReplLeanProject.Service

/-!
# The backend `lean-project`

The REPL backend that runs leanprover-community/repl in a Lake project
(docs/design/repl.md, "The Lean project backend"): its registration and its
four operations, each a job's request of the service `repl-lean-project`
(`ReplLeanProject/Service.lean`), and the posts that start and kill a
session's child (`ReplLeanProject/Child.lean`). Every operation is thin;
the rules are the session's (`ReplLeanProject/Session.lean`).

- **The registration**: the name `lean-project`, the language `lean`,
  sessions started in a directory, no minor mode, no completion triggers
  and no URL command; it serves the source buffers in or below a
  directory that holds a lakefile (`serves`, by `Lakefile.names`, the
  names its own start looks for), which the REPL's send commands route by
  (docs/design/repl.md, "Send to the REPL").
- **`start`** refuses a resume (`cannotResume`): an environment is not kept
  across sessions. A start not in a directory is refused, and so is one
  where no lakefile is found from its directory up (`Lakefile.find`), in
  words naming the directory. Otherwise it makes a session over the
  lakefile's directory and posts the start of its first child, so the
  child starts after `start` returns: the REPL buffer opens at once, and an
  input sent before the child is ready waits in the session.
- **`next`** is the service's long poll.
- **`order`**: an input is the service's transition. An interrupt is too,
  and when it says to start the next epoch's child, the job posts that
  start, which cancels the job of the child before it. A stop is the
  service's, and the job posts the kill of the session's child.
- **`ask`** answers no completion, `.ok none`, and sends nothing.
-/

namespace ReplLeanProject

open Editor

/-- The backend's name. -/
def backendName : String :=
  "lean-project"

/-- Why a start in anything but a directory is refused. -/
def notADirectory : String :=
  "lean-project starts in a directory"

/-- Does what `step` asks of a job of `session`: posts the start of a child,
or the kill of the session's child. -/
def perform (session : Nat) (step : Step) : JobM Unit := do
  if let some (epoch, directory) := step.start then
    post (startInvocation session epoch directory)
  if step.kill then
    post (killInvocation session)

/-- Starts a session in the directory of the nearest lakefile, and posts the
start of its first child. -/
def start (request : ReplApi.Start) : JobM (Except ReplApi.Refusal ReplApi.Started) := do
  if let some id := request.resume then
    return .error (.cannotResume id)
  let .directory directory := request.context | return .error (.refused notADirectory)
  let some root ← Lakefile.find directory | return .error (.refused (Lakefile.noLakefile directory))
  match ← Ask.create root.toString with
  | .ok session =>
    post (startInvocation session 1 root.toString)
    return .ok { session }
  | .error refusal =>
    return .error refusal

/-- Hands `session` an order. -/
def order (session : Nat) : ReplApi.Order → JobM (Except ReplApi.Refusal Unit)
  | .input text => Ask.done (.input session text)
  | .interrupt => perform' (.interrupt session)
  | .stop => perform' (.stop session)
where
  /-- Asks `request`, whose reply is a step, and does what it says. -/
  perform' (request : Request) : JobM (Except ReplApi.Refusal Unit) := do
    match ← Ask.step request with
    | .ok step =>
      perform session step
      return .ok ()
    | .error refusal =>
      return .error refusal

/-- The backend `lean-project`. -/
def backend : ReplApi.Backend :=
  { name := backendName, language := "lean", startsIn := .directory
    serves := some (.marked Lakefile.names)
    start
    next := Ask.next
    order
    ask := fun _ query =>
      match query with
      | .complete .. => pure (.ok none) }

end ReplLeanProject
