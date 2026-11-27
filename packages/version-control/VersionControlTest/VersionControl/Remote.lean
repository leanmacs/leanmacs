import Editor.Test.Driver
import Editor.Test.Shell
import Editor.Test.Workspace
import VcApi
import VersionControl.Remote
import VersionControlTest.Check
import VersionControlTest.Support.Git
import VersionControlTest.Support.VersionControl

/-!
# Model tests: `VersionControl/Remote.lean`

The model tests of the remote job: `remoteJobChecks`. The test driver's
root, `VersionControlTest/Model.lean`, runs them; its module doc says what
each shows. The job is started through the push, pull and fetch transients
on the support's driver (`remoteStart`), as the remote transients' checks
start it (`VersionControlTest/VersionControl/RemoteTransient.lean`), with
git's refusals scripted ahead of its successes.
-/

namespace VersionControlTest

open Editor
open Editor.Test

/-- The name of the output buffer of a refused fetch, pull or push in
`/r`. -/
def remoteOutputBuffer : String :=
  "*vc-remote-output: r@main*"

/-- A script of `command` that exits `status` having printed `stdout` and
`stderr`. -/
def refusedRun (command : Process.Command) (status : Nat) (stdout stderr : String) :
    Process.Script :=
  { command,
    reply := .ok { exit := .code status, stdout := stdout.toUTF8, stderr := stderr.toUTF8 } }

/-- The checks of the remote job (`VersionControl/Remote.lean`): its order's
arguments, what a success and each refusal come to, and its output
buffer. -/
def remoteJobChecks : List Check :=
  let buffers (driver : TestDriver) (lead : String) : Nat :=
    ((driver.loop.state.buffers.filterMap id).filter (·.name.startsWith lead)).size
  let rejected :=
    refusedRun pushRun 1 "printed\n"
      "To /srv/r.git\n ! [rejected]        main -> main (fetch first)\n"
  [{  name :=
        "criterion 9: a push git refuses writes git's standard error, then its standard output, into *vc-remote-output: r@main*, read-only, shown in a window without the focus, and the echo area says the refusal and where its output is"
      run :=
        match remoteStart (extra := #[rejected]) with
        | none => pure false
        | some start =>
          let refused := settledAfter start "C-c P u"
          let state := refused.loop.state
          match state.findBuffer remoteOutputBuffer with
          | none => saw false s!"{echoOf refused}"
          | some output =>
            saw
              (namedText refused remoteOutputBuffer ==
                  some "To /srv/r.git\n ! [rejected]        main -> main (fetch first)\nprinted" &&
                (state.buffer? output).map (·.readOnly) == some true &&
                state.windows.any (·.buffer == output) &&
                (showingFocused refused).map (·.buffer.name) == some statusBufferName &&
                echoOf refused ==
                  some
                    "vc-push: exited with status 1: To /srv/r.git (output in *vc-remote-output: r@main*)")
              s!"{namedText refused remoteOutputBuffer} {echoOf refused}" },
    { name := "a push that succeeds makes no output buffer"
      run :=
        pure <|
          match remoteStart with
          | none => false
          | some start => buffers (settledAfter start "C-c P u") "*vc-remote-output" == 0 },
    { name := "a second refusal writes the same output buffer again, in place of its text"
      run :=
        pure <|
          let diverged :=
            refusedRun
              (gitNetworkRun #["pull", "--no-rebase", "--ff-only", "origin", "refs/heads/main"]) 128
              "" "fatal: Not possible to fast-forward, aborting.\n"
          match remoteStart (extra := #[rejected, diverged]) with
          | none => false
          | some start =>
            let twice := settledAfter (settledAfter start "C-c P u") "C-c F u"
            buffers twice "*vc-remote-output" == 1 &&
              namedText twice remoteOutputBuffer ==
                some "fatal: Not possible to fast-forward, aborting." &&
              echoOf twice ==
                some
                  "vc-pull: exited with status 128: fatal: Not possible to fast-forward, aborting. (output in *vc-remote-output: r@main*)" },
    { name := "a fetch git could not run is said alone, and makes no output buffer"
      run :=
        match remoteDriverOf remoteRepository with
        | none => pure false
        | some driver =>
          let start := settledAfter (settledAfter driver "C-o a") "C-v s"
          let fetched := settledAfter start "C-c f a"
          saw
            ((echoOf fetched).any (·.startsWith "vc-fetch: could not run: ") &&
              buffers fetched "*vc-remote-output" == 0)
            s!"{echoOf fetched}" },
    { name :=
        "a remote order round-trips through its job arguments for a fetch of one remote and of all, a pull with and without --rebase, and a push to the upstream and elsewhere with each switch; its key names the job, the operation and the workspace, and another request has no remote arguments"
      run :=
        pure <|
          let read : VersionControl.ReadOrder :=
            { root := "/r", git := "git", label := "r@main", view := ⟨2⟩, shows := false }
          let requests : List VersionControl.Request :=
            [.fetch { remote := some "origin" }, .fetch {}, .pull {}, .pull { rebase := true },
              .push {},
              .push
                { target := some ⟨"origin", "feature/x"⟩, forceWithLease := true,
                  setUpstream := true }]
          requests.all
                (fun request =>
                  let order : VersionControl.RemoteOrder :=
                    { read, request, name := "vc-push", done := "pushed main to origin/main" }
                  VersionControl.RemoteOrder.ofArguments? order.arguments == some order) &&
              ({ read, request := .fetch {}, name := "vc-fetch", done := "d" } :
                    VersionControl.RemoteOrder).key ==
                s!"vc-remote-run fetch {(Location.local "/r").describe}" &&
            VersionControl.Request.status.remoteArguments == none }]

end VersionControlTest
