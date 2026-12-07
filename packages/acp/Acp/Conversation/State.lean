import AgentsApi.Arguments
import AgentsApi.View
import Editor.Value
import Editor.Workspace

/-!
# A conversation with an agent: its state

What `acp`'s conversation keeps of one session (`Conversation`), and how
each thing that happens to it changes it, pure (`docs/design/agent-hosting.md`,
"Sessions and the conversation, as built"):

- **The session's events** (`Conversation.apply`, `applyBatch`): a chunk
  is appended to the message of its id in the current turn, from the last
  prompt or replayed user's message on (`messageOf?`), so a chunk whose id
  only an earlier turn's message holds, a replayed one among them, starts a
  message of its own (repl-mode phase 5: an agent may reuse a message id
  after a resume), and a user's chunk to the user's
  message of its id, but only while a loaded history is replayed
  (`replaying`, from a loaded open to the next prompt): a live turn's prompt
  is already shown by `prompted`, so an agent that echoes it shows nothing
  twice; a tool call replaces the item of
  its id whole, a live one only among the live items, from the first
  prompt after a load on (`liveStart`), so it never replaces a replayed
  call of its id (an update's diff replaces the held one, never appends to
  it), a permission request is added pending, its withdrawal marks it
  withdrawn, the usage, title and mode are kept, the agent's settings are
  replaced whole by each new list (`settings`; the open gives the first,
  `Conversation.opened`), the end of a turn is added and clears the turn in
  flight, and the session's end is kept. Nothing here sends a setting: the
  conversation only keeps the latest list the agent advertised.
- **The client's own steps**: a prompt is added when `agent-prompt` runs
  (`Conversation.prompted`), so a turn's events that come before the send's
  reply still follow it, and labelled with its turn by the reply
  (`Conversation.sent`); an answer that the service took marks its ticket
  answered (`Conversation.answered`); a note is added for a refusal or the
  session's end (`Conversation.noted`); a tool call the user asked to see
  whole, from its hidden-lines row, is kept so (`Conversation.shownWhole`,
  `whole`), for good. Whether a call is folded is not the conversation's:
  it is the core's fold the view declares over the call, which the buffer
  keeps across a rewrite by its key.
- **A ticket's state** changes in exactly three ways: `withdrawn`, from
  the service's `.withdrawn` event; `answered`, once acp's own answer to it
  was taken; and `closed`, once its conversation ended with it pending
  (`Conversation.closePending`). All three are final, and the end of a turn
  marks no ticket, so an answered ticket is never relabelled.
  `Conversation.pending` is the tickets
  still pending.

A conversation is kept in an unscoped store (`Acp.Conversation.store`,
`Acp/Conversation.lean`) as a tree (`Conversation.encode`, `decode`); its
items' fields are written with `agents-api`'s argument encoding
(`AgentsApi/Arguments.lean`), each argument a leaf of the tree. A tree
written before a field was added reads as the field's default
(`replaying` false, `whole` and `settings` empty, no `item`, no `name`), and the `unfolded` field of a tree
written before folds were the core's is ignored.
-/

namespace Acp.Conversation

open AgentsApi
open Editor (Argument Value Location)

/-- One thing a conversation shows, in order. -/
inductive Item where
  /-- A prompt the user sent, with the turn it began once the service said. -/
  | prompt (text : String) (turn : Option Nat)
  /-- A message of the agent's, its chunks joined, with the agent's id for
  it when it gave one. -/
  | message (id : Option String) (text : String)
  /-- A tool call as it stands, every update merged in. -/
  | toolCall (call : ToolCall)
  /-- A permission request, its turn, the call it is for, its options and
  where it stands. -/
  |
  permission (ticket : Nat) (turn : Option Nat) (call : ToolCall) (options : Array PermissionOption)
    (state : PermissionState)
  /-- The end of a turn, for its stop reason. -/
  | turnEnded (turn : Nat) (stopReason : String)
  /-- A note of the client's: a refusal, the session's start or end. -/
  | note (text : String)
  /-- A message of the user's replayed from a loaded session's history, its
  chunks joined, with the agent's id for it when it gave one. -/
  | userMessage (id : Option String) (text : String)
  deriving DecidableEq, Repr, Inhabited

end Acp.Conversation

namespace Acp

open AgentsApi
open Editor (Argument Value Location)
open Acp.Conversation (Item)

/-- One conversation with an agent (the module docs). -/
structure Conversation where
  /-- Its number, which its jobs, its key and its posts name. -/
  number : Nat
  /-- The name of the agent it runs. -/
  agent : String
  /-- The location of the workspace it runs in. -/
  location : Location
  /-- The number of its buffer, found by number and never by name. -/
  buffer : Option Nat := none
  /-- The service's number for its session, once opened. -/
  session : Option Nat := none
  /-- The agent's id for its session, once opened. -/
  sessionId : Option String := none
  /-- The mode the session reports. -/
  mode : Option String := none
  /-- The modes the agent offers. -/
  modes : Array Mode := #[]
  /-- The agent's settings for the session, as it last advertised them, in
  its order. -/
  settings : Array Setting := #[]
  /-- The session's title, once the agent sets one. -/
  title : Option String := none
  /-- The usage the session last reported. -/
  usage : Option Usage := none
  /-- What it shows, in order. -/
  items : Array Item := #[]
  /-- The ids of the tool calls the user asked to see whole: every other
  shows each text of its output up to the view's line count. Whether a call
  is folded is not kept here: it is its fold's, the core's. -/
  whole : Array String := #[]
  /-- The turn in flight, once the service said which. -/
  turn : Option Nat := none
  /-- Whether a prompt was handed to the service and its reply has not
  come. -/
  awaiting : Bool := false
  /-- How its session ended, once it has. -/
  ended : Option String := none
  /-- Whether a loaded session's history is being replayed: from its open
  by a load until the next prompt. -/
  replaying : Bool := false
  /-- What a package started the session to work on, if it did: from the
  start request, or from the agent table's record on a resume. It never
  changes. -/
  item : Option SessionItem := none
  /-- The user's name for the session, if they gave one: from the start
  request, or from the agent table's record (`AgentRecord.userName`) on a
  resume. -/
  name : Option String := none
  /-- The REPL session of acp's backend it mirrors, if it is a REPL
  session's mirror (`Acp/Repl/Chat.lean`): its buffer is then the REPL
  buffer, which the REPL draws. -/
  repl : Option Nat := none
  /-- Whether it is a REPL buffer's mirror (`Acp/Repl/Chat.lean`): set when
  the REPL is asked for its buffer, before any session of it is linked, so
  every command in that buffer is the REPL's alias from the first, its
  session linked or not (`Acp/Conversation.lean`, "The chat is a REPL
  buffer"). -/
  chat : Bool := false
  deriving DecidableEq, Repr

namespace Conversation

/-- The index of the last of `items` that `holds` of. -/
def lastIndex? (items : Array Item) (holds : Item → Bool) : Option Nat :=
  ((List.range items.size).reverse).find? fun index => items[index]?.any holds

/-- The root of its workspace, as text. -/
def root (conversation : Conversation) : String :=
  ((conversation.location.root?).map (·.toString)).getD conversation.location.describe

/-- Its header, as a view shows it. -/
def header (conversation : Conversation) : Header :=
  { agent := conversation.agent, root := conversation.root, title := conversation.title
    name := conversation.name, mode := conversation.mode, modes := conversation.modes
    usage := conversation.usage, item := conversation.item }

/-- `conversation` with `item` added last. -/
def push (conversation : Conversation) (item : Item) : Conversation :=
  { conversation with items := conversation.items.push item }

/-- `conversation` with the note `text` added. -/
def noted (conversation : Conversation) (text : String) : Conversation :=
  conversation.push (.note text)

/-- Whether `item` starts a turn: a prompt, or a replayed user's message,
which opens a replayed turn, as `Acp/Conversation/Navigate.lean` counts
turns. -/
def startsTurn : Item → Bool
  | .prompt .. | .userMessage .. => true
  | _ => false

/-- The index of the current turn's first item: just after its start, the
last prompt or replayed user's message, or 0 with none. -/
def turnStart (conversation : Conversation) : Nat :=
  ((lastIndex? conversation.items startsTurn).map (· + 1)).getD 0

/-- The index of the first item a tool call may update: 0 while a loaded
history is replayed, and otherwise the first prompt's, so a live call never
updates a replayed one of its id (0 before any prompt). Live calls are kept
by id across live turns: a background call's late update reaches it. -/
def liveStart (conversation : Conversation) : Nat :=
  if conversation.replaying then 0
  else
    (conversation.items.findIdx? fun item =>
          match item with
          | .prompt .. => true
          | _ => false).getD
      0

/-- The index of the last message of `id`, when the chunk of `id` continues
it: for an id, the last message of that id in the current turn
(`turnStart`), so a chunk never joins a replayed or an earlier turn's
message whose id the agent reuses; for none, the last item when it is a
message with none. -/
def messageOf? (conversation : Conversation) : Option String → Option Nat
  | some id =>
    let start := conversation.turnStart
    (lastIndex? conversation.items fun item =>
          match item with
          | .message (some held) _ => held == id
          | _ => false).filter
      (· >= start)
  | none =>
    match conversation.items.back? with
    | some (.message none _) => some (conversation.items.size - 1)
    | _ => none

/-- The index of the last user's message of `id`, when the user's chunk of
`id` continues it, as `messageOf?` finds an agent's message. -/
def userMessageOf? (conversation : Conversation) : Option String → Option Nat
  | some id =>
    lastIndex? conversation.items fun item =>
      match item with
      | .userMessage (some held) _ => held == id
      | _ => false
  | none =>
    match conversation.items.back? with
    | some (.userMessage none _) => some (conversation.items.size - 1)
    | _ => none

/-- `conversation` with the ticket `ticket` moved to `state`, when it is
pending: every state but pending, `withdrawn`, `answered` and `closed`, is
final. -/
def settle (conversation : Conversation) (ticket : Nat) (state : PermissionState) : Conversation :=
  { conversation with
    items :=
      conversation.items.map fun item =>
        match item with
        | .permission held turn call options .pending =>
          if held == ticket then .permission held turn call options state else item
        | _ => item }

/-- `conversation` after the session's event `event` (the module docs). -/
def apply (conversation : Conversation) : Event → Conversation
  | .chunk id text =>
    match conversation.messageOf? id with
    | some index =>
      { conversation with
        items :=
          conversation.items.modify index fun item =>
            match item with
            | .message held before => .message held (before ++ text)
            | _ => item }
    | none => conversation.push (.message id text)
  | .userChunk id text =>
    if !conversation.replaying then conversation
    else
      match conversation.userMessageOf? id with
      | some index =>
        { conversation with
          items :=
            conversation.items.modify index fun item =>
              match item with
              | .userMessage held before => .userMessage held (before ++ text)
              | _ => item }
      | none => conversation.push (.userMessage id text)
  | .toolCall call =>
    let start := conversation.liveStart
    match
      (List.range' start (conversation.items.size - start)).find? fun index =>
        conversation.items[index]?.any fun (item : Item) =>
          match item with
          | .toolCall held => held.id == call.id
          | _ => false with
    | some index => { conversation with items := conversation.items.set! index (.toolCall call) }
    | none => conversation.push (.toolCall call)
  | .permission ticket turn call options =>
    conversation.push (.permission ticket turn call options .pending)
  | .withdrawn ticket => conversation.settle ticket .withdrawn
  | .usage used size cost => { conversation with usage := some { used, size, cost } }
  | .title text => { conversation with title := some text }
  | .mode id => { conversation with mode := some id }
  | .turnEnded turn stopReason =>
    let conversation := conversation.push (.turnEnded turn stopReason)
    if conversation.turn == some turn then { conversation with turn := none } else conversation
  | .ended how =>
    { conversation with
      ended := some how.describe, turn := none }
  | .settings list => { conversation with settings := list }

/-- `conversation` after each event of `batch`, in order. -/
def applyBatch (conversation : Conversation) (batch : Batch) : Conversation :=
  batch.events.foldl apply conversation

/-- `conversation` once its session is open, as `opened` says: `loaded`
when it was loaded from the agent's store, whose history is then
replayed. -/
def opened (conversation : Conversation) (opened : Opened) (loaded : Bool := false) :
    Conversation :=
  { conversation with
    session := some opened.session, sessionId := some opened.sessionId, mode := opened.mode
    modes := opened.modes, settings := opened.settings, replaying := loaded }

/-- `conversation` with the prompt `text` handed to the service: a replay
of a loaded history is over. -/
def prompted (conversation : Conversation) (text : String) : Conversation :=
  { (conversation.push (.prompt text none)) with
    awaiting := true, replaying := false }

/-- Whether the turn `turn` has ended in `conversation`. -/
def turnOver (conversation : Conversation) (turn : Nat) : Bool :=
  conversation.items.any fun item =>
    match item with
    | .turnEnded held _ => held == turn
    | _ => false

/-- `conversation` once the service said the prompt handed to it began
`turn`: the last prompt with no turn is labelled, and the turn is in flight
unless its end came first. -/
def sent (conversation : Conversation) (turn : Nat) : Conversation :=
  let items :=
    match
      lastIndex? conversation.items fun item =>
        match item with
        | .prompt _ none => true
        | _ => false with
    | some index =>
      conversation.items.modify index fun item =>
        match item with
        | .prompt text _ => .prompt text (some turn)
        | _ => item
    | none => conversation.items
  { conversation with
    items, awaiting := false
    turn := if conversation.turnOver turn then conversation.turn else some turn }

/-- `conversation` once the service took the answer `optionId` to `ticket`. -/
def answered (conversation : Conversation) (ticket : Nat) (optionId : String) : Conversation :=
  conversation.settle ticket (.answered optionId)

/-- The tickets still pending, oldest first. -/
def pending (conversation : Conversation) : Array Nat :=
  conversation.items.filterMap fun item =>
    match item with
    | .permission ticket _ _ _ .pending => some ticket
    | _ => none

/-- `conversation` with every ticket still pending settled `closed`: its
session ended, was stopped or its buffer closed, so the protocol's close
answered them. The session's own end (`apply (.ended _)`) does not close
them, so the batch that holds it is audited with them pending
(`Permissions.recordsOf`); whoever handles the end closes them after. -/
def closePending (conversation : Conversation) : Conversation :=
  conversation.pending.foldl (fun held ticket => held.settle ticket .closed) conversation

/-- The permission request `ticket`, if the conversation holds it: its
call, its options and where it stands. -/
def permission? (conversation : Conversation) (ticket : Nat) :
    Option (ToolCall × Array PermissionOption × PermissionState) :=
  conversation.items.findSome? fun item =>
    match item with
    | .permission held _ call options state =>
      if held == ticket then some (call, options, state) else none
    | _ => none

/-- Whether a prompt may not be sent: one is on its way, or a turn is in
flight. -/
def busy (conversation : Conversation) : Bool :=
  conversation.awaiting || conversation.turn.isSome

/-- `conversation` with the tool call `id` shown whole: kept once, and
never shown cut again. -/
def shownWhole (conversation : Conversation) (id : String) : Conversation :=
  if conversation.whole.contains id then conversation
  else { conversation with whole := conversation.whole.push id }

/-! ## As a tree -/

/-- An argument as a leaf of a tree. -/
def leaf : Argument → Value
  | .nat value => .nat value
  | .int value => .int value
  | .str value => .str value
  | .bool value => .bool value

/-- The argument a leaf is. -/
def ofLeaf? : Value → Option Argument
  | .nat value => some (.nat value)
  | .int value => some (.int value)
  | .str value => some (.str value)
  | .bool value => some (.bool value)
  | _ => none

/-- Arguments as a tree: a list of leaves. -/
def leaves (arguments : List Argument) : Value :=
  .list (arguments.map leaf)

/-- The arguments a tree of leaves is. -/
def ofLeaves? : Value → Option (List Argument)
  | .list items => items.mapM ofLeaf?
  | _ => none

/-- A permission's state as arguments. -/
def stateArguments : PermissionState → List Argument
  | .pending => [.str "pending"]
  | .withdrawn => [.str "withdrawn"]
  | .closed => [.str "closed"]
  | .answered optionId => [.str "answered", .str optionId]

/-- An item as arguments: its kind's word, then its fields. -/
def itemArguments : Item → List Argument
  | .prompt text turn => [.str "prompt", .str text] ++ Arguments.optionalNat turn
  | .message id text => .str "message" :: Arguments.optionalString id ++ [.str text]
  | .toolCall call => .str "toolCall" :: call.toArguments
  | .permission ticket turn call options state =>
    .str "permission" :: Arguments.permission ticket turn call options ++ stateArguments state
  | .turnEnded turn stopReason => [.str "turnEnded", .nat turn, .str stopReason]
  | .note text => [.str "note", .str text]
  | .userMessage id text => .str "userMessage" :: Arguments.optionalString id ++ [.str text]

/-- The item `arguments` are, wholly. -/
def item? (arguments : List Argument) : Option Item :=
  Arguments.whole read arguments
where
  /-- An item off the front of the arguments, and the rest. -/
  read : List Argument → Option (Item × List Argument)
    | .str "prompt" :: .str text :: rest => do
      let (turn, rest) ← Arguments.optionalNat? rest
      return (.prompt text turn, rest)
    | .str "message" :: rest => do
      let (id, rest) ← Arguments.optionalString? rest
      let .str text :: rest := rest | none
      return (.message id text, rest)
    | .str "toolCall" :: rest => do
      let (call, rest) ← ToolCall.take? rest
      return (.toolCall call, rest)
    | .str "permission" :: rest => do
      let (permission, rest) ← Arguments.permission? Item.permission rest
      match rest with
      | .str "pending" :: rest =>
        some (permission .pending, rest)
      | .str "withdrawn" :: rest =>
        some (permission .withdrawn, rest)
      | .str "closed" :: rest =>
        some (permission .closed, rest)
      | .str "answered" :: .str optionId :: rest =>
        some (permission (.answered optionId), rest)
      | _ =>
        none
    | .str "turnEnded" :: .nat turn :: .str stopReason :: rest =>
      some (.turnEnded turn stopReason, rest)
    | .str "note" :: .str text :: rest => some (.note text, rest)
    | .str "userMessage" :: rest => do
      let (id, rest) ← Arguments.optionalString? rest
      let .str text :: rest := rest | none
      return (.userMessage id text, rest)
    | _ => none

/-- An optional value as a tree: null, or the value's tree. -/
def optional {α : Type} (encode : α → Value) : Option α → Value
  | none => .null
  | some value => encode value

/-- The field `name` of `fields`, null when there is none. -/
def field (fields : List (String × Value)) (name : String) : Value :=
  ((fields.find? (·.1 == name)).map (·.2)).getD .null

/-- An optional value read from a tree with `decode`: null is none. -/
def optional? {α : Type} (decode : Value → Option α) : Value → Option (Option α)
  | .null => some none
  | tree => (decode tree).map some

/-- A conversation as a tree. -/
def encode (conversation : Conversation) : Value :=
  .record
    [("number", .nat conversation.number), ("agent", .str conversation.agent),
      ("location", conversation.location.encode), ("buffer", optional .nat conversation.buffer),
      ("session", optional .nat conversation.session),
      ("sessionId", optional .str conversation.sessionId),
      ("mode", optional .str conversation.mode),
      ("modes", .list (conversation.modes.toList.map fun mode => leaves mode.toArguments)),
      ("settings",
        .list (conversation.settings.toList.map fun setting => leaves setting.toArguments)),
      ("title", optional .str conversation.title),
      ("usage", optional (fun usage => leaves usage.toArguments) conversation.usage),
      ("items", .list (conversation.items.toList.map fun item => leaves (itemArguments item))),
      ("whole", .list (conversation.whole.toList.map .str)),
      ("turn", optional .nat conversation.turn), ("awaiting", .bool conversation.awaiting),
      ("ended", optional .str conversation.ended), ("replaying", .bool conversation.replaying),
      ("item", optional AgentRecord.encodeItem conversation.item),
      ("name", optional .str conversation.name), ("repl", optional .nat conversation.repl),
      ("chat", .bool conversation.chat)]

/-- A natural number's tree. -/
def nat? : Value → Option Nat
  | .nat value => some value
  | _ => none

/-- A string's tree. -/
def str? : Value → Option String
  | .str value => some value
  | _ => none

/-- The conversation a tree is (`encode`), if it is one. -/
def decode : Value → Option Conversation
  | .record fields => do
    let number ← nat? (field fields "number")
    let agent ← str? (field fields "agent")
    let location ← Location.decode? (field fields "location")
    let buffer ← optional? nat? (field fields "buffer")
    let session ← optional? nat? (field fields "session")
    let sessionId ← optional? str? (field fields "sessionId")
    let mode ← optional? str? (field fields "mode")
    let .list modes := field fields "modes" | none
    let modes ←
      modes.toArray.mapM fun tree => do
          Arguments.whole Mode.take? (← ofLeaves? tree)
    -- A tree written before the field was added holds none: no settings.
    let settings ←
      match field fields "settings" with
      | .null =>
        some #[]
      | .list settings =>
        settings.toArray.mapM fun tree => do
            Arguments.whole Setting.take? (← ofLeaves? tree)
      | _ =>
        none
    let title ← optional? str? (field fields "title")
    let usage ←
      optional?
          (fun tree => do
            Arguments.whole Usage.take? (← ofLeaves? tree))
          (field fields "usage")
    let .list items := field fields "items" | none
    let items ←
      items.toArray.mapM fun tree => do
          item? (← ofLeaves? tree)
    -- A tree written before the field was added holds none, and may hold
    -- `unfolded`, the fold state the conversation kept then, which is the
    -- core's now and is ignored: no call shown whole.
    let whole ←
      match field fields "whole" with
      | .null =>
        some #[]
      | .list ids =>
        ids.toArray.mapM str?
      | _ =>
        none
    let turn ← optional? nat? (field fields "turn")
    let .bool awaiting := field fields "awaiting" | none
    let ended ← optional? str? (field fields "ended")
    -- A tree written before the field was added holds none: not replaying.
    let replaying ←
      match field fields "replaying" with
      | .null =>
        some false
      | .bool value =>
        some value
      | _ =>
        none
    -- A tree written before the field was added holds none: no item.
    let item ← optional? AgentRecord.decodeItem? (field fields "item")
    -- A tree written before the field was added holds none: no name.
    let name ← optional? str? (field fields "name")
    -- A tree written before the field was added holds none: no REPL session.
    let repl ← optional? nat? (field fields "repl")
    -- A tree written before the field was added holds none: no REPL
    -- buffer's mirror.
    let chat ←
      match field fields "chat" with
      | .null =>
        some false
      | .bool value =>
        some value
      | _ =>
        none
    return {
        number, agent, location, buffer, session, sessionId, mode, modes, settings, title, usage,
        items, whole, turn, awaiting, ended, replaying, item, name, repl, chat }
  | _ => none

end Conversation

end Acp
