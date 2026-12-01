import Editor.Api
import Editor.BeforeScene
import Editor.Command.Call
import Lsp.Diagnostics
import Lsp.Diagnostics.Echo
import Lsp.Diagnostics.Show
import Lsp.Float
import Lsp.Reported

/-!
# Diagnostics shown, on the editor

The editor side of how the package `lsp` shows a document's diagnostics
(`docs/design/language-servers.md`, "Diagnostics shown, as built"), over
the pure rules of `Lsp/Diagnostics.lean` and the modules under it:

- **The layer** (`layerFor`): a report's items placed against the snapshot
  of the version it was reported against, each at the row of its start and
  that row's end, and drawn as the buffer's layer of `owner`
  (`Diagnostics.layerOf`). The session sets it with the report, in the same
  command (`Lsp.Session.reportDiagnostics`), so the next scene draws it.
- **The items now** (`carriedNow`): the store's items carried to the
  buffer's revision through the edit log (`Diagnostics.carried`), none
  when the log refuses, as the layer draws none then.
- **The value before the scene** (`settle`, `Editor.BeforeScene`, named
  `lsp`): it returns at once when the focused buffer has no report, no
  float is open and the echo keeps nothing; otherwise it closes a stale
  float (`Float.stale`) and then sets the echo area (`Echo.decide`), so
  both are in the scene of the step that moved the cursor.
- **`diagnostic-show`** (`showCommand`): every diagnostic at the cursor in a
  float beside it (`Show.atCursorAll`, `Show.floatText`, `Float.open`), or
  `diagnostic-show: no diagnostic here`.
-/

namespace Lsp.Diagnostics.Shown

open Editor

/-- The name of the command that floats the diagnostics at the cursor. -/
def showName : String :=
  "diagnostic-show"

/-- The name of the package's value before the scene. -/
def valueName : String :=
  "lsp"

/-- `items`, offsets of `snapshot`, each placed at the row of its start and
that row's end (`Placed`). -/
def placedOn (snapshot : SnapshotId) (items : Array Reported.Item) : TextM (Array Placed) := do
  let rows ← snapshot.rowCount
  let length ← snapshot.byteLength
  items.mapM fun item => do
      let row := (← snapshot.pointOf item.start).row
      let rowStop ←
        if row + 1 < rows then
          snapshot.offsetOf ⟨row + 1, 0⟩
        else
          pure length
      return { item, row, rowStop }

/-- The layer of `reported`, whose offsets are of `snapshot` (the module
docs, "The layer"). -/
def layerFor (snapshot : SnapshotId) (reported : Reported) : TextM Buffer.Layer := do
  return layerOf reported.revision (← placedOn snapshot reported.items)

/-- The report the buffer `id` holds, if it holds one. -/
def reportOf (state : EditorState) (id : BufferId) : Option Reported :=
  (state.value? id Reported.localName).bind Reported.decode

/-- `reported`'s items, a report of `text`, carried to the text's revision
now (the module docs, "The items now"). -/
def carriedNow (text : TextId) (reported : Reported) : EditorM (Array Reported.Item) := do
  let revision ← text.revision
  if reported.revision == revision then
    return reported.items
  try
    let patch ← text.changesSince reported.revision
    if patch.revision != revision then
      return #[]
    return (carried patch reported).items
  catch _ =>
    return #[]

/-- The cursor of `target`'s window, the row it is on, from its start up
to the next row's (none on the last row, which runs to the end of the text,
`Echo.onRow`), and the revision of its text: none when the selection
marker does not answer. -/
def cursorOf (target : Target) : EditorM (Option (Nat × Nat × Option Nat × Nat)) := do
  try
    let selection ← target.selection
    let some range := selection.ranges[selection.primary]? | return none
    let text := target.buffer.text
    let row := (← text.pointOf range.head).row
    let start ← text.offsetOf ⟨row, 0⟩
    let stop ←
      if row + 1 < (← text.rowCount) then
        some <$> text.offsetOf ⟨row + 1, 0⟩
      else
        pure none
    return some (range.head, start, stop, ← text.revision)
  catch _ =>
    return none

/-- The float kept, closed when it is stale (`Float.stale`). -/
def closeStale : EditorM Unit := do
  let some opened ← Float.opened | return
  let floatOpen := ((← editorState).window? ⟨opened.float⟩).isSome
  if Float.stale opened floatOpen (← Float.sourceOf ⟨opened.sourceView⟩) then
    Float.close

/-- The echo area set for the focused window's cursor (`Echo.decide`), and
what the echo keeps written when it changed. -/
def echoed : EditorM Unit := do
  let state ← editorState
  let was := state.workspaces.getUnscoped Echo.store
  let (cursor, wanted) ←
    match state.focusedTarget? with
    | none =>
      pure (none, none)
    | some target =>
      do
        match ← cursorOf target with
        | none =>
          pure (none, none)
        | some (offset, rowStart, rowStop, revision) =>
          let cursor : Echo.Cursor :=
            { view := target.window.id.index, buffer := target.window.buffer.index, offset
              revision }
          let wanted ←
            match reportOf state target.window.buffer with
            | none =>
              pure none
            | some reported =>
              do
                let items ← carriedNow target.buffer.text reported
                pure ((Echo.atCursor items offset rowStart rowStop).map Echo.text)
          pure (some cursor, wanted)
  let (said, now) := Echo.decide state.echo was cursor wanted state.prompt.isSome
  if let some text := said then
    message text
  if now != was then
    Workspace.setUnscoped Echo.store now

/-- The package's value before the scene (the module docs). -/
def settle : EditorM Unit := do
  let state ← editorState
  let reported :=
    (state.focusedTarget?.bind fun target => reportOf state target.window.buffer).isSome
  if
      !reported && (state.workspaces.getUnscoped Float.store).isNone &&
        state.workspaces.getUnscoped Echo.store == {} then
    return
  closeStale
  echoed

/-- `diagnostic-show` (the module docs). -/
def showCommand (call : Call) : EditorM Unit := do
  let target := call.target
  let some (offset, rowStart, rowStop, _) ←
    cursorOf target | message s!"{showName}: no diagnostic here"
  let items ←
    match reportOf (← editorState) target.window.buffer with
    | some reported =>
      carriedNow target.buffer.text reported
    | none =>
      pure #[]
  let shown := Show.atCursorAll items offset rowStart rowStop
  if shown.isEmpty then
    message s!"{showName}: no diagnostic here"
    return
  let (text, spans) := Show.floatText shown
  Float.open target offset text spans

/-- The value before the scene the package registers. -/
def beforeScene : BeforeScene :=
  { name := valueName, settle }

end Lsp.Diagnostics.Shown
