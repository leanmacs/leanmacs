import Acp.Conversation.Diff
import AcpTest.Check

/-!
# Model tests: `Acp/Conversation/Diff.lean`

`diffChecks`: the shared head and tail dropped but for two lines of context
each, a pure insertion, a pure deletion, equal texts, a new file, and a
last line with no line feed; each row's mark (context, removed, added, no
line feed) and text (agent-chat-interface phase 3's **criterion 5**, the
rows a view draws in the diff faces), and the lines being those rows
written after their marks. The test driver's root, `AcpTest/Model.lean`,
runs them.
-/

namespace AcpTest

open Acp.Conversation

/-- The checks of `Acp/Conversation/Diff.lean`. -/
def diffChecks : List Check :=
  [{  name :=
        "a change in the middle keeps two lines of context on each side and drops the rest of the shared head and tail"
      run := do
        let lines := diffLines (some "a\nb\nc\nd\ne\nf\ng\n") "a\nb\nc\nD\ne\nf\ng\n"
        saw (lines == #["  b", "  c", "- d", "+ D", "  e", "  f"]) s!"{lines}" },
    { name := "the whole-file diff of the adapter shows the edited line with its context"
      run := do
        let lines := diffLines (some "alpha\nbeta\n") "alpha\ngamma\n"
        saw (lines == #["  alpha", "- beta", "+ gamma"]) s!"{lines}" },
    { name := "a pure insertion and a pure deletion show only added or only removed lines"
      run := do
        let inserted := diffLines (some "a\nc\n") "a\nb\nc\n"
        let deleted := diffLines (some "a\nb\nc\n") "a\nc\n"
        saw (inserted == #["  a", "+ b", "  c"] && deleted == #["  a", "- b", "  c"])
            s!"inserted {inserted}, deleted {deleted}" },
    { name := "equal texts show no line, and a new file shows every line added"
      run := do
        let equal := diffLines (some "same\n") "same\n"
        let fresh := diffLines none "one\ntwo\n"
        saw (equal.isEmpty && fresh == #["+ one", "+ two"]) s!"equal {equal}, fresh {fresh}" },
    { name := "a last line with no line feed after it is a change, and says so"
      run := do
        let lines := diffLines (some "alpha\nbeta\n") "alpha\nbeta"
        saw (lines == #["  alpha", "- beta", "+ beta", noLineFeed]) s!"{lines}" },
    { name :=
        "the rows of a change are marked context, removed, added and no line feed, each with its line's text"
      run := do
        let pairs (rows : Array DiffRow) := rows.map fun row => (row.mark, row.text)
        let middle := pairs (diffRows (some "a\nb\nc\nd\ne\nf\ng\n") "a\nb\nc\nD\ne\nf\ng\n")
        let whole := pairs (diffRows (some "alpha\nbeta\n") "alpha\ngamma\n")
        let unended := pairs (diffRows (some "alpha\nbeta\n") "alpha\nbeta")
        saw
            (middle ==
                #[(.context, "b"), (.context, "c"), (.removed, "d"), (.added, "D"), (.context, "e"),
                  (.context, "f")] &&
              whole == #[(.context, "alpha"), (.removed, "beta"), (.added, "gamma")] &&
              unended ==
                #[(.context, "alpha"), (.removed, "beta"), (.added, "beta"),
                  (.noLineFeed, noLineFeed)])
            s!"{repr middle}, {repr whole}, {repr unended}" },
    { name := "diffLines is diffRows, each row written after its mark"
      run := do
        let cases : List (Option String × String) :=
          [(some "a\nb\nc\nd\ne\nf\ng\n", "a\nb\nc\nD\ne\nf\ng\n"),
            (some "alpha\nbeta\n", "alpha\ngamma\n"), (some "a\nc\n", "a\nb\nc\n"),
            (some "a\nb\nc\n", "a\nc\n"), (some "same\n", "same\n"), (none, "one\ntwo\n"),
            (some "alpha\nbeta\n", "alpha\nbeta")]
        saw
            (cases.all fun (old, new) =>
              diffLines old new == (diffRows old new).map DiffRow.written)
            s!"{cases.map fun (old, new) => (diffRows old new).map DiffRow.written}" }]

end AcpTest
