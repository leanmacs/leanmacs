import Editor.Job
import Editor.PackageService
import ReplApi.Session
import ReplLeanEditor.Session

/-!
# The Lean editor backend's service, `repl-lean-editor`

The package service `repl-lean-editor`, written in Lean
(`PackageService.Maker`, `Package.leanServices`), which holds every session
of the backend `lean-editor` behind one reference, so the REPL's session
job, its order jobs and the evaluation jobs share a session's state
(docs/design/repl.md, "The Lean editor backend"), as acp's `acp-repl` does:

- **Each request is one atomic transition** of a session's rules
  (`ReplLeanEditor/Session.lean`), through `IO.Ref.modifyGet` of
  `State.start`, `State.take` or `State.withdraw`, and the waits it
  completes are completed after it, outside the reference.
- **A `next` answered at once takes the events queued when it starts**, so
  an input's first batch is its `turnStarted` alone: the evaluation has not
  run, since it waits for the editor thread to take the post. A `next` of a
  session with nothing queued parks, and is completed by the transition
  that queues an event; it then takes what is queued when it is taken.
- **A cancel withdraws its wait** wherever it is held, and keeps the rest.
- **Its requests** are plain arguments (`Request.toPackage`,
  `Request.ofPackage?`), and its replies one type of its own (`Reply`),
  read back by the typed asks (`Ask`); every refusal of a session is a
  reply, so a request naming a session it does not hold is answered `.ok`
  with its own refusal (`no session 7`).

Pinned by `ReplLeanEditorTest.serviceChecks`, which runs the port's contract
on it (`JobContract.PackageStepped.madeRig`).
-/

namespace ReplLeanEditor

open Editor (Argument PackageRequest PackageService)

/-- The service's name. -/
def serviceName : String :=
  "repl-lean-editor"

/-- A request of the service. -/
inductive Request where
  /-- Make a session on `slot`, of `generation`. -/
  | create (slot : Editor.Evaluation.Slot) (generation : Nat)
  /-- Take `session`'s next events: a long poll. -/
  | next (session : Nat)
  /-- Give `session` the input `text`. -/
  | input (session : Nat) (text : String)
  /-- Interrupt `session`'s turn in flight. -/
  | interrupt (session : Nat)
  /-- Stop `session`. -/
  | stop (session : Nat)
  /-- The evaluation of `turn` begins, with `generation` in force. -/
  | begin (session turn generation : Nat)
  /-- The fresh slot of `turn`'s restart was started, or refused. -/
  | restarted (session turn : Nat) (started : Except String Editor.Evaluation.Started)
  /-- The evaluation of `turn` settled. -/
  | settle (session turn : Nat) (settled : Settled)
  /-- The program of `turn` ran on the editor thread. -/
  | result (session turn : Nat) (printed : Except String (Option String))
  deriving Repr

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
  deriving Repr, TypeName

namespace Arguments

/-- A severity as a word. -/
def severityWord : Editor.Evaluation.Severity → String
  | .information => "information"
  | .warning => "warning"
  | .error => "error"

/-- The severity a word names. -/
def severity? : String → Option Editor.Evaluation.Severity
  | "information" => some .information
  | "warning" => some .warning
  | "error" => some .error
  | _ => none

/-- `messages` as arguments: their count, then each one's severity, line,
column and text. -/
def messages (messages : Array Editor.Evaluation.Message) : List Argument :=
  .nat messages.size ::
    messages.toList.flatMap fun message =>
      [.str (severityWord message.severity), .nat message.line, .nat message.column,
        .str message.text]

/-- `count` messages off the front of `arguments`, and the rest. -/
def messages? : Nat → List Argument → Option (Array Editor.Evaluation.Message × List Argument)
  | 0, rest => some (#[], rest)
  | count + 1, .str word :: .nat line :: .nat column :: .str text :: rest => do
    let severity ← severity? word
    let (more, rest) ← messages? count rest
    return (#[{ severity, line, column, text }] ++ more, rest)
  | _ + 1, _ => none

/-- `settled` as arguments. -/
def settled : Settled → List Argument
  | .ran found after program => .str "ran" :: messages found ++ [.nat after.number, .bool program]
  | .refused reason => [.str "refused", .str reason]

/-- The settled outcome `arguments` hold, wholly. -/
def settled? : List Argument → Option Settled
  | [.str "refused", .str reason] => some (.refused reason)
  | .str "ran" :: .nat count :: rest => do
    match ← messages? count rest with
    | (found, [.nat after, .bool program]) =>
      some (.ran found { number := after } program)
    | _ =>
      none
  | _ => none

/-- A start's answer as arguments. -/
def started : Except String Editor.Evaluation.Started → List Argument
  | .ok fresh => [.str "ok", .nat fresh.slot.number, .nat fresh.generation]
  | .error reason => [.str "error", .str reason]

/-- The start's answer `arguments` hold, wholly. -/
def started? : List Argument → Option (Except String Editor.Evaluation.Started)
  | [.str "ok", .nat slot, .nat generation] => some (.ok { slot := { number := slot }, generation })
  | [.str "error", .str reason] => some (.error reason)
  | _ => none

/-- What a refusal is as arguments, before its reason: a list a reason
appended to makes the refusal (`printed`), as the loop appends one to a
job asked for if a command does not run to its end. -/
def refusal : List Argument :=
  [.str "error"]

/-- A printed value or a refusal as arguments. -/
def printed : Except String (Option String) → List Argument
  | .ok none => [.str "none"]
  | .ok (some text) => [.str "some", .str text]
  | .error reason => refusal ++ [.str reason]

/-- The printed value or refusal `arguments` hold, wholly. -/
def printed? : List Argument → Option (Except String (Option String))
  | [.str "none"] => some (.ok none)
  | [.str "some", .str text] => some (.ok (some text))
  | [.str "error", .str reason] => some (.error reason)
  | _ => none

end Arguments

namespace Request

/-- The operation's word and its arguments. -/
def parts : Request → String × List Argument
  | .create slot generation => ("create", [.nat slot.number, .nat generation])
  | .next session => ("next", [.nat session])
  | .input session text => ("input", [.nat session, .str text])
  | .interrupt session => ("interrupt", [.nat session])
  | .stop session => ("stop", [.nat session])
  | .begin session turn generation => ("begin", [.nat session, .nat turn, .nat generation])
  | .restarted session turn started =>
    ("restarted", .nat session :: .nat turn :: Arguments.started started)
  | .settle session turn settled =>
    ("settle", .nat session :: .nat turn :: Arguments.settled settled)
  | .result session turn printed =>
    ("result", .nat session :: .nat turn :: Arguments.printed printed)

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
    | "create", [.nat slot, .nat generation] => some (.create { number := slot } generation)
    | "next", [.nat session] => some (.next session)
    | "input", [.nat session, .str text] => some (.input session text)
    | "interrupt", [.nat session] => some (.interrupt session)
    | "stop", [.nat session] => some (.stop session)
    | "begin", [.nat session, .nat turn, .nat generation] => some (.begin session turn generation)
    | "restarted", .nat session :: .nat turn :: rest =>
      (Arguments.started? rest).map (.restarted session turn)
    | "settle", .nat session :: .nat turn :: rest =>
      (Arguments.settled? rest).map (.settle session turn)
    | "result", .nat session :: .nat turn :: rest =>
      (Arguments.printed? rest).map (.result session turn)
    | _, _ => none

/-- The session `request` names; none for `create`. -/
def session? : Request → Option Nat
  | .create .. => none
  | .next session | .input session _ | .interrupt session | .stop session | .begin session .. |
    .restarted session .. | .settle session .. | .result session .. => some session

end Request

/-- What the service holds. -/
structure State where
  /-- Every session, oldest first. -/
  sessions : Array Session := #[]
  /-- The requests started and neither taken nor withdrawn, each with its
  wait's id and the reply decided at its start; none for a parked `next`,
  whose reply is made when taken. -/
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
    let (events, session) := session.take
    (.batch (.ok { events }), session)

/-- The reply to `request` decided at its start, with `state` after it; none
for a `next` that parks. -/
def decide (state : State) (request : Request) : Option Reply × State :=
  match request with
  | .create slot generation =>
    let number := state.sessions.size + 1
    (some (.created number),
      { state with sessions := state.sessions.push (Session.new number slot generation) })
  | request =>
    let number := (request.session?).getD 0
    match state.session? number with
    | none =>
      (some
          (match request with
          | .next _ => .batch (.error (.noSession number))
          | .input .. | .stop _ | .begin .. | .restarted .. | .settle .. =>
            .step (.error (.noSession number))
          | _ => .done (.error (.noSession number))),
        state)
    | some session =>
      match request with
      | .next _ =>
        if ready session then
          let (reply, session) := batchOf session
          (some reply, state.put session)
        else (none, state)
      | .input _ text =>
        match session.input text with
        | .ok (session, step) => (some (.step (.ok step)), state.put session)
        | .error refusal => (some (.step (.error refusal)), state)
      | .interrupt _ => (some (.done (.ok ())), state.put session.interrupt)
      | .stop _ =>
        let (session, step) := session.stop
        (some (.step (.ok step)), state.put session)
      | .begin _ turn generation =>
        let (session, step) := session.begin turn generation
        (some (.step (.ok step)), state.put session)
      | .restarted _ turn started =>
        let (session, step) := session.restarted turn started
        (some (.step (.ok step)), state.put session)
      | .settle _ turn settled =>
        let (session, step) := session.settle turn settled
        (some (.step (.ok step)), state.put session)
      | .result _ turn printed => (some (.done (.ok ())), state.put (session.result turn printed))
      | .create .. => (none, state)

/-- Whether the parked `next` of `session` number can be completed. -/
def readyFor (state : State) : Request → Bool
  | .next number => ((state.session? number).map ready).getD true
  | _ => true

/-- `state` with every parked wait that can be completed unparked, and those
waits. -/
def wake (state : State) : State × List UInt64 :=
  let (ready, parked) :=
    state.parked.partition fun id =>
      match state.pending.find? (·.1 == id) with
      | some (_, request, _) => state.readyFor request
      | none => false
  ({ state with parked }, ready.toList)

/-- Starts `request` as the wait `id`: the waits to complete, and `state`
after it. -/
def start (id : UInt64) (request : Request) (state : State) : List UInt64 × State :=
  let (reply, state) := state.decide request
  let state := { state with pending := state.pending.push (id, request, reply) }
  let state := if reply.isNone then { state with parked := state.parked.push id } else state
  let own := if state.parked.contains id then [] else [id]
  let (state, woken) := state.wake
  (own ++ woken, state)

/-- The reply to the wait `id`, made now for a parked `next`, and `state`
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

/-- The service `repl-lean-editor` as the package brings it: each host makes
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
def create (slot : Editor.Evaluation.Slot) (generation : Nat) :
    Editor.JobM (Except ReplApi.Refusal Nat) := do
  match ← ask (.create slot generation) with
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

end Ask

end ReplLeanEditor
