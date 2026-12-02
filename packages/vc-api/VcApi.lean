import Editor.Diff.Script
import Editor.Gutter.Track
import Editor.Job
import Editor.Program

/-!
# The interface library `vc-api`: the version-control interface

The interface package `vc-api` (`packages/vc-api/`), staged in the core's
Lake package until features-as-packages phase 6, when its last user in the
core moved out, and moved here with a `git mv` and a lakefile, no import
line in it changed. It imports only the core's API, and its test library
(`VcApiTest`) only that, this library and the core's test kit.

What the editor asks of a version-control system, in its own terms: which
files of a repository have changed and how, to stage or unstage files or
one hunk of a file, to discard a change from the working tree, to commit
what is staged (a new commit, `HEAD` amended, extended or reworded, a fixup
or a squash) and read a commit's message, its worktrees and branches, a
branch's change against its base, to make and remove a worktree, a
branch's history: its log, a range of it, a file's blame, and two ranges
of commits compared, and to fetch, pull and push, with the remotes and how
the checked-out branch stands against its upstream, to check out,
make, rename and delete a branch and set its upstream, and to save, apply,
pop and drop a stash, with the list of stashes.
It is a port like the others (`Editor/Program.lean`): requests, a reply
type for each, a pure model of a repository (`VcApiTest/Fake.lean`, the
interface's fake) and a contract every implementation is held to
(`VcApiTest/Contract.lean`). Git is one implementation (the
`version-control` package's `VersionControl/Git.lean`), which runs git as
jobs; jj would be
another handler of the same requests (`docs/design/version-control.md`).

An implementation runs inside a job: its handler answers each request in
`JobM` (`Handler`), and a program over this port runs against it with
`Program.runM`. The model answers each request as a pure function of a
repository (`Model.handle`), and `Program.run` runs the same program
against it.

## The rules

- **Paths** are relative to the repository's root, `/`-separated, as UTF-8
  strings. A path the system prints that is not UTF-8 makes a status
  `unparsable`.
- **A status** (`Status`) is what is checked out (`Head`), the
  checked-out branch's upstream (below), and every file
  that differs from it, sorted by path, then by state in the order of
  `FileState.rank`. A path appears once, with one exception: a path
  removed from the index and still on disk is a staged deletion and also
  untracked. The model does the same. A rename only in the working tree (a
  file added with intent to add after a move) is no state of its own: it is
  the origin's unstaged deletion and the new path's unstaged addition, the
  origin's staged change, if it has one, joined to the first.
- **`stage paths`** makes the index hold each path as the working tree has
  it: a path that is gone from the working tree is removed from the index,
  and a conflict is resolved to the working tree's content. A path in
  neither the index nor the working tree refuses the whole request, and
  nothing is staged.
- **`unstage paths`** makes the index hold each path as `HEAD` has it, or
  removes it from the index when `HEAD` lacks it, an unborn branch's
  included.
- **A hunk** (`LineHunk`) is one run of changed lines with the lines
  around it: the change a hunk makes, with the context that locates it in
  the text it is applied to. Each line keeps its line feed; only the last
  line of a text may lack one, which is how "no newline at end of file"
  is carried. Its context comes from that text: the index, the old side,
  when staging; the index, the new side, when unstaging; the working file,
  the new side, when discarding.
- **`stageHunk path hunk`**: `hunk` is of the file against the index, and
  the index's lines `before ++ removed ++ after` at row `oldLine` become
  `before ++ added ++ after`. Lines that are not there refuse it, and the
  index is as it was.
- **`unstageHunk path hunk`**: `hunk` is of the index against `HEAD`, and
  its reverse is applied to the index: the index's lines `before ++ added
  ++ after` at row `newLine` become `before ++ removed ++ after`. Lines
  that are not there refuse it.
- **`discard what`** drops a change from the working tree, and never
  touches the index (`Discard`):
  - `hunk path hunk`: `hunk` is of the file against the index, or of the
    index against `HEAD`, and its reverse is applied to the working file:
    its lines `before ++ added ++ after` become `before ++ removed ++
    after`. They are looked for as `git apply` looks: at row `newLine`, then
    the row below, the row above, two below, two above, and so on; a hunk
    whose context starts at row 0 must match at the file's start, and one
    with no context after at its end. Lines found nowhere refuse it, and
    the working file is as it was.
  - `files paths`: each path's working file is restored from the index's
    merged entry. A path the index lacks, or holds in conflict, refuses the
    request, and each other path is restored all the same, as git restores
    it.
  - `untracked paths`: each path the index does not hold is deleted from
    the working tree; a path the index holds is left as it is, as `git
    clean` leaves it, and a path not on disk is passed over. No paths
    deletes nothing.
- **`commit spec`** makes the commit `spec` (`CommitSpec`) asks for, which
  grows by data, not by requests: a kind, a message, switches and an
  author. By kind (`CommitKind`): `new` makes `HEAD` a new commit of the
  index whose message is `message`; `amend` replaces `HEAD` with a commit
  of the index, with `HEAD`'s parents and author and the message; `extend`
  the same with `HEAD`'s message; `reword` the same with `HEAD`'s tree, the
  index untouched; `fixup target` and `squash target` make a new commit of
  the index whose message is `fixup! ` or `squash! ` and `target`'s
  subject. A message given is cleaned as git's `--cleanup=strip` cleans it:
  each line that starts with `#`, a comment line, is dropped, then white
  space (trailing white space, leading, trailing and doubled empty lines);
  a `#` after a space or inside a line is kept. The kinds that make their
  own ignore it. The switches
  (`CommitFlags`): `all` first stages every tracked path as the working
  tree has it (`reword` ignores it); `allowEmpty` lifts the refusals of a
  tree equal to its base's; `noVerify` skips the pre-commit hook; `signoff`
  appends a `Signed-off-by:` trailer naming the committer. `author`,
  `Name <email>`, is a new commit's author, or replaces an amended one's
  name, its time kept. The refusals, in the order a system meets them:
  `amend`, `extend` and `reword` on an unborn branch (status 128); a
  conflict (128); a hook that says no (1); a target that is not a commit
  (128); a tree equal to its base's, `HEAD`'s or, for the kinds that
  replace `HEAD`, its first parent's (1, nothing to commit, or the commit
  would be made empty); a message blank once cleaned, one of comment
  lines alone among them (1). Each is `failed`,
  with everything the system printed.
- **The status's upstream** (`Upstream`) is the checked-out branch's
  upstream, named as the system names it (`<remote>/<branch>`, or a local
  branch's name), the remote it is a branch of (none for a local branch)
  and its branch's name there, each as the branch's configuration says it,
  so a remote's name holding `/` or beginning another's never confuses
  them, born or unborn, and how `HEAD` stands against it (`Divergence`): of
  `HEAD`'s commits, how many the upstream lacks, and the reverse, counts of
  all commits, not first parents. The divergence is none when the
  upstream's commit is not there (its branch not fetched) or `HEAD` is
  unborn; the upstream is none when the branch has none or `HEAD` is
  detached.
- **A revision may be `@{upstream}`**: the checked-out branch's upstream's
  commit, wherever a revision is asked for.
- **`fetch spec`** (`FetchSpec`) makes each branch of the remote's
  repository its remote-tracking branch `<remote>/<branch>`; with no remote
  it fetches every remote. A remote that is not there is refused with
  status 128.
- **`pull spec`** (`PullSpec`) pulls the checked-out branch's upstream. It
  is refused, in this order: detached (128, `fatal: You are not currently
  on a branch.`), unborn (128, `fatal: <b> has no commit yet`), with no
  upstream (128, `fatal: The current branch <b> has no upstream branch.`),
  and with `rebase` and a changed tracked file (128), before anything is
  fetched. Then the upstream's branch alone is fetched, and: nothing when
  `HEAD` holds the upstream's commit; a fast-forward when `HEAD` is behind
  it, refused with status 1, the fetch kept, when a path it changes is
  changed in the index or the working tree; and when they have diverged,
  without `rebase` a refusal with status 128 and nothing merged (merging is
  out of this interface), with it `HEAD`'s first-parent commits since the
  merge base replayed onto the upstream's, each keeping its author and
  message.
- **`push spec`** (`PushSpec`) pushes the checked-out branch's commit to
  the target, or to the upstream's remote and branch. It is refused
  detached (128); unborn, to the upstream as a pull is (128) and elsewhere
  with status 1 (`error: src refspec refs/heads/<b> does not match any`,
  git's own); to the upstream with none (128); to a remote that is not
  there (128). A remote branch that is not an ancestor of the commit is
  refused with status 1, unless `forceWithLease`, which forces it only
  when the remote branch is what its remote-tracking branch holds, and is
  refused with status 1 otherwise. The remote-tracking branch moves with
  the push, and `setUpstream` makes the target the branch's upstream.
- **Network requests never wait for input**: a fetch, a pull or a push
  never prompts; an implementation turns off its own prompts, so a request
  that would need a password is refused, never left waiting.
- **`remotes`** is every remote (`Remote`), in byte order, each with its
  remote-tracking branches, sorted, `HEAD` left out.
- **`logRange base tip limit`** is `tip` and its first parents that are not
  ancestors of `base`, newest first, at most `limit`, each a `LogEntry`; a
  name that is not a commit is refused as `log` refuses it.
- **`fullMessage revision`** is the message of the commit `revision` names,
  as stored: its subject and body, every line feed kept, decoded by the
  store's escape rule. A name that is not a commit, an unborn `HEAD` among
  them, is refused with status 1, `<name> is not a commit`
  (`Error.notACommit`), as `log` refuses it.
- **`fileAt revision path`** is the content of `path` at `revision`, decoded
  by the store's escape rule (`File.decodeBytes`), so a byte that is not
  UTF-8 is kept as its escape: `none` when the revision does not have the
  path, which is so of a revision that is not there and of `HEAD` on an
  unborn branch. The empty revision is the index (git's `:<path>`). A path
  that names a directory is refused.
- **`watched`** is what to watch so as to see `HEAD` or the index move
  (`Watched`): one directory, the files in it whose change matters, and
  the trees in it under which any change matters (`Watched.matters`). It
  is neutral data: git names its common directory, with `HEAD` and the
  index of the checkout's own git directory, `packed-refs` and `refs`, and
  jj would name its operation heads.
- **`worktrees`** is every worktree of the repository (`Worktree`): the
  main one first, then the linked ones in path order, each its absolute
  path as the system spells it and what is checked out there. A bare main
  repository is no worktree and is not listed; a worktree whose directory
  is gone is still listed.
- **`branches`** is every local branch (`LocalBranch`), in byte order, each
  with its upstream as `branch.<b>.remote` and `branch.<b>.merge` hold it
  (`.` for a local branch, `refs/heads/` dropped), and the remotes as
  `remotes` gives them (`Branches`); an unborn branch has no commit and is
  not one.
- **`checkout target`** (`CheckoutTarget`): a local branch is checked out;
  a remote-tracking branch makes a local branch of its branch's name at its
  commit, tracking it, and checks that out. Refused: a name that is no
  local branch, a name only a remote has among them (128, `fatal: invalid
  reference: <b>`); a branch checked out in a linked worktree (128); a
  remote-tracking branch that is not there (128), or whose name a local
  branch already has (128); and a change in the index or the working tree,
  or an untracked file, that the checkout would overwrite (1, with what the
  system said), nothing moved. The checked-out branch is no change.
  Changes to paths equal in both commits are carried.
- **`createBranch spec`** (`BranchSpec`) makes the branch `name` at
  `start`, with no upstream; with `checkout` it is checked out, as a
  checkout is, and a refused checkout leaves no branch. Refused: without
  `checkout`, a taken name (128) before a start that is not there (128);
  with it, the start (128) before the name (128).
- **`renameBranch old new`** renames a local branch, the checked-out one
  too, unborn or not, carrying its upstream; `new == old` is no change.
  Refused: `old` that is no branch (128); `new` taken (128).
- **`deleteBranch spec`** (`DeleteSpec`) deletes a local branch and its
  upstream. Refused, in this order: a branch checked out in any worktree (1,
  forced or not); no such branch (1); without `force`, a branch not fully
  merged (`Error.notMerged`): merged is its commit being an ancestor of its
  upstream's, when it has one that is there, else of `HEAD`'s.
- **`setUpstream branch upstream`** makes `upstream` the branch's upstream.
  Refused: a branch that is not a born local branch (128); an upstream that
  is not there, a remote-tracking branch or, for `.`, a local branch (128).
  A local branch as its own upstream is no change.
- **`stashes`** is every stash (`Stash`), newest first, its place the `n`
  of `stash@{n}`, each its id and its message as listed: `On <branch>:
  <message>`, the message's lines joined by a space, or the system's own
  for an empty message (git's `WIP on <branch>: <abbrev> <subject>`), the
  branch `(no branch)` when detached. No stash is an empty list.
- **`stash (.save spec)`** (`StashSpec`) saves a stash, newest first, as
  its scope says (`StashScope`): `both` saves the index and the working
  tree and leaves both at `HEAD`; `index` saves the staged changes alone,
  each staged path put back to `HEAD` in the index and the working tree,
  and keeps unstaged changes to other paths; `worktree` saves both and
  keeps the index, the working tree put back to it. With
  `includeUntracked` the untracked files are saved too and removed from the
  working tree; without it they stay. Refused, in this order: an unborn
  branch (128), even with nothing changed; a conflict (128). A tree with
  nothing to save, its only changes untracked files that are not asked
  for among it, saves nothing and is no refusal. Then `index` with
  nothing staged (128). An index-only save of a path with both a staged
  and an unstaged change is the system's: git takes the staged hunks out
  of the working file, or saves and then fails, and the model refuses it
  (`VcApiTest/Fake.lean`, "The stashes").
- **`stash (.apply r)`** and **`stash (.pop r)`** give back the stash `r`
  names (`StashRef`), its index and its working tree as they were saved,
  onto the commit it was made on, and its untracked files; unrelated local
  changes are kept, and a pop then drops it. Refused with status 128, the
  entry kept: a conflict; staged changes over an index that differs from
  `HEAD`; a path the stash changes that is changed locally; an untracked
  file of the stash already on disk.
- **`stash (.drop r)`** drops the stash `r` names from the list.
- **A stash is named by its place and its id**: an apply, a pop and a
  drop first read the list, and are refused with `Error.staleStash` when
  `stash@{n}` is not `r.id` or there is none, nothing written.
- **`changes revision against`** is committed content only (`Changes`):
  the merge base of `revision` and `against`, and every path whose content
  differs between that base and `revision`, sorted, each with its content
  on both sides, `none` where a side lacks it. A change is of content:
  renames are off, so a moved file is its old path deleted and its new
  path added, and a change of mode alone is not listed. Content is decoded
  by the store's escape rule, as `fileAt`'s is; a submodule's side reads
  `Subproject commit <id>` and a line feed, as git prints it. A name that
  is not a commit is refused with status 1, `<name> is not a commit`, and
  two with no merge base with status 1, `<revision> and <against> have no
  merge base`. The reply's `tip` is the id `revision` resolved to. An empty
  `against` is no base: every file of `revision` is added, and the reply's
  `base` is empty, which is a root commit's change.
- **`log revision limit`** is `revision` and its first parents, newest
  first, at most `limit` (`LogEntry`): each its id, its parents (the first
  first; none for a root) and who wrote it (`Authored`: the author's name,
  the author time in seconds and the subject, the message's first paragraph
  joined by spaces). A merge is one entry. A name that is not a commit, an
  unborn `HEAD` among them, is refused with status 1, `<name> is not a
  commit`, as `changes` refuses it.
- **`blame revision path`** is each line of `path` at `revision` with the
  commit that last changed it (`Blame`): a line is passed to the first
  parent, then each other parent in order, whose file has it unchanged, and
  stays with the commit that has no such parent. Each named commit is
  listed once, in the order of its first line, with who wrote it. A line
  has no line feed: git's porcelain cannot tell a last line without one.
  `none` when the revision lacks the path; a name that is not a commit is
  refused as `log` refuses it.
- **`rangeDiff base old new`** is the commits of `base..old` against those
  of `base..new` (`RangeDiff`), merges left out, oldest first, each pair
  (`RangePair`) naming each side's commit by its 1-based index in its range,
  or none, and how they stand: the same change (`=`), the same commit
  changed (`!`), or in one range alone (`<`, `>`), in the order git's
  `range-diff` prints them; and the text it printed. Each name that is not
  a commit is refused as `log` refuses it.
- **`addWorktree path branch start`** makes a worktree at `path`: with
  `start`, on a new branch `branch` made there; without it, on the
  existing local branch `branch`. A branch that exists (with `start`), a
  missing branch or one checked out in another worktree (without it), or a
  path that is a worktree, refuses it, and nothing changes.
- **`removeWorktree path`** removes the linked worktree at `path` and its
  directory, and keeps its branch. The main worktree, a path that is no
  worktree and one holding a modified or untracked file refuse it, and
  nothing changes.
- **A name that starts with `-`** (a revision, `against`, a branch, a
  start, a range's base and tips, a fixup's or a squash's target, a
  fetch's remote, a push's target remote and branch, a log range's base
  and tip, a checkout's branch or remote and branch, a new branch's name
  and start, a rename's names, a deleted branch, and a set upstream's
  branch, remote and branch), which a
  system could read as an option, a worktree path that is not absolute,
  and a commit's author that is not `Name <email>` (a name that is not
  blank, ` <`, and an end of `>`), said `<author> is not Name <email>`,
  refuse the request before anything runs, as `invalid`
  (`Request.invalid?`). So does an index-only stash with untracked files,
  said `an index-only stash takes no untracked files`, a pair git refuses.
  A stash's message is never read as an option: a system is handed it as
  the value of its option. Every implementation calls it first.
- **Errors are values** (`Error`): a reply is an `Except`, and nothing is
  thrown. A command says `Error.describe` of a refusal. A branch not fully
  merged is a refusal of its own (`notMerged`), never read from what the
  system said, which is localized and has changed between versions, so a
  command can offer to force the delete. A stash that is no longer the
  entry it was read as is a refusal of its own too (`staleStash`), the
  editor's, said `stash@{<n>} is not <id>`.

## Where an addition goes

Each request comes with the phase that first uses it, with its tests and
both implementations behind it; none goes in ahead of them.

| Addition | Where |
|---|---|
| Another question of the repository or another write. A file at a revision (`fileAt`) and what to watch (`watched`) are here (phase 2), staging and unstaging a hunk (`stageHunk`, `unstageHunk`) and committing (`commit`) (phase 3), and the worktrees (`worktrees`), the branches (`branches`), a branch's change against its base (`changes`) and making and removing a worktree (`addWorktree`, `removeWorktree`) (phase 4), and a branch's log (`log`), a file's blame (`blame`) and two ranges compared (`rangeDiff`) (phase 5), all of the version-control roadmap; discarding a change from the working tree (`discard`) (magit-porcelain phase 2); a commit's full message (`fullMessage`) (magit-porcelain phase 4); and fetching, pulling and pushing (`fetch`, `pull`, `push`), the remotes (`remotes`) and a log range (`logRange`), with the status's upstream (magit-porcelain phase 5); and checking out, making, renaming and deleting a branch and setting its upstream (`checkout`, `createBranch`, `renameBranch`, `deleteBranch`, `setUpstream`), with the branches' upstreams and the remote branches in `branches` (magit-porcelain phase 6); and saving, applying, popping and dropping a stash (`stash`, its operation as data, `StashOp`) and the stashes (`stashes`) (magit-porcelain phase 7) | A constructor of `Request`, its case in `Request.Reply`, an operation here, a clause of `Model.handle`, a clause of `Git.handler`, and a property of the contract |
| Another way a file differs | A constructor of `FileState` (or of `Change` or `Conflict`), its case in the parser (`packages/version-control/VersionControl/Porcelain.lean`), in the model's status and printer, and in the status buffer's sections and rows (`packages/version-control/VersionControl/StatusTree.lean`) |
| Another kind of commit, or another switch | A constructor of `CommitKind`, or a field of `CommitFlags` (magit-porcelain phase 4's kinds and switches are there), its clause in the model's `committing` and in git's `commitArguments`, and a property of the contract; no new request |
| Another switch of a fetch, a pull or a push | A field of `FetchSpec`, `PullSpec` or `PushSpec`, its clause in the model and in git's arguments, and a property of the contract; no new request |
| Another way to stash | A constructor of `StashScope` or a field of `StashSpec`, its clause in the model (`stashing`) and in git's `stashArguments`, and a property of the contract; no new request |
| Another way a request fails | A constructor of `Error`, with its sentence in `Error.describe`; one refused before anything runs is a case of `Request.invalid?` |
| Another system (jj) | A handler of these requests, held to the contract; nothing here |

## Hunks

The port's own hunk helpers make a `LineHunk` of a hunk of the diff
service (`Diff.Hunk`, byte ranges of whole lines), so a consumer and the
model build one the same way:

- **The context** (`Hunk.context`) is 3 lines on each side, git's default,
  taken from the text the change is applied to: the old side of a hunk of
  the file against the index, to stage (`HunkSide.stage`), the new side of
  a hunk of the index against `HEAD`, to unstage (`HunkSide.unstage`), and
  the new side of a hunk of the file against the index, to discard
  (`HunkSide.discard`). It is clamped at that text's start and end, so
  short context is only ever at an end, where git then holds the hunk. Two
  changes one to three lines apart each have context that, in the other
  text, overlaps the other change, so a hunk located for one side would be
  refused on the other; the status buffer locates an unstaged hunk twice,
  to stage and to discard, whose removed and added lines are the same.
- **Partial hunks** (`LineHunk.partial`) change only the selected removed
  and added lines of the text they are applied to and leave the rest of it
  as it is. Staging, applied to the index, the old side, drops the
  unselected added lines and keeps the unselected removed ones, as
  context, before the selected added ones; unstaging and discarding,
  applied to the new side, drop the unselected removed lines and keep the
  unselected added ones, after the selected removed ones. The context and
  the rows are the hunk's. A selection of no line, or one that would put a
  line without a line feed before another line, is none.
- **A hunk is located** (`LineHunk.locate`) through a `Lines` of each
  text: the row of an offset, the offset of a row and a slice. The texts
  as strings (`Lines.ofText`, used by `LineHunk.ofTexts`) and as snapshots
  (`packages/version-control/VersionControl/Stage.lean`) are both one, so the one walk is
  pinned on strings.
- **Rows** are counted in line feeds, from 0: `oldLine` and `newLine` are
  the rows of the first context line, in the old and the new text.

## The backend point

`VcApi.Backend` is a **choice** by name (docs/design/extension-points.md,
"A hook, or a choice"): each value is a name and how to connect to a
repository (`connect`, given the git program of the workspace settings and
the repository's root), and a consumer connects through one of them, the
latest registered under the name `git` (`gitBackendName`, `VcApi.connect?`),
as `Extension.named` reads a choice. So config's backend named `git`,
registered after version control's, replaces it, and a backend of another
name is never used, however late it registers: which backend a workspace
uses is not configurable yet (a second backend needs a setting of its own,
docs/design/extension-points.md, "Open questions"). With no backend named
`git` it takes the case "no repository": working-set writes an empty
commit, and find-in-project lists no other worktree. Version control
registers `{ name := "git", connect := VersionControl.Git.handler }`. A
consumer that reads it from a job registers that job over the point
(`Extension.workJob`), which hands it every value; `connect?` makes the
choice among them.

## Names others reach

The three gutter jobs the core's reconciler starts (`VcApi.gutterJobs`,
the core's `Gutter.headJob`, `.diffJob` and `.refsJob`) and the mode line's
segment `review` (`VcApi.reviewSegmentName`), which the default order names.
Its registration check (`VcApiTest.registrationChecks`) holds an
implementation to them and to the backend `git`.

Pinned by the contract, which this package's test driver,
`vc-api-test`, runs against the model, and the `version-control` package's
linked test against the git implementation over the real process service,
in a temporary repository; and by `VcApiTest.vcApiChecks`.
-/

namespace Editor.VersionControl

/-- How the content of a file changed between two of its versions. A type
change (git's `T`) reads as modified. -/
inductive Change where
  /-- It is new. -/
  | added
  /-- Its content differs. -/
  | modified
  /-- It is gone. -/
  | deleted
  deriving DecidableEq, Repr

/-- How a file is in conflict, by which of the merge's three versions the
index holds: the base, ours and theirs. -/
inductive Conflict where
  /-- All three (`UU`). -/
  | bothModified
  /-- Ours and theirs, no base (`AA`). -/
  | bothAdded
  /-- The base alone (`DD`). -/
  | bothDeleted
  /-- Ours alone (`AU`). -/
  | addedByUs
  /-- Theirs alone (`UA`). -/
  | addedByThem
  /-- The base and theirs (`DU`). -/
  | deletedByUs
  /-- The base and ours (`UD`). -/
  | deletedByThem
  deriving DecidableEq, Repr

/-- How a file differs from what is checked out. -/
inductive FileState where
  /-- A change staged in the index against `HEAD`, and a change in the
  working tree against the index; at least one of them is there. -/
  | changed (staged : Option Change) (unstaged : Option Change)
  /-- Staged as renamed from `origin`, with a change in the working tree
  against the index. -/
  | renamed (origin : String) (unstaged : Option Change)
  /-- In the working tree and not in the index. -/
  | untracked
  /-- In conflict, `how`. -/
  | conflicted (how : Conflict)
  deriving DecidableEq, Repr

/-- Where a state sorts among the states of one path: a change, a rename, a
conflict, then untracked. -/
def FileState.rank : FileState → Nat
  | .changed .. => 0
  | .renamed .. => 1
  | .conflicted _ => 2
  | .untracked => 3

/-- A file that differs, and how. -/
structure FileStatus where
  /-- Its path, relative to the repository's root. -/
  path : String
  /-- How it differs. -/
  state : FileState
  deriving DecidableEq, Repr

/-- Whether `a` sorts before `b`: by path, then by the rank of the state. -/
def FileStatus.before (a b : FileStatus) : Bool :=
  decide (a.path < b.path) || (a.path == b.path && a.state.rank < b.state.rank)

/-- `files` sorted as a status holds them (`FileStatus.before`). -/
def sorted (files : Array FileStatus) : Array FileStatus :=
  files.qsort FileStatus.before

/-- What is checked out. -/
inductive Head where
  /-- The branch of this name, born or not. -/
  | branch (name : String)
  /-- No branch: `HEAD` is detached. -/
  | detached
  deriving DecidableEq, Repr

/-- How the checked-out branch stands against its upstream: counts of all
commits, not first parents. -/
structure Divergence where
  /-- How many commits of `HEAD` the upstream lacks. -/
  ahead : Nat
  /-- How many commits of the upstream `HEAD` lacks. -/
  behind : Nat
  deriving DecidableEq, Repr

/-- The checked-out branch's upstream ("The rules", in the module docs). -/
structure Upstream where
  /-- Its name as the system names it: `<remote>/<branch>`, or a local
  branch's name. -/
  name : String
  /-- The remote it is a branch of; none for a local branch. Read as the
  branch's configuration says it, never from `name`. -/
  remote : Option String
  /-- Its branch's name on that remote, or the local branch's name. -/
  branch : String
  /-- How `HEAD` stands against it; none when its commit is not there or
  `HEAD` is unborn. -/
  divergence : Option Divergence := none
  deriving DecidableEq, Repr

/-- What is checked out and every file that differs from it, sorted
(`sorted`). -/
structure Status where
  /-- What is checked out. -/
  head : Head
  /-- The files that differ. -/
  files : Array FileStatus := #[]
  /-- The checked-out branch's upstream; none when it has none or `HEAD` is
  detached. -/
  upstream : Option Upstream := none
  deriving DecidableEq, Repr

/-- Why a request failed. -/
inductive Error where
  /-- The system could not be run: it is not there, it was not allowed, it
  ran past its time limit or wrote past its output limit. -/
  | couldNotRun (error : ProcessError)
  /-- It ran and refused, ending as `exit`, and said `message` on its
  standard error. -/
  | failed (exit : Process.Exit) (message : String)
  /-- What it printed could not be read: `detail` says why. -/
  | unparsable (detail : String)
  /-- The request was refused before anything ran (`Request.invalid?`):
  `detail` says why. -/
  | invalid (detail : String)
  /-- A delete without force was refused because `branch` is not fully
  merged, the system having said `output`: a refusal of its own, so a
  command can offer to force it whatever language the system speaks. -/
  | notMerged (branch : String) (output : String)
  /-- An apply, a pop or a drop was refused because the stash at
  `stash@{index}` is no longer `id`, or there is none: the editor's own
  refusal, never read from the system, so a list read before another write
  never names the wrong stash. -/
  | staleStash (index : Nat) (id : String)
  deriving DecidableEq, Repr

/-- The first line of `text` that is not blank, trimmed; empty when there is
none. -/
def firstLine (text : String) : String :=
  (((text.splitOn "\n").map (·.trimAscii.toString)).find? (!·.isEmpty)).getD ""

/-- The refusal of a name that names no commit: status 1, `<name> is not a
commit`, written once for the model, git and the status buffer's read of its
recent commits. -/
def Error.notACommit (name : String) : Error :=
  .failed (.code 1) s!"{name} is not a commit"

/-- Why a request failed, as a clause for a person. -/
def Error.describe : Error → String
  | .couldNotRun error => s!"could not run: {error.describe}"
  | .failed (.code status) message =>
    match firstLine message with
    | "" => s!"exited with status {status}"
    | line => s!"exited with status {status}: {line}"
  | .failed (.signal signal) _ => s!"was ended by signal {signal}"
  | .unparsable detail => s!"printed what cannot be read: {detail}"
  | .invalid detail => s!"was not asked: {detail}"
  | .notMerged branch _ => s!"{branch} is not fully merged"
  | .staleStash index id => s!"stash@\{{index}} is not {id}"

/-- Two status replies are equal when they are the same case with equal
contents. `Except` derives no equality. -/
instance : DecidableEq (Except Error Status)
  | .ok a, .ok b =>
    if h : a = b then isTrue (congrArg Except.ok h) else isFalse fun e => h (Except.ok.inj e)
  | .error a, .error b =>
    if h : a = b then isTrue (congrArg Except.error h) else isFalse fun e => h (Except.error.inj e)
  | .ok _, .error _ => isFalse fun e => by cases e
  | .error _, .ok _ => isFalse fun e => by cases e

/-- Two replies of a write are equal when they are the same case with equal
contents. -/
instance : DecidableEq (Except Error Unit)
  | .ok a, .ok b =>
    isTrue
      (by
        cases a; cases b; rfl)
  | .error a, .error b =>
    if h : a = b then isTrue (congrArg Except.error h) else isFalse fun e => h (Except.error.inj e)
  | .ok _, .error _ => isFalse fun e => by cases e
  | .error _, .ok _ => isFalse fun e => by cases e

/-- What to watch so as to see `HEAD` or the index move: a directory to watch
whole, the files in it whose change matters, and the trees in it under which
any change matters. -/
structure Watched where
  /-- The directory to watch, with everything under it. -/
  directory : System.FilePath
  /-- The files whose change matters. -/
  paths : Array System.FilePath
  /-- The directories under which a change of any file matters. -/
  trees : Array System.FilePath
  deriving DecidableEq, Repr

/-- Whether `change`, a change a watch of `watched.directory` delivered,
matters: one at one of its paths or under one of its trees, but never at a
lock file (`*.lock`), which a system writes and renames away while it moves
`HEAD` or the index; and changes that were missed, which may have been
any. -/
def Watched.matters (watched : Watched) (change : FileWatch.Change) : Bool :=
  let path := change.path.toString
  change.kinds.missed ||
    !path.endsWith ".lock" &&
      (watched.paths.any (·.toString == path) ||
        watched.trees.any fun tree => path.startsWith (tree.toString ++ "/"))

/-- Two replies of `fileAt` are equal when they are the same case with equal
contents. -/
instance : DecidableEq (Except Error (Option String))
  | .ok a, .ok b =>
    if h : a = b then isTrue (congrArg Except.ok h) else isFalse fun e => h (Except.ok.inj e)
  | .error a, .error b =>
    if h : a = b then isTrue (congrArg Except.error h) else isFalse fun e => h (Except.error.inj e)
  | .ok _, .error _ => isFalse fun e => by cases e
  | .error _, .ok _ => isFalse fun e => by cases e

/-- Two replies of `watched` are equal when they are the same case with equal
contents. -/
instance : DecidableEq (Except Error Watched)
  | .ok a, .ok b =>
    if h : a = b then isTrue (congrArg Except.ok h) else isFalse fun e => h (Except.ok.inj e)
  | .error a, .error b =>
    if h : a = b then isTrue (congrArg Except.error h) else isFalse fun e => h (Except.error.inj e)
  | .ok _, .error _ => isFalse fun e => by cases e
  | .error _, .ok _ => isFalse fun e => by cases e

/-- The lines of `text`, each with its line feed; the last may lack one. The
empty text has none. -/
def linesOf (text : String) : Array String :=
  let parts := text.splitOn "\n"
  let ended := (parts.dropLast.map (· ++ "\n")).toArray
  match parts.getLast? with
  | some "" | none => ended
  | some last => ended.push last

/-- One run of changed lines and the lines of the index around it: the change
a hunk makes, with the context that locates it in the index ("The rules", in
the module docs). -/
structure LineHunk where
  /-- The row, from 0, in the old text, of the first line of `before`. -/
  oldLine : Nat
  /-- The row, from 0, in the new text, of the first line of `before`. -/
  newLine : Nat
  /-- The context before the change: the index's lines before it. -/
  before : Array String
  /-- The old text's lines the change replaces. -/
  removed : Array String
  /-- The new text's lines that replace them. -/
  added : Array String
  /-- The context after the change: the index's lines after it. -/
  after : Array String
  deriving DecidableEq, Repr

/-- A checkout of the repository: where its files are, and what is checked
out there. -/
structure Worktree where
  /-- Its directory, absolute, as the system spells it. -/
  path : System.FilePath
  /-- What is checked out there. -/
  head : Head
  deriving DecidableEq, Repr

/-- A file whose content differs between two revisions: its content on each
side, `none` where that side lacks it. -/
structure FileChange where
  /-- Its path, relative to the repository's root. -/
  path : String
  /-- Its content on the old side, the merge base's. -/
  old : Option String
  /-- Its content on the new side, the revision's. -/
  new : Option String
  deriving DecidableEq, Repr

/-- The change of a revision against its merge base with a named branch. -/
structure Changes where
  /-- The merge base's id, which `fileAt` reads at; empty for a change
  against no base. -/
  base : String
  /-- The id the revision resolved to. -/
  tip : String
  /-- Every file whose content differs, sorted by path. -/
  files : Array FileChange := #[]
  deriving DecidableEq, Repr

/-- Who wrote a commit, when, and what it says of itself. -/
structure Authored where
  /-- The author's name. -/
  author : String
  /-- The author's time, in seconds since the epoch. -/
  time : Nat
  /-- The subject: the first paragraph of the message, its lines joined by a
  space. -/
  subject : String
  deriving DecidableEq, Repr

/-- One commit of a log: its id, its parents and who wrote it. -/
structure LogEntry where
  /-- Its id. -/
  id : String
  /-- Its parents' ids, the first parent first. -/
  parents : Array String := #[]
  /-- Who wrote it, when, and its subject. -/
  authored : Authored
  deriving DecidableEq, Repr

/-- One line of a blamed file: the commit that last changed it, and its
text. -/
structure BlameLine where
  /-- The id of the commit that last changed the line. -/
  id : String
  /-- The line, without its line feed. -/
  text : String
  deriving DecidableEq, Repr

/-- A file's lines, each with the commit that last changed it. -/
structure Blame where
  /-- Each commit a line names, once, in the order of its first line, with
  who wrote it. -/
  commits : Array (String × Authored) := #[]
  /-- The lines, in order. -/
  lines : Array BlameLine := #[]
  deriving DecidableEq, Repr

/-- How a commit of one range stands to one of another, as `git range-diff`
says it. -/
inductive RangeRelation where
  /-- The same change (`=`). -/
  | same
  /-- The same commit, changed (`!`). -/
  | changed
  /-- In the old range alone (`<`). -/
  | removed
  /-- In the new range alone (`>`). -/
  | added
  deriving DecidableEq, Repr

/-- One line of a range-diff: the commit of each range it names, by its
1-based index in that range, and how they stand. -/
structure RangePair where
  /-- The old range's commit, if one. -/
  old : Option Nat
  /-- The new range's commit, if one. -/
  new : Option Nat
  /-- How they stand. -/
  relation : RangeRelation
  deriving DecidableEq, Repr

/-- Two ranges of commits compared: the pairs, in the order printed, and the
text printed. -/
structure RangeDiff where
  /-- The pairs, in the order printed. -/
  pairs : Array RangePair := #[]
  /-- What was printed, the diff of each changed pair's diffs among it. -/
  text : String := ""
  deriving DecidableEq, Repr

/-- Which commit a commit request makes ("The rules", in the module docs). -/
inductive CommitKind where
  /-- A new commit of the index, over `HEAD`. -/
  | new
  /-- `HEAD` replaced by a commit of the index, with the message given. -/
  | amend
  /-- `HEAD` replaced by a commit of the index, with `HEAD`'s message. -/
  | extend
  /-- `HEAD` replaced by a commit of `HEAD`'s tree, with the message given; the
  index is left as it is. -/
  | reword
  /-- A new commit of the index whose message is `fixup! ` and `target`'s
  subject. -/
  | fixup (target : String)
  /-- A new commit of the index whose message is `squash! ` and `target`'s
  subject. -/
  | squash (target : String)
  deriving DecidableEq, Repr

/-- The switches of a commit ("The rules", in the module docs). -/
structure CommitFlags where
  /-- Stage every tracked path as the working tree has it first (`--all`). -/
  all : Bool := false
  /-- Commit even when the tree would be its base's (`--allow-empty`). -/
  allowEmpty : Bool := false
  /-- Skip the pre-commit hook (`--no-verify`). -/
  noVerify : Bool := false
  /-- Append a `Signed-off-by:` trailer naming the committer (`--signoff`). -/
  signoff : Bool := false
  deriving DecidableEq, Repr

/-- What a commit request asks for: its kind, its message, its switches and
its author. -/
structure CommitSpec where
  /-- Which commit it makes. -/
  kind : CommitKind := .new
  /-- The message, for `new`, `amend` and `reword`; the other kinds make
  their own. -/
  message : String := ""
  /-- Its switches. -/
  flags : CommitFlags := {}
  /-- The author, `Name <email>`, in place of the committer for a new commit
  or of `HEAD`'s author for an amended one. -/
  author : Option String := none
  deriving DecidableEq, Repr

/-- What a discard drops from the working tree ("The rules", in the module
docs). -/
inductive Discard where
  /-- The reverse of `hunk`, applied to `path`'s working file. -/
  | hunk (path : String) (hunk : LineHunk)
  /-- Each path's working file, restored from the index. -/
  | files (paths : Array String)
  /-- Each path the index does not hold, deleted from the working tree. -/
  | untracked (paths : Array String)
  deriving DecidableEq, Repr

/-- A remote: its name and its remote-tracking branches. -/
structure Remote where
  /-- Its name. -/
  name : String
  /-- Its remote-tracking branches' names, without `<name>/`, sorted, `HEAD`
  left out. -/
  branches : Array String := #[]
  deriving DecidableEq, Repr

/-- A branch of a remote's repository. -/
structure RemoteBranch where
  /-- The remote's name. -/
  remote : String
  /-- The branch's name there. -/
  branch : String
  deriving DecidableEq, Repr

/-- A local branch: its name and its upstream, if it has one. -/
structure LocalBranch where
  /-- Its name, `refs/heads/` dropped. -/
  name : String
  /-- Its upstream as `branch.<b>.remote` and `branch.<b>.merge` hold it:
  the remote, `.` for a local branch, and the branch there, `refs/heads/`
  dropped; none when it has none. -/
  upstream : Option RemoteBranch := none
  deriving DecidableEq, Repr

/-- The branches ("The rules", in the module docs): the local ones, each
with its upstream, and the remotes, each with its remote-tracking
branches. -/
structure Branches where
  /-- The local branches, in byte order. -/
  locals : Array LocalBranch := #[]
  /-- The remotes, as `remotes` gives them. -/
  remotes : Array Remote := #[]
  deriving DecidableEq, Repr

/-- What a checkout checks out ("The rules", in the module docs). -/
inductive CheckoutTarget where
  /-- The local branch of this name. -/
  | branch (name : String)
  /-- A remote-tracking branch: a local branch of its branch's name made at
  its commit, tracking it, and checked out. -/
  | remote (branch : RemoteBranch)
  deriving DecidableEq, Repr

/-- What a new branch is ("The rules", in the module docs): its name, the
revision it starts at, and whether it is checked out. -/
structure BranchSpec where
  /-- Its name. -/
  name : String
  /-- The revision it is made at. -/
  start : String := "HEAD"
  /-- Whether it is checked out once made. -/
  checkout : Bool := false
  deriving DecidableEq, Repr

/-- What a delete of a branch asks for ("The rules", in the module docs). -/
structure DeleteSpec where
  /-- The branch. -/
  name : String
  /-- Delete it even when it is not fully merged. -/
  force : Bool := false
  deriving DecidableEq, Repr

/-- What a fetch asks for ("The rules", in the module docs). -/
structure FetchSpec where
  /-- The remote to fetch from; none fetches every remote. -/
  remote : Option String := none
  deriving DecidableEq, Repr

/-- What a pull from the checked-out branch's upstream asks for ("The
rules", in the module docs). -/
structure PullSpec where
  /-- Replay `HEAD`'s commits onto the upstream when they have diverged
  (`--rebase`), passed straight to the system. -/
  rebase : Bool := false
  deriving DecidableEq, Repr

/-- What a push of the checked-out branch asks for ("The rules", in the
module docs). -/
structure PushSpec where
  /-- The remote and branch to push to; none pushes to the upstream. -/
  target : Option RemoteBranch := none
  /-- Force it, but only when the remote branch is what its remote-tracking
  branch holds (`--force-with-lease`). -/
  forceWithLease : Bool := false
  /-- Make the target the branch's upstream (`--set-upstream`). -/
  setUpstream : Bool := false
  deriving DecidableEq, Repr

/-- What a stash save takes ("The rules", in the module docs). -/
inductive StashScope where
  /-- The index and the working tree, both left at `HEAD`. -/
  | both
  /-- The staged changes alone (git's `--staged`). -/
  | index
  /-- Both, the index kept and the working tree put back to it (git's
  `--keep-index`). -/
  | worktree
  deriving DecidableEq, Repr

/-- What a stash save asks for ("The rules", in the module docs). -/
structure StashSpec where
  /-- What it takes. -/
  scope : StashScope := .both
  /-- Also save the untracked files, and drop them from the working tree. -/
  includeUntracked : Bool := false
  /-- Its message; empty for the system's own. -/
  message : String := ""
  deriving DecidableEq, Repr

/-- One stash as listed: its id and its message. Its place in the list,
newest first, is its `n` in `stash@{n}`. -/
structure Stash where
  /-- Its commit's id. -/
  id : String
  /-- Its message, as the list says it. -/
  message : String
  deriving DecidableEq, Repr

/-- A stash named by its place in the list and by the id read there, so a
write is refused when the entry at that place is another
(`Error.staleStash`). -/
structure StashRef where
  /-- Its place, the `n` of `stash@{n}`. -/
  index : Nat
  /-- The id read at that place. -/
  id : String
  deriving DecidableEq, Repr

/-- What a stash request does ("The rules", in the module docs). -/
inductive StashOp where
  /-- Save a stash as `spec` asks. -/
  | save (spec : StashSpec)
  /-- Apply `stash`, its index and its working tree, and keep it. -/
  | apply (stash : StashRef)
  /-- Apply `stash` as `apply` does, then drop it. -/
  | pop (stash : StashRef)
  /-- Drop `stash` from the list. -/
  | drop (stash : StashRef)
  deriving DecidableEq, Repr

/-- What may be asked of a repository. -/
inductive Request where
  /-- What is checked out, and every file that differs from it. -/
  | status
  /-- Make the index hold each of `paths` as the working tree has it. -/
  | stage (paths : Array String)
  /-- Make the index hold each of `paths` as `HEAD` has it. -/
  | unstage (paths : Array String)
  /-- The content of `path` at `revision`, if the revision has it. -/
  | fileAt (revision path : String)
  /-- What to watch so as to see `HEAD` or the index move. -/
  | watched
  /-- Apply `hunk`, a hunk of `path` against the index, to the index. -/
  | stageHunk (path : String) (hunk : LineHunk)
  /-- Apply the reverse of `hunk`, a hunk of `path`'s index against `HEAD`,
  to the index. -/
  | unstageHunk (path : String) (hunk : LineHunk)
  /-- Make the commit `spec` asks for. -/
  | commit (spec : CommitSpec)
  /-- Every worktree of the repository. -/
  | worktrees
  /-- Every local branch's name. -/
  | branches
  /-- The change of `revision` against its merge base with `against`. -/
  | changes (revision against : String)
  /-- A new worktree at `path` on `branch`: a new branch made at `start`, or
  the existing branch when there is no `start`. -/
  | addWorktree (path : System.FilePath) (branch : String) (start : Option String)
  /-- The linked worktree at `path` gone, its branch kept. -/
  | removeWorktree (path : System.FilePath)
  /-- `revision` and its first parents, newest first, at most `limit`. -/
  | log (revision : String) (limit : Nat)
  /-- Each line of `path` at `revision`, with the commit that last changed
  it. -/
  | blame (revision path : String)
  /-- The commits of `base..old` against those of `base..new`. -/
  | rangeDiff (base old new : String)
  /-- Drop the change `what` names from the working tree. -/
  | discard (what : Discard)
  /-- The message of the commit `revision` names, as stored: its subject and
  body. -/
  | fullMessage (revision : String)
  /-- Fetch what `spec` asks for. -/
  | fetch (spec : FetchSpec)
  /-- Pull from the checked-out branch's upstream as `spec` asks. -/
  | pull (spec : PullSpec)
  /-- Push the checked-out branch as `spec` asks. -/
  | push (spec : PushSpec)
  /-- Every remote, with its remote-tracking branches. -/
  | remotes
  /-- `tip` and its first parents that are not ancestors of `base`, newest
  first, at most `limit`. -/
  | logRange (base tip : String) (limit : Nat)
  /-- Check out `target`. -/
  | checkout (target : CheckoutTarget)
  /-- Make the branch `spec` asks for. -/
  | createBranch (spec : BranchSpec)
  /-- Rename the local branch `old` to `new`. -/
  | renameBranch (old new : String)
  /-- Delete the local branch `spec` names. -/
  | deleteBranch (spec : DeleteSpec)
  /-- Make `upstream` the local branch `branch`'s upstream. -/
  | setUpstream (branch : String) (upstream : RemoteBranch)
  /-- Save, apply, pop or drop a stash, as `op` says. -/
  | stash (op : StashOp)
  /-- Every stash, newest first. -/
  | stashes
  deriving DecidableEq, Repr

/-- Why `request` is refused before anything runs, if it is ("The rules", in
the module docs): a name that starts with `-`, which a system could read as
an option, a worktree path that is not absolute, a commit's author that is
not `Name <email>`, or an index-only stash that would take untracked files.
Every implementation calls it first, so none can disagree. -/
def Request.invalid? : Request → Option String
  | .commit spec =>
    (match spec.kind with
      | .fixup target | .squash target => dashed #[target]
      | _ => none) <|>
      spec.author.bind malformed
  | .fullMessage revision => dashed #[revision]
  | .changes revision against => dashed #[revision, against]
  | .log revision _ => dashed #[revision]
  | .blame revision _ => dashed #[revision]
  | .rangeDiff base old new => dashed #[base, old, new]
  | .addWorktree path branch start => relative path <|> dashed (#[branch] ++ start.toArray)
  | .removeWorktree path => relative path
  | .fetch spec => dashed spec.remote.toArray
  | .push spec => dashed ((spec.target.map fun target => #[target.remote, target.branch]).getD #[])
  | .logRange base tip _ => dashed #[base, tip]
  | .checkout (.branch name) => dashed #[name]
  | .checkout (.remote target) => dashed #[target.remote, target.branch]
  | .createBranch spec => dashed #[spec.name, spec.start]
  | .renameBranch old new => dashed #[old, new]
  | .deleteBranch spec => dashed #[spec.name]
  | .setUpstream branch upstream => dashed #[branch, upstream.remote, upstream.branch]
  | .stash (.save { scope := .index, includeUntracked := true, .. }) =>
    some "an index-only stash takes no untracked files"
  | _ => none
where
  /-- The first of `names` that starts with `-`, said. -/
  dashed (names : Array String) : Option String :=
    (names.find? (·.startsWith "-")).map fun name => s!"{name} starts with -"
  /-- `path`, said, when it is not absolute. -/
  relative (path : System.FilePath) : Option String :=
    if path.isAbsolute then none else some s!"{path} is not absolute"
  /-- `author`, said, when it is not `Name <email>`: a name that is not
  blank, then ` <`, and an end of `>`. -/
  malformed (author : String) : Option String :=
    match author.splitOn " <" with
    | name :: _ :: _ =>
      if name.trimAscii.isEmpty || !author.endsWith ">" then some s!"{author} is not Name <email>"
      else none
    | _ => some s!"{author} is not Name <email>"

/-- Two replies of `fullMessage` are equal when they are the same case with
equal contents. -/
instance : DecidableEq (Except Error String)
  | .ok a, .ok b =>
    if h : a = b then isTrue (congrArg Except.ok h) else isFalse fun e => h (Except.ok.inj e)
  | .error a, .error b =>
    if h : a = b then isTrue (congrArg Except.error h) else isFalse fun e => h (Except.error.inj e)
  | .ok _, .error _ => isFalse fun e => by cases e
  | .error _, .ok _ => isFalse fun e => by cases e

/-- Two replies of `worktrees` are equal when they are the same case with
equal contents. -/
instance : DecidableEq (Except Error (Array Worktree))
  | .ok a, .ok b =>
    if h : a = b then isTrue (congrArg Except.ok h) else isFalse fun e => h (Except.ok.inj e)
  | .error a, .error b =>
    if h : a = b then isTrue (congrArg Except.error h) else isFalse fun e => h (Except.error.inj e)
  | .ok _, .error _ => isFalse fun e => by cases e
  | .error _, .ok _ => isFalse fun e => by cases e

/-- Two replies of `branches` are equal when they are the same case with
equal contents. -/
instance : DecidableEq (Except Error Branches)
  | .ok a, .ok b =>
    if h : a = b then isTrue (congrArg Except.ok h) else isFalse fun e => h (Except.ok.inj e)
  | .error a, .error b =>
    if h : a = b then isTrue (congrArg Except.error h) else isFalse fun e => h (Except.error.inj e)
  | .ok _, .error _ => isFalse fun e => by cases e
  | .error _, .ok _ => isFalse fun e => by cases e

/-- Two replies of `changes` are equal when they are the same case with equal
contents. -/
instance : DecidableEq (Except Error Changes)
  | .ok a, .ok b =>
    if h : a = b then isTrue (congrArg Except.ok h) else isFalse fun e => h (Except.ok.inj e)
  | .error a, .error b =>
    if h : a = b then isTrue (congrArg Except.error h) else isFalse fun e => h (Except.error.inj e)
  | .ok _, .error _ => isFalse fun e => by cases e
  | .error _, .ok _ => isFalse fun e => by cases e

/-- Two replies of `log` are equal when they are the same case with equal
contents. -/
instance : DecidableEq (Except Error (Array LogEntry))
  | .ok a, .ok b =>
    if h : a = b then isTrue (congrArg Except.ok h) else isFalse fun e => h (Except.ok.inj e)
  | .error a, .error b =>
    if h : a = b then isTrue (congrArg Except.error h) else isFalse fun e => h (Except.error.inj e)
  | .ok _, .error _ => isFalse fun e => by cases e
  | .error _, .ok _ => isFalse fun e => by cases e

/-- Two replies of `blame` are equal when they are the same case with equal
contents. -/
instance : DecidableEq (Except Error (Option Blame))
  | .ok a, .ok b =>
    if h : a = b then isTrue (congrArg Except.ok h) else isFalse fun e => h (Except.ok.inj e)
  | .error a, .error b =>
    if h : a = b then isTrue (congrArg Except.error h) else isFalse fun e => h (Except.error.inj e)
  | .ok _, .error _ => isFalse fun e => by cases e
  | .error _, .ok _ => isFalse fun e => by cases e

/-- Two replies of `rangeDiff` are equal when they are the same case with
equal contents. -/
instance : DecidableEq (Except Error RangeDiff)
  | .ok a, .ok b =>
    if h : a = b then isTrue (congrArg Except.ok h) else isFalse fun e => h (Except.ok.inj e)
  | .error a, .error b =>
    if h : a = b then isTrue (congrArg Except.error h) else isFalse fun e => h (Except.error.inj e)
  | .ok _, .error _ => isFalse fun e => by cases e
  | .error _, .ok _ => isFalse fun e => by cases e

/-- Two replies of `remotes` are equal when they are the same case with equal
contents. -/
instance : DecidableEq (Except Error (Array Remote))
  | .ok a, .ok b =>
    if h : a = b then isTrue (congrArg Except.ok h) else isFalse fun e => h (Except.ok.inj e)
  | .error a, .error b =>
    if h : a = b then isTrue (congrArg Except.error h) else isFalse fun e => h (Except.error.inj e)
  | .ok _, .error _ => isFalse fun e => by cases e
  | .error _, .ok _ => isFalse fun e => by cases e

/-- Two replies of `stashes` are equal when they are the same case with equal
contents. -/
instance : DecidableEq (Except Error (Array Stash))
  | .ok a, .ok b =>
    if h : a = b then isTrue (congrArg Except.ok h) else isFalse fun e => h (Except.ok.inj e)
  | .error a, .error b =>
    if h : a = b then isTrue (congrArg Except.error h) else isFalse fun e => h (Except.error.inj e)
  | .ok _, .error _ => isFalse fun e => by cases e
  | .error _, .ok _ => isFalse fun e => by cases e

/-- The type of the reply to each request: the status, nothing for a write
(a discard, a fetch, a pull, a push, each branch write and each stash write
among them), a file's content or none, what to watch, the worktree list,
the branches, a branch's change
against its base (`Changes`), a log or a log range, a blame or none, a
range-diff, a commit's message, the remotes, or the stashes; each refused
with an `Error`. -/
def Request.Reply : Request → Type
  | .status => Except Error Status
  | .stage _ => Except Error Unit
  | .unstage _ => Except Error Unit
  | .fileAt .. => Except Error (Option String)
  | .watched => Except Error Watched
  | .stageHunk .. => Except Error Unit
  | .unstageHunk .. => Except Error Unit
  | .commit _ => Except Error Unit
  | .worktrees => Except Error (Array Worktree)
  | .branches => Except Error Branches
  | .changes .. => Except Error Changes
  | .addWorktree .. => Except Error Unit
  | .removeWorktree _ => Except Error Unit
  | .log .. => Except Error (Array LogEntry)
  | .blame .. => Except Error (Option Blame)
  | .rangeDiff .. => Except Error RangeDiff
  | .discard _ => Except Error Unit
  | .fullMessage _ => Except Error String
  | .fetch _ => Except Error Unit
  | .pull _ => Except Error Unit
  | .push _ => Except Error Unit
  | .remotes => Except Error (Array Remote)
  | .logRange .. => Except Error (Array LogEntry)
  | .checkout _ => Except Error Unit
  | .createBranch _ => Except Error Unit
  | .renameBranch .. => Except Error Unit
  | .deleteBranch _ => Except Error Unit
  | .setUpstream .. => Except Error Unit
  | .stash _ => Except Error Unit
  | .stashes => Except Error (Array Stash)

/-- The version-control port: `Request` and the reply to each request. -/
abbrev port : Port :=
  { Request := Request, Reply := Request.Reply }

/-- A program over the version-control port. It has no error of its own: a
request that fails is answered so, as a value. -/
abbrev VersionControlM :=
  Program port

/-- An implementation: an answerer of the port's requests inside a job. -/
abbrev Handler :=
  (request : Request) → JobM request.Reply

/-- What is checked out and every file that differs from it. -/
def status : VersionControlM (Except Error Status) :=
  Program.request (port := port) .status

/-- Makes the index hold each of `paths` as the working tree has it. -/
def stage (paths : Array String) : VersionControlM (Except Error Unit) :=
  Program.request (port := port) (.stage paths)

/-- Makes the index hold each of `paths` as `HEAD` has it. -/
def unstage (paths : Array String) : VersionControlM (Except Error Unit) :=
  Program.request (port := port) (.unstage paths)

/-- The content of `path` at `revision`: `none` when the revision does not
have it, or is not there. -/
def fileAt (revision path : String) : VersionControlM (Except Error (Option String)) :=
  Program.request (port := port) (.fileAt revision path)

/-- What to watch so as to see `HEAD` or the index move. -/
def watched : VersionControlM (Except Error Watched) :=
  Program.request (port := port) .watched

/-- Applies `hunk`, a hunk of `path` against the index, to the index. -/
def stageHunk (path : String) (hunk : LineHunk) : VersionControlM (Except Error Unit) :=
  Program.request (port := port) (.stageHunk path hunk)

/-- Applies the reverse of `hunk`, a hunk of `path`'s index against `HEAD`, to
the index. -/
def unstageHunk (path : String) (hunk : LineHunk) : VersionControlM (Except Error Unit) :=
  Program.request (port := port) (.unstageHunk path hunk)

/-- Makes the commit `spec` asks for: a new commit of the index by default,
written `commit { message := … }`. -/
def commit (spec : CommitSpec) : VersionControlM (Except Error Unit) :=
  Program.request (port := port) (.commit spec)

/-- The message of the commit `revision` names, as stored: its subject and
body, every line feed kept. -/
def fullMessage (revision : String) : VersionControlM (Except Error String) :=
  Program.request (port := port) (.fullMessage revision)

/-- Every worktree of the repository: the main one first, then the linked
ones in path order. -/
def worktrees : VersionControlM (Except Error (Array Worktree)) :=
  Program.request (port := port) .worktrees

/-- The local branches, in byte order, each with its upstream, and the
remotes. -/
def branches : VersionControlM (Except Error Branches) :=
  Program.request (port := port) .branches

/-- The change of `revision` against its merge base with `against`. -/
def changes (revision against : String) : VersionControlM (Except Error Changes) :=
  Program.request (port := port) (.changes revision against)

/-- Makes a worktree at `path` on `branch`: a new branch made at `start`, or
the existing branch when there is no `start`. -/
def addWorktree (path : System.FilePath) (branch : String) (start : Option String := none) :
    VersionControlM (Except Error Unit) :=
  Program.request (port := port) (.addWorktree path branch start)

/-- Removes the linked worktree at `path`, keeping its branch. -/
def removeWorktree (path : System.FilePath) : VersionControlM (Except Error Unit) :=
  Program.request (port := port) (.removeWorktree path)

/-- `revision` and its first parents, newest first, at most `limit`. -/
def log (revision : String) (limit : Nat) : VersionControlM (Except Error (Array LogEntry)) :=
  Program.request (port := port) (.log revision limit)

/-- Each line of `path` at `revision` with the commit that last changed it;
`none` when the revision does not have the path. -/
def blame (revision path : String) : VersionControlM (Except Error (Option Blame)) :=
  Program.request (port := port) (.blame revision path)

/-- The commits of `base..old` against those of `base..new`, paired as
`git range-diff` pairs them. -/
def rangeDiff (base old new : String) : VersionControlM (Except Error RangeDiff) :=
  Program.request (port := port) (.rangeDiff base old new)

/-- Drops the change `what` names from the working tree. Protected, so that
`discard` alone is still `Functor.discard` wherever this namespace is
open. -/
protected def discard (what : Discard) : VersionControlM (Except Error Unit) :=
  Program.request (port := port) (.discard what)

/-- Fetches what `spec` asks for: one remote, or every remote. Protected, as
`discard` is, so the three network writes never capture a name where this
namespace is open. -/
protected def fetch (spec : FetchSpec) : VersionControlM (Except Error Unit) :=
  Program.request (port := port) (.fetch spec)

/-- Pulls from the checked-out branch's upstream as `spec` asks. Protected,
as `fetch` is. -/
protected def pull (spec : PullSpec) : VersionControlM (Except Error Unit) :=
  Program.request (port := port) (.pull spec)

/-- Pushes the checked-out branch as `spec` asks. Protected, so a bare `push`
is still `Array.push` wherever this namespace is open. -/
protected def push (spec : PushSpec) : VersionControlM (Except Error Unit) :=
  Program.request (port := port) (.push spec)

/-- Every remote, in byte order, each with its remote-tracking branches. -/
def remotes : VersionControlM (Except Error (Array Remote)) :=
  Program.request (port := port) .remotes

/-- `tip` and its first parents that are not ancestors of `base`, newest
first, at most `limit`. -/
def logRange (base tip : String) (limit : Nat) : VersionControlM (Except Error (Array LogEntry)) :=
  Program.request (port := port) (.logRange base tip limit)

/-- Checks out `target`. Protected, as `fetch` is, so it never captures a
name where this namespace is open. -/
protected def checkout (target : CheckoutTarget) : VersionControlM (Except Error Unit) :=
  Program.request (port := port) (.checkout target)

/-- Makes the branch `spec` asks for. -/
def createBranch (spec : BranchSpec) : VersionControlM (Except Error Unit) :=
  Program.request (port := port) (.createBranch spec)

/-- Renames the local branch `old` to `new`. -/
def renameBranch (old new : String) : VersionControlM (Except Error Unit) :=
  Program.request (port := port) (.renameBranch old new)

/-- Deletes the local branch `spec` names. -/
def deleteBranch (spec : DeleteSpec) : VersionControlM (Except Error Unit) :=
  Program.request (port := port) (.deleteBranch spec)

/-- Makes `upstream` the local branch `branch`'s upstream. Protected, since
`setUpstream` is also a push's switch. -/
protected def setUpstream (branch : String) (upstream : RemoteBranch) :
    VersionControlM (Except Error Unit) :=
  Program.request (port := port) (.setUpstream branch upstream)

/-- Saves, applies, pops or drops a stash, as `op` says. Protected, as
`fetch` is, so it never captures a name where this namespace is open. -/
protected def stash (op : StashOp) : VersionControlM (Except Error Unit) :=
  Program.request (port := port) (.stash op)

/-- Every stash, newest first. -/
def stashes : VersionControlM (Except Error (Array Stash)) :=
  Program.request (port := port) .stashes

/-! ## Hunks -/

/-- How many lines of context a hunk carries on each side: 3, git's
default. -/
def Hunk.context : Nat :=
  3

/-- Which way a hunk goes, which says which of its texts it is applied to,
the one its context comes from: the old one of a hunk of the file against
the index, to stage, the new one of a hunk of the index against `HEAD`, to
unstage, and the new one of a hunk of the file against the index, to
discard, the working file. -/
inductive HunkSide where
  /-- A hunk of the file against the index, to stage. -/
  | stage
  /-- A hunk of the index against `HEAD`, to unstage. -/
  | unstage
  /-- A hunk of the file against the index, to discard: its context is the
  working file's. -/
  | discard
  deriving DecidableEq, Repr

/-- What locating a hunk asks of a text, in a monad `m`. -/
structure Lines (m : Type → Type) where
  /-- Its length in bytes. -/
  size : Nat
  /-- How many rows it has: one more than its line feeds. -/
  rows : Nat
  /-- The row, from 0, of a byte offset. -/
  rowOf : Nat → m Nat
  /-- The byte offset where a row starts, for a row it has. -/
  rowStart : Nat → m Nat
  /-- Its bytes from a start up to, not including, a stop. -/
  slice : Nat → Nat → m String

/-- Where `row` starts in `lines`, or its end for a row past its last. -/
def Lines.startOf {m : Type → Type} [Monad m] (lines : Lines m) (row : Nat) : m Nat :=
  if row < lines.rows then lines.rowStart row else pure lines.size

/-- `text` as a `Lines`. -/
def Lines.ofText (text : String) : Lines Id :=
  let bytes := text.toUTF8
  let starts :=
    (List.range bytes.size).foldl
      (fun (starts : Array Nat) offset =>
        if bytes.get! offset == 10 then starts.push (offset + 1) else starts)
      #[0]
  { size := bytes.size, rows := starts.size
    rowOf := fun offset => (starts.filter (· ≤ offset)).size - 1
    rowStart := fun row => starts[row]?.getD bytes.size
    slice := fun start stop => (String.fromUTF8? (bytes.extract start stop)).getD "" }

/-- The hunk of the lines `before`, `removed`, `added` and `after`, each text
split at its line feeds, which are kept (`linesOf`). -/
def LineHunk.make (oldLine newLine : Nat) (before removed added after : String) : LineHunk :=
  { oldLine, newLine, before := linesOf before, removed := linesOf removed
    added := linesOf added, after := linesOf after }

/-- The `LineHunk` of `hunk`, a hunk of `old` against `new` going `side`, its
context taken from the text it is applied to ("The context", in the module
docs). -/
def LineHunk.locate {m : Type → Type} [Monad m] (side : HunkSide) (old new : Lines m)
    (hunk : Diff.Hunk) : m LineHunk := do
  let (index, start, stop) :=
    match side with
    | .stage => (old, hunk.oldStart, hunk.oldStop)
    | .unstage | .discard => (new, hunk.newStart, hunk.newStop)
  let startRow ← index.rowOf start
  let stopRow ← index.rowOf stop
  let first := startRow - min Hunk.context startRow
  let beforeStart ← index.startOf first
  let afterStop ←
    if stop == index.size then
      pure index.size
    else
      index.startOf (stopRow + Hunk.context)
  let before ← index.slice beforeStart start
  let after ← index.slice stop afterStop
  let count := startRow - first
  let oldRow ← old.rowOf hunk.oldStart
  let newRow ← new.rowOf hunk.newStart
  return LineHunk.make (oldRow - count) (newRow - count) before
      (← old.slice hunk.oldStart hunk.oldStop) (← new.slice hunk.newStart hunk.newStop) after

/-- The `LineHunk` of `hunk`, a hunk of the text `old` against `new` going
`side` (`LineHunk.locate`). -/
def LineHunk.ofTexts (side : HunkSide) (old new : String) (hunk : Diff.Hunk) : LineHunk :=
  LineHunk.locate side (Lines.ofText old) (Lines.ofText new) hunk

/-- Whether a run of lines keeps every line feed it must ("The rules", in the
module docs): only its last line may lack one, and only when no context
comes after it. -/
def wellEnded (run after : Array String) : Bool :=
  run.zipIdx.all fun (line, index) => line.endsWith "\n" || (index + 1 == run.size && after.isEmpty)

/-- The part of `hunk`, going `side`, that changes only the selected lines of
the text it is applied to: `removed` and `added` index `hunk.removed` and
`hunk.added` ("Partial hunks", in the module docs). Staging, applied to the
old side, keeps every removed line, and its added lines are the unselected
removed ones, then the selected added ones; unstaging and discarding,
applied to the new side, keep every added line, and their removed lines are
the selected removed ones, then the unselected added ones. `none` when no
line is selected, indices out of range ignored, or when a line without a
line feed would come before another or before context. -/
def LineHunk.partial (side : HunkSide) (hunk : LineHunk) (removed added : Array Nat) :
    Option LineHunk :=
  let pick (lines : Array String) (selected : Array Nat) (chosen : Bool) : Array String :=
    (lines.zipIdx.filter fun (_, index) => selected.contains index == chosen).map (·.1)
  let selectedRemoved := pick hunk.removed removed true
  let selectedAdded := pick hunk.added added true
  if selectedRemoved.isEmpty && selectedAdded.isEmpty then none
  else
    let part :=
      match side with
      | .stage => { hunk with added := pick hunk.removed removed false ++ selectedAdded }
      | .unstage | .discard =>
        { hunk with removed := selectedRemoved ++ pick hunk.added added false }
    if wellEnded part.removed part.after && wellEnded part.added part.after then some part else none

end Editor.VersionControl

namespace VcApi

open Editor

/-- A version-control backend: its name, and how to connect to the
repository at a root with a program (the workspace settings' `git`), the
handler that answers the port's requests inside a job ("The backend
point", in the module docs). A choice, by the name `gitBackendName`. -/
structure Backend where
  /-- The backend's name. -/
  name : String
  /-- The handler of the repository at the root, run with the program. -/
  connect : String → System.FilePath → VersionControl.Handler
  deriving TypeName

/-- The name of the backend version control registers, and the name the
choice at `Backend` is made by. -/
def gitBackendName : String :=
  "git"

/-- How a consumer connects, given every value registered at `Backend`
(registration order): through the latest one named `gitBackendName`, so
config's `git`, registered after a package's, is the one used, and a backend
of another name is not; `none` with no backend of that name, the case "no
repository". -/
def connect? (backends : Array Backend) :
    Option (String → System.FilePath → VersionControl.Handler) :=
  (backends.findRev? (·.name == gitBackendName)).map (·.connect)

/-- The names of the gutter's three jobs, which the core's reconciler starts
and version control registers: the core's. -/
def gutterJobs : Array String :=
  #[Gutter.headJob, Gutter.diffJob, Gutter.refsJob]

/-- The name of the mode line's segment of a review's counts, which the mode
line's default order names and version control registers. -/
def reviewSegmentName : String :=
  "review"

end VcApi
