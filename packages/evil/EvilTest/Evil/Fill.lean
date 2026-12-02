import Evil.Fill
import EvilTest.Check

/-!
# Model tests: `Evil/Fill.lean`

The model tests of `Evil/Fill.lean`: `evilFillChecks`, of the pure rule
the format operators refill lines by (`Evil.fill`). The root module
`EvilTest.Model` runs them; its module doc says what each shows.
-/

namespace EvilTest

open Editor

/-- Whether every line of `lines` is at most `width` columns wide, an
indent measured by `Evil.indentColumns` and every other character as one
column. -/
def fitsIn (width : Nat) (lines : List String) : Bool :=
  lines.all fun line =>
    let indent := String.ofList (line.toList.takeWhile Evil.isBlankChar)
    Evil.indentColumns indent + (line.length - indent.length) ≤ width

/-- The words of `lines`, in order. -/
def wordsIn (lines : List String) : List String :=
  lines.flatMap Evil.wordsOf

/-- The checks of the rule the format operators refill lines by
(`Evil.fill`, `Evil/Fill.lean`), each on lines written out by hand. -/
def evilFillChecks : List Check :=
  [{  name :=
        "three lines of short words filled at 20 become lines of at most 20 columns, packed greedily one space apart, their words in the same order"
      run :=
        let lines := ["one two three four five", "six seven", "eight nine ten eleven twelve"]
        let filled := Evil.fill 20 lines
        pure
          (filled == ["one two three four", "five six seven eight", "nine ten eleven", "twelve"] &&
            fitsIn 20 filled &&
            wordsIn filled == wordsIn lines) },
    { name :=
        "a paragraph's first line's indent starts every line it is filled into, four spaces or a tab, and a tab is measured to the next multiple of eight"
      run :=
        pure
          (Evil.fill 16 ["    aaa bbb ccc ddd", "eee"] == ["    aaa bbb ccc", "    ddd eee"] &&
            Evil.fill 16 ["\taaa bbb ccc", "  ddd"] == ["\taaa bbb", "\tccc ddd"] &&
            fitsIn 16 (Evil.fill 16 ["\taaa bbb ccc", "  ddd"])) },
    { name :=
        "two paragraphs with an empty line and a line of blanks between them are filled each on its own, the blank lines kept as they were"
      run :=
        pure
          (Evil.fill 20 ["a b", "c", "", "  d", "e", " \t ", "f g"] ==
            ["a b c", "", "  d e", " \t ", "f g"]) },
    { name := "a word wider than the width stands on a line of its own and is not broken"
      run :=
        pure
          (Evil.fill 5 ["ab abcdefgh cd"] == ["ab", "abcdefgh", "cd"] &&
            Evil.fill 5 ["  abcdefgh"] == ["  abcdefgh"]) },
    { name := "runs of spaces and tabs between words become one space, and trailing blanks go"
      run := pure (Evil.fill 79 ["a  b\t\tc  ", "d \t"] == ["a b c d"]) },
    { name := "lines already filled come back as they were"
      run :=
        let filled := ["one two three four", "five six seven eight", "nine ten eleven", "twelve"]
        pure
          (Evil.fill 20 filled == filled &&
            Evil.fill 79 ["  a b", "", "c"] == ["  a b", "", "c"]) },
    { name :=
        "the empty list, a list of one empty line and a list of blank lines come back as they were"
      run :=
        pure
          (Evil.fill 79 [] == [] && Evil.fill 79 [""] == [""] &&
            Evil.fill 79 ["", "  ", "\t"] == ["", "  ", "\t"]) }]

end EvilTest
