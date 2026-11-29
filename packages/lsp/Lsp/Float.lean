import Editor.Api
import Editor.Command.Call
import Editor.Floating
import Editor.Mode
import Editor.Store

/-!
# A float of text beside the cursor

The transient float the package `lsp` opens beside the cursor
(`docs/design/language-servers.md`, "Diagnostics shown, as built"):
`diagnostic-show` puts every diagnostic at the cursor in it, and the hover
(`Lsp/Hover/Shown.lean`) opens it with a hover's text (`open`).

- **The buffer** is `*lsp-float*` (`bufferName`), read-only, its text and
  its spans the caller's.
- **The float** is opened beside the cursor's offset in the source window
  (`Floating.At.position`), transient and not focused, so the focus stays in
  the source window, of `share`: 60 percent across, and enough of the tiled
  area's height for its lines and one row more, clamped to 5..50 percent.
  It cannot scroll while unfocused, so it is sized for its lines; a long
  line wraps and may cut its last rows.
- **What was opened** is kept in the unscoped store `lsp-float`, version 1
  (`store`, `Opened`): the float's view and buffer, the source window's
  view and buffer, the cursor's offset and the buffer's revision. The
  source buffer gets the minor mode `lsp-float` (`floatMode`), whose role
  `quit` closes the float (`q` in the Vim scheme).
- **What closes it** (`stale`): the source window's cursor moving, its
  buffer's text changing, the window showing another buffer, or the float's
  view being gone, as the core closes a transient float whose focus or
  anchor left it. The package's value before the scene closes it then, in
  the scene of that step; `q` (the role) and `<Escape>` in normal state run
  `lsp-float-close`.
- **Closing** (`close`) closes the view, removes the buffer, removes the
  minor mode and drops what was kept.

Pinned by `LspTest.floatChecks` (the pure rules), the stepped checks of
`LspTest/Linked/Lsp/Diagnostics.lean` and the hover's,
`LspTest.Linked.hoverShownChecks`.
-/

namespace Lsp.Float

open Editor

/-- The float's buffer's name. -/
def bufferName : String :=
  "*lsp-float*"

/-- The minor mode a source buffer has while its float is open. -/
def modeName : String :=
  "lsp-float"

/-- The command that closes the float. -/
def closeName : String :=
  "lsp-float-close"

/-- What a float was opened from, as kept. -/
structure Opened where
  /-- The float's view. -/
  float : Nat
  /-- The float's buffer. -/
  buffer : Nat
  /-- The window it was opened from. -/
  sourceView : Nat
  /-- The buffer that window showed. -/
  sourceBuffer : Nat
  /-- The cursor's offset there. -/
  offset : Nat
  /-- The revision of that buffer's text. -/
  revision : Nat
  deriving DecidableEq, Repr, Inhabited

/-- What a source window shows now: its buffer, its cursor's offset and the
revision of its buffer's text. -/
structure Source where
  /-- The buffer it shows. -/
  buffer : Nat
  /-- The cursor's offset. -/
  offset : Nat
  /-- The revision of the buffer's text. -/
  revision : Nat
  deriving DecidableEq, Repr

/-- Whether the float `opened` is to close (the module docs, "What closes
it"): its view is gone, or the source window is gone or shows `source`,
another buffer, cursor or revision than it was opened on. -/
def stale (opened : Opened) (floatOpen : Bool) (source : Option Source) : Bool :=
  !floatOpen ||
    source !=
      some { buffer := opened.sourceBuffer, offset := opened.offset, revision := opened.revision }

/-- The share of a float of `lines` lines whose rows are `rowHeight` tall,
in a tiled area `areaHeight` tall: 60 percent across, and enough percent
down for its lines and one row more, clamped to 5..50. -/
def share (lines rowHeight areaHeight : Nat) : Floating.Share :=
  let wanted := (lines + 1) * rowHeight * 100
  let area := max 1 areaHeight
  let percent := (wanted + area - 1) / area
  { width := 60, height := min 50 (max Floating.Share.least percent) }

/-- What was opened, as a tree. -/
def Opened.encode (opened : Opened) : Value :=
  .list
    [.nat opened.float, .nat opened.buffer, .nat opened.sourceView, .nat opened.sourceBuffer,
      .nat opened.offset, .nat opened.revision]

/-- What a tree says was opened (`Opened.encode`), if it says it. -/
def Opened.decode : Value → Option Opened
  |
  .list [.nat float, .nat buffer, .nat sourceView, .nat sourceBuffer, .nat offset, .nat revision] =>
    some { float, buffer, sourceView, sourceBuffer, offset, revision }
  | _ => none

/-- What is kept of the float open, if one is, in the unscoped store. -/
def store : Editor.Store (Option Opened) :=
  { name := "lsp-float", version := 1, initial := none
    encode := fun opened => (opened.map Opened.encode).getD .null
    decode := fun tree =>
      match tree with
      | .null => some none
      | tree => (Opened.decode tree).map some }

/-- The minor mode of a buffer whose float is open: `quit` closes it. -/
def floatMode : Editor.Mode :=
  { name := modeName, roles := [(Role.quit, closeName)]
    roleDescs := [(Role.quit, "close the float")] }

/-- What the float open, if one is, was opened from. -/
def opened : EditorM (Option Opened) := do
  return (← editorState).workspaces.getUnscoped store

/-- What the window of `view` shows now, if it is a window (`Source`). -/
def sourceOf (view : ViewId) : EditorM (Option Source) := do
  let some target := (← editorState).target? view | return none
  try
    let selection ← target.selection
    let some range := selection.ranges[selection.primary]? | return none
    return some
        { buffer := target.window.buffer.index, offset := range.head
          revision := ← target.buffer.text.revision }
  catch _ =>
    return none

/-- Closes the float open, if one is (the module docs, "Closing"): its view
closed, its buffer removed, the source buffer's minor mode removed, and
what was kept dropped. -/
def close : EditorM Unit := do
  let some was ← opened | return
  let state ← editorState
  if (state.window? ⟨was.float⟩).isSome then
    discard <| ViewId.close ⟨was.float⟩
  if ((← editorState).buffer? ⟨was.buffer⟩).isSome then
    discard <| BufferId.remove ⟨was.buffer⟩
  if ((← editorState).buffer? ⟨was.sourceBuffer⟩).isSome then
    discard <| BufferId.removeMinorMode ⟨was.sourceBuffer⟩ modeName
  Workspace.setUnscoped store none

/-- Opens a float beside `offset` in `source`'s window holding `text`, with
`spans` its own spans (the module docs): one open already is closed first.
Says why in the echo area when the float is refused. -/
def «open» (source : Target) (offset : Nat) (text : String) (spans : Array Decoration) :
    EditorM Unit := do
  close
  let state ← editorState
  let .ok buffer ← createBuffer (state.freeName bufferName) text | return
  discard <| buffer.setSpans spans
  discard <| buffer.setReadOnly true
  let lines := (text.splitOn "\n").length
  let share := Float.share lines state.heights.text state.tiled.height
  match
    ← buffer.float (.position source.window.id offset) share (pinned := false) (focus := false) with
  | .error refusal =>
    discard <| buffer.remove
    message s!"{bufferName}: {refusal.describe}"
  | .ok view =>
    discard <| source.window.buffer.addMinorMode modeName
    Workspace.setUnscoped store
        (some
          { float := view.index, buffer := buffer.index, sourceView := source.window.id.index
            sourceBuffer := source.window.buffer.index, offset
            revision := ← source.buffer.text.revision })

/-- `lsp-float-close`: closes the float open, if one is. -/
def closeCommand (_ : Call) : EditorM Unit :=
  close

end Lsp.Float
