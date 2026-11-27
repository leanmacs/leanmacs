import Editor.Gutter.Track
import Editor.Job.Model
import Editor.Process
import Editor.Test.Fixture.Setup
import Editor.Test.Jobs
import VersionControl.Git
import VersionControlTest.Check
import VersionControlTest.FixtureSupport
import VersionControlTest.Git.Model

/-!
# Model tests: `VersionControlTest/FixtureSupport.lean`

The model tests of version control's fixture support:
`fixtureSupportChecks`. The test driver's root, `VersionControlTest/Model.lean`,
runs them; its module doc says what each shows.
-/

namespace VersionControlTest

open Editor
open Editor.Test
open Editor.Test.Fixture
open Editor.VersionControl

/-- The setup of the fixture `vc-dispatch`. -/
def dispatchSetup : Setup :=
  Setup.of FixtureSupport.script FixtureSupport.support.setups

/-- What the fixture's process answers give a job that reads the status,
stages `b.txt`, stages `a.txt` and reads the status again: the two reads'
standard outputs and whether each stage ran. -/
def dispatchRuns : Job.Outcome (Option ByteArray × Bool × Bool × Option ByteArray) :=
  let git (arguments : Array String) : Process.Command :=
    Git.command "git" FixtureSupport.root arguments
  let read : JobM (Option ByteArray) := do
    match ← Process.run (git Git.statusArguments) 1000000 with
    | .ok ran =>
      return some ran.stdout
    | .error _ =>
      return none
  let staged (path : String) : JobM Bool := do
    match ← Process.run (git (Git.stageArguments #[path])) 1000000 with
    | .ok { exit := .code 0, .. } =>
      return true
    | _ =>
      return false
  (modelled
      (do
        let first ← read
        let other ← staged "b.txt"
        let atPoint ← staged "a.txt"
        return (first, other, atPoint, ← read))
      { processes := dispatchSetup.processes }).1

/-- The setup of the fixture `vc-push`. -/
def pushSetup : Setup :=
  Setup.of FixtureSupport.pushScript FixtureSupport.support.setups

/-- What the push fixture's process answers give a job that asks git's
finder in the link, reads the status, pushes to the upstream and reads the
status again: the finder's answer, the two statuses' upstreams, and the
push's reply. -/
def pushRuns :
    Job.Outcome
      (Option Workspace.Git.Answer ×
        Except Error Status × Except Error Unit × Except Error Status) :=
  (modelled
      (do
        let found ←
          match
            ←
              Process.runWithin (Workspace.Git.revParseCommand "git" FixtureSupport.pushLink) 65536
                  5000 with
          | .ok ran =>
            pure (Workspace.Git.parseRevParse FixtureSupport.pushLink ran.stdout)
          | .error _ =>
            pure none
        let before ← Program.runM (Git.handler "git" FixtureSupport.pushRoot) VersionControl.status
        let pushed ←
          Program.runM (Git.handler "git" FixtureSupport.pushRoot) (VersionControl.push {})
        let after ← Program.runM (Git.handler "git" FixtureSupport.pushRoot) VersionControl.status
        return (found, before, pushed, after))
      { processes := pushSetup.processes }).1

/-- The checks of version control's fixture support, each pure. -/
def fixtureSupportChecks : List Check :=
  [{  name :=
        "the fixture vc-dispatch has its setup from version control's support: its directory, of the byte length of the mktemp template its expected file was made in, and the repository's two files and a file under its .git seeded under it"
      run :=
        pure <|
          FixtureSupport.support.name == "version-control" &&
            Setup.declared FixtureSupport.script FixtureSupport.support.setups &&
            dispatchSetup.directory == some "/private/tmp/vc-dispatch.stepped0" &&
            "/private/tmp/vc-dispatch.stepped0".utf8ByteSize ==
              "/private/tmp/vc-dispatch.XXXXXXXX".utf8ByteSize &&
            dispatchSetup.seeds.map
                (fun
                  | .file _ target => target
                  | .tree _ target => target) ==
              #[s!"{FixtureSupport.root}/a.txt", s!"{FixtureSupport.root}/b.txt",
                s!"{FixtureSupport.root}/.git/HEAD"] },
    { name :=
        "its git answers the status read with the repository before the stage, refuses the stage of b.txt, which it has no script for, takes the stage of a.txt, the file at point, and answers the read after it with a.txt staged"
      run := do
        match dispatchRuns with
        | .finished (first, other, atPoint, second) =>
          saw
              (first == some FixtureSupport.before.porcelain && !other && atPoint &&
                second == some FixtureSupport.after.porcelain &&
                FixtureSupport.before.porcelain != FixtureSupport.after.porcelain)
              s!"first={first.map String.fromUTF8?} other={other} atPoint={atPoint} second={second.map String.fromUTF8?}"
        | _ =>
          saw false "the job did not finish" },
    { name :=
        "the repository the fixture shows has no commit, a.txt added and changed since and b.txt untracked; once a.txt is staged it is staged alone"
      run :=
        pure <|
          FixtureSupport.before.porcelain ==
              ("# branch.oid (initial)\x00# branch.head main\x00" ++
                  s!"1 AM N... 100644 100644 100644 {Model.Repository.zeros} {Model.Repository.zeros} a.txt\x00" ++
                  "? b.txt\x00").toUTF8 &&
            FixtureSupport.after.porcelain ==
              ("# branch.oid (initial)\x00# branch.head main\x00" ++
                  s!"1 A. N... 100644 100644 100644 {Model.Repository.zeros} {Model.Repository.zeros} a.txt\x00" ++
                  "? b.txt\x00").toUTF8 },
    { name :=
        "its git answers the resolve of HEAD with status 1 before the stage and after it, as git does of a branch with no commit, so the status buffer's recent read finds HEAD unborn"
      run :=
        pure <|
          let resolve : JobM (Except Error String × Bool × Except Error String) := do
            let first ← Git.resolveIn "git" FixtureSupport.root "HEAD"
            let staged ←
              match
                ←
                  Process.run
                      (Git.command "git" FixtureSupport.root (Git.stageArguments #["a.txt"]))
                      1000000 with
              | .ok { exit := .code 0, .. } =>
                pure true
              | _ =>
                pure false
            return (first, staged, ← Git.resolveIn "git" FixtureSupport.root "HEAD")
          (modelled resolve { processes := dispatchSetup.processes }).1 ==
            .finished (.error (Error.notACommit "HEAD"), true, .error (Error.notACommit "HEAD")) },
    { name :=
        "its git answers the remotes' reads with none, as a fresh repository's, so the status buffer's recent read finds no remote and says nothing"
      run :=
        pure <|
          let read : JobM (Except Error (Array Remote)) :=
            Git.handler "git" FixtureSupport.root .remotes
          (modelled read { processes := dispatchSetup.processes }).1 == .finished (.ok #[]) },
    { name :=
        "the fixture vc-push has its setup from version control's support: its directory, of the byte length of the mktemp template its expected file was made in, the file opened through the link and a file under the repository's .git seeded"
      run :=
        pure <|
          Setup.declared FixtureSupport.pushScript FixtureSupport.support.setups &&
            pushSetup.directory == some "/private/tmp/vc-push.stepped0" &&
            "/private/tmp/vc-push.stepped0".utf8ByteSize ==
              "/private/tmp/vc-push.XXXXXXXX".utf8ByteSize &&
            pushSetup.seeds.map
                (fun
                  | .file _ target => target
                  | .tree _ target => target) ==
              #[s!"{FixtureSupport.pushLink}/a.txt", s!"{FixtureSupport.pushRoot}/.git/HEAD"] },
    { name :=
        "its git's finder, asked in the link, names the repository's root and main, so the opened file is not under the root; the status before the push is one commit ahead of origin/main, the push to the upstream is taken, and the status after it is even"
      run :=
        pure <|
          match pushRuns with
          | .finished (found, .ok before, pushed, .ok after) =>
            (found.map (·.toplevel)) == some (FixtureSupport.pushRoot : System.FilePath) &&
              (found.map (·.branch)) == some (.named "main") &&
              (Gutter.relativeTo FixtureSupport.pushRoot
                  (FixtureSupport.pushLink ++ "/a.txt" : String)).isNone &&
              before.upstream ==
                some
                  { name := "origin/main", remote := some "origin", branch := "main"
                    divergence := some ⟨1, 0⟩ } &&
              pushed == .ok () &&
              after.upstream ==
                some
                  { name := "origin/main", remote := some "origin", branch := "main"
                    divergence := some ⟨0, 0⟩ }
          | _ => false }]

end VersionControlTest
