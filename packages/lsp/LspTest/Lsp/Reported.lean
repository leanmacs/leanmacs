import Lsp.Reported
import LspTest.Check

/-!
# Model tests: `Lsp/Reported.lean`

`reportedChecks`: a document's report as a buffer value, read back as it
was written, every severity and the optional fields among it, and a tree
that is not one read as none. The test driver's root, `LspTest/Model.lean`,
runs them.
-/

namespace LspTest

open Lsp

/-- A report with an item of each severity, the optional fields given and
not. -/
def everyReport : Reported :=
  { revision := 4
    items :=
      #[{ start := 19, stop := 21, severity := .error, message := "type mismatch"
          source := some "Lean 4", code := some "E1" },
        { start := 0, stop := 5, severity := .warning, message := "unused" },
        { start := 6, stop := 6, severity := .information, message := "", source := some "s" },
        { start := 7, stop := 9, severity := .hint, message := "h", code := some "7" }] }

/-- The checks of a report as a buffer value. -/
def reportedChecks : List Check :=
  [{  name :=
        "a report is read back as it was written, each severity and the optional fields among it"
      run :=
        pure <|
          Reported.decode everyReport.encode == some everyReport &&
            Reported.decode ({ revision := 0, items := #[] } : Reported).encode ==
              some { revision := 0, items := #[] } },
    { name := "a tree that is not a report is none"
      run :=
        pure <|
          Reported.decode .null == none &&
            Reported.decode (.record [("revision", .str "4")]) == none &&
            Reported.decode
                (.record
                  [("revision", .nat 1),
                    ("items", .list [.record [("severity", .str "fatal")]])]) ==
              none }]

end LspTest
