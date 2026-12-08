import BuffersApi
import Editor.Api
import Editor.Command.Call
import Editor.Completion
import Editor.Jumps
import Editor.Links
import Editor.Mode
import EvilApi
import Repl.Complete
import Repl.Generated
import Repl.History
import Repl.Input
import Repl.Navigate
import Repl.Record
import Repl.Redraw
import Repl.Render
import Repl.Rendered
import ReplApi.Arguments
import ReplApi.Backend
import ReplApi.Open

/-!
# The REPL

One REPL buffer for every backend registered at repl-api's point
`ReplApi.Backend` (docs/design/repl.md, "The REPL buffer"). The buffer's
generated part is the transcript of its session, then the input region's
marker `> `; the text after the marker is the input region, edited as any
buffer's text is. What it shows and every rule it follows are decided by
the pure modules under `Repl/`; this module wires them over the editor's
API and the backend point. Each change of a REPL's record is one of
`Repl/Record.lean`'s transitions: a command or a job's handler reads the
record, calls the transition and writes the result.

## The commands

- `repl [backend]` (ex `repl`): with no name, asks `REPL backend: ` over
  the registered backends (`Backend.registered`), each annotated with its
  language, and the answer comes back to it. With a name, it shows the
  buffer of that backend and context if one is open, or makes one and
  starts its session. The context is the backend's (`StartsIn`): the
  editor; the focused buffer's workspace's root; or, for a directory, that
  root, else the directory of the buffer's file. It is refused with
  `repl: no REPL backend is registered`, `repl: no backend named <x>`, and
  `repl: <buffer> is in no workspace` (or `… in no directory`) when the
  context cannot be found. The buffer is shown with the cursor at the
  region's start.
- `repl-open <request>`, run by name with an open request
  (`ReplApi.open`, `ReplApi/Open.lean`), never typed: always makes a new
  buffer of the request's backend and starts a new session in it, named
  as the request asks (made free), else as `repl` names it, in the
  workspace at the context's root (`ReplApi.openingWorkspace`); the
  session's start carries the request's resume and tag and the buffer
  (`Start.buffer`, `Start.tag`); the first input, if any, is queued
  (`Record.opening`) and sent once the session has started; and the buffer
  is shown where the display rules say for the request's opener, the
  cursor at the region's start, when it asks to visit, and otherwise shown
  nowhere. It answers the request with the buffer it made, or its
  refusal, said in `ReplApi.OpenRefusal.describe`'s words
  (`ReplApi.answerOpen`).
- `repl-activate`, the mode's `activate` (`RET`): `repl-send` with the
  cursor in the input area, at or after the transcript's end
  (`Input.inInput`), and `repl-goto-input` anywhere else.
- `repl-send [text]` (localleader `s`, ex): with a non-blank text, sends
  that text, trimmed, as a send of the region would, queued mid-turn, and
  leaves the region alone; the text is recorded in no history and lands
  no view. With none, it sends the region's text, trimmed
  (`Input.inputOf?`), or with the region empty resumes a paused queue, as
  `Record.send` decides: mid-turn the input is queued. Refused, the region
  kept exactly, with `repl-send: no input` (nothing queued either),
  `… the session is not started yet` and `… the session has ended`. On
  acceptance a typed input is recorded in its backend's history and the
  region emptied, the buffer written again, and the input to order now, if
  any, ordered (`dispatch`); an input ordered now by a send made with the
  cursor in the input area lands it on that input's turn
  (`Repl/Landing.lean`, `Record.land`), the oldest queued input's when the
  send resumed the queue. A send that only queues lands nothing, nor does
  one whose order closed its turn at once (the job could not start).
- `repl-interrupt` (localleader `c`, ex): orders an interrupt and pauses
  the send queue (`Record.interrupted`), or says
  `repl-interrupt: no turn in flight`.
- `repl-restart` (localleader `r`, ex): orders the session to stop and
  starts a fresh session of the same backend and context in the same
  buffer once it has ended, noting `session restarted`
  (`Record.restarted`); with the session already ended, at once.
- `repl-clear` (localleader `l`, ex): empties the transcript, keeping the
  region, the session, the history and the send queue; refused mid-turn
  with `repl-clear: a turn is in flight` (`Record.clear`).
- `repl-clear-queue` (localleader `Q`, ex): empties the send queue and its
  pause, saying `repl-clear-queue: cleared <n> queued input(s)`, or
  `repl-clear-queue: the queue is empty` (`Record.clearQueue`).
- `repl-previous-input` and `repl-next-input` (localleader `P` and `N`):
  the history walk (`Repl/History.lean`) over the backend's stored history;
  a shown input replaces the region and puts the cursor at its end. At
  either end they say `repl-previous-input: no earlier input` and
  `repl-next-input: no newer input`.
- `repl-next-turn` and `repl-previous-turn` (localleader `t` and `T`; `C-n`
  and `C-p` tuned for the Vim scheme): put the cursor on the first byte of
  the next or previous turn's input row (`Repl/Navigate.lean`), never
  wrapping, and at either end say `repl-next-turn: no turn after the
  cursor` (or `before`).
- `repl-goto-input` (localleader `i`): puts the cursor at the region's end.

## The jobs and the commands they hand the loop

- `repl-session`, keyed `repl-session <n>`, registered over the point
  (`Extension.workJob ReplApi.Backend`): starts the session of its backend
  in its context, with the record's resume and tag and its buffer, posts
  `repl-started`, then loops on `next`, posting each
  batch as `repl-events` and waiting `batchPause` on the job clock after
  each, until the session's end or a refusal, which it finishes with as
  `repl-ended`.
- `repl-order`: hands the session an order and finishes with the reply, as
  `repl-ordered` (`Record.ordered`): a refusal is noted
  `-- <command>: <refusal>`, and a refused input of the current session
  closes its turn `-- failed: not taken` and takes the turn back to idle.
- A session's end, said by its job as `repl-ended` (`Record.ended`), closes
  every turn not yet ended `-- failed: the session ended`, so a later
  session's events never land in an earlier session's turn.
- `repl-started` opens the record (`Record.started`), and settles it, so a
  first input an open request queued is sent now, and `repl-events`
  applies the batch (`Record.applyBatch`).
- After a batch, an order's reply and a session's end, the record is
  advanced (`settle`, `Record.advance`): the oldest queued input is sent
  once the turn is idle and the queue not paused, ordered with sender
  `repl-send` (`dispatch`), and an input whose order job cannot start is
  closed as a refused one, which pauses the queue.

Completion at point in the input region (the at-point source `repl`, the
jobs `repl-complete` and `repl-ask`) is `Repl/Complete/Listed.lean`'s.

A REPL buffer gets its backend's minor mode, if its registration names
one (`Registration.minorMode`), after the mode `repl` (`makeBuffer`), so a
backend's own keys are in its buffers alone. A backend that names the
command its URLs run (`Registration.urlCommand`) has its Markdown items'
URL links run it (`Rendered.guardUrls`).

Each change of a record writes the buffer's generated part again item by
item (`redraw`; docs/design/repl.md, "Rich output"): the Markdown items the
plan writes are rendered first (`Repl/Rendered.lean`, `Redraw.renders`),
then the plan from the transcript the buffer shows, as its record of
extents in the unscoped store `repl-shown` says, to the record's
(`Redraw.plan`, `whole` for the first write and when the record disagrees)
is applied inside `Repl.Generated.keepingCursors`, with the marker as its
trailer, so each view keeps its text or follows the newest output as
`Repl/Generated.lean` says; the record of extents is kept, each landing
moved with its view's head (`Landing.moved`) and stepped (`Landing.step`)
over the positions read from the extents, and the cursor placed as its
step says. A send's landing and the turn keys read the positions from the
record of extents too (`positions`), and from a fresh render of the kept
documents when it is stale. An item's folds and links are written with it
and are the core's: the folds mode toggles a fold, writing nothing, and the
links mode follows a link, a command span running its command with its
arguments; `RET` off a link still reaches `repl-activate`.

Closing a REPL buffer (`BuffersApi.Closing`) orders its session to stop,
cancels its session job and drops its record, its record of extents and
its walk.

The rules settled for this phase, each a default the owner may revise, are
in docs/design/repl.md, "Settled rules (defaults, 2026-12-06)".
-/

namespace Repl

open Editor
open ReplApi
open ReplApi.Arguments

/-! ## Names

The names of the commands another package runs (`sendName`, `activateName`,
`interruptName`, the history walk's and the turn keys') are repl-api's
(`ReplApi/Open.lean`), as is `repl-open`'s (`openName`). -/

/-- The command that opens a REPL. -/
def replName : String :=
  "repl"

/-- The command that restarts the session. -/
def restartName : String :=
  "repl-restart"

/-- The command that empties the transcript. -/
def clearName : String :=
  "repl-clear"

/-- The command that empties the send queue. -/
def clearQueueName : String :=
  "repl-clear-queue"

/-- The command that puts the cursor in the input region. -/
def gotoInputName : String :=
  "repl-goto-input"

/-- The command the session job posts its start with. -/
def startedName : String :=
  "repl-started"

/-- The command the session job posts each batch with. -/
def eventsName : String :=
  "repl-events"

/-- The session job. -/
def sessionJob : String :=
  "repl-session"

/-- The order job. -/
def orderJob : String :=
  "repl-order"

/-- The REPL buffer's major mode. -/
def modeName : String :=
  "repl"

/-- The label of the prompt for a backend. -/
def promptLabel : String :=
  "REPL backend: "

/-- How long the session job waits after posting a batch before it takes the
next, in milliseconds. -/
def batchPause : Nat :=
  50

/-- The most batches a session takes: more than any session lives for. -/
def takeLimit : Nat :=
  1000000000

/-- The key the session job of the REPL `number` runs under. -/
def sessionKey (number : Nat) : String :=
  s!"{sessionJob} {number}"

/-! ## The records -/

/-- Every REPL's record. -/
def records : EditorM (Array Record) := do
  return (← editorState).workspaces.getUnscoped store

/-- The record of the REPL `number`, if there is one. -/
def record? (number : Nat) : EditorM (Option Record) := do
  return (← records).find? (·.number == number)

/-- The record of the REPL the buffer `buffer` shows, if it is one's. -/
def ofBuffer? (buffer : BufferId) : EditorM (Option Record) := do
  return (← records).find? (·.buffer == buffer.index)

/-- Keeps `record`, in place of the one of its number. -/
def save (record : Record) : EditorM Unit := do
  let all ← records
  let all :=
    if all.any (·.number == record.number) then
      all.map fun held => if held.number == record.number then record else held
    else all.push record
  Workspace.setUnscoped store all

/-- How many REPLs were opened, in the unscoped store `repl-count`, so a
REPL's number is never another's. -/
def countStore : Store Nat :=
  { name := "repl-count", version := 1, initial := 0, encode := .nat
    decode := fun
      | .nat count => some count
      | _ => none }

/-- A fresh REPL number. -/
def mint : EditorM Nat := do
  let number := (← editorState).workspaces.getUnscoped countStore + 1
  Workspace.setUnscoped countStore number
  return number

/-- The walk the REPL `number`'s region holds, if any. -/
def walk? (number : Nat) : EditorM (Option History.Walk) := do
  return ((← editorState).workspaces.getUnscoped History.walkStore).find? (·.number == number)

/-- Keeps `walk` in place of its REPL's. -/
def saveWalk (walk : History.Walk) : EditorM Unit := do
  let all := (← editorState).workspaces.getUnscoped History.walkStore
  Workspace.setUnscoped History.walkStore (all.filter (·.number != walk.number) |>.push walk)

/-- Drops the walk of the REPL `number`. -/
def dropWalk (number : Nat) : EditorM Unit := do
  let all := (← editorState).workspaces.getUnscoped History.walkStore
  Workspace.setUnscoped History.walkStore (all.filter (·.number != number))

/-- The history of the backend `backend`. -/
def entries (backend : String) : EditorM History.Entries := do
  return History.entriesOf ((← editorState).workspaces.getUnscoped History.historyStore) backend

/-! ## The buffer -/

/-- The input region of the buffer `id`: the byte it starts at and its text;
none for a buffer with no editable tail. -/
def regionOf (id : BufferId) : EditorM (Option (Nat × String)) := do
  let some buffer := (← editorState).buffer? id | return none
  if buffer.editableFrom.isNone then
    return none
  let start ← id.generatedEnd buffer.text
  return some (start, ← buffer.text.slice start (← buffer.text.byteLength))

/-- Replaces the input region of the buffer `id` with `text`. -/
def replaceRegion (id : BufferId) (text : String) : EditorM Unit := do
  let some (start, _) ← regionOf id | return
  let .ok held ← id.text | return
  held.replaceRange start (← held.byteLength) text

/-- Makes a REPL buffer called `name` of the backend `registration`:
read-only, with an editable tail from 0, which its first write moves to the
marker's end, in the mode `repl` and then the backend's minor mode, if it
names one, so only buffers of that backend get it, and in the workspace at
`location`, if any. -/
def makeBuffer (name : String) (registration : Registration) (location : Option Location) :
    EditorM (Option BufferId) := do
  let .ok id ← createBuffer name "" | return none
  discard <| id.setReadOnly true
  discard <| id.setEditableFrom (some 0)
  if let some location := location then
    Workspace.setBufferWorkspace id location
  discard <| id.setMajorMode modeName
  if let some minor := registration.minorMode then
    discard <| id.addMinorMode minor
  return some id

/-- Whether the selection of `view` is one collapsed range, and its head. -/
def collapsedHead (view : ViewId) : EditorM (Option (Nat × Bool)) := do
  match ← view.selection with
  | .ok selection =>
    match selection.ranges[selection.primary]? with
    | some range =>
      return some (range.head, selection.ranges.size == 1 && range.anchor == range.head)
    | none =>
      return none
  | .error _ =>
    return none

/-- Steps each landing of `record` after a write of its buffer, whose layout
is `layout` (`Landing.step`): places the cursors they move, and keeps the
landings that hold. -/
def stepLandings (record : Record) (layout : Render.Positions) : EditorM Record := do
  let id : BufferId := ⟨record.buffer⟩
  let .ok text ← id.text | return record
  let last := if layout.transcriptEnd == 0 then none else some (layout.transcriptEnd - 1)
  let mut kept := #[]
  for landing in record.landings do
    let view : ViewId := ⟨landing.view⟩
    let some (head, collapsed) ← collapsedHead view | continue
    let shown ←
      match last with
      | some byte =>
        pure ((← Generated.lastShown view byte).getD false)
      | none =>
        pure true
    match
      landing.step head collapsed (layout.outputStart landing.turn) (record.turnEnded landing.turn)
        shown with
    | .keep =>
      kept := kept.push landing
    | .place offset after =>
      Jumps.placeCursor view offset
      match after with
      | .hold placed =>
        kept := kept.push placed
      | .toInput =>
        Jumps.placeCursor view (← text.byteLength)
      | .drop =>
        pure ()
    | .toInput =>
      Jumps.placeCursor view (← text.byteLength)
    | .drop =>
      pure ()
  return { record with landings := kept }

/-- The record of what the buffer of the REPL `number` shows, if there is
one (`Redraw.shownStore`). -/
def shown? (number : Nat) : EditorM (Option Redraw.Shown) := do
  return ((← editorState).workspaces.getUnscoped Redraw.shownStore).find? (·.number == number)

/-- Keeps `shown` in place of its REPL's. -/
def saveShown (shown : Redraw.Shown) : EditorM Unit := do
  let all := (← editorState).workspaces.getUnscoped Redraw.shownStore
  Workspace.setUnscoped Redraw.shownStore (all.filter (·.number != shown.number) |>.push shown)

/-- Drops the record of what the buffer of the REPL `number` shows. -/
def dropShown (number : Nat) : EditorM Unit := do
  let all := (← editorState).workspaces.getUnscoped Redraw.shownStore
  Workspace.setUnscoped Redraw.shownStore (all.filter (·.number != number))

/-- Where things are in the buffer of `record` (`Redraw.layoutFor`): from
the record of what it shows when that describes its transcript, and from a
fresh render of its kept documents otherwise. -/
def positions (record : Record) : EditorM Render.Positions := do
  let rendered ← Rendered.kept ⟨record.buffer⟩ (Render.pieces record.transcript)
  return Redraw.layoutFor rendered record.number record.transcript (← shown? record.number)

/-- Writes the buffer of `record` again from it (the module docs): the pieces
that changed since the record held, each Markdown one rendered first, each
view kept or following; then its landings moved with their views and
stepped; and keeps the record. -/
def redraw (record : Record) : EditorM Unit := do
  let id : BufferId := ⟨record.buffer⟩
  let generatedLength ←
    match ← id.text with
    | .ok text =>
      id.generatedEnd text
    | .error _ =>
      pure 0
  let previous := (← record? record.number).map (·.transcript)
  let shown ← shown? record.number
  let keys := Redraw.renders previous shown record.number record.transcript generatedLength
  let pieces := Render.pieces record.transcript
  let urlCommand := (← Backend.named record.backend).bind (·.urlCommand)
  let rendered ← Rendered.renderPieces id record.context pieces keys urlCommand
  let plan := Redraw.plan rendered previous shown record.number record.transcript generatedLength
  let moves ← Generated.keepingCursors id plan.writes (trailer := Input.markerBytes)
  saveShown plan.shown
  let landings :=
    record.landings.map fun landing =>
      match moves.find? (·.1 == landing.view) with
      | some (_, before, after) => landing.moved before after
      | none => landing
  let positions := Render.layoutOf pieces (plan.shown.extents.map (·.bytes))
  save (← stepLandings { record with landings } positions)

/-- Applies `change` to the record of the REPL `number`, keeps it and
writes its buffer again; nothing for a REPL there is none of. -/
def update (number : Nat) (change : Record → Record) : EditorM Unit := do
  let some record ← record? number | return
  redraw (change record)

/-- Displays the buffer `id` for the command `opener` acting on the view
`asking`, with the cursor at the region's start. -/
def displayInRegion (id : BufferId) (asking : ViewId) (opener : String) : EditorM Unit := do
  let .ok view ← id.display asking opener | return
  let .ok text ← id.text | return
  Jumps.placeCursor view (← id.generatedEnd text)

/-! ## The jobs and the commands they hand the loop -/

/-- The session job's arguments: the REPL, the backend's name, the context,
the earlier session to resume, if any, the opener's tag, if any, and the
REPL's buffer. -/
def sessionArguments (record : Record) : List Argument :=
  [.nat record.number, .str record.backend] ++ record.context.toArguments ++
    optionalString record.resume ++
    optionalString record.tag ++
    [.nat record.buffer]

/-- The session job's arguments read back (`sessionArguments`): the REPL, the
backend's name and the start its session is given. -/
def sessionArguments? : List Argument → Option (Nat × String × Start)
  | .nat number :: .str name :: rest => do
    let (context, rest) ← Context.take? rest
    let (resume, rest) ← optionalString? rest
    let (tag, rest) ← optionalString? rest
    let [.nat buffer] := rest | none
    some (number, name, { context, resume, tag, buffer := some buffer })
  | _ => none

/-- The order job's arguments: the REPL, the backend's name, the session,
the command that sent it, and the order. -/
def orderArguments (number : Nat) (backend : String) (session : Nat) (sender : String)
    (order : Order) : List Argument :=
  [.nat number, .str backend, .nat session, .str sender] ++ order.toArguments

/-- The words of the session's end, if `batch` holds it. -/
def endingOf (batch : Batch) : Option Ending :=
  batch.events.findSome? fun event =>
    match event with
    | .ended how => some how
    | _ => none

/-- Starts the session job of `record`, or notes why it could not start. -/
def startSession (record : Record) : EditorM Unit := do
  match
    ← startJob sessionJob (sessionArguments record) (key := some (sessionKey record.number)) with
  | .error refusal =>
    update record.number fun record =>
        { record with
          transcript := record.transcript.note s!"{replName}: {refusal.describe}"
          phase := .ended refusal.describe }
  | .ok () =>
    pure ()

/-- Starts the order job with the input `text` for `record`'s session, sent
by `repl-send`: the input a send or the queue's advance gives to order now.
When the job cannot start, the turn waiting for it is closed as the
session's refusal of it would close it (`Record.ordered`), which pauses the
queue. Run once `record` is kept. -/
def dispatch (record : Record) (text : String) : EditorM Unit := do
  let some session := record.session | return
  match
    ←
      startJob orderJob
          (orderArguments record.number record.backend session sendName (.input text)) with
  | .ok () =>
    pure ()
  | .error refusal =>
    update record.number
        (·.ordered session sendName (.input text) (.error (.refused refusal.describe)))

/-- Keeps `record` advanced (`Record.advance`) and writes its buffer again,
then orders the queued input the advance sends, if any. -/
def settle (record : Record) : EditorM Unit := do
  let (advanced, now) := record.advance
  redraw advanced
  if let some text := now then
    dispatch advanced text

/-- Applies `change` to the record of the REPL `number` and settles it
(`settle`); nothing for a REPL there is none of. -/
def advancing (number : Nat) (change : Record → Record) : EditorM Unit := do
  let some record ← record? number | return
  settle (change record)

/-- `repl-ended`: the REPL and how its session ended (`Record.ended`); a
restart waiting for the end starts a fresh session. -/
def endedCommand (number : Nat) (how : String) : EditorM Unit := do
  let some record ← record? number | return
  let record := record.ended how
  if record.restarting then
    let fresh := record.restarted
    redraw fresh
    startSession fresh
  else
    settle record

/-- The session job (the module docs). -/
def sessionWork (backends : Array Backend) (arguments : List Argument) : Work := fun _ => do
  let some (number, name, start) := sessionArguments? arguments
    | throw s!"{sessionJob}: its arguments are not a REPL, a backend and a start"
  let some backend := Backend.choose backends name
    | return endedCommand number s!"no backend named {name}"
  match ← backend.start start with
  | .error refusal =>
    return endedCommand number s!"the session did not start: {refusal.describe}"
  | .ok started =>
    post { command := startedName, arguments := .nat number :: started.toArguments }
    for _ in [0:takeLimit] do
      match ← backend.next started.session with
      | .error refusal =>
        return endedCommand number refusal.describe
      | .ok batch =>
        post { command := eventsName, arguments := .nat number :: batch.toArguments }
        if let some how := endingOf batch then
          return endedCommand number (Ending.words how)
        sleep batchPause
    return endedCommand number s!"no end after {takeLimit} batches"

/-- `repl-ordered`: the reply to `order`, sent by `sender`, applied to the
REPL `number` (the module docs). -/
def orderedCommand (number session : Nat) (sender : String) (order : Order)
    (reply : Except Refusal Unit) : EditorM Unit :=
  advancing number (·.ordered session sender order reply)

/-- The order job: hands the session its order and finishes with the
reply. -/
def orderWork (backends : Array Backend) (arguments : List Argument) : Work := fun _ => do
  let .nat number :: .str name :: .nat session :: .str sender :: rest := arguments
    | throw s!"{orderJob}: its arguments are not a REPL, a backend, a session, a sender and an order"
  let some order := Order.ofArguments? rest | throw s!"{orderJob}: its arguments hold no order"
  let some backend := Backend.choose backends name
    |
    return orderedCommand number session sender order
        (.error (.refused s!"no backend named {name}"))
  return orderedCommand number session sender order (← backend.order session order)

/-- Starts the order job with `order` for `record`'s session, sent by the
command `sender`, or says under `sender` why not. Whether it started. -/
def sendOrder (sender : String) (record : Record) (order : Order) : EditorM Bool := do
  let some session := record.session
    |
    do
      message s!"{sender}: the session is not started yet"
      return false
  match ← startJob orderJob (orderArguments record.number record.backend session sender order) with
  | .error refusal =>
    message s!"{sender}: {refusal.describe}"
    return false
  | .ok () =>
    return true

/-- `repl-started`: the REPL and its started session. -/
def startedCommand (call : Call) : EditorM Unit := do
  let .nat number :: rest := call.arguments | return
  let some started := Started.ofArguments? rest | return
  advancing number (·.started started.session)

/-- `repl-events`: the REPL and a batch of its session's events, applied. -/
def eventsCommand (call : Call) : EditorM Unit := do
  let .nat number :: rest := call.arguments | return
  let some batch := Batch.ofArguments? rest | return
  advancing number (·.applyBatch batch)

/-! ## The user's commands -/

/-- The record of `call`'s buffer, or what `name` says when it is none's. -/
def ofCall? (name : String) (call : Call) : EditorM (Option Record) := do
  match ← ofBuffer? call.target.window.buffer with
  | some record =>
    return some record
  | none =>
    message s!"{name}: {call.target.buffer.name} is not a REPL buffer"
    return none

/-- The context a session of `backend` opened from the buffer `id` starts in,
with the workspace it is in, or why there is none (the module docs). -/
def contextFor (backend : Backend) (id : BufferId) :
    EditorM (Except String (Context × Option Location)) := do
  let state ← editorState
  if let some record← ofBuffer? id then
    if record.backend == backend.name then
      return .ok (record.context, (state.workspaceOf? id).map (·.1.location))
  let workspace := (state.workspaceOf? id).map (·.1)
  let root := workspace.bind fun workspace => workspace.location.root?
  let name := ((state.buffer? id).map (·.name)).getD "this buffer"
  match backend.startsIn with
  | .editor =>
    return .ok (.editor, none)
  | .workspace =>
    match workspace, root with
    | some workspace, some root =>
      return .ok (.workspace root.toString, some workspace.location)
    | _, _ =>
      return .error s!"{replName}: {name} is in no workspace"
  | .directory =>
    match workspace, root with
    | some workspace, some root =>
      return .ok (.directory root.toString, some workspace.location)
    | _, _ =>
      match ((state.buffer? id).bind (·.file)).bind (·.path.parent) with
      | some directory =>
        return .ok (.directory directory.toString, none)
      | none =>
        return .error s!"{replName}: {name} is in no workspace and visits no file"

/-- The name a REPL buffer of `backend` in `context` is given. -/
def bufferName (backend : String) : Context → String
  | .editor => s!"*repl: {backend}*"
  | .directory path | .workspace path => s!"*repl: {backend} {Workspace.lastComponent ⟨path⟩}*"

/-- Shows the REPL of `backend` for `call`'s buffer's context, making it and
starting its session if none is open (the module docs). -/
def openRepl (call : Call) (backend : Backend) : EditorM Unit := do
  let (context, location) ←
    match ← contextFor backend call.target.window.buffer with
    | .ok found =>
      pure found
    | .error said =>
      message said
      return
  if let some record :=
      (← records).find? fun record =>
        record.backend == backend.name && record.context == context then
    displayInRegion ⟨record.buffer⟩ call.target.window.id replName
    return
  let number ← mint
  let some id ←
    makeBuffer ((← editorState).freeName (bufferName backend.name context)) backend.toRegistration
        location | message s!"{replName}: the REPL buffer could not be made"
  let record : Record := { number, buffer := id.index, backend := backend.name, context }
  redraw record
  startSession record
  displayInRegion id call.target.window.id replName

/-- `repl [backend]` (the module docs): the name is its first argument; an
answer of its prompt comes back with `true` after it. -/
def replCommand (call : Call) : EditorM Unit := do
  let backends ← Backend.registered
  if backends.isEmpty then
    message s!"{replName}: no REPL backend is registered"
    return
  match call.arguments with
  | .str text :: rest =>
    let name := text.trimAscii.toString
    if name.isEmpty then
      if rest matches .bool true :: _ then
        message s!"{replName}: no backend"
      else
        ask backends
    else
      match ← Backend.named name with
      | some backend =>
        openRepl call backend
      | none =>
        message s!"{replName}: no backend named {name}"
  | _ =>
    ask backends
where
  /-- Opens the prompt for a backend's name over `backends`, whose answer
  comes back to `repl`. -/
  ask (backends : Array Backend) : EditorM Unit := do
    let candidates :=
      backends.map fun backend =>
        { Completion.Candidate.ofText backend.name with annotation := some backend.language }
    if let .error refusal←
        prompt promptLabel { command := replName, arguments := [.bool true] } (sources :=
          [.given (Completion.Source.fixed "repl-backends" "repl-backend" candidates)]) then
      message s!"{replName}: {refusal.describe}"

/-- Makes a new REPL buffer of `backend` in `context` and starts its session:
named `name`, made free, or as `repl` names it; in the workspace at the
context's root (`ReplApi.openingWorkspace`); its start carrying `resume`
and `tag`; and its first input `input`, if any, queued (`Record.opening`)
and sent once the session has started. The buffer, or why none was made.
`repl-open` and the send commands (`Repl/Send.lean`) open a REPL with it. -/
def openNew (backend : Backend) (context : Context) (name : Option String := none)
    (resume tag : Option String := none) (input : Option String := none) :
    EditorM (Except OpenRefusal BufferId) := do
  let workspace ←
    match ← openingWorkspace context with
    | .ok workspace =>
      pure workspace
    | .error refusal =>
      return .error refusal
  let number ← mint
  let name := (← editorState).freeName (name.getD (bufferName backend.name context))
  let some id ←
    makeBuffer name backend.toRegistration (workspace.map (·.location)) | return .error .notMade
  let made : Record := { number, buffer := id.index, backend := backend.name, context, resume, tag }
  let record := made.opening input
  redraw record
  startSession record
  return .ok id

/-- `repl-open` (the module docs): opens the REPL buffer the open request
`call`'s arguments hold, always a new buffer and a new session
(`openNew`). -/
def openCommand (call : Call) : EditorM Unit := do
  let some request := Open.ofArguments? call.arguments | answerOpen (.error .notARequest)
  let some backend ←
    Backend.named request.backend | answerOpen (.error (.noBackend request.backend))
  match ← openNew backend request.context request.name request.resume request.tag request.input with
  | .error refusal =>
    answerOpen (.error refusal)
  | .ok id =>
    if request.visit then
      displayInRegion id call.target.window.id request.opener
    answerOpen (.ok id)

/-- Whether the cursor of `call`'s view is in the input area, and the
buffer's transcript's end, if it has an input region. -/
def inInputArea (call : Call) : EditorM Bool := do
  let text := call.target.buffer.text
  let (_, transcriptEnd?) ← Generated.followedLines call.target.window.buffer text Input.markerBytes
  match ← Links.headOf call, transcriptEnd? with
  | some head, some transcriptEnd =>
    return Input.inInput head transcriptEnd
  | _, _ =>
    return false

/-- The text `repl-send` was given, if a non-blank one: its first argument,
trimmed. -/
def givenText (call : Call) : Option String :=
  match call.arguments with
  | .str text :: _ =>
    let text := text.trimAscii.toString
    if text.isEmpty then none else some text
  | _ => none

/-- `repl-send` (the module docs). -/
def sendCommand (call : Call) : EditorM Unit := do
  let some record ← ofCall? sendName call | return
  if let some text := givenText call then
    match record.send (some text) with
    | .ok (sent, now) =>
      redraw sent
      if let some ordered := now then
        dispatch sent ordered
    | .error refused =>
      message s!"{sendName}: {refused.words}"
    return
  let id := call.target.window.buffer
  let some (_, region) ← regionOf id | message s!"{sendName}: no input"
  let text := Input.inputOf? region
  let (sent, now) ←
    match record.send text with
    | .ok accepted =>
      pure accepted
    | .error refused =>
      message s!"{sendName}: {refused.words}"
      return
  let fromInput ← inInputArea call
  if let some text := text then
    Workspace.setUnscoped History.historyStore
        (History.recorded ((← editorState).workspaces.getUnscoped History.historyStore)
          record.backend text)
    dropWalk record.number
    replaceRegion id ""
  redraw sent
  let some ordered := now | return
  dispatch sent ordered
  unless fromInput do
    return
  let turn := sent.transcript.turns.size - 1
  let some held ← record? record.number | return
  unless held.turn == .pending do
    return
  let some start := (← positions held).turnRows[turn]? | return
  let view := call.target.window.id
  Jumps.placeCursor view start
  Generated.scrollToTop view start
  save (held.land { view := view.index, turn, placed := start })

/-- `repl-goto-input` (the module docs). -/
def gotoInputCommand (call : Call) : EditorM Unit := do
  let some _ ← ofCall? gotoInputName call | return
  Jumps.placeCursor call.target.window.id (← call.target.buffer.text.byteLength)

/-- `repl-activate` (the module docs). -/
def activateCommand (call : Call) : EditorM Unit := do
  if ← inInputArea call then
    sendCommand call
  else
    gotoInputCommand call

/-- `repl-interrupt` (the module docs). -/
def interruptCommand (call : Call) : EditorM Unit := do
  let some record ← ofCall? interruptName call | return
  if record.turn == .idle then
    message s!"{interruptName}: no turn in flight"
  else if ← sendOrder interruptName record .interrupt then
    update record.number (·.interrupted)

/-- `repl-restart` (the module docs). -/
def restartCommand (call : Call) : EditorM Unit := do
  let some record ← ofCall? restartName call | return
  match record.phase, record.session with
  | .ended _, _ =>
    let fresh := record.restarted
    redraw fresh
    startSession fresh
  | _, some _ =>
    if ← sendOrder restartName record .stop then
      update record.number ({ · with restarting := true })
  | _, none =>
    message s!"{restartName}: the session is not started yet"

/-- `repl-clear` (the module docs). -/
def clearCommand (call : Call) : EditorM Unit := do
  let some record ← ofCall? clearName call | return
  match record.clear with
  | .ok cleared =>
    redraw cleared
  | .error refused =>
    message s!"{clearName}: {refused.words}"

/-- `repl-clear-queue` (the module docs). -/
def clearQueueCommand (call : Call) : EditorM Unit := do
  let some record ← ofCall? clearQueueName call | return
  match record.clearQueue with
  | .ok (cleared, count) =>
    redraw cleared
    message s!"{clearQueueName}: cleared {count} queued input{if count == 1 then "" else "s"}"
  | .error refused =>
    message s!"{clearQueueName}: {refused.words}"

/-- One press of the history walk under `name` (`Repl/History.lean`): a shown
input replaces the region, the cursor goes to the region's end and the
walk is kept, or dropped once it ended; a refusal leaves the region, the
cursor and the walk as they are. -/
def walkHistory (name : String)
    (step : Record → History.Entries → Option History.Walk → String → History.Step) (call : Call) :
    EditorM Unit := do
  let some record ← ofCall? name call | return
  let id := call.target.window.buffer
  let some (start, region) ← regionOf id | message s!"{name}: no input region"
  match step record (← entries record.backend) (← walk? record.number) region with
  | .show text walk =>
    replaceRegion id text
    Jumps.placeCursor call.target.window.id (start + text.utf8ByteSize)
    match walk with
    | some walk =>
      saveWalk walk
    | none =>
      dropWalk record.number
  | .noEarlier =>
    message s!"{name}: no earlier input"
  | .noNewer =>
    message s!"{name}: no newer input"

/-- `repl-previous-input` (the module docs). -/
def previousInputCommand (call : Call) : EditorM Unit :=
  walkHistory previousInputName (fun record => History.previous record.number) call

/-- `repl-next-input` (the module docs). -/
def nextInputCommand (call : Call) : EditorM Unit :=
  walkHistory nextInputName (fun _ => History.next) call

/-- Moves the cursor of `call`'s view to the turn `pick` chooses from the
turns' starts and its head, or says under `name` there is none `side` it. -/
def moveToTurn (name side : String) (pick : Array Nat → Nat → Option Nat) (call : Call) :
    EditorM Unit := do
  let some record ← ofCall? name call | return
  let some head ← Links.headOf call | return
  match pick (← positions record).turnStarts head with
  | some offset =>
    Jumps.placeCursor call.target.window.id offset
  | none =>
    message s!"{name}: no turn {side} the cursor"

/-- `repl-next-turn` (the module docs). -/
def nextTurnCommand (call : Call) : EditorM Unit :=
  moveToTurn nextTurnName "after" Navigate.after call

/-- `repl-previous-turn` (the module docs). -/
def previousTurnCommand (call : Call) : EditorM Unit :=
  moveToTurn previousTurnName "before" Navigate.before call

/-- What closing a buffer does: a REPL buffer's session is ordered to stop,
its session job cancelled, and its record, its record of extents and its
walk dropped. -/
def closing (id : BufferId) : EditorM Unit := do
  let some record ← ofBuffer? id | return
  if record.phase == .open then
    discard <| sendOrder replName record .stop
  cancelJob (sessionKey record.number)
  Workspace.setUnscoped store ((← records).filter (·.number != record.number))
  dropShown record.number
  dropWalk record.number

/-- The REPL buffer's major mode (the module docs): `activate` sends the
region in the input area and goes to it elsewhere; the localleader's `s`,
`c`, `r` and `l` send, interrupt, restart and clear, `P` and `N` walk the
history, `t` and `T` move to the next and previous turn, and `i` goes to
the input region, and `Q` clears the send queue; it asks the at-point
source `repl` (`Repl/Complete/Listed.lean`). It fills neither `nextItem`
nor `previousItem`, so the
Vim scheme's `j` and `k` stay its line motions; under the Vim scheme its
`C-n` and `C-p` move between turns. -/
def mode : Editor.Mode :=
  { name := modeName
    roles := [(Role.activate, activateName)]
    locals :=
      [("s", sendName), ("c", interruptName), ("r", restartName), ("l", clearName),
        ("P", previousInputName), ("N", nextInputName), ("t", nextTurnName),
        ("T", previousTurnName), ("i", gotoInputName), ("Q", clearQueueName)]
    atPoint := [Complete.atPointName]
    roleDescs := [(Role.activate, "send the input region, or go to it")]
    localDescs :=
      [("s", "send the input region"), ("c", "interrupt the turn"), ("r", "restart the session"),
        ("l", "clear the transcript"), ("P", "previous input"), ("N", "next input"),
        ("t", "next turn"), ("T", "previous turn"), ("i", "go to the input region"),
        ("Q", "clear the send queue")]
    tuned :=
      [{  scheme := EvilApi.schemeName
          keys := [("C-n", nextTurnName), ("C-p", previousTurnName)] }] }

end Repl
