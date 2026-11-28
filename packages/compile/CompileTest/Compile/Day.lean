import Compile.Day
import CompileTest.Check

/-!
# Model tests: `Compile/Day.lean`

The model tests of `Compile/Day.lean`: `compileDayChecks`, pure, with no
driver. The test driver's root, `CompileTest/Model.lean`, runs them; its
module doc says what each shows.
-/

namespace CompileTest

open Editor

/-- The checks of the day of a run (`Compile/Day.lean`), pure. -/
def compileDayChecks : List Check :=
  [{  name :=
        "criterion 2: the day of a file is the last run of digits in its name, padded to two digits: Day3.lean and Day03.lean give 03, 2024Day03.lean gives 03, Day123.lean gives 123, a directory's digits are ignored, and Util.lean, *run* and the empty name give none"
      run :=
        pure
          (Compile.dayOf? "Day3.lean" == some "03" && Compile.dayOf? "Day03.lean" == some "03" &&
            Compile.dayOf? "2024Day03.lean" == some "03" &&
            Compile.dayOf? "Day123.lean" == some "123" &&
            Compile.dayOf? "/aoc/2024/Day3.lean" == some "03" &&
            Compile.dayOf? "/r/2024Day03.lean" == some "03" &&
            Compile.dayOf? "/aoc/2024/Util.lean" == none &&
            Compile.dayOf? "Util.lean" == none &&
            Compile.dayOf? "*run*" == none &&
            Compile.dayOf? "" == none) },
    { name :=
        "the substitution replaces every {day} with the day, passes a line with none unchanged with or without a day, and refuses a line with {day} and no day with a message naming {day}"
      run :=
        -- `Except` derives no equality: each side is read as its case.
        let ok (line : String) (day : Option String) : Option String :=
          (Compile.substituteDay line day).toOption
        let refused (line : String) (day : Option String) : Option String :=
          match Compile.substituteDay line day with
          | .error reason => some reason
          | .ok _ => none
        pure
          (ok "cat inputs/{day}.txt" (some "03") == some "cat inputs/03.txt" &&
            ok "./day{day} < inputs/{day}.txt" (some "12") == some "./day12 < inputs/12.txt" &&
            ok "make" none == some "make" &&
            ok "make" (some "03") == some "make" &&
            refused "cat {day}" none == some Compile.noDay &&
            refused "make" none == none &&
            (Compile.noDay.splitOn "{day}").length == 2) }]

end CompileTest
