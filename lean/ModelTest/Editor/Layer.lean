import Editor.Api
import Editor.Command
import Editor.Command.Call
import Editor.Event
import Editor.Layer
import Editor.Loop
import Editor.Loop.Driver
import Editor.Scene
import Editor.State
import Editor.Test.Driver
import Editor.Test.Keys
import Editor.Test.Models
import Editor.Text
import Editor.Text.Model
import ModelTest.Check

/-!
# Model tests: `Editor/Layer.lean`

The model tests of `Editor/Layer.lean` and of the loop's drawing of a
buffer's layers (`Editor/Loop.lean`, "Decorations"): `layerChecks`. The
root module `ModelTest` runs them; its module doc says what each shows.
-/

namespace ModelTest

open Editor
open Editor.Test

/-- An edit of a patch: the bytes `start` up to `stop` before replaced by
`count` bytes. The points are not looked at by the carry. -/
def layerEdit (start stop count : Nat) : Edit :=
  { old := { start, stop, startPoint := ⟨0, 0⟩, stopPoint := ⟨0, 0⟩ }
    new := { start, stop := start + count, startPoint := ⟨0, 0⟩, stopPoint := ⟨0, 0⟩ } }

/-- A patch of the one edit `edit`, from revision 0 to 1. -/
def layerPatch (edit : Edit) : Patch :=
  { since := 0, revision := 1, edits := #[edit] }

/-- A span over `start` up to `stop` in the face `face`. -/
def layerSpan (start stop : Nat) (face : String := "low") : Decoration :=
  { start, stop, face := ⟨face⟩ }

/-- A mark over `start` up to `stop` saying `text`, in the face `face`. -/
def layerMark (start stop : Nat) (text : String := "~") (face : String := "diff.changed") :
    GutterMark :=
  { start, stop, text, face := ⟨face⟩ }

/-- A diagnostic's mark over `start` up to `stop`: `E`. -/
def errorMark (start stop : Nat) : GutterMark :=
  layerMark start stop "E" "diagnostic-mark.error"

/-- The layers the driver's `set-layers` sets: `low`, at priority 0, a span
over the first byte and a `~` over rows 0 and 1, and `high`, at priority
10, a span over the first byte and an `E` over it. -/
def drawnLayers (revision : Nat) : Array Buffer.Layer :=
  #[{ owner := "low", revision, spans := #[layerSpan 0 1], marks := #[layerMark 0 4] },
    { owner := "high", revision, spans := #[layerSpan 0 1 "high"], marks := #[errorMark 0 1]
      priority := 10 }]

/-- The bindings of the layer checks: `C-g l`, which gives the window's
buffer a span of its own over its first byte, the layers `drawnLayers`
(`high` set first, so list order is not priority) and `a` as the last
search, with the search highlight chosen on; `C-g n`, which gives it one layer with nothing in it; `C-g c`,
which takes both layers away; and `C-g e`, which puts `z\n` at its start. -/
def layerCommands : List (String × Dispatched) :=
  [("set-layers", fun call => do
      let id := call.target.window.buffer
      let revision ← call.target.buffer.text.revision
      discard <| id.setSpans #[layerSpan 0 1 "own"]
      for layer in (drawnLayers revision).reverse do
        discard <| id.setLayer layer.owner (some layer)
      EditorState.ask (.setLastSearch { pattern := "a", forward := true })
      EditorState.ask (.chooseSearchHighlight true)
      return none),
    ("empty-layer", fun call => do
      let revision ← call.target.buffer.text.revision
      discard <| call.target.window.buffer.setLayer "empty" (some { owner := "empty", revision })
      return none),
    ("clear-layers", fun call => do
      let id := call.target.window.buffer
      for owner in ["low", "high", "empty"] do
        discard <| id.setLayer owner none
      return none),
    ("edit-top", fun call => do
      call.target.buffer.text.insert 0 "z\n"
      return none)]

/-- A driver whose view 0 shows `a\nb\n`, with `layerCommands` on `C-g l`,
`C-g n`, `C-g c` and `C-g e`; `none` if making the state was refused. -/
def layerDriver : Option TestDriver :=
  let keys :=
    dispatchKeys
      [("C-g l", invoke "set-layers"), ("C-g n", invoke "empty-layer"),
        ("C-g c", invoke "clear-layers"), ("C-g e", invoke "edit-top")]
      layerCommands
  (Loop.Driver.over keys (fun _ => none) (EditorState.initial ⟨640, 480⟩) editorModel).toOption.map
    fun driver => (fedTo driver [.preedit "", .commit "a\nb\n"]).1

/-- The checks of a buffer's layers (`Editor/Layer.lean`): their carry, one
mark a row by priority, and how the loop draws them. -/
def layerChecks : List Check :=
  let carried (edit : Edit) (start stop : Nat) := Layer.carryRange (layerPatch edit) start stop
  [{  name :=
        "a layer's span keeps its text across an insertion above it, grows by one inside it, shrinks by a deletion inside it, and is dropped by one that removes it"
      run :=
        pure <|
          carried (layerEdit 0 0 2) 2 4 == some (4, 6) &&
            carried (layerEdit 3 3 1) 2 4 == some (2, 5) &&
            carried (layerEdit 2 3 0) 2 4 == some (2, 3) &&
            carried (layerEdit 1 5 0) 2 4 == none &&
            Layer.carrySpan (layerPatch (layerEdit 0 0 2)) (layerSpan 2 4) ==
              some (layerSpan 4 6) },
    { name :=
        "an empty range of a layer maps after an insertion at it, and a start maps after one at it and a stop before one at it"
      run :=
        pure <|
          carried (layerEdit 4 4 1) 4 4 == some (5, 5) &&
            carried (layerEdit 2 2 1) 2 4 == some (3, 5) &&
            carried (layerEdit 4 4 1) 2 4 == some (2, 4) },
    { name :=
        "of two owners' marks on one row, the higher priority's is kept, and list order breaks a tie"
      run :=
        pure <|
          -- Rows start at 0, 2, 4 and 6; the range stops at 8.
          let rows := #[0, 2, 4, 6]
          Layer.resolve rows #[errorMark 2 3, layerMark 2 4] == #[errorMark 2 3] &&
            Layer.resolve rows #[layerMark 2 3 "W", errorMark 2 3] == #[layerMark 2 3 "W"] },
    { name :=
        "a version-control mark over rows 1 to 4 with a diagnostic's mark on row 2 is cut into marks on row 1 and rows 3 to 4"
      run :=
        pure <|
          let rows := #[0, 2, 4, 6, 8, 10]
          Layer.resolve rows #[errorMark 4 5, layerMark 2 10] ==
            #[errorMark 4 5, layerMark 2 4, layerMark 6 10] },
    { name := "an empty mark on a taken row is dropped, and one on a free row is kept and takes it"
      run :=
        pure <|
          let rows := #[0, 2, 4]
          Layer.resolve rows
              #[errorMark 2 3, layerMark 3 3 "-", layerMark 4 4 "-", layerMark 4 6] ==
            #[errorMark 2 3, layerMark 4 4 "-"] },
    { name :=
        "a layer of a text whose log is forgotten past its revision draws no span and no mark, and one at the snapshot's revision is drawn as it is"
      run :=
        pure <|
          let program :
            TextM (Array Decoration × Array GutterMark × Array Decoration × Array GutterMark) := do
            let text ← createText "a\nb\n"
            let layers := drawnLayers 0
            let at0 ← text.snapshot
            let spans ← Layer.spansOf text layers at0
            let marks ← Layer.marksOf text layers at0 0 4
            text.insert 0 "z\n"
            text.insert 0 "y\n"
            text.forget 2
            let at2 ← text.snapshot
            return (spans, marks, ← Layer.spansOf text layers at2,
                ← Layer.marksOf text layers at2 0 8)
          (program.runModel {}).1.toOption ==
            some
              (#[layerSpan 0 1, layerSpan 0 1 "high"], #[errorMark 0 1, layerMark 2 4], #[], #[]) },
    { name :=
        "the loop draws a layer's spans after the buffer's own and before a search's matches, the lower priority's first, one mark a row, and carries both through an edit"
      run :=
        pure <|
          match layerDriver with
          | none => false
          | some driver =>
            let (set, _) := fedTo driver (presses "C-g l")
            let (edited, _) := fedTo set (presses "C-g e")
            (gutterView set).map (·.decorations) ==
                some
                  #[layerSpan 0 1 "own", layerSpan 0 1, layerSpan 0 1 "high",
                    layerSpan 0 1 "search-match"] &&
              (gutterView set).map (·.marks) == some #[errorMark 0 1, layerMark 2 4] &&
              (gutterView edited).map (·.decorations) ==
                some
                  #[layerSpan 0 1 "own", layerSpan 2 3, layerSpan 2 3 "high",
                    layerSpan 2 3 "search-match"] &&
              (gutterView edited).map (·.marks) == some #[errorMark 2 3, layerMark 4 6] },
    { name :=
        "a window has the gutter's column while its buffer has any layer, one with no marks included, and none once the last is taken away"
      run :=
        pure <|
          match layerDriver with
          | none => false
          | some driver =>
            let (empty, _) := fedTo driver (presses "C-g n")
            let (set, _) := fedTo empty (presses "C-g l")
            let (cleared, _) := fedTo set (presses "C-g c")
            (gutterView driver).map (·.padding.gutter) == some 0 &&
              (gutterView empty).map (·.padding.gutter) == some Buffer.Layer.width &&
              (gutterView empty).map (·.marks) == some #[] &&
              (gutterView set).map (·.padding.gutter) == some Buffer.Layer.width &&
              (gutterView cleared).map (·.padding.gutter) == some 0 &&
              (showing cleared).map (·.buffer.layers.size) == some 0 }]

end ModelTest
