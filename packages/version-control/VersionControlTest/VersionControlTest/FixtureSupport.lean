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
          (modelled read { processes := dispatchSetup.processes }).1 == .finished (.ok #[]) }]

end VersionControlTest
