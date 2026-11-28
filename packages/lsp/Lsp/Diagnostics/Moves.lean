import Editor.Api
import Editor.Command.Call
import Editor.Jumps
import Lsp.Diagnostics.Navigate
import Lsp.Diagnostics.Shown

/-!
# `]d`, `[d`, `]e` and `[e`

The package `lsp`'s four commands that move the cursor to a diagnostic of
the focused buffer (`docs/design/language-servers.md`, "Getting to
diagnostics, as built"): `diagnostic-next` and `diagnostic-previous` over
every diagnostic, `diagnostic-next-error` and `diagnostic-previous-error`
over the errors alone. `lsp` binds them to `] d`, `[ d`, `] e` and `[ e` in
normal state. They are commands, not motions: no package can contribute a
motion from its setup yet (rdm task `motions-from-setup`), so they take no
count and no operator.

Each carries the store's items to the buffer's revision
(`Shown.carriedNow`), finds where to go (`Navigate`), and, when the
cursor would move, records a jump first (`Jumps.record`, Vim's
`setpcmark`), puts the cursor there and drops the window's wanted column,
as a motion that is not vertical does. A wrap says so in the echo area
(`Navigate.wrapMessage`); with nowhere to go the command says so under its
name and moves nothing.
-/

namespace Lsp.Diagnostics.Moves

open Editor

/-- The name of the command that moves to the next diagnostic. -/
def nextName : String :=
  "diagnostic-next"

/-- The name of the command that moves to the previous diagnostic. -/
def previousName : String :=
  "diagnostic-previous"

/-- The name of the command that moves to the next error. -/
def nextErrorName : String :=
  "diagnostic-next-error"

/-- The name of the command that moves to the previous error. -/
def previousErrorName : String :=
  "diagnostic-previous-error"

/-- Where the last cell of `text` starts: the last character before its
final line feed, or before its end with none; 0 for an empty text. -/
def lastCellOf (text : TextId) : EditorM Nat := do
  let length ← text.byteLength
  if length == 0 then
    return 0
  let stop := if (← text.slice (length - 1) length) == "\n" then length - 1 else length
  if stop == 0 then
    return 0
  text.motion .previousCell stop

/-- The move command registered under `name` (the module docs): over the
errors alone with `errorsOnly`, forward with `forward`. -/
def moveCommand (errorsOnly forward : Bool) (name : String) (call : Call) : EditorM Unit := do
  let target := call.target
  let view := target.window.id
  let text := target.buffer.text
  let items ←
    match Shown.reportOf (← editorState) target.window.buffer with
    | some reported =>
      Shown.carriedNow text reported
    | none =>
      pure #[]
  let some (cursor, _, _, _) ← Shown.cursorOf target
    | message (Navigate.noneMessage name errorsOnly)
  let shape := (← target.selection).shape
  let textEnd ← text.byteLength
  let lastCell ← lastCellOf text
  let keep (item : Reported.Item) : Bool := !errorsOnly || item.severity == .error
  let stops := Navigate.stops items keep (Navigate.landing shape textEnd lastCell)
  let step := if forward then Navigate.next stops cursor else Navigate.previous stops cursor
  let some step := step | message (Navigate.noneMessage name errorsOnly)
  if step.offset != cursor then
    Jumps.record view
    Jumps.placeCursor view step.offset
    discard <| view.setWanted none
  if step.wrapped then
    message (Navigate.wrapMessage errorsOnly forward)

end Lsp.Diagnostics.Moves
