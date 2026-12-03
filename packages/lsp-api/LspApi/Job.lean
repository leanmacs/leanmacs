import Editor.Job
import Editor.PackageService
import LspApi.Arguments
import LspApi.Request
import LspApi.Server
import LspApi.State

/-!
# A session, as a running job reaches it

The typed wrappers through which a job starts a session, waits for its
events, sends it a document's notices, asks it a hover, a completion or a
resolve of a completion's item and ends it, over
the service `lsp` (`LspApi/Request.lean`) and the job port
(`PackageService.askAs`).

A session is one long-lived job (`docs/design/concurrency.md`, "A long-lived
job owns a handed-over child"): it starts the session and loops on `next`,
and the session's child, opened by that job, ends with it. Any other job
may `send` the session a notice, ask it a hover, a completion or a resolve,
or end it, by the number
`start` answered.
-/

namespace LspApi.Job

/-- Opens `server`'s command in `root` as a streaming child, its input piped,
its standard output framed as `Content-Length` messages and each stream
bounded at `messageBound`, and hands it to the service as a session of the
server's language: the session, or why there is none. -/
def start (server : Server) (root : String) : Editor.JobM (Except Refusal Started) := do
  match
    ←
      Editor.Process.start (server.command root)
          { input := true, stdout := .contentLength, bound := messageBound } with
  | .error refusal =>
    return .error (.child refusal)
  | .ok child =>
    return (←
            Editor.PackageService.askAs Started
                (Request.start child.number root server.language).toPackage).mapError
        .service

/-- Waits for the next events of `session`: a batch of at least one, or why
there is none, the session having ended among the reasons. -/
def next (session : Nat) : Editor.JobM (Except Refusal Batch) := do
  return (← Editor.PackageService.askAs Batch (Request.next session).toPackage).mapError .service

/-- Sends `session` the document's notice `notice`, and waits until it is on
its way. -/
def send (session : Nat) (notice : Notice) : Editor.JobM (Except Refusal Sent) := do
  return (← Editor.PackageService.askAs Sent (Request.send session notice).toPackage).mapError
      .service

/-- Asks `session` what is at `position` of the open document `path`: the
hover's number, which its answer event names. -/
def hover (session : Nat) (path : String) (position : Position) :
    Editor.JobM (Except Refusal Asked) := do
  return (←
          Editor.PackageService.askAs Asked
              (Request.hover session path position).toPackage).mapError
      .service

/-- Asks `session`, with `ticket`, what completes `position` of the open
document `path`: the request's number; its answer event names `ticket`. -/
def complete (session ticket : Nat) (path : String) (position : Position) :
    Editor.JobM (Except Refusal Asked) := do
  return (←
          Editor.PackageService.askAs Asked
              (Request.complete session ticket path position).toPackage).mapError
      .service

/-- Asks `session`, with `ticket`, for more of the item `item` of the
completion answered with the ticket `completion`: the request's number; its
answer event names `ticket`. -/
def resolve (session ticket completion item : Nat) : Editor.JobM (Except Refusal Asked) := do
  return (←
          Editor.PackageService.askAs Asked
              (Request.resolve session ticket completion item).toPackage).mapError
      .service

/-- Ends `session`, and waits until its `exit` is on its way. -/
def «end» (session : Nat) : Editor.JobM (Except Refusal Ended) := do
  return (← Editor.PackageService.askAs Ended (Request.end session).toPackage).mapError .service

end LspApi.Job
