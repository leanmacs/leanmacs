import Editor.Test.Driver
import Editor.Test.Keys
import Editor.Test.Shell
import Editor.Test.Workspace
import TransientApiTest.Fake
import VcApi
import VcApiTest.Fake
import VersionControl.RepositoryRead
import VersionControlTest.Check
import VersionControlTest.Support.Git
import VersionControlTest.Support.VersionControl
import VersionControlTest.VersionControl.Remote
import VersionControlTest.VersionControl.RemoteTransient

/-!
# Model tests: `VersionControl/RepositoryRead.lean`

The model tests of the repository read: `repositoryReadChecks`. The test
driver's root, `VersionControlTest/Model.lean`, runs them; its module doc
says what each shows. The read is started by opening the push transient
with `transient-api`'s fake from a file buffer of `/r` (`fileStart`, `C-v
P`), or from the status buffer (`remoteStart`, `C-c P`), on the remote
driver (`remoteDriverOf`), whose git answers as the job model of its
repository; `answeringAs` (the support's) has it answer as another
repository's from then on, for the reads started after. The silent gate's
check opens the push and branch transients from the buffer the driver
starts in, before any file is opened, which has no workspace.
-/

namespace VersionControlTest

open Editor
open Editor.Test

/-- The status record of `/r` in `driver`. -/
def repositoryRecordOf (driver : TestDriver) : VersionControl.StatusRecord :=
  driver.loop.state.workspaces.get VersionControl.statusStore (.local "/r")

/-- The names of the local branches of `record`. -/
def localBranchNames (record : VersionControl.StatusRecord) : Array String :=
  record.branches.map (·.name)

/-- The checks of the repository read (`VersionControl/RepositoryRead.lean`). -/
def repositoryReadChecks : List Check :=
  [{  name :=
        "from a file buffer whose status buffer was never opened, the repository read writes the head, the upstream, the local branches and the remotes to the workspace's record, makes no status buffer, and runs the recompute of the transient it was started for"
      run :=
        match fileStart branchRepository with
        | none => pure false
        | some start =>
          let opened := (fedTo start (presses "C-v P")).1
          let landed := settledOn opened []
          let record := repositoryRecordOf landed
          let before := repositoryRecordOf opened
          saw
            (opened.pending.any (·.name == VersionControl.repositoryReadJob) && before == {} &&
              record.head == .branch "main" &&
              record.upstream.map (·.name) == some "origin/main" &&
              localBranchNames record == #["main", "side", "topic"] &&
              record.remotes.map (·.name) == #["mirror", "origin"] &&
              namedText landed statusBufferName == none &&
              (((TransientApiTest.openedTransient? landed.loop.state).map
                        (·.suffixes.map (·.description))).getD
                    #[]).contains
                "origin/main")
            s!"{repr record.head} {repr record.upstream} {repr record.branches} {repr record.remotes}" },
    { name :=
        "with a kept status buffer, the repository read writes the branches and remotes and leaves the head and upstream the status read wrote, the status buffer's text unchanged"
      run :=
        match remoteStart with
        | none => pure false
        | some start =>
          let moved := answeringAs start { branchRepository with head := .detached }
          let landed := settledAfter moved "C-c P"
          let record := repositoryRecordOf landed
          saw
            (record.head == .branch "main" &&
              (repositoryRecordOf start).upstream == record.upstream &&
              localBranchNames record == #["side", "topic"] &&
              localBranchNames (repositoryRecordOf start) == #["main"] &&
              namedText landed statusBufferName == namedText start statusBufferName)
            s!"{repr record.head} {repr record.branches} {namedText landed statusBufferName}" },
    { name :=
        "a repository read of an older generation is dropped: a status read that lands first keeps its recent read's branches"
      run :=
        match fileStart with
        | none => pure false
        | some start =>
          let opened := (fedTo start (presses "C-v P q")).1
          let moved := answeringAs opened branchRepository
          let statusFirst :=
            settledBut (fedTo moved (presses "C-v s")).1 VersionControl.repositoryReadJob
          let landed := settledOn statusFirst []
          saw
            (opened.pending.any (·.name == VersionControl.repositoryReadJob) &&
              statusFirst.pending.any (·.name == VersionControl.repositoryReadJob) &&
              localBranchNames (repositoryRecordOf statusFirst) == #["main", "side", "topic"] &&
              localBranchNames (repositoryRecordOf landed) == #["main", "side", "topic"])
            s!"{repr (repositoryRecordOf statusFirst).branches} {repr (repositoryRecordOf landed).branches}" },
    { name :=
        "a refused repository read is said, as the transient's, and writes nothing; a read whose git could not run says nothing and writes nothing"
      run :=
        let refused :=
          refusedRun (gitRun VersionControl.Git.branchArguments) 128 "" "fatal: broken\n"
        let missing : Process.Script :=
          { command := gitRun VersionControl.Git.statusArguments
            reply := .error (.notFound "git") }
        match fileStart (extra := #[refused]), fileStart (extra := #[missing]) with
        | some refusedStart, some missingStart =>
          let said := settledAfter refusedStart "C-v P"
          let silent := settledAfter missingStart "C-v P"
          saw
            (echoOf said == some "vc-push-transient: exited with status 128: fatal: broken" &&
              repositoryRecordOf said == {} &&
              !(echoOf silent).any (·.startsWith "vc-push-transient") &&
              repositoryRecordOf silent == {})
            s!"{echoOf said} {repr (repositoryRecordOf said)} {echoOf silent}"
        | _, _ => pure false },
    { name :=
        "from a buffer with no workspace, the push and branch transients open as declared, naming their providers, start no repository read, run no git and say nothing"
      run :=
        match remoteDriverOf remoteRepository (keys := fileTransientKeys) with
        | none => pure false
        | some start =>
          let started := start.jobs.processes.started
          let silent (keys : String) (t : TransientApi.Transient) : Bool :=
            let opened := (fedTo start (presses keys)).1
            let landed := settledOn opened []
            TransientApiTest.openedTransient? opened.loop.state ==
                some { t with provider := some t.name } &&
              !opened.pending.any (·.name == VersionControl.repositoryReadJob) &&
              opened.jobs.processes.started == started &&
              landed.jobs.processes.started == started &&
              opened.loop.state.echo == "" &&
              landed.loop.state.echo == ""
          saw
            (shownWorkspace start == none && silent "C-v P" VersionControl.pushTransient &&
              silent "C-v b" VersionControl.branchTransient)
            s!"{repr (shownWorkspace start).isSome} {repr ((fedTo start (presses "C-v P")).1.pending.map (·.name))} {(fedTo start (presses "C-v P")).1.loop.state.echo}" }]

end VersionControlTest
