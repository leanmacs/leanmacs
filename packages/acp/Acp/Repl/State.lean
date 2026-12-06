import Acp.Repl.Map
import Acp.Repl.Permit
import ReplApi.Session

/-!
# acp as a REPL backend: the sessions' state

The pure state of the package service `acp-repl` (`Acp/Repl/Service.lean`):
every REPL session of acp's backend, and the waits of the requests it holds
(docs/design/agent-hosting.md, "acp as a REPL backend, as built"). Every
request is one transition (`State.start`, `State.take`, `State.withdraw`),
which the service makes atomically and whose effects, the waits to
complete, it completes after.

## A session

A session (`Session`) is minted by `create`, numbered from 1, and holds the
conversation today's chat keeps (`Acp.Conversation`, with its turn-scoped
message ids), the agents session once the pump reports it open, the ids it
has sent, whether a REPL turn is in flight, an input whose turn has not
started, the queue of events not yet taken, and whether its end is queued.

- **Its events** are queued as the conversation changes (`Acp/Repl/Map.lean`):
  a message's text is an add the first time its id is sent, then an append
  of what was added to its text, or a replace when its text was not
  extended; a drawn item is a render owed (`Owed`), which the job that
  made the change draws with the view and hands back (`rendered`), and
  which holds every event behind it until it comes (head of line), so the
  REPL's order is the conversation's; a status is the fields that changed.
  Whether an item is an add, an append or a replace is decided as it is
  queued, from the ids sent, so a render arriving late is never a second
  add.
- **A turn** starts once per input (`turnStarted`), at whichever comes
  first: the send's reply (`sent`), or the first change of an item, or a
  turn's end, after the input was handed over (`prompted`). A turn's end
  ends it. An item's change between turns, a late update of a call, waits
  until the next turn starts, so no item event is outside a turn after the
  first; before the first turn a resumed session's history is sent as it
  comes.
- **A stop** (`stop`) queues the end, `stopped`, after the turn in flight's
  end, `interrupted`; a render still owed is sent as its plain summary,
  since nothing will draw it. The agent's own end, or the pump's lost
  session, queues the end, `failed`, the same way. Nothing follows the end:
  a request of an ended session is refused `ended`, and its `next` once the
  end is taken.
- **Its permission requests** go to the chat's policy and audit log
  (`Acp/Repl/Permit.lean`): a session is minted with its agent's name and
  its workspace's root, which a request names; an apply answers, beside
  the renders owed, the batch's permit when the policy or the log reads
  the batch; and a stop or the pump's lost session answers the tickets
  still pending as it ended, which the end closes, once: none when the
  session had ended already, as by the agent's own end, whose batch's
  permit closes them.

## The waits

A request is answered at once, but `next`, parked until its session has
events to take (or its end was taken), and `awaitOpened`, parked until the
pump reports the session open or refused. A reply is decided as the request
is started, but a `next`'s, which takes every event queued up to the first
render owed when it is taken, and an `awaitOpened`'s. A withdrawn wait
(`withdraw`, the service's `cancel`) is removed wherever it is held and
never completed; for a `next`, the session and its queued events stay for
the next `next`. A withdrawn `awaitOpened`, parked or completed and not
taken, abandons its session: the start that waited was cancelled (repl's
close of a buffer whose session is starting), so nobody holds the session.
It is ended as a stop ends it, so the pump's report that it opened, or its
next batch, is refused `ended`, and the pump ends with its child. A wait it
does not hold changes nothing. The service is quiescent when it holds no
wait (`State.quiescent`).

Pinned by `AcpTest.replStateChecks`.
-/

namespace Acp.Repl

open ReplApi
open AgentsApi (Opened)

/-- A render owed: the drawn item `drawn` under the id `id`, an add or a
replace, which the job that changed it draws and hands back by `key`. -/
structure Owed where
  /-- Its key in its session, which `rendered` names it by. -/
  key : Nat
  /-- What is drawn. -/
  drawn : Drawn
  deriving DecidableEq, Repr, Inhabited

/-- One thing a session's queue holds. -/
inductive Entry where
  /-- An event, ready to be taken. -/
  | event (event : ReplApi.Event)
  /-- A render owed, `add` or a replace of the item `id`, which holds every
  entry behind it. -/
  | owed (owed : Owed) (id : String) (add : Bool)
  deriving DecidableEq, Repr, Inhabited

/-- Whether a session is open. -/
inductive Opening where
  /-- The pump has not reported yet. -/
  | waiting
  /-- It is open, with the agents session's number. -/
  | opened (agents : Nat) (started : Started)
  /-- The open or the load was refused. -/
  | refused (refusal : Refusal)
  deriving DecidableEq, Repr, Inhabited

/-- One REPL session of acp's backend (the module docs). -/
structure Session where
  /-- Its number, which every request names. -/
  number : Nat
  /-- The agent's id of the session it resumes, if it does. -/
  resume : Option String := none
  /-- Whether it is open. -/
  opening : Opening := .waiting
  /-- The conversation, as today's chat keeps it. -/
  conversation : Conversation
  /-- Every id sent, with the Markdown text it holds when it is text. -/
  emitted : Array (String × Option String) := #[]
  /-- The REPL turns started. -/
  turns : Nat := 0
  /-- Whether a REPL turn is in flight. -/
  inTurn : Bool := false
  /-- Whether an input was handed over whose turn has not started. -/
  awaiting : Bool := false
  /-- The entries not yet taken, oldest first. -/
  queue : Array Entry := #[]
  /-- The entries of item changes between turns, which wait for the next
  turn's start. -/
  deferred : Array Entry := #[]
  /-- The next render owed's key. -/
  nextKey : Nat := 1
  /-- Whether a stop was ordered. -/
  stopped : Bool := false
  /-- Whether its end is queued. -/
  ended : Bool := false
  deriving Repr

/-- A request of the service `acp-repl`. -/
inductive Request where
  /-- Mint a session of the agent named `agent` in the workspace at `root`,
  resuming the agent's session `resume`, if given. -/
  | create (agent root : String) (resume : Option String)
  /-- The pump opened session `session`: the agents session, loaded from the
  agent's store or not. -/
  | opened (session : Nat) (opened : Opened) (loaded : Bool)
  /-- The pump's open of session `session` was refused, for `words`. -/
  | refused (session : Nat) (words : String)
  /-- Wait until session `session` is open or refused. -/
  | awaitOpened (session : Nat)
  /-- Take session `session`'s next events: a long poll. -/
  | next (session : Nat)
  /-- The agents session's batch of events `events`, applied to session
  `session`: the renders owed. -/
  | apply (session : Nat) (events : Array AgentsApi.Event)
  /-- The renders owed, each by its key with what the view drew. -/
  | rendered (session : Nat) (renders : Array (Nat × Editor.RichText))
  /-- The input `text` is handed to session `session`'s agent: the agents
  session's number. -/
  | prompted (session : Nat) (text : String)
  /-- The agent took the input, beginning the agent's turn `turn`. -/
  | sent (session : Nat) (turn : Option Nat)
  /-- The agent refused the input, for `words`. -/
  | promptRefused (session : Nat) (words : String)
  /-- What an interrupt cancels: the agents session, or none with no turn in
  flight. -/
  | interrupt (session : Nat)
  /-- Stop session `session`: the tickets it closes. -/
  | stop (session : Nat)
  /-- The pump lost session `session`'s agents session, for `words`: the
  tickets it closes. -/
  | lost (session : Nat) (words : String)
  /-- An answer of the pending request `ticket` with `option`: the agents
  session's number. -/
  | answer (session ticket : Nat) (option : String)
  /-- The agent took the answer `option` of `ticket`: the renders owed. -/
  | answered (session ticket : Nat) (option : String)
  /-- Show the tool call `id` whole: the render owed of its redrawn call. -/
  | showWhole (session : Nat) (id : String)
  deriving Repr, Inhabited

/-- What the service answers. -/
inductive Reply where
  /-- `create`'s: the session's number. -/
  | created (session : Nat)
  /-- `awaitOpened`'s. -/
  | started (reply : Except Refusal Started)
  /-- `next`'s. -/
  | batch (reply : Except Refusal Batch)
  /-- What a request that only changes the session answers. -/
  | done (reply : Except Refusal Unit)
  /-- What a request that changes items answers: the renders owed. -/
  | owed (reply : Except Refusal (Array Owed))
  /-- `apply`'s: the renders owed, and the batch's permit, if the policy or
  the audit log reads it. -/
  | applied (reply : Except Refusal (Array Owed × Option Permit))
  /-- `stop`'s and `lost`'s: the tickets still pending as the session ended,
  which the end closes; none when it had ended already. -/
  | closed (reply : Except Refusal (Array Nat))
  /-- The agents session to send to. -/
  | agents (reply : Except Refusal Nat)
  /-- `interrupt`'s: the agents session to cancel, or none. -/
  | interrupt (reply : Except Refusal (Option Nat))
  deriving Repr, TypeName

/-- What the service holds. -/
structure State where
  /-- Every session, oldest first. -/
  sessions : Array Session := #[]
  /-- The requests started and neither taken nor withdrawn, each with its
  wait's id and the reply decided at its start; none for a `next` and an
  `awaitOpened`, whose reply is made when taken. -/
  pending : Array (UInt64 × Request × Option Reply) := #[]
  /-- The waits of the pending requests not yet completed. -/
  parked : Array UInt64 := #[]
  deriving Inhabited

namespace Session

/-- A fresh session `number` of the agent named `agent` in the workspace at
`root`, resuming `resume`. -/
def new (number : Nat) (resume : Option String) (agent : String := "") (root : String := "/") :
    Session :=
  { number, resume, conversation := { number, agent, location := .local root } }

/-- The events `session` can hand over now: its queue up to the first render
owed, and the rest. -/
def takeable (session : Session) : Array ReplApi.Event × Array Entry :=
  let ready :=
    session.queue.toList.takeWhile fun entry =>
      match entry with
      | .event _ => true
      | .owed .. => false
  (ready.toArray.filterMap fun entry =>
      match entry with
      | .event event => some event
      | .owed .. => none,
    session.queue.extract ready.length session.queue.size)

/-- Whether a `next` of `session` can be answered now: it has events to
take, or its end was taken. -/
def ready (session : Session) : Bool :=
  !session.takeable.1.isEmpty || (session.ended && session.queue.isEmpty)

/-- `session` with `entry` queued: dropped once its end is queued; an item's
entry between turns, after the first, deferred to the next turn's start. -/
def enqueue (session : Session) (entry : Entry) (item : Bool := true) : Session :=
  if session.ended then session
  else
    if item && !session.inTurn && session.turns > 0 then
      { session with deferred := session.deferred.push entry }
    else { session with queue := session.queue.push entry }

/-- `session` with a turn started: queued, with the items deferred behind
it. -/
def startTurn (session : Session) : Session :=
  if session.ended then session
  else
    { session with
      queue := (session.queue.push (.event .turnStarted)) ++ session.deferred, deferred := #[]
      inTurn := true, awaiting := false, turns := session.turns + 1 }

/-- `session` with the text item `id` of `kind` now holding `text`: an add,
an append of what was added, or a replace (the module docs). -/
def text (session : Session) (id : String) (kind : ReplApi.Kind) (text : String) : Session :=
  let item : ReplApi.Item := { id, kind, content := .markdown text }
  match session.emitted.findIdx? (·.1 == id) with
  | none =>
    { (session.enqueue (.event (.add item))) with emitted := session.emitted.push (id, some text) }
  | some index =>
    let emitted := session.emitted.set! index (id, some text)
    match session.emitted[index]? with
    | some (_, some before) =>
      if before == text then session
      else
        if before.isPrefixOf text then
          { (session.enqueue (.event (.append id (text.drop before.length).toString))) with
            emitted }
        else { (session.enqueue (.event (.replace item))) with emitted }
    | _ => { (session.enqueue (.event (.replace item))) with emitted }

/-- `session` with the drawn item `id` now `drawn`: a render owed, an add the
first time `id` is sent and a replace after; and the render owed. -/
def drawnItem (session : Session) (id : String) (drawn : Drawn) : Session × Owed :=
  let owed : Owed := { key := session.nextKey, drawn }
  let add := !session.emitted.any (·.1 == id)
  let emitted := if add then session.emitted.push (id, none) else session.emitted
  ({ (session.enqueue (.owed owed id add)) with
      emitted, nextKey := session.nextKey + 1 },
    owed)

/-- `session` with the change `change` queued, and the render owed, if it
needs one. An item's change or a turn's end after an input was handed over
starts its turn first. -/
def change (session : Session) (change : Change) : Session × Option Owed :=
  let session := if session.awaiting then session.startTurn else session
  match change with
  | .text id kind text => (session.text id kind text, none)
  | .drawn id drawn =>
    let (session, owed) := session.drawnItem id drawn
    (session, some owed)
  | .turnEnded ending =>
    if session.inTurn then
      (session.enqueue (.event (.turnEnded ending)) (item := false) |> fun session =>
          { session with inTurn := false },
        none)
    else (session, none)

/-- `session` with the conversation `after`, the changes from its own
queued, and the renders owed. -/
def changedTo (session : Session) (after : Conversation) : Session × Array Owed :=
  (changes session.conversation after).foldl
    (fun (session, owed) next =>
      let (session, more) := session.change next
      (session, owed ++ more.toArray))
    ({ session with conversation := after }, #[])

/-- `session` with a status of the fields that differ from `before`'s
queued, if any. -/
def status (session : Session) (before : Conversation) : Session :=
  let fields := statusChange before session.conversation
  if fields.isEmpty then session else session.enqueue (.event (.status fields)) (item := false)

/-- `session` ended as `ending`: each render owed sent as its plain summary,
the deferred items dropped, the turn in flight ended with `turnEnding`, and
the end queued (the module docs). -/
def finish (session : Session) (ending : ReplApi.Ending) (turnEnding : ReplApi.TurnEnding) :
    Session :=
  if session.ended then session
  else
    let queue :=
      session.queue.map fun entry =>
        match entry with
        | .owed owed id add =>
          let item : ReplApi.Item := { id, kind := .note, content := .plain owed.drawn.summary }
          .event (if add then .add item else .replace item)
        | entry => entry
    let queue := if session.inTurn then queue.push (.event (.turnEnded turnEnding)) else queue
    { session with
      queue := queue.push (.event (.ended ending)), deferred := #[], inTurn := false
      awaiting := false, ended := true }

/-- `session` after the agents session's event `event`, and the renders
owed. -/
def applyEvent (session : Session) (event : AgentsApi.Event) : Session × Array Owed :=
  match event with
  | .ended how =>
    let session := { session with conversation := session.conversation.apply event }
    (session.finish (.failed how.describe) (.failed how.describe), #[])
  | event => session.changedTo (session.conversation.apply event)

/-- `session` after the batch `events`, and the renders owed: each event in
order, then a status of the fields the batch changed. -/
def applyBatch (session : Session) (events : Array AgentsApi.Event) : Session × Array Owed :=
  let before := session.conversation
  let (session, owed) :=
    events.foldl
      (fun (session, owed) event =>
        let (session, more) := session.applyEvent event
        (session, owed ++ more))
      (session, #[])
  (session.status before, owed)

/-- `session` ended as `ending` (`finish`), and the tickets still pending as
it ended, which the end closes, settled closed: none when it had ended
already, so a ticket is closed once. -/
def close (session : Session) (ending : ReplApi.Ending) (turnEnding : ReplApi.TurnEnding) :
    Session × Array Nat :=
  if session.ended then (session, #[])
  else
    let tickets := session.conversation.pending
    ({ (session.finish ending turnEnding) with conversation := session.conversation.closePending },
      tickets)

/-- `session` with each render of `renders` in place of the render owed of
its key, as the item `id` drawn: an add or a replace as was decided when it
was owed. A render whose key is owed no more is dropped. -/
def fill (session : Session) (renders : Array (Nat × Editor.RichText)) : Session :=
  let filled (entries : Array Entry) :=
    entries.map fun entry =>
      match entry with
      | .owed owed id add =>
        match renders.find? (·.1 == owed.key) with
        | some (_, rich) =>
          let item : ReplApi.Item := { id, kind := .note, content := .rich rich }
          .event (if add then .add item else .replace item)
        | none => entry
      | entry => entry
  { session with
    queue := filled session.queue, deferred := filled session.deferred }

/-- `session`'s agents session, or why there is none: it has ended, or is
not open. -/
def agents (session : Session) : Except Refusal Nat :=
  if session.ended then .error .ended
  else
    match session.opening with
    | .opened agents _ => .ok agents
    | _ => .error (.refused "the session is not open")

end Session

namespace State

/-- The session `number`, if it was minted. -/
def session? (state : State) (number : Nat) : Option Session :=
  state.sessions.find? (·.number == number)

/-- `state` with `session` in place of the one of its number. -/
def put (state : State) (session : Session) : State :=
  { state with
    sessions :=
      state.sessions.map fun held => if held.number == session.number then session else held }

/-- Whether the parked wait of `request` can be completed in `state`. -/
def readyFor (state : State) : Request → Bool
  | .next number => ((state.session? number).map (·.ready)).getD true
  | .awaitOpened number =>
    ((state.session? number).map fun session => session.opening != .waiting || session.ended).getD
      true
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

/-- The reply to `request` decided at its start, with `state` after it; none
for a request whose reply is made when it is taken. -/
def decide (state : State) : Request → Option Reply × State
  | .create agent root resume =>
    let number := state.sessions.size + 1
    (some (.created number),
      { state with sessions := state.sessions.push (Session.new number resume agent root) })
  | .next number =>
    if (state.session? number).isSome then (none, state)
    else (some (.batch (.error (.noSession number))), state)
  | .awaitOpened number =>
    if (state.session? number).isSome then (none, state)
    else (some (.started (.error (.noSession number))), state)
  | request =>
    match state.session? (number request) with
    | none => (some (refusal request (.noSession (number request))), state)
    | some session =>
      let (reply, session) := onSession session request
      (some reply, state.put session)
where
  /-- The session `request` names. -/
  number : Request → Nat
    | .create .. => 0
    | .opened session .. | .refused session _ | .awaitOpened session | .next session |
      .apply session _ | .rendered session _ | .prompted session _ | .sent session _ |
      .promptRefused session _ | .interrupt session | .stop session | .lost session _ |
      .answer session .. | .answered session .. | .showWhole session _ => session
  /-- `request`'s reply when it is refused for `why`. -/
  refusal (request : Request) (why : Refusal) : Reply :=
    match request with
    | .apply .. => .applied (.error why)
    | .stop _ | .lost .. => .closed (.error why)
    | .answered .. | .showWhole .. => .owed (.error why)
    | .prompted .. | .answer .. => .agents (.error why)
    | .interrupt _ => .interrupt (.error why)
    | .awaitOpened _ => .started (.error why)
    | .next _ => .batch (.error why)
    | _ => .done (.error why)
  /-- The reply to `request` of `session`, and the session after it. -/
  onSession (session : Session) (request : Request) : Reply × Session :=
    match request with
    | .opened _ opened loaded =>
      if session.ended then (.done (.error .ended), session)
      else
        let before := session.conversation
        let conversation := session.conversation.opened opened loaded
        let session :=
          { session with
            conversation
            opening :=
              .opened opened.session
                { session := session.number, resumeId := some opened.sessionId } }
        (.done (.ok ()), session.status before)
    | .refused _ words =>
      let refusal :=
        match session.resume with
        | some id => Refusal.cannotResume id
        | none => Refusal.refused words
      (.done (.ok ()),
        { session with
          opening := .refused refusal, ended := true })
    | .apply _ events =>
      if session.ended then (.applied (.error .ended), session)
      else
        let (session, owed) := session.applyBatch events
        (.applied (.ok (owed, Permit.of? session.conversation { events })), session)
    | .rendered _ renders => (.done (.ok ()), session.fill renders)
    | .prompted _ text =>
      match session.agents with
      | .error why => (.agents (.error why), session)
      | .ok agents =>
        (.agents (.ok agents),
          { session with
            conversation := session.conversation.prompted text, awaiting := true })
    | .sent _ turn =>
      let conversation :=
        match turn with
        | some turn => session.conversation.sent turn
        | none => { session.conversation with awaiting := false }
      let session := { session with conversation }
      (.done (.ok ()), if session.awaiting then session.startTurn else session)
    | .promptRefused _ words =>
      (.done (.ok ()),
        { session with
          conversation := { session.conversation with awaiting := false }.noted words
          awaiting := false })
    | .interrupt _ =>
      match session.agents with
      | .error why => (.interrupt (.error why), session)
      | .ok agents =>
        (.interrupt (.ok (if session.inTurn || session.awaiting then some agents else none)),
          session)
    | .stop _ =>
      let (session, tickets) := session.close .stopped .interrupted
      (.closed (.ok tickets), { session with stopped := true })
    | .lost _ words =>
      let (session, tickets) := session.close (.failed words) (.failed words)
      (.closed (.ok tickets), session)
    | .answer _ ticket option =>
      match session.agents with
      | .error why => (.agents (.error why), session)
      | .ok agents =>
        match session.conversation.permission? ticket with
        | some (_, options, .pending) =>
          if options.any (·.id == option) then (.agents (.ok agents), session)
          else
            (.agents (.error (.refused s!"the request {ticket} offers no option {option}")),
              session)
        | _ => (.agents (.error (.refused s!"no permission request {ticket} is pending")), session)
    | .answered _ ticket option =>
      if session.ended then (.owed (.error .ended), session)
      else
        let (session, owed) := session.changedTo (session.conversation.answered ticket option)
        (.owed (.ok owed), session)
    | .showWhole _ id =>
      let conversation := session.conversation.shownWhole id
      match wholeChange? conversation id with
      | none => (.owed (.error (.refused s!"no tool call {id}")), session)
      | some change =>
        let (session, owed) := { session with conversation }.change change
        (.owed (.ok owed.toArray), session)
    | request => (refusal request (.refused "not a request of a session"), session)

/-- Starts `request` as the wait `id`: the waits to complete, and `state`
after it. -/
def start (id : UInt64) (request : Request) (state : State) : List UInt64 × State :=
  let (reply, state) := state.decide request
  let state := { state with pending := state.pending.push (id, request, reply) }
  let state :=
    if reply.isNone && !state.readyFor request then { state with parked := state.parked.push id }
    else state
  let own := if state.parked.contains id then [] else [id]
  let (state, woken) := state.wake
  (own ++ woken, state)

/-- The reply to the wait `id`, made now for a `next` and an `awaitOpened`,
and `state` after it is taken. -/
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
        let (events, rest) := session.takeable
        if !events.isEmpty then
          (.ok (.batch (.ok { events })), state.put { session with queue := rest })
        else
          if session.ended then (.ok (.batch (.error .ended)), state)
          else (.error "no events", state)
    | none, .awaitOpened number =>
      let opening : Option Opening := (state.session? number).map (·.opening)
      match opening with
      | some (.opened _ started) => (.ok (.started (.ok started)), state)
      | some (.refused refusal) => (.ok (.started (.error refusal)), state)
      | some .waiting => (.ok (.started (.error .ended)), state)
      | none => (.ok (.started (.error (.noSession number))), state)
    | none, _ => (.error "no reply", state)

/-- `state` with the wait `id` withdrawn wherever it is held: never completed
after; a withdrawn `awaitOpened` abandons its session, and nothing else
changes (the module docs). -/
def withdraw (id : UInt64) (state : State) : State :=
  let abandoned :=
    match state.pending.find? (·.1 == id) with
    | some (_, .awaitOpened number, _) => state.session? number
    | _ => none
  let state :=
    { state with
      pending := state.pending.filter (·.1 != id), parked := state.parked.filter (· != id) }
  match abandoned with
  | some session => state.put { (session.finish .stopped .interrupted) with stopped := true }
  | none => state

/-- Whether the service holds no wait. -/
def quiescent (state : State) : Bool :=
  state.pending.isEmpty

end State

end Acp.Repl
