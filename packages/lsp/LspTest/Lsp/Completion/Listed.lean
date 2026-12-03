import Editor.Command
import Editor.Completion.AtPointContract
import Editor.Test.Editing
import Editor.Test.Models
import Editor.Text.Model
import Lsp.Completion.Listed
import LspTest.Check
import LspTest.Support.Session

/-!
# Model tests: `Lsp/Completion/Listed.lean`

`listedChecks`: the at-point source `lsp` on the editor's models. It is
held to the at-point sources' contract (`Completion.AtPointContract`,
under the sentences of the core's `ModelTest.atPointContractChecks`), asked
in a buffer a started session follows; it answers the identifier before the
cursor, completed from the source `lsp`, after `Array.fo`, after `Array.`
and after a non-ASCII identifier; and it answers none in a buffer no
session follows, one whose session has not started, and one whose document
is not opened yet. The test driver's root, `LspTest/Model.lean`, runs them.
-/

namespace LspTest

open Editor
open Editor.Test
open Lsp.Session

/-- A started session following the buffer 0, the bar fixture's one buffer,
opened at version 1. -/
def followingBar : Record :=
  { startedRecord with
    documents :=
      #[{ buffer := 0, path := mainPath, version := 1, revision := 0
          sent := #[{ version := 1, revision := 0, snapshot := 0 }] }] }

/-- A runner of the at-point contract (`Completion.AtPointContract.Runner`)
on the editor's models: the source asked at `offset`, on `occasion`, from
the one window of a state of one buffer holding `text` (`barState`), with
the store `lsp` follows its buffers in holding `followed`, dispatched with
no registry; with what it answered and whether it left the editor state and
the texts as they were. -/
def listedRunner (followed : Followed) : Editor.Completion.AtPointContract.Runner :=
  fun text offset occasion atPoint =>
  match (TextM.lift (barState text offset)).runModel editorModel with
  | (.error _, _) => none
  | (.ok bare, model) =>
      let start := bare.setUnscopedValue Lsp.Session.store.name (Lsp.Session.store.encode followed)
      let asking : EditorM (Guarded (Option Editor.Completion.Region) × EditorState) :=
      (atPoint.ask { view := ⟨0⟩, offset, occasion }).dispatched {} start
      match asking.runModel model with
    | (.ok (.finished answer, after), left) =>
      some (answer, after == start && left.texts.contents == model.texts.contents)
    | _ => none

/-- What the at-point source `lsp` answers at `offset` of `text`, asked by a
key, with `followed` in the store. -/
def listedAnswer (followed : Followed) (text : String) (offset : Nat) :
    Option (Option Editor.Completion.Region) :=
  (listedRunner followed text offset .key Lsp.Completion.Listed.atPoint).map (·.1)

/-- The checks of `Lsp/Completion/Listed.lean`. -/
def listedChecks : List Check :=
  (Editor.Completion.AtPointContract.properties.map fun property =>
      { name := s!"the at-point source lsp: {property.name}"
        run :=
          pure
            (property.holds (listedRunner { sessions := #[followingBar] })
              Lsp.Completion.Listed.atPoint) }) ++
    [{  name :=
          "in a buffer a started session follows, the at-point source lsp answers the identifier before the cursor, completed from the source lsp: 15 to 17 after `Array.fo`, the empty region at 15 after `Array.`, and the whole of `xα₁` after a space; it asks by itself after `.`"
        run :=
          let followed : Followed := { sessions := #[followingBar] }
          let region (start stop : Nat) : Option (Option Editor.Completion.Region) :=
            some (some { start, stop, sources := [.source "lsp"] })
          let answers :=
            [listedAnswer followed "def y := Array.fo" 17,
              listedAnswer followed "def y := Array." 15, listedAnswer followed "a xα₁" 8]
          saw
            (answers == [region 15 17, region 15 15, region 2 8] &&
              Lsp.Completion.Listed.atPoint.triggers == ['.'])
            s!"{repr answers}" },
      { name :=
          "the at-point source lsp answers none in a buffer no session follows, in one whose session has not started, and in one whose document is not opened yet"
        run :=
          let starting : Record := { followingBar with phase := .starting }
          let unopened : Record :=
            { followingBar with documents := #[{ buffer := 0, path := mainPath }] }
          let answers :=
            [listedAnswer {} "def y := Array.fo" 17,
              listedAnswer { sessions := #[starting] } "def y := Array.fo" 17,
              listedAnswer { sessions := #[unopened] } "def y := Array.fo" 17]
          saw (answers == [some none, some none, some none]) s!"{repr answers}" }]

end LspTest
