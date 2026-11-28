import Editor.Test.Models
import Editor.Text
import Lsp.Session.Sync
import LspTest.Check
import LspTest.Support.Changes

/-!
# Model tests: `Lsp/Session/Sync.lean`

`syncChecks`: a document's changes from the edit log, on the text model, as
the editor side reads them (the patch since the text was made, the rows of
the text before, each new span's text): an insertion after `→` gives its
range in UTF-16 code units; two edits of one row come last first, so the
server's applying them in sequence gives the text; a deletion across rows
spans them; UTF-8 columns stay bytes; and a full sync is the whole text.
Each list, applied as a server applies it (`applyChanges`), gives the
text after the edits. The test driver's root, `LspTest/Model.lean`, runs
them.
-/

namespace LspTest

open Editor
open Editor.Test
open LspApi
open Lsp.Session

/-- The changes, in `encoding`, of what `edit` does to a text holding
`before`, read as the editor side reads them, with the text after it;
`none` if the model refused. -/
def changesOf (before : String) (encoding : Encoding) (edit : TextId → TextM Unit) :
    Option (Array LspApi.Change × String) :=
  onTextModel do
    let text ← createText before
    edit text
    let patch ← text.changesSince 0
    let mut edits : Array (Editor.Edit × String) := #[]
    for each in patch.edits do
      edits := edits.push (each, ← text.slice each.new.start each.new.stop)
    let rows := before.splitOn "\n"
    return (Sync.incremental encoding (fun row => rows.getD row "") edits, ← text.read)

/-- Whether `changes`, applied to `before` in `encoding` as a server applies
them, give `after`, and are `expected`. -/
def appliesAs (before : String) (encoding : Encoding) (expected : Array LspApi.Change) :
    Option (Array LspApi.Change × String) → Bool
  | some (changes, after) => changes == expected && applyChanges encoding before changes == after
  | none => false

/-- A range of one row, from `start` to `stop`. -/
def rowRange (row start stop : Nat) : LspApi.Range :=
  { start := { line := row, character := start }, stop := { line := row, character := stop } }

/-- The checks of a document's changes. -/
def syncChecks : List Check :=
  [{  name := "an insertion right after → gives its range in UTF-16 code units: one unit for →"
      run :=
        pure <|
          appliesAs "a → b\n" .utf16 #[.edit (rowRange 0 3 3) "x"]
            (changesOf "a → b\n" .utf16 fun text => text.insert 5 "x") },
    { name :=
        "two edits of one row come last first, so the server's applying them in sequence gives the text"
      run :=
        pure <|
          appliesAs "a×cd" .utf16 #[.edit (rowRange 0 3 3) "Y", .edit (rowRange 0 1 1) "X"]
            (changesOf "a×cd" .utf16 fun text => do
              text.insert 4 "Y"
              text.insert 1 "X") },
    { name := "a deletion across rows is one edit from its first row to its last"
      run :=
        pure <|
          appliesAs "ab\n·d\nef" .utf16
            #[.edit
                { start := { line := 0, character := 1 }, stop := { line := 2, character := 1 } }
                ""]
            (changesOf "ab\n·d\nef" .utf16 fun text => text.delete 1 8) },
    { name := "in a UTF-8 session the columns stay bytes"
      run :=
        pure <|
          appliesAs "a → b\n" .utf8 #[.edit (rowRange 0 5 5) "x"]
            (changesOf "a → b\n" .utf8 fun text => text.insert 5 "x") },
    { name := "a full sync is one change, the whole text"
      run := pure <| Sync.full "def x := 2\n" == #[.whole "def x := 2\n"] }]

end LspTest
