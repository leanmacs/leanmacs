import Editor.Test.Models
import Editor.Text
import Editor.Vocabulary
import Lsp.Diagnostics.Navigate
import LspTest.Check

/-!
# Model tests: `Lsp/Diagnostics/Navigate.lean`

`navigateChecks`: where the motions `]d`, `[d`, `]e` and `[e` go, over a
report's items and the cursor: the next and previous stop, by start
whatever the report's order, the wrap at either end, on and inside a
diagnostic, the errors' stops, none with nothing to go to, a count of
stops, each start landed where a cursor rests on it under normal state's
rule (`Vocabulary.rested`, on the text model), and what a wrap and none
say. The test driver's root, `LspTest/Model.lean`, runs them.
-/

namespace LspTest

open Editor
open Editor.Test
open Lsp
open Lsp.Diagnostics.Navigate

/-- The stops of `items` that `keep` keeps, each start where it is: the
stops of a cursor that rests anywhere. -/
def stopsAt (items : Array Reported.Item) (keep : Reported.Item → Bool := fun _ => true) :
    Array Stop :=
  Id.run (stops items keep pure)

/-- Where each stop of `items`' starts rests, under `rest`, in a text
holding `contents`, on the text model, as `(rest, start)` pairs; none when
the model refused. -/
def landedIn (rest : Vocabulary.Rest) (contents : String) (items : Array Reported.Item) :
    Option (List (Nat × Nat)) :=
  onTextModel do
    let text ← createText contents
    let landed ← stops items (fun _ => true) (Vocabulary.rested rest text)
    return landed.toList.map fun stop => (stop.rest, stop.start)

/-- A step to the stop of a diagnostic starting at `offset`, which a cursor
rests at too, `wrapped` or not. -/
def stepTo (offset : Nat) (wrapped : Bool := false) : Option Step :=
  some { stop := { rest := offset, start := offset }, wrapped }

/-- The checks of where the motions to a diagnostic go. -/
def navigateChecks : List Check :=
  let item (start stop : Nat) (severity : LspApi.Severity) : Reported.Item :=
    { start, stop, severity, message := "m" }
  let at_ (start : Nat) : Reported.Item := item start (start + 1) .error
  -- Reported out of order: an error at 48, a warning at 26, an error at 4
  -- and an information at 37, as the stepped checks' script does.
  let reported :=
    #[item 48 49 .error, item 26 27 .warning, item 4 5 .error, item 37 38 .information]
  let every := stopsAt reported
  let errors := stopsAt reported (·.severity == .error)
  let starts (stops : Array Stop) : List Nat := stops.toList.map (·.start)
  [{  name :=
        "the stops are the starts, ordered by start whatever the report's order, and two diagnostics starting at one offset are one stop"
      run :=
        saw
          (starts every == [4, 26, 37, 48] && every.all (fun stop => stop.rest == stop.start) &&
            starts (stopsAt #[item 9 12 .error, item 3 4 .hint, item 9 10 .warning]) == [3, 9])
          s!"{starts every}" },
    { name :=
        "next goes to the first stop past the cursor, and from the last stop wraps to the first; previous from the first wraps to the last"
      run :=
        saw
          (next every 0 == stepTo 4 && next every 30 == stepTo 37 &&
            next every 48 == stepTo 4 true &&
            next every 60 == stepTo 4 true &&
            previous every 30 == stepTo 26 &&
            previous every 4 == stepTo 48 true &&
            previous every 0 == stepTo 48 true)
          s!"{repr (next every 48)} {repr (previous every 4)}" },
    { name :=
        "on a diagnostic's start next goes to the following one; inside one, next goes to the next start and previous to its own start"
      run :=
        let wide := stopsAt #[item 10 20 .error, item 30 31 .warning]
        pure <|
          next every 26 == stepTo 37 && next wide 15 == stepTo 30 &&
            previous wide 15 == stepTo 10 },
    { name := "on the only diagnostic's start, next and previous wrap to it"
      run :=
        let only := stopsAt #[item 7 9 .warning]
        pure <| next only 7 == stepTo 7 true && previous only 7 == stepTo 7 true },
    { name :=
        "with no items there is nowhere to go, and errors alone over warnings and information have none either"
      run :=
        let soft := #[item 2 3 .warning, item 5 6 .information, item 8 9 .hint]
        let none₁ := stopsAt #[]
        let none₂ := stopsAt soft (·.severity == .error)
        pure <|
          next none₁ 0 == none && previous none₁ 0 == none && next none₂ 0 == none &&
            previous none₂ 9 == none },
    { name := "the errors' stops skip the warning and the information between two errors"
      run :=
        saw
          (starts errors == [4, 48] && next errors 4 == stepTo 48 && previous errors 48 == stepTo 4)
          s!"{starts errors}" },
    { name :=
        "a count takes that many steps, each from the last stop: none and 1 are one step, 3 from the first stop is the last, 5 wraps past the end and is marked wrapped, and with no stops it is none"
      run :=
        saw
          (stepBy (next every) 4 none == next every 4 &&
            stepBy (next every) 4 (some 1) == next every 4 &&
            stepBy (next every) 4 (some 3) == stepTo 48 &&
            stepBy (next every) 4 (some 5) == stepTo 26 true &&
            stepBy (previous every) 48 (some 2) == stepTo 26 &&
            stepBy (previous every) 26 (some 2) == stepTo 48 true &&
            stepBy (next #[]) 0 (some 3) == none)
          s!"{repr (stepBy (next every) 4 (some 5))}" },
    { name :=
        "under normal state's rule a start at the text's end rests on the last cell: before a final line feed, at the end of a text with none, in a text that is one line feed, in an empty text, and on a last character of several bytes"
      run :=
        let landed (contents : String) (start : Nat) : Option (List (Nat × Nat)) :=
          landedIn .offLineBreak contents #[at_ start]
        saw
          (landed "ab\n" 3 == some [(1, 3)] && landed "ab" 2 == some [(1, 2)] &&
            landed "\n" 1 == some [(0, 1)] &&
            landed "\n" 0 == some [(0, 0)] &&
            landed "" 0 == some [(0, 0)] &&
            landed "aé" 3 == some [(1, 3)])
          s!"{landed "ab\n" 3} {landed "ab" 2} {landed "\n" 1} {landed "aé" 3}" },
    { name :=
        "under normal state's rule a start on the line break of a row with content rests on the cell before, and the text's end after an empty last line rests on that line, as the cursor does"
      run :=
        saw
          (landedIn .offLineBreak "ab\ncd\n" #[at_ 2, at_ 4] == some [(1, 2), (4, 4)] &&
            landedIn .offLineBreak "abc\n\n" #[at_ 5] == some [(4, 5)] &&
            landedIn .offLineBreak "abc\n\n" #[at_ 3] == some [(2, 3)])
          s!"{landedIn .offLineBreak "ab\ncd\n" #[at_ 2, at_ 4]} {landedIn .offLineBreak "abc\n\n" #[at_ 5]}" },
    { name :=
        "starts that rest on one cell are one stop, with the least start, and a cursor that may rest anywhere or on a line break keeps each start"
      run :=
        saw
          (landedIn .offLineBreak "ab\n" #[at_ 3, at_ 1, at_ 2] == some [(1, 1)] &&
            landedIn .offLineBreak "abc\n\n" #[at_ 5, at_ 4] == some [(4, 4)] &&
            landedIn .anywhere "ab\n" #[at_ 3, at_ 2] == some [(2, 2), (3, 3)] &&
            landedIn .onCell "ab\n" #[at_ 2] == some [(2, 2)])
          s!"{landedIn .offLineBreak "ab\n" #[at_ 3, at_ 1, at_ 2]} {landedIn .anywhere "ab\n" #[at_ 3, at_ 2]}" },
    { name :=
        "from the cell a line-break start rests on, next goes on to the following stop, and wraps to the same stop when it is the only one, rather than finding it again unwrapped"
      run :=
        let onBreak : Array Stop := #[{ rest := 1, start := 2 }, { rest := 4, start := 4 }]
        let only : Array Stop := #[{ rest := 1, start := 2 }]
        saw
          (next onBreak 0 == some { stop := { rest := 1, start := 2 }, wrapped := false } &&
            next onBreak 1 == some { stop := { rest := 4, start := 4 }, wrapped := false } &&
            previous onBreak 4 == some { stop := { rest := 1, start := 2 }, wrapped := false } &&
            next only 1 == some { stop := { rest := 1, start := 2 }, wrapped := true })
          s!"{repr (next onBreak 1)} {repr (next only 1)}" },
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
