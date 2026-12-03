import Editor.Test.Editing
import Editor.Test.Models
import Evil.Boundaries
import EvilTest.Check

/-!
# Model tests: `Evil/Boundaries.lean`

The model tests of `Evil/Boundaries.lean`: `evilBoundaryChecks`. The root
module `EvilTest.Model` runs them; its module doc says what each shows.
-/

namespace EvilTest

open Editor
open Editor.Test

/-- Where `walk` leads from the cursor `fixture` says, on the text model:
the text with a bar there, or `none` when the model refused. -/
def boundaryWalked (fixture : String) (walk : TextId → Nat → TextM Nat) : Option String :=
  let (contents, head) := barred fixture
  onTextModel do
    let text ← createText contents
    return withBar contents (← walk text head)

/-- Whether each row of `rows` holds: `walk` with the row's direction and
count, from its first fixture, leads to its second. A failure names each
row that does not hold, with where it led. -/
def boundaryRows (walk : TextId → Bool → Nat → Nat → TextM Nat)
    (rows : List (Bool × Nat × String × String)) : IO Bool := do
  let wrong :=
    rows.filterMap fun (forward, count, before, after) =>
      let got := boundaryWalked before (walk · forward count)
      if got == some after then none
      else some s!"{if forward then "on" else "back"} {count} from {repr before} led to {repr got}"
  unless wrong.isEmpty do
    throw (IO.userError ("; ".intercalate wrong))
  return true

/-- The text of the paragraph rows: two paragraphs of two rows, one empty
row between them, two after the second, and a last paragraph of one row,
ending in a line feed. -/
def paragraphText : String :=
  "a\nb\n\nc\nd\n\n\ne\n"

/-- The rows of `findPar` over paragraphs: the direction, the count, the
text with the cursor as a bar, and where it leads. On with counts of 1, 2,
3 and past the text, from a paragraph's row, a blank row and two blank
rows; back the same; a row of only blanks as a boundary; a carriage return
and line feed; and the empty text and one line feed. -/
def paragraphBoundaryRows : List (Bool × Nat × String × String) :=
  [(true, 1, "|a\nb\n\nc\nd\n\n\ne\n", "a\nb\n|\nc\nd\n\n\ne\n"),
    (true, 2, "|a\nb\n\nc\nd\n\n\ne\n", "a\nb\n\nc\nd\n|\n\ne\n"),
    (true, 3, "|a\nb\n\nc\nd\n\n\ne\n", "a\nb\n\nc\nd\n\n\ne|\n"),
    (true, 9, "|a\nb\n\nc\nd\n\n\ne\n", "a\nb\n\nc\nd\n\n\ne|\n"),
    (true, 1, "a\nb\n|\nc\nd\n\n\ne\n", "a\nb\n\nc\nd\n|\n\ne\n"),
    (true, 1, "a\nb\n\nc\nd\n|\n\ne\n", "a\nb\n\nc\nd\n\n\ne|\n"),
    (true, 1, "a\nb\n\nc\nd\n\n|\ne\n", "a\nb\n\nc\nd\n\n\ne|\n"),
    (false, 1, "a\nb\n\nc\nd\n\n\n|e\n", "a\nb\n\nc\nd\n\n|\ne\n"),
    (false, 2, "a\nb\n\nc\nd\n\n\n|e\n", "a\nb\n|\nc\nd\n\n\ne\n"),
    (false, 9, "a\nb\n\nc\nd\n\n\n|e\n", "|a\nb\n\nc\nd\n\n\ne\n"),
    (false, 1, "a\nb\n|\nc\nd\n\n\ne\n", "|a\nb\n\nc\nd\n\n\ne\n"),
    (false, 1, "a\nb\n\nc\nd\n\n|\ne\n", "a\nb\n|\nc\nd\n\n\ne\n"),
    (true, 1, "|a\n  \nb", "a\n|  \nb"), (true, 1, "|a\n\t\nb", "a\n|\t\nb"),
    (false, 1, "a\n \n|b", "a\n| \nb"), (true, 1, "|a\r\n\r\nb", "a\r\n|\r\nb"),
    (false, 1, "a\r\n\r\n|b", "a\r\n|\r\nb"), (true, 1, "|", "|"), (false, 1, "|", "|"),
    (true, 1, "|\n", "|\n")]

/-- The rows of `findPar` over sections: to the rows whose first cell is
`{`, on and back, with counts, past the text to its end or its start, and
a `{` that is not in the first column and a `}` that are no section. -/
def sectionBoundaryRows : List (Bool × Nat × String × String) :=
  let text := "a\n{\nb\n}\n{\nc\n}\n"
  [(true, 1, withBar text 0, withBar text 2), (true, 2, withBar text 0, withBar text 8),
    (true, 9, withBar text 0, withBar text 13), (false, 1, withBar text 10, withBar text 8),
    (false, 2, withBar text 10, withBar text 2), (false, 9, withBar text 10, withBar text 0),
    (true, 1, "|a\n  {\nb", "a\n  {\nb|"), (true, 1, "|a\n}\nb", "a\n}\nb|"),
    (true, 1, "|{\n{\na", "{\n|{\na")]

/-- The text of the sentence rows: three sentences on a line, ended by `.`,
`!` and `?`, two on the next, an empty row, and one more. -/
def sentenceText : String :=
  "One two.  Three four!  Five?\nSix seven.\n\nEight."

/-- The rows of `findSent`: on and back through `sentenceText`, from a
sentence's start, from inside one, across a line break and an empty row,
with counts past the text to its end or its start; a `.` with no white
after it is no end; closing quotes and brackets after the end; one space
or a tab is enough; a row of only blanks bounds a sentence, as an empty
one does; a carriage return and line feed; the empty text. -/
def sentenceBoundaryRows : List (Bool × Nat × String × String) :=
  let at_ := withBar sentenceText
  [(true, 1, at_ 0, at_ 10), (true, 1, at_ 5, at_ 10), (true, 2, at_ 0, at_ 23),
    (true, 1, at_ 23, at_ 29), (true, 1, at_ 29, at_ 40), (true, 1, at_ 40, at_ 41),
    (true, 9, at_ 0, at_ 47), (false, 1, at_ 12, at_ 10), (false, 1, at_ 10, at_ 0),
    (false, 1, at_ 41, at_ 40), (false, 1, at_ 40, at_ 29), (false, 1, at_ 29, at_ 23),
    (false, 9, at_ 41, at_ 0), (false, 1, at_ 0, at_ 0), (true, 1, "|ab gh.ij kl", "ab gh.ij kl|"),
    (true, 1, "|He said \"no.\"  Then", "He said \"no.\"  |Then"),
    (true, 1, "|A (b.)  C", "A (b.)  |C"), (true, 1, "|A b. C d.", "A b. |C d."),
    (true, 1, "|A b.\tC", "A b.\t|C"), (true, 1, "|A b\n  \nC d", "A b\n|  \nC d"),
    (false, 1, "A b\n  \n|C d", "A b\n|  \nC d"), (true, 1, "|A b.\r\nC d.", "A b.\r\n|C d."),
    (false, 1, "A b.\r\n|C d.", "|A b.\r\nC d."), (true, 1, "|", "|"), (false, 1, "|", "|")]

/-- The checks of Vim's sentence, paragraph and section boundaries
(`Evil/Boundaries.lean`), on the text model, each row written by hand from
Vim 9.1's `textobject.c` and the recorded differences. -/
def evilBoundaryChecks : List Check :=
  [{  name :=
        "a blank row holds only spaces and tabs, or nothing: an empty row, two spaces, a tab, a row ended by a carriage return and line feed, and the empty text's row are blank, and a row with a character after a blank is not"
      run :=
        pure <|
          let blank (contents : String) (row : Nat) : Option Bool :=
            onTextModel do
              Evil.blankRow (← createText contents) row
          blank "a\n\nb" 1 == some true && blank "a\n  \nb" 1 == some true &&
            blank "a\n\t\nb" 1 == some true &&
            blank "a\r\n\r\nb" 1 == some true &&
            blank "" 0 == some true &&
            blank "a\n a\nb" 1 == some false &&
            blank "a\n\nb" 0 == some false },
    { name :=
        "findPar over paragraphs goes on or back to the next blank row after a row that is not blank, a count that many times, past the text to where the last line's content ends going on and to 0 going back; a row of only blanks is a boundary"
      run :=
        boundaryRows (fun text forward count head => Evil.findPar text forward count false head)
          paragraphBoundaryRows },
    { name :=
        "findPar over sections goes on or back to the next row whose first cell is {, a count that many times, past the text to its end or its start; a { not in the first column and a } are no section"
      run :=
        boundaryRows (fun text forward count head => Evil.findPar text forward count true head)
          sectionBoundaryRows },
    { name :=
        "findSent goes on or back to the start of a sentence: after ., ! or ?, any closing ) ] \" ', and white or the line's end, or at an empty or blank row, a count that many times, past the text to its end or its start"
      run := boundaryRows Evil.findSent sentenceBoundaryRows }]

end EvilTest
