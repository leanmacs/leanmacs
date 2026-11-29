import Editor.Api
import Editor.State
import Editor.Test.Driver
import Editor.Text
import Editor.UndoTree
import Editor.Vocabulary
import Lsp.Diagnostics.Motions
import LspTest.Check

/-!
# Model tests: `Lsp/Diagnostics/Motions.lean`

`motionsChecks`: `diagnostic-next`'s target and what an operator takes of
it, run on the editor's models over a buffer whose report is written in
the check, told normal state's resting rule (`Vocabulary.From.rest`,
`.offLineBreak`) as evil's move command tells it: a cursor goes to the cell
a diagnostic at the text's end or on a line break rests on, and an operator
takes up to the diagnostic's start. The test driver's root,
`LspTest/Model.lean`, runs them.
-/

namespace LspTest

open Editor
open Editor.Test
open Lsp
open Lsp.Diagnostics

/-- The initial state with its one buffer, `shown`, over a text holding
`contents`, shown in view 0. -/
def shownOver (contents : String) : TextM EditorState := do
  let state ← EditorState.initial ⟨640, 480⟩
  let text ← createText contents
  let scroll ← text.mark (.anchor { offset := 0, bias := .before })
  let selection ← text.mark (.selection { ranges := #[⟨0, 0⟩], shape := .inclusive })
  let history ← UndoTree.over text
  return { state with
      buffers := #[some { name := "shown", text, history }]
      windows := #[{ id := ⟨0⟩, buffer := ⟨0⟩, scroll, selection }] }

/-- Where `motion` leads a cursor at `head` and where it leads an operator,
under `rest`, in a buffer over `contents` holding a report of errors
starting at `starts`, each one byte long, run on the editor's models; none
when it did not run. -/
def ledIn (motion : Vocabulary.Motion) (contents : String) (starts : Array Nat) (head : Nat)
    (rest : Vocabulary.Rest := .offLineBreak) : Option (Nat × Nat) :=
  let program : EditorM (Option (Nat × Nat)) := do
    let some buffer := (← editorState).buffer? ⟨0⟩ | return none
    let text := buffer.text
    let items :=
      starts.map fun start =>
        ({ start, stop := start + 1, severity := .error, message := "m" } : Reported.Item)
    let report : Reported := { revision := ← text.revision, items }
    discard <| BufferId.setValue ⟨0⟩ Reported.localName report.encode
    let origin : Vocabulary.From := { head, view := ⟨0⟩, buffer := ⟨0⟩, rest }
    let to ← motion.target text origin
    let taken ← motion.taken false text origin
    return some (to.head, taken.head)
  (dispatchedFrom program (start := shownOver contents)).bind (·.1)

/-- The checks of the motions run on a buffer. -/
def motionsChecks : List Check :=
  let next := Motions.next
  [{  name :=
        "under normal state's rule, diagnostic-next to a diagnostic at the text's end leads a cursor to the last cell and an operator up to the end"
      run :=
        saw
          (ledIn next "ab\n" #[3] 0 == some (1, 3) && ledIn next "ab" #[2] 0 == some (1, 2) &&
            ledIn next "abc\n\n" #[5] 0 == some (4, 5))
          s!"{ledIn next "ab\n" #[3] 0} {ledIn next "ab" #[2] 0} {ledIn next "abc\n\n" #[5] 0}" },
    { name :=
        "under normal state's rule, diagnostic-next to a diagnostic on a line break leads a cursor to the cell before it and an operator up to the line break, and from that cell goes on to the next diagnostic"
      run :=
        saw
          (ledIn next "ab\ncd\n" #[2, 4] 0 == some (1, 2) &&
            ledIn next "ab\ncd\n" #[2, 4] 1 == some (4, 4))
          s!"{ledIn next "ab\ncd\n" #[2, 4] 0} {ledIn next "ab\ncd\n" #[2, 4] 1}" },
    { name :=
        "told a cursor that rests anywhere, diagnostic-next leads a cursor and an operator to the diagnostic's start"
      run :=
        saw (ledIn next "ab\ncd\n" #[2] 0 (rest := .anywhere) == some (2, 2))
          s!"{ledIn next "ab\ncd\n" #[2] 0 (rest := .anywhere)}" }]

end LspTest
