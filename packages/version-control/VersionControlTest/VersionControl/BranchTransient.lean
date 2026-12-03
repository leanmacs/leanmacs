import Editor.Extension
import Editor.Test.Driver
import Editor.Test.Hosted
import Editor.Test.Keys
import Editor.Test.Shell
import Editor.Test.Workspace
import TransientApi
import VcApi
import VcApiTest.Fake
import VersionControl.BranchTransient
import VersionControl.Compiled
import VersionControlTest.Check
import VersionControlTest.Support.VersionControl
import VersionControlTest.VersionControl.Branch
import VersionControlTest.VersionControl.Remote
import VersionControlTest.VersionControl.RemoteTransient
import VersionControlTest.VersionControl.Status

/-!
# Model tests: `VersionControl/BranchTransient.lean`

The model tests of the branch transient: `branchTransientChecks`. The test
driver's root, `VersionControlTest/Model.lean`, runs them; its module doc
says what each shows. The transient is opened from the status buffer with
`transient-api`'s fake (`TransientApiTest.fake`), which captures the status
buffer's window's keys and runs a suffix there, so no implementation
package is imported; the driver (`branchStart`) and its repository are the
support's, shared with the branch job's checks
(`VersionControlTest/VersionControl/Branch.lean`).
-/

namespace VersionControlTest

open Editor
open Editor.Test

/-- The candidates the prompt open in `driver` offers, as their texts. -/
def promptCandidates (driver : TestDriver) : Array String :=
  (driver.loop.state.prompt.map fun shown => shown.candidates.all.map (·.text)).getD #[]

/-- The candidates the prompt open in `driver` lists for its text, in the
listing's order, as their texts. -/
def promptListed (driver : TestDriver) : Array String :=
  (driver.loop.state.prompt.map fun shown => shown.candidates.listed.map (·.candidate.text)).getD
    #[]

/-- The label of the prompt open in `driver`, if one is. -/
def promptLabel (driver : TestDriver) : Option String :=
  driver.loop.state.prompt.map (·.label)

/-- `driver` once `answer` is typed into its prompt and accepted. -/
def answered (driver : TestDriver) (answer : String) : TestDriver :=
  settledOn driver ([.commit answer] ++ presses "C-p y")

/-- The command a branch write of `request` runs in `/r`, as the git
implementation runs it. -/
def branchRun (request : VersionControl.Request) : Process.Command :=
  match request with
  | .checkout target =>
    VersionControl.Git.worktreeCommand "git" "/r" (VersionControl.Git.checkoutArguments target)
  | .createBranch spec =>
    if spec.checkout then
      VersionControl.Git.worktreeCommand "git" "/r" (VersionControl.Git.createArguments spec)
    else VersionControl.Git.command "git" "/r" (VersionControl.Git.createArguments spec)
  | .renameBranch old new =>
    VersionControl.Git.command "git" "/r" (VersionControl.Git.renameArguments old new)
  | .deleteBranch spec =>
    VersionControl.Git.command "git" "/r"
      (VersionControl.Git.deleteBranchArguments spec.name spec.force)
  | .setUpstream branch upstream =>
    VersionControl.Git.command "git" "/r" (VersionControl.Git.setUpstreamArguments branch upstream)
  | _ => VersionControl.Git.command "git" "/r" #[]

/-- The world after `request`, for a driver: the command it runs and the
model's repository after it, from `branchRepository`. -/
def afterBranch (request : VersionControl.Request) :
    Option (Process.Command × VersionControl.Model.Repository) :=
  some (branchRun request, (VersionControl.Model.handle request branchRepository).2)

/-- The checks of the branch transient (`VersionControl/BranchTransient.lean`)
on the status buffer's driver with `transient-api`'s fake, and of its pure
helpers. -/
def branchTransientChecks : List Check :=
  let checkoutTopic : VersionControl.Request := .checkout (.branch "topic")
  let checkoutFeature : VersionControl.Request := .checkout (.remote ⟨"origin", "feature"⟩)
  [{  name :=
        "the branch transient computed from a record on main titles its group Configure Configure main; detached, it stays Configure"
      run :=
        pure <|
          let titles (t : TransientApi.Transient) : Array String := t.groups.map (·.title)
          titles (VersionControl.branchProvided { head := .branch "main" }) ==
              #["Checkout", "Create", "Do", "Configure main"] &&
            titles (VersionControl.branchProvided {}) ==
              #["Checkout", "Create", "Do", "Configure"] },
    { name :=
        "criterion 4: from a file buffer of /r whose status buffer was never opened, vc-branch-transient's Configure group names main once the repository read lands, its b offers exactly side, topic and origin/feature, and no status buffer is made"
      run :=
        match fileStart branchRepository with
        | none => pure false
        | some start =>
          let opened := (fedTo start (presses "C-v b")).1
          let landed := settledOn opened []
          let asked := settledAfter landed "b"
          let titles (driver : TestDriver) : Array String :=
            ((TransientApiTest.openedTransient? driver.loop.state).map fun t =>
                  t.groups.map (·.title)).getD
              #[]
          saw
            (titles opened == #["Checkout", "Create", "Do", "Configure"] &&
              titles landed == #["Checkout", "Create", "Do", "Configure main"] &&
              promptCandidates asked == #["side", "topic", "origin/feature"] &&
              namedText asked statusBufferName == none)
            s!"{repr (titles opened)} {repr (titles landed)} {repr (promptCandidates asked)}" },
    { name :=
        "criterion 2: in vc-status, b opens the transient and runs only the repository read; then checkout, topic picked, sends a checkout of topic, and the head line goes from on main to on topic"
      run :=
        match branchStart (after := afterBranch checkoutTopic) with
        | none => pure false
        | some start =>
          let opened := settledAfter start "C-c b"
          let asked := settledAfter opened "b"
          let done := answered asked "topic"
          let before := (namedText start statusBufferName).getD ""
          let after := (namedText done statusBufferName).getD ""
          let since := startedSince asked done
          saw
            (openTransient opened == some VersionControl.branchTransientName &&
              startedSince start opened == repositoryReadRuns &&
              promptLabel asked == some "Checkout: " &&
              since[0]? == some (branchRun checkoutTopic) &&
              before.startsWith "r@main: on main\n" &&
              after.startsWith "r@main: on topic\n" &&
              echoOf done == some "vc-branch-checkout: checked out topic")
            s!"{repr since} {repr before} {repr after} {echoOf done}" },
    { name :=
        "criterion 8: in vc-status, b then checkout offers exactly side, topic and origin/feature; typing feat narrows to origin/feature, which is put in the prompt and accepted, sending a checkout of the remote branch as a new local branch tracking it, and the head line names feature"
      run :=
        match branchStart (after := afterBranch checkoutFeature) with
        | none => pure false
        | some start =>
          let asked := settledAfter start "C-c b b"
          let narrowed := settledOn asked [.commit "feat"]
          let inserted := settledAfter narrowed "C-p i"
          let done := settledAfter inserted "C-p y"
          let since := startedSince asked done
          let after := (namedText done statusBufferName).getD ""
          saw
            (promptCandidates asked == #["side", "topic", "origin/feature"] &&
              promptListed narrowed == #["origin/feature"] &&
              since[0]? ==
                some
                  (VersionControl.Git.worktreeCommand "git" "/r"
                    #["switch", "--track", "-c", "feature", "refs/remotes/origin/feature"]) &&
              after.startsWith "r@main: on feature\n" &&
              echoOf done ==
                some "vc-branch-checkout: checked out feature, tracking origin/feature")
            s!"{repr (promptCandidates asked)} {repr (promptListed narrowed)} {repr since} {repr after} {echoOf done}" },
    { name :=
        "criterion 9: in vc-status, b then create with the cursor on a Recent commits row asks to create and check out a branch at that commit and sends a create-and-checkout at it; with the cursor on a file row it is at HEAD"
      run :=
        let dirty := VersionControlContract.writing branchRepository "n.txt" "new\n"
        match branchStart, branchStart dirty with
        | some start, some dirtyStart =>
          let text := (namedText start statusBufferName).getD ""
          let dirtyText := (namedText dirtyStart statusBufferName).getD ""
          match rowOf text "  head head", rowOf dirtyText "  n.txt" with
          | some row, some fileRow =>
            let asked := settledAfter start s!"C-r {row} C-c b c"
            let done := answered asked "new"
            let dirtyAsked := settledAfter dirtyStart s!"C-r {fileRow} C-c b c"
            let atHead := answered dirtyAsked "new"
            saw
              (promptLabel asked == some "Create and checkout branch at head: " &&
                (startedSince asked done)[0]? ==
                  some
                    (VersionControl.Git.worktreeCommand "git" "/r"
                      #["switch", "--no-track", "-c", "new", "head"]) &&
                echoOf done ==
                  some "vc-branch-create-checkout: created and checked out new at head" &&
                (startedSince dirtyAsked atHead)[0]? ==
                  some
                    (VersionControl.Git.worktreeCommand "git" "/r"
                      #["switch", "--no-track", "-c", "new", "HEAD"]))
              s!"{repr text} {promptLabel asked} {repr (startedSince asked done)} {repr (startedSince dirtyAsked atHead)}"
          | _, _ => saw false s!"{repr text} {repr dirtyText}"
        | _, _ => pure false },
    { name :=
        "criterion 7: in vc-status, b then delete, side picked and the question answered y, sends a delete without force; git refusing it as not fully merged asks whether to delete it anyway, and y sends a forced delete, said, after which the branches read no longer list side"
      run :=
        let unmerged :=
          refusedRun (branchRun (.deleteBranch { name := "side" })) 1 ""
            "error: the branch 'side' is not fully merged\n"
        match
          branchStart (extra := #[unmerged]) (after :=
            afterBranch (.deleteBranch { name := "side", force := true })) with
        | none => pure false
        | some start =>
          let asked := settledAfter start "C-c b k"
          let confirm := answered asked "side"
          let forceAsked := answered confirm "y"
          let done := answered forceAsked "y"
          let record := done.loop.state.workspaces.get VersionControl.statusStore (.local "/r")
          saw
            (promptLabel asked == some "Delete branch: " &&
              promptCandidates asked == #["side", "topic"] &&
              promptLabel confirm == some "Delete branch side? (y or n) " &&
              (startedSince confirm forceAsked)[0]? ==
                some (branchRun (.deleteBranch { name := "side" })) &&
              promptLabel forceAsked ==
                some "side is not fully merged; delete it anyway? (y or n) " &&
              (startedSince forceAsked done)[0]? ==
                some (branchRun (.deleteBranch { name := "side", force := true })) &&
              echoOf done == some "vc-branch-delete: deleted side" &&
              !(record.branches.map (·.name)).contains "side" &&
              (record.branches.map (·.name)).contains "topic")
            s!"{promptLabel confirm} {promptLabel forceAsked} {repr (startedSince confirm done)} {echoOf done} {repr record.branches}" },
    { name :=
        "a delete refused as not fully merged and then answered n deletes nothing, starts no forced delete, and side stays; a delete question answered n starts nothing"
      run :=
        let unmerged :=
          refusedRun (branchRun (.deleteBranch { name := "side" })) 1 ""
            "error: the branch 'side' is not fully merged\n"
        match branchStart (extra := #[unmerged]) with
        | none => pure false
        | some start =>
          let confirm := answered (settledAfter start "C-c b k") "side"
          let forceAsked := answered confirm "y"
          let declined := answered forceAsked "n"
          let notAsked := answered confirm "n"
          let record := declined.loop.state.workspaces.get VersionControl.statusStore (.local "/r")
          saw
            (echoOf declined == some "vc-branch-delete: nothing deleted" &&
              !(startedSince forceAsked declined).contains
                  (branchRun (.deleteBranch { name := "side", force := true })) &&
              (record.branches.map (·.name)).contains "side" &&
              echoOf notAsked == some "vc-branch-delete: nothing deleted" &&
              startedSince confirm notAsked == #[])
            s!"{echoOf declined} {echoOf notAsked} {repr (startedSince confirm notAsked)}" },
    { name :=
        "rename asks Rename branch: with every local branch, then Rename side to:, and sends git branch -m side side2, said"
      run :=
        match branchStart with
        | none => pure false
        | some start =>
          let asked := settledAfter start "C-c b m"
          let second := answered asked "side"
          let done := answered second "side2"
          saw
            (promptLabel asked == some "Rename branch: " &&
              promptCandidates asked == #["main", "side", "topic"] &&
              promptLabel second == some "Rename side to: " &&
              (startedSince second done)[0]? == some (branchRun (.renameBranch "side" "side2")) &&
              echoOf done == some "vc-branch-rename: renamed side to side2")
            s!"{promptLabel second} {repr (startedSince second done)} {echoOf done}" },
    { name :=
        "set upstream asks Set upstream of main to: with every remote-tracking branch and the other local branches, and sends the remote-tracking branch's full ref, or a local branch's"
      run :=
        match branchStart with
        | none => pure false
        | some start =>
          let asked := settledAfter start "C-c b u"
          let remote := answered asked "origin/feature"
          let local_ := answered asked "topic"
          saw
            (promptLabel asked == some "Set upstream of main to: " &&
              promptCandidates asked ==
                #["mirror/main", "origin/feature", "origin/main", "side", "topic"] &&
              (startedSince asked remote)[0]? ==
                some (branchRun (.setUpstream "main" ⟨"origin", "feature"⟩)) &&
              echoOf remote == some "vc-branch-set-upstream: main tracks origin/feature" &&
              (startedSince asked local_)[0]? ==
                some (branchRun (.setUpstream "main" ⟨".", "topic"⟩)))
            s!"{repr (promptCandidates asked)} {repr (startedSince asked remote)} {echoOf remote}" },
    { name :=
        "create without checkout asks Create branch at HEAD: off a commit row and sends git branch --no-track new HEAD"
      run :=
        match branchStart with
        | none => pure false
        | some start =>
          let asked := settledAfter start "C-r 0 C-c b n"
          let done := answered asked "new"
          saw
            (promptLabel asked == some "Create branch at HEAD: " &&
              (startedSince asked done)[0]? == some (branchRun (.createBranch { name := "new" })) &&
              echoOf done == some "vc-branch-create: created new at HEAD")
            s!"{promptLabel asked} {repr (startedSince asked done)} {echoOf done}" },
    { name :=
        "create and create-and-checkout on an unborn branch say it has no commit yet, ask nothing and start nothing"
      run :=
        match branchStart unbornRepository with
        | none => pure false
        | some start =>
          let opened := settledAfter start "C-c b"
          let created := settledAfter opened "n"
          let checkedOut := settledAfter opened "c"
          saw
            (echoOf created == some "vc-branch-create: r@main has no commit yet" &&
              promptLabel created == none &&
              startedSince opened created == #[] &&
              echoOf checkedOut == some "vc-branch-create-checkout: r@main has no commit yet" &&
              promptLabel checkedOut == none &&
              startedSince opened checkedOut == #[])
            s!"{echoOf created} {promptLabel created} {repr (startedSince opened created)} {echoOf checkedOut} {promptLabel checkedOut} {repr (startedSince opened checkedOut)}" },
    { name :=
        "an empty answer says nothing picked and starts nothing; an answer naming no branch is said and starts nothing; set upstream of a detached HEAD is said and asks nothing"
      run :=
        match branchStart, branchStart { branchRepository with head := .detached } with
        | some start, some detached =>
          let asked := settledAfter start "C-c b b"
          let empty := settledAfter asked "C-p y"
          let unknown := answered asked "nope"
          let upstreamAsked := settledAfter start "C-c b u"
          let nowhere := answered upstreamAsked "nowhere/x"
          let refused := settledAfter detached "C-c b u"
          saw
            (echoOf empty == some "vc-branch-checkout: nothing picked" &&
              startedSince asked empty == #[] &&
              echoOf unknown == some "vc-branch-checkout: no branch nope" &&
              startedSince asked unknown == #[] &&
              echoOf nowhere == some "vc-branch-set-upstream: nowhere/x names no branch" &&
              startedSince upstreamAsked nowhere == #[] &&
              (echoOf refused).any
                (fun said =>
                  said.startsWith "vc-branch-set-upstream: " && said.endsWith " is detached") &&
              promptLabel refused == none)
            s!"{echoOf empty} {echoOf unknown} {echoOf nowhere} {echoOf refused}"
        | _, _ => pure false },
    { name :=
        "the checkout candidates are the local branches but the checked-out one, then each remote-only branch; a target is a local branch, else a listed remote branch; the upstream candidates are every remote-tracking branch, then the other local branches, a local one read with ."
      run :=
        pure <|
          let record : VersionControl.StatusRecord :=
            { head := .branch "main"
              branches := #[{ name := "main" }, { name := "origin/x" }, { name := "side" }]
              remotes :=
                #[{ name := "origin", branches := #["feature", "main"] },
                  { name := "up", branches := #["side"] }] }
          VersionControl.checkoutCandidates record == #["origin/x", "side", "origin/feature"] &&
            VersionControl.checkoutTarget? record "side" == some (.branch "side") &&
            VersionControl.checkoutTarget? record "origin/x" == some (.branch "origin/x") &&
            VersionControl.checkoutTarget? record "origin/feature" ==
              some (.remote ⟨"origin", "feature"⟩) &&
            VersionControl.checkoutTarget? record "origin/nope" == none &&
            VersionControl.checkoutTarget? record "nope" == none &&
            VersionControl.upstreamCandidates record ==
              #["origin/feature", "origin/main", "up/side", "origin/x", "side"] &&
            VersionControl.upstreamTarget? record "origin/main" == some ⟨"origin", "main"⟩ &&
            VersionControl.upstreamTarget? record "side" == some ⟨".", "side"⟩ &&
            VersionControl.upstreamTarget? record "nope" == none &&
            [VersionControl.BranchStep.checkout, .create "abc" true, .create "HEAD" false,
                  .renameFrom, .renameTo "old", .delete, .deleteConfirm "side",
                  .upstream "main"].all
              (fun step => VersionControl.BranchStep.ofArguments? step.arguments == some step) },
    { name :=
        "the transient at the point is branchTransient, naming its provider, registered under its name, with nothing wrong, on the mode's b"
      run :=
        pure <|
          let registry := hostedRegistry #[VersionControl.package]
          hostedAsked registry
                (Extension.named TransientApi.Transient (·.name)
                  VersionControl.branchTransient.name) ==
              some
                (some
                  { VersionControl.branchTransient with
                    provider := some VersionControl.branchTransientName }) &&
            hostedAsked registry
                ((·.map (·.name)) <$>
                  Extension.named TransientApi.Provider (·.name)
                    VersionControl.branchTransientName) ==
              some (some VersionControl.branchTransientName) &&
            VersionControl.branchTransient.problem? == none &&
            VersionControl.mode.locals.contains ("b", VersionControl.branchTransientName) }]

end VersionControlTest
