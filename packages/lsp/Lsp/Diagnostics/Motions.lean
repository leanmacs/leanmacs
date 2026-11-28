import Editor.Api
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
- **Its target is one function** (`motionOf`, over `stepOf`): the
  buffer's report carried to the text's revision (`Shown.carriedNow`),
  each start landed where the cursor will rest on it by the rule the
  caller says it rests by (`From.rest`, asked of `Vocabulary.rested`, the
  rule evil rests a cursor by), and the cursor's offset and the count,
  decided by `Navigate`. It changes nothing.
- **What it hands back.** To a cursor, where the stop rests, with no
  wanted column; to an operator (`taken`), where the stop starts, so `d]d`
  takes up to the diagnostic's real start. Each with the wrap message when
  it went past an end (`said`, which the move or operate command says);
  with no stop it fails where it is and says so under its name
  (`Navigate.noneMessage`), so nothing moves and a waiting operator is
  cancelled.

Pinned by `LspTest.setupChecks` (the point and the keys),
`LspTest.navigateChecks` (where they go), `LspTest.motionsChecks` (the
target and `taken` run on a buffer under normal state's rule) and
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

/-- Where the motion over the errors alone with `errorsOnly`, forward with
`forward`, goes in `text` from `origin` (the module docs): none with no
stop. -/
def stepOf (errorsOnly forward : Bool) (text : TextId) (origin : Vocabulary.From) :
    EditorM (Option Navigate.Step) := do
  let items ←
    match Shown.reportOf (← editorState) origin.buffer with
    | some reported =>
      Shown.carriedNow text reported
    | none =>
      pure #[]
  let keep (item : Reported.Item) : Bool := !errorsOnly || item.severity == .error
  let stops ← Navigate.stops items keep fun start => Vocabulary.rested origin.rest text start
  let step := if forward then Navigate.next stops else Navigate.previous stops
  return Navigate.stepBy step origin.head origin.count

/-- The motion called `name` (the module docs): over the errors alone with
`errorsOnly`, forward with `forward`. -/
def motionOf (errorsOnly forward : Bool) (name : String) : Vocabulary.Motion :=
  let nothing := Navigate.noneMessage name errorsOnly
  let wrapped (step : Navigate.Step) : Option String :=
    if step.wrapped then some (Navigate.wrapMessage errorsOnly forward) else none
  { name
    reach := .exclusive
    jumps := true
    target := fun text origin => do
      match ← stepOf errorsOnly forward text origin with
      | none =>
        return { head := origin.head, failed := true, said := some nothing }
      | some step =>
        return { head := step.stop.rest, said := wrapped step }
    taken := fun _ text origin => do
      match ← stepOf errorsOnly forward text origin with
      | none =>
        return { head := origin.head, reach := .exclusive, failed := true, said := some nothing }
      | some step =>
        return { head := step.stop.start, reach := .exclusive, said := wrapped step } }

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
