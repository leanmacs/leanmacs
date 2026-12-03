import Editor.Job.Fake
import LspApiTest.Contract

/-!
# The fake of the service `lsp`

A `PackageService` named `lsp`, published for other packages' tests, over a
scripted language server in memory: so a check of a consumer runs sessions
on the runner with no crate and no child.

- **Its bookkeeping is the protocol's model.** Each session keeps a
  `Protocol.State`, and every request and every move of the scripted server
  goes through `Protocol.State.step`, so the fake keeps the theorems' rules
  (`LspApiTest/Protocol/Theorems.lean`) by construction, and the contract
  holds it to them (`LspApiTest/Contract.lean`).
- **The script** says what the server does for each notice, hover,
  completion and resolve (`Fake.Script`): `canonical`, the contract's
  scenario. Between requests
  the server may also send by itself (`Fake.serverSends`), through the same
  model: a late publish, a request of its own, which the fake, playing the
  implementation, answers at once, or a crash. A server may also exit at
  once (`Fake.exits`), as a child whose death the service sees before Lean
  takes another event: every later request of the session is refused while
  its `ended` waits for a `next`.
- **The server's moves wait in an outbox** until a `next` takes them, and
  go through the model then, in order: so a hover's answer withdrawn by a
  later hover, or a closed document's diagnostics, is dropped even when the
  server sent it before the withdrawal, as the interface's rule says (an
  event reaches Lean when a `next` takes it).
- **A completion's items can be resolved** once a `next` hands its answer
  over: the fake keeps the last completion answer handed over in each
  session, as the interface says, drops it when its document is closed, and
  refuses a resolve of any other.
- **A request completes** as the stage says (`FakeAnswer`): `start`,
  `send`, `hover`, `complete`, `resolve` and `end` at once; `next` at once when the outbox gives
  an event, and otherwise once a request or a move of the server's gives
  one, or never if it is withdrawn first. A second `next` of a session
  while one is pending is refused at its start, and so is a `next` once
  the session's `ended` has been handed over. Once its end is decided, the
  server's moves are dropped, so no event follows `ended`.
- **It records** every request with the session's model state it arrived
  in and the thread that handed it (`Fake.log`), each session's trace of
  the model's actions (`Fake.trace`), and says when it holds no request
  (`Fake.quiescent`).

It is made once and given to the runner over a table of waits: as a
`PackageService` directly (`Fake.service`), or on a stepped stage as a
package's fake (`Fake.packageFake`, `Stage.stepped`); or made afresh by each
stage that makes it (`Fake.fresh`). `Fake.Flaws` makes a fake that breaks
one rule, for the contract's own tests.
-/

namespace LspApiTest

open LspApi
open Editor (PackageError PackageReply PackageService HangGuard)

/-- What a scripted server does. -/
inductive Fake.Move where
  /-- Reports its progress. -/
  | state (progress : Progress)
  /-- Publishes the diagnostics of the document `path`, at `version`. -/
  | publish (path : String) (version : Option Nat) (items : Array Diagnostic)
  /-- Answers the hover `request` with `contents`, of `range`. -/
  | respond (request : Nat) (contents : String) (range : Option LspApi.Range)
  /-- Answers the completion `request` of the document `path`, asked with
  `ticket`, with `answer`. -/
  | answerCompletion (request ticket : Nat) (path : String) (answer : LspApi.Completion.Answer)
  /-- Answers the resolve `request`, asked with `ticket`, with
  `documentation`. -/
  | answerResolve (request ticket : Nat) (documentation : Option Editor.Completion.Documentation)
  /-- Makes the request `id` of the client, which the fake answers at
  once. -/
  | ask (id : Nat)
  /-- Exits with `code`, ending the connection. -/
  | exit (code : Int)
  deriving Repr, Inhabited

/-- A scripted server. -/
structure Fake.Script where
  /-- The encoding its positions are in. -/
  encoding : Encoding
  /-- How it takes a document's changes. -/
  sync : Sync
  /-- What it does when the document `path` is opened at `version` with
  `text`. -/
  onOpen : (path : String) → (version : Nat) → (text : String) → List Fake.Move
  /-- What it does when the document `path` changes to `version` by
  `changes`. -/
  onChange : (path : String) → (version : Nat) → (changes : Array Change) → List Fake.Move
  /-- What it does when the document `path` is saved. -/
  onSave : (path : String) → List Fake.Move
  /-- Its answer to a hover of the document `path` at `position`: the
  contents and their span. -/
  onHover : (path : String) → (position : Position) → String × Option LspApi.Range
  /-- Its answer to a completion of the document `path` at `position`:
  empty and complete unless a script says. -/
  onComplete : (path : String) → (position : Position) → LspApi.Completion.Answer := fun _ _ => {}
  /-- Its answer to a resolve of `item`: the item's documentation, none
  unless a script says. -/
  onResolve : (item : LspApi.Completion.Item) → Option Editor.Completion.Documentation := fun _ =>
    none

/-- The rules a flawed fake breaks, for the contract's own tests. The fake
keeps every rule with `Fake.Flaws.none`. -/
structure Fake.Flaws where
  /-- A withdrawn hover's answer is handed over all the same. -/
  deliversWithdrawn : Bool := false
  /-- A closed document's diagnostics are handed over all the same. -/
  deliversAfterClose : Bool := false
  /-- A withdrawn `next` is completed all the same, once events come. -/
  completesWithdrawn : Bool := false
  /-- A withdrawn completion's answer is handed over all the same. -/
  deliversWithdrawnCompletion : Bool := false
  deriving Repr, Inhabited

/-- A fake that keeps every rule. -/
def Fake.Flaws.none : Fake.Flaws :=
  {}

/-- One session of the fake. -/
structure Fake.Session where
  /-- Its number, which every request names. -/
  number : Nat
  /-- The protocol's model of it. -/
  protocol : Protocol.State := .init
  /-- The events handed over to a `next` that completed and not yet taken,
  oldest first. -/
  queue : Array LspApi.Event := #[]
  /-- The server's moves not yet handed over, oldest first. -/
  outbox : Array Fake.Move := #[]
  /-- The wait of its pending `next`. -/
  waiting : Option UInt64 := none
  /-- Its end, once decided: by an `end`, or by the server's exit. -/
  ending : Option Stop := none
  /-- Whether its last event has been handed over. -/
  last : Bool := false
  /-- The id of the next request the client sends: the next hover's,
  completion's or resolve's number, or the `shutdown`'s. -/
  nextRequest : Nat := 1
  /-- Each open document's last version. -/
  versions : List (String × Nat) := []
  /-- The last completion answer handed over, whose items a resolve may
  name: its ticket, its document and its items. -/
  resolvable : Option (Nat × String × Array LspApi.Completion.Item) := none
  /-- The model's actions, oldest first. -/
  trace : Array Protocol.Action := #[]
  deriving Repr, Inhabited

/-- What the fake holds. -/
structure Fake.State where
  /-- Every session started, oldest first. -/
  sessions : Array Fake.Session := #[]
  /-- The requests started and neither taken nor withdrawn, each with its
  wait's id and its reply, decided at its start; a `next`'s is made when it
  is taken. -/
  pending : Array (UInt64 × Request × PackageReply) := #[]
  /-- The waits withdrawn while a `next` of theirs was pending, which a flawed
  fake completes all the same. -/
  withdrawn : Array UInt64 := #[]
  /-- Every request the fake was handed, with its session's model state as it
  arrived and the thread that handed it, oldest first. -/
  log : Array (Request × Protocol.State × UInt64) := #[]
  deriving Inhabited

/-- The fake of the service `lsp`. -/
structure Fake where
  /-- Its server's script. -/
  script : Fake.Script
  /-- The rules it breaks. -/
  flaws : Fake.Flaws := .none
  /-- What it holds. Every change to it is one atomic step. -/
  state : IO.Ref Fake.State
  /-- How the service last given to the runner completes a wait: recorded by
  each start of that service (`serviceOver`), so the server's own sends
  (`serverSends`) wake a pending `next` as a request's moves do. -/
  waker : IO.Ref (UInt64 → BaseIO Unit)

namespace Fake

/-- The contract's scenario: an open of the text `Contract.text` gives
`checking`, the mismatch at the open's version and `checked`; a change
gives `checking`, no diagnostics at the change's version and `checked`; a
save gives nothing; a hover answers `x : Nat` of the span 0:4–0:5; a
completion answers `Contract.completed`; and a resolve answers the markdown
`Contract.resolvedText`. -/
def canonical : Script where
  encoding := Contract.encoding
  sync := Contract.sync
  onOpen path version text :=
    [.state .checking,
      .publish path (some version) (if text == Contract.text then #[Contract.mismatch] else #[]),
      .state .checked]
  onChange path version _ := [.state .checking, .publish path (some version) #[], .state .checked]
  onSave _ := []
  onHover _ _ := (Contract.hoverContents, Contract.hoverRange)
  onComplete _ _ := Contract.completed
  onResolve _ := some (.markdown Contract.resolvedText)

/-- A fake over `script`, breaking the rules `flaws` names. -/
def new (script : Script := canonical) (flaws : Flaws := .none) : BaseIO Fake :=
  return { script, flaws, state := ← IO.mkRef {}, waker := ← IO.mkRef fun _ => pure () }

/-- `session` after the server's `moves`: a request of its own is answered at
once, through the model, and every other move waits in the outbox. Once the
session's end is decided, by an `end` or by the server's exit, every move is
dropped, so no event follows its `ended`. -/
def Session.push (session : Session) (moves : List Move) : Session :=
  if session.ending.isSome then session
  else
    moves.foldl
      (fun session move =>
        match move with
        | .ask id =>
          match session.protocol.step (.ask id) |>.bind (·.step (.answer id)) with
          | none => session
          | some protocol =>
            { session with
              protocol, trace := session.trace ++ #[.ask id, .answer id] }
        | move => { session with outbox := session.outbox.push move })
      session

/-- `session` with the action `action` taken by its model, and `event` handed
over when the model hands it to Lean (or `forced`); unchanged when the model
refuses it. -/
def Session.through (session : Session) (action : Protocol.Action) (event : LspApi.Event)
    (forced : Bool) : Session :=
  match session.protocol.step action with
  | none => session
  | some protocol =>
    let reaches := protocol.delivered.length > session.protocol.delivered.length || forced
    { session with
      protocol, trace := session.trace.push action
      queue := if reaches then session.queue.push event else session.queue }

/-- `session` after the server's `move` is handed over. -/
def deliver (fake : Fake) (session : Session) : Move → Session
  | .state progress =>
    if session.protocol.closed then session
    else { session with queue := session.queue.push (.state progress) }
  | .publish path version items =>
    session.through (.publish path) (.diagnostics path version fake.script.encoding items)
      fake.flaws.deliversAfterClose
  | .respond request contents range =>
    session.through (.respond request) (.hover request fake.script.encoding contents range)
      fake.flaws.deliversWithdrawn
  | .answerCompletion request ticket path answer =>
    let after :=
      session.through (.respond request) (.completion ticket fake.script.encoding answer)
        fake.flaws.deliversWithdrawnCompletion
    if after.queue.size > session.queue.size then
      { after with resolvable := some (ticket, path, answer.items) }
    else after
  | .answerResolve request ticket documentation =>
    session.through (.respond request) (.resolved ticket documentation) false
  | .ask _ => session
  | .exit code =>
    match session.protocol.step .close with
    | none => session
    | some protocol =>
      { session with
        protocol, trace := session.trace.push .close
        ending := session.ending.orElse fun _ => some (.exited code) }

/-- `session` with its outbox handed over through the model, in order, and its
end after it once decided. -/
def handOver (fake : Fake) (session : Session) : Session :=
  let session := session.outbox.foldl fake.deliver { session with outbox := #[] }
  match session.ending, session.last with
  | some why, false =>
    { session with
      queue := session.queue.push (.ended why), last := true }
  | _, _ => session

/-- The session `number`, if the fake started it. -/
def State.session? (state : State) (number : Nat) : Option Session :=
  state.sessions.find? (·.number == number)

/-- `state` with the session `session` in place of the one of its number. -/
def State.put (state : State) (session : Session) : State :=
  { state with
    sessions :=
      state.sessions.map fun held => if held.number == session.number then session else held }

/-- A refusal of the service. -/
def refusal (reason : String) : PackageReply :=
  .error (.refused reason)

/-- The model's notification of a notice. -/
def notification : Notice → Protocol.Notice
  | .open path .. => .didOpen path
  | .change path .. => .didChange path
  | .save path => .didSave path
  | .close path => .didClose path

/-- What the fake does with the notice `notice` to `session`: the session
after it and the reply. -/
def sendNotice (fake : Fake) (session : Session) (notice : Notice) : Session × PackageReply :=
  match notice, session.protocol.step (.notify (notification notice)) with
  | _, none => (session, refusal s!"the notice {repr notice} is refused")
  | .open path version text, some protocol =>
    ({ session with
            protocol, trace := session.trace.push (.notify (.didOpen path))
            versions := (path, version) :: session.versions }.push
        (fake.script.onOpen path version text),
      .ok (.mk ({} : Sent)))
  | .change path version changes, some protocol =>
    if (session.versions.lookup path).any (version ≤ ·) then
      (session, refusal s!"the version {version} of {path} is not greater than its last")
    else
      ({ session with
              protocol, trace := session.trace.push (.notify (.didChange path))
              versions := (path, version) :: session.versions.filter (·.1 != path) }.push
          (fake.script.onChange path version changes),
        .ok (.mk ({} : Sent)))
  | .save path, some protocol =>
    ({ session with
            protocol, trace := session.trace.push (.notify (.didSave path)) }.push
        (fake.script.onSave path),
      .ok (.mk ({} : Sent)))
  | .close path, some protocol =>
    ({ session with
        protocol, trace := session.trace.push (.notify (.didClose path))
        versions := session.versions.filter (·.1 != path)
        resolvable := session.resolvable.filter (·.2.1 != path) },
      .ok (.mk ({} : Sent)))

/-- What the fake does with a hover of `path` at `position` in `session`. -/
def hover (fake : Fake) (session : Session) (path : String) (position : Position) :
    Session × PackageReply :=
  let request := session.nextRequest
  match session.protocol.step (.request request (.hover path)) with
  | none => (session, refusal s!"the document {path} is not open")
  | some protocol =>
    let (contents, range) := fake.script.onHover path position
    ({ session with
            protocol, nextRequest := request + 1,
            trace := session.trace.push (.request request (.hover path)) }.push
        [.respond request contents range],
      .ok (.mk ({ request } : Asked)))

/-- What the fake does with a completion of `path` at `position` in
`session`, asked with `ticket`. -/
def complete (fake : Fake) (session : Session) (ticket : Nat) (path : String)
    (position : Position) : Session × PackageReply :=
  let request := session.nextRequest
  match session.protocol.step (.request request (.completion path)) with
  | none => (session, refusal s!"the document {path} is not open")
  | some protocol =>
    ({ session with
            protocol, nextRequest := request + 1,
            trace := session.trace.push (.request request (.completion path)) }.push
        [.answerCompletion request ticket path (fake.script.onComplete path position)],
      .ok (.mk ({ request } : Asked)))

/-- What the fake does with a resolve of the item `item` of the completion
answered with the ticket `completion` in `session`, asked with `ticket`:
refused unless that completion's answer is the last handed over and holds
the item. -/
def resolve (fake : Fake) (session : Session) (ticket completion item : Nat) :
    Session × PackageReply :=
  let request := session.nextRequest
  match session.resolvable with
  | some (handed, path, items) =>
    match (if handed == completion then items[item]? else none) with
    | none => (session, refusal s!"no completion item {item} of {completion} to resolve")
    | some resolved =>
      match session.protocol.step (.request request (.resolve path)) with
      | none => (session, refusal s!"the document {path} is not open")
      | some protocol =>
        ({ session with
                protocol, nextRequest := request + 1,
                trace := session.trace.push (.request request (.resolve path)) }.push
            [.answerResolve request ticket (fake.script.onResolve resolved)],
          .ok (.mk ({ request } : Asked)))
  | none => (session, refusal s!"no completion item {item} of {completion} to resolve")

/-- What the fake does with the end of `session`: the protocol's end, behind
it. -/
def «end» (session : Session) : Session × PackageReply :=
  let request := session.nextRequest
  let actions : List Protocol.Action :=
    [.request request .shutdown, .respond request, .notify .exit]
  match session.protocol.run actions with
  | none => (session, refusal "the session cannot shut down")
  | some protocol =>
    ({ session with
        protocol, nextRequest := request + 1, trace := session.trace ++ actions.toArray
        ending := some .shutDown },
      .ok (.mk ({} : Ended)))

/-- The waits to complete once `session` changed: its pending `next`'s, once
the outbox gives an event, and every withdrawn one for a flawed fake. -/
def wake (fake : Fake) (state : State) (session : Session) : State × List UInt64 :=
  let stale :=
    if fake.flaws.completesWithdrawn && !session.outbox.isEmpty then state.withdrawn.toList else []
  let (session, own) :=
    match session.waiting with
    | some id =>
      let handed := fake.handOver session
      if handed.queue.isEmpty then (handed, []) else ({ handed with waiting := none }, [id])
    | none => (session, [])
  ({ (state.put session) with withdrawn := if stale.isEmpty then state.withdrawn else #[] },
    own ++ stale)

/-- What the fake does with a request to the session `number` other than a
`next`, which `act` says, its reply completing at once. -/
def toSession (fake : Fake) (id : UInt64) (request : Request) (number : Nat) (thread : UInt64)
    (state : State) (act : Session → Session × PackageReply) : Bool × List UInt64 × State :=
  match state.session? number with
  | none =>
    (true, [id],
      { state with
        log := state.log.push (request, .init, thread)
        pending := state.pending.push (id, request, refusal s!"no session {number}") })
  | some session =>
    let state := { state with log := state.log.push (request, session.protocol, thread) }
    if session.ending.isSome then
      (true, [id],
        { state with pending := state.pending.push (id, request, refusal "the session has ended") })
    else
      let (session, reply) := act session
      let (state, woken) := fake.wake state session
      (true, id :: woken, { state with pending := state.pending.push (id, request, reply) })

/-- Starts `request` as the wait `id`, handed by the thread `thread`: whether
it was taken, and the waits to complete. -/
def startIn (fake : Fake) (id : UInt64) (request : Request) (thread : UInt64) (state : State) :
    Bool × List UInt64 × State :=
  match request with
  | .start .. =>
    let number := state.sessions.size + 1
    let opening : List Protocol.Action := [.request 0 .initialize, .respond 0, .notify .initialized]
    let session : Session :=
      { number, protocol := (Protocol.State.init.run opening).getD .init, trace := opening.toArray }
    let started : Started :=
      { session := number, encoding := fake.script.encoding, sync := fake.script.sync }
    (true, [id],
      { state with
        log := state.log.push (request, .init, thread)
        sessions := state.sessions.push session
        pending := state.pending.push (id, request, .ok (.mk started)) })
  | .next number =>
    match state.session? number with
    | none => (false, [], { state with log := state.log.push (request, .init, thread) })
    | some session =>
      let state := { state with log := state.log.push (request, session.protocol, thread) }
      if session.waiting.isSome || session.last then (false, [], state)
      else
        let handed := fake.handOver session
        let reply := refusal "no events"
        if !handed.queue.isEmpty then
          (true, [id],
            { (state.put handed) with pending := state.pending.push (id, request, reply) })
        else
          if handed.last then (false, [], state.put handed)
          else
            (true, [],
              { (state.put { handed with waiting := some id }) with
                pending := state.pending.push (id, request, reply) })
  | .send number notice => fake.toSession id request number thread state (fake.sendNotice · notice)
  | .hover number path position =>
    fake.toSession id request number thread state (fake.hover · path position)
  | .complete number ticket path position =>
    fake.toSession id request number thread state (fake.complete · ticket path position)
  | .resolve number ticket completion item =>
    fake.toSession id request number thread state (fake.resolve · ticket completion item)
  | .end number => fake.toSession id request number thread state Fake.end

/-- The reply to the wait `id`: a `next`'s is the events handed over to it,
which leave the session; any other's is the one decided at its start. -/
def takeIn (id : UInt64) (state : State) : PackageReply × State :=
  match state.pending.find? (·.1 == id) with
  | none => (refusal "the request is not pending", state)
  | some (_, request, reply) =>
    let state := { state with pending := state.pending.filter (·.1 != id) }
    match request with
    | .next number =>
      match state.session? number with
      | none => (refusal s!"no session {number}", state)
      | some session =>
        if session.queue.isEmpty then (reply, state)
        else
          (.ok (.mk ({ events := session.queue } : Batch)), state.put { session with queue := #[] })
    | _ => (reply, state)

/-- Withdraws the wait `id`, if it is pending. -/
def cancelIn (fake : Fake) (id : UInt64) (state : State) : State :=
  if state.pending.any (·.1 == id) then
    let sessions :=
      state.sessions.map fun session =>
        if session.waiting == some id then { session with waiting := none } else session
    { state with
      pending := state.pending.filter (·.1 != id), sessions
      withdrawn :=
        if fake.flaws.completesWithdrawn then state.withdrawn.push id else state.withdrawn }
  else state

/-- The fake as the port the runner is given, completing its waits through
`completions` as `answer` says. -/
def serviceOver (fake : Fake) (completions : Editor.Job.Completions)
    (answer : Editor.Job.FakeAnswer := .atOnce) : PackageService
    where
  name := serviceName
  start id request := do
    fake.waker.set (answer.complete completions)
    let some request := Request.ofPackage? request | return false
    let thread ← IO.getTID
    let (taken, woken) ←
      fake.state.modifyGet fun state =>
          let (taken, woken, state) := fake.startIn id request thread state
          ((taken, woken), state)
    for wait in woken do
      answer.complete completions wait
    return taken
  take id _ := fake.state.modifyGet (takeIn id)
  cancel id := fake.state.modify (fake.cancelIn id)
  flush id := answer.complete completions id

/-- The fake as the port the runner is given, over `completions`, completing
each wait at once. -/
def service (fake : Fake) (completions : Editor.Job.Completions) : PackageService :=
  fake.serviceOver completions

/-- Whether the fake holds no request: none started and not yet taken or
withdrawn. -/
def quiescent (fake : Fake) : BaseIO Bool :=
  return (← fake.state.get).pending.isEmpty

/-- The fake as a package's own fake of its service, for a stepped stage
(`Stage.stepped`'s `packageFakes`): made over the stage's table and pump, so
each of its completions is a step of the check's. -/
def packageFake (fake : Fake) : Editor.Job.PackageFake where
  name := serviceName
  make completions answer :=
    return { service := fake.serviceOver completions answer, quiescent := fake.quiescent }

/-- A package's own fake of the service over a new fake of `script`, made
afresh each time the stage makes it (`PackageFake.make`): so each stepped
run starts with no session, and what one run left cannot reach the next. -/
def fresh (script : Script) : Editor.Job.PackageFake where
  name := serviceName
  make completions answer := do
    let fake ← Fake.new script
    return { service := fake.serviceOver completions answer, quiescent := fake.quiescent }

/-- The server of the session `number` does `moves` by itself, between two
requests: each through the session's model, as a request's moves go, and
its pending `next`, if it has one, is woken through the completion the
service last given to the runner recorded. Nothing happens to a session the
fake did not start. -/
def serverSends (fake : Fake) (number : Nat) (moves : List Move) : BaseIO Unit := do
  let woken ←
    fake.state.modifyGet fun state =>
        match state.session? number with
        | none => ([], state)
        | some session => (fake.wake state (session.push moves)).swap
  let waker ← fake.waker.get
  for id in woken do
    waker id

/-- The server of the session `number` exits with `code` at once, as a child
whose death the service sees before Lean takes another event: the model's
`close` is taken now and the session's end decided, so every later request
of the session is refused and every move not yet handed over is dropped,
while its `ended` waits for a `next`, which a parked one is woken for. A
`.exit` move (`serverSends`) instead ends the session only once a `next`
takes it, after the moves sent before it. Nothing happens to a session the
fake did not start or whose end is decided. -/
def exits (fake : Fake) (number : Nat) (code : Int) : BaseIO Unit := do
  let woken ←
    fake.state.modifyGet fun state =>
        match state.session? number with
        | none => ([], state)
        | some session =>
          match session.ending, session.protocol.step .close with
          | none, some protocol =>
            (fake.wake state
                { session with
                  protocol, trace := session.trace.push .close, outbox := #[]
                  ending := some (.exited code) }).swap
          | _, _ => ([], state)
  let waker ← fake.waker.get
  for id in woken do
    waker id

/-- Every request the fake was handed, with its session's model state as it
arrived and the thread that handed it, oldest first. -/
def log (fake : Fake) : BaseIO (Array (Request × Protocol.State × UInt64)) :=
  return (← fake.state.get).log

/-- The session `number`, the first by default, as the fake holds it now. -/
def session? (fake : Fake) (number : Nat := 1) : BaseIO (Option Session) :=
  return (← fake.state.get).session? number

/-- The trace of the protocol's model of the session `number`, the first by
default. -/
def trace (fake : Fake) (number : Nat := 1) : BaseIO (List Protocol.Action) :=
  return (((← fake.state.get).session? number).map (·.trace.toList)).getD []

end Fake

end LspApiTest
