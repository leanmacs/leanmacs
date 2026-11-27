import Editor.Process.Model
import Editor.Test.Fixture.Support
import VersionControl.Git
import VersionControlTest.Git.Model

/-!
# The version-control package's fixture support

What version control brings to the stepped fixture harness of a set that
holds it (`Editor.Test.Fixture.Support`,
`lean/Editor/Test/Fixture/Support.lean`): the setup of its fixture
`tests/headless/vc-dispatch`, whose run reaches git. The package-set build
finds this module by its name and only the fixture harness's root imports
it (`docs/dev-practices/headless-mode.md`, "How the gate runs a fixture").

The fixture's repository is `r` under the model directory `@DIR@` stands
for, `/private/tmp/vc-dispatch.stepped0`, of the byte length of the
`mktemp -d /private/tmp/vc-dispatch.XXXXXXXX` its `expected` was made in by
the CLI over real git. It has no commit yet: `a.txt` was added to the index
and changed since, and `b.txt` is untracked (`before`). So git does not
answer the workspace finder (`--abbrev-ref HEAD` fails), whose command is
left unscripted, which the process fake refuses as `notFound`, and the
`.git` marker finds the workspace, `.git` a directory of the model because
a file is seeded under it. The workspace has no branch, so the gutter
tracks nothing, and no watch runs that a `join` would wait on.

Its process answers are built from version control's own command lines
and the git half of the repository model (`Repository.jobModel`), so they
stay defined once:

- the status read of `before`, and that read once `git add --all --
  a.txt` has been started, of `after`, where `a.txt` is staged
  (`Process.Script.after`): what real git prints after the stage, so the
  fixture's last scene shows the write happened;
- the one write scripted, the stage of `a.txt`, the file at the point.
  Staging `b.txt`, or anything else, has no script and is refused, and
  says so in the echo area;
- the resolve of `HEAD`, which exits 1 before and after the stage, as git
  does on a branch with no commit, so the status buffer's recent read finds
  `HEAD` unborn and draws no Recent commits section;
- the remotes' two reads, `git remote` and `git for-each-ref
  --format=%(refname) refs/remotes/`, which print nothing, as in a fresh
  repository, so the recent read finds no remote and says nothing. The
  status has no upstream, so no range is read.

Pinned by `VersionControlTest.fixtureSupportChecks`
(`VersionControlTest/VersionControlTest/FixtureSupport.lean`).
-/

namespace VersionControlTest.FixtureSupport

open Editor
open Editor.Test.Fixture
open Editor.VersionControl

/-- The script of the fixture, from the repository's root. -/
def script : String :=
  "packages/version-control/tests/headless/vc-dispatch/script"

/-- The model directory the fixture's `@DIR@` stands for. -/
def directory : String :=
  "/private/tmp/vc-dispatch.stepped0"

/-- The fixture's repository's root. -/
def root : String :=
  s!"{directory}/r"

/-- The fixture's repository before the stage: no commit, `a.txt` added as
`one` and changed since to `one`, `two`, and `b.txt` untracked. -/
def before : Model.Repository :=
  { index := #[("a.txt", .file "one\n")]
    worktree := #[("a.txt", "one\ntwo\n"), ("b.txt", "new\n")]
    root, gitDir := s!"{root}/.git", commonDir := s!"{root}/.git" }

/-- The fixture's repository once `a.txt` is staged. -/
def after : Model.Repository :=
  { before with index := #[("a.txt", .file "one\ntwo\n")] }

/-- The command that stages `a.txt` in the fixture's repository. -/
def stageA : Process.Command :=
  Git.command "git" root (Git.stageArguments #["a.txt"])

/-- The fixture's process answers (the module docs): the status read of
`after` once `stageA` has been started, then `before`'s job model, whose
one write is the stage of `a.txt`. -/
def processes : ProcessModel :=
  let base := (before.jobModel "git" root #[.stage #["a.txt"]]).processes
  { base with
    scripts :=
      #[{   command := Git.command "git" root Git.statusArguments
            reply := Model.Repository.ran after.porcelain, after := some stageA }] ++ base.scripts }

/-- The fixture's checked-in files, from the repository's root. -/
def source (name : String) : String :=
  s!"packages/version-control/tests/headless/vc-dispatch/{name}"

/-- The setups of the fixtures whose runs reach version control's
processes, keyed by their scripts' paths from the repository's root. -/
def setups : Array (String × Setup) :=
  #[(script,
      { directory := some directory
        seeds :=
          #[.file (source "r/a.txt") s!"{root}/a.txt", .file (source "r/b.txt") s!"{root}/b.txt",
            .file (source "git-HEAD") s!"{root}/.git/HEAD"]
        processes })]

/-- The version-control package's fixture support: its setups. -/
def support : Support :=
  { name := "version-control", setups }

end VersionControlTest.FixtureSupport
