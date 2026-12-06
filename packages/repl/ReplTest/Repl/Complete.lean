import Repl.Complete
import ReplApiTest.Fake
import ReplTest.Check

/-!
# Model tests: `Repl/Complete.lean`

`completeChecks`: the pure rules of the REPL's completion at point. A
backend's answer is mapped to the core's candidates (`candidates`): `#ev`
answered by repl-api's fake `completing` gives `#eval` and `#eval!` with
their labels and annotations; a candidate mid-input keeps the region's text
before its start; one reaching past the cursor is dropped; offsets count
characters; no answer, or an empty one, gives none. The static triggers are
exactly ASCII's 32 punctuation characters (`triggerCharacters`). Where the
source answers (`regionAt?`): from the region's start to the cursor, on a
key and on a trigger of the backend's, inside the region of an open
session; none on another punctuation, on a pause, before the region and
with the session not open. The ask job's arguments read back
(`askArguments`, `askOf?`). The test driver's root, `ReplTest/Model.lean`,
runs them.
-/

namespace ReplTest

open ReplApi
open ReplApiTest
open Repl.Complete

/-- The text, label and annotation of each of `candidates`. -/
private def rowsOf (candidates : Array Editor.Completion.Candidate) :
    Array (String × Option String × Option String) :=
  candidates.map fun candidate => (candidate.text, candidate.label, candidate.annotation)

/-- The checks of `Repl/Complete.lean`. -/
def completeChecks : List Check :=
  [{  name :=
        "the fake's answer for #ev at 3 gives #eval and #eval!, with their labels and annotations"
      run := do
        let rows := rowsOf (candidates "#ev" 3 (some Fake.evCandidates))
        saw
            (rows ==
              #[("#eval", some "#eval", some "evaluates a term"),
                ("#eval!", some "#eval!", some "evaluates a term with sorry")])
            (repr rows).pretty },
    { name :=
        "a candidate mid-input keeps the region's text before its start and is labelled its own text; one reaching past the cursor is dropped"
      run := do
        let mid : Completion :=
          {
            candidates :=
              #[{ start := 6, stop := 8, text := "foo" },
                { start := 6, stop := 9, text := "fool" }] }
        let rows := rowsOf (candidates "print(fo)" 8 (some mid))
        saw (rows == #[("print(foo", some "foo", none)]) (repr rows).pretty },
    { name :=
        "a candidate stopping before the cursor keeps the region's text between its stop and the cursor"
      run := do
        let answer : Completion := { candidates := #[{ start := 6, stop := 8, text := "foo" }] }
        let rows := rowsOf (candidates "print(fo) x" 11 (some answer))
        saw (rows == #[("print(foo) x", some "foo", none)]) (repr rows).pretty },
    { name := "offsets count characters, not bytes"
      run := do
        let answer : Completion := { candidates := #[{ start := 2, stop := 3, text := "xyz" }] }
        let rows := rowsOf (candidates "éax" 3 (some answer))
        saw
            (rows == #[("éaxyz", some "xyz", none)] && charOffset "éax" 3 == 2 &&
              charOffset "éax" 0 == 0 &&
              charOffset "éax" 4 == 3)
            (repr rows).pretty },
    { name := "no answer, or an empty one, gives no candidate"
      run := do
        saw
            ((candidates "#ev" 3 none).isEmpty &&
              (candidates "#ev" 3 (some { candidates := #[] })).isEmpty)
            "none" },
    { name :=
        "the static triggers are exactly the 32 ASCII punctuation characters: /, . and # among them, and no letter, digit or space"
      run := do
        let expected :=
          (List.range 128).filterMap fun code =>
            let char := Char.ofNat code
            if 32 < code && code < 127 && !char.isAlphanum then some char else none
        saw
            (triggerCharacters.length == 32 && triggerCharacters.all expected.contains &&
              expected.all triggerCharacters.contains &&
              ['/', '.', '#'].all triggerCharacters.contains &&
              !triggerCharacters.any (fun char => char.isAlphanum || char == ' '))
            (String.ofList triggerCharacters) },
    { name :=
        "the source answers from the region's start to the cursor on a key and on a backend trigger inside the region of an open session, and none on another punctuation, on a pause, before the region or with the session not open"
      run := do
        let region : Option Editor.Completion.Region :=
          some { start := 4, stop := 6, sources := [.source sourceName] }
        saw
            (regionAt? 4 6 .key #['/'] true == region &&
              regionAt? 4 6 (.trigger '/') #['/'] true == region &&
              regionAt? 4 4 .key #[] true ==
                some { start := 4, stop := 4, sources := [.source sourceName] } &&
              regionAt? 4 6 (.trigger '.') #['/'] true == none &&
              regionAt? 4 6 (.pause 240) #['/'] true == none &&
              regionAt? 4 3 .key #['/'] true == none &&
              regionAt? 4 6 .key #['/'] false == none)
            "regions" },
    { name := "the ask job's arguments read back as the ask, and others are refused"
      run := do
        let ask : Ask :=
          { number := 2, backend := "fake-agent", session := 1, view := 3, index := 0
            generation := 7, text := "/r é", offset := 3 }
        saw
            (askOf? (askArguments ask) == some ask && askOf? [] == none &&
              askOf? (askArguments ask ++ [.nat 0]) == none)
            (repr (askArguments ask)).pretty },
    { name :=
        "the names: at-point source repl, source repl of category repl, jobs repl-complete and repl-ask"
      run := do
        saw
            (atPointName == "repl" && sourceName == "repl" && category == "repl" &&
              jobName == "repl-complete" &&
              askJob == "repl-ask" &&
              source.name == "repl" &&
              (source.later.map (·.job)) == some "repl-complete")
            "names" }]

end ReplTest
