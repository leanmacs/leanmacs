import Editor.Test.Driver
import Editor.Test.Shell
import Editor.Test.Workspace
import VcApi
import VersionControl.Branch
import VersionControl.Git
import VersionControl.RemoteTransient
import VersionControlTest.Check
import VersionControlTest.Support.Git
import VersionControlTest.Support.VersionControl
import VersionControlTest.VersionControl.Remote
import VersionControlTest.VersionControl.RemoteTransient

/-!
# Model tests: `VersionControl/Branch.lean`

The model tests of the branch job: `branchJobChecks`. The test driver's
root, `VersionControlTest/Model.lean`, runs them; its module doc says what
each shows. The job is started by a command of the checks' own,
`start-branch`, from the status buffer, on the support's driver
(`branchStart`), with git's refusals scripted ahead of its successes; the
branch transient's checks start it through its commands
(`VersionControlTest/VersionControl/BranchTransient.lean`).
-/

namespace VersionControlTest

open Editor
open Editor.Test

/-- The name of the output buffer of a refused branch write in `/r`. -/
def branchOutputBuffer : String :=
  "*vc-branch-output: r@main*"

/-- The binding `key` that starts the branch job with `request`, spoken for by
`name`, success saying `done` (`start-branch`). -/
def startingBranch (key name done : String) (request : VersionControl.Request) :
    String × Invocation :=
  (key,
    { command := "start-branch"
      arguments := [.str name, .str done] ++ (request.branchArguments.getD []) })

/-- The keys of the branch job's checks: the transient checks' keys, with
`C-b t` starting a checkout of `topic`, `C-b n` a create of `new` at `head`
not checked out and `C-b k` a delete of `side` without force, each through
`start-branch`, which starts the branch job from the status buffer's
workspace with its arguments' name, success and request. -/
def branchJobKeys : Loop.Keys TestScheme.scheme :=
  transientKeysWith
    [startingBranch "C-b t" "vc-branch-checkout" "checked out topic" (.checkout (.branch "topic")),
      startingBranch "C-b n" "vc-branch-create" "created new at head"
        (.createBranch { name := "new", start := "head" }),
      startingBranch "C-b k" "vc-branch-delete" "deleted side" (.deleteBranch { name := "side" })]
    [("start-branch", fun call => do
        if let .str name :: .str done :: rest := call.arguments then
          if let some request := VersionControl.Request.branchSplit? rest then
            if let some (read, _)← VersionControl.remoteGate name call then
              VersionControl.startBranch name { read, request, name, done }
        return none)]

/-- The command a checkout of `topic` runs in `/r`. -/
def checkoutTopicRun : Process.Command :=
  VersionControl.Git.worktreeCommand "git" "/r"
    (VersionControl.Git.checkoutArguments (.branch "topic"))

/-- What git says of a checkout of `topic` over a changed `src/a.lean`. -/
def overwrittenSaid : String :=
  "error: Your local changes to the following files would be overwritten by checkout:\n" ++
    "\tsrc/a.lean\nPlease commit your changes or stash them before you switch branches.\nAborting\n"

/-- The checks of the branch job (`VersionControl/Branch.lean`): its order's
arguments, what a success and each refusal come to, its output buffer, and
the read after it. -/
def branchJobChecks : List Check :=
  let buffers (driver : TestDriver) (lead : String) : Nat :=
    ((driver.loop.state.buffers.filterMap id).filter (·.name.startsWith lead)).size
  let refused := refusedRun checkoutTopicRun 1 "" overwrittenSaid
  let checkedOut := (VersionControl.Model.handle (.checkout (.branch "topic")) branchRepository).2
  [{  name :=
        "a branch order round-trips through its job arguments for each branch write, a checkout of a local and of a remote branch, a create with and without checkout, a rename, a delete with and without force and a set upstream; another request has no branch arguments"
      run :=
        pure <|
          let read : VersionControl.ReadOrder :=
            { root := "/r", git := "git", label := "r@main", view := ⟨2⟩, shows := false }
          let requests : List VersionControl.Request :=
            [.checkout (.branch "topic"), .checkout (.remote ⟨"origin", "feature/x"⟩),
              .createBranch { name := "new", start := "abc", checkout := true },
              .createBranch { name := "new" }, .renameBranch "side" "side2",
              .deleteBranch { name := "side" }, .deleteBranch { name := "side", force := true },
              .setUpstream "main" ⟨".", "topic"⟩]
          requests.all
                (fun request =>
                  let order : VersionControl.BranchOrder :=
                    { read, request, name := "vc-branch-checkout", done := "checked out topic" }
                  VersionControl.BranchOrder.ofArguments? order.arguments == some order) &&
              VersionControl.Request.status.branchArguments == none &&
            VersionControl.Request.branchSplit? [.str "push"] == none },
    { name :=
        "a branch write that succeeds is said, and the status buffer is read again: after a checkout of topic its head line names topic"
      run :=
        match
          branchStart (after := some (checkoutTopicRun, checkedOut)) (keys := branchJobKeys) with
        | none => pure false
        | some start =>
          let done := settledAfter start "C-b t"
          let since := startedSince start done
          let text := (namedText done statusBufferName).getD ""
          saw
            (since[0]? == some checkoutTopicRun &&
              (since.extract 1).contains (gitRun VersionControl.Git.statusArguments) &&
              text.startsWith "r@main: on topic\n" &&
              echoOf done == some "vc-branch-checkout: checked out topic" &&
              buffers done "*vc-branch-output" == 0)
            s!"{repr since} {repr text} {echoOf done}" },
    { name :=
        "a checkout git refuses writes git's whole message into *vc-branch-output: r@main*, read-only, shown in a window without the focus; the echo area says the refusal's first line and where its output is, and the status is read again"
      run :=
        match branchStart (extra := #[refused]) (keys := branchJobKeys) with
        | none => pure false
        | some start =>
          let done := settledAfter start "C-b t"
          let state := done.loop.state
          match state.findBuffer branchOutputBuffer with
          | none => saw false s!"{echoOf done}"
          | some output =>
            saw
              (namedText done branchOutputBuffer == some overwrittenSaid.trimAsciiEnd.toString &&
                (state.buffer? output).map (·.readOnly) == some true &&
                state.windows.any (·.buffer == output) &&
                (showingFocused done).map (·.buffer.name) == some statusBufferName &&
                echoOf done ==
                  some
                    "vc-branch-checkout: exited with status 1: error: Your local changes to the following files would be overwritten by checkout: (output in *vc-branch-output: r@main*)" &&
                (startedSince start done).contains (gitRun VersionControl.Git.statusArguments))
              s!"{namedText done branchOutputBuffer} {echoOf done}" },
    { name := "a second refusal writes the same output buffer again, in place of its text"
      run :=
        pure <|
          let taken :=
            refusedRun
              (VersionControl.Git.command "git" "/r"
                (VersionControl.Git.createArguments { name := "new", start := "head" }))
              128 "" "fatal: a branch named 'new' already exists\n"
          match branchStart (extra := #[refused, taken]) (keys := branchJobKeys) with
          | none => false
          | some start =>
            let twice := settledAfter (settledAfter start "C-b t") "C-b n"
            buffers twice "*vc-branch-output" == 1 &&
              namedText twice branchOutputBuffer ==
                some "fatal: a branch named 'new' already exists" &&
              echoOf twice ==
                some
                  "vc-branch-create: exited with status 128: fatal: a branch named 'new' already exists (output in *vc-branch-output: r@main*)" },
    { name :=
        "a delete without force refused as not fully merged asks whether to delete it anyway, and the status is read again"
      run :=
        let unmerged :=
          refusedRun
            (VersionControl.Git.command "git" "/r"
              (VersionControl.Git.deleteBranchArguments "side" false))
            1 "" "error: the branch 'side' is not fully merged\n"
        match branchStart (extra := #[unmerged]) (keys := branchJobKeys) with
        | none => pure false
        | some start =>
          let asked := settledAfter start "C-b k"
          saw
            (asked.loop.state.prompt.map (·.label) ==
                some "side is not fully merged; delete it anyway? (y or n) " &&
              (startedSince start asked).contains (gitRun VersionControl.Git.statusArguments) &&
              buffers asked "*vc-branch-output" == 0)
            s!"{repr (asked.loop.state.prompt.map (·.label))} {echoOf asked}" },
    { name :=
        "a branch write git could not run is said alone, makes no output buffer and reads nothing again"
      run :=
        match remoteDriverOf branchRepository (keys := branchJobKeys) with
        | none => pure false
        | some driver =>
          let start := settledAfter (settledAfter driver "C-o a") "C-v s"
          let done := settledAfter start "C-b t"
          saw
            ((echoOf done).any (·.startsWith "vc-branch-checkout: could not run: ") &&
              buffers done "*vc-branch-output" == 0 &&
              gitStarted done == gitStarted start)
            s!"{echoOf done}" }]

end VersionControlTest
