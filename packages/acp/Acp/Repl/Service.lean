import Acp.Repl.State
import AgentsApi.Arguments
import Editor.Job
import Editor.PackageService
import ReplApi.Arguments

/-!
# acp as a REPL backend: the service `acp-repl`

The package service `acp-repl`, written in Lean
(`PackageService.Maker`, `Package.leanServices`), which holds every REPL
session of acp's backend (`Acp/Repl/State.lean`) behind one reference, so
the REPL's session job, its order jobs, the pump and the answer job share
a session's state (docs/design/agent-hosting.md, "acp as a REPL backend, as
built"; docs/design/concurrency.md):

- **Each request is one atomic transition** (`IO.Ref.modifyGet` of
  `State.start`, `State.take` or `State.withdraw`), so concurrent runner
  threads never see half of one, and the waits it completes are completed
  after it, outside the reference.
- **A cancel withdraws its wait** (`State.withdraw`) wherever it is held,
  and keeps the rest: what repl's close relies on when it orders a stop and
  cancels its session job parked in `next`.
- **A flush** completes behind every completion handed before it, since the
  service completes a request it answers at once as it starts it.
- **Its requests** are plain arguments (`Request.toPackage`,
  `Request.ofPackage?`), and its replies one type of its own (`Reply`),
  read back by the typed asks (`ask`); every refusal of a session is a
  reply, so a request of a session it does not hold, `next 7`, is answered
  `.ok` with its own refusal (`no session 7`).

Pinned by `AcpTest.replServiceChecks`, which runs the port's contract on
it (`JobContract.PackageStepped.madeRig`).
-/

namespace Acp.Repl

open Editor (Argument PackageRequest PackageService)

/-- The service's name. -/
def serviceName : String :=
  "acp-repl"

namespace Request

/-- `renders` as arguments: their count, then each key and its rich text. -/
def renderArguments (renders : Array (Nat × Editor.RichText)) : List Argument :=
  .nat renders.size :: renders.toList.flatMap fun (key, rich) => .nat key :: rich.toArguments

/-- `count` renders off the front of `arguments`, wholly. -/
def renders? : Nat → List Argument → Option (Array (Nat × Editor.RichText))
  | 0, [] => some #[]
  | 0, _ :: _ => none
  | count + 1, .nat key :: rest => do
    let (rich, rest) ← Editor.RichText.take? rest
    return #[(key, rich)] ++ (← renders? count rest)
  | _ + 1, _ => none

/-- The operation's word and its arguments. -/
def parts : Request → String × List Argument
  | .create agent root resume =>
    ("create", [.str agent, .str root] ++ AgentsApi.Arguments.optionalString resume)
  | .opened session reported loaded =>
    ("opened", .nat session :: .bool loaded :: reported.toArguments)
  | .refused session words => ("refused", [.nat session, .str words])
  | .awaitOpened session => ("awaitOpened", [.nat session])
  | .next session => ("next", [.nat session])
  | .apply session events => ("apply", .nat session :: ({ events } : AgentsApi.Batch).toArguments)
  | .rendered session renders => ("rendered", .nat session :: renderArguments renders)
  | .prompted session text => ("prompted", [.nat session, .str text])
  | .sent session turn => ("sent", .nat session :: AgentsApi.Arguments.optionalNat turn)
  | .promptRefused session words => ("promptRefused", [.nat session, .str words])
  | .interrupt session => ("interrupt", [.nat session])
  | .stop session => ("stop", [.nat session])
  | .lost session words => ("lost", [.nat session, .str words])
  | .answer session ticket option => ("answer", [.nat session, .nat ticket, .str option])
  | .answered session ticket option => ("answered", [.nat session, .nat ticket, .str option])
  | .showWhole session id => ("showWhole", [.nat session, .str id])

/-- The request as the job port carries it. -/
def toPackage (request : Request) : PackageRequest :=
  let (operation, arguments) := request.parts
  { service := serviceName, operation, arguments }

/-- The request `request` carries, if it is one of the service's written as
`toPackage` writes it. -/
def ofPackage? (request : PackageRequest) : Option Request :=
  if request.service != serviceName then none
  else
    match request.operation, request.arguments with
    | "create", .str agent :: .str root :: rest =>
      (AgentsApi.Arguments.whole AgentsApi.Arguments.optionalString? rest).map (.create agent root)
    | "opened", .nat session :: .bool loaded :: rest =>
      (AgentsApi.Opened.ofArguments? rest).map fun reported => .opened session reported loaded
    | "refused", [.nat session, .str words] => some (.refused session words)
    | "awaitOpened", [.nat session] => some (.awaitOpened session)
    | "next", [.nat session] => some (.next session)
    | "apply", .nat session :: rest =>
      (AgentsApi.Batch.ofArguments? rest).map fun batch => .apply session batch.events
    | "rendered", .nat session :: .nat count :: rest =>
      (renders? count rest).map (.rendered session)
    | "prompted", [.nat session, .str text] => some (.prompted session text)
    | "sent", .nat session :: rest =>
      (AgentsApi.Arguments.whole AgentsApi.Arguments.optionalNat? rest).map (.sent session)
    | "promptRefused", [.nat session, .str words] => some (.promptRefused session words)
    | "interrupt", [.nat session] => some (.interrupt session)
    | "stop", [.nat session] => some (.stop session)
    | "lost", [.nat session, .str words] => some (.lost session words)
    | "answer", [.nat session, .nat ticket, .str option] => some (.answer session ticket option)
    | "answered", [.nat session, .nat ticket, .str option] => some (.answered session ticket option)
    | "showWhole", [.nat session, .str id] => some (.showWhole session id)
    | _, _ => none

end Request

/-- The service over the state `state`, completing its waits through
`complete`. -/
def Service.over (state : IO.Ref State) (complete : UInt64 → BaseIO Unit) : PackageService where
  name := serviceName
  start id request := do
    let some request := Request.ofPackage? request | return false
    let woken ← state.modifyGet (State.start id request)
    for wait in woken do
      complete wait
    return true
  take id _ := do
    match ← state.modifyGet (State.take id) with
    | .ok reply =>
      return .ok (.mk reply)
    | .error words =>
      return .error (.refused words)
  cancel id := state.modify (State.withdraw id)
  flush := complete

/-- The service `acp-repl` as a package brings it: each host makes it once,
holding no session, over its runner's completions. -/
def Service.maker : PackageService.Maker where
  name := serviceName
  make complete := do
    let state ← IO.mkRef ({} : State)
    return { service := Service.over state complete, quiescent := return (← state.get).quiescent }

namespace Job

/-- Asks the service `request` from a job: its reply, or the service's
refusal as a session's. -/
def ask (request : Request) : Editor.JobM (Except ReplApi.Refusal Reply) := do
  match ← PackageService.askAs Reply request.toPackage with
  | .ok reply =>
    return .ok reply
  | .error (.refused words) =>
    return .error (.refused words)
  | .error (.noSuchService name) =>
    return .error (.refused s!"no service {name}")

/-- The refusal of a reply of another kind than the request's. -/
def mismatched : ReplApi.Refusal :=
  .refused "acp-repl answered with a reply of another kind"

/-- Asks `request`, whose reply is `done`. -/
def done (request : Request) : Editor.JobM (Except ReplApi.Refusal Unit) := do
  match ← ask request with
  | .ok (.done reply) =>
    return reply
  | .ok _ =>
    return .error mismatched
  | .error refusal =>
    return .error refusal

/-- Asks `request`, whose reply is the renders owed. -/
def owed (request : Request) : Editor.JobM (Except ReplApi.Refusal (Array Owed)) := do
  match ← ask request with
  | .ok (.owed reply) =>
    return reply
  | .ok _ =>
    return .error mismatched
  | .error refusal =>
    return .error refusal

/-- Asks `request`, whose reply is an agents session. -/
def agents (request : Request) : Editor.JobM (Except ReplApi.Refusal Nat) := do
  match ← ask request with
  | .ok (.agents reply) =>
    return reply
  | .ok _ =>
    return .error mismatched
  | .error refusal =>
    return .error refusal

/-- Asks `apply`: the renders owed and the batch's permit. -/
def applied (session : Nat) (events : Array AgentsApi.Event) :
    Editor.JobM (Except ReplApi.Refusal (Array Owed × Option Permit)) := do
  match ← ask (.apply session events) with
  | .ok (.applied reply) =>
    return reply
  | .ok _ =>
    return .error mismatched
  | .error refusal =>
    return .error refusal

/-- Asks `request`, a `stop` or a `lost`: the tickets the end closes. -/
def closed (request : Request) : Editor.JobM (Except ReplApi.Refusal (Array Nat)) := do
  match ← ask request with
  | .ok (.closed reply) =>
    return reply
  | .ok _ =>
    return .error mismatched
  | .error refusal =>
    return .error refusal

/-- Mints a session of the agent named `agent` in the workspace at `root`,
resuming `resume`. -/
def create (agent root : String) (resume : Option String) :
    Editor.JobM (Except ReplApi.Refusal Nat) := do
  match ← ask (.create agent root resume) with
  | .ok (.created session) =>
    return .ok session
  | .ok _ =>
    return .error mismatched
  | .error refusal =>
    return .error refusal

/-- Waits until `session` is open or refused. -/
def awaitOpened (session : Nat) : Editor.JobM (Except ReplApi.Refusal ReplApi.Started) := do
  match ← ask (.awaitOpened session) with
  | .ok (.started reply) =>
    return reply
  | .ok _ =>
    return .error mismatched
  | .error refusal =>
    return .error refusal

/-- Takes `session`'s next events. -/
def next (session : Nat) : Editor.JobM (Except ReplApi.Refusal ReplApi.Batch) := do
  match ← ask (.next session) with
  | .ok (.batch reply) =>
    return reply
  | .ok _ =>
    return .error mismatched
  | .error refusal =>
    return .error refusal

/-- What an interrupt of `session` cancels. -/
def interrupt (session : Nat) : Editor.JobM (Except ReplApi.Refusal (Option Nat)) := do
  match ← ask (.interrupt session) with
  | .ok (.interrupt reply) =>
    return reply
  | .ok _ =>
    return .error mismatched
  | .error refusal =>
    return .error refusal

end Job

end Acp.Repl
