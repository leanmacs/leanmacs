import Lsp.Diagnostics.Echo
import LspTest.Check

/-!
# Model tests: `Lsp/Diagnostics/Echo.lean`

`echoChecks`: which diagnostic the cursor is on, what the echo area says of
it, and when it says it, and what the echo keeps, read back. The test
driver's root, `LspTest/Model.lean`, runs them.
-/

namespace LspTest

open Lsp
open Lsp.Diagnostics.Echo

/-- An item of the echo checks. -/
def echoItem (start stop : Nat) (severity : LspApi.Severity) (message : String) : Reported.Item :=
  { start, stop, severity, message }

/-- A cursor of view 0 and buffer 1 at `offset`, at revision `revision`. -/
def cursorAt (offset : Nat) (revision : Nat := 0) : Cursor :=
  { view := 0, buffer := 1, offset, revision }

/-- The checks of the echo of the diagnostic under the cursor. -/
def echoChecks : List Check :=
  let error := echoItem 4 8 .error "bad"
  let warning := echoItem 2 10 .warning "meh"
  let later := echoItem 4 8 .error "also bad"
  let onRow := echoItem 12 14 .information "fyi"
  [{  name :=
        "the cursor's diagnostic is one whose range holds it before one on its row, the most severe first, then the first reported"
      run :=
        pure <|
          -- The row runs from 0 up to 20.
          let items := #[warning, error, later, onRow]
          atCursor items 5 0 (some 20) == some error &&
            atCursor items 9 0 (some 20) == some warning &&
            atCursor items 11 0 (some 20) == some error &&
            atCursor #[warning, onRow] 11 0 (some 20) == some warning &&
            atCursor #[onRow] 11 0 (some 20) == some onRow &&
            atCursor items 11 20 (some 30) == none &&
            atCursor #[echoItem 6 6 .hint "end"] 6 0 (some 20) == some (echoItem 6 6 .hint "end") },
    { name :=
        "an empty diagnostic at the end of a text with no trailing newline is on its last row, which the cursor at that row's start echoes, and not on the row before"
      run :=
        pure <|
          -- The text `def a := 1\ndef x :=`: row 0 runs from 0 up to 11, and
          -- the last row from 11 to the text's end, 19, where the server
          -- reports an empty error.
          let atEnd := echoItem 19 19 .error "unexpected end of input"
          atCursor #[atEnd] 11 11 none == some atEnd && atCursor #[atEnd] 0 0 (some 11) == none },
    { name :=
        "the echo says the severity and the first line, with (+1 line) for two and (+3 lines) for four, trailing empty lines not counted"
      run :=
        pure <|
          text (echoItem 0 1 .error "one") == "error: one" &&
            text (echoItem 0 1 .warning "one\ntwo\n") == "warning: one (+1 line)" &&
            text (echoItem 0 1 .information "a\nb\nc\nd\n\n") == "information: a (+3 lines)" &&
            text (echoItem 0 1 .hint "h") == "hint: h" },
    { name :=
        "a move onto a diagnostic shows it; no move changes nothing, a clear included; leaving clears lsp's own text alone"
      run :=
        pure <|
          let (shown, kept) := decide "" {} (some (cursorAt 5)) (some "error: bad") false
          let (still, same) := decide "" kept (some (cursorAt 5)) (some "error: bad") false
          let (left, cleared) := decide "error: bad" kept (some (cursorAt 30)) none false
          let (other, _) := decide "saved" {} (some (cursorAt 30)) none false
          shown == some "error: bad" && kept.own == some "error: bad" && still == none &&
            same == kept &&
            left == some "" &&
            cleared == {} &&
            other == none },
    { name := "a message of the step's own is kept, and the diagnostic is shown after the next move"
      run :=
        pure <|
          let (said, kept) := decide "written" {} (some (cursorAt 5)) (some "error: bad") false
          let (still, _) := decide "written" kept (some (cursorAt 5)) (some "error: bad") false
          let (moved, _) := decide "" kept (some (cursorAt 6)) (some "error: bad") false
          said == none && kept.own == none && still == none && moved == some "error: bad" },
    { name :=
        "a new report under a still cursor shows its text, an edit's new revision counts as a move, and an open prompt changes nothing"
      run :=
        pure <|
          let (_, kept) := decide "" {} (some (cursorAt 5)) (some "error: bad") false
          let (republished, _) :=
            decide "error: bad" kept (some (cursorAt 5)) (some "warning: meh") false
          let (edited, _) := decide "" kept (some (cursorAt 5 1)) (some "error: bad") false
          let (prompting, same) := decide "" kept (some (cursorAt 9)) none true
          republished == some "warning: meh" && edited == some "error: bad" && prompting == none &&
            same == kept },
    { name :=
        "what the echo keeps is read back as it was written, and a tree it does not write is none"
      run :=
        pure <|
          let full : State :=
            { own := some "error: bad", seen := some (cursorAt 5 2), wanted := some "x" }
          store.decode (store.encode full) == some full &&
            store.decode (store.encode {}) == some {} &&
            store.decode (.str "x") == none }]

end LspTest
