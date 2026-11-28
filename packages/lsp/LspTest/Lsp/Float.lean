import Lsp.Float
import LspTest.Check

/-!
# Model tests: `Lsp/Float.lean`

`floatChecks`: when a float is stale, its share's clamp, and what is kept
of it, read back. The test driver's root, `LspTest/Model.lean`, runs them.
-/

namespace LspTest

open Lsp.Float

/-- The checks of the float's pure rules. -/
def floatChecks : List Check :=
  let opened : Opened :=
    { float := 3, buffer := 7, sourceView := 0, sourceBuffer := 2, offset := 5, revision := 4 }
  let same : Source := { buffer := 2, offset := 5, revision := 4 }
  [{  name :=
        "a float is stale once the source cursor moves, its text changes, it shows another buffer, it is gone, or its own view is; not while the same cursor stays"
      run :=
        pure <|
          !stale opened true (some same) && stale opened true (some { same with offset := 6 }) &&
            stale opened true (some { same with revision := 5 }) &&
            stale opened true (some { same with buffer := 9 }) &&
            stale opened true none &&
            stale opened false (some same) },
    { name :=
        "a float's share is 60 percent across and enough down for its lines and a row more, clamped to 5 and 50 percent"
      run :=
        pure <|
          share 3 20 400 == { width := 60, height := 20 } &&
            share 0 1 1000 == { width := 60, height := 5 } &&
            share 100 20 400 == { width := 60, height := 50 } &&
            share 2 20 0 == { width := 60, height := 50 } },
    { name := "what is kept of an open float is read back, and none is none"
      run :=
        pure <|
          store.decode (store.encode (some opened)) == some (some opened) &&
            store.decode (store.encode none) == some none &&
            store.decode (.str "x") == none }]

end LspTest
