import Editor.Api
import Editor.Command.Call
import Editor.Jumps
import Editor.Mode
import FilesApi
import Lsp.Diagnostics.Listing
import Lsp.Diagnostics.Shown

/-!
# The `*diagnostics*` buffer

The editor side of the package `lsp`'s list of diagnostics
(`docs/design/language-servers.md`, "Getting to diagnostics, as built"),
over the pure rules of `Lsp/Diagnostics/Listing.lean`.

- **`diagnostics-list`** (`listCommand`, the ex name `diagnostics`): lists
  the diagnostics of the asking buffer's workspace (`workspaceOf?`), or of
  every buffer with a report when it has none; asked from the list itself,
  it keeps the list's scope. It writes the one read-only buffer
  `*diagnostics*`, made with the major mode `diagnostics-list` before it is
  first shown or the kept one reused, keeps what it listed in the unscoped
  store `lsp-diagnostics-list` (`Listing.store`), found by its number, never
  its name, and shows it where the display rules say for the opener
  `diagnostics-list`, else docked at the bottom edge, focused, as Vim's
  `:copen`, so RET works at once.
- **Regeneration** (`regenerate`): with a list kept whose buffer is there,
  its scope rendered again and its text, spans and entries rewritten, each
  view keeping its cursor's row, clamped to the last; nothing shown and no
  focus moved. A text equal to the buffer's is not rewritten. The session
  calls it after each report (`Lsp.Session.reportDiagnostics`), in the
  command and the scene of the publish, and after the reconciler's closes
  when a buffer left its session.
- **`diagnostics-visit`** (`visitCommand`, the mode's `activate`): on an
  entry's row of the kept list, visits its file at its line and column
  through `files-api` (`FilesApi.Files.visit`), recording a jump and
  focusing the visiting view (`visitingView`): the asking view unless it
  shows the list, then the first other window that is not the minibuffer's,
  else a split. On a header, a blank row or the empty list it says
  `diagnostics-visit: no diagnostic on this line`; in another buffer, that
  it is not the diagnostics buffer.
- **The mode** (`listMode`): `activate` is `diagnostics-visit` and `refresh`
  is `diagnostics-list`.
-/

namespace Lsp.Diagnostics.Listed

open Editor
open Lsp.Diagnostics.Listing

/-- The name of the command that lists the diagnostics. -/
def listName : String :=
  "diagnostics-list"

/-- The list's ex name. -/
def exName : String :=
  "diagnostics"

/-- The name of the command that visits the entry on the cursor's row. -/
def visitName : String :=
  "diagnostics-visit"

/-- The list's major mode's name. -/
def modeName : String :=
  "diagnostics-list"

/-- The list's buffer's name. -/
def bufferName : String :=
  "*diagnostics*"

/-- The list's major mode (the module docs, "The mode"). -/
def listMode : Mode :=
  { name := modeName, roles := [(Role.activate, visitName), (Role.refresh, listName)]
    roleDescs := [(Role.activate, "visit the diagnostic"), (Role.refresh, "list again")] }

/-- What is kept of the list, if one was made. -/
def kept : EditorM (Option Kept) := do
  return (← editorState).workspaces.getUnscoped store

/-- The kept list's buffer, while its number still names a buffer. -/
def keptBuffer (state : EditorState) (kept : Kept) : Option BufferId :=
  if (state.buffer? ⟨kept.buffer⟩).isSome then some ⟨kept.buffer⟩ else none

/-- The views showing the buffer `id`. -/
def viewsOf (state : EditorState) (id : BufferId) : Array ViewId :=
  (state.windows.filter (·.buffer == id)).map (·.id)

/-- The workspace's location of the buffer `id`, if it has a workspace. -/
def workspaceLocation (state : EditorState) (id : BufferId) : Option Location :=
  (state.workspaceOf? id).map (·.1.location)

/-- The diagnostics of the buffer `id`, which holds `reported`, as they are
listed: each carried to its text's revision now, at its line and its
column in characters. -/
def entriesOf (text : TextId) (reported : Reported) : EditorM (Array Entry) := do
  let items ← Shown.carriedNow text reported
  items.mapM fun item => do
      let row := (← text.pointOf item.start).row
      let rowStart ← text.offsetOf ⟨row, 0⟩
      let before ← text.slice rowStart item.start
      return {
          line := row + 1, column := columnOf before before.utf8ByteSize
          severity := item.severity, message := item.message }

/-- What the list of `scope` holds now (the module docs). -/
def renderNow (scope : Option Location) : EditorM Rendered := do
  let state ← editorState
  let mut files : Array File := #[]
  for index in [0:state.buffers.size] do
    let id : BufferId := ⟨index⟩
    let some buffer := state.buffer? id | continue
    let some reported := Shown.reportOf state id | continue
    unless inScope scope (workspaceLocation state id) do
      continue
    let path := (buffer.file.map (·.path.toString)).getD buffer.name
    files := files.push { path, entries := ← entriesOf buffer.text reported }
  return render ((scope.bind Location.root?).map (·.toString)) files

/-- Writes `rendered` into the list's buffer `id` (the module docs,
"Regeneration"): its text, when it is not the buffer's, each view keeping
its cursor's row, clamped to the last; and its spans. -/
def rewrite (id : BufferId) (rendered : Rendered) : EditorM Unit := do
  let .ok text ← id.text | return
  let length ← text.byteLength
  if (← text.slice 0 length) != rendered.text then
    let state ← editorState
    let mut rows : Array (ViewId × Nat) := #[]
    for view in viewsOf state id do
      if let .ok selection ← view.selection then
        let head := (selection.ranges[selection.primary]?.map (·.head)).getD 0
        rows := rows.push (view, (← text.pointOf head).row)
    id.writing do
        text.replaceRange 0 length rendered.text
    let last := (← text.rowCount) - 1
    for (view, row) in rows do
      Jumps.placeCursor view (← text.offsetOf ⟨min row last, 0⟩)
  discard <| id.setSpans rendered.spans

/-- Renders the kept list again, if one is kept and its buffer is there
(the module docs, "Regeneration"). -/
def regenerate : EditorM Unit := do
  let some was ← kept | return
  let some id := keptBuffer (← editorState) was | return
  let rendered ← renderNow was.scope
  rewrite id rendered
  if rendered.located != was.located then
    Workspace.setUnscoped store (some { was with located := rendered.located })

/-- `diagnostics-list` (the module docs). -/
def listCommand (call : Call) : EditorM Unit := do
  let state ← editorState
  let asking := call.target.window.buffer
  let was ← kept
  let reused := was.bind (keptBuffer state)
  let scope :=
    match was with
    | some was =>
      if reused == some asking then was.scope else workspaceLocation state asking
    | none => workspaceLocation state asking
  let rendered ← renderNow scope
  let id ←
    match reused with
    | some id =>
      pure id
    | none =>
      let .ok id ← createBuffer (state.freeName bufferName) "" | return
      discard <| id.setReadOnly true
      discard <| id.setMajorMode modeName
      pure id
  rewrite id rendered
  Workspace.setUnscoped store (some { buffer := id.index, scope, located := rendered.located })
  discard <| id.display call.target.window.id listName (focus := true) (fallback := .edge .bottom)

/-- The view an entry is visited in, asked from `asking` (the module docs,
"`diagnostics-visit`"), the compile mode's rule: the asking view, unless it
shows the list `list`; then the first other window that is not the
minibuffer's, or, with none, a new view split from the asking one, or,
when the split is refused, the asking view. -/
def visitingView (asking : ViewId) (list : BufferId) : EditorM ViewId := do
  let state ← editorState
  let shows (view : ViewId) : Bool := (state.window? view).map (·.buffer) == some list
  if !shows asking then
    return asking
  let minibuffer := state.minibufferView?
  match state.windows.find? fun window => !shows window.id && some window.id != minibuffer with
  | some window =>
    return window.id
  | none =>
    match ← asking.split with
    | .ok below =>
      return below
    | .error _ =>
      return asking

/-- `diagnostics-visit` (the module docs). -/
def visitCommand (call : Call) : EditorM Unit := do
  let state ← editorState
  let buffer := call.target.window.buffer
  let listed := (← kept).bind fun was => (keptBuffer state was).map (was, ·)
  let some (was, id) := listed.filter (·.2 == buffer)
    | message s!"{visitName}: {call.target.buffer.name} is not the diagnostics buffer"
  let selection ← call.target.selection
  let head := (selection.ranges[selection.primary]?.map (·.head)).getD 0
  let row := (← call.target.buffer.text.pointOf head).row
  let some located := locatedAt was.located row
    | message s!"{visitName}: no diagnostic on this line"
  let some files ← FilesApi.files? | message (FilesApi.noImplementation visitName)
  let visiting ← visitingView call.target.window.id id
  files.visit visiting located.path { row := located.line - 1, column := located.column - 1 } true
    true

end Lsp.Diagnostics.Listed
