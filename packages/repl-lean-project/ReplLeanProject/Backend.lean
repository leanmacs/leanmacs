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
(`ReplLeanProject/Service.lean`), and the post that starts a session's
child (`ReplLeanProject/Child.lean`). Every operation is thin;
the rules are the session's (`ReplLeanProject/Session.lean`).

- **The registration**: the name `lean-project`, the language `lean`,
  sessions started in a directory, no minor mode, no completion triggers
  and no URL command.
- **`start`** refuses a resume (`cannotResume`): an environment is not kept
  across sessions. A start not in a directory is refused, and so is one
  where no lakefile is found from its directory up (`Lakefile.find`), in
  words naming the directory. Otherwise it makes a session over the
  lakefile's directory and posts the start of its first child, so the
  child starts after `start` returns: the REPL buffer opens at once, and an
  input sent before the child is ready waits in the session.
- **`next`** is the service's long poll.
- **`order`**: an input, an interrupt and a stop are each the service's
  transition. A stop ends the session, so its child's job, parked on its
  `take`, is answered done and ends, and the runner kills its child.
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
  | .interrupt => stepped (.interrupt session)
  | .stop => stepped (.stop session)
where
  /-- Asks `request`, whose reply is a step. -/
  stepped (request : Request) : JobM (Except ReplApi.Refusal Unit) := do
    return (← Ask.step request).map fun _ => ()

/-- The backend `lean-project`. -/
def backend : ReplApi.Backend :=
  { name := backendName, language := "lean", startsIn := .directory
    start
    next := Ask.next
    order
    ask := fun _ query =>
      match query with
      | .complete .. => pure (.ok none) }

end ReplLeanProject
