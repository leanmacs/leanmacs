import Lsp.Diagnostics.Navigate
import LspTest.Check

/-!
# Model tests: `Lsp/Diagnostics/Navigate.lean`

`navigateChecks`: where the motions `]d`, `[d`, `]e` and `[e` go, over a
report's items and the cursor: the next and previous stop, by start
whatever the report's order, the wrap at either end, on and inside a
diagnostic, the errors' stops, none with nothing to go to, a count of
stops, the landing at the text's end, and what a wrap and none say. The test driver's root, `LspTest/Model.lean`, runs
them.
-/

namespace LspTest

open Editor
open Lsp
open Lsp.Diagnostics.Navigate

/-- The checks of where the motions to a diagnostic go. -/
def navigateChecks : List Check :=
  let item (start stop : Nat) (severity : LspApi.Severity) : Reported.Item :=
    { start, stop, severity, message := "m" }
  -- Reported out of order: an error at 48, a warning at 26, an error at 4
  -- and an information at 37, as the stepped checks' script does.
  let reported :=
    #[item 48 49 .error, item 26 27 .warning, item 4 5 .error, item 37 38 .information]
  let every := stops reported (fun _ => true) id
  let errors := stops reported (·.severity == .error) id
  [{  name :=
        "the stops are the starts, ordered by start whatever the report's order, and two diagnostics starting at one offset are one stop"
      run :=
        saw
          (every == #[4, 26, 37, 48] &&
            stops #[item 9 12 .error, item 3 4 .hint, item 9 10 .warning] (fun _ => true) id ==
              #[3, 9])
          s!"{every}" },
    { name :=
        "next goes to the first stop past the cursor, and from the last stop wraps to the first; previous from the first wraps to the last"
      run :=
        saw
          (next every 0 == some { offset := 4, wrapped := false } &&
            next every 30 == some { offset := 37, wrapped := false } &&
            next every 48 == some { offset := 4, wrapped := true } &&
            next every 60 == some { offset := 4, wrapped := true } &&
            previous every 30 == some { offset := 26, wrapped := false } &&
            previous every 4 == some { offset := 48, wrapped := true } &&
            previous every 0 == some { offset := 48, wrapped := true })
          s!"{repr (next every 48)} {repr (previous every 4)}" },
    { name :=
        "on a diagnostic's start next goes to the following one; inside one, next goes to the next start and previous to its own start"
      run :=
        let wide := stops #[item 10 20 .error, item 30 31 .warning] (fun _ => true) id
        pure <|
          next every 26 == some { offset := 37, wrapped := false } &&
            next wide 15 == some { offset := 30, wrapped := false } &&
            previous wide 15 == some { offset := 10, wrapped := false } },
    { name := "on the only diagnostic's start, next and previous wrap to it"
      run :=
        let only := stops #[item 7 9 .warning] (fun _ => true) id
        pure <|
          next only 7 == some { offset := 7, wrapped := true } &&
            previous only 7 == some { offset := 7, wrapped := true } },
    { name :=
        "with no items there is nowhere to go, and errors alone over warnings and information have none either"
      run :=
        let soft := #[item 2 3 .warning, item 5 6 .information, item 8 9 .hint]
        let none₁ := stops #[] (fun _ => true) id
        let none₂ := stops soft (·.severity == .error) id
        pure <|
          next none₁ 0 == none && previous none₁ 0 == none && next none₂ 0 == none &&
            previous none₂ 9 == none },
    { name := "the errors' stops skip the warning and the information between two errors"
      run :=
        saw
          (errors == #[4, 48] && next errors 4 == some { offset := 48, wrapped := false } &&
            previous errors 48 == some { offset := 4, wrapped := false })
          s!"{errors}" },
    { name :=
        "a count takes that many steps, each from the last offset: none and 1 are one step, 3 from the first stop is the last, 5 wraps past the end and is marked wrapped, and with no stops it is none"
      run :=
        saw
          (stepBy (next every) 4 none == next every 4 &&
            stepBy (next every) 4 (some 1) == next every 4 &&
            stepBy (next every) 4 (some 3) == some { offset := 48, wrapped := false } &&
            stepBy (next every) 4 (some 5) == some { offset := 26, wrapped := true } &&
            stepBy (previous every) 48 (some 2) == some { offset := 26, wrapped := false } &&
            stepBy (previous every) 26 (some 2) == some { offset := 48, wrapped := true } &&
            stepBy (next #[]) 0 (some 3) == none)
          s!"{repr (stepBy (next every) 4 (some 5))}" },
    { name :=
        "a start at the text's end lands on its last cell under a cell cursor, with or without a final line feed and in an empty text, and is kept under a bar"
      run :=
        -- `ab\n` ends at 3, its last cell at 1; `ab` ends at 2, its last
        -- cell at 1; an empty text's is 0.
        pure <|
          landing .inclusive 3 1 3 == 1 && landing .inclusive 2 1 2 == 1 &&
            landing .inclusive 0 0 0 == 0 &&
            landing .inclusive 3 1 2 == 2 &&
            landing .exclusive 3 1 3 == 3 &&
            stops #[item 3 3 .error] (fun _ => true) (landing .inclusive 3 1) == #[1] },
    { name :=
        "a wrap says what hit which end, Vim's search wording, and nothing to go to says the command's name and what it looked for"
      run :=
        pure <|
          wrapMessage false true == "diagnostics hit BOTTOM, continuing at TOP" &&
            wrapMessage false false == "diagnostics hit TOP, continuing at BOTTOM" &&
            wrapMessage true true == "errors hit BOTTOM, continuing at TOP" &&
            wrapMessage true false == "errors hit TOP, continuing at BOTTOM" &&
            noneMessage "diagnostic-next" false == "diagnostic-next: no diagnostics" &&
            noneMessage "diagnostic-next-error" true == "diagnostic-next-error: no errors" }]

end LspTest
