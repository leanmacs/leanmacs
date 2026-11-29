import Editor.Extension
import Editor.Test.Driver
import Editor.Test.Hosted
import Editor.Test.Shell
import Editor.Test.Workspace
import TransientApi
import VcApi
import VcApiTest.Fake
import VersionControl.Compiled
import VersionControl.StashTransient
import VersionControlTest.Check
import VersionControlTest.Support.VersionControl
import VersionControlTest.VersionControl.BranchTransient
import VersionControlTest.VersionControl.RemoteTransient
import VersionControlTest.VersionControl.Stash
import VersionControlTest.VersionControl.Status

/-!
# Model tests: `VersionControl/StashTransient.lean`

The model tests of the stash transient: `stashTransientChecks`. The test
driver's root, `VersionControlTest/Model.lean`, runs them; its module doc
says what each shows. The transient is opened from the status buffer with
`transient-api`'s fake (`TransientApiTest.fake`), which captures the status
buffer's window's keys and runs a suffix there, so no implementation
package is imported; the driver (`stashStart`) and its repository
(`stashedRepository`, two stashes, a staged, an unstaged and an untracked
file) are the support's, shared with the stash job's and the Stashes
section's checks.
-/

namespace VersionControlTest

open Editor
open Editor.Test

/-- The keys that put the cursor at the start of the row `row`, for the rows
0 to 10 (`C-r 0` to `C-r 9`, and `C-r t`). -/
def rowKeys (row : Nat) : String :=
  if row == 10 then "C-r t" else s!"C-r {row}"

/-- The checks of the stash transient (`VersionControl/StashTransient.lean`)
on the status buffer's driver with `transient-api`'s fake, and of its pure
helpers. -/
def stashTransientChecks : List Check :=
  let (id0, id1) := stashIds
  let reads : Array Process.Command :=
    #[gitRun VersionControl.Git.stashRefArguments, gitRun VersionControl.Git.stashListArguments]
  let saves : Array VersionControl.StashSpec :=
    #[{ message := "wip" }, { scope := .index }, { scope := .worktree },
      { includeUntracked := true }]
  let saving (keys answer : String) (spec : VersionControl.StashSpec) (said entry : String) :
    Check :=
    { name :=
        s!"criterion 9: in vc-status, {keys} answered {answer.quote} sends {repr (stashRun (.save spec)).arguments} alone of the four saves, says it is done, and the Stashes section gains the entry"
      run :=
        match stashStart (after := afterStash (.save spec)) with
        | none => pure false
        | some start =>
          let asked := settledAfter start keys
          let done := answered asked answer
          let since := startedSince asked done
          let before := (namedText start statusBufferName).getD ""
          let after := (namedText done statusBufferName).getD ""
          saw
            (promptLabel asked == some "Stash message: " && startedSince start asked == #[] &&
              since[0]? == some (stashRun (.save spec)) &&
              saves.all (fun other => other == spec || !since.contains (stashRun (.save other))) &&
              echoOf done ==
                some s!"{(VersionControl.StashScope.commandName spec.scope)}: {said}" &&
              before.contains "Stashes (2)\n" &&
              after.contains s!"Stashes (3)\n  stash@\{0} {entry}\n" &&
              (statusRecordOf done).stashes.size == 3)
            s!"{repr since} {repr after} {echoOf done}" }
  [saving "C-c z z" "wip" { message := "wip" } "stashed the index and the working tree"
      "On main: wip",
    saving "C-c z i" "" { scope := .index } "stashed the index" "WIP on main: l1 l1",
    saving "C-c z w" "" { scope := .worktree } "stashed the working tree" "WIP on main: l1 l1",
    saving "C-c z - u z" "" { includeUntracked := true }
      "stashed the index and the working tree, untracked files too" "WIP on main: l1 l1",
    { name :=
        "opening the stash transient runs no git; index-only with untracked files is said before anything starts; a clean record says no local changes to save, and an unborn one has no commit yet, each asking nothing"
      run :=
        match stashStart, stashStart remoteRepository, stashStart unbornRepository with
        | some start, some clean, some unborn =>
          let opened := settledAfter start "C-c z"
          let invalid := settledAfter start "C-c z - u i"
          let nothing := settledAfter clean "C-c z z"
          let staged := settledAfter clean "C-c z i"
          let noCommit := settledAfter unborn "C-c z z"
          saw
            (openTransient opened == some VersionControl.stashTransientName &&
              startedSince start opened == #[] &&
              echoOf invalid ==
                some "vc-stash-index: an index-only stash takes no untracked files" &&
              promptLabel invalid == none &&
              startedSince start invalid == #[] &&
              echoOf nothing == some "vc-stash-both: no local changes to save" &&
              promptLabel nothing == none &&
              echoOf staged == some "vc-stash-index: no local changes to save" &&
              echoOf noCommit == some "vc-stash-both: r@main has no commit yet" &&
              promptLabel noCommit == none &&
              startedSince unborn noCommit == #[])
            s!"{echoOf invalid} {echoOf nothing} {echoOf noCommit}"
        | _, _, _ => pure false },
    { name :=
        "criterion 5: in vc-status, drop on the stash@{1} row asks Drop stash@{1}? and drops nothing yet; drop on a file row says there is no stash on this line and asks nothing"
      run :=
        match stashStart with
        | none => pure false
        | some start =>
          let text := (namedText start statusBufferName).getD ""
          match rowOf text "  stash@{1} On main: one", rowOf text "  modified: b.txt" with
          | some row, some fileRow =>
            let asked := settledAfter start s!"{rowKeys row} C-c z k"
            let onFile := settledAfter start s!"{rowKeys fileRow} C-c z k"
            saw
              (promptLabel asked == some "Drop stash@{1}? (y or n) " &&
                !(startedSince start asked).any (·.arguments[1]? == some "drop") &&
                echoOf onFile == some "vc-stash-drop: no stash on this line" &&
                promptLabel onFile == none &&
                startedSince start onFile == #[])
              s!"{promptLabel asked} {echoOf onFile}"
          | _, _ => saw false s!"{repr text}" },
    { name :=
        "criterion 6: accepting the drop question sends the stash list's two reads then a drop of stash@{1}, says it, and the Stashes section and the record no longer list it"
      run :=
        match stashStart (after := afterStash (.drop ⟨1, id1⟩)) with
        | none => pure false
        | some start =>
          let text := (namedText start statusBufferName).getD ""
          match rowOf text "  stash@{1} On main: one" with
          | none => saw false s!"{repr text}"
          | some row =>
            let asked := settledAfter start s!"{rowKeys row} C-c z k"
            let done := answered asked "y"
            let since := startedSince asked done
            let after := (namedText done statusBufferName).getD ""
            let ids := (statusRecordOf done).stashes.map (·.id)
            saw
              (since.extract 0 3 == reads.push (stashRun (.drop ⟨1, id1⟩)) &&
                echoOf done == some "vc-stash-drop: dropped stash@{1}" &&
                after.contains "Stashes (1)\n  stash@{0} On main: two\n" &&
                !after.contains "On main: one" &&
                ids == #[id0])
              s!"{repr since} {repr after} {echoOf done}" },
    { name :=
        "criterion 7: declining the drop question sends no drop, says nothing was dropped, and both stashes stay listed"
      run :=
        match stashStart with
        | none => pure false
        | some start =>
          let text := (namedText start statusBufferName).getD ""
          match rowOf text "  stash@{1} On main: one" with
          | none => saw false s!"{repr text}"
          | some row =>
            let asked := settledAfter start s!"{rowKeys row} C-c z k"
            let declined := answered asked "n"
            let after := (namedText declined statusBufferName).getD ""
            saw
              (echoOf declined == some "vc-stash-drop: nothing dropped" &&
                startedSince asked declined == #[] &&
                after.contains stashesBlock &&
                (statusRecordOf declined).stashes == stashedRepository.stashes)
              s!"{repr after} {echoOf declined}" },
    { name :=
        "apply and pop on the stash@{1} row each send the stash list's two reads then their command at once, said; the pop's re-read no longer lists the stash"
      run :=
        match stashStart (after := afterStash (.apply ⟨1, id1⟩)),
          stashStart (after := afterStash (.pop ⟨1, id1⟩)) with
        | some start, some popStart =>
          let text := (namedText start statusBufferName).getD ""
          match rowOf text "  stash@{1} On main: one" with
          | none => saw false s!"{repr text}"
          | some row =>
            let applied := settledAfter start s!"{rowKeys row} C-c z a"
            let popped := settledAfter popStart s!"{rowKeys row} C-c z p"
            let after := (namedText popped statusBufferName).getD ""
            saw
              ((startedSince start applied).extract 0 3 ==
                  reads.push (stashRun (.apply ⟨1, id1⟩)) &&
                echoOf applied == some "vc-stash-apply: applied stash@{1}" &&
                (startedSince popStart popped).extract 0 3 ==
                  reads.push (stashRun (.pop ⟨1, id1⟩)) &&
                echoOf popped == some "vc-stash-pop: popped stash@{1}" &&
                after.contains "Stashes (1)\n  stash@{0} On main: two\n" &&
                after.contains "  modified: src/a.lean\n")
              s!"{echoOf applied} {echoOf popped} {repr after}"
        | _, _ => pure false },
    { name :=
        "nothing to save is no file with a staged or unstaged change or a conflict and no untracked file asked for; index-only with nothing staged is no staged changes; a save's done names its scope and untracked files"
      run :=
        pure <|
          let file (path : String) (state : VersionControl.FileState) : VersionControl.FileStatus :=
            { path, state }
          let untracked := #[file "n.txt" .untracked]
          let unstaged := #[file "b.txt" (.changed none (some .modified))]
          let conflicted := #[file "c.txt" (.conflicted .bothModified)]
          VersionControl.StashView.nothingToSave? {} #[] == some "no local changes to save" &&
            VersionControl.StashView.nothingToSave? {} untracked ==
              some "no local changes to save" &&
            VersionControl.StashView.nothingToSave? { includeUntracked := true } untracked ==
              none &&
            VersionControl.StashView.nothingToSave? { scope := .index } unstaged ==
              some "no staged changes to save" &&
            VersionControl.StashView.nothingToSave? { scope := .worktree } unstaged == none &&
            VersionControl.StashView.nothingToSave? {} conflicted == none &&
            VersionControl.StashView.savedSaid { scope := .worktree, includeUntracked := true } ==
              "stashed the working tree, untracked files too" },
    { name := "the transient at the point is stashTransient, with nothing wrong, on the mode's z"
      run :=
        pure <|
          let registry := hostedRegistry #[VersionControl.package]
          hostedAsked registry
                (Extension.named TransientApi.Transient (·.name)
                  VersionControl.stashTransient.name) ==
              some (some VersionControl.stashTransient) &&
            VersionControl.stashTransient.problem? == none &&
            VersionControl.mode.locals.contains ("z", VersionControl.stashTransientName) }]

end VersionControlTest
