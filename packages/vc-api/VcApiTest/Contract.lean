import Editor.Config.Packages
import Editor.Diff.Model
import VcApi
import VcApiTest.Fake

/-!
# The contract of the version-control interface

The contract check of the interface library `vc-api` (`VcApi.lean`), in
two parts.

Properties every implementation of the version-control port must have,
each a program over the port and the repository it starts from. One list,
run three ways, so the model cannot drift from git:

- by this package's test driver, `vc-api-test`, against the model
  (`Model.handle`, `VcApiTest/Fake.lean`), from the property's repository;
- by the `version-control` package's test driver, the git implementation's
  status read of each property's repository, on the job model whose scripts
  print the model's status as git would (`Repository.jobModel`, version
  control's `VersionControlTest/Git/Model.lean`): the job model holds static
  scripts, so only a read runs there;
- by that package's linked test, against the git implementation over the library's
  process service, each property in a temporary repository of its own,
  eight properties at a time, written from the property's
  repository with git's plumbing (`VcApiTest.Linked.writeGitRepository`),
  under a user config that asks for copies and for no untracked files,
  which the git implementation's command line pins away
  (`VersionControlTest.Linked.pinnedAwayConfig`, in the `version-control` package).

Property 1 is the adapter test of the phase's first criterion: git and the
model agree on a repository with a staged, an unstaged, an untracked, a
renamed and a conflicted file, and both give the status the property
states.

The properties of a hunk take their hunks as the editor does, from the
texts the repository holds: the model's line diff (`DiffModel.hunks`), made
`LineHunk`s with their context from the index (`LineHunk.ofTexts`), so a
property tests the interface and not a diff engine. One of them is the
adapter test of phase 3's first criterion: staging one hunk of a file with
two changed hunks stages that hunk alone.

The properties of worktrees (`worktreeProperties`) never write a path:
each takes the main worktree's path from the `worktrees` reply and names
the others beside it (`beside`), so one program holds of the model's `/r`
and of a temporary directory, which git spells with links resolved. The
first is the adapter test of phase 4's third criterion: creating a
worktree for a new branch and removing it leaves the list as it was, with
the worktree on its branch in between. Its refusals compare the exit, and
a change's the exit and the message, so the model cannot drift from
git.

The properties of a branch's history (`historyProperties`, phase 5) never
compare an id with a written one: ids come from replies, and authors,
times and subjects are compared. The log and blame properties' repository
(`historyRepository`) has a merge and a commit written by `b` a day later,
whose author is not its committer over real git, so an author read from
the wrong commit, or the committer read for the author, fails them. Its
changed line is close to the line it replaced, so git would hand it to the
parent were the hostile config's `blame.ignoreRevsFile` read: property 4
fails if the blame's command line stops clearing it. The range-diff
properties hold where git's pairing by diff cost and the model's by subject
agree (`VcApiTest/Fake.lean`, "The graph").

And what an implementation registers (`registrationChecks`), collected with
`Package.registered` over its packages together, so nothing is registered
in an editor: a backend called `git` at `VcApi.Backend`, the gutter's three
jobs and the segment `review`. It is a list of sentences, each with whether
it holds, as the fixture interface package `greeting-api`'s
(`tests/packages/greeting-api`).

The properties of discarding (`discardProperties`, magit-porcelain phase
2) read a working file the one way the interface can, by staging it and
reading the index back (`worktreeOf`), so that read comes last, after the
status. Their hunks are the editor's: located to discard
(`HunkSide.discard`), their context the working file's, or a selection of a
hunk's lines (`LineHunk.partial`) staged, unstaged or discarded. One of
them has the hunk's lines in the working file twice, the copy nearer its
row in the index than its own row is, so a discard that git looked for from
the index's row, as it does for a patch's `-` side, fails it. The one of an
untracked file and of a file in an untracked directory is the adapter test
of phase 2's criterion 10, and it discards no path first, which deletes
nothing.

The properties of committing (`commitProperties`, magit-porcelain phase
4) never write an id either: a fixup's target and a parent are taken from
`log`, and a message is read back whole with `fullMessage`, so a commit's
body, its cleanup and a sign-off are compared exactly. A message given is
cleaned as `--cleanup=strip` cleans it, its lines that start with `#`
dropped. The config they run under over real git asks for
`commit.cleanup=strip` and `core.commentChar=;`: an extend that keeps a
line starting with `#` of `HEAD`'s message shows the command line pinning
cleanup away for it, and a message given whose `#` lines are dropped shows
the comment character pinned to `#`. Two of
them pin the order git refuses in, which the model follows: a hook runs
before a fixup's target is looked up, and a tree equal to its base is
refused before a blank message is.

The properties of the remotes (`remoteProperties`, magit-porcelain phase 5)
never write an id either: ids come from `log`, and the remote's side is
observed through the port alone, by a second remote, `mirror`, on the same
served repository: after a push to `origin`, a fetch of `mirror` and its
`mirror/<branch>` read what the bare repository holds (`mirrored`), which
the push's own move of `origin/<branch>` cannot fake. Their repositories
are one commit behind (`behindRepository`, whose served commit is a child
of `HEAD`'s), one ahead (`aheadRepository`) and diverged
(`divergedRepository`). Over real git each served repository is a bare
repository in the property's own temporary directory, so nothing touches
the network, and the config they run under asks for a pull that rebases
and a push to `mirror`, which the explicit command lines pin away.

The properties of the branches (`branchProperties`, magit-porcelain phase
6) never write an id either: ids come from `log`, and a branch's upstream
from the `branches` reply. Their repository (`branchRepository`) has a
merged branch, `topic`, an unmerged one, `side`, and a branch only the
remote has, `feature`. The config they run under over real git asks for a
remote branch to be guessed from a name only a remote has
(`checkout.defaultRemote`) and for every new branch to track its start
(`branch.autoSetupMerge=always`): a checkout of `feature` refused, and a
new branch with no upstream, show the command lines pinning both away. A
delete refused as not fully merged is `Error.notMerged`, so git's wording,
which is localized and has changed, never decides it.

The properties of the stashes (`stashProperties`, magit-porcelain phase
7) never write an id either: ids come from the `stashes` reply, and every
property starts from a repository with no stash, so the writer needs
nothing new. Their repository (`stashRepository`) has `a.txt` staged and
`b.txt` changed in the working tree, so a save that keeps the wrong half
shows in the status. A working file is read the one way the interface can
(`worktreeOf`), last. Over real git they run under the config that asks
for no untracked files, which `--include-untracked` does not read: the
untracked file's property shows it.

A property may say what it saw (`Property.seen`): whether it held and a
sentence, from one run of its program, which every runner prints beside
its name when it does not hold (`Property.failure`), so a failure over
real git, which cannot be stepped through, says which conjunct failed and
what git answered. The hook refusal's says how the commit answered, its
exit and whole message or any other error (a run that could not start or
ran past its time limit among them), and both reads of `a.txt`
(`hookRefusalSeen`). A property with no `seen` sees nothing more than
whether it held.

## Adding to this

A new request's behaviour is a new property here, with the repository that
shows it; what it needs written to disk is the writer's, in
`VcApiTest.Linked` (`VcApiTest/Linked/Repositories.lean`).
-/

namespace Editor.VersionControlContract

open VersionControl

/-- One property: what must hold, the repository it starts from, and the
program that observes it. -/
structure Property where
  /-- What must hold, as a sentence. -/
  name : String
  /-- The repository the program starts from. -/
  repository : Model.Repository
  /-- Observes the behaviour; `true` when it holds. -/
  holds : VersionControlM Bool
  /-- Whether it held, and what the program saw, from the same run: what a
  runner says when it does not hold. A property whose failure needs no
  more than its name keeps the default, which sees nothing. -/
  seen : VersionControlM (Bool × String) := (fun held => (held, "")) <$> holds

/-- What a runner says of `property` when it does not hold, having seen
`saw`: its name alone when it saw nothing, else its name and what it saw. -/
def Property.failure (property : Property) (saw : String) : String :=
  if saw.isEmpty then property.name else s!"{property.name}: {saw}"

/-- The status, or `none` when the read failed. -/
def statusOf : VersionControlM (Option Status) := do
  match ← status with
  | .ok read =>
    return some read
  | .error _ =>
    return none

/-- The states of `path` in the status, in order; none when the read
failed. -/
def statesOf (path : String) : VersionControlM (Array FileState) := do
  match ← status with
  | .ok read =>
    return (read.files.filter (·.path == path)).map (·.state)
  | .error _ =>
    return #[]

/-- Whether `path` has exactly the one state `state`. -/
def stateIs (path : String) (state : FileState) : VersionControlM Bool := do
  return (← statesOf path) == #[state]

/-- Whether a write's reply is a success. -/
def succeeded (reply : Except Error Unit) : Bool :=
  reply matches .ok ()

/-- A repository on `main` whose `HEAD`, index and working tree all hold
`files`. -/
def clean (files : Array (String × String)) : Model.Repository :=
  { committed := files, index := files.map fun (path, content) => (path, .file content)
    worktree := files }

/-- `repository` with the working tree's `path` holding `content`. -/
def writing (repository : Model.Repository) (path content : String) : Model.Repository :=
  { repository with worktree := (repository.worktree.filter (·.1 != path)).push (path, content) }

/-- `repository` with `path` gone from the working tree. -/
def removing (repository : Model.Repository) (path : String) : Model.Repository :=
  { repository with worktree := repository.worktree.filter (·.1 != path) }

/-- The repository of property 1: a staged modification, an unstaged
modification, an untracked file, a staged rename and a both-modified
conflict. -/
def criterionRepository : Model.Repository :=
  { committed :=
      #[("conflict.txt", "base\n"), ("old.txt", "moved\n"), ("staged.txt", "one\n"),
        ("unstaged.txt", "one\n")]
    index :=
      #[("conflict.txt", .conflict (some "base\n") (some "ours\n") (some "theirs\n")),
        ("new.txt", .file "moved\n"), ("staged.txt", .file "two\n"),
        ("unstaged.txt", .file "one\n")]
    worktree :=
      #[("conflict.txt", "merged\n"), ("new.txt", "moved\n"), ("staged.txt", "two\n"),
        ("unstaged.txt", "two\n"), ("untracked.txt", "new\n")] }

/-- The status property 1 states of `criterionRepository`. -/
def criterionStatus : Status :=
  { head := .branch "main"
    files :=
      #[{ path := "conflict.txt", state := .conflicted .bothModified },
        { path := "new.txt", state := .renamed "old.txt" none },
        { path := "staged.txt", state := .changed (some .modified) none },
        { path := "unstaged.txt", state := .changed none (some .modified) },
        { path := "untracked.txt", state := .untracked }] }

/-- `text` with its line at row `row` replaced by `line`. -/
def lineSet (text : String) (row : Nat) (line : String) : String :=
  String.join ((linesOf text).set! row line).toList

/-- The lines `1` to `10`, each ended by a line feed. -/
def tenLines : String :=
  String.join ((List.range 10).map fun row => s!"{row + 1}\n")

/-- `tenLines` with row 1 (`2`) changed. -/
def secondChanged : String :=
  lineSet tenLines 1 "two\n"

/-- `tenLines` with rows 1 (`2`) and 8 (`9`) changed: two hunks. -/
def twoChanged : String :=
  lineSet secondChanged 8 "nine\n"

/-- The hunks of `old` against `new`, going `side`, as the editor makes them:
the model's line diff, each with its context from the index. -/
def lineHunks (side : HunkSide) (old new : String) : Array LineHunk :=
  (DiffModel.hunks old new 100000).map (LineHunk.ofTexts side old new)

/-- The index's content of `path`, as `fileAt` reads it; none when it has no
merged file there or the read failed. -/
def indexOf (path : String) : VersionControlM (Option String) := do
  match ← fileAt "" path with
  | .ok content =>
    return content
  | .error _ =>
    return none

/-- Stages the first hunk of `path`'s working-tree content `worktree` against
its index, taken from the index read back: the reply, or a refusal when
there is no such hunk. -/
def stageFirst (path worktree : String) : VersionControlM (Except Error Unit) := do
  let some index ← indexOf path | return .error (.unparsable "no index content")
  match (lineHunks .stage index worktree)[0]? with
  | some hunk =>
    stageHunk path hunk
  | none =>
    return .error (.unparsable "no hunk")

/-- Whether a refusal's message holds each line of `printed`. -/
def saidEach (printed : String) : Except Error Unit → Bool
  | .error (.failed _ message) =>
    (linesOf printed).all fun line => (message.splitOn line.trimAsciiEnd.toString).length > 1
  | _ => false

/-- What the hook of the hook refusal prints: its first line on its standard
output, its second on its standard error. -/
def hookSays : String :=
  "the hook says no on its output\nthe hook says no on its error\n"

/-- The repository of the hook refusal: `a.txt` committed as `one`, staged and
written as `two`, and a pre-commit hook that refuses every commit, printing
`hookSays`. -/
def hookRefusalRepository : Model.Repository :=
  { committed := #[("a.txt", "one\n")], index := #[("a.txt", .file "two\n")]
    worktree := #[("a.txt", "two\n")]
    hook := some hookSays }

/-- How a commit answered, for a failure's message: `ok`; a refusal's exit
and its whole message, quoted, never only its first line
(`Error.describe`); and any other error as it is, so a run that could not
start or ran past its time limit (`couldNotRun`) shows. -/
def answered : Except Error Unit → String
  | .ok () => "ok"
  | .error (.failed exit message) => s!"{repr exit} with the message {repr message}"
  | .error error => s!"{repr error}"

/-- The hook refusal's program, a commit, then `a.txt` read at `HEAD` and in
the index, and its three conjuncts: the commit fails with every line of
`hookSays`, `HEAD`'s `a.txt` is `one` and the index's is `two`. Whether they
held, and what it saw: how the commit answered, and both reads. -/
def hookRefusalSeen : VersionControlM (Bool × String) := do
  let committed ← commit { message := "refused\n" }
  let head ← fileAt "HEAD" "a.txt"
  let index ← indexOf "a.txt"
  let held := saidEach hookSays committed && head == .ok (some "one\n") && index == some "two\n"
  return (held,
      s!"the commit answered {answered committed}; HEAD's a.txt is {repr head}; the index's a.txt is {repr index}")

/-- The interface's properties of hunks and commits (phase 3). -/
def hunkProperties : List Property :=
  [{  name :=
        "criterion 1: staging one hunk of a file with two changed hunks stages that hunk alone"
      repository := writing (clean #[("a.txt", tenLines)]) "a.txt" twoChanged
      holds := do
        let hunks := lineHunks .stage tenLines twoChanged
        let some first := hunks[0]? | return false
        let staged ← stageHunk "a.txt" first
        return hunks.size == 2 && succeeded staged && (← indexOf "a.txt") == some secondChanged &&
            (← stateIs "a.txt" (.changed (some .modified) (some .modified))) },
    { name :=
        "staging a file's second hunk after its first is staged leaves the index as the working tree"
      repository := writing (clean #[("a.txt", tenLines)]) "a.txt" twoChanged
      holds := do
        let first ← stageFirst "a.txt" twoChanged
        let second ← stageFirst "a.txt" twoChanged
        return succeeded first && succeeded second && (← indexOf "a.txt") == some twoChanged &&
            (← stateIs "a.txt" (.changed (some .modified) none)) },
    { name :=
        "staging one of two changes three lines apart stages it alone: its context overlaps the other change and is the index's"
      repository :=
        writing (clean #[("a.txt", tenLines)]) "a.txt" (lineSet secondChanged 4 "five\n")
      holds := do
        let staged ← stageFirst "a.txt" (lineSet secondChanged 4 "five\n")
        return succeeded staged && (← indexOf "a.txt") == some secondChanged },
    { name := "unstaging one of two staged hunks leaves the index HEAD's with the other hunk"
      repository :=
        { committed := #[("a.txt", tenLines)], index := #[("a.txt", .file twoChanged)]
          worktree := #[("a.txt", twoChanged)] }
      holds := do
        let some first := (lineHunks .unstage tenLines twoChanged)[0]? | return false
        let unstaged ← unstageHunk "a.txt" first
        return succeeded unstaged && (← indexOf "a.txt") == some (lineSet tenLines 8 "nine\n") &&
            (← stateIs "a.txt" (.changed (some .modified) (some .modified))) },
    { name := "a hunk whose lines are not in the index is refused, and the index is as it was"
      repository := writing (clean #[("a.txt", tenLines)]) "a.txt" twoChanged
      holds := do
        let staged ← stageHunk "a.txt" (LineHunk.make 0 0 "" "nowhere\n" "else\n" "")
        let unstaged ← unstageHunk "a.txt" (LineHunk.make 0 0 "" "nowhere\n" "else\n" "")
        return !succeeded staged && !succeeded unstaged && (← indexOf "a.txt") == some tenLines },
    { name :=
        "a hunk changing a last line without a line feed, and one adding the line feed, each stage exactly"
      repository :=
        writing (writing (clean #[("c.txt", "a\nb\nc"), ("f.txt", "a\nb\nc")]) "c.txt" "a\nb\nC")
          "f.txt" "a\nb\nc\n"
      holds := do
        let changed ← stageFirst "c.txt" "a\nb\nC"
        let fed ← stageFirst "f.txt" "a\nb\nc\n"
        return succeeded changed && succeeded fed && (← indexOf "c.txt") == some "a\nb\nC" &&
            (← indexOf "f.txt") == some "a\nb\nc\n" },
    { name :=
        "a hunk of CRLF lines stages with its carriage returns, and an added line ending in spaces keeps them"
      repository :=
        writing
          (writing (clean #[("crlf.txt", "a\r\nb\r\nc\r\n"), ("spaces.txt", "a\nb\n")]) "crlf.txt"
            "a\r\nB\r\nc\r\n")
          "spaces.txt" "a\nb\nc  \n"
      holds := do
        let crlf ← stageFirst "crlf.txt" "a\r\nB\r\nc\r\n"
        let spaces ← stageFirst "spaces.txt" "a\nb\nc  \n"
        return succeeded crlf && succeeded spaces &&
            (← indexOf "crlf.txt") == some "a\r\nB\r\nc\r\n" &&
            (← indexOf "spaces.txt") == some "a\nb\nc  \n" },
    { name := "a hunk of a path with a space and of a non-ASCII path stages"
      repository :=
        writing
          (writing (clean #[("with space.txt", "one\n"), ("héllo.txt", "one\n")]) "with space.txt"
            "two\n")
          "héllo.txt" "two\n"
      holds := do
        let spaced ← stageFirst "with space.txt" "two\n"
        let accented ← stageFirst "héllo.txt" "two\n"
        return succeeded spaced && succeeded accented &&
            (← indexOf "with space.txt") == some "two\n" &&
            (← indexOf "héllo.txt") == some "two\n" },
    { name := "a hunk into a file the index holds empty stages"
      repository := writing (clean #[("e.txt", "")]) "e.txt" "a\nb\n"
      holds := do
        let staged ← stageFirst "e.txt" "a\nb\n"
        return succeeded staged && (← indexOf "e.txt") == some "a\nb\n" },
    { name :=
        "committing a staged change makes HEAD the index, and the status then shows only the unstaged change"
      repository :=
        { committed := #[("a.txt", "one\n")], index := #[("a.txt", .file "two\n")]
          worktree := #[("a.txt", "three\n")] }
      holds := do
        let committed ← commit { message := "a message\n" }
        return succeeded committed && (← fileAt "HEAD" "a.txt") == .ok (some "two\n") &&
            (← stateIs "a.txt" (.changed none (some .modified))) },
    { name := "committing on an unborn branch makes its first commit"
      repository := { index := #[("a.txt", .file "a\n")], worktree := #[("a.txt", "a\n")] }
      holds := do
        let committed ← commit { message := "first\n" }
        return succeeded committed && (← fileAt "HEAD" "a.txt") == .ok (some "a\n") &&
            (← statusOf) == some { head := .branch "main" } },
    { name := "committing with nothing staged is refused, and HEAD is as it was"
      repository := writing (clean #[("a.txt", "one\n")]) "a.txt" "two\n"
      holds := do
        let before ← statusOf
        let committed ← commit { message := "nothing\n" }
        return !succeeded committed && (← fileAt "HEAD" "a.txt") == .ok (some "one\n") &&
            before.isSome &&
            (← statusOf) == before },
    { name :=
        "committing with a conflicted file is refused with status 128 before a hook runs, and HEAD and the index are as they were"
      repository :=
        { committed := #[("a.txt", "one\n"), ("c.txt", "base\n")]
          index :=
            #[("a.txt", .file "two\n"),
              ("c.txt", .conflict (some "base\n") (some "ours\n") (some "theirs\n"))]
          worktree := #[("a.txt", "two\n"), ("c.txt", "merged\n")]
          hook := some "the hook ran\n" }
      holds := do
        let before ← statusOf
        let committed ← commit { message := "conflicted\n" }
        return committed matches .error (.failed (.code 128) _) &&
            saidEach "error: Committing is not possible because you have unmerged files."
              committed &&
            !saidEach "the hook ran" committed &&
            (← fileAt "HEAD" "a.txt") == .ok (some "one\n") &&
            (← indexOf "a.txt") == some "two\n" &&
            before.isSome &&
            (← statusOf) == before },
    { name :=
        "a commit a hook refuses fails with every line the hook printed on either stream, and HEAD and the index are as they were"
      repository := hookRefusalRepository
      holds := (·.1) <$> hookRefusalSeen
      seen := hookRefusalSeen }]

/-- The directory named `name` beside `path`: in the directory that holds
`path`, spelled with one separator under the root. -/
def beside (path : System.FilePath) (name : String) : System.FilePath :=
  match path.parent with
  | some parent => if parent.toString == "/" then ⟨"/" ++ name⟩ else parent / name
  | none => name

/-- The worktrees, and the main one, the first; none when the read failed or
listed none. -/
def listed : VersionControlM (Option (Array Worktree × Worktree)) := do
  match ← worktrees with
  | .ok all =>
    return all[0]?.map (all, ·)
  | .error _ =>
    return none

/-- The local branches' names, or none when the read failed. -/
def branchesOf : VersionControlM (Option (Array String)) := do
  return (← branches).toOption.map (·.locals.map (·.name))

/-- Whether a reply is a refusal before anything ran (`Error.invalid`). -/
def invalidReply {α : Type} : Except Error α → Bool
  | .error (.invalid _) => true
  | _ => false

/-- The changed files of `revision` against `against`, or none when the
request was refused. -/
def changedFiles (revision against : String) : VersionControlM (Option (Array FileChange)) := do
  return ((← changes revision against).toOption).map (·.files)

/-- A repository on `main` whose `HEAD` holds `files` and has the parent `B`,
which holds `base`, with the branches `branches`, each a name and a commit
of `commits`. -/
def forked (base files : Array (String × String)) (commits : Array (String × Model.Commit))
    (branches : Array (String × String)) : Model.Repository :=
  { clean files with
    commits := #[("B", { files := base })] ++ commits, parents := #["B"], branches }

/-- The interface's properties of worktrees, branches and a branch's change
(phase 4). Paths are never written into a property: each takes the main
worktree's path from the `worktrees` reply and names the others beside it
(`beside`), so the same program holds of the model's root and of a
temporary directory. -/
def worktreeProperties : List Property :=
  [{  name :=
        "criterion 3: creating a worktree for a new branch and then removing it leaves the worktree list as it was, with the worktree on its branch in between"
      repository := clean #[("a.txt", "a\n")]
      holds := do
        let some (before, main) ← listed | return false
        let path := beside main.path "feature"
        let added ← addWorktree path "feature" (some "HEAD")
        let during ← worktrees
        let removed ← removeWorktree path
        let after ← worktrees
        let names ← branchesOf
        return succeeded added &&
            during == .ok (before ++ #[{ path, head := .branch "feature" }]) &&
            succeeded removed &&
            after == .ok before &&
            names == some #["feature", "main"] },
    { name := "a repository with no linked worktree lists its main worktree alone, on its branch"
      repository := clean #[("a.txt", "a\n")]
      holds := do
        let some (all, main) ← listed | return false
        return all.size == 1 && main.head == .branch "main" && main.path.isAbsolute },
    { name := "a detached main worktree is listed as detached"
      repository := { clean #[("a.txt", "a\n")] with head := .detached }
      holds := do
        let some (all, main) ← listed | return false
        return all.size == 1 && main.head == .detached },
    { name :=
        "linked worktrees are listed after the main one in path order, each with its branch, a detached one as detached"
      repository :=
        { clean #[("a.txt", "a\n")] with
          branches := #[("b", "head")]
          linked :=
            #[{ path := "/b-wt", branch := some "b" }, { path := "/a-wt", branch := none }] }
      holds := do
        let some (all, main) ← listed | return false
        return all ==
            #[main, { path := beside main.path "a-wt", head := .detached },
              { path := beside main.path "b-wt", head := .branch "b" }] },
    { name := "creating a worktree on an existing branch checks that branch out there"
      repository := { clean #[("a.txt", "a\n")] with branches := #[("b", "head")] }
      holds := do
        let some (before, main) ← listed | return false
        let path := beside main.path "b-wt"
        let added ← addWorktree path "b"
        return succeeded added &&
            (← worktrees) == .ok (before ++ #[{ path, head := .branch "b" }]) },
    { name :=
        "creating a worktree for a branch that exists, or at the main worktree's path, is refused, and the list and the branches are as they were"
      repository := { clean #[("a.txt", "a\n")] with branches := #[("b", "head")] }
      holds := do
        let some (before, main) ← listed | return false
        let names ← branchesOf
        let existing ← addWorktree (beside main.path "x") "b" (some "HEAD")
        let atRoot ← addWorktree main.path "z" (some "HEAD")
        return !succeeded existing && !succeeded atRoot && (← worktrees) == .ok before &&
            names.isSome &&
            (← branchesOf) == names },
    { name := "creating a worktree on a branch checked out elsewhere is refused"
      repository :=
        { clean #[("a.txt", "a\n")] with
          branches := #[("b", "head")], linked := #[{ path := "/b-wt", branch := some "b" }] }
      holds := do
        let some (before, main) ← listed | return false
        let onMain ← addWorktree (beside main.path "x") "main"
        let onB ← addWorktree (beside main.path "y") "b"
        return onMain matches .error (.failed (.code 128) _) &&
            onB matches .error (.failed (.code 128) _) &&
            (← worktrees) == .ok before },
    { name :=
        "creating a worktree from a start that is not there, or on a branch that is not there, is refused, and no branch is made"
      repository := clean #[("a.txt", "a\n")]
      holds := do
        let some (before, main) ← listed | return false
        let fromNothing ← addWorktree (beside main.path "x") "n" (some "nope")
        let onNothing ← addWorktree (beside main.path "y") "nope"
        return fromNothing matches .error (.failed (.code 128) _) &&
            onNothing matches .error (.failed (.code 128) _) &&
            (← worktrees) == .ok before &&
            (← branchesOf) == some #["main"] },
    { name :=
        "creating a worktree on a name that is a tag or a commit's id, and no branch, is refused with status 128, and the list and the branches are as they were"
      repository := { clean #[("a.txt", "a\n")] with revisions := #[("v1", #[("a.txt", "v\n")])] }
      holds := do
        let some (before, main) ← listed | return false
        let some head := ((← changes "HEAD" "HEAD").toOption).map (·.base) | return false
        let onTag ← addWorktree (beside main.path "x") "v1"
        let onId ← addWorktree (beside main.path "y") head
        return onTag matches .error (.failed (.code 128) _) &&
            onId matches .error (.failed (.code 128) _) &&
            (← worktrees) == .ok before &&
            (← branchesOf) == some #["main"] },
    { name :=
        "creating a worktree for a new branch at an existing worktree's path spelled with a trailing separator or through .., or in a directory that holds a file and is no worktree, is refused with status 128, and the list and the branches are as they were"
      repository :=
        { clean #[("a.txt", "a\n")] with
          branches := #[("b", "head")], linked := #[{ path := "/w", branch := some "b" }]
          occupied := #["/full"] }
      holds := do
        let some (before, main) ← listed | return false
        let names ← branchesOf
        let linked := beside main.path "w"
        let slashed ← addWorktree ⟨linked.toString ++ "/"⟩ "f1" (some "HEAD")
        let dotted ← addWorktree (linked / ".." / "w") "f2" (some "HEAD")
        let full ← addWorktree (beside main.path "full") "f3" (some "HEAD")
        return slashed matches .error (.failed (.code 128) _) &&
            dotted matches .error (.failed (.code 128) _) &&
            full matches .error (.failed (.code 128) _) &&
            (← worktrees) == .ok before &&
            names == some #["b", "main"] &&
            (← branchesOf) == names },
    { name :=
        "removing a worktree with an untracked file in it is refused with status 128, and it is still listed"
      repository :=
        { clean #[("a.txt", "a\n")] with
          linked := #[{ path := "/w", branch := none, dirty := true }] }
      holds := do
        let some (before, main) ← listed | return false
        let removed ← removeWorktree (beside main.path "w")
        return removed matches .error (.failed (.code 128) _) && (← worktrees) == .ok before },
    { name :=
        "removing the main worktree, or a path that is no worktree, is refused with status 128"
      repository := clean #[("a.txt", "a\n")]
      holds := do
        let some (before, main) ← listed | return false
        let removedMain ← removeWorktree main.path
        let removedNothing ← removeWorktree (beside main.path "nowhere")
        return removedMain matches .error (.failed (.code 128) _) &&
            removedNothing matches .error (.failed (.code 128) _) &&
            (← worktrees) == .ok before },
    { name :=
        "a name that starts with - is refused before anything runs, and a relative worktree path too"
      repository := { clean #[("a.txt", "a\n")] with branches := #[("b", "head")] }
      holds := do
        let some (before, main) ← listed | return false
        let path := beside main.path "x"
        let replies :=
          #[← changes "-x" "main", ← changes "main" "--all"].map invalidReply ++
            #[← addWorktree path "-b" (some "HEAD"), ← addWorktree path "n" (some "-x"),
                  ← addWorktree "relative" "n" (some "HEAD"), ← removeWorktree "relative"].map
              invalidReply
        return replies.all id && (← worktrees) == .ok before &&
            (← branchesOf) == some #["b", "main"] },
    { name :=
        "branches lists every local branch in byte order, and an unborn checked-out branch is not among them"
      repository :=
        { index := #[("a.txt", .file "a\n")], worktree := #[("a.txt", "a\n")]
          commits := #[("C", { files := #[("c.txt", "c\n")] })]
          branches := #[("b", "C"), ("a/x", "C")] }
      holds := return (← branchesOf) == some #["a/x", "b"] },
    { name :=
        "criterion 4 on the model's terms: a branch's change against main is each file changed since their merge base, with its old and new content, and main's later commits are not in it"
      repository :=
        forked #[("a", "1\n"), ("b", "b\n"), ("d", "d\n")]
          #[("a", "1\n"), ("b", "b\n"), ("d", "d\n"), ("m", "m\n")]
          #[("F", { parents := #["B"], files := #[("a", "2\n"), ("b", "b\n"), ("c", "new\n")] })]
          #[("feature", "F")]
      holds := do
        match ← changes "feature" "main" with
        | .error _ =>
          return false
        | .ok change =>
          return change.files ==
                #[{ path := "a", old := some "1\n", new := some "2\n" },
                  { path := "c", old := none, new := some "new\n" },
                  { path := "d", old := some "d\n", new := none }] &&
              (← fileAt change.base "a") == .ok (some "1\n") &&
              (← fileAt change.base "m") == .ok none },
    { name :=
        "a branch made from HEAD stays where it was when main commits after: its change against main is empty, and main's against it is the committed file"
      repository := writing (clean #[("a.txt", "one\n")]) "a.txt" "two\n"
      holds := do
        let some (_, main) ← listed | return false
        let added ← addWorktree (beside main.path "f") "f" (some "HEAD")
        let staged ← stage #["a.txt"]
        let committed ← commit { message := "two\n" }
        return succeeded added && succeeded staged && succeeded committed &&
            (← changedFiles "f" "main") == some #[] &&
            (← changedFiles "main" "f") ==
              some #[{ path := "a.txt", old := some "one\n", new := some "two\n" }] },
    { name :=
        "a file moved on a branch is its old path deleted and its new path added, and a copied file an addition, under a config that asks for copies"
      repository :=
        forked #[("a.txt", "moved\n"), ("k.txt", "kept\n")]
          #[("a.txt", "moved\n"), ("k.txt", "kept\n")]
          #[("M",
              { parents := #["B"]
                files := #[("b.txt", "moved\n"), ("c.txt", "kept\n"), ("k.txt", "kept\n")] })]
          #[("mv", "M")]
      holds := do
        return (← changedFiles "mv" "main") ==
            some
              #[{ path := "a.txt", old := some "moved\n", new := none },
                { path := "b.txt", old := none, new := some "moved\n" },
                { path := "c.txt", old := none, new := some "kept\n" }] },
    { name := "a change keeps a byte that is not UTF-8 as its escape, and a path with a space whole"
      repository :=
        forked #[("with space.txt", "a\n")] #[("with space.txt", "a\n")]
          #[("X",
              { parents := #["B"]
                files := #[("with space.txt", "a".push (Char.ofNat 0x10DC80) ++ "\n")] })]
          #[("x", "X")]
      holds := do
        return (← changedFiles "x" "main") ==
            some
              #[{ path := "with space.txt", old := some "a\n"
                  new := some ("a".push (Char.ofNat 0x10DC80) ++ "\n") }] },
    { name :=
        "a revision that is not there is refused with status 1 as not a commit, on either side, and two with no merge base with status 1 as such"
      repository := { clean #[("a.txt", "a\n")] with revisions := #[("v1", #[("o.txt", "o\n")])] }
      holds := do
        return (← changes "nope" "main") == .error (.failed (.code 1) "nope is not a commit") &&
            (← changes "main" "nope") == .error (.failed (.code 1) "nope is not a commit") &&
            (← changes "v1" "main") ==
              .error (.failed (.code 1) "v1 and main have no merge base") },
    { name := "fileAt of a branch is that branch's content, and of the checked-out branch HEAD's"
      repository :=
        { clean #[("a.txt", "a\n")] with
          commits := #[("F", { files := #[("a.txt", "b\n")] })], branches := #[("b", "F")] }
      holds := do
        return (← fileAt "b" "a.txt") == .ok (some "b\n") &&
            (← fileAt "main" "a.txt") == .ok (some "a\n") &&
            (← fileAt "HEAD" "a.txt") == .ok (some "a\n") }]

/-- Who wrote a commit of a property's repository: `author` at `time`, with
the commit's own id as its subject. -/
def authoredBy (author : String) (time : Nat) : Authored :=
  { author, time, subject := "" }

/-- `B`'s `a.txt` in `historyRepository`. -/
def historyBase : String :=
  "1\nthe second line\n3\n"

/-- `F`'s `a.txt` in `historyRepository`: its second line changed a little,
so that git's heuristic for an ignored commit would hand that line to `B`
were the hostile config's `blame.ignoreRevsFile` read. -/
def historyChanged : String :=
  "1\nthe second line, changed\n3\n"

/-- The repository of the log and blame properties: on `main`, `HEAD` adds
the line `4` to `a.txt` over the merge `M`, whose first parent `F`, written
by `b` a day after the others, changed the second line of `B`'s `a.txt`,
and whose second parent `S` added `s.txt` to `B`. -/
def historyRepository : Model.Repository :=
  { clean
      #[("a.txt", historyChanged ++ "4\n"),
        ("s.txt",
          "s\n")] with
    commits :=
      #[("B", { files := #[("a.txt", historyBase)] }),
        ("F",
          { parents := #["B"], files := #[("a.txt", historyChanged)]
            authored := authoredBy "b" 1767312000 }),
        ("S", { parents := #["B"], files := #[("a.txt", historyBase), ("s.txt", "s\n")] }),
        ("M", { parents := #["F", "S"], files := #[("a.txt", historyChanged), ("s.txt", "s\n")] })]
    parents := #["M"] }

/-- The lines `1` to `10`, the sixth `six`. -/
def sixChanged : String :=
  lineSet tenLines 5 "six\n"

/-- A repository whose `HEAD`, on `main`, is the branch `old` with its last
commit amended: `base` names `B`; `old` is `P`, which adds `p.txt`, then
`Q`, which adds `q.txt` holding `tenLines` and has `HEAD`'s subject; `HEAD`
is `P`, then `q.txt` holding `sixChanged`. -/
def amendedRepository : Model.Repository :=
  { clean
      #[("a.txt", "a\n"), ("p.txt", "p\n"),
        ("q.txt",
          sixChanged)] with
    commits :=
      #[("B", { files := #[("a.txt", "a\n")] }),
        ("P", { parents := #["B"], files := #[("a.txt", "a\n"), ("p.txt", "p\n")] }),
        ("Q",
          { parents := #["P"], files := #[("a.txt", "a\n"), ("p.txt", "p\n"), ("q.txt", tenLines)]
            authored := { authoredBy "a" 1767225600 with subject := "head" } })]
    parents := #["P"], branches := #[("base", "B"), ("old", "Q")] }

/-- The pairs of the range-diff of `base..old` against `base..new`, or none
when it was refused. -/
def rangePairs (base old new : String) : VersionControlM (Option (Array RangePair)) := do
  return ((← rangeDiff base old new).toOption).map (·.pairs)

/-- The interface's properties of a branch's history: its log, a file's
blame, two ranges compared, and the commit a change was read at (phase 5).
No id is ever written into a property: ids come from replies, and authors,
times and subjects are compared. -/
def historyProperties : List Property :=
  [{  name :=
        "a branch's log lists its commits newest first along first parents, each with its parents, author, time and subject"
      repository := historyRepository
      holds := do
        let .ok entries ← log "main" 10 | return false
        let linked :=
          (List.range (entries.size - 1)).all fun index =>
            (entries[index]?.bind (·.parents[0]?)) == (entries[index + 1]?.map (·.id))
        let merge := entries[1]?.map (·.parents)
        return entries.map (·.authored.subject) == #["head", "M", "F", "B"] &&
            entries.map (·.authored.author) == #["a", "a", "b", "a"] &&
            entries.map (·.authored.time) == #[1767225600, 1767225600, 1767312000, 1767225600] &&
            linked &&
            (merge.map (·.size)) == some 2 &&
            (merge.bind (·[1]?)).any (fun second => !entries.any (·.id == second)) &&
            (entries.back?.map (·.parents)) == some #[] },
    { name := "a log asked for two commits gives the two newest"
      repository := historyRepository
      holds := do
        let .ok entries ← log "HEAD" 2 | return false
        return entries.map (·.authored.subject) == #["head", "M"] },
    { name :=
        "a log of a name that is not a commit, or of an unborn HEAD, is refused with status 1 as not a commit; a dashed name is refused before anything runs"
      repository := { index := #[("a.txt", .file "a\n")], worktree := #[("a.txt", "a\n")] }
      holds := do
        return (← log "nope" 1) == .error (.failed (.code 1) "nope is not a commit") &&
            invalidReply (← log "-x" 1) &&
            (← log "HEAD" 1) == .error (.failed (.code 1) "HEAD is not a commit") },
    { name :=
        "blame gives each line of a file its last commit and that commit's author, through a commit that changed one line"
      repository := historyRepository
      holds := do
        let .ok (some blamed) ← blame "HEAD" "a.txt" | return false
        let authoredOf (id : String) : Option Authored :=
          (blamed.commits.find? (·.1 == id)).map (·.2)
        let lines := blamed.lines.map fun line => (line.text, authoredOf line.id)
        return lines.map (·.1) == #["1", "the second line, changed", "3", "4"] &&
            lines.map (fun (_, authored) => authored.map (·.subject)) ==
              #[some "B", some "F", some "B", some "head"] &&
            lines.map (fun (_, authored) => authored.map (·.author)) ==
              #[some "a", some "b", some "a", some "a"] &&
            lines.map (fun (_, authored) => authored.map (·.time)) ==
              #[some 1767225600, some 1767312000, some 1767225600, some 1767225600] &&
            blamed.commits.map (·.2.subject) == #["B", "F", "head"] },
    { name :=
        "blame of a path the revision lacks is none, and of a name that is not a commit refused with status 1"
      repository := historyRepository
      holds := do
        return (← blame "HEAD" "nope.txt") == .ok none &&
            (← blame "nope" "a.txt") == .error (.failed (.code 1) "nope is not a commit") &&
            invalidReply (← blame "-x" "a.txt") },
    { name :=
        "range-diff of a branch whose last commit was amended pairs the first =, the amended !"
      repository := amendedRepository
      holds := do
        return (← rangePairs "base" "old" "HEAD") ==
            some
              #[{ old := some 1, new := some 1, relation := .same },
                { old := some 2, new := some 2, relation := .changed }] },
    { name :=
        "range-diff of a branch rebased past a commit of main on another file pairs every commit ="
      repository :=
        { clean
            #[("a.txt", "a\n"), ("u.txt", "u\n"), ("p.txt", "p\n"),
              ("q.txt",
                tenLines)] with
          commits :=
            #[("B", { files := #[("a.txt", "a\n")] }),
              ("U", { parents := #["B"], files := #[("a.txt", "a\n"), ("u.txt", "u\n")] }),
              ("P", { parents := #["B"], files := #[("a.txt", "a\n"), ("p.txt", "p\n")] }),
              ("Q",
                { parents := #["P"]
                  files := #[("a.txt", "a\n"), ("p.txt", "p\n"), ("q.txt", tenLines)]
                  authored := { authoredBy "a" 1767225600 with subject := "head" } }),
              ("P2",
                { parents := #["U"],
                  files := #[("a.txt", "a\n"), ("u.txt", "u\n"), ("p.txt", "p\n")]
                  authored := { authoredBy "a" 1767225600 with subject := "P" } })]
          parents := #["P2"], branches := #[("up", "U"), ("old", "Q")] }
      holds := do
        return (← rangePairs "up" "old" "HEAD") ==
            some
              #[{ old := some 1, new := some 1, relation := .same },
                { old := some 2, new := some 2, relation := .same }] },
    { name :=
        "range-diff of a branch that dropped a commit and gained one on other files gives < then >, in git's order"
      repository :=
        { clean
            #[("a.txt", "a\n"), ("p.txt", "p\n"),
              ("y.txt",
                "y\n")] with
          commits :=
            #[("B", { files := #[("a.txt", "a\n")] }),
              ("P", { parents := #["B"], files := #[("a.txt", "a\n"), ("p.txt", "p\n")] }),
              ("X",
                { parents := #["P"],
                  files := #[("a.txt", "a\n"), ("p.txt", "p\n"), ("x.txt", "x\n")] })]
          parents := #["P"], branches := #[("base", "B"), ("old", "X")] }
      holds := do
        return (← rangePairs "base" "old" "HEAD") ==
            some
              #[{ old := some 1, new := some 1, relation := .same },
                { old := some 2, new := none, relation := .removed },
                { old := none, new := some 2, relation := .added }] },
    { name := "range-diff of a name that is not a commit is refused with status 1"
      repository := amendedRepository
      holds := do
        return (← rangeDiff "nope" "old" "HEAD") ==
              .error (.failed (.code 1) "nope is not a commit") &&
            (← rangeDiff "base" "old" "nope") ==
              .error (.failed (.code 1) "nope is not a commit") &&
            invalidReply (← rangeDiff "base" "-x" "HEAD") },
    { name :=
        "a change's tip is its revision's commit, and a change against \"\" is every file of the revision added, with an empty base"
      repository := historyRepository
      holds := do
        let .ok entries ← log "HEAD" 10 | return false
        let some head := entries[0]? | return false
        let some root := entries.back? | return false
        let .ok change ← changes "HEAD" "main" | return false
        let .ok added ← changes root.id "" | return false
        return change.tip == head.id && change.files.isEmpty && added.tip == root.id &&
            added.base == "" &&
            added.files == #[{ path := "a.txt", old := none, new := some historyBase }] }]

/-- The working tree's content of `path`, read the one way the interface can
read it: staged, then the index read back. So it moves the index, and a
property reads it last; none when the path is gone from the working tree. -/
def worktreeOf (path : String) : VersionControlM (Option String) := do
  match ← stage #[path] with
  | .ok () =>
    indexOf path
  | .error _ =>
    return none

/-- `tenLines` with rows 1 (`2`) and 2 (`3`) changed to `two` and `three`:
one hunk of two removed and two added lines. -/
def twoByTwo : String :=
  lineSet (lineSet tenLines 1 "two\n") 2 "three\n"

/-- The partial hunk of the selected `removed` and `added` lines of the first
hunk of `old` against `new`, going `side` (`LineHunk.partial`). -/
def partialOf (side : HunkSide) (old new : String) (removed added : Array Nat) : Option LineHunk :=
  ((lineHunks side old new)[0]?).bind (·.partial side removed added)

/-- The working file of the property that discards the copy at its own row:
four new lines, then the index's `twiceIndex` with its row 13 changed, so
the second hunk's lines are in it twice: at its own row, 14, and at row 7,
nearer its row in the index, 10, than its own is. -/
def twiceWorktree : String :=
  "n1\nn2\nn3\nn4\n0\n1\n2\np\nq\nr\nX\ns\nt\nu\np\nq\nr\nX\ns\nt\nu\nv\n"

/-- The index of that property: the block `p q r X s t u` at row 3, and `p q
r x s t u` at row 10. -/
def twiceIndex : String :=
  "0\n1\n2\np\nq\nr\nX\ns\nt\nu\np\nq\nr\nx\ns\nt\nu\nv\n"

/-- The interface's properties of discarding, and of staging, unstaging and
discarding a selection of a hunk's lines (magit-porcelain phase 2). A working
file is read only through `worktreeOf`, which stages it, so last; the status,
which reads it unchanged, comes first. -/
def discardProperties : List Property :=
  [{  name :=
        "discarding an unstaged hunk reverts it in the working file alone, and the index is as it was"
      repository := writing (clean #[("a.txt", tenLines)]) "a.txt" twoChanged
      holds := do
        let some first := (lineHunks .discard tenLines twoChanged)[0]? | return false
        let discarded ← VersionControl.discard (.hunk "a.txt" first)
        return succeeded discarded && (← indexOf "a.txt") == some tenLines &&
            (← worktreeOf "a.txt") == some (lineSet tenLines 8 "nine\n") },
    { name :=
        "discarding one of two unstaged changes three lines apart reverts it alone: its context overlaps the other change and is the working file's"
      repository :=
        writing (clean #[("a.txt", tenLines)]) "a.txt" (lineSet secondChanged 4 "five\n")
      holds := do
        let some first :=
          (lineHunks .discard tenLines (lineSet secondChanged 4 "five\n"))[0]? | return false
        let discarded ← VersionControl.discard (.hunk "a.txt" first)
        return succeeded discarded &&
            (← worktreeOf "a.txt") == some (lineSet tenLines 4 "five\n") },
    { name :=
        "discarding a staged hunk, unstaged and then discarded, removes the change from the index and from a working file with an unstaged line above it, where it applies at an offset"
      repository :=
        { committed := #[("a.txt", tenLines)],
          index := #[("a.txt", .file (lineSet tenLines 8 "nine\n"))]
          worktree := #[("a.txt", "0\n" ++ lineSet tenLines 8 "nine\n")] }
      holds := do
        let some hunk :=
          (lineHunks .unstage tenLines (lineSet tenLines 8 "nine\n"))[0]? | return false
        let unstaged ← unstageHunk "a.txt" hunk
        let discarded ← VersionControl.discard (.hunk "a.txt" hunk)
        return succeeded unstaged && succeeded discarded && (← indexOf "a.txt") == some tenLines &&
            (← worktreeOf "a.txt") == some ("0\n" ++ tenLines) },
    { name :=
        "a discarded hunk whose lines are in the working file both at its own row and at its row in the index reverts the copy at its own row"
      repository := writing (clean #[("a.txt", twiceIndex)]) "a.txt" twiceWorktree
      holds := do
        let hunks := lineHunks .discard twiceIndex twiceWorktree
        let some second := hunks[1]? | return false
        let discarded ← VersionControl.discard (.hunk "a.txt" second)
        return hunks.size == 2 && second.newLine == 14 && second.oldLine == 10 &&
            succeeded discarded &&
            (← worktreeOf "a.txt") == some ("n1\nn2\nn3\nn4\n" ++ twiceIndex) },
    { name :=
        "criterion 3: staging a selection of some of a hunk's removed and added lines leaves the index changed by those lines only"
      repository := writing (clean #[("a.txt", tenLines)]) "a.txt" twoByTwo
      holds := do
        let some hunk := partialOf .stage tenLines twoByTwo #[1] #[0] | return false
        let staged ← stageHunk "a.txt" hunk
        return succeeded staged && (← indexOf "a.txt") == some (lineSet tenLines 2 "two\n") },
    { name :=
        "unstaging a selection within a staged hunk removes exactly those lines from the index"
      repository :=
        { committed := #[("a.txt", tenLines)], index := #[("a.txt", .file twoByTwo)]
          worktree := #[("a.txt", twoByTwo)] }
      holds := do
        let some hunk := partialOf .unstage tenLines twoByTwo #[1] #[0] | return false
        let unstaged ← unstageHunk "a.txt" hunk
        return succeeded unstaged &&
            (← indexOf "a.txt") == some (lineSet (lineSet tenLines 1 "3\n") 2 "three\n") },
    { name :=
        "discarding a selection within an unstaged hunk reverts exactly those lines in the working file"
      repository := writing (clean #[("a.txt", tenLines)]) "a.txt" twoByTwo
      holds := do
        let some hunk := partialOf .discard tenLines twoByTwo #[1] #[0] | return false
        let discarded ← VersionControl.discard (.hunk "a.txt" hunk)
        return succeeded discarded && (← indexOf "a.txt") == some tenLines &&
            (← worktreeOf "a.txt") == some (lineSet (lineSet tenLines 1 "3\n") 2 "three\n") },
    { name :=
        "discarding files restores a modified and a deleted working file from the index, and the index is as it was"
      repository :=
        { committed := #[("a.txt", "one\n"), ("b.txt", "b\n")]
          index := #[("a.txt", .file "two\n"), ("b.txt", .file "b\n")]
          worktree := #[("a.txt", "three\n")] }
      holds := do
        let discarded ← VersionControl.discard (.files #["a.txt", "b.txt"])
        return succeeded discarded &&
            (← statusOf) ==
              some
                { head := .branch "main"
                  files := #[{ path := "a.txt", state := .changed (some .modified) none }] } &&
            (← indexOf "a.txt") == some "two\n" &&
            (← worktreeOf "b.txt") == some "b\n" },
    { name :=
        "discarding files with a path the index lacks is refused with status 1, and the path it holds is restored all the same"
      repository := writing (clean #[("a.txt", "a\n")]) "a.txt" "x\n"
      holds := do
        let discarded ← VersionControl.discard (.files #["nope.txt", "a.txt"])
        return discarded matches .error (.failed (.code 1) _) &&
            (← statusOf) == some { head := .branch "main" } },
    { name :=
        "criterion 10: discarding an untracked file and one in an untracked directory deletes them from disk, and a tracked path passed with them is left as it was; discarding no untracked paths deletes nothing"
      repository :=
        writing (writing (writing (clean #[("a.txt", "a\n")]) "a.txt" "changed\n") "u.txt" "u\n")
          "d/u.txt" "d\n"
      holds := do
        let nothing ← VersionControl.discard (.untracked #[])
        let before ← statusOf
        let discarded ← VersionControl.discard (.untracked #["u.txt", "d/u.txt", "a.txt"])
        let after ← statusOf
        let stagedU ← stage #["u.txt"]
        let stagedD ← stage #["d/u.txt"]
        return succeeded nothing && before.map (·.files.size) == some 3 && succeeded discarded &&
            after ==
              some
                { head := .branch "main"
                  files := #[{ path := "a.txt", state := .changed none (some .modified) }] } &&
            !succeeded stagedU &&
            !succeeded stagedD &&
            (← worktreeOf "a.txt") == some "changed\n" },
    { name :=
        "a discarded hunk whose lines are not in the working file is refused, and the working file is as it was"
      repository := writing (clean #[("a.txt", tenLines)]) "a.txt" twoChanged
      holds := do
        let discarded ←
          VersionControl.discard (.hunk "a.txt" (LineHunk.make 0 0 "" "nowhere\n" "else\n" ""))
        return !succeeded discarded && (← worktreeOf "a.txt") == some twoChanged }]

/-- The entries of the log of `revision`, at most `limit`, or none when it was
refused. -/
def logEntries (revision : String) (limit : Nat) : VersionControlM (Option (Array LogEntry)) := do
  return (← log revision limit).toOption

/-- A repository on `main` whose `HEAD`, holding `a.txt` as `one`, is over
the commit `B`, which holds it as `zero`, with `a.txt` staged as `two`. -/
def overB : Model.Repository :=
  { committed := #[("a.txt", "one\n")], index := #[("a.txt", .file "two\n")]
    worktree := #[("a.txt", "two\n")], commits := #[("B", { files := #[("a.txt", "zero\n")] })]
    parents := #["B"] }

/-- The interface's properties of the commit kinds, switches and author, and
of a commit's full message (magit-porcelain phase 4). No id is written: ids
come from replies (`log`). -/
def commitProperties : List Property :=
  [{  name :=
        "a commit signed off ends its message with a blank line and Signed-off-by: with the committer"
      repository := overB
      holds := do
        let committed ← commit { message := "signed\n", flags.signoff := true }
        return succeeded committed &&
            (← fullMessage "HEAD") == .ok "signed\n\nSigned-off-by: a <a@example.com>\n" },
    { name := "a commit with --no-verify is made past a pre-commit hook that refuses every commit"
      repository := { overB with hook := some "the hook says no\n" }
      holds := do
        let committed ← commit { message := "unverified\n", flags.noVerify := true }
        return succeeded committed && (← fileAt "HEAD" "a.txt") == .ok (some "two\n") },
    { name :=
        "the full message of HEAD and of another commit is each one's subject and body exactly, and the log's subject is its first paragraph; a name that is not a commit is refused with status 1, a dashed one before anything runs"
      repository :=
        { overB with
          commits :=
            #[("B", { files := #[("a.txt", "zero\n")], message := "B subject\n\nB body.\n" })]
          headMessage := "Head subject\nwrapped\n\nIts body,\n\nin two paragraphs.  \n" }
      holds := do
        let some entries ← logEntries "HEAD" 2 | return false
        let some parent := entries[1]? | return false
        return (← fullMessage "HEAD") ==
              .ok "Head subject\nwrapped\n\nIts body,\n\nin two paragraphs.  \n" &&
            (← fullMessage parent.id) == .ok "B subject\n\nB body.\n" &&
            entries.map (·.authored.subject) == #["Head subject wrapped", "B subject"] &&
            (← fullMessage "nope") == .error (Error.notACommit "nope") &&
            invalidReply (← fullMessage "-x") },
    { name := "the full message of an unborn HEAD is refused with status 1 as not a commit"
      repository := { index := #[("a.txt", .file "a\n")], worktree := #[("a.txt", "a\n")] }
      holds := return (← fullMessage "HEAD") == .error (Error.notACommit "HEAD") },
    { name :=
        "a commit's message is cleaned as git's --cleanup=strip cleans it: lines that start with # dropped, leading and trailing empty lines and trailing spaces dropped, runs of empty lines made one, a # inside a line or after a space kept"
      repository := overB
      holds := do
        let committed ←
          commit { message := "\nsubject   \n\n\n# dropped\nbody # kept\n #kept\n\n#\n" }
        return succeeded committed &&
            (← fullMessage "HEAD") == .ok "subject\n\nbody # kept\n #kept\n" },
    { name :=
        "a message of lines that start with # alone is refused with status 1 as empty, with a change staged, and HEAD is as it was"
      repository := overB
      holds := do
        let some before ← logEntries "HEAD" 1 | return false
        let refused ← commit { message := "# Press C-c c to commit.\n#\n# On branch main\n" }
        return refused matches .error (.failed (.code 1) _) &&
            saidEach "Aborting commit due to empty commit message.\n" refused &&
            (← logEntries "HEAD" 1) == some before },
    { name :=
        "an amend replaces HEAD with a commit of the index over the same parent, with the new message, HEAD's author and author time"
      repository :=
        { overB with headAuthored := { authoredBy "b" 1767312000 with subject := "head" } }
      holds := do
        let some before ← logEntries "HEAD" 2 | return false
        let committed ← commit { kind := .amend, message := "amended\n\nnew body\n" }
        let some after ← logEntries "HEAD" 2 | return false
        return succeeded committed && after[1]? == before[1]? &&
            (after[0]?.map (·.parents)) == (before[0]?.map (·.parents)) &&
            (after[0]?.map (·.id)) != (before[0]?.map (·.id)) &&
            (after[0]?.map (·.authored.author)) == some "b" &&
            (after[0]?.map (·.authored.time)) == some 1767312000 &&
            (← fullMessage "HEAD") == .ok "amended\n\nnew body\n" &&
            (← fileAt "HEAD" "a.txt") == .ok (some "two\n") },
    { name :=
        "an extend makes HEAD the index's tree with HEAD's message exactly, a line that starts with # and trailing spaces kept, over the same parent"
      repository := { overB with headMessage := "Extended\n\n# kept\nbody  \n" }
      holds := do
        let some before ← logEntries "HEAD" 10 | return false
        let committed ← commit { kind := .extend }
        let some after ← logEntries "HEAD" 10 | return false
        return succeeded committed && (← fileAt "HEAD" "a.txt") == .ok (some "two\n") &&
            (← fullMessage "HEAD") == .ok "Extended\n\n# kept\nbody  \n" &&
            after.size == before.size &&
            after[1]? == before[1]? &&
            (after[0]?.map (·.id)) != (before[0]?.map (·.id)) },
    { name :=
        "a reword with a change staged replaces HEAD's message and keeps its tree, and the change is still staged"
      repository := overB
      holds := do
        let committed ← commit { kind := .reword, message := "reworded\n" }
        return succeeded committed && (← fullMessage "HEAD") == .ok "reworded\n" &&
            (← fileAt "HEAD" "a.txt") == .ok (some "one\n") &&
            (← indexOf "a.txt") == some "two\n" &&
            (← stateIs "a.txt" (.changed (some .modified) none)) },
    { name :=
        "a fixup of a commit chosen from the log commits the index over HEAD with fixup! and that commit's subject"
      repository := overB
      holds := do
        let some before ← logEntries "HEAD" 2 | return false
        let some target := before[1]? | return false
        let committed ← commit { kind := .fixup target.id }
        let some after ← logEntries "HEAD" 2 | return false
        return succeeded committed &&
            (after[0]?.map (·.authored.subject)) == some s!"fixup! {target.authored.subject}" &&
            target.authored.subject != ((before[0]?.map (·.authored.subject)).getD "") &&
            (after[1]?.map (·.id)) == (before[0]?.map (·.id)) &&
            (← fileAt "HEAD" "a.txt") == .ok (some "two\n") },
    { name :=
        "a squash of a commit chosen from the log commits the index over HEAD with squash! and that commit's subject"
      repository := overB
      holds := do
        let some before ← logEntries "HEAD" 2 | return false
        let some target := before[1]? | return false
        let committed ← commit { kind := .squash target.id }
        let some after ← logEntries "HEAD" 2 | return false
        return succeeded committed &&
            (after[0]?.map (·.authored.subject)) == some s!"squash! {target.authored.subject}" &&
            (after[1]?.map (·.id)) == (before[0]?.map (·.id)) },
    { name :=
        "a commit with --allow-empty and nothing staged is made, and HEAD's files are as they were"
      repository := clean #[("a.txt", "a\n")]
      holds := do
        let some before ← logEntries "HEAD" 10 | return false
        let committed ← commit { message := "empty\n", flags.allowEmpty := true }
        let some after ← logEntries "HEAD" 10 | return false
        return succeeded committed && after.size == before.size + 1 &&
            (← fileAt "HEAD" "a.txt") == .ok (some "a\n") },
    { name :=
        "a commit with --all and nothing staged commits a tracked file as the working tree has it, and leaves an untracked file out and untracked"
      repository :=
        writing (writing (clean #[("a.txt", "one\n")]) "a.txt" "changed\n") "u.txt" "u\n"
      holds := do
        let committed ← commit { message := "all\n", flags.all := true }
        return succeeded committed && (← fileAt "HEAD" "a.txt") == .ok (some "changed\n") &&
            (← fileAt "HEAD" "u.txt") == .ok none &&
            (← stateIs "u.txt" .untracked) },
    { name :=
        "a commit's author given as Name <email> is the new commit's author; one that is not, and a dashed fixup target, are refused before anything runs"
      repository := overB
      holds := do
        let some before ← logEntries "HEAD" 1 | return false
        let unnamed ← commit { message := "m\n", author := some "b" }
        let dashed ← commit { kind := .fixup "-x" }
        let some unchanged ← logEntries "HEAD" 1 | return false
        let committed ← commit { message := "authored\n", author := some "b <b@example.com>" }
        let some after ← logEntries "HEAD" 1 | return false
        return invalidReply unnamed && invalidReply dashed && unchanged == before &&
            succeeded committed &&
            (after[0]?.map (·.authored.author)) == some "b" },
    { name :=
        "amend, extend and reword on an unborn branch, and a fixup of a name that is not a commit, are refused with status 128, and the index is as it was"
      repository := { index := #[("a.txt", .file "a\n")], worktree := #[("a.txt", "a\n")] }
      holds := do
        let amended ← commit { kind := .amend, message := "m\n" }
        let extended ← commit { kind := .extend }
        let reworded ← commit { kind := .reword, message := "m\n" }
        let fixed ← commit { kind := .fixup "nope" }
        return [amended, extended, reworded, fixed].all
              (· matches .error (.failed (.code 128) _)) &&
            (← indexOf "a.txt") == some "a\n" &&
            (← fullMessage "HEAD") == .error (Error.notACommit "HEAD") },
    { name :=
        "a fixup of a name that is not a commit, with a pre-commit hook that refuses, is refused by the hook, which runs first"
      repository := { overB with hook := some "the hook ran\n" }
      holds := do
        let fixed ← commit { kind := .fixup "nope" }
        return fixed matches .error (.failed (.code 1) _) && saidEach "the hook ran\n" fixed },
    { name :=
        "an extend of a HEAD whose tree is its parent's, nothing staged, is refused with status 1 as making the commit empty, and HEAD is as it was; with --allow-empty it is made"
      repository :=
        { clean #[("a.txt", "zero\n")] with
          commits := #[("B", { files := #[("a.txt", "zero\n")] })], parents := #["B"] }
      holds := do
        let some before ← logEntries "HEAD" 1 | return false
        let refused ← commit { kind := .extend }
        let some kept ← logEntries "HEAD" 1 | return false
        let allowed ← commit { kind := .extend, flags.allowEmpty := true }
        return refused matches .error (.failed (.code 1) _) &&
            saidEach "You asked to amend the most recent commit, but doing so would make\n"
              refused &&
            kept == before &&
            succeeded allowed },
    { name :=
        "a message blank after cleanup is refused with status 1 as empty, with a change staged, and HEAD is as it was"
      repository := overB
      holds := do
        let some before ← logEntries "HEAD" 1 | return false
        let refused ← commit { message := "\n   \n\n" }
        return refused matches .error (.failed (.code 1) _) &&
            saidEach "Aborting commit due to empty commit message.\n" refused &&
            (← logEntries "HEAD" 1) == some before },
    { name :=
        "with nothing staged and a message blank after cleanup, a commit is refused with status 1 as nothing to commit, not as an empty message: the tree is checked first"
      repository := clean #[("a.txt", "a\n")]
      holds := do
        let refused ← commit { message := "\n   \n" }
        return refused matches .error (.failed (.code 1) _) &&
            saidEach "nothing to commit\n" refused &&
            !saidEach "Aborting commit due to empty commit message.\n" refused }]

/-- `repository` with the remotes `origin` and `mirror`, both on the served
repository `r`, whose branches are `served`, and the branch `main`'s
upstream `main` of `origin`, its remote-tracking branch at `tracked` when
given. -/
def withRemotes (repository : Model.Repository) (served : Array (String × String))
    (tracked : Option String) : Model.Repository :=
  { repository with
    remotes := #[("origin", "r"), ("mirror", "r")], served := #[("r", served)]
    tracking := (tracked.map fun id => #[("origin/main", id)]).getD #[]
    upstreams := #[("main", "origin", "main")] }

/-- The repository whose `main` is one commit behind its upstream: `HEAD`
is `head`, holding `a.txt`; `origin`'s `main` is `r1`, a child of `head`
that adds `remote.txt`; `origin/main` is still `head`, not yet fetched. -/
def behindRepository : Model.Repository :=
  withRemotes
    { clean #[("a.txt", "a\n")] with
      commits :=
        #[("r1",
            { parents := #["head"], files := #[("a.txt", "a\n"), ("remote.txt", "remote\n")] })] }
    #[("main", "r1")] (some "head")

/-- A repository whose `HEAD` is `l1`, adding `files` to `head`, which
holds `a.txt`. -/
def overHead (files : Array (String × String)) : Model.Repository :=
  { clean
      (#[("a.txt", "a\n")] ++
        files) with
    commits := #[("head", { files := #[("a.txt", "a\n")] })], parents := #["head"], headId := "l1"
    headAuthored := { Model.fixedAuthored with subject := "l1" } }

/-- The repository whose `main` is one commit ahead of its upstream: `HEAD`
is `l1`, a child of `head` adding `local.txt`; `origin`'s `main` and
`origin/main` are `head`. -/
def aheadRepository : Model.Repository :=
  withRemotes (overHead #[("local.txt", "local\n")]) #[("main", "head")] (some "head")

/-- The repository whose `main` has diverged from its upstream: `HEAD` is
`l1`, adding `local.txt` to `head`; `origin`'s `main` is `r1`, adding
`remote.txt` to `head`; `origin/main` is still `head`. -/
def divergedRepository : Model.Repository :=
  let ahead := overHead #[("local.txt", "local\n")]
  withRemotes
    { ahead with
      commits :=
        ahead.commits.push
          ("r1",
            { parents := #["head"], files := #[("a.txt", "a\n"), ("remote.txt", "remote\n")] }) }
    #[("main", "r1")] (some "head")

/-- The ids of the log of `revision`, at most `limit`, or none when it was
refused. -/
def idsOf (revision : String) (limit : Nat) : VersionControlM (Option (Array String)) := do
  return (← logEntries revision limit).map (·.map (·.id))

/-- The subjects of the log of `revision`, at most `limit`, or none when it
was refused. -/
def subjectsOf (revision : String) (limit : Nat) : VersionControlM (Option (Array String)) := do
  return (← logEntries revision limit).map (·.map (·.authored.subject))

/-- The upstream `main` of `origin`, standing as `divergence` says. -/
def originMain (divergence : Option Divergence) : Upstream :=
  { name := "origin/main", remote := some "origin", branch := "main", divergence }

/-- The status's upstream, or none when it has none or the read failed. -/
def upstreamRead : VersionControlM (Option Upstream) := do
  return (← statusOf).bind (·.upstream)

/-- The subjects of the log range `base..tip`, or none when it was
refused. -/
def rangeSubjects (base tip : String) : VersionControlM (Option (Array String)) := do
  return ((← logRange base tip 10).toOption).map (·.map (·.authored.subject))

/-- The id the bare repository's `branch` holds, read the one way the port
can: through the second remote, `mirror`, fetched first. -/
def mirrored (branch : String) : VersionControlM (Option String) := do
  let _ ← VersionControl.fetch { remote := some "mirror" }
  return (← idsOf s!"mirror/{branch}" 1).bind (·[0]?)

/-- Whether a write's reply is a refusal with status `status`. -/
def refusedWith (status : Nat) : Except Error Unit → Bool
  | .error (.failed (.code code) _) => code == status
  | _ => false

/-- The interface's properties of fetching, pulling and pushing, of the
status's upstream, of the remotes and of a log range (magit-porcelain phase
5). No id is written: ids come from replies (`log`), and what the remote's
repository holds is read through a second remote on it, `mirror`. -/
def remoteProperties : List Property :=
  [{  name :=
        "criterion 1: a fetch from the upstream's remote moves its remote-tracking branch from HEAD's commit to the remote's new commit, a child of HEAD's"
      repository := behindRepository
      holds := do
        let some before ← idsOf "origin/main" 1 | return false
        let some head ← idsOf "HEAD" 1 | return false
        let fetched ← VersionControl.fetch { remote := some "origin" }
        let some after ← logEntries "origin/main" 1 | return false
        return before == head && succeeded fetched && after.map (·.authored.subject) == #["r1"] &&
            after.map (·.id) != before &&
            after.map (·.parents) == #[head] },
    { name :=
        "a fetch of every remote moves each remote's tracking branches; a remote that is not there is refused with status 128 and moves nothing; a dashed remote is refused before anything runs"
      repository :=
        { clean #[("a.txt",
                "a\n")] with
          remotes := #[("origin", "one"), ("other", "two")]
          served := #[("one", #[("main", "head")]), ("two", #[("dev", "head")])] }
      holds := do
        let nope ← VersionControl.fetch { remote := some "nope" }
        let unmoved ← idsOf "origin/main" 1
        let dashed ← VersionControl.fetch { remote := some "-x" }
        let fetched ← VersionControl.fetch {}
        let some head ← idsOf "HEAD" 1 | return false
        return refusedWith 128 nope && unmoved.isNone && invalidReply dashed && succeeded fetched &&
            (← idsOf "origin/main" 1) == some head &&
            (← idsOf "other/dev" 1) == some head },
    { name :=
        "the status names the upstream and how HEAD stands against it: even before the remote's new commit is fetched, behind by one after"
      repository := behindRepository
      holds := do
        let unfetched ← upstreamRead
        let _ ← VersionControl.fetch { remote := some "origin" }
        return (← upstreamRead) == some (originMain (some ⟨0, 1⟩)) &&
            unfetched == some (originMain (some ⟨0, 0⟩)) },
    { name := "a diverged branch reads ahead 1 and behind 1 once its upstream is fetched"
      repository := divergedRepository
      holds := do
        let _ ← VersionControl.fetch { remote := some "origin" }
        return (← upstreamRead) == some (originMain (some ⟨1, 1⟩)) },
    { name := "an upstream whose remote-tracking branch is not there reads with no divergence"
      repository := { behindRepository with tracking := #[] }
      holds := do
        let unfound ← upstreamRead
        return unfound == some (originMain none) &&
            ((← statusOf).map (·.head)) == some (.branch "main") },
    { name :=
        "the status's upstream carries its remote and its branch there as configured, a branch whose name holds / among them"
      repository :=
        { aheadRepository with
          tracking := #[("origin/team/main", "head")]
          upstreams := #[("main", "origin", "team/main")] }
      holds :=
        return (← upstreamRead) ==
            some
              { name := "origin/team/main", remote := some "origin", branch := "team/main"
                divergence := some ⟨1, 0⟩ } },
    { name := "a local branch's upstream reads with no remote"
      repository :=
        { aheadRepository with
          branches := #[("base", "head")], upstreams := #[("main", ".", "base")] }
      holds :=
        return (← upstreamRead) ==
            some { name := "base", remote := none, branch := "base", divergence := some ⟨1, 0⟩ } },
    { name := "an unborn branch's upstream reads its remote and branch, with no divergence"
      repository :=
        withRemotes { index := #[("a.txt", .file "a\n")], worktree := #[("a.txt", "a\n")] } #[] none
      holds := return (← upstreamRead) == some (originMain none) },
    { name := "a branch with no upstream reads no upstream"
      repository := clean #[("a.txt", "a\n")]
      holds := return (← statusOf).isSome && (← upstreamRead).isNone },
    { name :=
        "a log range lists the upstream's commits HEAD lacks and HEAD's commits the upstream lacks; @{upstream} with no upstream is not a commit; a dashed name is refused before anything runs"
      repository := divergedRepository
      holds := do
        let _ ← VersionControl.fetch { remote := some "origin" }
        return (← rangeSubjects "HEAD" "@{upstream}") == some #["r1"] &&
            (← rangeSubjects "@{upstream}" "HEAD") == some #["l1"] &&
            invalidReply (← logRange "-x" "HEAD" 10) },
    { name :=
        "with no upstream, a log range to @{upstream} is refused with status 1 as not a commit"
      repository := clean #[("a.txt", "a\n")]
      holds :=
        return (← logRange "HEAD" "@{upstream}" 10) == .error (Error.notACommit "@{upstream}") },
    { name :=
        "criterion 3: a pull fast-forwards a branch behind its upstream to the upstream's commit, its files checked out, and the branch then stands even with it"
      repository := behindRepository
      holds := do
        let pulled ← VersionControl.pull {}
        let some upstream ← idsOf "origin/main" 1 | return false
        return succeeded pulled && (← subjectsOf "HEAD" 1) == some #["r1"] &&
            (← idsOf "HEAD" 1) == some upstream &&
            (← fileAt "HEAD" "remote.txt") == .ok (some "remote\n") &&
            (← statusOf) ==
              some
                { head := .branch "main"
                  upstream := some (originMain (some ⟨0, 0⟩)) } },
    { name := "a pull with --rebase of a branch behind its upstream fast-forwards it the same"
      repository := behindRepository
      holds := do
        let pulled ← VersionControl.pull { rebase := true }
        let some upstream ← idsOf "origin/main" 1 | return false
        return succeeded pulled && (← idsOf "HEAD" 1) == some upstream &&
            (← fileAt "HEAD" "remote.txt") == .ok (some "remote\n") },
    { name :=
        "a pull of a diverged branch without --rebase is refused with status 128 and HEAD is as it was, while the upstream's branch was fetched"
      repository := divergedRepository
      holds := do
        let before ← idsOf "HEAD" 1
        let pulled ← VersionControl.pull {}
        return refusedWith 128 pulled && before.isSome && (← idsOf "HEAD" 1) == before &&
            (← subjectsOf "origin/main" 1) == some #["r1"] },
    { name := "a pull of a branch with no upstream is refused with status 128, HEAD as it was"
      repository := writing (clean #[("a.txt", "a\n")]) "a.txt" "dirty\n"
      holds := do
        let before ← idsOf "HEAD" 1
        let pulled ← VersionControl.pull {}
        return refusedWith 128 pulled && before.isSome && (← idsOf "HEAD" 1) == before },
    { name :=
        "a pull with --rebase over a changed tracked file is refused with status 128 before anything is fetched"
      repository := writing behindRepository "a.txt" "dirty\n"
      holds := do
        let before ← idsOf "origin/main" 1
        let pulled ← VersionControl.pull { rebase := true }
        return refusedWith 128 pulled && before.isSome && (← idsOf "origin/main" 1) == before &&
            (← subjectsOf "HEAD" 1) == some #["head"] },
    { name :=
        "a pull whose fast-forward would change a file changed in the working tree is refused with status 1, HEAD and the file as they were"
      repository :=
        writing
          { behindRepository with
            commits := #[("r1", { parents := #["head"], files := #[("a.txt", "theirs\n")] })] }
          "a.txt" "dirty\n"
      holds := do
        let pulled ← VersionControl.pull {}
        return refusedWith 1 pulled && (← subjectsOf "HEAD" 1) == some #["head"] &&
            (← fileAt "HEAD" "a.txt") == .ok (some "a\n") &&
            (← stateIs "a.txt" (.changed none (some .modified))) },
    { name :=
        "a pull with --rebase of a diverged branch replays HEAD's commit onto the upstream's, which becomes its parent, with both sides' files"
      repository := divergedRepository
      holds := do
        let pulled ← VersionControl.pull { rebase := true }
        let some upstream ← idsOf "origin/main" 1 | return false
        let some ids ← idsOf "HEAD" 3 | return false
        return succeeded pulled && (← subjectsOf "HEAD" 3) == some #["l1", "r1", "head"] &&
            ids[1]? == upstream[0]? &&
            (← fileAt "HEAD" "local.txt") == .ok (some "local\n") &&
            (← fileAt "HEAD" "remote.txt") == .ok (some "remote\n") },
    { name :=
        "criterion 4: a push to the upstream advances the remote's branch to HEAD's commit, read through a second remote on the same repository, and the branch then stands even with its upstream, nothing unpushed"
      repository := aheadRepository
      holds := do
        let before ← mirrored "main"
        let some parents ← idsOf "HEAD" 2 | return false
        let unpushed ← rangeSubjects "@{upstream}" "HEAD"
        let pushed ← VersionControl.push {}
        return before == parents[1]? && unpushed == some #["l1"] && succeeded pushed &&
            (← mirrored "main") == parents[0]? &&
            (← upstreamRead) == some (originMain (some ⟨0, 0⟩)) &&
            (← rangeSubjects "@{upstream}" "HEAD") == some #[] },
    { name :=
        "criterion 6: a push with --set-upstream of a branch with no upstream makes the target its upstream"
      repository :=
        withRemotes { clean #[("a.txt", "a\n")] with head := .branch "feature" } #[] none
      holds := do
        let before ← upstreamRead
        let pushed ←
          VersionControl.push { target := some ⟨"origin", "feature"⟩, setUpstream := true }
        return before.isNone && succeeded pushed &&
            (← upstreamRead) ==
              some
                { name := "origin/feature", remote := some "origin", branch := "feature"
                  divergence := some ⟨0, 0⟩ } },
    { name :=
        "a push elsewhere without --set-upstream moves the remote's branch and leaves the branch with no upstream"
      repository :=
        withRemotes { clean #[("a.txt", "a\n")] with head := .branch "feature" } #[] none
      holds := do
        let pushed ← VersionControl.push { target := some ⟨"origin", "feature"⟩ }
        let head ← idsOf "HEAD" 1
        return succeeded pushed && (← upstreamRead).isNone && head.isSome &&
            (← mirrored "feature") == head.bind (·[0]?) },
    { name :=
        "criterion 7: a push with --force-with-lease is refused with status 1 while the remote's branch has moved since the last fetch, the remote unchanged; after a fetch the same push forces it"
      repository := divergedRepository
      holds := do
        let stale ← VersionControl.push { forceWithLease := true }
        let unmoved ← mirrored "main"
        let _ ← VersionControl.fetch { remote := some "origin" }
        let upstream ← idsOf "origin/main" 1
        let forced ← VersionControl.push { forceWithLease := true }
        let head ← idsOf "HEAD" 1
        return refusedWith 1 stale && unmoved == upstream.bind (·[0]?) && succeeded forced &&
            head.isSome &&
            (← mirrored "main") == head.bind (·[0]?) },
    { name :=
        "a push of a diverged branch without --force-with-lease is refused with status 1 once its upstream is fetched"
      repository := divergedRepository
      holds := do
        let _ ← VersionControl.fetch { remote := some "origin" }
        let upstream ← idsOf "origin/main" 1
        let pushed ← VersionControl.push {}
        return refusedWith 1 pushed && upstream.isSome &&
            (← mirrored "main") == upstream.bind (·[0]?) },
    { name :=
        "a push is refused detached with status 128, to the upstream of a branch with none with status 128, and to a remote that is not there with status 128, the remote's branch unmoved; a dashed target before anything runs"
      repository :=
        { withRemotes (clean #[("a.txt", "a\n")]) #[("main", "head")] none with upstreams := #[] }
      holds := do
        let before ← mirrored "main"
        let noUpstream ← VersionControl.push {}
        let unknown ← VersionControl.push { target := some ⟨"nope", "main"⟩ }
        let dashed ← VersionControl.push { target := some ⟨"origin", "-x"⟩ }
        return refusedWith 128 noUpstream && refusedWith 128 unknown && invalidReply dashed &&
            before.isSome &&
            (← mirrored "main") == before },
    { name := "a push of a detached HEAD is refused with status 128, to the upstream and elsewhere"
      repository := { withRemotes (clean #[("a.txt", "a\n")]) #[] none with head := .detached }
      holds := do
        let upstream ← VersionControl.push {}
        let elsewhere ← VersionControl.push { target := some ⟨"origin", "main"⟩ }
        return refusedWith 128 upstream && refusedWith 128 elsewhere &&
            (← mirrored "main").isNone },
    { name :=
        "a push of an unborn branch is refused with status 128 to its upstream, and with status 1 elsewhere"
      repository :=
        withRemotes { index := #[("a.txt", .file "a\n")], worktree := #[("a.txt", "a\n")] } #[] none
      holds := do
        let upstream ← VersionControl.push {}
        let elsewhere ← VersionControl.push { target := some ⟨"origin", "main"⟩ }
        return refusedWith 128 upstream && refusedWith 1 elsewhere && (← mirrored "main").isNone },
    { name :=
        "the remotes are each remote in byte order with its remote-tracking branches, HEAD never among them"
      repository := behindRepository
      holds := do
        let _ ← VersionControl.fetch {}
        return (← remotes) ==
            .ok
              #[{ name := "mirror", branches := #["main"] },
                { name := "origin", branches := #["main"] }] }]

/-- The repository of the branch properties: `HEAD` is `l1`, adding
`local.txt` to `head`, on `main`, whose upstream is `main` of `origin`;
`topic` is at `head`, merged; `side` is at `s1`, a child of `head` adding
`side.txt`, not merged; `origin`'s served `main` is `head` and its `feature`
`f1`, a child of `head` adding `feature.txt`, both fetched, so `feature` is
a branch only the remote has; `mirror` is on the same served repository and
not fetched. -/
def branchRepository : Model.Repository :=
  let ahead := overHead #[("local.txt", "local\n")]
  {
    withRemotes
      { ahead with
        commits :=
          ahead.commits ++
            #[("s1",
                { parents := #["head"], files := #[("a.txt", "a\n"), ("side.txt", "side\n")] }),
              ("f1",
                { parents := #["head"]
                  files := #[("a.txt", "a\n"), ("feature.txt", "feature\n")] })]
        branches := #[("topic", "head"), ("side", "s1")] }
      #[("main", "head"), ("feature", "f1")] (some "head") with
    tracking := #[("origin/main", "head"), ("origin/feature", "f1")] }

/-- The local branches, each with its upstream, or none when the read
failed. -/
def localsOf : VersionControlM (Option (Array LocalBranch)) := do
  return (← branches).toOption.map (·.locals)

/-- The upstream of the local branch `name`, as the branches read it: none
when the read failed or it is not listed, `some none` when it has none. -/
def upstreamOf (name : String) : VersionControlM (Option (Option RemoteBranch)) := do
  return (← localsOf).bind fun locals => (locals.find? (·.name == name)).map (·.upstream)

/-- What is checked out, or none when the status read failed. -/
def headOf : VersionControlM (Option Head) := do
  return (← statusOf).map (·.head)

/-- The interface's properties of the branches and their writes: checking
out, making, renaming and deleting a branch and setting its upstream
(magit-porcelain phase 6). No id is written: ids come from `log`. -/
def branchProperties : List Property :=
  [{  name :=
        "the branches are each local branch in byte order with its upstream, a local upstream named ., and the remotes with their remote-tracking branches, a remote with none among them"
      repository :=
        { branchRepository with upstreams := branchRepository.upstreams.push ("topic", ".", "main") }
      holds :=
        return (← branches) ==
            .ok
              { locals :=
                  #[{ name := "main", upstream := some ⟨"origin", "main"⟩ }, { name := "side" },
                    { name := "topic", upstream := some ⟨".", "main"⟩ }]
                remotes :=
                  #[{ name := "mirror" }, { name := "origin", branches := #["feature", "main"] }] } },
    { name :=
        "criterion 1: checking out a local branch moves HEAD to it: the status's head becomes topic, HEAD's commit topic's, which it was not, and local.txt goes with l1"
      repository := branchRepository
      holds := do
        let some topic ← idsOf "topic" 1 | return false
        let some head ← idsOf "HEAD" 1 | return false
        let before ← headOf
        let checked ← VersionControl.checkout (.branch "topic")
        let after ← statusOf
        return topic != head && before == some (.branch "main") && succeeded checked &&
            after.map (·.head) == some (.branch "topic") &&
            after.map (·.files) == some #[] &&
            (← idsOf "HEAD" 1) == some topic },
    { name :=
        "checking out a name only a remote has is refused with status 128, as no local branch, and HEAD stays on main"
      repository := branchRepository
      holds := do
        let checked ← VersionControl.checkout (.branch "feature")
        return refusedWith 128 checked && (← headOf) == some (.branch "main") &&
            (← branchesOf).map (·.contains "feature") == some false },
    { name :=
        "criterion 3: checking out a remote-only branch creates a local branch at its commit whose upstream is that remote branch, and checks it out; a second such checkout, from main, is refused with status 128"
      repository := branchRepository
      holds := do
        let before ← upstreamOf "feature"
        let checked ← VersionControl.checkout (.remote ⟨"origin", "feature"⟩)
        let some tracked ← idsOf "origin/feature" 1 | return false
        let head ← headOf
        let upstream ← upstreamOf "feature"
        let status ← upstreamRead
        let at_ ← idsOf "HEAD" 1
        let back ← VersionControl.checkout (.branch "main")
        let again ← VersionControl.checkout (.remote ⟨"origin", "feature"⟩)
        return before.isNone && succeeded checked && head == some (.branch "feature") &&
            upstream == some (some ⟨"origin", "feature"⟩) &&
            status.map (·.name) == some "origin/feature" &&
            at_ == some tracked &&
            succeeded back &&
            refusedWith 128 again &&
            (← headOf) == some (.branch "main") },
    { name :=
        "a checkout that would overwrite a file changed in the working tree is refused with status 1, and nothing moves: HEAD stays on main and the working file is kept"
      repository :=
        writing
          { branchRepository with
            commits :=
              branchRepository.commits.push
                ("t1", { parents := #["head"], files := #[("a.txt", "topic\n")] })
            branches := #[("topic", "t1"), ("side", "s1")] }
          "a.txt" "dirty\n"
      holds := do
        let checked ← VersionControl.checkout (.branch "topic")
        let head ← headOf
        return refusedWith 1 checked && head == some (.branch "main") &&
            (← worktreeOf "a.txt") == some "dirty\n" },
    { name :=
        "a checkout carries a change staged to a path that is the same in both commits"
      repository :=
        { branchRepository with
          index := branchRepository.index.map fun (path, entry) =>
            if path == "a.txt" then (path, .file "staged\n") else (path, entry)
          worktree := (branchRepository.worktree.filter (·.1 != "a.txt")).push ("a.txt", "staged\n") }
      holds := do
        let checked ← VersionControl.checkout (.branch "topic")
        return succeeded checked && (← headOf) == some (.branch "topic") &&
            (← stateIs "a.txt" (.changed (some .modified) none)) },
    { name :=
        "criterion 4: create and check out at a chosen commit leaves HEAD on a new branch at that commit, with no upstream though every new branch is asked to track; a taken name and a start that is not there are each refused with status 128, the start first, and leave no branch"
      repository := branchRepository
      holds := do
        let some ids ← idsOf "HEAD" 2 | return false
        let some parent := ids[1]? | return false
        let taken ← createBranch { name := "side", start := "nope", checkout := true }
        let unknown ← createBranch { name := "other", start := "nope", checkout := true }
        let made ← createBranch { name := "new", start := parent, checkout := true }
        return refusedWith 128 taken && saidEach "invalid reference" taken &&
            refusedWith 128 unknown &&
            succeeded made &&
            (← headOf) == some (.branch "new") &&
            ids[0]? != some parent &&
            (← idsOf "HEAD" 1) == some #[parent] &&
            (← upstreamOf "new") == some none &&
            (← branchesOf).map (·.contains "other") == some false },
    { name :=
        "creating a branch without checking it out leaves HEAD on main and the new branch at the start with no upstream, though every new branch is asked to track; a taken name is refused with status 128 before a start that is not there"
      repository := branchRepository
      holds := do
        let taken ← createBranch { name := "side", start := "nope" }
        let unknown ← createBranch { name := "other", start := "nope" }
        let made ← createBranch { name := "new", start := "main" }
        let some main ← idsOf "main" 1 | return false
        return refusedWith 128 taken && saidEach "already exists" taken &&
            refusedWith 128 unknown &&
            succeeded made &&
            (← headOf) == some (.branch "main") &&
            (← idsOf "new" 1) == some main &&
            (← upstreamOf "new") == some none &&
            (← branchesOf).map (·.contains "other") == some false },
    { name :=
        "criterion 5: a rename leaves the branch under its new name only, its upstream carried; renaming the checked-out branch renames the status's head and keeps its upstream; renaming onto a taken name or a missing branch is refused with status 128"
      repository :=
        { branchRepository with upstreams := branchRepository.upstreams.push ("side", "origin", "main") }
      holds := do
        let before ← branchesOf
        let renamed ← renameBranch "side" "side2"
        let after ← branchesOf
        let carried ← upstreamOf "side2"
        let trunk ← renameBranch "main" "trunk"
        let head ← headOf
        let upstream ← upstreamRead
        let taken ← renameBranch "trunk" "topic"
        let missing ← renameBranch "nope" "x"
        return before.map (fun names => names.contains "side" && !names.contains "side2") ==
              some true &&
            succeeded renamed &&
            after.map (fun names => names.contains "side2" && !names.contains "side") ==
              some true &&
            carried == some (some ⟨"origin", "main"⟩) &&
            succeeded trunk &&
            head == some (.branch "trunk") &&
            upstream.map (·.name) == some "origin/main" &&
            refusedWith 128 taken &&
            refusedWith 128 missing },
    { name :=
        "criterion 6: deleting an unmerged branch without force is refused as not fully merged, and the branch stays; forced, it is deleted"
      repository := branchRepository
      holds := do
        let refused ← deleteBranch { name := "side" }
        let kept ← branchesOf
        let forced ← deleteBranch { name := "side", force := true }
        return (refused matches .error (.notMerged "side" _)) &&
            kept.map (·.contains "side") == some true &&
            succeeded forced &&
            (← branchesOf).map (·.contains "side") == some false },
    { name :=
        "a branch merged into HEAD deletes without force, and so does one merged to its upstream and not to HEAD; deleting the checked-out branch or a missing one is refused with status 1"
      repository :=
        { branchRepository with
          tracking := branchRepository.tracking.push ("origin/side", "s1")
          upstreams := branchRepository.upstreams.push ("side", "origin", "side") }
      holds := do
        let topic ← deleteBranch { name := "topic" }
        let side ← deleteBranch { name := "side" }
        let current ← deleteBranch { name := "main", force := true }
        let missing ← deleteBranch { name := "nope" }
        return succeeded topic && succeeded side && refusedWith 1 current && refusedWith 1 missing &&
            (← branchesOf) == some #["main"] },
    { name :=
        "set upstream makes a remote-tracking branch or a local branch the branch's upstream, read back as set; a remote-tracking branch that is not there and a missing branch are each refused with status 128"
      repository := branchRepository
      holds := do
        let remote ← VersionControl.setUpstream "topic" ⟨"origin", "main"⟩
        let remoteRead ← upstreamOf "topic"
        let local_ ← VersionControl.setUpstream "side" ⟨".", "main"⟩
        let gone ← VersionControl.setUpstream "topic" ⟨"origin", "nope"⟩
        let missing ← VersionControl.setUpstream "nope" ⟨"origin", "main"⟩
        return succeeded remote && remoteRead == some (some ⟨"origin", "main"⟩) &&
            succeeded local_ &&
            (← upstreamOf "side") == some (some ⟨".", "main"⟩) &&
            refusedWith 128 gone &&
            refusedWith 128 missing &&
            (← upstreamOf "topic") == some (some ⟨"origin", "main"⟩) },
    { name :=
        "a dashed name in a checkout, a create, a rename, a delete or a set upstream is refused before anything runs, and nothing changes"
      repository := branchRepository
      holds := do
        let replies :=
          #[← VersionControl.checkout (.branch "-b"),
            ← VersionControl.checkout (.remote ⟨"origin", "-f"⟩),
            ← createBranch { name := "-n", checkout := true }, ← createBranch { name := "n", start := "-s" },
            ← renameBranch "side" "-x", ← deleteBranch { name := "-d", force := true },
            ← VersionControl.setUpstream "topic" ⟨"-o", "main"⟩]
        return replies.all invalidReply && (← headOf) == some (.branch "main") &&
            (← branchesOf) == some #["main", "side", "topic"] }]

/-- The repository of the stash properties: `a.txt` and `b.txt` in `HEAD`,
`a.txt` staged as `A`, and `b.txt` changed to `B` in the working tree. -/
def stashRepository : Model.Repository :=
  let changed :=
    writing (writing (clean #[("a.txt", "a\n"), ("b.txt", "b\n")]) "a.txt" "A\n") "b.txt" "B\n"
  { changed with
    index :=
      changed.index.map fun (path, entry) =>
        if path == "a.txt" then (path, .file "A\n") else (path, entry) }

/-- The stashes, or none when the read failed. -/
def stashList : VersionControlM (Option (Array Stash)) := do
  return (← stashes).toOption

/-- The files of the status, or none when the read failed. -/
def filesOf : VersionControlM (Option (Array FileStatus)) := do
  return (← statusOf).map (·.files)

/-- The status of `stashRepository`: `a.txt` staged, `b.txt` unstaged. -/
def stashedFiles : Array FileStatus :=
  #[{ path := "a.txt", state := .changed (some .modified) none },
    { path := "b.txt", state := .changed none (some .modified) }]

/-- The interface's properties of the stashes: saving each scope, with and
without untracked files and a message, applying, popping and dropping, and
the refusals (magit-porcelain phase 7). No id is written: ids come from
`stashes`. -/
def stashProperties : List Property :=
  [{  name :=
        "criterion 1: a stash of both the index and the working tree leaves the working tree clean and adds one entry"
      repository := stashRepository
      holds := do
        let before ← filesOf
        let listedBefore ← stashList
        let saved ← VersionControl.stash (.save {})
        let after ← filesOf
        let some listed ← stashList | return false
        return before == some stashedFiles && listedBefore == some #[] && succeeded saved &&
            after == some #[] &&
            listed.size == 1 &&
            listed.all
              (fun stash =>
                stash.message.startsWith "WIP on main: " && stash.message.endsWith " head") &&
            (← worktreeOf "b.txt") == some "b\n" },
    { name := "criterion 3: an index-only stash keeps the unstaged changes in the working tree"
      repository := stashRepository
      holds := do
        let saved ← VersionControl.stash (.save { scope := .index, message := "idx" })
        let after ← filesOf
        let listed ← stashList
        return succeeded saved &&
            after == some #[{ path := "b.txt", state := .changed none (some .modified) }] &&
            listed.map (·.map (·.message)) == some #["On main: idx"] &&
            (← worktreeOf "b.txt") == some "B\n" },
    { name := "criterion 4: pop on a stash restores its changes and removes it from the list"
      repository := stashRepository
      holds := do
        let before ← filesOf
        let saved ← VersionControl.stash (.save {})
        let between ← filesOf
        let some listed ← stashList | return false
        let some stash := listed[0]? | return false
        let popped ← VersionControl.stash (.pop { index := 0, id := stash.id })
        let after ← filesOf
        return before == some stashedFiles && succeeded saved && between == some #[] &&
            succeeded popped &&
            after == before &&
            (← stashList) == some #[] },
    { name :=
        "a worktree-only stash keeps the staged change in the index and drops the unstaged one"
      repository := stashRepository
      holds := do
        let saved ← VersionControl.stash (.save { scope := .worktree })
        let after ← filesOf
        return succeeded saved &&
            after == some #[{ path := "a.txt", state := .changed (some .modified) none }] &&
            (← stashList).map (·.size) == some 1 },
    { name :=
        "with untracked files a stash takes an untracked file away and a pop puts it back, untracked; without them the file stays"
      repository := writing stashRepository "n.txt" "n\n"
      holds := do
        let saved ← VersionControl.stash (.save { includeUntracked := true })
        let gone ← filesOf
        let some listed ← stashList | return false
        let some stash := listed[0]? | return false
        let popped ← VersionControl.stash (.pop { index := 0, id := stash.id })
        let back ← statesOf "n.txt"
        let plain ← VersionControl.stash (.save {})
        let stays ← statesOf "n.txt"
        return succeeded saved && gone == some #[] && succeeded popped && back == #[.untracked] &&
            succeeded plain &&
            stays == #[.untracked] },
    { name :=
        "a clean tree, or one whose only change is an untracked file not asked for, saves nothing and succeeds, the list and the status unchanged"
      repository := writing (clean #[("a.txt", "a\n")]) "n.txt" "n\n"
      holds := do
        let before ← statusOf
        let plain ← VersionControl.stash (.save {})
        let index ← VersionControl.stash (.save { scope := .index })
        let worktree ← VersionControl.stash (.save { scope := .worktree })
        return succeeded plain && succeeded index && succeeded worktree &&
            (← stashList) == some #[] &&
            (← statusOf) == before },
    { name :=
        "an index-only stash with nothing staged and a file changed is refused with status 128, and nothing changes"
      repository := writing (clean #[("a.txt", "a\n")]) "a.txt" "A\n"
      holds := do
        let before ← statusOf
        let refused ← VersionControl.stash (.save { scope := .index })
        return refusedWith 128 refused && (← stashList) == some #[] && (← statusOf) == before },
    { name := "on an unborn branch every scope of a stash is refused with status 128"
      repository :=
        { index := #[("a.txt", .file "a\n")], worktree := #[("a.txt", "a\n"), ("n.txt", "n\n")] }
      holds := do
        let both ← VersionControl.stash (.save {})
        let index ← VersionControl.stash (.save { scope := .index })
        let worktree ← VersionControl.stash (.save { scope := .worktree, includeUntracked := true })
        return refusedWith 128 both && refusedWith 128 index && refusedWith 128 worktree &&
            (← stashList) == some #[] },
    { name :=
        "an apply restores the changes and keeps the entry; a drop of stash@{1} out of two leaves only the newer, by id"
      repository := stashRepository
      holds := do
        let first ← VersionControl.stash (.save { message := "one" })
        let some once ← stashList | return false
        let some older := once[0]? | return false
        let applied ← VersionControl.stash (.apply { index := 0, id := older.id })
        let restored ← filesOf
        let kept ← stashList
        let second ← VersionControl.stash (.save { message := "two" })
        let some twice ← stashList | return false
        let some newer := twice[0]? | return false
        let dropped ← VersionControl.stash (.drop { index := 1, id := older.id })
        return succeeded first && succeeded applied && restored == some stashedFiles &&
            kept == some once &&
            succeeded second &&
            twice.map (·.message) == #["On main: two", "On main: one"] &&
            succeeded dropped &&
            (← stashList) == some #[newer] },
    { name :=
        "an apply, a pop and a drop with an id that is not the entry's are refused as stale, and the list and the status are unchanged"
      repository := stashRepository
      holds := do
        let _ ← VersionControl.stash (.save {})
        let before ← statusOf
        let some listed ← stashList | return false
        let some stash := listed[0]? | return false
        let wrong := stash.id ++ "x"
        let replies :=
          #[← VersionControl.stash (.apply { index := 0, id := wrong }),
            ← VersionControl.stash (.pop { index := 0, id := wrong }),
            ← VersionControl.stash (.drop { index := 0, id := wrong }),
            ← VersionControl.stash (.drop { index := 1, id := stash.id })]
        return replies ==
              #[.error (.staleStash 0 wrong), .error (.staleStash 0 wrong),
                .error (.staleStash 0 wrong), .error (.staleStash 1 stash.id)] &&
            (← stashList) == some listed &&
            (← statusOf) == before },
    { name :=
        "a pop over a local change to a path the stash changes is refused with status 128, the entry kept and the working file keeping the local change"
      repository := stashRepository
      holds := do
        let saved ← VersionControl.stash (.save {})
        let some listed ← stashList | return false
        let some stash := listed[0]? | return false
        -- The one way the interface writes a working file: a discarded
        -- hunk whose reverse makes `b.txt` hold `local`.
        let changed ←
          VersionControl.discard (.hunk "b.txt" (LineHunk.make 0 0 "" "local\n" "b\n" ""))
        let popped ← VersionControl.stash (.pop { index := 0, id := stash.id })
        let kept ← stashList
        return succeeded saved && succeeded changed && refusedWith 128 popped &&
            kept == some listed &&
            (← worktreeOf "b.txt") == some "local\n" },
    { name :=
        "a pop whose untracked file is on disk again is refused with status 128, and the entry is kept"
      repository := writing (clean #[("a.txt", "a\n")]) "n.txt" "n\n"
      holds := do
        let saved ← VersionControl.stash (.save { includeUntracked := true })
        let gone ← filesOf
        let some listed ← stashList | return false
        let some stash := listed[0]? | return false
        let applied ← VersionControl.stash (.apply { index := 0, id := stash.id })
        let back ← statesOf "n.txt"
        let popped ← VersionControl.stash (.pop { index := 0, id := stash.id })
        return succeeded saved && gone == some #[] && succeeded applied && back == #[.untracked] &&
            refusedWith 128 popped &&
            (← stashList) == some listed },
    { name :=
        "an index-only stash with untracked files is refused before anything runs, and a message holding a line feed is listed with its lines joined by a space"
      repository := stashRepository
      holds := do
        let refused ← VersionControl.stash (.save { scope := .index, includeUntracked := true })
        let before ← filesOf
        let saved ← VersionControl.stash (.save { message := "two\nlines" })
        return invalidReply refused && before == some stashedFiles && succeeded saved &&
            (← stashList).map (·.map (·.message)) == some #["On main: two lines"] }]

/-- The interface's properties. -/
def properties : List Property :=
  [{  name :=
        "criterion 1: a repository with a staged modification, an unstaged modification, an untracked file, a staged rename and a both-modified conflict answers exactly those five files with those states, on main"
      repository := criterionRepository
      holds := return (← statusOf) == some criterionStatus },
    { name := "a clean repository answers no files"
      repository := clean #[("a.txt", "a\n")]
      holds := return (← statusOf) == some { head := .branch "main" } },
    { name := "staging an unstaged modification leaves it staged and nothing unstaged"
      repository := writing (clean #[("a.txt", "one\n")]) "a.txt" "two\n"
      holds := do
        let staged ← stage #["a.txt"]
        return succeeded staged && (← stateIs "a.txt" (.changed (some .modified) none)) },
    { name := "staging an untracked file leaves it staged as added"
      repository := writing (clean #[("a.txt", "a\n")]) "n.txt" "new\n"
      holds := do
        let staged ← stage #["n.txt"]
        return succeeded staged && (← stateIs "n.txt" (.changed (some .added) none)) },
    { name := "staging an unstaged deletion leaves it staged as deleted"
      repository := removing (clean #[("a.txt", "a\n"), ("b.txt", "b\n")]) "b.txt"
      holds := do
        let staged ← stage #["b.txt"]
        return succeeded staged && (← stateIs "b.txt" (.changed (some .deleted) none)) },
    { name := "staging a conflicted file resolves it to the working tree's content"
      repository :=
        { committed := #[("c.txt", "base\n")]
          index := #[("c.txt", .conflict (some "base\n") (some "ours\n") (some "theirs\n"))]
          worktree := #[("c.txt", "merged\n")] }
      holds := do
        let staged ← stage #["c.txt"]
        return succeeded staged && (← stateIs "c.txt" (.changed (some .modified) none)) },
    { name := "unstaging a staged modification leaves it unstaged"
      repository :=
        { committed := #[("a.txt", "one\n")], index := #[("a.txt", .file "two\n")]
          worktree := #[("a.txt", "two\n")] }
      holds := do
        let unstaged ← unstage #["a.txt"]
        return succeeded unstaged && (← stateIs "a.txt" (.changed none (some .modified))) },
    { name := "unstaging a staged new file leaves it untracked"
      repository :=
        { committed := #[("a.txt", "a\n")]
          index := #[("a.txt", .file "a\n"), ("n.txt", .file "new\n")]
          worktree := #[("a.txt", "a\n"), ("n.txt", "new\n")] }
      holds := do
        let unstaged ← unstage #["n.txt"]
        return succeeded unstaged && (← stateIs "n.txt" .untracked) },
    { name :=
        "unstaging a staged rename by both its paths leaves its origin an unstaged deletion and its new path untracked"
      repository :=
        { committed := #[("old.txt", "moved\n")], index := #[("new.txt", .file "moved\n")]
          worktree := #[("new.txt", "moved\n")] }
      holds := do
        let renamed ← stateIs "new.txt" (.renamed "old.txt" none)
        let unstaged ← unstage #["new.txt", "old.txt"]
        return renamed && succeeded unstaged &&
            (← stateIs "old.txt" (.changed none (some .deleted))) &&
            (← stateIs "new.txt" .untracked) },
    { name :=
        "a file copied in the index from a file modified in the index is a staged addition beside the staged modification, never a copy"
      repository :=
        { committed := #[("a.txt", "a\n")]
          index := #[("a.txt", .file "a\nmore\n"), ("c.txt", .file "a\n")]
          worktree := #[("a.txt", "a\nmore\n"), ("c.txt", "a\n")] }
      holds := do
        return (← statusOf) ==
            some
              { head := .branch "main"
                files :=
                  #[{ path := "a.txt", state := .changed (some .modified) none },
                    { path := "c.txt", state := .changed (some .added) none }] } },
    { name := "an empty file moved in the index is a rename, as a file with content is"
      repository :=
        { committed := #[("e.txt", "")], index := #[("f.txt", .file "")]
          worktree := #[("f.txt", "")] }
      holds := do
        return (← stateIs "f.txt" (.renamed "e.txt" none)) && (← statesOf "e.txt").isEmpty },
    { name :=
        "on an unborn branch a staged new file is staged as added on that branch, and unstaging it leaves it untracked"
      repository := { index := #[("a.txt", .file "a\n")], worktree := #[("a.txt", "a\n")] }
      holds := do
        let before ← statusOf
        let unstaged ← unstage #["a.txt"]
        return before ==
              some
                { head := .branch "main"
                  files := #[{ path := "a.txt", state := .changed (some .added) none }] } &&
            succeeded unstaged &&
            (← stateIs "a.txt" .untracked) },
    { name := "a detached checkout answers that it is detached"
      repository := { clean #[("a.txt", "a\n")] with head := .detached }
      holds := return ((← statusOf).map (·.head)) == some .detached },
    { name :=
        "a path with a space and a non-ASCII path round-trip through status, stage and unstage"
      repository :=
        writing (writing (clean #[("with space.txt", "one\n")]) "with space.txt" "two\n")
          "héllo.txt" "h\n"
      holds := do
        let before :=
          (← stateIs "with space.txt" (.changed none (some .modified))) &&
            (← stateIs "héllo.txt" .untracked)
        let staged ← stage #["with space.txt", "héllo.txt"]
        let afterStage :=
          (← stateIs "with space.txt" (.changed (some .modified) none)) &&
            (← stateIs "héllo.txt" (.changed (some .added) none))
        let unstaged ← unstage #["with space.txt", "héllo.txt"]
        let afterUnstage :=
          (← stateIs "with space.txt" (.changed none (some .modified))) &&
            (← stateIs "héllo.txt" .untracked)
        return before && succeeded staged && afterStage && succeeded unstaged && afterUnstage },
    { name :=
        "staging a path in neither the index nor the working tree is refused, and nothing is staged, the request's other paths included"
      repository := writing (clean #[("a.txt", "one\n")]) "a.txt" "two\n"
      holds := do
        let before ← statusOf
        let staged ← stage #["a.txt", "nope.txt"]
        return !succeeded staged && before.isSome && (← statusOf) == before },
    { name := "fileAt of HEAD and a committed file is its content"
      repository := writing (clean #[("a.txt", "one\n"), ("src/b.txt", "b\n")]) "a.txt" "two\n"
      holds := do
        return (← fileAt "HEAD" "a.txt") == .ok (some "one\n") &&
            (← fileAt "HEAD" "src/b.txt") == .ok (some "b\n") },
    { name := "fileAt of a path HEAD lacks, an untracked file's among them, is none"
      repository := writing (clean #[("a.txt", "a\n")]) "n.txt" "new\n"
      holds := do
        return (← fileAt "HEAD" "n.txt") == .ok none && (← fileAt "HEAD" "gone.txt") == .ok none },
    { name := "fileAt of a revision that is not there is none"
      repository := clean #[("a.txt", "a\n")]
      holds := return (← fileAt "nope" "a.txt") == .ok none },
    { name := "fileAt of a named revision is the content that revision has, not HEAD's"
      repository :=
        { clean #[("src/a.txt", "now\n")] with
          revisions := #[("v1", #[("src/a.txt", "then\n"), ("old.txt", "old\n")])] }
      holds := do
        return (← fileAt "v1" "src/a.txt") == .ok (some "then\n") &&
            (← fileAt "v1" "old.txt") == .ok (some "old\n") &&
            (← fileAt "HEAD" "old.txt") == .ok none },
    { name := "fileAt keeps a byte that is not UTF-8 as the store's escape of it"
      repository := clean #[("bin.txt", "a".push (Char.ofNat 0x10DC80) ++ "b\n")]
      holds :=
        return (← fileAt "HEAD" "bin.txt") == .ok (some ("a".push (Char.ofNat 0x10DC80) ++ "b\n")) },
    { name := "fileAt on an unborn branch is none"
      repository := { index := #[("a.txt", .file "a\n")], worktree := #[("a.txt", "a\n")] }
      holds := return (← fileAt "HEAD" "a.txt") == .ok none },
    { name :=
        "watched names a directory, and HEAD and the index under it, and its refs as a tree under it"
      repository := clean #[("a.txt", "a\n")]
      holds := do
        match ← watched with
        | .error _ =>
          return false
        | .ok answer =>
          let under (path : System.FilePath) :=
            path.toString.startsWith (answer.directory.toString ++ "/")
          return answer.directory.isAbsolute &&
              answer.paths.any (fun path => under path && path.fileName == some "HEAD") &&
              answer.paths.any (fun path => under path && path.fileName == some "index") &&
              answer.trees == #[answer.directory / "refs"] }] ++
    hunkProperties ++
    worktreeProperties ++
    historyProperties ++
    discardProperties ++
    commitProperties ++
    remoteProperties ++
    branchProperties ++
    stashProperties

end Editor.VersionControlContract

namespace VcApiTest

open Editor

/-- The checks of what an implementation registers over `packages`, taken
together ("And what an implementation registers", in the module docs), each
with what must hold as a sentence. -/
def registrationChecks (packages : Array Package) : List (String × Bool) :=
  let registered := packages.map Package.registered
  let names := ", ".intercalate (packages.map (·.name)).toList
  let backends : Array VcApi.Backend :=
    registered.flatMap fun collected =>
      collected.extensions.filterMap fun (key, value) =>
        if key == TypeName.typeName VcApi.Backend then value.get? VcApi.Backend else none
  let jobs := registered.flatMap fun collected => collected.jobs.map (·.name)
  let segments := registered.flatMap fun collected => collected.segments.map (·.name)
  [(s!"`{names}` register a backend at `VcApi.Backend` named `{VcApi.gitBackendName}`",
        backends.any (·.name == VcApi.gitBackendName))] ++
    VcApi.gutterJobs.toList.map
      (fun job =>
        (s!"`{names}` register a job under `{job}`, a gutter job `vc-api` declares",
          jobs.contains job)) ++
    [(s!"`{names}` register a segment under `{VcApi.reviewSegmentName}`, the segment `vc-api` declares",
        segments.contains VcApi.reviewSegmentName)]

end VcApiTest
