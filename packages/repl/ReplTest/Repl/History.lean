import Repl.History
import ReplTest.Check

/-!
# Model tests: `Repl/History.lean`

`historyChecks`: a backend's history of sent inputs and the walk through it
from the input region. The walk's rules are the agent conversation's
(`AcpTest.historyChecks`) over a stored history: previous shows the newest
input then each earlier one, next the next newer one, and next past the
newest puts back the region's text from before the walk; a walk is live
only while its count of sends and its shown text are the history's and the
region's, so an edit or a send begins the walk again, a resent duplicate
too, though it collapses into one entry. The history keeps its inputs
oldest first, consecutive duplicates collapsed, capped with the oldest
dropped; and the store's tree reads back as the history, a malformed one
refused, as a walk's tree reads back as the walk. The test driver's root,
`ReplTest/Model.lean`, runs them.
-/

namespace ReplTest

open Repl.History

/-- The history of a backend that was sent `texts`, in order. -/
private def sentEntries (texts : List String) : Entries :=
  texts.foldl Entries.push {}

/-- Presses previous `times` times from `held` over `region`, each press fed
the region the one before showed; the steps, the walk held and the region. -/
private def pressPrevious (entries : Entries) (times : Nat) (held : Option Walk) (region : String) :
    List Step × Option Walk × String :=
  (List.range times).foldl
    (fun (steps, held, region) _ =>
      match previous 1 entries held region with
      | step@(.show text walk) => (steps ++ [step], walk, text)
      | step => (steps ++ [step], held, region))
    ([], held, region)

/-- Presses next `times` times, as `pressPrevious` does previous. -/
private def pressNext (entries : Entries) (times : Nat) (held : Option Walk) (region : String) :
    List Step × Option Walk × String :=
  (List.range times).foldl
    (fun (steps, held, region) _ =>
      match next entries held region with
      | step@(.show text walk) => (steps ++ [step], walk, text)
      | step => (steps ++ [step], held, region))
    ([], held, region)

private def shownTexts (steps : List Step) : List (Option String) :=
  steps.map fun
    | .show text _ => some text
    | _ => none

private def three : Entries :=
  sentEntries ["first", "second", "third"]

/-- The checks of the history and its walk. -/
def historyChecks : List Check :=
  [{  name := "the history keeps the inputs sent, oldest first, and counts every send"
      run := do
        saw (three.lines == #["first", "second", "third"] && three.sent == 3) s!"{repr three}" },
    { name :=
        "consecutive duplicate inputs are one entry, and inputs repeated apart are kept where they were sent"
      run := do
        let entries := sentEntries ["a", "a", "b", "a"]
        saw (entries.lines == #["a", "b", "a"] && entries.sent == 4) s!"{repr entries}" },
    { name := "the history is capped, the oldest dropped"
      run := do
        let entries :=
          (List.range (historyLimit + 2)).foldl (fun (held : Entries) i => held.push s!"{i}") {}
        let small := sentEntries ["a", "b", "c", "d"] |>.push "e" (limit := 3)
        saw
            (entries.lines.size == historyLimit && entries.lines[0]? == some "2" &&
              entries.lines.back? == some s!"{historyLimit + 1}" &&
              entries.sent == historyLimit + 2 &&
              small.lines == #["c", "d", "e"])
            s!"{entries.lines.size} {entries.lines[0]?} {repr small}" },
    { name :=
        "previous shows the newest input, then each earlier one, and at the oldest is refused with the walk unchanged"
      run := do
        let (steps, held, region) := pressPrevious three 4 none "draft"
        let empty := previous 1 ({} : Entries) none "draft"
        saw
            (shownTexts steps == [some "third", some "second", some "first", none] &&
              steps.getLast? == some .noEarlier &&
              region == "first" &&
              held.map (·.back) == some 3 &&
              held.map (·.draft) == some "draft" &&
              empty == .noEarlier)
            s!"{repr steps}" },
    { name := "next shows the next newer input"
      run := do
        let (_, held, region) := pressPrevious three 3 none "draft"
        let (steps, _, _) := pressNext three 2 held region
        saw (shownTexts steps == [some "second", some "third"]) s!"{repr steps}" },
    { name :=
        "next past the newest restores the draft and ends the walk, and next with no walk is refused"
      run := do
        let (_, held, region) := pressPrevious three 1 none "draft"
        let past := next three held region
        let none' := next three none "draft"
        let property :=
          ["", "half typed\nrow"].all fun draft =>
            (List.range 3).all fun i =>
              let k := i + 1
              let (_, held, region) := pressPrevious three k none draft
              let (steps, _, _) := pressNext three k held region
              steps.getLast? == some (.show draft none)
        saw (past == .show "draft" none && none' == .noNewer && property) s!"{repr past}" },
    { name :=
        "a walk ended by an edit or by a send is no walk: the edited region becomes the next walk's draft"
      run := do
        let (_, held, _) := pressPrevious three 2 none "draft"
        -- the region was edited
        let editedPrevious := previous 1 three held "second edited"
        let editedNext := next three held "second edited"
        -- an input was sent since
        let longer := three.push "fourth"
        let sentPrevious := previous 1 longer held "second"
        let sentNext := next longer held "second"
        let fresh :=
          match editedPrevious, sentPrevious with
          | .show "third" (some edited), .show "fourth" (some sent) =>
            edited.back == 1 && edited.draft == "second edited" && sent.back == 1 &&
              sent.draft == "second"
          | _, _ => false
        saw (fresh && editedNext == .noNewer && sentNext == .noNewer)
            s!"{repr editedPrevious} {repr sentPrevious}" },
    { name :=
        "a resent duplicate of the newest input collapses into one entry but still ends a live walk"
      run := do
        let (_, held, region) := pressPrevious three 1 none "draft"
        let resent := three.push "third"
        let again := previous 1 resent held region
        let past := next resent held region
        saw
            (resent.lines == three.lines && resent.sent == 4 &&
              (match again with
              | .show "third" (some walk) => walk.back == 1 && walk.draft == "third"
              | _ => false) &&
              past == .noNewer)
            s!"{repr again}" },
    { name :=
        "the history store's tree reads back as every backend's history, a malformed tree is refused, and one backend's sends leave another's alone"
      run := do
        let all :=
          recorded (recorded (recorded #[] "fake-lean" "1 + 1") "fake-agent" "hi") "fake-lean" "2"
        let tree := historyStore.encode all
        saw
            (historyStore.decode tree == some all &&
              entriesOf all "fake-lean" == sentEntries ["1 + 1", "2"] &&
              entriesOf all "fake-agent" == sentEntries ["hi"] &&
              entriesOf all "nobody" == ({} : Entries) &&
              historyStore.decode (.list [.list [.str "x", .nat 1]]) == none &&
              historyStore.decode (.nat 1) == none &&
              historyStore.name == "repl-history")
            s!"{repr all}" },
    { name := "a walk's tree reads back as the walk"
      run := do
        let walk : Walk :=
          { number := 4, count := 7, back := 2, draft := "line\nzwei ü", shown := "é" }
        saw
            (Walk.decode walk.encode == some walk && Walk.decode (.nat 1) == none &&
              walkStore.decode (walkStore.encode #[walk]) == some #[walk] &&
              walkStore.name == "repl-walk")
            s!"{repr walk}" }]

end ReplTest
