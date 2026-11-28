import Editor.Api
import Editor.Text
import Editor.Vocabulary
import Lsp.Diagnostics.Navigate
import Lsp.Diagnostics.Shown

/-!
# `]d`, `[d`, `]e` and `[e`

The package `lsp`'s four motions to a diagnostic of a buffer
(`docs/design/language-servers.md`, "Getting to diagnostics, as built"),
which its `setup` contributes at the vocabulary's point and binds to
`] d`, `[ d`, `] e` and `[ e` with `bindMotion` (`Editor/Vocabulary.lean`,
"A motion may be contributed"): `diagnostic-next` and
`diagnostic-previous` over every diagnostic, `diagnostic-next-error` and
`diagnostic-previous-error` over the errors alone. The scheme composes
them: under the Vim scheme each takes a count (`3]d`), an operator
(`d]d`) and the visual states, and evil's move and operate commands run
them.

- **Each is exclusive and a jump** (`reach`, `jumps`): in Vim a mapping
  that moves the cursor in operator-pending mode is a charwise exclusive
  motion, and Neovim's `]d` is in the jump list. Whoever makes the motion
  records the jump, so it records nothing itself.
- **Its target is one function** (`motionOf`): the buffer's report carried
  to the text's revision (`Shown.carriedNow`), the window's selection
  shape, the text's end and its last cell (`lastCellOf`), and the
  cursor's offset and the count, decided by `Navigate`. It changes
  nothing.
- **What it hands back.** The stop's offset, with no wanted column, and
  the wrap message when it went past an end (`To.said`, which the move
  command says); with no stop it fails where it is and says so under its
  name (`Navigate.noneMessage`), so nothing moves and a waiting operator
  is cancelled.

Pinned by `LspTest.setupChecks` (the point and the keys),
`LspTest.navigateChecks` (where they go) and
`LspTest.Linked.diagnosticsNavigationChecks` (run from the store on the
stepped host).
-/

namespace Lsp.Diagnostics.Motions

open Editor

/-- The name of the motion to the next diagnostic. -/
def nextName : String :=
  "diagnostic-next"

/-- The name of the motion to the previous diagnostic. -/
def previousName : String :=
  "diagnostic-previous"

/-- The name of the motion to the next error. -/
def nextErrorName : String :=
  "diagnostic-next-error"

/-- The name of the motion to the previous error. -/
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

/-- The motion called `name` (the module docs): over the errors alone with
`errorsOnly`, forward with `forward`. -/
def motionOf (errorsOnly forward : Bool) (name : String) : Vocabulary.Motion :=
  { name
    reach := .exclusive
    jumps := true
    target := fun text origin => do
      let items ←
        match Shown.reportOf (← editorState) origin.buffer with
        | some reported =>
          Shown.carriedNow text reported
        | none =>
          pure #[]
      let shape :=
        match ← origin.view.selection with
        | .ok selection => selection.shape
        | .error _ => .exclusive
      let land := Navigate.landing shape (← text.byteLength) (← lastCellOf text)
      let keep (item : Reported.Item) : Bool := !errorsOnly || item.severity == .error
      let stops := Navigate.stops items keep land
      let step := if forward then Navigate.next stops else Navigate.previous stops
      match Navigate.stepBy step origin.head origin.count with
      | none =>
        return { head := origin.head, failed := true,
                 said := some (Navigate.noneMessage name errorsOnly) }
      | some step =>
        return {
            head := step.offset
            said :=
              if step.wrapped then some (Navigate.wrapMessage errorsOnly forward) else none } }

/-- The motion to the next diagnostic, `] d`. -/
def next : Vocabulary.Motion :=
  motionOf false true nextName

/-- The motion to the previous diagnostic, `[ d`. -/
def previous : Vocabulary.Motion :=
  motionOf false false previousName

/-- The motion to the next error, `] e`. -/
def nextError : Vocabulary.Motion :=
  motionOf true true nextErrorName

/-- The motion to the previous error, `[ e`. -/
def previousError : Vocabulary.Motion :=
  motionOf true false previousErrorName

end Lsp.Diagnostics.Motions
