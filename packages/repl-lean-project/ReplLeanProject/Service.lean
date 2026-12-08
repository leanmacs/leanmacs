import Editor.Job
import Editor.PackageService
import ReplApi.Session
import ReplLeanProject.Session

/-!
# The Lean project backend's service, `repl-lean-project`

The package service `repl-lean-project`, written in Lean
(`PackageService.Maker`, `Package.leanServices`), which holds every session
of the backend `lean-project` behind one reference, so the REPL's session
job, its order jobs and the job that owns each session's child share a
session's state (docs/design/repl.md, "The Lean project backend"), as
`repl-lean-editor`'s service does:

- **Each request is one atomic transition** of a session's rules
  (`ReplLeanProject/Session.lean`), through `IO.Ref.modifyGet` of
  `State.start`, `State.take` or `State.withdraw`, and the waits it
  completes are completed after it, outside the reference.
- **Two requests are long polls.** A `next` of a session with nothing
  queued parks, and is completed by the transition that queues an event;
  it then takes what is queued when it is taken. A `take` of the child's
  job that has nothing to hand parks, and is completed by the transition
  that gives it something, its answer decided then: an input once the
  child is ready, the child's readiness with an input held, or the end of
  the session or of its epoch, which answers `done`.
- **A block the child printed is decoded inside the transition**
  (`answered`, with `Protocol.decode`), so every request is plain
  arguments.
- **A cancel withdraws its wait** wherever it is held, and keeps the rest.
- **Its requests** are plain arguments (`Request.toPackage`,
  `Request.ofPackage?`), and its replies one type of its own (`Reply`),
  read back by the typed asks (`Ask`); every refusal of a session is a
  reply, so a request naming a session it does not hold is answered `.ok`
  with its own refusal (`no session 7`).

Pinned by `ReplLeanProjectTest.serviceChecks`, which runs the port's contract
on it (`JobContract.PackageStepped.madeRig`).
-/

namespace ReplLeanProject

open Editor (Argument PackageRequest PackageService)

/-- The service's name. -/
def serviceName : String :=
  "repl-lean-project"

/-- A request of the service. -/
inductive Request where
  /-- Make a session whose child runs in `directory`. -/
  | create (directory : String)
  /-- Take `session`'s next events: a long poll. -/
  | next (session : Nat)
  /-- Give `session` the input `text`. -/
  | input (session : Nat) (text : String)
  /-- Interrupt `session`'s turn in flight. -/
  | interrupt (session : Nat)
  /-- Stop `session`. -/
  | stop (session : Nat)
  /-- The child of `epoch` is about to start: where, or `done`. -/
  | begin (session epoch : Nat)
  /-- The child of `epoch` answered its probe. -/
  | ready (session epoch : Nat)
  /-- The child of `epoch` takes its next command: a long poll. -/
  | take (session epoch : Nat)
  /-- The child of `epoch` answered the command it was handed with `block`. -/
  | answered (session epoch : Nat) (block : String)
  /-- The child of `epoch` failed, for `words`. -/
  | failed (session epoch : Nat) (words : String)
  deriving DecidableEq, Repr

/-- A reply of the service. -/
inductive Reply where
  /-- `create`'s: the session's number. -/
  | created (session : Nat)
  /-- `next`'s. -/
  | batch (reply : Except ReplApi.Refusal ReplApi.Batch)
  /-- What a transition hands its caller to do. -/
  | step (reply : Except ReplApi.Refusal Step)
  /-- A transition that hands back nothing. -/
  | done (reply : Except ReplApi.Refusal Unit)
  /-- `begin`'s: the directory, or none when the child is not to start. -/
  | begun (reply : Except ReplApi.Refusal (Option String))
  /-- `take`'s. -/
  | taken (reply : Except ReplApi.Refusal Taken)
  deriving Repr, TypeName

namespace Request

/-- The operation's word and its arguments. -/
def parts : Request → String × List Argument
  | .create directory => ("create", [.str directory])
  | .next session => ("next", [.nat session])
  | .input session text => ("input", [.nat session, .str text])
  | .interrupt session => ("interrupt", [.nat session])
  | .stop session => ("stop", [.nat session])
  | .begin session epoch => ("begin", [.nat session, .nat epoch])
  | .ready session epoch => ("ready", [.nat session, .nat epoch])
  | .take session epoch => ("take", [.nat session, .nat epoch])
  | .answered session epoch block => ("answered", [.nat session, .nat epoch, .str block])
  | .failed session epoch words => ("failed", [.nat session, .nat epoch, .str words])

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
    | "create", [.str directory] => some (.create directory)
    | "next", [.nat session] => some (.next session)
    | "input", [.nat session, .str text] => some (.input session text)
    | "interrupt", [.nat session] => some (.interrupt session)
    | "stop", [.nat session] => some (.stop session)
    | "begin", [.nat session, .nat epoch] => some (.begin session epoch)
    | "ready", [.nat session, .nat epoch] => some (.ready session epoch)
    | "take", [.nat session, .nat epoch] => some (.take session epoch)
    | "answered", [.nat session, .nat epoch, .str block] => some (.answered session epoch block)
    | "failed", [.nat session, .nat epoch, .str words] => some (.failed session epoch words)
    | _, _ => none

/-- The session `request` names; none for `create`. -/
def session? : Request → Option Nat
  | .create _ => none
  | .next session | .input session _ | .interrupt session | .stop session | .begin session _ |
    .ready session _ | .take session _ | .answered session .. | .failed session .. => some session

/-- The reply that refuses `request` with `refusal`, in the reply's kind. -/
def refusedWith (request : Request) (refusal : ReplApi.Refusal) : Reply :=
  match request with
  | .next _ => .batch (.error refusal)
  | .interrupt _ | .stop _ => .step (.error refusal)
  | .begin .. => .begun (.error refusal)
  | .take .. => .taken (.error refusal)
  | .create _ | .input .. | .ready .. | .answered .. | .failed .. => .done (.error refusal)

end Request

/-- What the service holds. -/
structure State where
  /-- Every session, oldest first. -/
  sessions : Array Session := #[]
  /-- The requests started and neither taken nor withdrawn, each with its
  wait's id and its reply once decided; none for a parked request, and for
  a woken `next`, whose reply is made when taken. -/
  pending : Array (UInt64 × Request × Option Reply) := #[]
  /-- The waits of the pending requests not yet completed. -/
  parked : Array UInt64 := #[]
  deriving Inhabited

namespace State

/-- The session `number`, if it was made. -/
def session? (state : State) (number : Nat) : Option Session :=
  state.sessions.find? (·.number == number)

/-- `state` with `session` in place of the one of its number. -/
def put (state : State) (session : Session) : State :=
  { state with
    sessions :=
      state.sessions.map fun held => if held.number == session.number then session else held }

/-- Whether a `next` of `session` can be answered now: it has events
queued, or it has ended. -/
def ready (session : Session) : Bool :=
  !session.queue.isEmpty || session.ended

/-- The reply to a `next` of `session` now, and the session after it. -/
def batchOf (session : Session) : Reply × Session :=
  if session.queue.isEmpty then (.batch (.error .ended), session)
  else
    let (events, session) := session.drain
    (.batch (.ok { events }), session)

/-- The reply to the take of `epoch` of the session `number` now, with
`state` after it; none when it waits. -/
def takeOf (state : State) (number epoch : Nat) : Option Reply × State :=
  match state.session? number with
  | none => (some (.taken (.error (.noSession number))), state)
  | some session =>
    match session.take epoch with
    | (some taken, session) => (some (.taken (.ok taken)), state.put session)
    | (none, _) => (none, state)

/-- The reply to `request` decided at its start, with `state` after it; none
for a `next` or a `take` that parks. -/
def decide (state : State) (request : Request) : Option Reply × State :=
  match request with
  | .create directory =>
    let number := state.sessions.size + 1
    (some (.created number),
      { state with sessions := state.sessions.push (Session.new number directory) })
  | .take number epoch => state.takeOf number epoch
  | request =>
    let number := (request.session?).getD 0
    match state.session? number with
    | none => (some (request.refusedWith (.noSession number)), state)
    | some session =>
      match request with
      | .next _ =>
        if ready session then
          let (reply, session) := batchOf session
          (some reply, state.put session)
        else (none, state)
      | .input _ text =>
        match session.input text with
        | .ok session => (some (.done (.ok ())), state.put session)
        | .error refusal => (some (.done (.error refusal)), state)
      | .interrupt _ =>
        let (session, step) := session.interrupt
        (some (.step (.ok step)), state.put session)
      | .stop _ =>
        let (session, step) := session.stop
        (some (.step (.ok step)), state.put session)
      | .begin _ epoch => (some (.begun (.ok (session.begin epoch))), state)
      | .ready _ epoch => (some (.done (.ok ())), state.put (session.ready epoch))
      | .answered _ epoch block =>
        (some (.done (.ok ())), state.put (session.answered epoch (Protocol.decode block)))
      | .failed _ epoch words =>
        (some (.done (.ok ())), state.put (session.childFailed epoch words))
      | .create _ | .take .. => (none, state)

/-- `state` with every parked wait that can be completed unparked, a
parked `take`'s reply decided, and those waits, oldest first. -/
def wake (state : State) : State × List UInt64 :=
  state.parked.foldl (init := ({ state with parked := #[] }, [])) fun (state, woken) id =>
    match state.pending.find? (·.1 == id) with
    | none => (state, woken)
    | some (_, request, _) =>
      match request with
      | .take number epoch =>
        match state.takeOf number epoch with
        | (some reply, state) =>
          ({ state with
              pending :=
                state.pending.map fun held =>
                  if held.1 == id then (id, request, some reply) else held },
            woken ++ [id])
        | (none, state) => ({ state with parked := state.parked.push id }, woken)
      | .next number =>
        if ((state.session? number).map ready).getD true then (state, woken ++ [id])
        else ({ state with parked := state.parked.push id }, woken)
      | _ => (state, woken ++ [id])

/-- Starts `request` as the wait `id`: the waits to complete, and `state`
after it. -/
def start (id : UInt64) (request : Request) (state : State) : List UInt64 × State :=
  let (reply, state) := state.decide request
  let state := { state with pending := state.pending.push (id, request, reply) }
  let state := if reply.isNone then { state with parked := state.parked.push id } else state
  let own := if state.parked.contains id then [] else [id]
  let (state, woken) := state.wake
  (own ++ woken, state)

/-- The reply to the wait `id`, made now for a woken `next`, and `state`
after it is taken. -/
def take (id : UInt64) (state : State) : Except String Reply × State :=
  match state.pending.find? (·.1 == id) with
  | none => (.error "the request is not pending", state)
  | some (_, request, reply) =>
    let state :=
      { state with
        pending := state.pending.filter (·.1 != id), parked := state.parked.filter (· != id) }
    match reply, request with
    | some reply, _ => (.ok reply, state)
    | none, .next number =>
      match state.session? number with
      | none => (.ok (.batch (.error (.noSession number))), state)
      | some session =>
        let (reply, session) := batchOf session
        (.ok reply, state.put session)
    | none, _ => (.error "no reply", state)

/-- `state` with the wait `id` withdrawn wherever it is held: never
completed after. -/
def withdraw (id : UInt64) (state : State) : State :=
  { state with
    pending := state.pending.filter (·.1 != id), parked := state.parked.filter (· != id) }

/-- Whether the service holds no wait. -/
def quiescent (state : State) : Bool :=
  state.pending.isEmpty

end State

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

/-- The service `repl-lean-project` as the package brings it: each host makes
it once, holding no session, over its runner's completions. -/
def Service.maker : PackageService.Maker where
  name := serviceName
  make complete := do
    let state ← IO.mkRef ({} : State)
    return { service := Service.over state complete, quiescent := return (← state.get).quiescent }

namespace Ask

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
  .refused s!"{serviceName} answered with a reply of another kind"

/-- Asks `create`: the session's number. -/
def create (directory : String) : Editor.JobM (Except ReplApi.Refusal Nat) := do
  match ← ask (.create directory) with
  | .ok (.created session) =>
    return .ok session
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

/-- Asks `request`, whose reply is a step. -/
def step (request : Request) : Editor.JobM (Except ReplApi.Refusal Step) := do
  match ← ask request with
  | .ok (.step reply) =>
    return reply
  | .ok _ =>
    return .error mismatched
  | .error refusal =>
    return .error refusal

/-- Asks `request`, whose reply is `done`. -/
def done (request : Request) : Editor.JobM (Except ReplApi.Refusal Unit) := do
  match ← ask request with
  | .ok (.done reply) =>
    return reply
  | .ok _ =>
    return .error mismatched
  | .error refusal =>
    return .error refusal

/-- Asks `begin` of the child of `epoch` of `session`: its directory, or none
when it is not to start. -/
def begin (session epoch : Nat) : Editor.JobM (Except ReplApi.Refusal (Option String)) := do
  match ← ask (.begin session epoch) with
  | .ok (.begun reply) =>
    return reply
  | .ok _ =>
    return .error mismatched
  | .error refusal =>
    return .error refusal

/-- The child of `epoch` of `session` takes its next command: a long poll. -/
def take (session epoch : Nat) : Editor.JobM (Except ReplApi.Refusal Taken) := do
  match ← ask (.take session epoch) with
  | .ok (.taken reply) =>
    return reply
  | .ok _ =>
    return .error mismatched
  | .error refusal =>
    return .error refusal

end Ask

end ReplLeanProject
