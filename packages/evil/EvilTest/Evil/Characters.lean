import Evil.Characters
import EvilTest.Check
import EvilTest.Support.Evil
import EvilTest.Support.OperatorRows

/-!
# Model tests: `Evil/Characters.lean`

The model tests of `Evil/Characters.lean`: `evilCharacterChecks`. The root
module `EvilTest.Model` runs them; its module doc says what each shows.
-/

namespace EvilTest

open Editor
open Editor.Test

/-- The checks of Vim's `r` and `~` (`Evil/Characters.lean`), by key, on
the loop's driver over the editor's models, under the Vim scheme that ships
with evil's commands: the text, the cursor, the unnamed register, the
state and the echo area each row's keys leave. -/
def evilCharacterChecks : List Check :=
  [{  name :=
        "r and a character replace the character under the cursor with it, and with a count that many, leaving the cursor on the last one replaced and the view in normal state; with fewer characters before the line's end, an empty line included, it gives up and nothing changes; a digit, TAB and a character of more than one byte are characters, <Escape> resets, and a register named is ignored"
      run :=
        operatorRows
          [.rests "a|bc" "r x" "a|xc" asItWas, .rests "a|bcd" "3 r x" "axx|x" asItWas,
            .rests "a|bc" "2 r x" "ax|x" asItWas, .givesUp "a|bc" "3 r x",
            .givesUp "a|b\ncd" "2 r x", .givesUp "ab\n|\ncd" "r x",
            .rests "a|bc" "r 1" "a|1c" asItWas, .rests "a|bc" "r TAB" "a|\tc" asItWas,
            .rests "a|éc" "r x" "a|xc" asItWas, .rests "a|bc" "2 r é" "aé|é" asItWas,
            .rests "a|bc" "r <Escape>" "a|bc" asItWas, .rests "a|bc" "\" a r x" "a|xc" asItWas] },
    { name :=
        "~ toggles the case of the character under the cursor and moves right, and with a count that many, stopped at the line's end with the cursor on its last character; it crosses no line, moves over what is no letter, and on an empty line gives up"
      run :=
        operatorRows
          [.rests "a|bC" "~" "aB|C" asItWas, .rests "|abc" "~ ~" "AB|c" asItWas,
            .rests "|abcdef" "5 ~" "ABCDE|f" asItWas, .rests "a|bC" "5 ~" "aB|c" asItWas,
            .rests "|ab\ncd" "5 ~" "A|B\ncd" asItWas, .rests "a|1b" "2 ~" "a1|B" asItWas,
            .rests "|1b" "~" "1|b" asItWas, .givesUp "ab\n|\ncd" "~"] },
    { name :=
        "invertCase toggles ASCII letters and leaves every other character, a letter outside ASCII included"
      run := pure (Evil.invertCase "aB1é" == "Ab1é") },
    { name :=
        "upcase and downcase map ASCII letters and leave every other character, a letter outside ASCII and a line break included"
      run :=
        pure <|
          Evil.upcase "aB1é" == "AB1é" && Evil.downcase "aB1É" == "ab1É" &&
            Evil.upcase "a\r\nb" == "A\r\nB" }]

end EvilTest
