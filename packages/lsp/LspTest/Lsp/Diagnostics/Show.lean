import Lsp.Diagnostics.Show
import LspTest.Check

/-!
# Model tests: `Lsp/Diagnostics/Show.lean`

`showChecks`: which diagnostics `diagnostic-show` floats, most severe
first, and the float's text, every line of each message under a header in
its mark face. The test driver's root, `LspTest/Model.lean`, runs them.
-/

namespace LspTest

open Editor
open Lsp
open Lsp.Diagnostics.Show

/-- The checks of what `diagnostic-show` floats. -/
def showChecks : List Check :=
  let warning : Reported.Item :=
    { start := 2, stop := 10, severity := .warning, message := "w1\nw2" }
  let error : Reported.Item :=
    { start := 4, stop := 8, severity := .error, message := "type mismatch\n  x\nhas type\n  Nat" }
  let elsewhere : Reported.Item := { start := 12, stop := 14, severity := .hint, message := "h" }
  [{  name :=
        "two overlapping diagnostics at the cursor are both shown, the most severe first, and one off the cursor on its row is not; with none holding the cursor, every one on its row is shown"
      run :=
        pure <|
          atCursorAll #[warning, error, elsewhere] 5 0 20 == #[error, warning] &&
            atCursorAll #[warning, error, elsewhere] 11 0 20 == #[error, warning, elsewhere] &&
            atCursorAll #[warning] 30 20 40 == #[] },
    { name :=
        "the float's text holds every line of each message under its severity's header, a blank line between, each header a span in its mark face"
      run :=
          let (text, spans) := floatText #[error, warning]
          let expected := "error\ntype mismatch\n  x\nhas type\n  Nat\n\nwarning\nw1\nw2"
          saw
          (text == expected &&
            spans ==
              #[{ start := 0, stop := 5, face := ⟨"diagnostic-mark.error"⟩ },
                { start := 40, stop := 47, face := ⟨"diagnostic-mark.warning"⟩ }])
          s!"{text.quote} {repr spans}" }]

end LspTest
