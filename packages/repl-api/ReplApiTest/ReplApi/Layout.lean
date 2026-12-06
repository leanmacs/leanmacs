import ReplApi.Layout
import ReplApiTest.Check

/-!
# Model tests: `ReplApi/Layout.lean`

`layoutChecks`: a fold key written from an item's id, its occurrence and
the content's own key reads back as those three, for ids holding `/`, `#`
and a number, and spaces, and inner keys holding `: `; a key with no scope
reads as none. The test driver's root, `ReplApiTest/Model.lean`, runs
them.
-/

namespace ReplApiTest

open ReplApi.Layout

/-- The checks of the fold-key layout. -/
def layoutChecks : List Check :=
  [{  name :=
        "an item's key is its id, `#` and its occurrence, and a fold's key is the item's key, `: ` and its own"
      run := do
        let key := foldKey (itemKey "call/tool-1" 0) "code 1"
        saw (key == "call/tool-1#0: code 1") key },
    { name :=
        "a fold key reads back as its item's id, occurrence and inner key, for ids holding `/`, `#` and a number, and spaces, and inner keys holding `: `"
      run := do
        let cases : List (String × Nat × String) :=
          [("call/tool-1", 0, "code 1"), ("replayed/call/x", 2, "output"), ("a#1", 0, "code 2"),
            ("message 3 of turn 1", 1, "a: b"), ("#", 4, "")]
        let back :=
          cases.map fun (id, occurrence, inner) =>
            FoldKey.parse? (foldKey (itemKey id occurrence) inner)
        saw (back == cases.map some) (repr back).pretty },
    { name := "a key with no `#<digits>: ` scope reads as none"
      run := do
        let back :=
          ["code 1", "call/x#: code", "call/x#1 code", "call/x#a: code", ""].map FoldKey.parse?
        saw (back.all (·.isNone)) (repr back).pretty }]

end ReplApiTest
