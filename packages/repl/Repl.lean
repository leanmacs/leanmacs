import BuffersApi
import Editor.Api
import Editor.Command.Call
import Editor.Completion
import Editor.Jumps
import Editor.Links
import Editor.Mode
import EvilApi
import Repl.Generated
import Repl.History
import Repl.Input
import Repl.Navigate
import Repl.Record
import Repl.Render
import ReplApi.Arguments
import ReplApi.Backend

/-!
# The REPL

One REPL buffer for every backend registered at repl-api's point
`ReplApi.Backend` (docs/design/repl.md, "The REPL buffer"). The buffer's
generated part is the transcript of its session, then the input region's
marker `> `; the text after the marker is the input region, edited as any
buffer's text is. What it shows and every rule it follows are decided by
the pure modules under `Repl/`; this module wires them over the editor's
API and the backend point.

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
- `repl-activate`, the mode's `activate` (`RET`): `repl-send` with the
  cursor in the input area, at or after the transcript's end
  (`Input.inInput`), and `repl-goto-input` anywhere else.
- `repl-send` (localleader `s`, ex): sends the region's text, trimmed
  (`Input.inputOf?`). Refused, the region kept exactly, with
  `repl-send: no input`, `… the session is not started yet`,
  `… the session has ended` and `… a turn is in flight`. On acceptance the
  input is recorded in its backend's history, the turn's input row is
  written, the region emptied, and the job `repl-order` started with the
  input; a send made with the cursor in the input area lands it
  (`Repl/Landing.lean`).
- `repl-interrupt` (localleader `c`, ex): orders an interrupt, or says
  `repl-interrupt: no turn in flight`.
- `repl-restart` (localleader `r`, ex): orders the session to stop and
  starts a fresh session of the same backend and context in the same
  buffer once it has ended, noting `session restarted`; with the session
  already ended, at once.
- `repl-clear` (localleader `l`, ex): empties the transcript, keeping the
  region, the session and the history; refused mid-turn with
  `repl-clear: a turn is in flight`.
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
  in its context, posts `repl-started`, then loops on `next`, posting each
  batch as `repl-events` and waiting `batchPause` on the job clock after
  each, until the session's end or a refusal, which it finishes with as
  `repl-ended`.
- `repl-order`: hands the session an order and finishes with the reply, as
  `repl-ordered`: a refusal is noted `-- <command>: <refusal>`, and a
  refused input takes the turn back to idle.

Each change of a record writes the buffer's generated part again, whole,
from the record (`redraw`): one splice of the layout (`Repl/Render.lean`)
inside `Repl.Generated.keepingCursors`, with the marker as its trailer, so
each view keeps its place or follows the newest output as
`Repl/Generated.lean` says; then each landing of the buffer is stepped.

Closing a REPL buffer (`BuffersApi.Closing`) orders its session to stop,
cancels its session job and drops its record and its walk.

The rules settled for this phase, each a default the owner may revise, are
in docs/design/repl.md, "Settled rules (defaults, 2026-12-06)".
-/

namespace Repl

open Editor
open ReplApi
open ReplApi.Arguments

/-! ## Names -/

/-- The command that opens a REPL. -/
def replName : String :=
  "repl"

/-- The mode's `activate`. -/
def activateName : String :=
  "repl-activate"

/-- The command that sends the input region. -/
def sendName : String :=
  "repl-send"

/-- The command that interrupts the turn in flight. -/
def interruptName : String :=
  "repl-interrupt"

/-- The command that restarts the session. -/
def restartName : String :=
  "repl-restart"

/-- The command that empties the transcript. -/
def clearName : String :=
  "repl-clear"

/-- The command that walks the history back. -/
def previousInputName : String :=
  "repl-previous-input"

/-- The command that walks the history forward. -/
def nextInputName : String :=
  "repl-next-input"

/-- The command that moves to the next turn. -/
def nextTurnName : String :=
  "repl-next-turn"

/-- The command that moves to the previous turn. -/
def previousTurnName : String :=
  "repl-previous-turn"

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

/-- Makes a REPL buffer called `name`: read-only, with an editable tail from
0, which its first write moves to the marker's end, in the mode `repl`, and
in the workspace at `location`, if any. -/
def makeBuffer (name : String) (location : Option Location) : EditorM (Option BufferId) := do
  let .ok id ← createBuffer name "" | return none
  discard <| id.setReadOnly true
  discard <| id.setEditableFrom (some 0)
  if let some location := location then
    Workspace.setBufferWorkspace id location
  discard <| id.setMajorMode modeName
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
def stepLandings (record : Record) (layout : Render.Layout) : EditorM Record := do
  let id : BufferId := ⟨record.buffer⟩
  let .ok text ← id.text | return record
  let turns := record.transcript.turns
  let last := if layout.transcriptEnd == 0 then none else some (layout.transcriptEnd - 1)
  let mut kept := #[]
  for landing in record.landings do
    let view : ViewId := ⟨landing.view⟩
    let some (head, collapsed) ← collapsedHead view | continue
    let ended := (turns[landing.turn]?.any (·.ending.isSome)) || record.phase matches .ended _
    let shown ←
      match last with
      | some byte =>
        pure ((← Generated.lastShown view byte).getD false)
      | none =>
        pure true
    let mut step := landing.step head collapsed (layout.outputStart landing.turn) ended shown
    if let .place offset placed := step then
      Jumps.placeCursor view offset
      step :=
        if ended then placed.step offset true (layout.outputStart landing.turn) ended shown
        else .place offset placed
    match step with
    | .keep =>
      kept := kept.push landing
    | .place _ placed =>
      kept := kept.push placed
    | .toInput =>
      Jumps.placeCursor view (← text.byteLength)
    | .drop =>
      pure ()
  return { record with landings := kept }

/-- Writes the buffer of `record` again from it (the module docs): its
generated part whole, each view kept or following, then its landings
stepped; and keeps the record. -/
def redraw (record : Record) : EditorM Unit := do
  let id : BufferId := ⟨record.buffer⟩
  let layout := Render.layout record.transcript
  Generated.keepingCursors id
      (do
        let .ok text ← id.text | return
        discard <| id.spliceRichText 0 (← id.generatedEnd text) layout.rich)
      (trailer := Input.markerBytes)
  save (← stepLandings record layout)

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

/-- The session job's arguments: the REPL, the backend's name and the
context. -/
def sessionArguments (number : Nat) (backend : String) (context : Context) : List Argument :=
  [.nat number, .str backend] ++ context.toArguments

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

/-- `fields` with each of `changed` in place of the one of its name, or
after them. -/
def mergeFields (fields changed : Array Field) : Array Field :=
  changed.foldl
    (fun held field =>
      if held.any (·.name == field.name) then
        held.map fun old => if old.name == field.name then field else old
      else held.push field)
    fields

/-- `record` with `event` applied to its transcript, its phase, its turn and
its status. -/
def applyEvent (record : Record) (event : ReplApi.Event) : Record :=
  let record := { record with transcript := record.transcript.apply event }
  match event with
  | .turnStarted => { record with turn := .inFlight }
  | .turnEnded _ => { record with turn := .idle }
  | .status fields => { record with status := mergeFields record.status fields }
  | .ended how =>
    { record with
      phase := .ended (Ending.words how), turn := .idle }
  | _ => record

/-- Starts the session job of `record`, or notes why it could not start. -/
def startSession (record : Record) : EditorM Unit := do
  match
    ←
      startJob sessionJob (sessionArguments record.number record.backend record.context) (key :=
          some (sessionKey record.number)) with
  | .error refusal =>
    update record.number fun record =>
        { record with
          transcript := record.transcript.note s!"{replName}: {refusal.describe}"
          phase := .ended refusal.describe }
  | .ok () =>
    pure ()

/-- `repl-ended`: the REPL and how its session ended. A session that had not
said its end is noted as ended; a restart waiting for the end starts a
fresh session. -/
def endedCommand (number : Nat) (how : String) : EditorM Unit := do
  let some record ← record? number | return
  let record :=
    match record.phase with
    | .ended _ => record
    | _ =>
      { record with
        transcript := record.transcript.note s!"session ended: {how}", phase := .ended how }
  let record :=
    { record with
      turn := .idle, session := none, landings := #[] }
  if record.restarting then
    let fresh :=
      { record with
        restarting := false, phase := .starting,
        transcript := record.transcript.note "session restarted" }
    redraw fresh
    startSession fresh
  else
    redraw record

/-- The session job (the module docs). -/
def sessionWork (backends : Array Backend) (arguments : List Argument) : Work := fun _ => do
  let .nat number :: .str name :: rest := arguments
    | throw s!"{sessionJob}: its arguments are not a REPL, a backend and a context"
  let some context := Context.ofArguments? rest
    | throw s!"{sessionJob}: its arguments hold no context"
  let some backend := Backend.choose backends name
    | return endedCommand number s!"no backend named {name}"
  match ← backend.start { context } with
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
def orderedCommand (number : Nat) (sender : String) (order : Order) (reply : Except Refusal Unit) :
    EditorM Unit :=
  update number fun record =>
    match order, reply with
    | .input _, .ok () =>
      if record.turn == .pending then { record with turn := .inFlight } else record
    | .input _, .error refusal =>
      { record with
        turn := .idle, transcript := record.transcript.note s!"{sender}: {refusal.describe}" }
    | _, .error refusal =>
      { record with transcript := record.transcript.note s!"{sender}: {refusal.describe}" }
    | _, .ok () => record

/-- The order job: hands the session its order and finishes with the
reply. -/
def orderWork (backends : Array Backend) (arguments : List Argument) : Work := fun _ => do
  let .nat number :: .str name :: .nat session :: .str sender :: rest := arguments
    | throw s!"{orderJob}: its arguments are not a REPL, a backend, a session, a sender and an order"
  let some order := Order.ofArguments? rest | throw s!"{orderJob}: its arguments hold no order"
  let some backend := Backend.choose backends name
    | return orderedCommand number sender order (.error (.refused s!"no backend named {name}"))
  return orderedCommand number sender order (← backend.order session order)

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
  update number fun record =>
      match record.phase with
      | .starting =>
        { record with
          session := some started.session, phase := .open }
      | _ => record

/-- `repl-events`: the REPL and a batch of its session's events, applied. -/
def eventsCommand (call : Call) : EditorM Unit := do
  let .nat number :: rest := call.arguments | return
  let some batch := Batch.ofArguments? rest | return
  update number fun record => batch.events.foldl applyEvent record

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
    makeBuffer ((← editorState).freeName (bufferName backend.name context))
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

/-- `repl-send` (the module docs). -/
def sendCommand (call : Call) : EditorM Unit := do
  let some record ← ofCall? sendName call | return
  let id := call.target.window.buffer
  let some (_, region) ← regionOf id | message s!"{sendName}: no input"
  let some text := Input.inputOf? region | message s!"{sendName}: no input"
  match record.phase with
  | .starting =>
    message s!"{sendName}: the session is not started yet"
    return
  | .ended _ =>
    message s!"{sendName}: the session has ended"
    return
  | .open =>
    pure ()
  if record.turn != .idle then
    message s!"{sendName}: a turn is in flight"
    return
  let fromInput ← inInputArea call
  unless ← sendOrder sendName record (.input text) do
    return
  Workspace.setUnscoped History.historyStore
      (History.recorded ((← editorState).workspaces.getUnscoped History.historyStore) record.backend
        text)
  dropWalk record.number
  replaceRegion id ""
  let turn := record.transcript.turns.size
  let sent :=
    { record with
      transcript := record.transcript.send text, turn := .pending }
  redraw sent
  unless fromInput do
    return
  let some start := (Render.layout sent.transcript).turnRows[turn]? | return
  let view := call.target.window.id
  Jumps.placeCursor view start
  Generated.scrollToTop view start
  let some held ← record? record.number | return
  save
      { held with
        landings :=
          (held.landings.filter (·.view != view.index)).push
            { view := view.index, turn, placed := start } }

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
  else
    discard <| sendOrder interruptName record .interrupt

/-- `repl-restart` (the module docs). -/
def restartCommand (call : Call) : EditorM Unit := do
  let some record ← ofCall? restartName call | return
  match record.phase, record.session with
  | .ended _, _ =>
    let fresh :=
      { record with
        phase := .starting, turn := .idle, session := none, restarting := false, landings := #[]
        transcript := record.transcript.note "session restarted" }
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
  if record.turn != .idle then
    message s!"{clearName}: a turn is in flight"
    return
  redraw
      { record with
        transcript := record.transcript.clear, landings := #[] }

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
  match pick (Render.layout record.transcript).turnStarts head with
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
its session job cancelled, and its record and walk dropped. -/
def closing (id : BufferId) : EditorM Unit := do
  let some record ← ofBuffer? id | return
  if record.phase == .open then
    discard <| sendOrder replName record .stop
  cancelJob (sessionKey record.number)
  Workspace.setUnscoped store ((← records).filter (·.number != record.number))
  dropWalk record.number

/-- The REPL buffer's major mode (the module docs): `activate` sends the
region in the input area and goes to it elsewhere; the localleader's `s`,
`c`, `r` and `l` send, interrupt, restart and clear, `P` and `N` walk the
history, `t` and `T` move to the next and previous turn, and `i` goes to
the input region. It fills neither `nextItem` nor `previousItem`, so the
Vim scheme's `j` and `k` stay its line motions; under the Vim scheme its
`C-n` and `C-p` move between turns. -/
def mode : Editor.Mode :=
  { name := modeName
    roles := [(Role.activate, activateName)]
    locals :=
      [("s", sendName), ("c", interruptName), ("r", restartName), ("l", clearName),
        ("P", previousInputName), ("N", nextInputName), ("t", nextTurnName),
        ("T", previousTurnName), ("i", gotoInputName)]
    roleDescs := [(Role.activate, "send the input region, or go to it")]
    localDescs :=
      [("s", "send the input region"), ("c", "interrupt the turn"), ("r", "restart the session"),
        ("l", "clear the transcript"), ("P", "previous input"), ("N", "next input"),
        ("t", "next turn"), ("T", "previous turn"), ("i", "go to the input region")]
    tuned :=
      [{  scheme := EvilApi.schemeName
          keys := [("C-n", nextTurnName), ("C-p", previousTurnName)] }] }

end Repl
