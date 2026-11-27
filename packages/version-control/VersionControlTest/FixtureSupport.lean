import Editor.Process.Model
import Editor.Test.Fixture.Support
import VersionControl.Git
import VersionControlTest.Git.Model

/-!
# The version-control package's fixture support

What version control brings to the stepped fixture harness of a set that
holds it (`Editor.Test.Fixture.Support`,
`lean/Editor/Test/Fixture/Support.lean`): the setups of its fixtures
`tests/headless/vc-dispatch` and `tests/headless/vc-push`, whose runs reach
git. The package-set build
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
- the branches' reads (`Git.branchArguments` and the configured upstreams',
  which exits 1, none set) beside the remotes' two reads, `git remote` and
  `git for-each-ref --format=%(refname) refs/remotes/`, which all print
  nothing, as in a fresh repository with no commit, so the recent read
  finds no branch and no remote and says nothing. The status has no
  upstream, so no range is read.

## The fixture `vc-push`

Its repository is `r` under `/private/tmp/vc-push.stepped0`, of the byte
length of the `mktemp -d /private/tmp/vc-push.XXXXXXXX` its `expected` was
made in by the CLI over real git, with a bare repository `remote.git` beside
it: `main` is `local` over `head`, one commit ahead of its upstream `main`
of `origin`, whose `main` is `head` (`pushBefore`, its ids the ones real git
gave those commits, made by a fixed author at a fixed time). A born
repository's file would be tracked by the gutter, whose watch a `join`
would wait on for good, so the file is opened through `link`, a link to
`r` in the CLI's run and a directory of the model here: the finder's git,
asked in `link`, names `r` as the root, as git does with links resolved,
so the file's path is not under the root, and the gutter tracks nothing.
Its process answers (`pushProcesses`):

- the finder's `rev-parse` in `link`, naming `r`, its `.git` and `main`,
  and `origin`'s URL, `../remote.git`, from which the workspace is
  labelled `remote@main`;
- `pushBefore`'s job model (`Repository.jobModel`), its one write the push
  of `main` to `main` of `origin` (`pushMain`), whose branch read, with
  the configured upstreams' and the remotes' two reads, is the recent
  read's;
- and, once that push has started, every answer of `pushAfter`, the model
  after the push (`Repository.scriptsAfter`), so the status read after it
  shows the branch even with its upstream.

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

/-! ## The fixture `vc-push` -/

/-- The script of the push fixture, from the repository's root. -/
def pushScript : String :=
  "packages/version-control/tests/headless/vc-push/script"

/-- The model directory the push fixture's `@DIR@` stands for, of the byte
length of the `mktemp -d /private/tmp/vc-push.XXXXXXXX` its `expected` was
made in. -/
def pushDirectory : String :=
  "/private/tmp/vc-push.stepped0"

/-- The push fixture's repository's root. -/
def pushRoot : String :=
  s!"{pushDirectory}/r"

/-- The directory the push fixture opens its file through: a link to the
repository's root in the CLI's run, so the file's path is not under the
workspace's root, which git names with links resolved, and the gutter does
not track it. -/
def pushLink : String :=
  s!"{pushDirectory}/link"

/-- The id real git gave the push fixture's first commit, `head`, which
holds `a.txt`: author and committer `a <a@example.com>` at
2026-01-01T00:00:00Z. -/
def pushHeadId : String :=
  "bd2252526ccac4160cb153adcfa67327fa9d2daa"

/-- The id real git gave its second commit, `local`, which adds `b.txt`:
`HEAD`, not yet pushed. -/
def pushLocalId : String :=
  "3bb6fdbbe3bdb88f1b87420172170677af3b2e02"

/-- The push fixture's repository before the push: `main` is `local` over
`head`, its upstream `main` of `origin`, whose `main` and `origin/main` are
`head`, so `main` is one commit ahead. -/
def pushBefore : Model.Repository :=
  { committed := #[("a.txt", "one\n"), ("b.txt", "local\n")]
    index := #[("a.txt", .file "one\n"), ("b.txt", .file "local\n")]
    worktree := #[("a.txt", "one\n"), ("b.txt", "local\n")]
    commits :=
      #[(pushHeadId,
          { files := #[("a.txt", "one\n")]
            authored := { Model.fixedAuthored with subject := "head" } })]
    parents := #[pushHeadId], headId := pushLocalId
    headAuthored := { Model.fixedAuthored with subject := "local" }
    remotes := #[("origin", "remote")], served := #[("remote", #[("main", pushHeadId)])]
    tracking := #[("origin/main", pushHeadId)], upstreams := #[("main", "origin", "main")]
    root := pushRoot, gitDir := s!"{pushRoot}/.git", commonDir := s!"{pushRoot}/.git" }

/-- The push of `main` to `main` of `origin` in the push fixture's
repository. -/
def pushMain : Process.Command :=
  Git.networkCommand "git" pushRoot (Git.pushArguments {} "main" "origin" "refs/heads/main")

/-- The push fixture's repository once the push has run, as the model makes
it. -/
def pushAfter : Model.Repository :=
  (Model.handle (.push {}) pushBefore).2

/-- The push fixture's process answers (the module docs): the workspace
finder's git, run in the link, naming the repository's root and `main`, and
`origin`'s URL; every answer of `pushAfter` once `pushMain` has been
started; then `pushBefore`'s job model, whose one write is that push. -/
def pushProcesses : ProcessModel :=
  let base := (pushBefore.jobModel "git" pushRoot #[.push {}]).processes
  let finder : Array Process.Script :=
    #[{ command := Workspace.Git.revParseCommand "git" pushLink
        reply := Model.Repository.ran s!"{pushRoot}\n{pushRoot}/.git\nmain\n".toUTF8 },
      { command := Workspace.Git.originCommand "git" pushLink
        reply := Model.Repository.ran "../remote.git\n".toUTF8 }]
  { base with scripts := finder ++ pushAfter.scriptsAfter pushMain "git" pushRoot ++ base.scripts }

/-- The setups of the fixtures whose runs reach version control's
processes, keyed by their scripts' paths from the repository's root. -/
def setups : Array (String × Setup) :=
  #[(script,
      { directory := some directory
        seeds :=
          #[.file (source "r/a.txt") s!"{root}/a.txt", .file (source "r/b.txt") s!"{root}/b.txt",
            .file (source "git-HEAD") s!"{root}/.git/HEAD"]
        processes }),
    (pushScript,
      { directory := some pushDirectory
        seeds :=
          #[.file "packages/version-control/tests/headless/vc-push/link/a.txt" s!"{pushLink}/a.txt",
            .file "packages/version-control/tests/headless/vc-push/git-HEAD"
              s!"{pushRoot}/.git/HEAD"]
        processes := pushProcesses })]

/-- The version-control package's fixture support: its setups. -/
def support : Support :=
  { name := "version-control", setups }

end VersionControlTest.FixtureSupport
