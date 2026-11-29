import Acp.Conversation.History
import AcpTest.Check

/-!
# Model tests: `Acp/Conversation/History.lean`

`historyChecks`: a session's history of sent prompts and the walk through
it from the input region. The history is the conversation's prompt items,
oldest first, consecutive duplicates collapsed; previous shows the newest
then each earlier one (agent-chat-interface phase 8's **criterion 1**),
next the next newer one (**criterion 2**), and next past the newest puts
back the region's text from before the walk (**criterion 3**). A walk is
live only while its count of sent prompts and its shown text are the
conversation's and the region's, so an edit, a send or a resent duplicate
begins the walk again; and a walk's tree reads back as the walk. The test
driver's root, `AcpTest/Model.lean`, runs them.
-/

namespace AcpTest

open Acp.Conversation
open Acp.Conversation.History

/-- The items of a conversation that sent `texts`, in order. -/
private def sentItems (texts : List String) : Array Item :=
  texts.toArray.map (Item.prompt · none)

/-- Presses previous `times` times from `held` over `region`, each press fed
the region the one before showed; the last step and the walk held. -/
private def pressPrevious (items : Array Item) (times : Nat) (held : Option Walk)
    (region : String) : List Step × Option Walk × String :=
  (List.range times).foldl
    (fun (steps, held, region) _ =>
      match previous 1 items held region with
      | step@(.show text walk) => (steps ++ [step], walk, text)
      | step => (steps ++ [step], held, region))
    ([], held, region)

/-- Presses next `times` times, as `pressPrevious` does previous. -/
private def pressNext (items : Array Item) (times : Nat) (held : Option Walk) (region : String) :
    List Step × Option Walk × String :=
  (List.range times).foldl
    (fun (steps, held, region) _ =>
      match next items held region with
      | step@(.show text walk) => (steps ++ [step], walk, text)
      | step => (steps ++ [step], held, region))
    ([], held, region)

private def shownTexts (steps : List Step) : List (Option String) :=
  steps.map fun
    | .show text _ => some text
    | _ => none

private def three : Array Item :=
  sentItems ["first", "second", "third"]

/-- The checks of the history and its walk. -/
def historyChecks : List Check :=
  [{  name :=
        "the history is the conversation's prompts, oldest first: not its messages, notes or replayed user messages"
      run := do
        let items : Array Item :=
          #[.userMessage none "replayed", .prompt "one" (some 1), .message none "reply",
            .note "a note", .prompt "two" none]
        saw (entries items == #["one", "two"]) s!"{entries items}" },
    { name :=
        "consecutive duplicate prompts are one entry, and prompts repeated apart are kept where they were sent"
      run := do
        let items := sentItems ["a", "a", "b", "a"]
        saw (entries items == #["a", "b", "a"]) s!"{entries items}" },
    { name :=
        "previous shows the newest prompt, then each earlier one, and at the oldest is refused with the walk unchanged"
      run := do
        let (steps, held, region) := pressPrevious three 4 none "draft"
        let empty := previous 1 #[] none "draft"
        saw
            (shownTexts steps == [some "third", some "second", some "first", none] &&
              steps.getLast? == some .noEarlier &&
              region == "first" &&
              held.map (·.back) == some 3 &&
              held.map (·.draft) == some "draft" &&
              empty == .noEarlier)
            s!"{repr steps}" },
    { name := "next shows the next newer prompt"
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
        "a walk whose shown text is not the region, or whose count is not the history's size, is no walk"
      run := do
        let (_, held, _) := pressPrevious three 2 none "draft"
        -- the region was edited
        let editedPrevious := previous 1 three held "second edited"
        let editedNext := next three held "second edited"
        -- a prompt was sent since
        let longer := three.push (.prompt "fourth" none)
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
        "a walk whose history gained a resent duplicate of its newest prompt is no walk, though the entries are the same"
      run := do
        let (_, held, region) := pressPrevious three 1 none "draft"
        let resent := three.push (.prompt "third" none)
        let again := previous 1 resent held region
        let past := next resent held region
        saw
            (entries resent == entries three &&
              (match again with
              | .show "third" (some walk) => walk.back == 1 && walk.draft == "third"
              | _ => false) &&
              past == .noNewer)
            s!"{repr again}" },
    { name := "a walk's tree reads back as the walk"
      run := do
        let walk : Walk :=
          { number := 4, count := 7, back := 2, draft := "line\nzwei ü", shown := "é" }
        saw (Walk.decode walk.encode == some walk && Walk.decode (.nat 1) == none)
            s!"{repr walk}" }]

end AcpTest
