import Acp.Conversation.Store
import Acp.Generated
import Acp.Permissions.Queue
import Acp.Table.Every
import Acp.Table.List
import Acp.Table.Preview
import AgentsApi.Table
import Editor.Api
import Editor.BeforeScene
import Editor.Display
import Editor.Job

/-!
# The agent table, the agents lists and the stall watchdog, on the editor side

What acp keeps of each project's agent table (`AgentsApi/Table.lean`,
`docs/design/agent-hosting.md`, "The agent table and resume, as built"),
over the editor API. The conversation's commands (`Acp/Conversation.lean`)
feed it; this module reads the conversations from their store
(`Acp/Conversation/Store.lean`) and never imports the commands.

## The table

A project's records live in its project store (`AgentsApi.Table.store`,
the cell `agents-table`), whose codec `Acp.setup` registers, so they are
kept across a restart (`AgentsApi.Table.keep`). An agent's id is minted by
`agent-start` one past the largest id of any project's table and of any
conversation (`mint`), so a kept id is never reused; it is the number of
the agent's conversation. `change` applies changes to the record of an id,
wherever its project is, writes the table back, writes every agents list
again and arms the watchdog.

## The stall watchdog

What the watchdog decides is the pure core's (`AgentsApi/Table.lean`):
whom it watches (`AgentRecord.watched`) and its verdict at a deadline
(`AgentRecord.verdict`); this module only carries them out. While a record
is watched, one job, `agent-stall`, keyed `agent-stall <id>` and carrying
the generation it was armed at, waits on the job clock until its deadline:
`AgentRecord.stallTimeout` from its start, or the deadline its verdict
gave. It is armed once, not again for each batch, so a stream of batches
starts no jobs; at its deadline its command does what the verdict says,
with the record as it is then. A record no longer watched has its watchdog
cancelled. The ids whose watchdog is armed are kept in an unscoped store
(`armedStore`); when the session was last heard from is the record's
(`AgentRecord.heardAt`), from the time the session job stamps on its
batch.

## The agents lists

One buffer a project, `*agents: <project>*` or the first free name of it,
read-only, in the major mode `agent-list`, in the workspace of the buffer
it was opened from. Its text is derived from the project's table and the
conversations on every redraw (`Acp/Table/List.lean`), never kept apart;
each change of the table or of a conversation writes every list again,
whole, from the list's rich-text description (`drawn`), each view keeping
its row (`Acp.Generated.rewrite`), and each group's fold keeping its
toggled state by its key. `agent-visit` and the list's keys read the
agent on the cursor's row from the same description's map of rows
(`listed?`), drawn with the list's own filter, so the map always matches
the text, narrowed or not. The lists' numbers are kept in an unscoped
store (`listStore`); closing one drops it.

Each list has a filter (`ListFilter`, `Acp/Table/List.lean`): whether it
shows archived sessions (`agent-list-all` sets it, `agent-list` clears it)
and the text it is narrowed to (`agent-list-narrow`). The filters are kept
by the list's buffer in an unscoped store (`filterStore`), for the session
alone, so a narrowing holds across every redraw, a refresh and
`agent-list` run again, until it is cleared; closing the list drops its
filter.

What each row is handed (`shownOf`, `ListedShown`) is read here: whether a
session of its id runs, the branch of its workspace from the workspace
table, the title of the first pending request of its live conversation
(`rowRequest`, the request the list's `a` answers too, of the conversation
`liveOf` finds), and its age, the list's time less its
last activity (`AgentRecord.lastActivity`), saturating, so a batch heard
after the last tick reads `now`. Each cell is measured in its face
(`Display.measure`, `Display.widthIn`), and the columns are `gap` points
apart, or a space's width when that is wider.

## The every-project list

`agent-list` with its prefix (`agent-list!`) shows one more list, the
every-project list (`showEveryList`; `Acp/Table/Every.lean`): one buffer,
`*agents: every project*` or the first free name of it, in no workspace,
its number kept in an unscoped store (`everyListStore`), dropped when it
closes. What a list buffer lists is its scope (`scopeOf?`, `ListScope`):
every project's for that buffer, and otherwise its workspace's project's,
so `listOf?`, `drawn`, `listed?` and `redrawLists` serve both, and the
list's keys read its rows' records from every project's table, flattened.
It hides archived sessions, and keeps its filter and its narrowing as any
list does. `listBufferOf?` never finds it, since it has no workspace.

## The preview

With `agent-list-preview` on in a list (`previewCommand`, the
list's localleader `v`), moving its cursor onto a session's row shows that
session in another window, the focus kept in the list
(`Acp/Table/Preview.lean`). It is per list and off by default: each list's
state, by its buffer, is kept in an unscoped store (`previewStore`,
`acp-agent-list-previews`), for the session alone, absent while it is off;
closing the list drops it. `n`, `p`, a plain motion and a search are seen
alike, since what notices the move is the value before the scene
(`previewScene`, `Editor.BeforeScene`, named `acp-list-preview`), which
returns at once unless the focused buffer is a list with its preview on.
It reads the row's record as the list's keys do (`rowRecord?`), decides
(`Preview.decide`) and carries it out (`previewSettle`):

- an open session's REPL buffer is displayed for the opener
  `agent-list-preview`, so a display rule may send previews elsewhere, a
  window that shows it already used, and otherwise a new one in the stack;
  later previews go to the window the last one used while it is still a
  window and is not the list's, so moving through the rows piles up no
  windows;
- a session no conversation holds a buffer for, as after a restart, has
  its record written into one read-only buffer, `*agent preview*` or the
  first free name of it, whose number is kept in an unscoped store
  (`previewBufferStore`) until it closes; nothing is asked of the REPL or
  sent to the agent, and only a visit resumes it;
- the focus goes back to the list's window when a display rule took it.

A preview never marks a session seen (only a visit does,
`Acp.Conversation.visitRecord`), so a finished session stays unread.
Turning the preview off leaves the windows as they are.

## The run of steps

The conversation's next and previous session (`agent-next-session`,
`agent-previous-session`) step through the order as a run
(`Acp/Table/Every.lean`, `step`), kept in an unscoped store
(`steppingStore`), for the session alone: the agent the last step visited
and the agents its steps found finished and so marked seen. A press in the
conversation the last step visited goes on with it; any other starts a new
one.

## The count of waiting sessions

`showWaiting` keeps on the REPL buffer of every chat mirror the value
`agent-waiting` (`Acp.Table.waitingName`): how many sessions of every
project wait, other than that mirror's (`otherWaiting` over `everyOrder`),
which the segment of that name draws. It is written only when it differs
from the value held, on every change of a table (`change`, `add`), and by
the chats' wiring (`Acp/Chat.lean`'s `update`, and `agent-start` once its
mirror is saved).

## The list's clock

The job clock is read only by a job, so the list keeps its time in an
unscoped store (`timeStore`), for the session alone. One job,
`agent-list-clock` (`clockJob`), keyed by its name, waits on the job clock
until its deadline (none: at once), and hands the loop its command
(`clockCommand`) with the time it read: it keeps that time, writes every
list again and, while a list is open, starts the job again for `listTick`
later. Showing a list starts it at once, restarting it if it ran, and
closing the last list cancels it. Before the first tick the time is not
known, and every age reads `-`.
-/

namespace Acp.Table

open Editor
open AgentsApi

/-- The name of the agents list's major mode. -/
def modeName : String :=
  "agent-list"

/-- The name of the stall watchdog's job. -/
def stallJob : String :=
  "agent-stall"

/-- The key the stall watchdog of the agent `id` runs under. -/
def stallKey (id : Nat) : String :=
  s!"{stallJob} {id}"

/-- The numbers of the agents lists, in an unscoped store. -/
def listStore : Store (Array Nat) :=
  { name := "acp-agent-lists", version := 1, initial := #[]
    encode := fun numbers => .list (numbers.toList.map .nat)
    decode := fun
      | .list items =>
        items.toArray.mapM fun
          | .nat number => some number
          | _ => none
      | _ => none }

/-- Each agents list's filter, by its buffer's number, in an unscoped
store (the module docs). -/
def filterStore : Store (Array (Nat × ListFilter)) :=
  { name := "acp-agent-list-filters", version := 1, initial := #[]
    encode := fun filters =>
      .list
        (filters.toList.map fun (number, filter) =>
          .list
            [.nat number, .bool filter.all,
              match filter.name with
              | some text => .str text
              | none => .null])
    decode := fun
      | .list items =>
        items.toArray.mapM fun
          | .list [.nat number, .bool all, .str text] => some (number, { all, name := some text })
          | .list [.nat number, .bool all, .null] => some (number, { all })
          | _ => none
      | _ => none }

/-- The filter of the agents list `buffer`: none set is `{}`. -/
def filterOf (buffer : BufferId) : EditorM ListFilter := do
  let held := (← editorState).workspaces.getUnscoped filterStore
  return ((held.find? (·.1 == buffer.index)).map (·.2)).getD {}

/-- Sets the filter of the agents list `buffer`. -/
def setFilter (buffer : BufferId) (filter : ListFilter) : EditorM Unit := do
  let held := ((← editorState).workspaces.getUnscoped filterStore).filter (·.1 != buffer.index)
  Workspace.setUnscoped filterStore
      (if filter == {} then held else held.push (buffer.index, filter))

/-- The name of the command that turns an agents list's preview on and off
(the module docs, "The preview"), and the opener its previews are
displayed for. -/
def previewName : String :=
  "agent-list-preview"

/-- A preview's shown thing as a value: none, a buffer's number, or a
record's id and text. -/
def shownValue : Option Preview.Shown → Value
  | none => .null
  | some (.buffer number) => .list [.str "buffer", .nat number]
  | some (.record id text) => .list [.str "record", .nat id, .str text]

/-- A preview's shown thing read back from its value (`shownValue`). -/
def shownOfValue? : Value → Option (Option Preview.Shown)
  | .null => some none
  | .list [.str "buffer", .nat number] => some (some (.buffer number))
  | .list [.str "record", .nat id, .str text] => some (some (.record id text))
  | _ => none

/-- Each agents list's preview, while it is on, by its buffer's number, in
an unscoped store (the module docs, "The preview"). -/
def previewStore : Store (Array (Nat × Preview.Held)) :=
  { name := "acp-agent-list-previews", version := 1, initial := #[]
    encode := fun held =>
      .list
        (held.toList.map fun (number, preview) =>
          .list
            [.nat number, shownValue preview.shown,
              match preview.view with
              | some view => .nat view
              | none => .null])
    decode := fun
      | .list items =>
        items.toArray.mapM fun
          | .list [.nat number, shown, view] => do
            let shown ← shownOfValue? shown
            let view ←
              match view with
              | .nat view =>
                some (some view)
              | .null =>
                some none
              | _ =>
                none
            pure (number, { shown, view })
          | _ => none
      | _ => none }

/-- The preview of the agents list `buffer`, while it is on. -/
def previewOf? (buffer : BufferId) : EditorM (Option Preview.Held) := do
  let held := (← editorState).workspaces.getUnscoped previewStore
  return (held.find? (·.1 == buffer.index)).map (·.2)

/-- Sets the preview of the agents list `buffer`: none turns it off. -/
def setPreview (buffer : BufferId) (held? : Option Preview.Held) : EditorM Unit := do
  let held := ((← editorState).workspaces.getUnscoped previewStore).filter (·.1 != buffer.index)
  Workspace.setUnscoped previewStore
      (match held? with
      | some preview => held.push (buffer.index, preview)
      | none => held)

/-- The number of the buffer a preview writes a record into, once one is
made, in an unscoped store (the module docs, "The preview"). -/
def previewBufferStore : Store (Option Nat) :=
  { name := "acp-agent-preview-buffer", version := 1, initial := none
    encode := fun
      | some number => .nat number
      | none => .null
    decode := fun
      | .nat number => some (some number)
      | .null => some none
      | _ => none }

/-- The records of the project `identity`. -/
def records (identity : Project.Identity) : EditorM (Array AgentRecord) := do
  return (← editorState).workspaces.getOfProject Table.store identity

/-- The project of the workspace at `location`, if it is one's. -/
def projectOf? (location : Location) : EditorM (Option Project) := do
  return ((← editorState).workspaces.workspace? location).map (·.project)

/-- Every project's identity, name and records. -/
def everyTable : EditorM (Array (Project × Array AgentRecord)) := do
  let state ← editorState
  return state.workspaces.projects.map fun (project, _) =>
      (project, state.workspaces.getOfProject Table.store project.identity)

/-- The record of the agent `id` and its project, wherever it is. -/
def locate? (id : Nat) : EditorM (Option (Project × AgentRecord)) := do
  return (← everyTable).findSome? fun (project, held) =>
      (held.find? (·.id == id)).map fun record => (project, record)

/-- The id to mint for a new agent: one past the largest of every project's
table and every conversation. -/
def mint : EditorM Nat := do
  let kept := (← everyTable).flatMap fun (_, held) => held.map (·.id)
  let live := (← Acp.Conversation.conversations).map (·.number)
  return AgentsApi.Table.mint (kept ++ live)

/-- The live conversation of the agent `id` among `conversations`: one of
its number that has not ended. The one rule of which conversation is the
agent's that `running`, `rowRequest` and the agents list's keys read. -/
def liveOf (conversations : Array Conversation) (id : Nat) : Option Conversation :=
  conversations.find? fun conversation => conversation.number == id && conversation.ended.isNone

/-- Whether a session of the agent `id` runs in this process: it has a live
conversation (`liveOf`). -/
def running (conversations : Array Conversation) (id : Nat) : Bool :=
  (liveOf conversations id).isSome

/-- The request the row of the agent `id` shows and its `a` answers, with
the conversation it is of: the first pending request of the agent's live
conversation (`liveOf`); none when it has none. -/
def rowRequest (conversations : Array Conversation) (id : Nat) :
    Option (Conversation × PermissionRequest) := do
  let conversation ← liveOf conversations id
  let request ← (Permissions.pendingRequests conversation)[0]?
  pure (conversation, request)

/-- The numbers of the agents lists. -/
def listBuffers : EditorM (Array Nat) := do
  return (← editorState).workspaces.getUnscoped listStore

/-- The every-project list's buffer number, once one is open, in an
unscoped store (the module docs). -/
def everyListStore : Store (Option Nat) :=
  { name := "acp-agent-every-list", version := 1, initial := none
    encode := fun
      | some number => .nat number
      | none => .null
    decode := fun
      | .nat number => some (some number)
      | .null => some none
      | _ => none }

/-- The every-project list's buffer number, if one is open. -/
def everyListBuffer : EditorM (Option Nat) := do
  return (← editorState).workspaces.getUnscoped everyListStore

/-- The run of steps the conversation's next and previous session make,
once one is made, in an unscoped store (the module docs; `Stepping`):
the agent its last step visited, then those it marked seen. -/
def steppingStore : Store (Option Stepping) :=
  { name := "acp-agent-stepping", version := 1, initial := none
    encode := fun
      | some run => .list (.nat run.visited :: run.seen.toList.map .nat)
      | none => .null
    decode := fun
      | .list (.nat visited :: seen) =>
        (seen.mapM fun (item : Value) =>
              match item with
              | .nat id => some id
              | _ => none).map
          fun (seen : List Nat) => some { visited, seen := seen.toArray }
      | .null => some none
      | _ => none }

/-- The run of steps held, if one was made. -/
def stepping : EditorM (Option Stepping) := do
  return (← editorState).workspaces.getUnscoped steppingStore

/-- What an agents list shows: one project's sessions, or every
project's. -/
inductive ListScope where
  /-- The sessions of this project, whose workspace the list is in. -/
  | project (project : Project)
  /-- The sessions of every project: the every-project list. -/
  | every

/-- What the buffer `buffer` lists, were it an agents list: every project
when it is the every-project list, and otherwise the project of its
workspace; none for a buffer with no workspace. -/
def scopeOf? (buffer : BufferId) : EditorM (Option ListScope) := do
  if (← everyListBuffer) == some buffer.index then
    return some .every
  let some (_, project) := (← editorState).workspaceOf? buffer | return none
  return some (.project project)

/-- Every project's name and records, in the editor's order. -/
def everyNamed : EditorM (Array (String × Array AgentRecord)) := do
  return (← everyTable).map fun (project, held) => (project.name, held)

/-- The agents list `buffer` would be (`scopeOf?`) and the records it
lists: its project's, or every project's for the every-project list; none
for a buffer with no workspace. -/
def listOf? (buffer : BufferId) : EditorM (Option (ListScope × Array AgentRecord)) := do
  match ← scopeOf? buffer with
  | some (.project project) =>
    return some (.project project, ← records project.identity)
  | some .every =>
    return some (.every, (← everyTable).flatMap (·.2))
  | none =>
    return none

/-- The name of the agents lists' clock job (the module docs). -/
def clockJob : String :=
  "agent-list-clock"

/-- How long the list's clock waits between ticks: a minute, the finest
step an age shows. -/
def listTick : Nat :=
  60000

/-- The least gap between two columns of the list, in points. -/
def gap : Nat :=
  16

/-- The list's time on the job clock, once its clock ticked, in an
unscoped store (the module docs). -/
def timeStore : Store (Option Nat) :=
  { name := "acp-agent-list-time", version := 1, initial := none
    encode := fun
      | some time => .nat time
      | none => .null
    decode := fun
      | .nat time => some (some time)
      | .null => some none
      | _ => none }

/-- The list's time, once its clock ticked. -/
def listTime : EditorM (Option Nat) := do
  return (← editorState).workspaces.getUnscoped timeStore

/-- What a listed `record` is handed (the module docs): whether it runs
among `conversations`, its age at `time`, the branch `branchOf` says its
workspace has, and the title of the request its row shows
(`rowRequest`). -/
def shownOf (conversations : Array Conversation) (branchOf : Location → Option Workspace.Branch)
    (time : Option Nat) (record : AgentRecord) : ListedShown :=
  { running := running conversations record.id
    age := do
      let time ← time
      let last ← record.lastActivity
      pure (time - last)
    branch := branchOf record.location
    permission := (rowRequest conversations record.id).map (·.2.call.title) }

/-- Each cell of `rows` measured in its face, row by row, and the gap
between columns: `gap`, or a space's width when that is wider. -/
def measure (rows : Array ListedRow) : EditorM (Array (Array Nat) × Nat) := do
  let width (cell : ListedCell) : DisplayM Nat :=
    match cell.face with
    | some face => Display.widthIn face cell.text
    | none => Display.measure { text := cell.text }
  let widths ← rows.mapM fun row => row.cells.mapM fun cell => (width cell : EditorM Nat)
  let space ← (Display.measure { text := " " } : EditorM Nat)
  return (widths, max gap space)

/-- The description of the agents list of `scope` showing `records` under
`filter`, and its map of rows, as the chosen view lists them now (the
module docs): a project's list (`render`), or the every-project list
(`renderEvery`), which reads every project's table itself. -/
def drawn (scope : ListScope) (records : Array AgentRecord) (filter : ListFilter) :
    EditorM (RichText × Array (Option Nat)) := do
  let view ← Acp.Conversation.chosenView
  let conversations ← Acp.Conversation.conversations
  let state ← editorState
  let shown := shownOf conversations (branchOf state.workspaces) (← listTime)
  match scope with
  | .project project =>
    let listed := rows view filter records shown
    let (widths, gap) ← measure listed
    return render project.name filter listed widths gap
  | .every =>
    let listed := everyRows view filter (← everyNamed) shown
    let (widths, gap) ← measure listed
    return renderEvery filter listed widths gap

/-- The records of the open agents list `buffer` and its map of rows,
drawn with its own filter, so the map matches its text; none for a buffer
that is no agents list. -/
def listed? (buffer : BufferId) : EditorM (Option (Array AgentRecord × Array (Option Nat))) := do
  unless (← listBuffers).contains buffer.index do
    return none
  let some (scope, held) ← listOf? buffer | return none
  return some (held, (← drawn scope held (← filterOf buffer)).2)

/-- The agent on the cursor's row of the agents list `target` shows: the id
the row's map gives and its record, if the list holds it; none on a
header or group row, or in a buffer that is no agents list. The one read
of the row the list's keys (`Acp.Conversation.rowAgent`) and the preview
make, so the two never disagree. -/
def rowRecord? (target : Target) : EditorM (Option (Nat × Option AgentRecord)) := do
  let some (held, map) ← listed? target.window.buffer | return none
  let some row ← Generated.cursorRow target.window.id target.buffer.text | return none
  let some id := (map[row]?).join | return none
  return some (id, held.find? (·.id == id))

/-- Writes the text of every agents list again (the module docs). -/
def redrawLists : EditorM Unit := do
  for index in ← listBuffers do
    if let some (scope, held)← listOf? ⟨index⟩ then
      Generated.rewrite ⟨index⟩ (← drawn scope held (← filterOf ⟨index⟩)).1 (follow := false)

/-- Starts the list's clock, to tick at `deadline`, or at once with none,
in place of a clock that runs. -/
def startClock (deadline : Option Nat) : EditorM Unit := do
  let arguments := (deadline.map fun deadline => [.nat deadline]).getD []
  discard <| startJob clockJob arguments (key := some clockJob)

/-- The command the list's clock hands the loop once the job clock read
`time` (the module docs): keeps it, writes every list again and, while a
list is open, ticks again `listTick` later. -/
def clockCommand (time : Nat) : EditorM Unit := do
  Workspace.setUnscoped timeStore (some time)
  redrawLists
  unless (← listBuffers).isEmpty do
    startClock (some (time + listTick))

/-- The list's clock (the module docs): waits on the job clock until its
deadline, at once with none, and hands the loop its command with the time
it read. -/
def clockWork (arguments : List Argument) : Work := fun _ => do
  match arguments with
  | [.nat deadline] =>
    waitUntil deadline
  | [] =>
    pure ()
  | _ =>
    throw s!"{clockJob}: its arguments are not a deadline"
  return clockCommand (← now)

/-- Drops the buffer `id` from the agents lists, and its filter and its
preview, if it is one, and stops the list's clock once no list is open;
forgets the preview's buffer if it is that, so no list's preview holds it
as shown. -/
def closingList (id : BufferId) : EditorM Unit := do
  let state ← editorState
  if state.workspaces.getUnscoped previewBufferStore == some id.index then
    Workspace.setUnscoped previewBufferStore none
    Workspace.setUnscoped previewStore
        ((state.workspaces.getUnscoped previewStore).map fun (number, preview) =>
          (number, { preview with shown := none }))
  let held ← listBuffers
  if held.contains id.index then
    let left := held.filter (· != id.index)
    Workspace.setUnscoped listStore left
    setFilter id {}
    setPreview id none
    if (← everyListBuffer) == some id.index then
      Workspace.setUnscoped everyListStore none
    if left.isEmpty then
      cancelJob clockJob

/-- The buffer a preview writes a record into (the module docs, "The
preview"): the one held, or a new one, `*agent preview*` or the first free
name of it, read-only, in no workspace, its number kept; none when it
cannot be made. -/
def previewRecordBuffer : EditorM (Option BufferId) := do
  let state ← editorState
  if let some index := state.workspaces.getUnscoped previewBufferStore then
    if (state.buffer? ⟨index⟩).isSome then
      return some ⟨index⟩
  let .ok id ← createBuffer (state.freeName "*agent preview*") | return none
  discard <| id.setReadOnly true
  Workspace.setUnscoped previewBufferStore (some id.index)
  return some id

/-- The buffer a preview of `what` shows: the conversation's, or the
preview's own with the record written into it; none when that cannot be
made. -/
def previewBuffer (what : Preview.Shown) : EditorM (Option BufferId) := do
  match what with
  | .buffer number =>
    return some ⟨number⟩
  | .record _ text =>
    let some id ← previewRecordBuffer | return none
    Generated.rewrite id { text } (follow := false)
    return some id

/-- Shows `buffer` where `place` says, for the list in the view `list`:
the view it is shown in, or the refusal. -/
def previewPlaced (buffer : BufferId) (place : Preview.Place) (list : ViewId) :
    EditorM (Except LayoutRefusal ViewId) := do
  match place with
  | .reuse index =>
    let view : ViewId := ⟨index⟩
    return (← view.show buffer).map fun () => view
  | .display =>
    buffer.display list previewName (focus := false) (fallback := .stack)

/-- The value before the scene of the agents lists' preview (the module
docs, "The preview"): returns at once unless the focused buffer is an
agents list with its preview on; otherwise shows what `Preview.decide`
says for its cursor's row, keeps the focus on the list's window and notes
what it showed and where. A refused display is said under
`agent-list-preview`, and nothing is noted. -/
def previewSettle : EditorM Unit := do
  let state ← editorState
  let some target := state.focusedTarget? | return
  let list := target.window.buffer
  unless (← listBuffers).contains list.index do
    return
  let some held ← previewOf? list | return
  let row? := (← rowRecord? target).bind (·.2)
  let conversation? ←
    match row? with
    | some record =>
      Acp.Conversation.conversation? record.id
    | none =>
      pure none
  let listView := target.window.id
  match
    Preview.decide (some held) row? conversation? listView.index
      (state.frame.all.map (·.index)) with
  | .stay =>
    return
  | .show what place =>
    let some buffer ← previewBuffer what | message s!"{previewName}: the preview could not be made"
    match ← previewPlaced buffer place listView with
    | .error refusal =>
      message s!"{previewName}: {refusal.describe}"
    | .ok view =>
      if (← editorState).frame.focused != listView then
        discard <| listView.focus
      setPreview list (some { shown := some what, view := some view.index })

/-- The agents lists' preview's value before the scene (the module docs,
"The preview"). -/
def previewScene : BeforeScene :=
  { name := "acp-list-preview", settle := previewSettle }

/-- `agent-list-preview` (the module docs, "The preview"): turns the
preview of the agents list it is run in on, or off, and says which;
outside a list, says it is not in one. -/
def previewCommand (call : Call) : EditorM Unit := do
  let list := call.target.window.buffer
  unless (← listBuffers).contains list.index do
    message s!"{previewName}: not in an agents list"
    return
  match ← previewOf? list with
  | some _ =>
    setPreview list none
    message s!"{previewName}: off"
  | none =>
    setPreview list (some {})
    message s!"{previewName}: on"

/-- The ids of the agents whose stall watchdog is armed, in an unscoped
store. -/
def armedStore : Store (Array Nat) :=
  { name := "acp-agent-watch", version := 1, initial := #[]
    encode := fun ids => .list (ids.toList.map .nat)
    decode := fun
      | .list items =>
        items.toArray.mapM fun
          | .nat id => some id
          | _ => none
      | _ => none }

/-- The ids of the agents whose stall watchdog is armed. -/
def armedIds : EditorM (Array Nat) := do
  return (← editorState).workspaces.getUnscoped armedStore

/-- Notes whether the stall watchdog of the agent `id` is armed. -/
def setArmed (id : Nat) (armed : Bool) : EditorM Unit := do
  let held := (← armedIds).filter (· != id)
  Workspace.setUnscoped armedStore (if armed then held.push id else held)

/-- Starts the stall watchdog of the agent `id`, armed at the generation
`heard`, to wait until `deadline?`, or with none until
`AgentRecord.stallTimeout` after it starts. -/
def start (id heard : Nat) (deadline? : Option Nat) : EditorM Unit := do
  let deadline :=
    match deadline? with
    | some deadline => [.bool true, .nat deadline]
    | none => [.bool false]
  if (← startJob stallJob (.nat id :: .nat heard :: deadline) (key := some (stallKey id))).isOk then
    setArmed id true

/-- Arms the stall watchdog of `record` once it is watched, unless one is
armed; cancels an armed one once it is not (the module docs). -/
def arm (record : AgentRecord) : EditorM Unit := do
  let armed := (← armedIds).contains record.id
  if record.watched then
    unless armed do
      start record.id record.heard none
  else
    if armed then
      cancelJob (stallKey record.id)
      setArmed record.id false

/-- Keeps on the REPL buffer of every chat mirror the count of the waiting
sessions of every project other than its own, as the value
`agent-waiting` the segment of that name draws (the module docs): written
only when it differs from the value held, a closed buffer's refusal
dropped. -/
def showWaiting : EditorM Unit := do
  let order := everyOrder (← everyNamed)
  for conversation in ← Acp.Conversation.conversations do
    let some index := conversation.buffer | continue
    unless conversation.chat do
      continue
    let id : BufferId := ⟨index⟩
    let count : Value := .nat (otherWaiting order (some conversation.number))
    if (← id.value? waitingName) != some count then
      discard <| id.setValue waitingName count

/-- Applies `changes`, in order, to the record of the agent `id`, writes its
project's table back, writes every agents list again and arms the
watchdog; nothing for an id no table holds. -/
def change (id : Nat) (changes : Array AgentsApi.Change) : EditorM Unit := do
  let some (project, _) ← locate? id | return
  let held :=
    changes.foldl (fun held change => AgentsApi.Table.apply held { agent := id, change })
      (← records project.identity)
  discard <| Project.set Table.store project.identity held
  redrawLists
  showWaiting
  if let some record := held.find? (·.id == id) then
    arm record

/-- Adds `record` to the table of the project of its workspace: whether it
was, since a workspace of no project has none. -/
def add (record : AgentRecord) : EditorM Bool := do
  let some project ← projectOf? record.location | return false
  discard <|
      Project.set Table.store project.identity
        (AgentsApi.Table.add (← records project.identity) record)
  redrawLists
  showWaiting
  return true

/-- The command the stall watchdog of the agent `id`, armed at the
generation `armed`, hands the loop once the job clock reached `deadline`:
it carries out the record's verdict (`AgentRecord.verdict`, the module
docs). -/
def stalledCommand (id armed deadline : Nat) : EditorM Unit := do
  setArmed id false
  let some (_, record) ← locate? id | return
  match record.verdict armed deadline with
  | .rest =>
    pure ()
  | .stall heard =>
    change id #[.stalled heard]
  | .rearm deadline heard =>
    start id heard (some deadline)

/-- The stall watchdog (the module docs): waits on the job clock until its
deadline, or `AgentRecord.stallTimeout` from its start with none, then
hands the loop its command. -/
def stallWork (arguments : List Argument) : Work := fun _ => do
  let (id, armed, deadline) ←
    match arguments with
    | [.nat id, .nat armed, .bool true, .nat deadline] =>
      pure (id, armed, deadline)
    | [.nat id, .nat armed, .bool false] =>
      pure (id, armed, (← now) + AgentRecord.stallTimeout)
    | _ =>
      throw s!"{stallJob}: its arguments are not an agent, a generation and a deadline"
  waitUntil deadline
  return stalledCommand id armed deadline

/-- The agents list of the project `identity`, if one is open. -/
def listBufferOf? (identity : Project.Identity) : EditorM (Option BufferId) := do
  let state ← editorState
  return (← listBuffers).findSome? fun index =>
      let id : BufferId := ⟨index⟩
      match state.workspaceOf? id with
      | some (_, project) => if project.identity == identity then some id else none
      | none => none

/-- Makes an agents list's buffer, `name` or the first free name of it,
read-only, in the workspace at `location` when one is given, in the list's
major mode, and notes it among the lists; or says under `opener` that it
could not be made. -/
def makeList (name : String) (location : Option Location) (opener : String) :
    EditorM (Option BufferId) := do
  let .ok id ← createBuffer ((← editorState).freeName name) |
    message s!"{opener}: the agents list could not be made"
    return none
  discard <| id.setReadOnly true
  if let some location := location then
    Workspace.setBufferWorkspace id location
  discard <| id.setMajorMode modeName
  Workspace.setUnscoped listStore ((← listBuffers).push id.index)
  return some id

/-- Shows the agents list `id` where the display rules say for the opener
`opener` acting on `asking`, set to show archived sessions when `all` and
not otherwise, its narrowing kept, written again, its clock started. -/
def showListBuffer (id : BufferId) (asking : ViewId) (opener : String) (all : Bool) :
    EditorM Unit := do
  setFilter id { (← filterOf id) with all }
  redrawLists
  startClock none
  discard <| id.display asking opener

/-- Shows the agents list of `project`, whose workspace is at `location`,
where the display rules say for the opener `opener` acting on `asking`: its
buffer, made if none is open, set to show archived sessions when `all`
and not otherwise, its narrowing kept, written again. Says under `opener`
when it cannot be made. -/
def showList (asking : ViewId) (location : Location) (project : Project) (opener : String)
    (all : Bool := false) : EditorM Unit := do
  let id ←
    match ← listBufferOf? project.identity with
    | some id =>
      pure id
    | none =>
      let some id ← makeList s!"*agents: {project.name}*" (some location) opener | return
      pure id
  showListBuffer id asking opener all

/-- The every-project list's buffer's name, before it is made free. -/
def everyListName : String :=
  s!"*agents: {everyTitle}*"

/-- Shows the every-project list where the display rules say for the
opener `opener` acting on `asking` (the module docs): its one buffer, made
in no workspace if none is open, hiding archived sessions, its narrowing
kept, written again. Says under `opener` when it cannot be made. -/
def showEveryList (asking : ViewId) (opener : String) : EditorM Unit := do
  let id ←
    match ← everyListBuffer with
    | some index =>
      pure (BufferId.mk index)
    | none =>
      let some id ← makeList everyListName none opener | return
      Workspace.setUnscoped everyListStore (some id.index)
      pure id
  showListBuffer id asking opener false

end Acp.Table
