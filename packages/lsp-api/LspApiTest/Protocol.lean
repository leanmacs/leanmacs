/-!
# The protocol's rules, as a pure model

What a client of a language server keeps of the Language Server Protocol on
the wire, as a state machine (`docs/design/language-servers.md`, "The model
and its theorems"): the stage of the connection's life, the requests it has
sent and had no response to, each `$/cancelRequest` it sent, the documents
open, the document of each event handed to Lean, the requests the server
made of it and their answers, and whether the connection has ended.

- **`request id kind`**: the client sends a request, refused while `id` is
  outstanding. `initialize` only first, `shutdown` only while running, and a
  request of a document, a hover, a completion or a resolve of a
  completion's item, only while running, of an open document. A request of
  a document withdraws every earlier one of its kind still outstanding (a
  hover the hovers, a completion the completions, a resolve the resolves):
  each is marked withdrawn, and its `$/cancelRequest` is sent.
- **`respond id`**: the server responds to the outstanding request `id`,
  refused unless it is outstanding: it takes that request out. A live
  request of a document has its answer handed to Lean; a withdrawn
  request's answer is dropped.
- **`notify notice`**: the client sends a notification. `initialized` after
  `initialize`'s response; a document's open, change, save and close while
  running, an open only of a document not open and the others only of one
  open. A close withdraws every outstanding request of the document. `exit`
  only after `shutdown`'s response, with no request of the server's
  unanswered: it withdraws everything outstanding.
- **`publish path`**: the server publishes a document's diagnostics,
  handed to Lean when the document is open and dropped otherwise.
- **`ask id`** and **`answer id`**: the server makes a request of the
  client, refused once `exit` is sent or when `id` was asked before; the
  client answers it, refused unless it is pending, so never twice.
- **`close`**: the connection ends. The server's requests still pending are
  abandoned, never answered, and every step after it is refused.

An event reaches Lean when a `next` takes it (`LspApi/Request.lean`, "Which
requests are withdrawn"), so an implementation that queues events applies
`respond` and `publish` when it hands the event to Lean, not when it
receives it: an answer or a closed document's diagnostics received and not
yet taken is dropped then.

`step` is the one transition function and `replay` its checker over a
trace, which the contract runs on what it observed of an implementation
(`LspApiTest/Contract.lean`); the fake of the service keeps its bookkeeping
with `step` itself (`LspApiTest/Fake.lean`), so it agrees with the theorems
(`LspApiTest/Protocol/Theorems.lean`) by construction.
-/

namespace LspApiTest.Protocol

/-- A request the client sent, by its id. -/
abbrev RequestId :=
  Nat

/-- A request the server sent, by its id. -/
abbrev ServerId :=
  Nat

/-- A document, by its path. -/
abbrev Path :=
  String

/-- What a client's request asks. -/
inductive Kind where
  /-- The connection's first request. -/
  | initialize
  /-- The request before `exit`. -/
  | shutdown
  /-- A hover of the document `path`. -/
  | hover (path : Path)
  /-- A completion of the document `path`. -/
  | completion (path : Path)
  /-- A resolve of an item of a completion of the document `path`. -/
  | resolve (path : Path)
  deriving DecidableEq, Repr, Inhabited

/-- The document a request of `kind` is of: a hover's, a completion's or a
resolve's; none for `initialize` and `shutdown`. -/
def Kind.document? : Kind → Option Path
  | .hover path | .completion path | .resolve path => some path
  | .initialize | .shutdown => none

/-- Whether requests of `kind` and `other` are of the same kind, whatever
their documents: a request of a document withdraws the earlier ones of its
kind. -/
def Kind.like : Kind → Kind → Bool
  | .hover _, .hover _ | .completion _, .completion _ | .resolve _, .resolve _ => true
  | .initialize, .initialize | .shutdown, .shutdown => true
  | _, _ => false

/-- A client's request with no response yet. -/
structure Pending where
  /-- Its id. -/
  id : RequestId
  /-- What it asks. -/
  kind : Kind
  /-- Whether it was withdrawn: its response will be dropped. -/
  withdrawn : Bool := false
  deriving DecidableEq, Repr, Inhabited

/-- Where the connection is in its life. -/
inductive Stage where
  /-- Nothing sent. -/
  | fresh
  /-- `initialize` sent, with no response yet. -/
  | initializing
  /-- `initialize` answered, `initialized` not yet sent. -/
  | initialized
  /-- `initialized` sent: documents and hovers may go. -/
  | running
  /-- `shutdown` sent, with no response yet. -/
  | shuttingDown
  /-- `shutdown` answered, `exit` not yet sent. -/
  | shutDown
  /-- `exit` sent. -/
  | exited
  deriving DecidableEq, Repr, Inhabited

/-- A notification the client sends. -/
inductive Notice where
  /-- After `initialize`'s response. -/
  | initialized
  /-- The document `path` is open. -/
  | didOpen (path : Path)
  /-- The document `path` changed. -/
  | didChange (path : Path)
  /-- The document `path` was saved. -/
  | didSave (path : Path)
  /-- The document `path` is closed. -/
  | didClose (path : Path)
  /-- The last notification. -/
  | exit
  deriving DecidableEq, Repr, Inhabited

/-- What the client keeps of the protocol. -/
structure State where
  /-- Where the connection is in its life. -/
  stage : Stage := .fresh
  /-- Whether the connection has ended. -/
  closed : Bool := false
  /-- The requests sent and not yet responded to, withdrawn ones among them,
  oldest first. -/
  outstanding : List Pending := []
  /-- The id of each `$/cancelRequest` sent, in order. -/
  cancels : List RequestId := []
  /-- The documents open, whose events reach Lean. -/
  opened : List Path := []
  /-- The document of each event handed to Lean, in order. -/
  delivered : List Path := []
  /-- Every request of the server's, in the order asked. -/
  asked : List ServerId := []
  /-- The server's requests asked and not answered. -/
  pending : List ServerId := []
  /-- The server's requests answered, in the order answered. -/
  answers : List ServerId := []
  /-- The server's requests pending when the connection ended. -/
  abandoned : List ServerId := []
  deriving DecidableEq, Repr, Inhabited

/-- One thing that happens on the connection. -/
inductive Action where
  /-- The client sends the request `id`, asking `kind`. -/
  | request (id : RequestId) (kind : Kind)
  /-- The server responds to the request `id`. -/
  | respond (id : RequestId)
  /-- The client sends `notice`. -/
  | notify (notice : Notice)
  /-- The server publishes the diagnostics of `path`. -/
  | publish (path : Path)
  /-- The server makes the request `id` of the client. -/
  | ask (id : ServerId)
  /-- The client answers the server's request `id`. -/
  | answer (id : ServerId)
  /-- The connection ends. -/
  | close
  deriving DecidableEq, Repr, Inhabited

/-- Whether `entry` is a request of the same kind as `kind`
(`Kind.like`). -/
def Pending.isLike (kind : Kind) (entry : Pending) : Bool :=
  entry.kind.like kind

/-- Whether `entry` is a request of the document `path`. -/
def Pending.isOf (path : Path) (entry : Pending) : Bool :=
  entry.kind.document? == some path

/-- `outstanding` with every entry `which` picks marked withdrawn. -/
def withdraw (which : Pending → Bool) (outstanding : List Pending) : List Pending :=
  outstanding.map fun entry => if which entry then { entry with withdrawn := true } else entry

/-- The ids of the live entries of `outstanding` that `which` picks: those a
withdrawal cancels. -/
def cancelled (which : Pending → Bool) (outstanding : List Pending) : List RequestId :=
  (outstanding.filter fun entry => !entry.withdrawn && which entry).map (·.id)

/-- The stage after a response to a request of `kind`: `initialize`'s
answers the initializing connection, and `shutdown`'s the one shutting
down. -/
def responded : Kind → Stage → Stage
  | .initialize, .initializing => .initialized
  | .shutdown, .shuttingDown => .shutDown
  | _, stage => stage

/-- The documents a response to `entry` hands to Lean: a live hover's,
completion's or resolve's. -/
def answered (entry : Pending) : List Path :=
  if entry.withdrawn then [] else entry.kind.document?.toList

namespace State

/-- The initial state: nothing sent, nothing asked. -/
def init : State :=
  {}

/-- The state after the client sends the request `id`, asking `kind`, or
`none` when the protocol refuses it. -/
def request (state : State) (id : RequestId) (kind : Kind) : Option State :=
  if state.outstanding.any (·.id == id) then none
  else
    let entry : Pending := { id, kind }
    match kind with
    | .initialize =>
      if state.stage = .fresh then
        some
          { state with
            stage := .initializing, outstanding := state.outstanding ++ [entry] }
      else none
    | .shutdown =>
      if state.stage = .running then
        some
          { state with
            stage := .shuttingDown, outstanding := state.outstanding ++ [entry] }
      else none
    | .hover path | .completion path | .resolve path =>
      if state.stage = .running ∧ path ∈ state.opened then
        some
          { state with
            outstanding := withdraw (Pending.isLike kind) state.outstanding ++ [entry]
            cancels := state.cancels ++ cancelled (Pending.isLike kind) state.outstanding }
      else none

/-- The state after the client sends `notice`, or `none` when the protocol
refuses it. -/
def notify (state : State) : Notice → Option State
  | .initialized =>
    if state.stage = .initialized then some { state with stage := .running } else none
  | .didOpen path =>
    if state.stage = .running ∧ path ∉ state.opened then
      some { state with opened := state.opened ++ [path] }
    else none
  | .didChange path => if state.stage = .running ∧ path ∈ state.opened then some state else none
  | .didSave path => if state.stage = .running ∧ path ∈ state.opened then some state else none
  | .didClose path =>
    if state.stage = .running ∧ path ∈ state.opened then
      some
        { state with
          opened := state.opened.filter (· != path)
          outstanding := withdraw (Pending.isOf path) state.outstanding
          cancels := state.cancels ++ cancelled (Pending.isOf path) state.outstanding }
    else none
  | .exit =>
    if state.stage = .shutDown ∧ state.pending = [] then
      some
        { state with
          stage := .exited, opened := []
          outstanding := withdraw (fun _ => true) state.outstanding }
    else none

/-- The state after `action`, or `none` when the protocol refuses it. -/
def step (state : State) (action : Action) : Option State :=
  if state.closed = true then none
  else
    match action with
    | .request id kind => state.request id kind
    | .respond id =>
      match state.outstanding.find? (·.id == id) with
      | none => none
      | some entry =>
        some
          { state with
            outstanding := state.outstanding.filter (·.id != id)
            stage := responded entry.kind state.stage
            delivered := state.delivered ++ answered entry }
    | .notify notice => state.notify notice
    | .publish path =>
      some
        (if path ∈ state.opened then { state with delivered := state.delivered ++ [path] }
        else state)
    | .ask id =>
      if state.stage = .exited ∨ id ∈ state.asked then none
      else
        some
          { state with
            asked := state.asked ++ [id], pending := state.pending ++ [id] }
    | .answer id =>
      if id ∈ state.pending then
        some
          { state with
            pending := state.pending.filter (· != id)
            answers := state.answers ++ [id] }
      else none
    | .close =>
      some
        { state with
          closed := true, outstanding := [], opened := [], pending := []
          abandoned := state.abandoned ++ state.pending }

/-- The state `actions` reach from `state`, or `none` when a step is
refused. -/
def run (state : State) : List Action → Option State
  | [] => some state
  | action :: rest => (state.step action).bind fun after => after.run rest

end State

/-- The first step a trace breaks: its index in the trace, the step, and the
state it was refused in. -/
structure Violation where
  /-- The step's index, from 0. -/
  index : Nat
  /-- The step. -/
  action : Action
  /-- The state that refused it. -/
  state : State
  deriving Repr

/-- The state `actions` reach from `state`, the first of them at `index`, or
the first step refused. -/
def replayFrom (state : State) (index : Nat) : List Action → Except Violation State
  | [] => .ok state
  | action :: rest =>
    match state.step action with
    | some after => replayFrom after (index + 1) rest
    | none => .error { index, action, state }

/-- The state a trace reaches from the initial state, or the first step it
breaks: the checker the contract runs on an observed trace. -/
def replay (actions : List Action) : Except Violation State :=
  replayFrom State.init 0 actions

/-- A violation as a sentence. -/
def Violation.text (violation : Violation) : String :=
  s!"step {violation.index}, {repr violation.action}, is refused in {repr violation.state}"

end LspApiTest.Protocol
