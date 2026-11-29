import Editor.Test.Models
import Editor.Text
import Editor.Text.Columns
import ModelTest.Check

/-!
# Model tests: `Editor/Text/Columns.lean`

The model tests of `Editor/Text/Columns.lean`: `textColumnsChecks`. The root
module `ModelTest` runs them; its module doc says what each shows.
-/

namespace ModelTest

open Editor
open Editor.Test

/-- A row holding `→` (three bytes, one unit), `×` and `·` (two bytes, one
unit each). -/
def arrowsRow : String :=
  "a → b × c · d"

/-- A row holding `𝔸`, four bytes and two units. -/
def pairRow : String :=
  "x𝔸y"

/-- The rows the agreement with the text model runs over. -/
def columnRows : List String :=
  ["", "abc", arrowsRow, pairRow, "𝔸𝔸", "é→𝔸·", "  tab\there"]

/-- Every character boundary of `row`, as byte columns, its end among them. -/
def boundaries (row : String) : List Nat :=
  (row.toList.foldl (fun (offsets, here) c => (offsets ++ [here + c.utf8Size], here + c.utf8Size))
      ([0], 0)).1

/-- Whether, on the text model over a text holding `row` alone, every
character boundary's UTF-16 column, as the model's `pointOf … .utf16` gives
it, is `utf16OfByte`'s, that `byteOfUtf16` takes it back to the boundary,
and that the model's `offsetOf … .utf16` agrees. -/
def agreesWithModel (row : String) : Bool :=
  (onTextModel do
        let text ← createText row
        let mut holds := true
        for offset in boundaries row do
          let point ← text.pointOf offset .utf16
          let back ← text.offsetOf ⟨0, point.column⟩ .utf16
          holds :=
            holds && point.row == 0 && Columns.utf16OfByte row offset == point.column &&
              Columns.byteOfUtf16 row point.column == offset &&
              back == offset
        return holds).getD
    false

/-- The checks of the columns of a row in other units
(`Editor/Text/Columns.lean`). -/
def textColumnsChecks : List Check :=
  [{  name := "a UTF-16 column after →, × and · is the byte column of the same character, and back"
      run :=
        pure <|
          -- `→` is at byte 2 and unit 2, `×` at byte 8 and unit 6, `·` at
          -- byte 13 and unit 10, `d` at byte 16 and unit 12.
          Columns.byteOfUtf16 arrowsRow 2 == 2 && Columns.byteOfUtf16 arrowsRow 3 == 5 &&
            Columns.byteOfUtf16 arrowsRow 6 == 8 &&
            Columns.byteOfUtf16 arrowsRow 10 == 13 &&
            Columns.byteOfUtf16 arrowsRow 12 == 16 &&
            Columns.utf16OfByte arrowsRow 13 == 10 &&
            Columns.utf16OfByte arrowsRow 8 == 6 &&
            Columns.utf16OfByte arrowsRow 5 == 3 &&
            Columns.utf16OfByte arrowsRow 16 == 12 },
    { name := "a character outside the Basic Multilingual Plane is two UTF-16 units and four bytes"
      run :=
        pure <|
          Columns.byteOfUtf16 pairRow 1 == 1 && Columns.byteOfUtf16 pairRow 3 == 5 &&
            Columns.utf16OfByte pairRow 5 == 3 &&
            Columns.utf16OfByte pairRow 1 == 1 },
    { name := "a UTF-16 unit between the two of one character is that character's start"
      run := pure <| Columns.byteOfUtf16 pairRow 2 == 1 && Columns.byteOfUtf16 "𝔸𝔸" 3 == 4 },
    { name := "a byte inside a character counts to the character's start, in both units"
      run :=
        pure <|
          Columns.utf16OfByte arrowsRow 3 == 2 && Columns.utf16OfByte arrowsRow 4 == 2 &&
            Columns.utf16OfByte pairRow 3 == 1 &&
            Columns.byteOfUtf8 arrowsRow 3 == 2 &&
            Columns.byteOfUtf8 arrowsRow 14 == 13 &&
            Columns.byteOfUtf8 arrowsRow 13 == 13 },
    { name := "a column past the row's end is the row's end, in each unit"
      run :=
        pure <|
          Columns.byteOfUtf16 arrowsRow 13 == 17 && Columns.byteOfUtf16 arrowsRow 99 == 17 &&
            Columns.utf16OfByte arrowsRow 99 == 13 &&
            Columns.byteOfUtf8 arrowsRow 99 == 17 &&
            Columns.byteOfUtf16 pairRow 9 == 6 },
    { name := "an empty row has only the column 0, in each unit"
      run :=
        pure <|
          Columns.byteOfUtf16 "" 0 == 0 && Columns.byteOfUtf16 "" 5 == 0 &&
            Columns.utf16OfByte "" 0 == 0 &&
            Columns.utf16OfByte "" 5 == 0 &&
            Columns.byteOfUtf8 "" 5 == 0 },
    { name :=
        "on every exact point of each row, the columns agree with the text model's pointOf and offsetOf in UTF-16 code units"
      run := pure <| columnRows.all agreesWithModel }]

end ModelTest
