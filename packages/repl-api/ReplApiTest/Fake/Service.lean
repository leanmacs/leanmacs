import Editor.Job
import Editor.Job.Fake
import Editor.PackageService
import ReplApi.Arguments
import ReplApi.Backend
import ReplApiTest.Fake

/-!
# The fake backend as a package service, and its backend value

The fake's pure model (`ReplApiTest/Fake.lean`) behind one reference, as a
`PackageService` named `repl-fake` (`Fake.serviceName`) the runner is
given, and the `Backend` value whose operations ask that service
(`Fake.backend`), which a test package registers at `ReplApi.Backend` as a
backend package would. So the REPL's tests run sessions in jobs on the fake,
and the contract runs in a job over it (`ReplApiTest/Linked/Contract.lean`).

- **It hosts several backends**, each a name with its script
  (`Fake.new`), each with sessions of its own, numbered from 1: a request
  names the backend and the session (`Fake.Request`, plain `Argument`s,
  read back with `Fake.Request.ofPackage?`). Its replies are one type of
  its own (`Fake.Reply`), which derives `TypeName`.
- **A request completes** at once, but `next`: at once when the session has
  events queued or its end was taken, otherwise once an order or a step
  queues some, or never if it is withdrawn first.
- **A step** releases the session's next held beat: a request (`step`, the
  job's `Fake.stepJob`, the contract's `advance` in a job) or a check's own
  call (`Fake.step`), which wakes a pending `next` through the completion
  the service last given to the runner recorded.
- **It records** every request (`Fake.log`), each start with its
  context, resume, tag and buffer among them (`Fake.starts`), and says when
  it holds none (`Fake.quiescent`).

It is made once and given to the runner over a table of waits: as a
`PackageService` directly (`Fake.service`), or on a stepped stage as a
package's fake (`Fake.packageFake`); or made afresh by each make, for a
fixture harness's runs (`Fake.fresh`). It imports `Editor.Job.Fake`, a test
double, and not the runner.
-/

namespace ReplApiTest

open ReplApi
open Editor (PackageReply PackageService)

/-- The fake service's name, as a request names it. -/
def Fake.serviceName : String :=
  "repl-fake"

/-- A request of the fake service, each naming the backend. -/
inductive Fake.Request where
  /-- Start a session of `backend` with `start`. -/
  | start (backend : String) (start : Start)
  /-- Take the next events of `backend`'s session `session`. -/
  | next (backend : String) (session : Nat)
  /-- Hand `backend`'s session `session` the order `order`. -/
  | order (backend : String) (session : Nat) (order : Order)
  /-- Ask `backend`'s session `session` the query `query`. -/
  | ask (backend : String) (session : Nat) (query : Query)
  /-- Release the next held beat of `backend`'s session `session`. -/
  | step (backend : String) (session : Nat)
  deriving DecidableEq, Repr, Inhabited

/-- What the fake service answers. -/
inductive Fake.Reply where
  /-- A start's. -/
  | started (reply : Except Refusal Started)
  /-- A `next`'s. -/
  | batch (reply : Except Refusal Batch)
  /-- An order's. -/
  | ordered (reply : Except Refusal Unit)
  /-- A completion query's. -/
  | completed (reply : Except Refusal (Option Completion))
  /-- A step's. -/
  | stepped
  deriving TypeName

namespace Fake.Request

/-- A context as arguments: its kind's word, then its place. -/
def contextArguments : Context → List Editor.Argument
  | .editor => [.str "editor"]
  | .directory path => [.str "directory", .str path]
  | .workspace root => [.str "workspace", .str root]

/-- An order as arguments: its kind's word, then its text. -/
def orderArguments : Order → List Editor.Argument
  | .input text => [.str "input", .str text]
  | .interrupt => [.str "interrupt"]
  | .stop => [.str "stop"]

/-- A query as arguments: its kind's word, then its fields. -/
def queryArguments : Query → List Editor.Argument
  | .complete text offset => [.str "complete", .str text, .nat offset]

/-- The request as the job port carries it. -/
def toPackage : Request → Editor.PackageRequest
  | .start backend how =>
    { service := serviceName, operation := "start"
      arguments :=
        .str backend :: contextArguments how.context ++
          (match how.resume with
          | none => [.bool false]
          | some id => [.bool true, .str id]) ++
          ReplApi.Arguments.optionalString how.tag ++
          (match how.buffer with
          | none => [.bool false]
          | some buffer => [.bool true, .nat buffer]) }
  | .next backend session =>
    { service := serviceName, operation := "next", arguments := [.str backend, .nat session] }
  | .order backend session given =>
    { service := serviceName, operation := "order"
      arguments := .str backend :: .nat session :: orderArguments given }
  | .ask backend session query =>
    { service := serviceName, operation := "ask"
      arguments := .str backend :: .nat session :: queryArguments query }
  | .step backend session =>
    { service := serviceName, operation := "step", arguments := [.str backend, .nat session] }

/-- The context off the front of `arguments`, as `contextArguments` writes
it, and the rest. -/
def context? : List Editor.Argument → Option (Context × List Editor.Argument)
  | .str "editor" :: rest => some (.editor, rest)
  | .str "directory" :: .str path :: rest => some (.directory path, rest)
  | .str "workspace" :: .str root :: rest => some (.workspace root, rest)
  | _ => none

/-- The start `arguments` say: its context, its resume, its tag and its
buffer, read wholly. -/
def start? (arguments : List Editor.Argument) : Option Start := do
  let (context, rest) ← context? arguments
  let (resume, rest) ←
    match rest with
    | .bool false :: rest =>
      some (none, rest)
    | .bool true :: .str id :: rest =>
      some (some id, rest)
    | _ =>
      none
  let (tag, rest) ← ReplApi.Arguments.optionalString? rest
  match rest with
  | [.bool false] =>
    some { context, resume, tag }
  | [.bool true, .nat buffer] =>
    some { context, resume, tag, buffer := some buffer }
  | _ =>
    none

/-- The order `arguments` say. -/
def order? : List Editor.Argument → Option Order
  | [.str "input", .str text] => some (.input text)
  | [.str "interrupt"] => some .interrupt
  | [.str "stop"] => some .stop
  | _ => none

/-- The query `arguments` say. -/
def query? : List Editor.Argument → Option Query
  | [.str "complete", .str text, .nat offset] => some (.complete text offset)
  | _ => none

/-- The request `request` carries, if it is one of the fake service written
as `toPackage` writes it. -/
def ofPackage? (request : Editor.PackageRequest) : Option Request :=
  if request.service != serviceName then none
  else
    match request.operation, request.arguments with
    | "start", .str backend :: rest => (start? rest).map (.start backend)
    | "next", [.str backend, .nat session] => some (.next backend session)
    | "order", .str backend :: .nat session :: rest => (order? rest).map (.order backend session)
    | "ask", .str backend :: .nat session :: rest => (query? rest).map (.ask backend session)
    | "step", [.str backend, .nat session] => some (.step backend session)
    | _, _ => none

/-- The backend the request names. -/
def backend : Request → String
  | .start backend _ | .next backend _ | .order backend .. | .ask backend .. | .step backend _ =>
    backend

end Fake.Request

/-- What the fake service holds. -/
structure Fake.Held where
  /-- Each backend's pure state, by its name. -/
  backends : Array (String × Fake.State) := #[]
  /-- The requests started and neither taken nor withdrawn, each with its
  wait's id and its reply, decided at its start; none for a `next`, whose
  reply is made when it is taken. -/
  pending : Array (UInt64 × Fake.Request × Option Fake.Reply) := #[]
  /-- The waits of the `next`s parked until their session has something to
  take, each with its backend and session. -/
  waiting : Array (UInt64 × String × Nat) := #[]
  /-- Every request handed to it, oldest first. -/
  log : Array Fake.Request := #[]
  deriving Inhabited

/-- The fake backend as a package service. -/
structure Fake where
  /-- Each backend's name and script. -/
  scripts : Array (String × Fake.Script)
  /-- What it holds. Every change to it is one atomic step. -/
  state : IO.Ref Fake.Held
  /-- How the service last given to the runner completes a wait: recorded by
  each start of that service (`serviceOver`), so a check's own step
  (`Fake.step`) wakes a pending `next` as a request's does. -/
  waker : IO.Ref (UInt64 → BaseIO Unit)

namespace Fake

/-- A fake of the backends `scripts`, each a name and its script, holding no
session. -/
def new (scripts : Array (String × Script)) : BaseIO Fake :=
  return { scripts, state := ← IO.mkRef {}, waker := ← IO.mkRef fun _ => pure () }

namespace Held

/-- The pure state of the backend `name`. -/
def backend (held : Held) (name : String) : State :=
  ((held.backends.find? (·.1 == name)).map (·.2)).getD {}

/-- `held` with `state` as the backend `name`'s. -/
def put (held : Held) (name : String) (state : State) : Held :=
  if held.backends.any (·.1 == name) then
    { held with
      backends := held.backends.map fun (held, old) => (held, if held == name then state else old) }
  else { held with backends := held.backends.push (name, state) }

/-- `held` with the `next`s parked on a session that now has something to
take unparked, and their waits, to complete. -/
def wake (held : Held) : Held × List UInt64 :=
  let (ready, parked) :=
    held.waiting.partition fun (_, backend, session) =>
      ((held.backend backend).take session).1.isSome
  ({ held with waiting := parked }, ready.toList.map (·.1))

end Held

/-- Starts `request` as the wait `id` on `held`: whether it was taken, the
waits to complete, and what the service holds after. -/
def startIn (fake : Fake) (id : UInt64) (request : Request) (held : Held) :
    Bool × List UInt64 × Held :=
  let held := { held with log := held.log.push request }
  let answered (reply : Reply) (held : Held) :=
    let (held, woken) := held.wake
    (true, id :: woken, { held with pending := held.pending.push (id, request, some reply) })
  match fake.scripts.find? (·.1 == request.backend) with
  | none =>
    let refused := Refusal.refused s!"no backend {request.backend}"
    match request with
    | .start .. => answered (.started (.error refused)) held
    | .next .. => answered (.batch (.error refused)) held
    | .order .. => answered (.ordered (.error refused)) held
    | .ask .. => answered (.completed (.error refused)) held
    | .step .. => answered .stepped held
  | some (name, script) =>
    let state := held.backend name
    match request with
    | .start _ start =>
      let (reply, state) := state.start script start
      answered (.started reply) (held.put name state)
    | .order _ session order =>
      let (reply, state) := state.order script session order
      answered (.ordered reply) (held.put name state)
    | .ask _ session (.complete text offset) =>
      answered (.completed (state.ask script session (.complete text offset))) held
    | .step _ session => answered .stepped (held.put name (state.step session))
    | .next _ session =>
      let pending := { held with pending := held.pending.push (id, request, none) }
      if (state.take session).1.isSome then (true, [id], pending)
      else (true, [], { pending with waiting := pending.waiting.push (id, name, session) })

/-- The reply to the wait `id`: a `next`'s is its session's queue, taken
now, and any other's the one decided at its start. -/
def takeIn (id : UInt64) (held : Held) : PackageReply × Held :=
  match held.pending.find? (·.1 == id) with
  | none => (.error (.refused "the request is not pending"), held)
  | some (_, request, reply) =>
    let held := { held with pending := held.pending.filter (·.1 != id) }
    match reply, request with
    | some reply, _ => (.ok (.mk reply), held)
    | none, .next name session =>
      match (held.backend name).take session with
      | (some reply, state) => (.ok (.mk (Reply.batch reply)), held.put name state)
      | (none, _) => (.error (.refused "no events"), held)
    | none, _ => (.error (.refused "no reply"), held)

/-- Withdraws the wait `id`, if it is pending: it is never completed. -/
def cancelIn (id : UInt64) (held : Held) : Held :=
  { held with
    pending := held.pending.filter (·.1 != id)
    waiting := held.waiting.filter (·.1 != id) }

/-- The fake as the port the runner is given, completing its waits through
`completions` as `answer` says. -/
def serviceOver (fake : Fake) (completions : Editor.Job.Completions)
    (answer : Editor.Job.FakeAnswer := .atOnce) : PackageService
    where
  name := serviceName
  start id request := do
    fake.waker.set (answer.complete completions)
    let some request := Request.ofPackage? request | return false
    let (taken, woken) ←
      fake.state.modifyGet fun held =>
          let (taken, woken, held) := fake.startIn id request held
          ((taken, woken), held)
    for wait in woken do
      answer.complete completions wait
    return taken
  take id _ := fake.state.modifyGet (takeIn id)
  cancel id := fake.state.modify (cancelIn id)
  flush id := answer.complete completions id

/-- The fake as the port the runner is given, over `completions`, completing
each wait at once. -/
def service (fake : Fake) (completions : Editor.Job.Completions) : PackageService :=
  fake.serviceOver completions

/-- Whether the fake holds no request: none started and not yet taken or
withdrawn, a parked `next` among them. -/
def quiescent (fake : Fake) : BaseIO Bool :=
  return (← fake.state.get).pending.isEmpty

/-- The fake as a package's own fake of its service, for a stepped stage
(`Stage.stepped`'s `packageFakes`): made over the stage's table and pump, so
each of its completions is a step of the check's. -/
def packageFake (fake : Fake) : Editor.Job.PackageFake where
  name := serviceName
  make completions answer :=
    return { service := fake.serviceOver completions answer, quiescent := fake.quiescent }

/-- A package's own fake of the service over a new fake of `scripts`, made
afresh each time the stage makes it (`PackageFake.make`): so each stepped
run, a fixture's among them (a fixture support's `fakes`), starts with no
session, and what one run left cannot reach the next. -/
def fresh (scripts : Array (String × Script)) : Editor.Job.PackageFake where
  name := serviceName
  make completions answer := do
    let fake ← Fake.new scripts
    return { service := fake.serviceOver completions answer, quiescent := fake.quiescent }

/-- Releases the next held beat of `backend`'s session `session`, from a
check's own thread, and wakes its pending `next`, if it has one, through the
completion the service last given to the runner recorded. -/
def step (fake : Fake) (backend : String) (session : Nat) : BaseIO Unit := do
  let woken ←
    fake.state.modifyGet fun held =>
        (held.put backend ((held.backend backend).step session)).wake.swap
  let waker ← fake.waker.get
  for id in woken do
    waker id

/-- Every request the fake was handed, oldest first. -/
def log (fake : Fake) : BaseIO (Array Request) :=
  return (← fake.state.get).log

/-- The session `number` of `backend`, as the fake holds it now, if it
started one: whether its end is queued among what it says. -/
def sessionOf (fake : Fake) (backend : String) (number : Nat) : BaseIO (Option Session) :=
  return ((← fake.state.get).backend backend).session? number

/-- Every start the fake was handed, oldest first, each with the backend it
names: the context, resume, tag and buffer each session was started
with. -/
def starts (fake : Fake) : BaseIO (Array (String × Start)) :=
  return (← fake.log).filterMap fun
      | .start backend how => some (backend, how)
      | _ => none

/-- Asks the fake service `request` from a job, and reads its reply. -/
def asked (request : Request) : Editor.JobM (Except Refusal Reply) := do
  match ← PackageService.askAs Reply request.toPackage with
  | .ok reply =>
    return .ok reply
  | .error (.refused words) =>
    return .error (.refused words)
  | .error (.noSuchService name) =>
    return .error (.refused s!"no service {name}")

/-- The refusal of a reply of another kind than the request's. -/
def mismatched : Refusal :=
  .refused "the fake answered with a reply of another kind"

/-- Releases the next held beat of `backend`'s session `session`, as a
request from a job: the contract's `advance` in a job. -/
def stepJob (backend : String) (session : Nat) : Editor.JobM Unit :=
  discard <| asked (.step backend session)

/-- The backend `registration` names, its operations asking the fake
service: what a test package registers at `ReplApi.Backend`. -/
def backend (registration : Registration) : Backend :=
  { registration with
    start := fun start => do
      match ← asked (.start registration.name start) with
      | .ok (.started reply) =>
        return reply
      | .ok _ =>
        return .error mismatched
      | .error refusal =>
        return .error refusal
    next := fun session => do
      match ← asked (.next registration.name session) with
      | .ok (.batch reply) =>
        return reply
      | .ok _ =>
        return .error mismatched
      | .error refusal =>
        return .error refusal
    order := fun session order => do
      match ← asked (.order registration.name session order) with
      | .ok (.ordered reply) =>
        return reply
      | .ok _ =>
        return .error mismatched
      | .error refusal =>
        return .error refusal
    ask := fun session query =>
      match query with
      | .complete text offset => do
        match ← asked (.ask registration.name session (.complete text offset)) with
        | .ok (.completed reply) =>
          return reply
        | .ok _ =>
          return .error mismatched
        | .error refusal =>
          return .error refusal }

end Fake

end ReplApiTest
