import AgentsApi.Event
import Editor.Store
import Editor.Workspace

/-!
# The agent table: one record a session, and a pure reducer over its events

A project's sessions with agents, kept as data (`docs/design/agent-hosting.md`,
"The agent table"): one `AgentRecord` a session, whichever front end runs
it, in the project's store (`Table.store`, the cell `agents-table`). The
table holds a session's identity, its workspace, and its state on two axes;
never its transcript, which stays in the agent's own store.

- **Identity is three fields**: the id the editor mints (`id`, never
  reused: `Table.mint`), the provider's session id (`sessionId`), and a
  display name (`AgentRecord.name`): the user's name for the session
  (`userName`) when one is set, otherwise derived from the session's
  title, so a title never overwrites a user's name.
- **Attention** (`AgentRecord.attention`) is `waiting` while a permission
  request is pending, else `working` while a prompt is on its way or a turn
  is in flight, else `finished` (and unread) when a turn or the session
  ended since the last visit, else `idle`. It reads only those four fields.
- **Activity** (`AgentRecord.activity`) is the work in flight, the tool
  calls neither completed nor failed, or `unknown` once a working agent was
  silent past the stall timeout. Activity never feeds attention: an agent
  idle in the conversation may still have work in flight.

The reducer is pure: `AgentRecord.apply` takes a record and a `Change`, and
`Table.apply` applies a `TableEvent`, which names its agent by id, to that
agent's record alone. A `Change` is a session's typed event (`.event`) or a
step of the client's own: a prompt handed over, its reply, an answer taken,
the session opened or resumed, a visit, the stall watchdog's verdict, a
stop, a rename or an archive.

- **The stall watchdog** watches a record while it works and has not
  stalled (`AgentRecord.watched`). It is armed once, at the generation it
  was armed for (`heard`, the count of events heard), not again for each
  batch, and at its deadline `AgentRecord.verdict` says what it does:
  nothing once the agent is not watched; a stall at the generation it was
  armed for when nothing was heard since; armed again for the last
  batch's timeout (`stallTimeout` after `heardAt`, the job clock's time
  stamped on the batch, `.heardAt`) when one came since and that is still
  ahead; otherwise a stall at the last batch's generation. The reducer
  takes `.stalled` only at the record's own generation and while it is
  watched, so a verdict that comes after a later event changes nothing.
- **A loaded history** is replayed with `replaying` set, from `.resumed`
  until the next prompt: it adds no work, since nothing of a dead
  process is in flight.
- **Turn numbers belong to one process**: each session process numbers its
  turns from 1, so a session opened or resumed (`.opened`, `.resumed`)
  starts afresh (`AgentRecord.fresh`): the last ended turn, which keeps a
  turn's end heard before its prompt's reply from leaving it in flight, is
  forgotten with the rest of the old process.
- **Across a restart** (`AgentRecord.afterRestart`, the codec's `keep`):
  what died with the agent's process is cleared, a session cut off while
  waiting or working is marked unread, and one with no ending says the
  editor restarted.

- **A session's item** (`AgentRecord.item`, a `SessionItem`) is what a
  package started it to work on: an opaque reference, such as an `rdm:`
  ref, and a label. It is set once, from the start request
  (`AgentsApi.Start.item`), when the record is added; no `Change` alters
  it, and a restart keeps it. The reference is never parsed: it is only
  compared, exactly (`Table.withItem`), and the label only shown, whole.
- **A user's name** (`AgentRecord.userName`) is set from the start request
  (`AgentsApi.Start.name`), when the record is added, as the item is, and
  by a rename (`Change.renamed`), which sets it trimmed, or clears it when
  the name is blank so the name is the title's again. No other `Change`
  alters it, the derived name never overwrites it, and a restart keeps it.

The agents list reads four more facts, none of which feeds attention:

- **The last activity** (`lastActivity`) is the job clock's time of the
  session's last batch of events (`.heardAt`), the time `heardAt` stamps,
  outside a replayed history, which is no new activity. A stop or an end
  keeps it. A restart clears it: the job clock begins again with each
  process, so a time kept from a dead one compares to nothing.
- **The last line** (`lastLine`) is the first line of the agent's last
  message, trimmed and at most `lineLimit` characters, built from the
  reply's chunks (`AgentRecord.heardChunk`) with no text of the message
  kept beyond that line: only where its line stands (`line`, a
  `MessageLine`), which, while the line grows, holds it untrimmed, so a
  space at its end still joins the next chunk's text. A chunk of
  another message, or one after a tool call, a permission request, a
  turn's end, the session's end, a message of the user's or a prompt,
  begins a new message; a user's message never sets it. A stop, `quiet`,
  `fresh` and a restart keep it.
- **Archived** (`archived`) is set by `Change.archived` only while the
  record is `archivable`, once its session ended, and is otherwise
  nothing. An archived session stays in the table and can still be visited
  and resumed: a session that runs again (`.opened`, `.resumed`,
  `.resuming`) is no longer archived. A restart keeps it. Nothing is
  deleted.

The store is at version 3. Version 1 had no item; version 2 added it, and
then a user's name, read as none when missing; version 3 added the list's
facts. A version-2 tree migrates as never active, with no last line and
not archived, keeping a user's name it holds (`Table.migrateSecond`), and
a version-1 tree as having no item too (`Table.migrateFirst`, then
`migrateSecond`), so a table kept by an older build survives the
upgrade.

`acp` (packages/acp/) feeds the table, keeps it in the project's store,
registers its codec, lists it and resumes a session on its first visit.
-/

namespace AgentsApi

open Editor (Value Location Store)

/-- Where a session stands for the user: what it wants of them, in the
order a list shows it. -/
inductive Attention where
  /-- A permission request is pending. -/
  | waiting
  /-- A turn or the session ended since the last visit: finished and
  unread. -/
  | finished
  /-- A prompt is on its way or a turn is in flight. -/
  | working
  /-- None of those. -/
  | idle
  deriving DecidableEq, Repr, Inhabited

/-- An attention's place in a list's order: waiting first, then finished and
unread, working and idle. -/
def Attention.rank : Attention → Nat
  | .waiting => 0
  | .finished => 1
  | .working => 2
  | .idle => 3

/-- A piece of work in flight: a tool call neither completed nor failed. -/
structure WorkItem where
  /-- The agent's id for the call. -/
  id : String
  /-- What it does, as the agent words it. -/
  title : String
  /-- Its kind, as the protocol names it. -/
  kind : String
  deriving DecidableEq, Repr, Inhabited

/-- The work item a tool call is. -/
def WorkItem.of (call : ToolCall) : WorkItem :=
  { id := call.id, title := call.title, kind := call.kind }

/-- What a session has in flight: its work items, or unknown once a working
agent was silent past the stall timeout. -/
inductive Activity where
  /-- These items are in flight; none when the array is empty. -/
  | items (work : Array WorkItem)
  /-- Nothing has been heard for longer than the stall timeout. -/
  | unknown
  deriving DecidableEq, Repr, Inhabited

/-- What a package started a session to work on (the module docs): an
opaque reference, never parsed, and a label to show. -/
structure SessionItem where
  /-- The item's reference, such as an `rdm:` ref: only ever compared. -/
  reference : String
  /-- The item's label, shown whole. -/
  label : String
  deriving DecidableEq, Repr

/-- Where the first line of the agent's message being heard stands
(`AgentRecord.heardChunk`): the bookkeeping that builds `lastLine` from a
reply's chunks, with no text of the message kept beyond that line. -/
inductive MessageLine where
  /-- No message is being heard. -/
  | closed
  /-- The first line of the message `message` is still growing: `held` is
  its text so far, untrimmed, so a space at its end still joins the next
  chunk's text, while `lastLine` holds it trimmed. -/
  | building (message : Option String) (held : String)
  /-- The first line of the message `message` is done, and the rest of the
  message is ignored. -/
  | complete (message : Option String)
  deriving DecidableEq, Repr

/-- One session of the table (the module docs). -/
structure AgentRecord where
  /-- The id the editor minted for it; it never changes. -/
  id : Nat
  /-- The registered agent's name. -/
  agent : String
  /-- The front end that runs it. -/
  source : String := "acp"
  /-- The workspace it runs in; set once. -/
  location : Location
  /-- The provider's id for the session, once opened. -/
  sessionId : Option String := none
  /-- The session's title, as the agent set it: the display name's source. -/
  title : Option String := none
  /-- The tickets of permission requests awaiting an answer. -/
  pending : Array Nat := #[]
  /-- Whether a prompt is on its way and its reply has not come. -/
  awaiting : Bool := false
  /-- The turn in flight. -/
  turn : Option Nat := none
  /-- The latest turn that ended. -/
  lastEnded : Nat := 0
  /-- Whether a turn or the session ended since the last visit. -/
  unread : Bool := false
  /-- The tool calls in flight, oldest first. -/
  work : Array WorkItem := #[]
  /-- Whether it was silent past the stall timeout while working. -/
  stalled : Bool := false
  /-- How many of its events were heard: the stall watchdog's generation. -/
  heard : Nat := 0
  /-- When its session was last heard from, on the job clock: the time
  stamped on the last batch of its events. -/
  heardAt : Option Nat := none
  /-- Whether a loaded history is being replayed. -/
  replaying : Bool := false
  /-- Why its session ended, while none runs. -/
  ended : Option String := none
  /-- What a package started it to work on, if it did; set once. -/
  item : Option SessionItem := none
  /-- The user's name for it, if they gave one: set from the start request
  and by a rename (`Change.renamed`). -/
  userName : Option String := none
  /-- When its session last did something, on the job clock: the time of
  its last batch of events, outside a replayed history. A restart clears
  it, since the job clock begins again with each process. -/
  lastActivity : Option Nat := none
  /-- The first line of the agent's last message, trimmed and at most
  `lineLimit` characters; none until a message has some text. -/
  lastLine : Option String := none
  /-- Where the line of the message being heard stands (`MessageLine`). -/
  line : MessageLine := .closed
  /-- Whether the user archived it (`Change.archived`): only once it ended.
  It is still kept, visited and resumed. -/
  archived : Bool := false
  deriving DecidableEq, Repr

/-- What happens to a session: one of its events, or a step of the
client's. -/
inductive Change where
  /-- A prompt was handed to the service. -/
  | prompted
  /-- The service answered the prompt: the turn it began, or none when it
  was refused. -/
  | sent (turn : Option Nat)
  /-- The session produced `event`. -/
  | event (event : Event)
  /-- The session's next events were taken at `time` on the job clock. -/
  | heardAt (time : Nat)
  /-- The service took the answer to `ticket`. -/
  | answered (ticket : Nat)
  /-- The session opened, the provider's id `sessionId`. -/
  | opened (sessionId : String)
  /-- The session was loaded from the agent's store, its history to be
  replayed. -/
  | resumed (sessionId : String)
  /-- A visit began to resume it: its ending is forgotten, and the visit
  sees it. -/
  | resuming
  /-- The user visited it. -/
  | seen
  /-- The stall watchdog armed at the generation `heard` ran out. -/
  | stalled (heard : Nat)
  /-- The client stopped it, or it could not go on, for `reason`. -/
  | stopped (reason : String)
  /-- The user named it `name`: the user's name, trimmed, or none when it is
  blank, so the name is derived from the title again. -/
  | renamed (name : String)
  /-- The user archived it: taken only while it is `archivable`, and
  otherwise nothing. -/
  | archived
  deriving DecidableEq, Repr

/-- What the stall watchdog does at its deadline (`AgentRecord.verdict`). -/
inductive Watchdog where
  /-- Nothing: the agent is not watched. -/
  | rest
  /-- The reducer is told the agent stalled at the generation `heard`
  (`Change.stalled`). -/
  | stall (heard : Nat)
  /-- The watchdog waits again, until `deadline` on the job clock, armed at
  the generation `heard`. -/
  | rearm (deadline heard : Nat)
  deriving DecidableEq, Repr

/-- A change to the session whose record has the id `agent`. -/
structure TableEvent where
  /-- The id of the agent it is of. -/
  agent : Nat
  /-- The change. -/
  change : Change
  deriving DecidableEq, Repr

namespace AgentRecord

/-- The longest last line, in characters. -/
def lineLimit : Nat :=
  80

/-- Whether it may be archived: once its session ended, while no process
runs. -/
def archivable (record : AgentRecord) : Bool :=
  record.ended.isSome

/-- The longest display name, in characters. -/
def nameLimit : Nat :=
  60

/-- Its display name: the user's name when one is set; otherwise its
title's first line, trimmed and cut at `nameLimit` characters, or
`<agent> <id>` with no title. -/
def name (record : AgentRecord) : String :=
  let fallback := s!"{record.agent} {record.id}"
  match record.userName, record.title with
  | some given, _ => given
  | none, none => fallback
  | none, some title =>
    let line := ((title.splitOn "\n").headD "").trimAscii.toString
    if line.isEmpty then fallback else String.ofList (line.toList.take nameLimit)

/-- Its attention (the module docs): it reads only `pending`, `awaiting`,
`turn` and `unread`. -/
def attention (record : AgentRecord) : Attention :=
  if !record.pending.isEmpty then .waiting
  else
    if record.awaiting || record.turn.isSome then .working
    else if record.unread then .finished else .idle

/-- Its activity (the module docs). -/
def activity (record : AgentRecord) : Activity :=
  if record.stalled then .unknown else .items record.work

/-- Its work with `call` taken in: replaced or added while in flight, and
removed once completed or failed. -/
def track (work : Array WorkItem) (call : ToolCall) : Array WorkItem :=
  if call.status == "completed" || call.status == "failed" then work.filter (·.id != call.id)
  else
    if work.any (·.id == call.id) then
      work.map fun item => if item.id == call.id then WorkItem.of call else item
    else work.push (WorkItem.of call)

/-- `record` with nothing of a running process left: no request pending, no
prompt or turn, no work, no stall, no replay, no time it was heard at and
no message being heard. Its last activity and last line are kept. -/
def quiet (record : AgentRecord) : AgentRecord :=
  { record with
    pending := #[], awaiting := false, turn := none, work := #[], stalled := false
    replaying := false, heardAt := none, line := .closed }

/-- `record` as a new process of its session begins: `quiet`, and its turn
numbering forgotten, since each process numbers its turns from 1. -/
def fresh (record : AgentRecord) : AgentRecord :=
  { record.quiet with lastEnded := 0 }

/-- `held`, the line of a message so far, with `text`, the message's next
chunk, taken in: whitespace skipped while the line is empty, and the line
done at the first line break or once it is `lineLimit` characters long.
Says whether it is done. The line is untrimmed: `heardChunk` trims its
end. -/
def lineOf (held text : String) : String × Bool :=
  go held text.toList
where go (line : String) : List Char → String × Bool
    | [] => (line, false)
    | char :: rest =>
      if line.isEmpty && char.isWhitespace then go line rest
      else
        if char == '\n' then (line, true)
        else
          let line := line.push char
          if line.length ≥ lineLimit then (line, true) else go line rest

/-- `record` after a chunk of the agent's message `messageId?` (the module
docs): a chunk of the message being heard grows its line until the line is
done, and any other begins a new message, whose line becomes the last
line. The last line is none while the new message has no text. -/
def heardChunk (record : AgentRecord) (messageId? : Option String) (text : String) : AgentRecord :=
  let grow (held : String) :=
    let (line, done) := lineOf held text
    let shown := line.trimAsciiEnd.toString
    { record with
      lastLine := if shown.isEmpty then none else some shown
      line := if done then .complete messageId? else .building messageId? line }
  match record.line with
  | .complete message => if message == messageId? then record else grow ""
  | .building message held => if message == messageId? then grow held else grow ""
  | .closed => grow ""

/-- Whether `event` ends the agent's message being heard: something other
than its reply's text came between, so the next chunk begins a new
message. -/
def endsMessage : Event → Bool
  | .toolCall _ | .permission .. | .turnEnded .. | .ended _ | .userChunk .. => true
  | .chunk .. | .usage .. | .mode _ | .settings _ | .title _ | .withdrawn _ => false

/-- `record` after its session's event `event`. -/
def heardEvent (record : AgentRecord) (event : Event) : AgentRecord :=
  let record :=
    { record with
      heard := record.heard + 1, stalled := false
      line := if endsMessage event then .closed else record.line }
  match event with
  | .permission ticket .. =>
    { record with
      pending :=
        if record.pending.contains ticket then record.pending else record.pending.push ticket }
  | .withdrawn ticket => { record with pending := record.pending.filter (· != ticket) }
  | .toolCall call =>
    if record.replaying then record else { record with work := track record.work call }
  | .title text => { record with title := some text }
  | .turnEnded turn _ =>
    { record with
      turn := if record.turn == some turn then none else record.turn
      lastEnded := max record.lastEnded turn, unread := true }
  | .ended how =>
    { record.quiet with
      ended := some how.describe, unread := true }
  | .chunk messageId? text => record.heardChunk messageId? text
  | .userChunk .. | .usage .. | .mode _ | .settings _ => record

/-- `record` after `change` (the module docs). -/
def apply (record : AgentRecord) : Change → AgentRecord
  | .event event => record.heardEvent event
  | .heardAt time =>
    { record with
      heardAt := some time
      lastActivity := if record.replaying then record.lastActivity else some time }
  | .prompted =>
    { record with
      awaiting := true, unread := false, replaying := false, line := .closed }
  | .sent (some turn) =>
    { record with
      awaiting := false, turn := if record.lastEnded ≥ turn then record.turn else some turn }
  | .sent none => { record with awaiting := false }
  | .answered ticket => { record with pending := record.pending.filter (· != ticket) }
  | .opened sessionId =>
    { record.fresh with
      sessionId := some sessionId, ended := none, archived := false }
  | .resumed sessionId =>
    { record.fresh with
      sessionId := some sessionId, ended := none, replaying := true, archived := false }
  | .resuming =>
    { record with
      ended := none, unread := false, archived := false }
  | .seen => { record with unread := false }
  | .stalled heard =>
    if heard == record.heard && record.attention == .working then { record with stalled := true }
    else record
  | .stopped reason => { record.quiet with ended := record.ended.orElse fun _ => some reason }
  | .renamed name =>
    let name := name.trimAscii.toString
    { record with userName := if name.isEmpty then none else some name }
  | .archived => if record.archivable then { record with archived := true } else record

/-- How long a working agent may be silent before its activity is unknown,
in milliseconds on the job clock. -/
def stallTimeout : Nat :=
  120000

/-- Whether the stall watchdog watches `record`: while it works and has not
stalled. -/
def watched (record : AgentRecord) : Bool :=
  record.attention == .working && !record.stalled

/-- The verdict of the stall watchdog armed at the generation `armed` on
`record` once the job clock reached `deadline` (the module docs). With no
time heard at, a batch heard since counts a whole timeout from the
deadline. -/
def verdict (record : AgentRecord) (armed deadline : Nat) : Watchdog :=
  if !record.watched then .rest
  else
    if record.heard == armed then .stall armed
    else
      match record.heardAt with
      | some time =>
        if time + stallTimeout > deadline then .rearm (time + stallTimeout) record.heard
        else .stall record.heard
      | none => .rearm (deadline + stallTimeout) record.heard

/-- The words of the ending a record kept across a restart has when it had
none. -/
def restartedWords : String :=
  "the editor restarted"

/-- `record` as it is kept across a restart (the module docs): unread when
it was waiting or working, with nothing of its process left, and an
ending. -/
def afterRestart (record : AgentRecord) : AgentRecord :=
  let cut := record.attention == .waiting || record.attention == .working
  { record.quiet with
    unread := record.unread || cut, heard := 0, lastActivity := none
    ended := record.ended.orElse fun _ => some restartedWords }

/-! ## As a tree -/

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

/-- A natural number's tree. -/
def nat? : Value → Option Nat
  | .nat value => some value
  | _ => none

/-- A string's tree. -/
def str? : Value → Option String
  | .str value => some value
  | _ => none

/-- A boolean's tree. -/
def bool? : Value → Option Bool
  | .bool value => some value
  | _ => none

/-- A work item as a tree: a list of its id, title and kind. -/
def encodeWork (item : WorkItem) : Value :=
  .list [.str item.id, .str item.title, .str item.kind]

/-- The work item a tree is (`encodeWork`). -/
def decodeWork? : Value → Option WorkItem
  | .list [.str id, .str title, .str kind] => some { id, title, kind }
  | _ => none

/-- A session's item as a tree: a record of its reference and label. -/
def encodeItem (item : SessionItem) : Value :=
  .record [("reference", .str item.reference), ("label", .str item.label)]

/-- The session's item a tree is (`encodeItem`). -/
def decodeItem? : Value → Option SessionItem
  | .record fields => do
    let reference ← str? (field fields "reference")
    let label ← str? (field fields "label")
    return { reference, label }
  | _ => none

/-- Where a message's line stands as a tree: null when closed, otherwise a
record of its message, whether its line is done and, while it grows, the
text it holds. -/
def encodeLine : MessageLine → Value
  | .closed => .null
  | .building message held =>
    .record [("message", optional .str message), ("complete", .bool false), ("held", .str held)]
  | .complete message => .record [("message", optional .str message), ("complete", .bool true)]

/-- Where a message's line stands, as a tree is it (`encodeLine`). -/
def decodeLine? : Value → Option MessageLine
  | .null => some .closed
  | .record fields => do
    let message ← optional? str? (field fields "message")
    let complete ← bool? (field fields "complete")
    if complete then
      return .complete message
    let held ← str? (field fields "held")
    return .building message held
  | _ => none

/-- A record as a tree. -/
def encode (record : AgentRecord) : Value :=
  .record
    [("id", .nat record.id), ("agent", .str record.agent), ("source", .str record.source),
      ("location", record.location.encode), ("sessionId", optional .str record.sessionId),
      ("title", optional .str record.title), ("pending", .list (record.pending.toList.map .nat)),
      ("awaiting", .bool record.awaiting), ("turn", optional .nat record.turn),
      ("lastEnded", .nat record.lastEnded), ("unread", .bool record.unread),
      ("work", .list (record.work.toList.map encodeWork)), ("stalled", .bool record.stalled),
      ("heard", .nat record.heard), ("heardAt", optional .nat record.heardAt),
      ("replaying", .bool record.replaying), ("ended", optional .str record.ended),
      ("item", optional encodeItem record.item), ("userName", optional .str record.userName),
      ("lastActivity", optional .nat record.lastActivity),
      ("lastLine", optional .str record.lastLine), ("line", encodeLine record.line),
      ("archived", .bool record.archived)]

/-- The record a tree is (`encode`), if it is one. -/
def decode : Value → Option AgentRecord
  | .record fields => do
    let id ← nat? (field fields "id")
    let agent ← str? (field fields "agent")
    let source ← str? (field fields "source")
    let location ← Location.decode? (field fields "location")
    let sessionId ← optional? str? (field fields "sessionId")
    let title ← optional? str? (field fields "title")
    let .list pending := field fields "pending" | none
    let pending ← pending.toArray.mapM nat?
    let awaiting ← bool? (field fields "awaiting")
    let turn ← optional? nat? (field fields "turn")
    let lastEnded ← nat? (field fields "lastEnded")
    let unread ← bool? (field fields "unread")
    let .list work := field fields "work" | none
    let work ← work.toArray.mapM decodeWork?
    let stalled ← bool? (field fields "stalled")
    let heard ← nat? (field fields "heard")
    let heardAt ← optional? nat? (field fields "heardAt")
    let replaying ← bool? (field fields "replaying")
    let ended ← optional? str? (field fields "ended")
    let item ← optional? decodeItem? (field fields "item")
    let userName ← optional? str? (field fields "userName")
    let lastActivity ← optional? nat? (field fields "lastActivity")
    let lastLine ← optional? str? (field fields "lastLine")
    let line ← decodeLine? (field fields "line")
    let archived ← bool? (field fields "archived")
    return {
        id, agent, source, location, sessionId, title, pending, awaiting, turn, lastEnded, unread,
        work, stalled, heard, heardAt, replaying, ended, item, userName, lastActivity, lastLine,
        line, archived }
  | _ => none

end AgentRecord

namespace Table

/-- `records` after `event`: the change applied to the record of its agent,
and every other record left; none changes for an id no record has. -/
def apply (records : Array AgentRecord) (event : TableEvent) : Array AgentRecord :=
  records.map fun record => if record.id == event.agent then record.apply event.change else record

/-- `records` with `record` added last, in place of one of its id. -/
def add (records : Array AgentRecord) (record : AgentRecord) : Array AgentRecord :=
  if records.any (·.id == record.id) then
    records.map fun held => if held.id == record.id then record else held
  else records.push record

/-- `records` in a list's order: by attention (`Attention.rank`), then by
id. -/
def ordered (records : Array AgentRecord) : Array AgentRecord :=
  records.qsort fun a b =>
    a.attention.rank < b.attention.rank || a.attention.rank == b.attention.rank && a.id < b.id

/-- The id to mint next: one more than the largest of `ids`, so no id held
anywhere is reused. -/
def mint (ids : Array Nat) : Nat :=
  ids.foldl max 0 + 1

/-- The records of `records` whose item's reference is `reference`,
exactly, in table order: nothing is normalised, and a record with no item
never matches. -/
def withItem (records : Array AgentRecord) (reference : String) : Array AgentRecord :=
  records.filter fun record => record.item.any (·.reference == reference)

/-- The version-2 tree of a table its version 1 wrote: each record given a
null `item`, a session that names none. `none` for a tree that is no
list. -/
def migrateFirst : Value → Option Value
  | .list items =>
    some <|
      .list <|
      items.map fun
        | .record fields => .record (fields ++ [("item", .null)])
        | other => other
  | _ => none

/-- The version-3 tree of a table its version 2 wrote: each record given
none of the agents list's facts (a null `lastActivity`, `lastLine` and
`line`, and `archived` false), and a null `userName` when it has none, so a
user's name a version-2 tree holds is kept. `none` for a tree that is no
list. -/
def migrateSecond : Value → Option Value
  | .list items =>
    some <|
      .list <|
        items.map fun
          | .record fields =>
            let named :=
              if fields.any (·.1 == "userName") then fields else fields ++ [("userName", .null)]
            .record
              (named ++
                [("lastActivity", .null), ("lastLine", .null), ("line", .null),
                  ("archived", .bool false)])
          | other => other
  | _ => none

/-- What a table keeps across a restart: each record as
`AgentRecord.afterRestart` keeps it. -/
def keep (records : Array AgentRecord) : Array AgentRecord :=
  records.map AgentRecord.afterRestart

/-- A project's agent table, in its project's store: the cell
`agents-table`. An implementation that keeps it across a restart registers
its codec with `keep` (`Table.store.keptAcrossRestart (keep := Table.keep)`).
At version 3, which added the agents list's facts (the last activity, the
last line and the message it is built from, archived); a version-2 tree
migrates (`migrateSecond`), keeping a user's name it holds, and a version-1
tree, which had no item, migrates through both (`migrateFirst`, then
`migrateSecond`). -/
def store : Store (Array AgentRecord) :=
  { name := "agents-table", version := 3, initial := #[]
    encode := fun records => .list (records.toList.map AgentRecord.encode)
    decode := fun
      | .list items => items.toArray.mapM AgentRecord.decode
      | _ => none
    migrate := fun version tree =>
      match version with
      | 1 => migrateFirst tree >>= migrateSecond
      | 2 => migrateSecond tree
      | _ => none }

end Table

end AgentsApi
