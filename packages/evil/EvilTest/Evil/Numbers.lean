import Evil.Numbers
import EvilTest.Check
import EvilTest.Support.Evil
import EvilTest.Support.OperatorRows

/-!
# Model tests: `Evil/Numbers.lean`

The model tests of `Evil/Numbers.lean`: `evilNumberChecks`. The root
module `EvilTest.Model` runs them; its module doc says what each shows.
-/

namespace EvilTest

open Editor
open Editor.Test

/-- One row of the pure rule's table: the line, the byte offset of the
head on it, what is added, and the edit the rule gives, written by hand
from Vim's `CTRL-A` with `nrformats=hex`. -/
abbrev NumberRow :=
  String × Nat × Int × Option Evil.NumberEdit

/-- The rows of `Evil.addToNumber`, one per class of head position and
per rule of `Evil/Numbers.lean`'s module docs. -/
def numberRows : List NumberRow :=
  [ -- Before, on and inside a decimal number.
    ("41", 0, 1, some ⟨0, 2, "42"⟩), ("x 41 y", 0, 1, some ⟨2, 4, "42"⟩),
    ("41", 1, 1, some ⟨0, 2, "42"⟩), ("12345", 2, 1, some ⟨0, 5, "12346"⟩),
    ("12345", 4, 1, some ⟨0, 5, "12346"⟩), ("42", 0, -5, some ⟨0, 2, "37"⟩),
    -- The sign.
    ("0", 0, -1, some ⟨0, 1, "-1"⟩), ("-1", 0, 1, some ⟨0, 2, "0"⟩), ("-1", 1, 1, some ⟨0, 2, "0"⟩),
    ("foo-1", 0, 1, some ⟨3, 5, "0"⟩), ("-5", 0, -2, some ⟨0, 2, "-7"⟩),
    ("x -5", 0, 10, some ⟨2, 4, "5"⟩),
    -- Carrying, and the width a leading zero keeps.
    ("9", 0, 1, some ⟨0, 1, "10"⟩), ("99", 0, 1, some ⟨0, 2, "100"⟩),
    ("007", 0, 1, some ⟨0, 3, "008"⟩), ("009", 0, 1, some ⟨0, 3, "010"⟩),
    ("-007", 0, 10, some ⟨0, 4, "003"⟩), ("007", 0, -10, some ⟨0, 3, "-003"⟩),
    ("0", 0, 10, some ⟨0, 1, "10"⟩),
    -- Hex, from its `0`, its `x` and a digit after it.
    ("0xff", 0, 1, some ⟨0, 4, "0x100"⟩), ("0xff", 1, 1, some ⟨0, 4, "0x100"⟩),
    ("0xff", 3, 1, some ⟨0, 4, "0x100"⟩), ("a 0xff", 0, 1, some ⟨2, 6, "0x100"⟩),
    -- Hex case: the last letter of the number, its `x` included.
    ("0xFF", 0, 1, some ⟨0, 4, "0x100"⟩), ("0xfe", 0, 1, some ⟨0, 4, "0xff"⟩),
    ("0xFE", 0, 1, some ⟨0, 4, "0xFF"⟩), ("0xFe", 0, 1, some ⟨0, 4, "0xff"⟩),
    ("0X0f", 0, 1, some ⟨0, 4, "0X10"⟩), ("0x9", 0, 1, some ⟨0, 3, "0xa"⟩),
    ("0X9", 0, 1, some ⟨0, 3, "0XA"⟩),
    -- Hex width, and its 64-bit wrap.
    ("0x00ff", 0, 1, some ⟨0, 6, "0x0100"⟩), ("0xff", 0, -255, some ⟨0, 4, "0x00"⟩),
    ("0x0", 0, -1, some ⟨0, 3, "0xffffffffffffffff"⟩),
    ("0xffffffffffffffff", 0, 1, some ⟨0, 18, "0x0000000000000000"⟩),
    ("0x1ffffffffffffffff", 0, 1, some ⟨0, 19, "0x00000000000000000"⟩),
    -- Hex is unsigned: a `-` before it is left.
    ("-0x1", 0, 1, some ⟨1, 4, "0x2"⟩), ("-0x1", 2, 1, some ⟨1, 4, "0x2"⟩),
    -- Letters that are hex digits but no hex number.
    ("cafe 12", 0, 1, some ⟨5, 7, "13"⟩), ("0xg", 0, 1, some ⟨0, 1, "1"⟩), ("0xg", 1, 1, none),
    ("0b101", 0, 1, some ⟨0, 1, "1"⟩),
    -- Bytes before the head that are not ASCII.
    ("é 5", 0, 1, some ⟨3, 4, "6"⟩), ("é5", 2, 1, some ⟨2, 3, "6"⟩),
    -- No clamp at Vim's 64-bit limit.
    ("18446744073709551615", 0, 1, some ⟨0, 20, "18446744073709551616"⟩),
    -- Nothing at or after the head.
    ("", 0, 1, none), ("abc", 0, 1, none), ("41 ab", 3, 1, none), ("41", 2, 1, none)]

/-- The checks of `C-a` and `C-x` (`Evil/Numbers.lean`): the pure rule on
rows written by hand, and the keys on the loop's driver over the editor's
models, under the Vim scheme that ships with evil's commands: the text, the
cursor, the unnamed register, the state and the echo area each row's keys
leave. -/
def evilNumberChecks : List Check :=
  [{  name :=
        "addToNumber, the pure rule: the number at or after the head on its line, decimal with its sign or hex from its 0, its x or a digit, has the amount added, a leading zero keeping the digit count, hex keeping the case of its last letter and wrapping at 64 bits, decimal unbounded; with no number at or after the head, none"
      run := do
        let wrong :=
          numberRows.filter fun (line, column, delta, expected) =>
            Evil.addToNumber line column delta != expected
        unless wrong.isEmpty do
          throw
              (IO.userError
                ("; ".intercalate
                  (wrong.map fun (line, column, delta, _) =>
                    s!"{repr line} at {column} by {delta} gave {repr (Evil.addToNumber line column delta)}")))
        return true },
    { name :=
        "C-a and C-x by key add the count, 1 with none, to the number at or after the cursor on its line, from before it, inside it, at its end, on its - and on the x of 0x, leaving the cursor on its last digit in normal state; a register named is ignored; a CRLF or mixed line ending is not read as part of the line; with no number at or after the cursor on its line, a number before it only or one on the next line, they give up and nothing changes"
      run :=
        operatorRows
          [.rests "|x 41" "C-a" "x 4|2" asItWas, .rests "4|1" "C-a" "4|2" asItWas,
            .rests "1|23" "C-a" "12|4" asItWas, .rests "|42" "5 C-x" "3|7" asItWas,
            .rests "|0" "C-x" "-|1" asItWas, .rests "|-1" "C-a" "|0" asItWas,
            .rests "-|1" "C-a" "|0" asItWas, .rests "|0xff" "C-a" "0x10|0" asItWas,
            .rests "0|xff" "C-a" "0x10|0" asItWas, .rests "|0xFF" "C-a" "0x10|0" asItWas,
            .rests "|9" "C-a" "1|0" asItWas, .rests "1 |a 2" "C-a" "1 a |3" asItWas,
            .rests "|41\nab" "C-a" "4|2\nab" asItWas, .rests "|41\r\nab" "C-a" "4|2\r\nab" asItWas,
            .rests "ab\r\n|9\ncd\r\n" "C-a" "ab\r\n1|0\ncd\r\n" asItWas,
            .rests "ab\n|9\r\ncd\n" "C-x" "ab\n|8\r\ncd\n" asItWas,
            .rests "|é 41" "C-a" "é 4|2" asItWas, .rests "|41" "\" a C-a" "4|2" asItWas,
            .givesUp "|abc" "C-a", .givesUp "|abc" "C-x", .givesUp "41 |ab" "C-a",
            .givesUp "|ab\n41" "C-a", .givesUp "|ab\r\n41" "C-x", .givesUp "|" "C-a"] },
    { name :=
        "C-a and C-x leave the window with no wanted column: after j the window keeps one, and after C-a or C-x it keeps none"
      run :=
        pure <|
          match evilDriver "abc|d\n41\nabcd" with
          | none => false
          | some driver =>
            let wanted (driver : EvilDriver) := (driver.loop.state.window? ⟨0⟩).bind (·.wanted)
            let moved := evilFed driver "j"
            let incremented := evilFed moved "C-a"
            let decremented := evilFed moved "C-x"
            (wanted moved).isSome && (wanted incremented).isNone && (wanted decremented).isNone &&
              evilShown incremented == "abcd\n4|2\nabcd" &&
              evilShown decremented == "abcd\n4|0\nabcd" },
    { name :=
        "C-a and C-x by key drop the wanted column a j kept: a j after them goes to the column they left the cursor on, not the one before"
      run :=
        operatorRows
          [.rests "abcdef\n|1\nabcdef" "k 4 l j C-a j" "abcdef\n2\n|abcdef" asItWas,
            .rests "abcdef\n|3\nabcdef" "k 4 l j C-x j" "abcdef\n2\n|abcdef" asItWas] }]

end EvilTest
