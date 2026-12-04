# Version control

What the editor asks of a version-control system, the status buffer that
shows it, a file at a revision, the gutter that marks a tracked file's
lines against `HEAD`, staging a hunk, staging, unstaging and discarding
from the status buffer at every level, the commit transient and the message
buffer that commit, amend, extend, reword, fix up and squash, and
the worktrees, the branches and a branch's change against its base, with
the worktree list, the review buffer of a branch's change, and a branch's
history: its log, a file's blame, a commit's change, and the change since
the last review. The model is magit: every operation is a git command and its
parsed output, run as a job over the process service
([review-and-navigation.md](review-and-navigation.md), "Version control").
Git is one implementation of a small interface in the editor's own terms,
so jj, or an in-process library, is another.

Version control is the default package `version-control`
(`packages/version-control/`, two packages, `version-control` and
`version-control-gutter`) since the features-as-packages roadmap's phase
6, and its interface the interface package `vc-api` (`packages/vc-api/`),
which phase 5 staged in the core's Lake package and phase 6 moved out with
it. Built in `packages/vc-api/VcApi.lean` (the interface: the port, its
hunk helpers, the backend point `VcApi.Backend` and the names others
reach),
`packages/version-control/VersionControl/Porcelain.lean` (the reader of git's status),
`packages/version-control/VersionControl/Plumbing.lean` (the readers of its worktree
list, branches, raw diff, blobs and stashes),
`packages/version-control/VersionControl/HistoryRead.lean` (the readers of its log,
blame and range-diff),
`packages/version-control/VersionControl/Git.lean` (the git implementation),
`packages/vc-api/VcApiTest/Fake.lean` and `packages/vc-api/VcApiTest/Contract.lean` (the
interface's model, its fake, and its contract, with
`VcApiTest.registrationChecks`),
`packages/version-control/VersionControlTest/Git/Model.lean` (git's half of the model: what
git prints of it, and the job model that answers git's command lines),
`packages/version-control/VersionControl/StatusTree.lean` (the status
buffer's tree: its sections, rows, folds, motions and where the cursor
goes after an action),
`packages/version-control/VersionControl/StatusAction.lean` (what a stage,
an unstage or a discard in the status buffer asks),
`packages/version-control/VersionControl/Status.lean` (the status buffer),
`packages/version-control/VersionControl/Show.lean` (`vc-show`),
`packages/version-control/VersionControl/Gutter.lean` (the gutter),
`packages/version-control/VersionControl/Hunk.lean` and
`packages/version-control/VersionControl/Stage.lean` (staging a hunk),
`packages/version-control/VersionControl/Commit.lean` (the message buffer),
`packages/version-control/VersionControl/RemoteTransient.lean` and
`packages/version-control/VersionControl/Remote.lean` (the fetch, pull and
push transients and their job),
`packages/version-control/VersionControl/BranchTransient.lean` and
`packages/version-control/VersionControl/Branch.lean` (the branch
transient and its job),
`packages/version-control/VersionControl/StashTransient.lean` and
`packages/version-control/VersionControl/Stash.lean` (the stash
transient and its job),
`packages/version-control/VersionControl/Worktrees.lean` (the worktree list),
`packages/version-control/VersionControl/ReviewHunks.lean` and
`packages/version-control/VersionControl/Review.lean` (the review buffer),
`packages/version-control/VersionControl/Log.lean` (the log buffer),
`packages/version-control/VersionControl/Blame.lean` (the blame view),
`packages/version-control/VersionControl/Views.lean` (what those buffers share: a day,
the cursor's row, making a read-only buffer and showing it) and
`packages/version-control/VersionControl/Compiled.lean` (their registrations, the backend
`git` among them); the gutter's reconciler and its jobs' names and orders
are the core's, `lean/Editor/Gutter/Track.lean`.

**The backend point.** `VcApi.Backend { name; connect }` is how a feature
that is not version control reaches a repository: working-set's write asks
for `HEAD`'s commit and find-in-project for the worktrees, each from a job
registered over the point (`Extension.workJob`). The point is a choice by
the name `git` (`VcApi.connect?`): the latest backend of that name is used,
so config's `git` replaces version control's, and a backend of another
name is not used; with none named `git` each takes the case "no
repository". Version control
registers `{ name := "git", connect := Git.handler }`. Open, and not
changed by phase 5: the program a consumer passes `connect` is the
workspace settings' `git`, so a second backend (jj) would need a setting
of its own; and the workspace finder runs git itself, so a jj checkout is
found only by config's roots or by markers.

## The interface

A port of the `Program` kind, shaped like the clipboard's: a request type,
a reply type for each request, a pure model handler from a request and a
repository to a reply and a repository, and a real handler that answers each
request in `JobM`, run with `Program.runM` inside a job.

| Request | Reply |
|---|---|
| `status` | What is checked out (a branch, born or not, or detached), the checked-out branch's upstream with how `HEAD` stands against it (ahead and behind), and every file that differs from it |
| `stage paths` | Nothing; the index holds each path as the working tree has it |
| `unstage paths` | Nothing; the index holds each path as `HEAD` has it |
| `fileAt revision path` | The path's content at the revision, or none when the revision does not have it or is not there; the empty revision is the index |
| `watched` | What to watch so as to see `HEAD` or the index move: a directory, the files in it whose change matters, and the trees in it under which any change matters |
| `stageHunk path hunk` | Nothing; `hunk`, of the file against the index, is applied to the index |
| `unstageHunk path hunk` | Nothing; the reverse of `hunk`, of the index against `HEAD`, is applied to the index |
| `commit spec` | Nothing; the commit `spec` asks for is made: by its kind, `HEAD` a new commit of the index with its message, or `HEAD` replaced (amended with the index and its message, extended with the index and `HEAD`'s message, reworded with `HEAD`'s tree and its message, the index left), or a fixup or squash of a target, `fixup! ` or `squash! ` and the target's subject; with its switches (`--all`, `--allow-empty`, `--no-verify`, `--signoff`) and an author, `Name <email>` |
| `fullMessage revision` | The message of the commit `revision` names, as stored, subject and body. A name that is not a commit, an unborn `HEAD` among them, refuses it |
| `worktrees` | Every worktree of the repository, each its path and what is checked out there: the main one first, then the linked ones in path order. A bare main repository is no worktree; a worktree whose directory is gone is still listed |
| `branches` | Every local branch, in byte order, each with its upstream as its configuration holds it (`.` for a local branch), and the remotes as `remotes` gives them; an unborn branch has no commit and is not one |
| `changes revision against` | The merge base's id of `revision` and `against`, the id `revision` resolved to (its tip), and every path whose content differs between that base and `revision`, with both contents; against `""`, no base, every file of `revision` added. A name that is not a commit, or two with no merge base, refuse it |
| `addWorktree path branch start` | Nothing; a worktree at `path`, on a new branch `branch` made at `start`, or on the existing branch `branch` without a start |
| `removeWorktree path` | Nothing; the linked worktree at `path` and its directory are gone, its branch kept |
| `log revision limit` | `revision` and its first parents, newest first, at most `limit`: each its id, its parents and who wrote it (author, author time, subject). A name that is not a commit, an unborn `HEAD` among them, refuses it |
| `blame revision path` | Each line of `path` at `revision` with the commit that last changed it, and each such commit once with who wrote it; none when the revision lacks the path |
| `rangeDiff base old new` | The commits of `base..old` against those of `base..new`, paired as `git range-diff` pairs them (each side's index, and `=`, `!`, `<` or `>`), and the text it printed |
| `discard what` | Nothing; the change `what` names is dropped from the working tree: the reverse of a hunk applied to a working file, working files restored from the index, or untracked files deleted. The index is never touched |
| `fetch spec` | Nothing; each branch of one remote's repository, or of every remote's, is its remote-tracking branch `<remote>/<branch>` |
| `pull spec` | Nothing; the checked-out branch's upstream is fetched, and `HEAD` fast-forwarded to it, or with `--rebase` its commits replayed onto it. A detached, unborn or upstream-less branch, and a diverged one without `--rebase`, refuse it |
| `push spec` | Nothing; the checked-out branch's commit is the upstream's branch, or a picked remote's branch, its remote-tracking branch with it, `--force-with-lease` and `--set-upstream` as asked |
| `remotes` | Every remote, in byte order, each with its remote-tracking branches, `HEAD` left out |
| `logRange base tip limit` | `tip` and its first parents that are not ancestors of `base`, newest first, at most `limit`, each as `log` gives it |
| `checkout target` | Nothing; a local branch is checked out, or a remote-tracking branch made a local branch of its name, tracking it, and checked out. A name no local branch has, a branch another worktree has, and a change the checkout would overwrite refuse it |
| `createBranch spec` | Nothing; a branch `name` made at `start`, with no upstream, and checked out when `checkout` |
| `renameBranch old new` | Nothing; the local branch `old` is `new`, its upstream carried, the checked-out one too |
| `deleteBranch spec` | Nothing; the local branch and its upstream are gone. A branch checked out in any worktree refuses it, and one not fully merged without `force` (`notMerged`) |
| `setUpstream branch upstream` | Nothing; `upstream`, a remote-tracking branch or a local one (`.`), is the branch's upstream |
| `stashes` | Every stash, newest first, its place the `n` of `stash@{n}`, each its id and its message as listed (`On <branch>: <message>`, or the system's own for an empty message, git's `WIP on <branch>: …`) |
| `stash op` | Nothing; by its operation (`StashOp`): a save of the index and the working tree (`both`), of the staged changes alone (`index`), or of both keeping the index (`worktree`), with or without the untracked files and with a message; an apply or a pop of a stash, its index and working tree given back onto the commit it was made on, the pop dropping it; or a drop. An apply, a pop and a drop name the stash by its place and its id, and are refused as `staleStash` when the entry there is another |

- **Paths** are relative to the repository's root, `/`-separated, as UTF-8
  strings.
- **A file's state** is one of: a change staged against `HEAD` and a change
  in the working tree against the index, each `added`, `modified` or
  `deleted`, at least one of them there; a staged rename from an origin,
  with a change in the working tree since; untracked; or a conflict, of the
  seven kinds the index's base, ours and theirs name.
- **A status** holds its files sorted by path, then by state. A path
  appears once, except that a path removed from the index and still on
  disk is both a staged deletion and untracked. A rename only in the
  working tree (a file added with intent to add after a move) is no state
  of its own: it is the origin's unstaged deletion and the new path's
  unstaged addition, as git prints it with renames off.
- **Staging** a path that is gone removes it from the index, and staging a
  conflict resolves it to the working tree's content. A path in neither
  the index nor the working tree refuses the whole request, as git does,
  and nothing is staged.
- **Unstaging** a path `HEAD` lacks removes it from the index, an unborn
  branch's included.
- **A file at a revision** is its bytes decoded by the store's escape rule,
  so a byte that is not UTF-8 survives as its escape. `HEAD` on an unborn
  branch, an unknown revision and a path the revision lacks are all "not
  there": the editor has nothing to show in either case. A path that names
  a directory is refused. (The request is `fileAt` and not `show`, which is
  a keyword of Lean.)
- **What to watch** is neutral data: git names its common directory, with
  `HEAD` and `index` of the checkout's own git directory (a linked
  worktree's, under the common one), `packed-refs` and `refs` as a tree;
  jj would name its operation heads. A change matters at one of the files
  or under one of the trees, never at a lock file (`*.lock`), which a
  system writes and renames away while it moves `HEAD` or the index; a
  delivery that missed changes matters too. Objects and logs never do.
- **A hunk** (`LineHunk`) is a run of changed lines with the lines around
  it of the text it is applied to: the row in each text of its first
  context line, the context before, the lines removed, the lines added and
  the context after. Each line keeps its line feed, and only a text's last
  line may lack one, which is how "no newline at end of file" is carried.
  Its context comes from the index when it is applied to the index, the
  old side when staging and the new side when unstaging, and from the
  working file when it is discarded, the new side (`HunkSide.discard`).
  Lines that are not where a staged or unstaged hunk says refuse it, and
  the index is as it was.
- **A partial hunk** (`LineHunk.partial`) changes only the selected
  removed and added lines of the text it is applied to. Staging, applied to
  the index, the old side, keeps every removed line, and its added lines
  are the unselected removed ones, now context, then the selected added
  ones. Unstaging and discarding, applied to the new side, keep every
  added line, and their removed lines are the selected removed ones, then
  the unselected added ones. It goes through `stageHunk`, `unstageHunk`
  and `discard`, so a selection needs no request of its own. A selection
  of no line, or one that would put a line without a line feed before
  another, is none.
- **Discarding** drops a change from the working tree, three ways. A hunk
  (of the file against the index, or of the index against `HEAD` once
  unstaged) has its reverse applied to the working file, its lines found
  as `git apply` finds them: at its row in that file, `newLine`, then one
  row below, one above, two below, and on; a hunk whose context starts at
  row 0 only at the file's start, one with no context after only at its
  end. A hunk discarded after its unstage meets a working file whose rows
  moved with any unstaged change above it, which is why it may apply at
  an offset where staging is exact. Files are restored from the index's
  merged entry; a path the index lacks or holds in conflict refuses the
  request, each other path restored all the same, as `checkout-index`
  does. Untracked files are deleted, a path the index holds left alone and
  one not on disk passed over; no paths deletes nothing.
- **A commit grows by data, not by requests.** Its kinds, switches and
  author are fields of the one request's spec, so another kind or switch is
  a constructor or a field, a clause of the model and of git, and a
  property, never a new request. A message given is cleaned of white space
  alone, so a line that starts with `#` is kept; a sign-off appends a
  blank line and `Signed-off-by:` naming the committer. An author is a new
  commit's, or replaces an amended one's name, its time kept. The refusals
  come in the order git meets them: an amend of an unborn branch, a
  conflict, a hook that says no (unless `--no-verify`), a fixup's target
  that is not a commit, a tree equal to its base (`HEAD`'s, or its first
  parent's for the kinds that replace it; unless `--allow-empty`), a
  message blank once cleaned. A refusal carries everything the system
  printed, so a hook's output can be shown, not swallowed.
- **A commit's full message** is read whole, since `log` gives only
  subjects: the stored message, every line feed kept, which amending and
  rewording start from.
- **A branch's change is committed content only.** It is of `revision`
  against the merge base of `revision` and a branch the caller names, so
  `main`'s commits after the fork are not in it. An agent's uncommitted
  work is its worktree's status. The reply carries the merge base's id, so
  a consumer reads more at the base with `fileAt`. A change is of content:
  renames are off, so a moved file is its old path deleted and its new
  path added, and a change of mode alone, which keeps the content, is not
  listed. Content is decoded by the store's escape rule, as `fileAt`'s is,
  and a submodule's side reads `Subproject commit <id>`, as git prints it.
  A name that is not a commit is refused with status 1, `<name> is not a
  commit`, and two commits with no merge base with status 1, `<revision>
  and <against> have no merge base`, by the model and by git alike. The
  reply carries its tip, the id `revision` resolved to, so a consumer
  records the commit it read at. An empty `against` is no base: every file
  of `revision` is added and the base is empty, which is a root commit's
  change.
- **A log** is first-parent: a branch's own commits, magit's
  `--first-parent` view, deterministic, so the model matches git exactly.
  A merge is one entry; its change is against its first parent. Each entry
  has its id, its parents (the first first) and who wrote it: the
  author's name, the author time in seconds and the subject, git's `%s`,
  the message's first paragraph joined by spaces. The graph view waits.
- **A blame** is of the committed file at a revision, not of a buffer's
  unsaved text: a line is passed to the first parent, then each other in
  order, whose file has it unchanged, and stays with a commit none of whose
  parents has it. Each line has no line feed, since git's porcelain cannot
  tell a last line without one. Each commit a line names is listed once,
  in the order of its first line, with who wrote it.
- **A range-diff's reply is pairs and text.** The pairs, each side's
  commit by its 1-based index in its range (never an id, so no
  abbreviation length is pinned) and how they stand, are what the contract
  compares; the text, what git printed, the diff of each changed pair's
  diffs among it, is what a buffer shows.
- **Making a worktree** with a start makes the branch there; without one
  it checks out an existing local branch. A branch that exists (with a
  start), a missing branch or one checked out in another worktree (without
  one), or a path that is a worktree already, however it is spelled, or a
  directory that holds a file, refuses it and nothing changes: no branch
  is left behind. **Removing one** keeps its branch, and is refused for the main
  worktree, for a path that is no worktree, and for one holding a modified
  or untracked file. Neither has a command yet: agent dispatch calls them
  ([agent-hosting.md](agent-hosting.md)).
- **The status's upstream** is named as git names it (`<remote>/<branch>`,
  or a local branch's name), and carries the remote it is a branch of
  (none for a local branch) and its branch's name there, as the branch's
  configuration says them, born or unborn: a consumer never splits the
  name, which a remote's name holding `/` or beginning another's, or a
  local branch named like a remote's, would confuse. With them goes how
  `HEAD` stands against it: ahead and
  behind, counts of all commits, as git's `branch.ab` counts them. The
  counts are none when the upstream's commit is not there (its branch not
  fetched) or `HEAD` is unborn; the upstream is none with none configured
  or a detached `HEAD`. A separate push remote, magit's push target, is
  not part of this interface.
- **`@{upstream}`** is a revision wherever one is asked for, the
  checked-out branch's upstream's commit, so a branch named like a
  remote-tracking one cannot shadow it.
- **Fetch, pull and push grow by data**: another switch is a field of
  `FetchSpec`, `PullSpec` or `PushSpec`, a clause of the model and of git's
  arguments, and a property. A pull never merges: merging and conflict
  resolution are not this interface's, so a diverged branch is refused
  without `--rebase`, which is passed straight to the system, with no
  rebase interface. Each refusal comes in the order git meets it:
  detached, unborn, no upstream, a changed tracked file under `--rebase`,
  then, after the upstream's branch is fetched, a path the fast-forward
  would overwrite. A push to a remote branch that is not an ancestor of
  the commit is refused unless `--force-with-lease`, which forces it only
  when the remote branch is what its remote-tracking branch holds.
- **Branches grow by data**: a checkout's target, a new branch's start and
  whether it is checked out, and a delete's force are data of the five
  requests. Each refusal comes in the order git meets it. A checkout of a
  name no local branch has is refused, a name only a remote has among
  them, so a checkout never guesses a remote branch; a remote branch is
  checked out by naming it, and makes a local branch tracking it, refused
  when a local branch has its name. A checkout over a change in the index
  or the working tree, or an untracked file, that it would overwrite is
  refused with what the system said, and nothing moves; a change to a path
  equal in both commits is carried. A new branch never takes an upstream:
  without checking out, a taken name is refused before a start that is not
  there, and checked out, the start first, a refused checkout leaving no
  branch. A rename carries the upstream. A delete is refused for a branch
  checked out in any worktree, then for one that is not there, then,
  without force, for one not fully merged: its commit not an ancestor of
  its upstream's, when it has one that is there, else of `HEAD`'s. Setting
  an upstream that is not there is refused.
- **A stash grows by data, not by requests**: one request, `stash op`,
  carries its operation (`StashOp`), and a save its scope and switches
  (`StashSpec`), so another way to stash is a constructor or a field, a
  clause of the model and of git's arguments, and a property. A save with
  nothing to save, a tree whose only changes are untracked files not asked
  for among it, saves nothing and is no refusal; an unborn branch, a
  conflict, and an index-only save with nothing staged are refused with
  status 128, and an index-only save with untracked files before anything
  runs. An apply and a pop give back the staged changes as staged and
  keep unrelated local changes; each refuses with status 128, the entry
  kept, a path it changes that is changed locally and an untracked file of
  it already on disk. A stash is named by its place and the id read there:
  an implementation reads the list again before an apply, a pop or a drop,
  and refuses one whose entry has changed, so a status buffer that is out
  of date never drops the wrong stash.
- **Network requests never wait for input**: an implementation turns its
  own prompts off, so a request that needs a password is refused, its
  output kept, never left waiting at a prompt the editor cannot show.
- **A log range** is first-parent, as a log is: the tip's first parents
  until an ancestor of the base, which is what the status buffer lists as
  unpulled and unpushed.
- **A name that starts with `-`** (a revision, `against`, a branch, a
  start, a range's base and tips, a fetch's remote, a push's target, a log
  range's names, and every name of a checkout, a new branch, a rename, a
  delete and a set upstream), which a system could read as an option, and a worktree path that
  is not absolute are refused before anything runs, as `invalid`. One pure
  function, `Request.invalid?`, says so, and the model and git both call it
  first, so they cannot disagree.
- **Errors are values**: the system could not be run (missing, denied,
  past its time or output limit), it ran and refused (its exit and its
  standard error), what it printed cannot be read, the request was
  refused before anything ran, or a delete without force was refused
  because the branch is not fully merged (`notMerged`, with what the system
  said), a refusal of its own because the status buffer offers to force
  it, and the system's wording is localized and has changed between
  versions; or a stash that is no longer the entry it was read as
  (`staleStash`), the editor's own refusal.

The interface grows by data, one request at a time, with the phase that
first uses it: a file at a revision and what to watch came with the gutter
marks, a hunk staged and unstaged and a commit with staging hunks, and the
worktrees, the branches, a branch's change and making and removing a
worktree with worktree lifecycle, a log, a blame and a range-diff with
the history views, discarding with the magit-porcelain roadmap's
stage and discard at every level, a commit's kinds and full message with
its commit transient, and fetching, pulling, pushing, the remotes, a log
range and the status's upstream with its remotes phase, and checking out,
making, renaming and deleting a branch and setting its upstream, with the
branches' upstreams and the remote branches, with its branch transient,
and saving, applying, popping and dropping a stash and the stashes with
its stash transient.
Each comes with its reply type, a clause
of the model, a clause of the git implementation and a property of the
contract.

## The model and the contract

The model is a repository as a value: what is checked out, `HEAD`'s files,
the index (a file, or a conflict's three versions) and the working tree.
It also has named revisions (tags, each with its files) and its git and
common directories, which `fileAt` and `watched` answer from, and a
`commit` a test makes `HEAD` the index's files with, as a commit made
outside the editor does, and a pre-commit hook that refuses every commit,
printing what it is given. It applies a hunk where its rows say, exactly,
and refuses one whose lines are not there; git may apply a hunk at an
offset when its lines are found elsewhere, but the editor's hunks are made
from the index just read, so their rows are exact. A discarded hunk is not
exact: the model looks for its lines as `git apply` does (apply.c's
`find_pos`), from its row in the working file, one below, one above, and
on, held to the file's start or end where git holds it. It restores files
from the index as `checkout-index` does, restoring the paths it holds even
when it refuses another, and deletes untracked files as `git clean` does
with a path given. It makes each kind of commit, with its switches and
author, and refuses one in git's order: an amend of an unborn branch, a
conflict, its hook, a target that is not a commit (looked up after the
hook, as git does), a tree equal to its base, then a message blank once
cleaned as `--cleanup=strip` cleans it, its lines that start with `#`
dropped. Each commit and `HEAD` keep a
message (none for one that is its subject and a line feed, the writer's),
which gives the commit its subject as git's `%s` gives it, and a
committer, the hostile config's user, signs off. Its gaps are named in
its module doc: a sign-off always adds a blank line, where git joins an
existing trailer block; a merge in progress is not modelled; and a commit
of an empty tree reads as an unborn branch. Its status compares `HEAD` with the index and the
index with the working tree, path by path, and pairs renames as git's exact rename detection
does: each path added in the index, in path order, takes the first path
deleted in the index whose `HEAD` content is its content. An empty file is
paired too; git pairs it, and a property of the contract says so.

It also has a commit graph, its branches and its linked worktrees: the main
worktree's directory, commits besides `HEAD`'s by id (parents before
children), branches besides the checked-out one, `HEAD`'s parents and its
id, each linked worktree's directory, its branch or none for detached,
and whether it holds an untracked file, and the directories beside the
root that hold a file and are no worktree. A worktree's path is taken as
git takes it, `normal`: a trailing separator dropped and each `..`
resolved, which is git's answer while the directories hold no link. A name resolves to `HEAD`'s
commit (`HEAD`, or the checked-out branch while it is born), a branch's
commit, a tag (a parentless commit of its files) or a commit's id,
`HEAD`'s among them, and `fileAt` reads through that. Each commit says who
wrote it: unless it says otherwise, `a` at 2026-01-01T00:00:00Z, the
writer's fixed author and time, its subject its id (a tag's its name,
`HEAD`'s `head`), which is what the writer's messages are; a property
gives a commit another author or time. The merge base is the first of one commit's
ancestors, breadth-first, that is the other's: git's answer wherever the
merge base is unique, as in every property's graph; a criss-cross history
has several, and git picks one. A commit freezes `HEAD`'s commit into the
graph and makes `HEAD` a new commit whose parent it is, so a branch made
from `HEAD` before a commit stays where it was. Its log walks first
parents. Its blame hands each line down the graph as git's rule says,
through the model's line diff of each parent's text against the commit's:
git's answer when no rename or move is to be followed, as in every
property's graph; git also follows a file renamed whole, which the model
does not. Its range-diff takes each range as the ancestors of its tip that
are not the base's, merges dropped, oldest first, and pairs a new commit
`=` with the first old one of equal subject, author and patch (its change
against its first parent, hunks without row numbers), then `!` with the
first of equal subject. git pairs `!` by the cost of the diff of the two
patches under `--creation-factor`, so the two agree only where an amended
commit keeps its subject and most of its patch and two commits of
different subjects change different files, as in every property's graph.
It lists the pairs in git's order (range-diff.c's `output`). Making and removing a
worktree refuse with status 128 and git's message. git itself exits 255
when a new branch's name is taken, so the properties compare the exit only
where git's is 128.

It also has remotes (magit-porcelain phase 5): each remote's name and the
key of the served repository it fetches from and pushes to, two remotes
able to name one; each served repository's branches, each naming a commit
of the one graph (a commit only a served repository has is among the
commits, and may be a child of `HEAD`'s); the remote-tracking branches;
and each branch's upstream, as `branch.<b>.remote` and `branch.<b>.merge`
hold it. A remote-tracking name resolves to its commit and `@{upstream}`
to the upstream's. Its status names the upstream and counts ahead and
behind over all commits. A fetch makes each served branch its
remote-tracking branch; a pull refuses in git's order, fetches the
upstream's branch alone and then does nothing, fast-forwards (refused
when a path it changes is changed or untracked on disk), refuses a
diverged branch, or with `--rebase` replays `HEAD`'s first-parent commits
onto the upstream's under fresh ids, their authors and messages kept; a
push refuses in git's order, then rejects a non-fast-forward unless with
a lease that holds, moves the served branch and the remote-tracking one,
and with `--set-upstream` sets the upstream. Its gaps are named in its
module doc: one object store; a fetch never prunes or carries tags, and
makes no `refs/remotes/<r>/HEAD`; a rebase that conflicts or meets a
merge; `rebase.autoStash`; a lease to a local upstream.

Its branches (magit-porcelain phase 6) are its local branches, each with
its upstream, and its remotes. A checkout and a create that checks out
share one switch: refused with status 1, git's message, when a path whose
content differs between the two commits is changed in the index or the
working tree, or untracked on disk; otherwise the branch left keeps its
commit, `HEAD` moves to the target's, and a path equal in both commits
keeps its changes. A checkout of a local branch refuses a name that is no
local branch and a branch a linked worktree has; one of a remote-tracking
branch refuses one not tracked or whose name a local branch has, and makes
the branch tracking it. A create refuses in the order of git's two
commands: `git branch` a taken name before an unknown start, `git switch
-c` the start first. A rename carries the upstream and renames the
checked-out branch, an unborn one too. A delete refuses a branch checked
out anywhere, then a missing one, then, without force, one not merged as
git's `branch_merged` decides: its commit among the ancestors of its
upstream's commit, when that is there, else of `HEAD`'s. A set upstream
refuses a branch that is not born and an upstream that is not there. Its
gaps are named in its module doc: git carries a local change whose
content equals the target's, which the model refuses; a branch name's
format is left to git; an upstream whose remote is gone.

Its stashes (magit-porcelain phase 7) are a list, newest first, each a
commit of the graph whose first parent is the live `HEAD` at the save and
whose second is a commit of the saved index, with a third of the untracked
files when they were saved; so `log`, `changes` and `fileAt` read a stash
with no code of their own, and a save does not freeze `HEAD`, so an apply
right after it finds its base. A save refuses in git's order (unborn, a
conflict, then, after a tree with nothing to save is answered with no
change, an index-only save with nothing staged, or with a path that has
both a staged and an unstaged change), and is listed `On <b>: <message>`,
white space folded, or `WIP on <b>: <id> <subject>`. An apply refuses in
git's order (a conflict, a stash made on another commit, staged changes
over a changed index, a local change to a path it changes, an untracked
file of it on disk), and otherwise gives back the index and the working
tree; a pop drops it after, and a drop keeps its commits. Its gaps are
named in its module doc: the abbreviation in a `WIP` line; an index-only
save of a path with both staged and unstaged changes, which git takes the
staged hunks out of and the model refuses; a stash applied onto another
commit; git's unstaging of the index when it refuses a staged stash; and
the window between an implementation's list read and its write.

The model also prints its status as git prints it with the git
implementation's flags, so the real parser reads the model's status, and
it builds the job model whose process scripts answer the git
implementation's command lines in a repository: the status read, the
writes a test names (a hunk's apply or discard exits 0 whatever it is fed,
a discard of files or untracked files for its paths, and a commit of the
spec named too, unless the repository has a hook), both runs of `fileAt` for
each file of `HEAD`, of the index and of each named revision (an id made of the content alone, then its bytes), the
first run exiting 1 for each revision and path a test names missing, and
`watched`, the worktree list read, printed as git prints it with `-z`,
and the resolve of `HEAD`, which prints `HEAD`'s id or exits 1 on an
unborn branch. It prints `HEAD`'s log as git prints it with the log's
format too, which the real log parser reads as the model's log, and
answers the reads of the remotes phase: the remotes' two reads, the head
ref's and the upstream's reads, the resolve of `@{upstream}` and the two
ranges the status buffer's recent read asks, each printed as git prints
it, and a fetch, a pull or a push a test names, run as the network command
with the arguments the repository's upstream gives, exiting 0; and of the
branches phase: the branch list read, the existence read of each local
branch, printing its commit, and each branch write a test names, exiting
0 on its command line, a checkout's and a checked-out create's under the
worktree command; and of the stash phase: the stash ref's read, printing
the newest stash's id or exiting 1 with none, the list read, printing the
model's stashes as git prints them, so a fixture whose setup has no stash
draws none, and each stash write a test names, exiting 0, a drop under the
plain command and the others under the worktree command. Its scripts
can be tagged to answer only once a write has started
(`Repository.scriptsAfter`), so a driver's git answers as the repository
is after a push.
A command no script names is refused as "not found", so a test that asks
for a missing path names it.

The contract is one list of properties, each a program over the port and
the repository it starts from, run three ways:

- against the model, by `model-test`;
- the git implementation's status read of each property's repository on
  that job model, by `model-test`: the process model's scripts are static,
  so only a read runs there;
- against the git implementation over the library's process service, by
  `contract-test`, in a temporary repository written out from the
  property's repository with git's own plumbing (`init`, `commit`,
  `hash-object`, `update-index` with `--cacheinfo` and, for a conflict's
  stages, `--index-info`; each named revision a commit of its files alone,
  made with an index file of its own, `write-tree` and `commit-tree`, and
  tagged with `update-ref`; and each file written with the store's escapes
  turned back into their bytes, so a content may hold a byte that is not
  UTF-8), every child's git kept from the user's and the
  system's config (`GIT_CONFIG_NOSYSTEM` and the test's own `HOME`) and
  given, as the user's (`GIT_CONFIG_GLOBAL`), a config that asks for what
  the command line pins away: copies found by `status.renames` and
  `diff.renames`, no untracked files listed, a patch's whitespace fixed
  (`apply.whitespace=fix`) and its context matched loosely
  (`apply.ignoreWhitespace=change`), a message's comment lines stripped
  (`commit.cleanup=strip`), the comment lines those that start with `;`
  (`core.commentChar=;`), which `-c core.commentChar=#` pins away, remote branches guessed for a new worktree
  (`worktree.guessRemote`) and for a checkout of a name only a remote has
  (`checkout.defaultRemote=origin`), which `--no-guess` pins away, and
  every new branch tracking its start (`branch.autoSetupMerge=always`),
  which `--no-track` pins away, none of which may change what is made, every commit but `HEAD`'s ignored by blame
  (`blame.ignoreRevsFile`), and a pull that rebases (`pull.rebase=true`)
  and a push to `mirror` (`remote.pushDefault=mirror`), neither of which
  may change what a pull or a push does; with a user, which no commit runs without, and
  signing off. Every child's git also gets `GIT_EDITOR=false`, so a git
  that would launch an editor fails, and a developer's own `GIT_EDITOR`,
  `VISUAL` or `EDITOR` never reaches a test; and the editor's runs have
  the variables that name an author or a committer removed, so the
  config's user is the committer who signs off.
  The writer also writes the model's graph, each commit with
  `commit-tree` over its parents' real ids, `HEAD`'s over its parents
  with its branch pointed at it and the index read from it, then each
  commit that descends from `HEAD`'s (a served repository's commit over
  it), so its parent is written first, each other
  branch with `update-ref`, and each linked worktree with `git worktree
  add` beside the repository, a dirty one given an untracked file, and
  each directory that holds a file beside it with one file. Each commit
  is written by its author at its time (`GIT_AUTHOR_NAME`,
  `GIT_AUTHOR_DATE` and `GIT_COMMITTER_DATE`), the committer always `a`, so
  a commit by `b` has an author who is not its committer, and its message
  is the model's message when it has one, stored as given (`commit-tree
  -m`; `HEAD`'s first commit with `--cleanup=verbatim`), and otherwise its
  subject. The writer also writes `~/ignore-revs` naming every
  commit but `HEAD`'s, which the hostile config's `blame.ignoreRevsFile`
  names. Each served repository is a bare repository beside the written
  one, in the property's own temporary directory, each of its branches
  pushed into it from the written repository by id; each remote is added
  on its path, each remote-tracking branch written with `update-ref` and
  each upstream with `git config`. Only local paths: no test touches the
  network. The
  temporary directory is spelled with links resolved, as git spells a
  worktree's path. A repository's hook is written as an executable
  `.git/hooks/pre-commit` run by `/bin/sh`, its first line printed on its
  standard output and the rest on its standard error. The editor runs git
  under the user's config, so the contract does too, under a hostile one.
  `contract-test` runs the properties in eight concurrent lanes, each
  property in its own temporary repository and home, and reports their
  failures in the list's order, each property that throws failing alone.
  A new property must therefore not depend on another having run, which
  it never could: each starts from its own repository. The lanes are bounded, not one per property, because each
  property's job must end within the contract test's patience.
  A property may say what it saw (`Property.seen`, flake-root-causes phase
  3): whether it held and a sentence, from the same run, which both
  runners, over the model and over git, print beside its name when it
  does not hold (`Property.failure`). The hook refusal's says how the
  commit answered, its exit and whole message quoted or any other error
  as it is, and both reads of `a.txt`; the others see nothing more than
  whether they held.

Its first property is the adapter test that git and the model agree on a
repository with a staged, an unstaged, an untracked, a renamed and a
conflicted file. The properties of a hunk take their hunks as the editor
does, from the texts the repository holds, through the model's line diff
and the pure core of hunks, so a property tests the interface and not a
diff engine; one of them is the adapter test that staging one hunk of a
file with two changed hunks stages that hunk alone. Others stage a hunk
after another is staged, one whose context overlaps another change, a
last line without a line feed and one that adds it, CRLF lines and an
added line ending in spaces, quoted paths and an empty index file; unstage
one of two staged hunks; and commit, on an unborn branch, with nothing
staged, with a conflicted file (refused with status 128 before the hook
runs, as the model refuses it) and under a hook that refuses.

The properties of committing (magit-porcelain phase 4) never write an id:
a fixup's target and a parent come from `log`, and a message is read back
whole with `fullMessage`. They sign off, commit past a refusing hook with
`--no-verify`, read the full message of `HEAD` and of another commit (and
refuse a name that is not one, a dashed one and an unborn `HEAD`), clean a
message as `--cleanup=strip` does, its `#` lines dropped, refuse one of `#`
lines alone as empty, amend over the same parent keeping `HEAD`'s author
and author time, extend with `HEAD`'s message kept byte for byte (a `#`
line and trailing spaces among it), reword with a change staged, which
stays staged, make a fixup and a squash of a commit taken from the log,
commit with `--allow-empty` and with `--all` (an untracked file left out),
set an author and refuse a malformed one and a dashed target before
anything runs, refuse the amending kinds on an unborn branch and a fixup
of a name that is not a commit with status 128, an extend that would make
the commit empty and a blank message with status 1, and pin git's order:
a hook runs before a fixup's target is looked up, and with nothing staged
a blank message is refused as nothing to commit.

The properties of discarding read a working file the one way the
interface can, staging it and reading the index back, so that read comes
last. They discard an unstaged hunk, and one of two changes three lines
apart whose context is the working file's; a staged hunk, unstaged and then
discarded from a working file with an unstaged line above it, where it
applies at an offset; a hunk whose lines are in the working file twice,
once nearer its row in the index than its own row is, which fails if git
looks for it from the index's row; a hunk whose lines are nowhere,
refused; files, a modified and a deleted one, the index as it was, and
with a path the index lacks, refused and the other restored; and untracked
files, one in an untracked directory, which are gone from disk and from the
status, with a tracked path passed with them left alone and a discard of
no paths deleting nothing. Partial hunks stage, unstage and discard
exactly the selected lines of a hunk of two removed and two added lines.

The properties of worktrees never write a path: each takes the main
worktree's path from the `worktrees` reply and names the others beside it,
so one program holds of the model's `/r` and of a temporary directory. One
is the adapter test that creating a worktree for a new branch and removing
it leaves the list as it was, with the worktree on its branch in between;
others list linked and detached worktrees, make one on an existing branch,
refuse each bad making and removal (a dirty worktree among them, under the
hostile config's `status.showUntrackedFiles=no`; an existing worktree's
path spelled with a trailing `/` or through `..`, and a directory that
holds a file, each leaving the branches as they were; and a tag's name or
a commit's id with no start, which git alone would detach at), refuse a leading `-` and
a relative path, list the branches, and take a branch's change against
`main`: each file changed since the fork with both contents and `main`'s
later commits not in it, a branch made from `HEAD` before a commit, a move
and a copy under a config asking for copies, a byte that is not UTF-8,
and the two refusals with their exit and message, so a drift between
model and git is caught.

The properties of the remotes (magit-porcelain phase 5) never write an
id either, and observe the remote's side through the port alone: a second
remote, `mirror`, on the same served repository, fetched after a push to
`origin`, reads what the bare repository holds, which the push's own move
of `origin/<branch>` cannot fake. They fetch one remote (its
remote-tracking branch moving to a child of `HEAD`'s) and every remote,
refusing an unknown one; read the upstream behind, diverged, not fetched
and absent, and its remote and branch as configured, for a branch whose
name holds `/`, a local branch's upstream and an unborn branch's; read log ranges both ways and refuse `@{upstream}` with no
upstream; pull a branch behind its upstream (with and without
`--rebase`), refuse a diverged one without `--rebase`, a branch with no
upstream, a dirty tree under `--rebase` and a fast-forward over a changed
file, and rebase a diverged one; push to the upstream, with and without
`--set-upstream` elsewhere, with `--force-with-lease` refused while the
remote has moved and forcing after a fetch, refuse a plain push of a
diverged branch and each push refusal in git's order; and list the
remotes, `HEAD` left out.

The properties of the branches (magit-porcelain phase 6) never write an
id either: ids come from `log`, and a branch's upstream from the
`branches` reply. Their repository has a merged branch `topic`, an
unmerged one `side` and a branch only `origin` has, `feature`. They list
the branches with their upstreams, a local one `.`, and the remotes, one
with no branch among them; check out a local branch, `HEAD` moving to its
commit and its files with it; refuse a name only a remote has, which
fails if the command line stops pinning `checkout.defaultRemote` away;
check out the remote-only branch as a local branch tracking it, and refuse
it a second time; refuse a checkout over a changed file, nothing moving,
and carry a change staged to a path equal in both commits; create a branch
and check it out at a parent taken from the log, and one not checked out,
each with no upstream under the hostile `branch.autoSetupMerge=always`,
each refusal in its command's order; rename a branch, its upstream
carried, and the checked-out one; refuse an unmerged branch's delete
without force as not fully merged, then force it; delete a branch merged
into `HEAD` and one merged to its upstream alone without force, and refuse
the checked-out branch's and a missing one's; set a remote and a local
upstream, refusing one that is not there and a missing branch; and refuse
a dashed name in each before anything runs.

The properties of the stashes (magit-porcelain phase 7) never write an id
either: ids come from the `stashes` reply, and every property starts from
a repository with no stash. Their repository has a staged and an unstaged
file, so a save that keeps the wrong half shows in the status. A save of
both leaves the working tree clean and adds one entry, `WIP on main: … head`;
an index-only save keeps the unstaged file, its working file read back;
a pop gives the status back exactly, the staged and unstaged split with
it, the list empty again, through a clean status in between; a
worktree-only save keeps the staged file alone; untracked files go with
`-u` and come back, untracked, on a pop, under the hostile config's
`status.showUntrackedFiles=no`, and stay without it; a tree with nothing
to save saves nothing; an index-only save with nothing staged and every
save on an unborn branch are refused with status 128; an apply keeps the
entry and a drop of the older of two leaves the newer, by id; a stale id
is refused with nothing changed; a pop over a local change, made through a
discarded hunk, and one whose untracked file is back on disk are refused
with status 128, the entry kept; and an index-only save with untracked
files is refused before anything runs, a message's lines listed joined by
a space.

The properties of a branch's history never compare an id with a written
one: ids come from replies, and authors, times and subjects are compared.
A log lists a branch's commits through a merge, each with its parents and
who wrote it, one of them by `b` a day later, and gives the two newest when
asked for two; a blame names each line's commit and its author through a
commit that changed one line, written by `b` and committed by `a`, so an
author read from the wrong commit, or the committer read for it, fails; its
changed line is close to the one it replaced, so it fails too if the
command line stops clearing `blame.ignoreRevsFile`, under which git would
hand that line to the parent. A range-diff pairs an amended last commit
`!`, a branch rebased past a commit of `main` on another file all `=`, and
a dropped commit and a gained one `<` then `>` in git's order. A change's
tip is its revision's commit, and a root commit's change against `""` is
its files added. Each refusal of a name that is not a commit has its exit
and message.

## The git implementation

Each run is one `Process.runWithin` in the repository's root, or a fed
`Process.runWithInput` for a hunk, a hunk's discard, a commit, a change's
blobs and the empty tree, one a request but `fileAt`, `changes`, `addWorktree`, `log`, `blame`,
`rangeDiff`, `fullMessage`, `pull`, `push`, `remotes`, `logRange`, `branches`, a refused `deleteBranch`, `stashes` and a stash's apply, pop and drop, which run several, so the child gets its directory's
environment and is killed with its process group when its job is
cancelled. No binding is added.

| Request | Command line |
|---|---|
| status | `git -c status.renames=true -c diff.renames=true status --porcelain=v2 -z --branch --untracked-files=all --find-renames`; when it names an upstream of a branch, `git config -z --get-regexp ^branch\..*\.(remote|merge)$`, read for that branch's keys alone (exit 1 is none set) |
| stage | `git add --all -- <paths>` |
| unstage | `git reset -q -- <paths>` |
| fileAt | `git rev-parse --verify --quiet <revision>:<path>`, then `git cat-file blob <id>` with the id it printed |
| watched | `git rev-parse --git-dir --git-common-dir` |
| stageHunk | `git -c apply.whitespace=nowarn -c apply.ignoreWhitespace=false apply --cached -`, fed the hunk's patch |
| unstageHunk | The same with `--reverse`, fed the patch of the hunk of the index against `HEAD` |
| commit, new | `git -c core.commentChar=# commit --file=- --cleanup=strip`, fed the message |
| commit, amend | `git -c core.commentChar=# commit --amend --file=- --cleanup=strip`, fed the message |
| commit, reword | `git -c core.commentChar=# commit --amend --only --file=- --cleanup=strip`, fed the message |
| commit, extend | `git -c core.commentChar=# commit --amend --no-edit --cleanup=verbatim`, fed nothing |
| commit, fixup or squash | `git -c core.commentChar=# commit --fixup=<target> --no-edit` or `--squash=<target> --no-edit`, fed nothing |
| commit's switches | After the kind's: `--all` (never for a reword), `--allow-empty`, `--no-verify`, `--signoff`, in that order, then `--author=<author>` |
| fullMessage | The name resolved, then `git cat-file commit <id>`, the message read after the headers' empty line |
| worktrees | `git worktree list --porcelain -z` |
| branches | `git for-each-ref --format=%(refname) refs/heads/`, `git config -z --get-regexp ^branch\..*\.(remote|merge)$` (exit 1 is none set), then the remotes' two reads |
| changes | `git rev-parse --verify --quiet <name>^{commit}` for each name, `git merge-base <R> <A>`, `git diff-tree -r -z --no-renames <M> <R>`, then `git cat-file --batch` fed each distinct blob id, one a line; against `""`, `git hash-object -t tree --stdin` fed nothing in place of the merge base |
| log | The name resolved, then `git rev-list --first-parent --max-count=<limit> --no-commit-header --encoding=UTF-8 --format=%H%x00%P%x00%an%x00%at%x00%s <id> --` |
| blame | The name resolved, `git rev-parse --verify --quiet <id>:<path>` (exit 1 is none), then `git blame --porcelain --ignore-revs-file= <id> -- <path>` |
| rangeDiff | Each name resolved, then `git range-diff --no-color --no-notes --creation-factor=60 <B> <O> <N>` |
| addWorktree | `git rev-parse --verify --quiet refs/heads/<branch>`; then `git worktree add --quiet -b <branch> <path> <start>`, and `git branch -D <branch>` when that exits non-zero, or `git worktree add --quiet <path> <branch>` |
| removeWorktree | `git -c status.showUntrackedFiles=normal worktree remove <path>` |
| discard a hunk | `git -c core.autocrlf=false -c apply.whitespace=nowarn -c apply.ignoreWhitespace=false apply --reverse -`, fed the hunk's discard patch |
| discard files | `git checkout-index --force -- <paths>` |
| discard untracked files | `git clean --force --quiet -- <paths>` |
| fetch | `git fetch <remote>`, or `git fetch --all` |
| pull | `git symbolic-ref --quiet HEAD`, `git for-each-ref --format=%(upstream:remotename)%00%(upstream:remoteref) refs/heads/<b>`, then `git pull --no-rebase --ff-only <remote> <ref>` or `git pull --rebase <remote> <ref>` |
| push | To the upstream, the same two reads; elsewhere the first alone; then `git push [--force-with-lease] [--set-upstream] <remote> refs/heads/<b>:<ref>` |
| remotes | `git remote`, then `git for-each-ref --format=%(refname) refs/remotes/` |
| logRange | Each name resolved, then `git rev-list --first-parent --max-count=<limit> --no-commit-header --encoding=UTF-8 --format=… <tip> ^<base> --` |
| checkout | `git switch --no-guess <b>`, or of a remote-tracking branch `git switch --track -c <b> refs/remotes/<r>/<b>`, as making a worktree runs |
| createBranch | `git branch --no-track <name> <start>`, or checked out `git switch --no-track -c <name> <start>`, as a checkout runs |
| renameBranch | `git branch -m <old> <new>` |
| deleteBranch | `git branch -d <b>`, or forced `git branch -D <b>`; refused with status 1 without force, `git rev-parse --verify --quiet refs/heads/<b>` and the worktree list |
| setUpstream | `git branch --set-upstream-to=<ref> <b>`, `<ref>` `refs/heads/<x>` for `.`, else `refs/remotes/<r>/<x>` |
| stashes | `git rev-parse --verify --quiet refs/stash` (exit 1 is none), then `git log --walk-reflogs --no-show-signature --no-color -z --format=%H%x00%gs refs/stash --` |
| stash, save | `git stash push --quiet`, then `--staged` (index) or `--keep-index` (worktree), `--include-untracked` when asked, and `--message=<m>` when there is one, as a checkout runs |
| stash, apply, pop or drop | The stashes' two reads, refused as `staleStash` unless `stash@{n}` has the id; then `git stash apply --index --quiet refs/stash@{n}`, `git stash pop --index --quiet refs/stash@{n}`, each as a checkout runs, or `git stash drop --quiet refs/stash@{n}` |

- git runs under the user's config, so each flag pins what that config
  could change: `-z` ends each record with a NUL and never quotes a path;
  `--branch` adds the headers that say what is checked out;
  `--untracked-files=all` lists untracked files one per file, so the
  status buffer has one line per file; `--find-renames` turns renames on.
  `--find-renames` leaves copies as the config says, and a config of
  `copies` in `status.renames`, or in `diff.renames` when the first is
  not set, makes git print copy records, so the two `-c`, which outrank
  every config file, pin detection at renames, never copies.
- `git reset` unstages on an unborn branch, where `git restore --staged`
  does not.
- The environment is the editor's less `GIT_DIR`, `GIT_WORK_TREE` and
  `GIT_INDEX_FILE`, so git answers for the root and its own index; with
  `GIT_OPTIONAL_LOCKS=0`, so a status read never takes the index lock, as
  magit's do, and a read cannot make a stage fail; and with
  `GIT_LITERAL_PATHSPECS=1`, so a path holding `*` or `:` is a path.
- The limits are named constants of policy: 16 MiB of each stream and
  30 s. A run past either is "could not run", never a parse of output cut
  short. So a file at a revision past 16 MiB is not read, and a buffer of
  one has no gutter: the editor thread never copies a huge old text.
- **A file at a revision is two plumbing runs, not `git show`.** `rev-parse
  --verify --quiet` exits 1 and says nothing when the revision does not
  have the path or is not there, so "not there" is told from a failure by
  the exit alone; `git show` tells them apart only in its message, and on a
  blob it applies the user's `textconv` filter, which plumbing never does
  (the contract runs under a hostile user config by design). A directory's
  id is a tree, which `cat-file blob` refuses.
- **A hunk's patch** is pure: a `diff --git` header and `---`/`+++` lines
  naming the path C-quoted, always, so a space, a quote or a byte past
  ASCII reads back as itself; one `@@ -o,oc +n,nc @@` line, a side's start
  its row plus one, or the row itself when its count is 0 (`-0,0` into an
  empty index file), as git prints it; then the context, removed, added
  and context lines, each that lacks a line feed followed by `\ No newline
  at end of file`. Staging's `n` is its `o`: nothing before the hunk
  changes. Unstaging's is the index's row, and `--reverse` has git match
  the `+` side, context and index lines, against the index. Its text is
  turned back into bytes by the store's rule, so an escape is its byte
  again.
- **Applying is strict.** The two `-c` pin what a user's config could
  change: `apply.whitespace=fix` would rewrite trailing spaces and a
  carriage return on an added line, and `apply.ignoreWhitespace=change`
  would match context loosely. Never `--unidiff-zero`, `--recount`,
  `-C<n>` or `--3way`: every context line must match the index exactly,
  or git refuses and the index is untouched, the main guard against a
  wrong patch. `--cached` never touches the working tree, so a wrong
  patch is undone by unstaging the whole file, and the file is never at
  risk.
- **A discarded hunk** is applied with `--reverse` and without
  `--cached`, so only the working tree changes and git matches the patch's
  `+` side, the context and the added lines, against the working file. git
  is let find it at an offset, as it does by default, since a hunk
  discarded after its unstage meets a working file whose rows have moved
  with any unstaged change above it. git looks for a reversed patch from
  the start of its `-` side, the fragment's new position once reversed, so
  the discard patch starts both its sides at the hunk's row in the working
  file, `newLine`, where a hunk's patch starts its `-` side at the index's
  or `HEAD`'s row: a contract property with the hunk's lines in the working
  file twice holds only so. `core.autocrlf=false` stops a user's config
  from rewriting the working file's line ends on the way in. No contract
  property can show that pin under today's hostile config, a named gap.
  The whitespace pins are staging's.
- **Discarding files is `checkout-index --force`**, plumbing: it writes
  each path's index entry to the working tree and runs no `post-checkout`
  hook, which `git checkout -- <path>` and `git restore` both run
  (checkout.c's `checkout_paths`).
- **Discarding untracked files is `git clean --force --quiet`** with the
  paths. `--force` pins `clean.requireForce`; without `-x` an ignored file
  is never deleted, and a tracked path never is. With a path given, git
  deletes a file in an untracked directory without `-d` and leaves the
  directory, which the contract shows. A discard of no paths runs nothing:
  `git clean` with none would delete every untracked file.
- **The message reaches git on its standard input**, as git's message
  file: never an argument, so no length limit and no leading `-` read as
  an option, and no temporary file to write, clean up or race another
  commit for. git keeps a `#` line of a message from a file under its
  default cleanup, `whitespace`, so `--cleanup=strip` is passed: the
  message buffer's help block is `#` lines, which the buffer drops at
  accept already, and git drops any that reach it, whatever a user's
  `commit.cleanup` says. `-c core.commentChar=#`, on every commit, holds
  the comment lines to those that start with `#`, whatever a user's
  `core.commentChar` or `core.commentString`, so the buffer and git agree
  on which lines are comments.
- **No commit launches an editor.** A message given is fed; an extend,
  a fixup and a squash pass `--no-edit` (a squash opens an editor without
  it). An extend also pins `--cleanup=verbatim`: `--no-edit` reuses
  `HEAD`'s message, and a user's `commit.cleanup=strip` would still strip
  it, which the contract's extend shows. A reword is `--amend --only` with
  no path: git commits `HEAD`'s tree with the new message and leaves the
  index staged, which is what rewording is. An author passed with
  `--author=` is `Name <email>`, held so before anything runs, so git
  never reads it as a pattern to look an existing author up by.
- **A commit's full message** is `git cat-file commit`, plumbing, read
  after the headers' empty line: no `log.*` config or
  `i18n.logOutputEncoding` applies, so the message is byte-exact, where
  `log`'s `%B` would pass through the output encoding.
- **A commit's environment** is the others' less `GIT_LITERAL_PATHSPECS`:
  git hands its environment to hooks, and a hook running `git diff --
  '*.rs'` must see a pattern. A commit passes no pathspec, so nothing is
  lost. `GIT_OPTIONAL_LOCKS=0` reaches hooks too, which is harmless.
- **A commit's time limit** is 10 minutes, not 30 s, because a pre-commit
  hook may run linters or tests, and a commit killed while its hook runs
  could leave `index.lock` behind. git gets no terminal and gives hooks no
  input, so a hook or a `gpg` pinentry that needs a terminal fails, and
  its output is shown; one that waits for input is killed at the limit.
- **A refused commit** carries git's standard error and then its standard
  output, each trimmed: git says `nothing to commit` on its standard
  output, and sends a hook's standard output to its standard error.
- **The worktree list** is read with `-z` (git 2.36 and later), which never
  quotes a path. A bare main repository's record is dropped, the linked
  worktrees after the first record are sorted by path, `branch
  refs/heads/<b>` is the branch and `detached` detached, and `locked`,
  `prunable` and attributes a later git may add are ignored.
- **The branches** are read as full ref names with `refs/heads/` stripped,
  never `%(refname:short)`, which git shortens differently when a tag
  shares a branch's name; each takes its upstream from the configuration
  as the status's upstream does, so the two never disagree.
- **A branch write** pins what the user's config could change:
  `--no-guess` pins `checkout.guess`, so a checkout of a name only a remote
  has is refused, never made from it, and `--no-track` pins
  `branch.autoSetupMerge`, so a new branch never takes an upstream; a
  remote-tracking branch and an upstream are named by their full refs, so
  a local branch named like a remote-tracking one is never read in its
  place. A checkout, and a create that checks out, run as making a
  worktree runs, under the commit's environment and the worktree time
  limit: git runs the `post-checkout` hook, and a large tree takes time.
  A delete without force that git refuses with status 1 is `notMerged`
  when the branch exists, no worktree has it checked out, and no worktree
  has a rebase or a bisect in progress: git's branch.c counts a branch a
  worktree rebases or bisects as checked out there, though the worktree
  list shows that worktree detached, so each worktree's
  `rebase-merge/head-name`, `rebase-apply/head-name` and `BISECT_START`
  are looked for (their paths from `rev-parse --git-path`, their presence
  from a stamp), and any there, or a worktree that cannot be asked, leaves
  git's refusal. Once those hold, not fully merged is the only refusal of
  that status left; its wording, localized and changed between versions,
  is never read.
- **A change** resolves each name first, so the merge base and the diff are
  of one pair of commits even if a branch moves meanwhile. `diff-tree` is
  plumbing: no textconv, external diff or colour, and `--no-renames` also
  pins it against `diff.renames=copies`. `cat-file --batch`, without
  `--textconv` or `--filters`, prints raw blobs, each read by its size, so
  one holding a line feed or a NUL is whole; its output must name every id
  asked for, as a blob. `rev-parse` exiting 1 is `<name> is not a commit`,
  and `merge-base` exiting 1 with nothing printed is the no-merge-base
  refusal; the model gives the same. Every stream is held to 16 MiB, so
  the old and new contents together are; past it the request could not
  run, never a partial change.
- **A change against no base** hashes the empty tree with `git
  hash-object -t tree --stdin` fed nothing, so the id is the repository's
  own hash's, and diffs the revision against it: every file is added.
- **The history reads** resolve each name first, as a change does, so a
  name that is not a commit is refused with the same status and message.
  A log is `rev-list`, plumbing, so no `log.*` config
  (`log.showSignature`, `log.mailmap`, `log.decorate`) applies;
  `--no-commit-header` (git 2.33) leaves only the format, whose fields are
  separated by NULs, and `--encoding=UTF-8` pins `i18n.logOutputEncoding`.
  A blame first checks the path is there, as `fileAt` does, and clears a
  user's `blame.ignoreRevsFile` with an empty `--ignore-revs-file=`. A
  range-diff is git's three-argument form, `<base>..<old>` against
  `<base>..<new>`, on the resolved ids; `--no-color` and `--no-notes` pin
  its text, and `--creation-factor=60` pins git's default.
- **Making a worktree** first checks whether the branch is a local one:
  with a start, one that is refused before git runs, so a branch git
  makes later is known to be new; without one, one that is not is
  refused, since `git worktree add <path> <name>` would otherwise detach
  at a tag or commit of that name, or make a branch from a remote one.
  git makes a new branch before it checks the path, so when `worktree add
  -b` exits non-zero the implementation deletes the branch with `git
  branch -D`, and the reply is git's refusal. Rolling back rather than
  checking the path first is what makes this hold for every reason git
  refuses: a path compared as text misses a trailing `/`, a `..` or a
  link (`/var` against `/private/var` on macOS), and resolving paths
  would duplicate git's own rules for a non-empty directory. `-D`
  refuses a branch a worktree has checked out, so a worktree a failing
  `post-checkout` hook left made keeps its branch; a run that timed out
  or was cancelled deletes nothing.
- **Removing a worktree** pins `status.showUntrackedFiles=normal`: under a
  user's `no`, git does not see an untracked file and deletes it with the
  worktree. The hostile config of the contract sets `no`, and its
  property of a dirty worktree caught this.
- **Making and removing** run under the commit's environment and limit of
  their own, `worktreeTime` (10 minutes): checking out a large tree takes
  time, and git runs the `post-checkout` hook, which must see pathspecs as
  patterns. A hook that fails leaves the worktree made while git exits
  non-zero; the reply is git's refusal, and the list then shows it.
- **What to watch** reads its two lines, each resolved against the root
  when git prints it relative, so both are spelled as the root is and a
  watch's changes, spelled under its target, compare with them. Output
  that is not two lines is unreadable.
- **A fetch, a pull and a push never prompt.** Each is one plain run, fed
  nothing, so its standard input is closed, under the commit's environment
  (git hands it to a `pre-push` hook or a rebase's) with
  `GIT_TERMINAL_PROMPT=0`, so git never asks on a terminal; credential
  helpers, `GIT_ASKPASS` and agents still work, since nothing else is
  removed. Their limit is 10 minutes, for a large fetch or a `pre-push`
  hook. A named gap: ssh reads a passphrase or a host key's question from
  the terminal device, not from git; the child has its own process group
  and no input, so such a prompt is stopped or refused, and the run ends
  at the limit at the latest. A refusal carries git's standard error, then
  its standard output.
- **Pull and push name the remote and ref explicitly**, read first from
  `symbolic-ref` and `for-each-ref`'s `%(upstream:remotename)` and
  `%(upstream:remoteref)`, so `push.default`, `remote.pushDefault`,
  `branch.<b>.pushRemote` and git's own no-upstream pull (which fetches
  `origin` and then fails) cannot change what runs, and the refusals
  (detached, unborn, no upstream) are the model's exactly, for two cheap
  local reads. A pull is `--no-rebase --ff-only` without the switch:
  `--no-rebase` pins a user's `pull.rebase` and `--ff-only` refuses a
  merge, which this interface never makes; `--rebase` is passed straight
  to git. A push's refspec is `refs/heads/<b>:<ref>`, so the branch pushed
  is the checked-out one whatever the config says.
- **The remotes** are `git remote`'s names and `for-each-ref`'s
  remote-tracking refs, each ref given to the longest remote name it
  starts with; `refs/remotes/<r>/HEAD`, which a fetch makes (git 2.48 and
  later), is left out.
- **A log range** resolves both names, then walks the tip's first parents
  with the base's ancestors left out (`<tip> ^<base>`); git orders a
  merge's other parents by date or topology, which the model cannot
  mirror, so the range is first-parent, as a log is.

### Reading the status

The parser is pure and is tested on output git printed, checked in as
fixtures with the commands that made each repository. The output is
records ended by NUL; each must be UTF-8.

| Record | Read as |
|---|---|
| `# branch.head <name>`, `# branch.head (detached)` | The head |
| `# branch.upstream <name>` | The upstream, by the name git gives it: `origin/main`, or a local branch's name. Its remote and branch are not printed: the git implementation reads them from the branch's configuration (`branch.<b>.remote`, `.` for a local branch, and the first `branch.<b>.merge`, less `refs/heads/`), which also holds for an unborn branch, where `for-each-ref` prints nothing; an upstream whose keys are not both set is unparsable |
| `# branch.ab +<ahead> -<behind>` | How `HEAD` stands against the upstream; git prints it only when the upstream's commit is there and `HEAD` is born, so an upstream not fetched has no counts. `status.aheadBehind=false` does not change porcelain v2, so no flag pins it. Other headers are ignored |
| `1 XY sub mH mI mW hH hI path` | A change: `X` staged, `Y` unstaged; `.` none, `M` and `T` modified, `A` added, `D` deleted |
| `2 XY … Xscore path`, then the origin as the next record | A staged rename (`R` staged); or, as `.R`, a rename in the working tree, read as the origin's unstaged deletion, joined with its own record's staged change, and the path's unstaged addition. A copy (`C`) is refused: the command line pins copies off |
| `u XY … path` | A conflict: `UU`, `AA`, `DD`, `AU`, `UA`, `DU`, `UD` |
| `? path` | Untracked |

The path is the rest of the record after its fields, so spaces survive.
An unknown kind or `XY`, a short record, a rename with no origin, a
`branch.ab` that is not two counts and output with no `branch.head` are
refused, with the record quoted. Git lists
conflicts and untracked files after the other changes; the reader sorts
the files as a status holds them.

### Reading the history

The readers of a log, a blame, a range-diff and a commit object are pure too, and tested on
fixtures git printed (`VersionControlTest.versionControlHistoryParserChecks`), text
decoded by the store's escape rule.

- **A log**: one record a line, five fields separated by NULs: the id, the
  parents separated by spaces (none for a root), the author's name, the
  author time and the subject. A record of another number of fields, a
  time that is not all digits and an empty id are refused.
- **A blame** (`--porcelain`): for each line a header `<id> <orig> <final>
  [<count>]`, then, the first time a commit is named, its headers, of which
  `author`, `author-time` and `summary` are read and the rest (the
  committer's, `previous`, `boundary`, `filename`) ignored, then a tab and
  the line. Lines are placed by their final number, which must be each of
  1 to n once, and the commits listed in the order of their first line. A
  commit whose line comes before its headers is refused. The fixture's
  author is not its committer, so a reader that took the committer would
  fail.
- **A range-diff**: a pair header is a line with fewer than four leading
  spaces, `<n|->: <id|-…> <=|!|<|>> <n|->: <id|-…> <subject>`, its numbers
  padded to the widest; a line with four leading spaces or more, and an
  empty line, are the diff of a pair's diffs. Any other line is refused. The
  reply's text is the whole output.
- **A commit object** (`cat-file commit`): its headers, an empty line, and
  the message, which is everything after that line, every line feed kept;
  an object with no empty line is refused. The fixture is a merge, two
  `parent` lines among its headers, whose message has a body.

## The status buffer

`vc-status` opens magit's status buffer for the focused buffer's
workspace: a read-only buffer of generated text, `*vc-status: <label>*`,
in the major mode `vc-status`.

- **Its repository** is the root of the workspace of the buffer it is
  opened from, as [projects.md](projects.md) finds and stores it once,
  never sniffed again. It defines no finder. A buffer with no workspace
  opens no status buffer and says so; a workspace whose location cannot run
  commands is refused.
- **Its text is a tree**, drawn by a pure model
  (`VersionControl/StatusTree.lean`) that the commands forward to: the head
  line, `<label>: on <branch>` or `<label>: detached`, with an upstream a
  second head line, `Upstream: <name>, ahead <a>, behind <b>` (or `not
  found` when its branch is not fetched), and `no changes` when nothing
  differs, then the sections `Untracked files`, `Unstaged changes`,
  `Staged changes` and `Unmerged`, each a heading `<heading> (<count>)`,
  an empty one not drawn. A section's children are files, an open file's
  are its hunks, and an open hunk's are its lines. The model also says
  which node each row is, which is how every command finds the node under
  the cursor.
- **Stashes** follows the file sections when there is a stash: a heading
  `Stashes (<n>)` and a row `  stash@{<i>} <message>` for each stash,
  newest first, as magit draws them before its commit sections; with none
  nothing is drawn. The recent read asks for them (`stashes`) after the
  branches, and a refusal is said and draws none. The heading and the rows
  are stops, a stash's parent is the heading, neither folds or has a place,
  and a gone file section's place never resolves onto the heading. A stash
  row opens the stash's commit in a review buffer, its change against its
  first parent, the commit it was made on: the index's and the working
  tree's changes as one tree; its untracked files, which are a third
  parent's, are not shown. A stage, an unstage or a discard on a stash row
  has no file. The stash transient's apply, pop and drop act on the stash
  of the cursor's row ("Stashes", below).
- **Unpulled and Unpushed** follow the Stashes section when the branch has
  an upstream: `Unpulled from <name> (<n>)`, the upstream's commits `HEAD`
  lacks, and `Unpushed to <name> (<n>)`, `HEAD`'s commits the upstream
  lacks, each a row `  <id8> <subject>` a commit, newest first, at most
  100, first parents, as `logRange` gives them, and an empty one not
  drawn. The head line's counts are git's, of all commits, so after a
  merge of a side branch the rows can be fewer than the count. The recent
  read below asks for both ranges with the log, and the branches, which
  hold the local branches with their upstreams and the remotes, which the
  fetch, push and branch transients' prompts offer; the status read itself asks
  for the upstream (`# branch.upstream`, `# branch.ab`). A separate push
  remote, magit's push target, is left out of this roadmap. Like Recent
  commits, their headings and rows are stops, a commit's parent is its
  heading, nothing there folds or has a place, and a commit row opens that
  commit's review.
- **Recent commits** comes last: a heading `Recent commits` and a row
  `  <id8> <subject>` for each of the last 10 commits of `HEAD`, newest
  first, as magit's. They are read by a job of their own,
  `vc-status-recent`, keyed by the workspace, which each read starts once
  it has written the status, through the existing `log` request; the rows
  the last read drew stay while it runs. On an unborn branch `log` refuses
  `HEAD` as not a commit: the section is absent, nothing is said, and the
  record says `unborn`, which the commit transient reads. Any other refusal
  is said. The heading and the rows are stops of the motions, a commit's
  parent is the heading, neither folds or has a place, and a gone file
  section's place never resolves onto the heading. A fixup's target can be
  picked there, and a commit made shows there at once.
- **Membership** keeps the status's order in each section. An untracked
  file is in Untracked and a conflict in Unmerged. A change is in Staged
  when it has a staged change and in Unstaged when it has an unstaged one,
  so a file can be in both, as in magit; a rename is in Staged, and in
  Unstaged too when it has changed since.
- **The rows**: a file is `  <path>` untracked, `  <change>: <path>`
  unstaged and staged (`modified`, `added`, `deleted`), `  renamed: <path>
  (from <origin>)` for a staged rename, and `  <conflict>: <path>`
  unmerged (`both modified`, …). A hunk is its header, `@@ -<os>,<oc>
  +<ns>,<nc> @@`, numbered as git numbers that hunk's own lines: the index
  side from the hunk's first context line, the other side from that row
  moved by the net lines of the earlier hunks wholly before the hunk's
  context (`hunkStarts`). Git merges hunks whose contexts overlap; the
  status buffer keeps one per change, so an earlier change shown as
  context moves nothing. A line is ` `, `-` or `+` and its text.
- **The folds**: a section is open, a file closed and a hunk open unless
  the workspace's store says otherwise. The store keeps only the overrides,
  by node identity: the section, the path, and for a hunk its anchor, the
  row of its change (not of its first context line) on the side staging
  another hunk does not move (the working file's for Unstaged and
  Untracked, `HEAD`'s for Staged). Hunks are apart by at least one common
  line, so a file's anchors differ even near its top, where the context is
  cut short. A hunk's context comes from the index, so its row on the
  other side is worked out from the index's and the hunks before it
  (`hunkAnchors`). A refresh prunes them to the nodes still present, so a
  refresh after a stage keeps what was open and closed.
- **Collapsing re-renders.** There is no fold layer in the display
  pipeline ([text-and-display.md](text-and-display.md), "Display
  layers"), and the buffer is generated, so expanding or collapsing a node
  writes the folds and draws the text again from the model, each view
  keeping its cursor's row.
- **Diffs are read lazily**, as two jobs, from the inputs staging a hunk
  uses ("Staging a hunk"), so the hunks shown are the hunks a stage
  applies. An Unstaged hunk is located twice over the same snapshots: to
  stage, its context the index's, which is shown and staged, and to
  discard, its context the working file's (`StatusTree.ReadHunk`), which a
  discard reverses; their removed and added lines are the same. Two
  changes one to three lines apart have context that overlaps the other
  change in the other text, so one hunk could not serve both. `vc-status-fetch`, keyed by the file, reads the two sides:
  nothing and the working file for Untracked (one hunk adding it all), the
  index (`fileAt ""`) and the working file for Unstaged, `HEAD` (of a
  rename's origin) and the index for Staged. `vc-status-diff`, unkeyed
  since its command releases snapshots, asks the library for the hunks,
  and its command locates each with its context (`LineHunk.locate`, as
  `vc-stage-hunk` does) and stores them. Each read of the status is a
  generation: it drops the hunks read before, which a stage would have
  made stale, and reads again those of each open file; a write that did
  something starts one too, before its read. A fetch or a diff of an older
  generation is dropped, its snapshots released. A side that
  cannot be read or loaded (a binary file) is said, and the file closed.
- **An unmerged file does not expand**: `toggle` on it leaves it closed
  and says `vc-status-toggle: <path> is unmerged; resolve its conflicts in
  the file`. A conflict UI is not this buffer's.
- **The faces** are spans of the buffer: `vc-status.section` on headings,
  `diff.hunk-header` on hunk headers, and `diff.removed` and `diff.added`
  on removed and added lines, each over its whole row; and spans inside a
  row, as magit colours them: `vc-status.branch` on the head row's branch
  and on a local upstream's name, `vc-status.remote` on a remote upstream's
  name, `vc-status.hash` on a commit row's short id and a stash row's
  `stash@{n}`, `vc-status.change` on a file row's change kind and
  `vc-status.file` on its path and a rename's origin. A row is built from
  pieces, each with a face or none, so no span covers another. Each face is
  in the face vocabulary ([text-and-display.md](text-and-display.md)), with
  a value in every shipped theme.
- **The motions** stop at every visible heading, file and hunk row: next
  goes to the first below, previous to the nearest above, and parent from
  a line to its hunk, from a hunk to its file and from a file to its
  section's heading.
- **A read** is a job keyed by the workspace, so a second replaces the
  first. What it comes to replaces the buffer's text, or makes the buffer
  and shows it where the display rules say for the opener `vc-status`. A
  failure is said in the echo area, and a buffer already shown keeps its
  text. A redraw (a read, or a fold toggle) marks the drawn text as the
  buffer's saved state (`UndoTree.markSaved`): it is not an edit the user
  made, so the buffer stays unmodified and its mode line shows no modified
  mark (`VersionControlTest.statusBufferChecks`). Other generated buffers
  rewritten in place still show the mark, tracked by the task
  `generated-buffer-shows-modified-mark`.
- **Stage, unstage and discard act at every level**, as a pure module says
  (`VersionControl/StatusAction.lean`). A heading acts on every file of its
  section: stage on Untracked, Unstaged or Unmerged stages them, unstage on
  Staged unstages them, and each refuses the headings it has nothing for.
  A file stages and unstages as a whole. A hunk stages or unstages through
  the hunk requests, and a line with nothing selected acts on its hunk. A
  hunk of an untracked file, or of a file whose change in that section is
  an addition or a deletion, is the whole file, and acts so, so staging a
  hunk never leaves an empty file where an addition or a deletion was
  meant; staging a staged hunk, or unstaging one that is not staged, is
  refused first. A selection inside one hunk, the header or its lines with
  one line at least, is a partial hunk; a selection of one row that is no
  line is the cursor on it, and any other is refused with a sentence (not
  inside one hunk, no change, splitting the end of the file, or a file
  that is untracked, added or deleted whole). A selection is the primary
  range's anchor and head rows, while the input scheme says it is
  selecting or when they differ.
- **Discard always asks first.** It cannot be undone, so it opens the
  prompt with a question (`Discard the hunk of <path>? (y or n) `, `Discard
  the selected lines of <path>? …`, `Discard the changes to <path>? …`,
  `Delete untracked <path>? …`, and on a heading of more files `Discard the
  <n> files of <heading>? …` or `Delete the <n> untracked files? …`), whose
  continuation `vc-status-discard-confirm` carries the write, so what is
  discarded is fixed when the question is asked. `y` or `yes` starts it;
  anything else says `vc-status-discard: nothing discarded`. An Unstaged
  hunk is discarded by its discard hunk, a selection of it by the partial
  hunk of that; Unstaged files are restored from the index, a file only
  intended to be added refused; untracked files are deleted. Discarding
  Staged work unstages it and then discards it: a staged hunk or
  selection is unstaged and its reverse applied to the working file; the
  Staged heading or file is unstaged, then each modification, deletion
  gone from disk and rename's origin restored, and each addition and
  rename's new path deleted, a deletion still on disk left unstaged alone;
  a file that also has an unstaged change refuses it, since discard never
  touches a change it was not asked to. An Unmerged heading or file is
  refused.
- **A write runs every request in order** in one job and stops at the
  first refusal, which is said. When one or more was done, the status is
  read again: a staged discard refused after its unstage succeeded shows
  the change unstaged, and nothing is lost.
- **The cursor follows the node.** The write records the asking view and
  the node's place, its key and its ancestors' with their indices among
  their parents' drawn children (a line stands for its hunk). Each redraw
  after the read, and after each diff read again, puts that view's cursor
  on the node while it is drawn; else on the sibling now at its index in
  the same parent, else the sibling before it, else the parent; never on
  the head row while a section is left. The follow is cleared once every
  open file's hunks are read, and by a toggle, a motion, a failed read or a
  refused diff, so a late diff never moves a cursor the user moved. A diff
  of the read before the write, still in flight, is of an older
  generation, so it cannot clear the follow before the read after the
  write lands. So
  after a hunk is staged the cursor sits on its file while the diff is
  read again, then on the hunk that took its place.
- **The workspace's store** keeps the buffer's number, found by it and
  never by its name, the head and files last shown, the folds, the hunks
  read, each to show and to discard, the follow, the generation, the recent
  commits and whether `HEAD` was found unborn, the upstream, the unpulled
  and unpushed commits, the remotes and the local branches with their
  upstreams, both from the recent read's one `branches`, and the stashes;
  its version is 7.

| Command | Role or suffix | What it does |
|---|---|---|
| `vc-status-visit` | `activate` | On a commit row of Unpulled, Unpushed or Recent commits, opens that commit's change in a review buffer, as the log's visit does, and on a stash row the stash's change against the commit it was made on; elsewhere opens the cursor's node's file under the root; a file gone from the working tree, or a row with no file, is said. A staged deletion the status also lists as untracked is still on disk, and opens; a conflict always opens, since the status cannot say its file is gone |
| `vc-status-toggle` | `toggle` | Expands or collapses the section, file or hunk on the cursor's row; on a line, collapses its hunk and moves to its header. An unmerged file is refused |
| `vc-status-refresh` | `refresh` | Reads the status again, without showing the buffer again |
| `vc-status-stage` | localleader `s` | Stages the cursor's heading's files, its file, its hunk or the selected lines of one hunk, or says why it stages nothing |
| `vc-status-unstage` | localleader `u` | Unstages the Staged heading's files, the cursor's file (a staged rename by both its paths), its staged hunk or the selected lines of one, or says why it unstages nothing |
| `vc-status-discard` | localleader `x` | Asks, then discards the cursor's heading's files, its file, its hunk or the selected lines of one hunk, from the working tree and, when staged, the index; or says why it discards nothing. magit's key is `k`, a motion under the Vim scheme |
| `vc-status-discard-confirm` | none | The discard question's continuation: a yes runs the discard, anything else discards nothing |
| `vc-status-next` | localleader `n` | Moves to the next visible heading, file or hunk row |
| `vc-status-previous` | localleader `p` | Moves to the previous visible heading, file or hunk row |
| `vc-status-parent` | localleader `^` | Moves from a line to its hunk, a hunk to its file, a file to its heading |
| `vc-commit-transient` | localleader `c` | Opens the commit transient ("The commit transient and the message buffer", below) |
| `vc-fetch-transient` | localleader `f` | Opens the fetch transient ("Fetch, pull and push", below) |
| `vc-pull-transient` | localleader `F` | Opens the pull transient ("Fetch, pull and push") |
| `vc-push-transient` | localleader `P` | Opens the push transient ("Fetch, pull and push") |
| `vc-branch-transient` | localleader `b` | Opens the branch transient ("Branches", below) |
| `vc-stash-transient` | localleader `z` | Opens the stash transient ("Stashes", below) |
| `vc-worktrees` | localleader `w` | Opens the worktree list of the workspace's repository ("The worktree list") |
| `vc-dispatch` | localleader `?` | Opens the `vc-dispatch` transient ("The dispatch transient", below) |

The suffixes are under the localleader, `SPC m` under the Vim scheme while
config sets no leader ([keymaps-and-modes.md](keymaps-and-modes.md),
"Roles"), so `SPC m s` stages, and so does a bare `s` under the Vim scheme.

**Bare keys under the Vim scheme.** The mode tunes evil-collection-magit's
status-buffer keys for the Vim scheme, by its name (`Mode.tuned`,
`EvilApi.schemeName`; `VersionControl.vimKeys`;
[keymaps-and-modes.md](keymaps-and-modes.md), "Hand-tuned keys"). The rule:
each suffix gets its evil-collection key where evil-collection gives one,
and nothing new is added. The reference is evil-collection's
`modes/magit/evil-collection-magit.el` and its README's table, where a
blank column means magit's key is carried over.

| Key | Command | evil-collection basis |
|---|---|---|
| `s` | `vc-status-stage` | magit's `s`, carried over |
| `u` | `vc-status-unstage` | magit's `u`, carried over; shadows Vim's undo here |
| `x` | `vc-status-discard` | `x` for magit's `k` (`magit-delete-thing`) |
| `c` | `vc-commit-transient` | magit's `c`, carried over |
| `f` | `vc-fetch-transient` | magit's `f`, carried over |
| `F` | `vc-pull-transient` | magit's `F`, carried over |
| `P` | `vc-push-transient` | magit's `P`, which evil-collection keeps beside `p` |
| `b` | `vc-branch-transient` | magit's `b`, carried over |
| `Z` | `vc-stash-transient` | `Z`, with `use-z-for-folds` on |
| `%` | `vc-worktrees` | `%`, the worktree key with `use-z-for-folds` on |
| `?` | `vc-dispatch` | magit's `?`, carried over |
| `C-j` | `vc-status-next` | `C-j` for magit's `n` |
| `C-k` | `vc-status-previous` | `C-k` for magit's `p` |
| `g h` | `vc-status-parent` | `g h` for magit's `^` |

- **`S` and `U` are unbound**: magit's stage-modified and unstage-all have
  no command here, and `s` or `u` on a heading already acts on its files.
- **Push is `P` alone.** A second key on one transient would also take
  `p`, which stays Vim's.
- **Stash is `Z` and the worktrees `%`**, the `use-z-for-folds` variant,
  because `z` is a live prefix here (`z t`, `z z`, `z b`) that a bare `z`
  would make unreachable. A bare `w` would cost the word motion.
- **`n`, `p`, `^`, `j`, `k`, `g g` and `l` stay Vim's**, as in
  evil-collection, where `n` is search-next and `j`, `k` and `g g` Vim's
  motions; the motions take evil-collection's `C-j`, `C-k` and `g h`, and
  `SPC m n`, `p` and `^` stay. `vc-log` gets no bare `l`: it has no suffix.
  `v` and `V` select, and a bare `s`, `u` or `x` then acts on the
  selection as `SPC m s` does.
- **The other vc buffers have no bare keys yet.** `vc-log`, `vc-blame` and
  `vc-worktrees` fill only roles and have no suffixes to make bare, the
  message buffer is text being typed, and `vc-review`'s `k` and `r` have
  no evil-collection table. Each can add a `Mode.Tuning` the same way.
- **Under a scheme of another name none of them is bound**, so they do not
  leak into an Emacs-style scheme, which could be given magit's own table.

Pinned by `VersionControlTest.statusVimKeyChecks`, on the status buffer's
driver under the test scheme given the Vim scheme's name: `s` on an
unstaged file's row stages it and `u` on a staged file's row unstages it,
each of the fourteen keys yields its command with nothing pending, none of
them runs its command under the test scheme by its own name, and the
localleader's `s` and the role keys `TAB`, `RET` and `g r` still run
theirs. Beside the tuning, with a stand-in for the Vim scheme's own keys
behind the mode's keymaps, `j` and `k` still move a row, `g g` still goes
to the first row past the tuned `g h` and the role's `g r`, a bare `n`,
`p`, `^`, `v` or `V` still reaches the scheme's own key, `SPC m n`, `p`
and `^` (the localleader's) still move between sections, and a selection
of a hunk's lines staged by the bare `s` feeds the same partial hunk as
`SPC m s`, a selection over several file rows being refused by both
alike. The check that the
mode fills its roles and suffixes pins the table itself and that no tuned
key collides with `j`, `k`, `g g`, `g r`, `TAB`, `RET`, `n`, `p`, `^`,
`v`, `V` or the leader. How the real Vim scheme treats any mode's tuned
key (`g g`, `z t`, `j` and `k` kept beside one, visual-line selection) is
evil's checks' (`EvilTest.vimStateChecks`, `vimDefaultChecks`).

A stage, an unstage or a discard is a job of its own, unkeyed, which then
starts the keyed read, so the buffer shows the new state. The ex name
`vc-status` runs the command, and each scheme's role table puts the mode's
keys on its roles: the Vim scheme's `RET`, `TAB` and `g r`.

### The dispatch transient: `vc-dispatch`

magit's `magit-dispatch`, built in the magit porcelain's phase 3 as the
first user of transients ([keymaps-and-modes.md](keymaps-and-modes.md),
"Transients (built)"): `VersionControl.dispatch`
(`packages/version-control/VersionControl/Dispatch.lean`), a transient
named `vc-dispatch` with no infixes that lists the commands the status
buffer already has, defined by the package with `TransientApi.define`
right after `vc-status-parent`, so its command follows that one in the
`commands:` lines. The mode puts it on its localleader suffix `?`, `SPC m ?`
under the Vim scheme, and on a bare `?` there too (magit's `h` is a motion here). It adds no git
operation: each suffix runs its command in the status buffer's window with
no arguments, so it does what the command does run directly. The phase
that added fetching, pulling and pushing gave it the group Remote, whose
three suffixes open the fetch, pull and push transients, as the status
buffer's `f`, `F` and `P` do. The polish roadmap's phase 8 gave it the
group Branch, whose `b` and `z` open the branch and stash transients as the
status buffer's `b` and `z` do, so it reaches every transient the porcelain
has, as magit's does. Its keys are magit's where they are free, otherwise
the status buffer's suffix: magit-dispatch's stash is `z` (its `Z` is the
worktrees), which is also the status buffer's.

| Group | Key | Command |
|---|---|---|
| Status | `s` | `vc-status-stage` |
| Status | `u` | `vc-status-unstage` |
| Status | `x` | `vc-status-discard` |
| Status | `g` | `vc-status-refresh` |
| Open | `c` | `vc-commit` |
| Open | `l` | `vc-log` |
| Open | `w` | `vc-worktrees` |
| Remote | `f` | `vc-fetch-transient` |
| Remote | `F` | `vc-pull-transient` |
| Remote | `P` | `vc-push-transient` |
| Branch | `b` | `vc-branch-transient` |
| Branch | `z` | `vc-stash-transient` |

Pinned by `VersionControlTest.dispatchChecks`: the transient at the point
with exactly those suffixes, registered after `vc-status-parent` and on
the mode's `?`, and, on the status buffer's driver with `transient-api`'s
fake, each suffix pressed doing what its command does run directly (the
same git commands, buffers, focus, prompt, echo and transient open: none
for the seven commands, the fetch, pull, push, branch or stash transient
for `f`, `F`, `P`, `b` and `z`), stage running `git add` of the file at point alone. The headless fixture
`packages/version-control/tests/headless/vc-dispatch`, with the package's
fixture support (`VersionControlTest.FixtureSupport`, pinned by
`fixtureSupportChecks`), opens it from the status buffer of a repository
with no commit yet, with `SPC m ?` run from the binding search as its keys
would run, and `s` stages `a.txt`, the file at point: the float closes, the
status buffer is focused, and the status read after the stage shows
`a.txt` staged alone. Each read is followed by the recent read, which finds
`HEAD` unborn (the fixture support's git exits 1 on its resolve) and no
remote (its git prints none), so no Recent commits section is drawn and
nothing is said. The frame is resized to 640 by 480 first, so the scenes
show the float docked across the bottom of the frame, its four groups,
Status, Open, Remote and Branch, side by side. The float lists the twelve
commands, Branch's two last. Its git is scripted from version control's own
command lines and the repository model, the status read after the stage
answered only once `git add` of `a.txt` has run (`Process.Script.after`),
so the scene shows that the write happened, as real git's did when the
CLI made its expected file.

## A file at a revision: `vc-show`

`vc-show` opens what a file held at a revision as a read-only buffer with
no file, magit's `magit-find-file`. It takes text: a revision and, after
one space, a path relative to the focused buffer's workspace root, spaces
kept; a revision alone is the focused buffer's file; no text is that file
at `HEAD`. A revision that starts with `-`, which git would read as an
option, a buffer with no workspace, a location that cannot run commands
and no file to name are refused before any job runs. Its job, keyed by the
root, the revision and the path, reads the file through `fileAt`; what it
comes to makes the buffer `<path>@<revision>`, or the first free name of
that, read-only, in the workspace, shown where the display rules say for
the opener `vc-show`, in the language its path's name gives; "not there"
says `vc-show: <path> is not in <revision>`. The ex name `vc-show` takes
text.

## Gutter marks

A buffer of a tracked file shows, in a column before its text, its lines
added, removed and changed against the file at `HEAD`, as a gutter in an
editor with git integration does.

- **Which buffers.** A file buffer whose workspace is a local root that
  can run commands and is a repository (it has a `Workspace.branch`, a
  detached `HEAD` included), with the file under the root, where
  the host registered the gutter's jobs (the `version-control-gutter` package); the
  gate auto-reload uses. The column appears once `HEAD`'s content has
  arrived. A file `HEAD` lacks (untracked, new, an unborn branch) has no
  gutter and no column, and neither does one whose read failed: a gutter
  failure is not said, since nothing was asked. Excerpt buffers and
  buffers with no file have none.
- **The old text** is the file at `HEAD`, fetched once a buffer
  (`vc-gutter-head`) into a text of its own, of which one snapshot is held
  and the text released. Holding a snapshot rather than a string means the
  diff service reads it as it reads any snapshot, with no copy.
- **The watch.** One job a repository (`vc-gutter-refs`) asks `watched`,
  watches that directory recursively, coalesced over 100 ms and 256 paths,
  and for each delivery with a change that matters posts
  `vc-gutter-moved <root>` and waits again; it never finishes, so a commit
  made while it posts is seen at its next wait, with no window to re-arm
  in. A repository's last tracked buffer gone, its job is cancelled; a
  refused watch is not tried again while it has one. One recursive watch
  sees the churn of `objects/` too, filtered out by `Watched.matters`, and
  past 256 paths a delivery is one missed change, which counts: a large
  fetch or a gc costs at most one spurious fetch of `HEAD`.
- **Moved** makes each tracked buffer of the root stale, and the next
  publish fetches its file at `HEAD` again under a new epoch, so a reply of
  an older fetch is ignored. A move that comes while a fetch is in flight
  waits for that fetch's content, then fetches once more: one fetch a
  buffer at a time.
- **The diff** (`vc-gutter-diff`) is the hunks of the held snapshot against
  a snapshot of the buffer, worked off the editor thread by the diff
  service ([rust-library.md](rust-library.md), "Diff, as built"). One is
  in flight a buffer, with no debounce timer: the reconciler starts one
  when `HEAD`'s content is held, no fetch and no diff is in flight and the
  buffer's text is at a revision not diffed against it; an edit made
  meanwhile is diffed when it lands. That bounds the work and leaves no
  cancelled snapshot to clean up. With no diff started during a fetch, a
  diff's epoch names the head it reads, so a diff of an older epoch, which
  sets no mark and records no revision, is the only one that can find its
  head released by a newer fetch: snapshot ids are never used again, so it
  reads the text it was given or is refused, and either way is ignored.
- **Carrying.** Between an edit and the diff that follows it the marks are
  carried through the text's log from the revision they were made at to
  the one a view shows ([text-and-display.md](text-and-display.md),
  "Decorations, as built"), so they follow every edit at once and the
  diff replaces them within milliseconds. Markers per hunk were rejected:
  many markers a buffer, moved on every edit, for a result replaced that
  soon.
- **The marks.** Lines added are `+` in `diff.added` over them, lines
  changed `~` in `diff.changed`, and lines removed an empty `-` in
  `diff.removed` at the start of the line after them; glyphs that read on
  a grid of cells.
- **The gutter is a layer.** The marks are the buffer's layer of owner
  `version-control` (`Gutter.versionControlOwner`), at priority 0
  (`Gutter.versionControlPriority`, `lean/Editor/Gutter/Track.lean`), set
  whole with `setLayer` ([text-and-display.md](text-and-display.md),
  "Decorations", as built: layers). Other owners share the column, one
  mark a row by priority: a language server's diagnostic mark, the package
  `lsp`'s at priority 10, wins its row, and a `~` over rows 1 to 4 with a
  diagnostic on row 2 is drawn on rows 1 and 3 to 4
  ([language-servers.md](language-servers.md), "Diagnostics shown, as
  built"). The review buffer's `+` and `-` marks are its layer of the same
  owner.
- **The reconciler** (the core's `Gutter.reconcile`,
  `lean/Editor/Gutter/Track.lean`, which names the three jobs version
  control registers) runs after each publish, beside auto-reload's, and
  is pure but for the text port, where it takes the diffs' snapshots: it
  keeps the tracked buffers and the watched repositories in step with what
  is wanted, starts the fetches, the diffs and the watches, and for a
  buffer no longer wanted (closed, its path changed) cancels its jobs,
  releases its snapshots and takes its gutter away. It runs the git
  program of the workspace settings the loop is told of
  (`Loop.Registered.workspaceSettings`), the one `vc-status`, `vc-show`
  and the workspace finder ask for, so one repository is never read by
  two gits.

Pinned by `VersionControlTest.gutterChecks` on the models (`Repository.commit` and
the driver's touch of the parked watch for a commit made outside the
editor). The check of it through a host over real git and the library's
watch service went in host-tests-on-fakes phase 4: it pinned that
criterion again, and what git does of each request is the version-control contract's over real git (`VersionControlTest.Linked.versionControlContractChecks`).

## Staging a hunk: `vc-stage-hunk` and `vc-unstage-hunk`

Stage, or unstage, the hunk on the cursor's line of a file buffer of a
tracked file (the gutter's gate), magit's `s` and `u` on a hunk. The ex
names run them, and no key binds them: binding one is config's.

- **A stageable hunk** is a hunk of the saved file against the index (its
  content read through `fileAt` of the empty revision, by plumbing, so no
  `textconv`), diffed by the library: not one of the gutter's, which are
  of the buffer against `HEAD`. So staging one hunk is right when other
  hunks of the file are staged already. Staging from a buffer with unsaved
  changes saves it first: the fetch is the save's follow-up job
  (`Files.save`'s `after`), started once the file is written, and a
  refused save starts nothing. A buffer edited after its save, before its
  hunks are taken, stages nothing and says so.
- **A buffer with no unsaved changes is the saved file only while its
  file has not changed on disk.** When a check has found the file changed
  (`Buffer.File.changed`) and auto-reload has not reloaded it, the
  buffer's text is not what the working tree holds, and a hunk taken from
  it would put into the index lines no file has. Staging is then refused,
  `<path> changed on disk; reload it (:e) and try again` (`<path> is gone
  from disk; nothing staged` for a file that is gone), when the command
  runs and again when the index has been fetched, before anything is
  snapshotted. A buffer with unsaved changes over a changed file is
  refused by its save instead. Unstaging is not refused: its hunk is of
  the index against `HEAD`, and the buffer only places the cursor.
- **An unstageable hunk** is a hunk of the index against `HEAD`. The
  cursor's line of the buffer is carried to a line of the index across
  the hunks of the index against the buffer, and the hunk picked there.
  Unstaging saves nothing: the file's content plays no part in it.
- **The hunk on a line** is one whose lines overlap it, or else a removal
  just before it, where the gutter draws its `-`, or a removal at the
  end on the last line. Its context is 3 lines, git's default, from the
  index, clamped at its ends. Over the diff line limit the middle of a
  file is one hunk, so the hunk on a line may be all of it.
- **The pipeline** is a command and three jobs, each job's command the
  next step: `vc-hunk-fetch` reads the index's content (and `HEAD`'s, to
  unstage); its command makes each a text, snapshots it and releases the
  text, snapshots the buffer, and starts `vc-hunk-diff`, which asks for
  the hunks; its command picks the hunk, reads only its lines and their
  context from the snapshots, releases every snapshot on every path, and
  starts `vc-hunk-apply`, which applies it. What that comes to is said,
  `staged a hunk of <path>` or the refusal, and the workspace's kept
  status buffer, if it has one, is read again. The gutter is against
  `HEAD`, which staging does not move.
- **None of the jobs is keyed.** A keyed restart would cancel a job whose
  command releases snapshots, and cancelling an apply could kill git
  holding the index's lock. A second press while the first runs is safe:
  its patch's context no longer matches, git refuses it, and that is said.
- **The status buffer shows a file's hunks from the same inputs**: the
  saved file against the index, and the index against `HEAD`, each
  located by the same `LineHunk.locate`, so the hunks it shows are the
  hunks a stage here applies ("The status buffer"). The status buffer
  stages, unstages and discards them, and selections of their lines,
  through the same requests.
- **Untracked, conflicted and deleted files** have no hunk to stage: each
  is said, and the whole-file commands stage them.

Pinned by `VersionControlTest.hunkChecks` (the pure core and the exact patch text)
and `VersionControlTest.stageHunkChecks` on the models; what git does of each request is the version-control contract's over real git (`VersionControlTest.Linked.versionControlContractChecks`), its
refusal of a hunk whose lines are not in the index among it.

## The commit transient and the message buffer: `vc-commit-transient`, `vc-commit`

magit's commit transient. The status buffer's localleader `c` opens
`vc-commit-transient` (`VersionControl/CommitTransient.lean`), a transient
of `transient-api`, the second after `vc-dispatch`: its switches and its
option are the commit request's data, which every suffix reads from its
call's arguments, and its suffixes make each kind of commit.

| Group | Key | Infix or command | What it does |
|---|---|---|---|
| Arguments | `- a` | `--all` | Stages every tracked path as the working tree has it first (a reword ignores it) |
| Arguments | `- e` | `--allow-empty` | Lifts the refusal of a tree equal to its base's |
| Arguments | `- n` | `--no-verify` | Skips the pre-commit hook |
| Arguments | `- s` | `--signoff` | Appends `Signed-off-by:` with the committer |
| Arguments | `- A` | `--author=` | The author, `Name <email>`, asked for in the prompt |
| Create | `c` | `vc-commit` | Opens the message buffer; its accept makes a new commit of the index |
| Edit HEAD | `e` | `vc-commit-extend` | Amends `HEAD` with the index at once, its message kept, no buffer |
| Edit HEAD | `w` | `vc-commit-reword` | Opens the message buffer filled with `HEAD`'s message; its accept rewords `HEAD`, its tree kept and the index left |
| Edit HEAD | `a` | `vc-commit-amend` | Opens the message buffer filled with `HEAD`'s message; its accept amends `HEAD` with the index |
| Edit | `f` | `vc-commit-fixup` | Commits the index at once as `fixup! ` and the target's subject |
| Edit | `s` | `vc-commit-squash` | Commits the index at once as `squash! ` and the target's subject |

- **An amend and a reword start from `HEAD`'s whole message**: the job
  `vc-commit-message-read` asks for `fullMessage "HEAD"`, and the message
  buffer opens with it as its text, subject and body, in one edit undo
  takes back. On a workspace whose status record says `HEAD` is unborn
  (the Recent commits read found no commit) an amend, an extend and a
  reword are refused with `<command>: <label> has no commit yet`, and no
  job starts.
- **A fixup's or a squash's target** is the commit of the cursor's row,
  when it is asked in the status buffer on a row of Recent commits;
  otherwise the prompt `Fixup: ` or `Squash: ` offers the recent commits'
  rows, and the answer's first word is the full id of the recent commit it
  begins, or a revision as typed. Squashing them into place is a rebase,
  which this roadmap leaves out.
- **An author that is not `Name <email>`** is said before anything opens
  or starts, as the interface refuses it.

`vc-commit` (the ex name, the transient's `c` and `vc-dispatch`'s), under
`vc-status`'s gate, shows the workspace's message buffer if it has one, and
otherwise makes `*vc-commit: <label>*`: empty, editable, with no file,
given the workspace, in the major mode `vc-commit`, shown where the display
rules say for the opener `vc-commit`, and focused. The switches and author
it was handed are kept as the pending spec its next accept sends; with none
it asks a plain commit, as it always did. Other message conventions (a
summary's length, trailers) are config's business.

The buffer opens with a help block, as git's and magit's do: `#` lines
after the message text (an empty line, then the block, in an empty buffer,
so the cursor, at the start, is on an empty line; `HEAD`'s message, an
empty line, then the block for an amend or a reword):

```
# Press <keys> to commit (vc-commit-accept).
# Press <keys> to abort (vc-commit-abort).
# Lines starting with '#' are dropped from the message.
#
# On branch <name>
#
# Changes to be committed:
#	modified:   <path>
```

- **The keys** are every sequence the active scheme binds to
  `vc-commit-accept` and to `vc-commit-abort` in the window showing the
  buffer (`keyBindings`), written as the key hints write them and joined by
  `or` (`SPC m c` under Vim, `C-c c` under the Emacs-style scheme, with
  any global binding beside it); a command bound to none is named
  (`# Run vc-commit-accept to commit.`). They are looked up, not written
  in, so a user's rebinding shows. The lookup cannot run in the step that
  opens the buffer, whose keymaps are those of the state it started with,
  before the buffer had its mode, nor in a job's finishing command (an
  amend's or a reword's), which is answered no keys. So whenever
  `vc-commit` makes the buffer or replaces its text, or shows a live one
  again for a pending spec of another kind or another `--all` (a reword's
  buffer asked again as a new commit, a commit asked again with `--all`),
  whose files differ, it asks for
  `vc-commit-help` to run as a step of its own after it, with the buffer's
  number; that command asks the keys and starts the keyed job
  `vc-commit-help-read`.
- **The branch and files** are read fresh from git by that job (the status
  record is only as fresh as the status buffer's last read): `# On branch
  <name>` or `# HEAD detached`, and under `# Changes to be committed:` each
  staged change in git status's words and order (`new file:`,
  `modified:`, `deleted:`, `renamed:` with `<origin> -> <path>`), or
  `# No changes staged.`. With `--all` a tracked file's change in the
  working tree is listed too, as `git commit -a`'s template lists it; an
  untracked file and a conflict never are. A reword lists no file and says
  `# Rewording HEAD: its tree is kept, the index is not committed.` A
  refused read leaves the branch and the files out. An amend lists the
  index against `HEAD`, where git lists it against `HEAD`'s parent: a
  named gap. Extend, fixup and squash open no buffer, so they have no
  block.
- **The block is appended** at the text's end by the job's command, one
  edit, in place of the block the text holds (its last run of `#` lines
  and the empty line before it), so a block written again for another
  pending spec is the only one; what the user typed meanwhile, before or
  after the old block, is kept above it, and each
  window's selection on the buffer is put back where it was. It is not
  written once the buffer is closed or while a commit is in flight. Being
  its own edit, an undo straight after opening takes the block back (and a
  second one an amend's message): accepted, as the block is only help.
- **Accept strips it**: the text with every line that starts with `#`
  dropped is the message validated and committed, and one blank once
  stripped is refused before any job starts (`vc-commit-accept: the
  message is empty`), the buffer kept. git is passed `--cleanup=strip`
  too, with its comment character pinned to `#` ("The command lines",
  above), so the two strips agree.
- **The `#` lines are drawn in the comment face** (`syntax.comment`), the
  block's and any the user types: the package's value before the scene
  (`Editor.BeforeScene`, named `vc-commit-comments`) sets each message
  buffer's spans to its comment lines whenever they differ, so the spans
  follow every edit and are in the same step's scene. Spans, not a layer,
  so the window gets no gutter column.

| Command | Suffix | What it does |
|---|---|---|
| `vc-commit-accept` | localleader `c` | Commits with the buffer's text and the pending kind, switches and author, as magit's `C-c C-c`; refused outside the workspace's message buffer and while a commit runs |
| `vc-commit-abort` | localleader `k` | Closes the message buffer and gives its window back as a commit made does, as magit's `C-c C-k`; refused while a commit runs |
| `vc-commit-help` | none | Writes the help block into the message buffer its argument numbers (the help block, above); `vc-commit` asks for it, and it is refused outside a message buffer |

- **Accepting** reads the text and its revision, records the commit as in
  flight in the workspace's store, and starts the unkeyed job
  `vc-commit-run`, which asks for the commit. An extend, a fixup and a
  squash start the same job with no buffer.
- **A commit made** closes the message buffer and gives its window back
  (below) if its text is still at the revision accepted, and otherwise
  keeps both and says so; it says, by its
  kind, `vc-commit: committed <first line>`, `amended HEAD: <first line>`,
  `reworded HEAD: <first line>`, `extended HEAD` or `committed a fixup of
  <id8>` (`a squash of`), and reads the kept status buffer again, whose
  Recent commits then show it. The gutter's watch sees `HEAD` move.
- **A refusal of git's** (nothing staged, a conflict, a hook, an amend of
  nothing) writes everything git printed into the read-only
  `*vc-commit-output: <label>*`, in place of its text, shown for the opener
  `vc-commit` without the focus, and keeps the message buffer with its
  text, to be fixed and accepted again. The echo area names the output
  buffer. A run that could not happen is said in the echo area only.
- **Accept and abort give the message window back**, as magit restores the
  window configuration from before the message buffer opened. `vc-commit`
  records which window showed the message buffer, whether it was opened
  for it (a new split, by the fallback `stack` or a rule) or reused (a
  rule's `main` or `focused`), the buffer a reused one showed, and the
  window `vc-commit` was asked from. A commit made that closes the buffer,
  and `vc-commit-abort`, close a window opened for it, so the frame's tiles
  are as they were, or have a reused one show its buffer again, and then
  focus the window `vc-commit` was asked from. A window that shows another
  buffer by then is left alone, and the last window of a tab is not closed:
  it shows what the buffer's close leaves it. A refusal keeps the window
  with its message, to be fixed. This lives in the package's record, not a
  general save and restore of window configurations in the core.
- **Accept and abort are the mode's locals**, not roles: they are actions
  of one mode family (`lean/Editor/Role.lean`, "The rule for adding a
  role").
- **The workspace's store** keeps the message buffer's number, the output
  buffer's, whether a commit is in flight, the pending spec and the
  message window, as the shell keeps what it runs; its version is 3.

Pinned by `VersionControlTest.commitTransientChecks` on the models, the
status buffer's driver with `transient-api`'s fake (the localleader `c`
opening the transient, the help block naming the mode's `C-c c` and
`C-c k` under keys whose localleader is `C-c`, an amend's listing the
staged files and a reword's none, the block written again for a new
commit asked over a reword's buffer and for `--all` asked over a commit's,
commit with `--signoff` sending it and each other
switch sending its own argument, amend filling the buffer with `HEAD`'s
whole message and sending an amend once accepted, reword, extend starting
the commit at once, the amending kinds, fixup and squash refused on an
unborn branch with no job, a fixup and a squash of the commit row under
the cursor and one of each picked in the prompt, a revision typed that
begins no recent id, an author given and one refused, each as the literal
command line git is run with, and the refusals: no recent commit to pick,
an empty or a dashed answer, a commit in flight, a read of `HEAD`'s
message refused); by
`VersionControlTest.commitBufferChecks` (the help block's keys, looked
up, its staged files, the cursor at the start and one block only, the
text around the block it replaces (`helpSplit`), the
comment face, a message of `#` lines alone refused before any job, the
bytes `git commit --file=-` is fed are the buffer's text with its `#`
lines dropped, a help read after an abort or during a commit editing
nothing, a refused commit's output shown with the
message window kept, and a commit made and an abort each closing a split
opened for the message, giving a reused window its buffer back, and
focusing the window `vc-commit` was asked from); and what
git does of each kind and switch is the version-control contract's over
real git (`VersionControlTest.Linked.versionControlContractChecks`), a
hook's lines on both streams with `HEAD` as it was among it. A commit run
by the checks has git's user from the hostile config, never guessed from
the host's name.

## Fetch, pull and push: `vc-fetch-transient`, `vc-pull-transient`, `vc-push-transient`

magit's fetch, pull and push transients
(`VersionControl/RemoteTransient.lean`), on the status buffer's localleader
`f`, `F` and `P` and on `vc-dispatch`'s group Remote, defined through the
interface package `transient-api`. Their keys are magit's, each inside its
transient:

| Transient | Group | Key | Infix or command | What it does |
|---|---|---|---|---|
| `vc-fetch-transient` (Fetch) | Fetch from | `u` | `vc-fetch-upstream` | Fetches the upstream's remote |
| | | `e` | `vc-fetch-elsewhere` | Asks `Fetch from: `, the remotes as candidates, and fetches the remote picked |
| | | `a` | `vc-fetch-all` | Fetches every remote |
| `vc-pull-transient` (Pull) | Arguments | `- r` | `--rebase` | Replays the branch's commits onto the upstream, passed straight to git, with no rebase interface |
| | Pull from | `u` | `vc-pull-upstream` | Pulls from the upstream: a fast-forward, or with `--rebase` a rebase |
| `vc-push-transient` (Push) | Arguments | `- f` | `--force-with-lease` | Forces the push only while the remote branch is what its remote-tracking branch holds |
| | | `- u` | `--set-upstream` | Makes the target the branch's upstream |
| | Push to | `u` | `vc-push-upstream` | Pushes the branch to its upstream |
| | | `e` | `vc-push-elsewhere` | Asks `Push to: `, each remote-tracking branch and the branch on each remote lacking it as candidates, and pushes to the remote and branch picked |

- **Opening one reads the repository.** Each transient has a provider
  (`fetchProvider`, `pullProvider`, `pushProvider`; `TransientApi.Provider`,
  [keymaps-and-modes.md](keymaps-and-modes.md), "Computed when it opens"),
  so it opens from any buffer of the repository, whether or not its status
  buffer was ever opened. It opens at once on the record as it is, and the
  provider's refresh starts the repository read, `vc-repository-read`
  (`VersionControl/RepositoryRead.lean`), keyed by the workspace, which
  asks `status` and `branches`, the requests the status read and the recent
  read make. What it comes to: a record whose generation moved since it
  started (a status read landed) drops it; a refusal is said as the
  transient's, `vc-push-transient: <describe>`, and writes nothing, but one
  whose git could not run at all says nothing, the suffix pressed then
  saying why; otherwise it writes the local branches and the remotes, and
  the head and the upstream only while the workspace has no kept status
  buffer, so it never changes what a status buffer draws, and the record
  is written with no generation moved. Then it recomputes the transient,
  which redraws it if it is still open. `u` is described by the upstream:
  its remote (`origin`) in Fetch, its name (`origin/main`) in Pull and
  Push, `upstream` while there is none (`fetchProvided`, `pullProvided`,
  `pushProvided`). A suffix pressed before the read lands acts on the
  record as it is.
- **Each command is gated** as `vc-status` is, and reads the workspace's
  status record: the upstream the last status read or repository read
  read, the head, and the remotes the last recent read or repository read
  read. With no upstream, the upstream
  suffixes say so (`vc-push-upstream` points at push elsewhere with
  `--set-upstream`), with a local upstream `vc-fetch-upstream` says it is
  not on a remote, and with no remote the elsewhere suffixes say so; none
  starts a job. The upstream's remote is the one the status's upstream
  carries, as configured, never split out of its name; a picked target is
  split into a remote and a branch at the longest remote name it starts
  with, then `/`; an answer that names no remote is said.
- **The remote job**, `vc-remote-run` (`VersionControl/Remote.lean`), runs
  the request through git: one plain run, fed nothing, so its standard
  input is closed, with git's terminal prompts off ("The git
  implementation"), so it never waits at a prompt the editor cannot show.
  It is keyed by the workspace and its operation, `vc-remote-run <fetch |
  pull | push> <location>`: a second fetch replaces the first in flight,
  and a push does not cancel a fetch. It is registered reported, so a push
  or a pull running when the process ends is said stopped by the next
  start's restore, as a commit is.
- **What it comes to**: success says `vc-fetch: fetched origin`,
  `fetched every remote`, `vc-pull: pulled origin/main` or `vc-push:
  pushed main to origin/main`. A refusal of git's writes everything git
  printed, its standard error then its standard output, into the
  read-only `*vc-remote-output: <label>*`, made once and its text replaced
  after, shown for the opener `vc-remote` without the focus, and the echo
  area says `<name>: <refusal> (output in *vc-remote-output: <label>*)`, as
  a refused commit does; a run that could not start is said alone.
  Whenever git ran, a success, a refusal of git's or a run killed at its
  time or output limit, the kept status buffer is read again without
  showing it, so its head lines and its Unpulled and Unpushed sections show
  the repository as git left it: unlike a refused commit, a refused pull
  may have fetched first (a fast-forward over a changed file keeps its
  fetch), a refused `pull --rebase` may stop mid-rebase, and a `fetch
  --all` one of whose remotes fails has moved the others. A run that could
  not start reads nothing. Its
  store, `vc-remote`, holds the output buffer's number and is not kept
  across a restart.

Pinned by `VersionControlTest.remoteTransientChecks` on the status
buffer's driver with `transient-api`'s fake, its git the job model's and
the world after a push the model's own (`Process.Script.after`): the
localleader `P` opening the push transient with only the repository read
run, push to
upstream reading the branch and its upstream and pushing `main` to `main`
of `origin`, said, after which the Unpushed section is gone and the head
line reads ahead 0; `--force-with-lease` and `--set-upstream` sent when
toggled; `f`'s fetch from upstream fetching `origin` alone among two
remotes, and the configured remote where the upstream's name would
mislead (origin's `team/main` beside a remote `origin/team`, and a local
branch named `origin/topic`, which is on no remote); `F`'s pull with and without `--rebase`; the prompts and their
candidates, the refusals with no upstream, and a second fetch replacing
the first; a push transient opened from a file buffer whose status buffer
was never opened describing `u` as `upstream`, then `origin/main` once the
read lands, and pushing; by `VersionControlTest.repositoryReadChecks` (what
the repository read writes with and without a kept status buffer, an older
generation dropped, a refusal said or, when git could not run, not, and
the push and branch transients opened from a buffer with no workspace as
declared, with no read, no git and nothing said);
by `VersionControlTest.remoteJobChecks` (a refused push's
output buffer and echo, a second refusal replacing its text, none for a
success, a pull refused after its fetch moved `origin/main` reading the
status buffer again, a run that could not start said alone and reading
nothing, and the order's arguments); and what git does of each request is the version-control
contract's over real git, with bare repositories in temporary directories
as the remotes. The headless fixture
`packages/version-control/tests/headless/vc-push`, with the package's
fixture support (pinned by `fixtureSupportChecks`), shows the same from
the status buffer of a branch one commit ahead of its upstream, its
`expected` made by the CLI over real git with a bare repository beside it:
`SPC m P`, run from the binding search, opens the push transient's float,
which redraws with `u` described `origin/main` once the repository read
lands, and `u` pushes, said, after which the head line reads ahead 0 and the
Unpushed section is gone. The repository has commits, so its file is
opened through a link to it: git's finder names the root with links
resolved, the file's path is not under it, and the gutter, whose watch a
`join` would wait on for good, tracks nothing.

## Branches: `vc-branch-transient`

magit's branch transient (`VersionControl/BranchTransient.lean`), on the
status buffer's localleader `b`, defined through the interface package
`transient-api`. It has no infixes. Its keys are magit's, inside the
transient:

| Group | Key | Command | What it does |
|---|---|---|---|
| Checkout | `b` | `vc-branch-checkout` | Asks `Checkout: `, then checks out the branch picked |
| | `c` | `vc-branch-create-checkout` | Asks `Create and checkout branch at <id8\|HEAD>: `, then creates the branch there and checks it out |
| Create | `n` | `vc-branch-create` | Asks `Create branch at <id8\|HEAD>: `, then creates the branch there, not checked out |
| Do | `m` | `vc-branch-rename` | Asks `Rename branch: `, then `Rename <old> to: `, and renames it |
| | `k` | `vc-branch-delete` | Asks `Delete branch: `, then `Delete branch <b>? (y or n) `, and deletes it |
| Configure | `u` | `vc-branch-set-upstream` | Asks `Set upstream of <b> to: `, then sets the checked-out branch's upstream |

- **Opening it reads the repository**, as the fetch, pull and push
  transients do (`branchProvider`, the repository read): opened from a file
  buffer whose status buffer was never opened, its prompts offer the
  repository's branches once the read lands, and its group Configure is
  titled `Configure <branch>` on a branch, `Configure` when detached, as
  magit heads it (`branchProvided`).
- **Each command is gated** as the fetch, pull and push transients' are,
  and reads the workspace's status record: the head the last status read
  or repository read read, and the local branches and remotes the last
  recent read or repository read read, one `branches` request. Every prompt and the first delete question continue
  with one command, `vc-branch-pick`, whose arguments after the answer name
  the step, so answers are read in one place; an empty answer says
  `<command>: nothing picked` and starts nothing.
- **Checkout** offers the local branches but the checked-out one, then
  each remote-tracking branch whose branch names no local branch,
  `<remote>/<branch>`. A local name checks that branch out; a listed
  remote-tracking branch makes a local branch of its name, tracking it, and
  checks it out; any other answer is said, `vc-branch-checkout: no branch
  <word>`. A checkout over local changes is refused with git's message, in
  the output buffer below.
- **Create** starts at the commit of the cursor's row when it is asked in
  the kept status buffer on a commit row of any commit section (Unpulled,
  Unpushed, Recent commits), and otherwise at `HEAD`; an unborn branch with
  no such row says it has no commit yet. The new branch takes no upstream.
- **Rename** offers every local branch, then asks the new name.
- **Delete** offers the local branches but the checked-out one, and
  confirms; a yes deletes without force. git refusing it as not fully
  merged (`notMerged`) asks `<b> is not fully merged; delete it anyway? (y
  or n) `, whose yes deletes with force, the branch job's continuation
  `vc-branch-delete-force`; a no at either question says
  `vc-branch-delete: nothing deleted`.
- **Set upstream** is of the checked-out branch, said for a detached
  `HEAD`: it offers every remote-tracking branch, then the other local
  branches, and a local one is set as `.`; an answer naming none is said.
- **The branch job**, `vc-branch-run` (`VersionControl/Branch.lean`), runs
  the request through git. It is unkeyed, so a second write never cancels
  a checkout in flight, and registered reported, as `vc-status-apply` is.
- **What it comes to**: success says `vc-branch-checkout: checked out
  topic`, `… checked out feature, tracking origin/feature`, `created and
  checked out new at <id8>`, `renamed side to side2`, `deleted side` or
  `main tracks origin/feature`. A refusal of git's writes what git printed
  into the read-only `*vc-branch-output: <label>*`, made once and its text
  replaced after, shown for the opener `vc-branch` without the focus, and
  the echo area says `<name>: <refusal> (output in *vc-branch-output:
  <label>*)`; a run that could not start is said alone. Whenever git ran,
  a refusal as not fully merged among it, the kept status buffer is read
  again without showing it, so its head line names the branch checked out
  and the next prompts offer the branches as git left them. Its store,
  `vc-branch`, holds the output buffer's number and is not kept across a
  restart.

Pinned by `VersionControlTest.branchTransientChecks` on the status
buffer's driver with `transient-api`'s fake, its git the job model's and
the world after each write the model's own (`Process.Script.after`): the
localleader `b` opening the transient with only the repository read run;
opened from a file buffer whose status buffer was never opened, its
Configure group naming `main` once the read lands and checkout offering
exactly `side`, `topic` and `origin/feature`, with no status buffer made;
checkout of `topic`
moving the head line from `on main` to `on topic`; checkout offering
exactly `side`, `topic` and `origin/feature`, the last narrowed to by
typing, put in the prompt and accepted, sending `switch --track -c
feature refs/remotes/origin/feature` and the head line naming `feature`;
create and checkout with the cursor on a Recent commits row sending a
create-and-checkout at that commit, and at `HEAD` from a file row; delete
confirmed, refused as not fully merged and forced once confirmed again,
after which the branches no longer list `side`, or declined at either
question; rename and set upstream sending their commands; each prompt's
candidates, nothing picked, an unknown answer and a detached set
upstream; by `VersionControlTest.branchJobChecks` (the order's arguments,
a success said and the status read again, a refused checkout's output
buffer and echo, a second refusal replacing its text, a delete refused as
not fully merged asking to force it, and a run that could not start said
alone and reading nothing); and what git does of each request is the
version-control contract's over real git. `vc-dispatch` opens it on its
group Branch's `b` ("The dispatch transient").

## Stashes: `vc-stash-transient`

magit's stash transient (`VersionControl/StashTransient.lean`), on the
status buffer's localleader `z`, defined through the interface package
`transient-api`. Its keys are magit's, inside the transient:

| Group | Key | Infix or command | What it does |
|---|---|---|---|
| Arguments | `- u` | `--include-untracked` | Also saves the untracked files, and removes them from the working tree |
| Stash | `z` | `vc-stash-both` | Asks `Stash message: `, then saves the index and the working tree |
| | `i` | `vc-stash-index` | Asks the message, then saves the staged changes alone (git's `--staged`) |
| | `w` | `vc-stash-worktree` | Asks the message, then saves both and keeps the index (git's `--keep-index`) |
| Use | `a` | `vc-stash-apply` | Applies the stash of the cursor's row, its staged changes staged, and keeps it |
| | `p` | `vc-stash-pop` | Applies the stash of the cursor's row, and drops it |
| | `k` | `vc-stash-drop` | Asks `Drop stash@{<i>}? (y or n) `, then drops the stash of the cursor's row |

- **Each command is gated** as the fetch, pull and push transients' are,
  and reads the workspace's status record: the files and whether `HEAD`
  was found unborn, as the last reads read them, and the stashes the last
  recent read read.
- **A save** takes its scope from its key and `includeUntracked` from the
  switch. Before anything starts it says, and starts nothing for, an
  index-only save with untracked files, which git refuses (`an index-only
  stash takes no untracked files`); an unborn branch (`<label> has no
  commit yet`); and a record with nothing to save (`no local changes to
  save`, or `no staged changes to save` for an index-only save), worked out
  from the record's files, since git exits 0 and saves nothing: a record
  that is out of date could still send a save that saves nothing, said
  done, and the read after it shows the truth. Otherwise it asks `Stash
  message: `, its continuation `vc-stash-message` carrying the spec; the
  answer, trimmed, is the message, and an empty one gives git's `WIP on …`
  line. Done: `stashed the index and the working tree`, `stashed the
  index` or `stashed the working tree`, with `, untracked files too` when
  asked.
- **Apply, pop and drop** act on the stash of the cursor's row of the
  Stashes section in the kept status buffer, named by its place and its
  id, so the git implementation refuses a stash that is no longer that
  entry (`staleStash`); anywhere else they say `<command>: no stash on this
  line`. An apply and a pop start at once, `applied stash@{<i>}` and
  `popped stash@{<i>}`. A drop asks first, its continuation
  `vc-stash-drop-confirm` carrying the order: a yes drops it, `dropped
  stash@{<i>}`, and anything else says `vc-stash-drop: nothing dropped`.
- **The stash job**, `vc-stash-run` (`VersionControl/Stash.lean`), runs the
  request through git. It is unkeyed, so a second write never cancels a pop
  in flight, and registered reported, as `vc-branch-run` is.
- **What it comes to**: success says its done. A stale stash is said,
  `<name>: stash@{<i>} is not <id>`, and the kept status buffer read again,
  since the list it acted on is out of date. A refusal of git's (a pop over
  a local change, an untracked file already on disk) writes what git
  printed into the read-only `*vc-stash-output: <label>*`, made once and
  its text replaced after, shown for the opener `vc-stash` without the
  focus, and the echo area says `<name>: <refusal> (output in
  *vc-stash-output: <label>*)`; a run that could not start is said alone.
  Whenever git ran, the kept status buffer is read again without showing
  it, so its sections and its Stashes section show the repository as git
  left it. Its store, `vc-stash`, holds the output buffer's number and is
  not kept across a restart.

Pinned by `VersionControlTest.stashTransientChecks` on the status buffer's
driver with `transient-api`'s fake, its git the job model's and the world
after each write the model's own: each save choice (both with a message,
index-only, worktree-only, and both with `- u`) sending its command line
alone of the four, said, and the Stashes section gaining the new entry
first; opening the transient running no git; an index-only save with
untracked files, a clean record and an unborn one said with nothing asked;
drop on a stash row asking `Drop stash@{1}? (y or n) `, accepted (the
list's two reads then the drop, the section and the record losing it) and
declined (nothing sent, both kept), and on a file row saying no stash;
apply and pop on a stash row starting at once; by
`VersionControlTest.stashJobChecks` (the order's arguments, a save said and
the status read again, a refused pop's output buffer and echo, and a stale
drop said, running no `git stash`); by `VersionControlTest.stashSectionChecks`
(the Stashes section, and a stash row opening its change); and what git
does of each request is the version-control contract's over real git.
`vc-dispatch` opens it on its group Branch's `z` ("The dispatch
transient").

## The worktree list: `vc-worktrees`

`vc-worktrees` (the ex name, and the status buffer's localleader `w`) lists
every worktree of the focused buffer's workspace's repository, one per
row, in a read-only buffer `*vc-worktrees: <label>*` in the mode
`vc-worktrees`, kept in the workspace's store as the status buffer is.

- **Its text** is `<label>: worktrees`, then `<head>: <path>` per worktree,
  the head its branch or `detached`: `main: /r (this one)`, `feature:
  /w`, `detached: /d`. ` (this one)` marks the asking workspace's root.
- **Its read** is `vc-status`'s gate, then a job keyed by the workspace that
  asks `worktrees`; a failure is said, and a list replaces the kept
  buffer's text, each view keeping its row, or makes the buffer and shows
  it for the opener `vc-worktrees`.
- **`activate`** (`vc-worktrees-visit`) opens the status buffer of the
  worktree on the cursor's row: the asking workspace's own row reads its
  status at once; a path the table has a cached answer for under the
  current generation reads that workspace's; any other runs the workspace
  finder on the path as a job (`vc-worktree-find`), records its answer as a
  file's open would, and then reads the status of the workspace found.
  That reach, cached answer or find, is the workspace layer's
  (`Editor/Workspace/Reach.lean`, [projects.md](projects.md), "Reaching a
  workspace not yet found"), which this command hands its status read as
  the continuation. Local workspaces are
  found, never registered, so the status buffer opened is the one opening
  a file in that worktree gives. A worktree whose directory is gone says
  `<path> is not a repository any more`. `refresh` reads the list again.

`worktrees` has a second user: `find-file-in-project` lists the
repository's worktrees, with the table's other workspaces of the project,
to find files in one, and reaches a worktree not yet found through the same
helper `vc-worktrees-visit` does ([projects.md](projects.md), "The project's
workspaces and `find-file-in-project`").

Pinned by `VersionControlTest.worktreeViewChecks` and `VersionControlTest.worktreeBufferChecks`
on the models; what git does of each request is the version-control contract's over real git (`VersionControlTest.Linked.versionControlContractChecks`).

## The review buffer: `vc-review`

`vc-review` (the ex name, which takes text) opens a branch's change
against its base as an excerpt buffer
([text-and-display.md](text-and-display.md), "Buffers and excerpt
buffers"), hunk by hunk, each kept or reverted, with what was never on
screen drawn so ([review-and-navigation.md](review-and-navigation.md),
"What review needs"). It is the first consumer of `changes revision
against`. A review is of a scope (`ReviewScope`), which every entry point
sets and the whole pipeline carries: a branch against its base
(`vc-review`), `HEAD` since a commit an earlier review recorded
(`vc-review-since`), or one commit against its first parent (a visit from
the log or the blame), so each is the same `vc-review-read` →
`vc-review-diff` → build pipeline.

- **The command.** The text is the branch to review the focused buffer's
  repository's `HEAD` against; with none, the main worktree's branch
  (`worktrees`), and a detached main worktree is refused. Its gate is
  `vc-status`'s; a name that starts with `-` is refused before any job, as
  the interface refuses it (`Request.invalid?`).
- **The pipeline**: a job keyed by the workspace (`vc-review-read`) asks
  `changes "HEAD" <branch>` and loads each changed file with a new side;
  its command takes each file into its buffer without showing it
  (`Files.adopt`), leaving out and later naming a file whose load was
  refused, makes a read-only *old buffer* of each file at the merge base
  (`<path>@<base>`, as `vc-show`'s), snapshots both sides and starts
  `vc-review-diff`, which asks the diff service for each file's hunks.
  Its command groups and orders them, checks that no working buffer moved
  since its snapshot, and builds the buffer, releasing every snapshot on
  every path; a round that ends before the buffer is built removes the old
  buffers it made that no window shows.
- **Hunks and their excerpts.** A hunk is git's: each run of changed lines
  with 3 rows of context, runs whose context touches merged
  (`ReviewSpan.group`). It is one or two tracked excerpts under one
  header, `<path> @@ -a,b +c,d @@` in git's numbers: the base's removed
  lines, from the old buffer, and the hunk with its context, from the
  working file's buffer. So the new text is the working file, uncommitted
  edits included, and an edit typed in a new excerpt is that buffer's. The
  review buffer's own gutter marks added lines `+` and removed ones `-`.
- **Keep and revert** (the mode's leader `k` and `r`): keep records the
  decision; revert replaces the new excerpt with the hunk's old side,
  context included, as one edit through the excerpt text, so one
  transaction on the working buffer and one step of the review buffer,
  which `u` takes back. Each rewrites the header with `  kept` or
  `  reverted`. An undo of a revert leaves the decision `reverted`: the
  decision is what was chosen, not the text's state.
- **The order** is a Lean policy, never alphabetical (`orderFiles`): test
  files first, then, within each group, a file after every file it depends
  on, its text naming the other's module as a whole word, by Kahn's order;
  among files that are ready, the one whose shown hunks change more lines
  first, then the path. The text it reads is the one the review shows, the
  working buffer's, and the line counts are the shown hunks', so the order
  follows the diff the buffer shows whichever engine made it.
- **The status line**: the segment `review`, which version control
  registers and the default order lists, says `<k> kept · <r> reverted ·
  <n> not examined`; a hunk is not examined while one of its excerpts has
  never been on screen. The core's own `ModeLine.standard`, resolved over
  the shipped segments alone, leaves it out; a host's registry holds
  version control's segments, so a host draws it.
- **The record.** The live record (hunks, excerpts, decisions, branch,
  base, the read-only buffers it made, its scope, and `head`, the commit it
  was made at) is the review buffer's value `vc-review`. `head` is the id
  `HEAD`, or the commit reviewed, resolved to when the change was read
  (`Changes.tip`). Each round, with its `head` and each hunk's decision and
  what was viewed of its excerpts, is copied into the workspace's store
  (`reviewStore`), the last 20 kept: it outlives the buffer and a config
  reload, not a restart (task `review-record-on-disk`). Keep and revert
  rewrite the last round in place, its `head` with it. The store is at
  version 2: a version-1 cell's rounds migrate as recording no commit.
- **`refresh`** (`vc-review-refresh`) reads the change again, of the
  record's scope against its branch, into the same buffer, adds a round,
  and removes the last round's old buffers no window shows.
- **A commit's change** (`startCommitReview`, the one entry point the log's
  and the blame's visits call) is `changes <id> <first parent>`, whose
  merge base is the parent, so no new diff request, the parent asked of
  `log <id> 1`; a root commit's is `changes <id> ""`, its files added. Its
  new side is a read-only buffer of the commit's content,
  `<path>@<id8>`, not the working file, which is never taken in; its
  buffer is `*vc-review: <label> <id8>*`. Keep is recorded;
  `vc-review-revert` says `this review is of commit <id8>; nothing to
  revert`. It writes no round: rounds are reviews of a branch's work, and
  "since the last review" reads the last one.
- **Since the last review** (`vc-review-since`, the ex name of that name):
  `vc-review`'s gate, then the workspace's last round. None says `no review
  of <label> is recorded`, and an empty `head` (a round made before rounds
  held one) `the last review of <label> recorded no commit`. Otherwise its
  read asks `changes "HEAD" <head>`: `HEAD` still at `head` says `no change
  since <c8>`; a merge base equal to `head`, which it is exactly when the
  branch only moved forward, is a review buffer `*vc-review: <label> since
  <c8>*` of the commits since, over the working files as a branch's review
  is, whose round, against the same branch at the new `HEAD`, is the next
  one "since" reads; otherwise `HEAD` was rewritten past it, and
  `rangeDiff <branch> <head> HEAD` is shown as text in a read-only
  `*vc-range-diff: <label>*`, its first row `<label>: HEAD was rewritten
  since <c8>; its commits against <branch>`, for the opener
  `vc-review-since`, focused. No merge-base request is added: `changes`'
  base is the answer.

Pinned by `VersionControlTest.reviewHunkChecks`, `reviewOrderChecks` and
`reviewRecordChecks` (the pure core), and `VersionControlTest.reviewBufferChecks` on the
models, the read run over the interface's model (`Model.readHandler`);
what git does of each request is the version-control contract's over real git (`VersionControlTest.Linked.versionControlContractChecks`), the range-diff among it.

## The log buffer: `vc-log`

`vc-log` (the ex name, which takes text: a revision, `HEAD` with none)
lists a branch's commits, newest first along first parents, in a read-only
buffer `*vc-log: <label> <revision>*` in the mode `vc-log`, magit's log.

- **Its text** is `<label>: log of <revision>`, then one row per commit,
  `<id8> <day> <subject> (<author>)`, the day the author time's date in UTC;
  `no commits` for none. The short id is drawn in `vc-status.hash`, as the
  status buffer's. It asks for 256 commits and one more, and when the
  one more is there shows 256 and a last row `more commits past 256`.
- **Its read** is `vc-status`'s gate, a name that starts with `-` refused
  before any job, then a job keyed by the workspace (`vc-log-read`) that
  asks `log`; a failure is said. A log replaces the text of the
  workspace's buffer of that name holding this log, each view keeping its
  row, or makes the buffer and shows it for the opener `vc-log`, focused.
  The buffer's value `vc-log` holds the root, the revision and each shown
  commit's id.
- **`activate`** (`vc-log-visit`) opens the cursor's commit's change as a
  review buffer ("The review buffer", a commit's change); a row with no
  commit says so. **`refresh`** (`vc-log-refresh`) reads the log again
  into the same buffer.

Pinned by `VersionControlTest.logViewChecks` and `VersionControlTest.logBufferChecks` on the
models; what git does of each request is the version-control contract's over real git (`VersionControlTest.Linked.versionControlContractChecks`).

## Blame: `vc-blame`

`vc-blame` (the ex name, which takes text: a revision, `HEAD` with none)
shows each line of the focused buffer's file at that revision with the
commit that last changed it and that commit's author, in a read-only buffer
`*vc-blame: <path>@<revision>*` in the mode `vc-blame`.

- **It blames the committed file**, not the buffer's unsaved text. Its gate
  is `vc-show`'s: a buffer with no workspace, a location that cannot run
  commands and no file under the root are said, and a revision that starts
  with `-` is refused before any job. Its job is keyed by the root, the
  revision and the path; "not there" says `vc-blame: <path> is not in
  <revision>`.
- **Its text** has one row per line and no header row, so row r is line r:
  `<id8> <author> <day> | <line>`, the author cut at 16 characters and
  padded to the widest, the short id drawn in `vc-status.hash`. The buffer's value `vc-blame` holds each row's
  commit.
- **`activate`** (`vc-blame-visit`) opens the row's commit's change as a
  review buffer.
- Which lines an agent wrote, as against a person, waits for provenance
  ([review-and-navigation.md](review-and-navigation.md), "History views").

Pinned by `VersionControlTest.blameViewChecks` and `VersionControlTest.blameBufferChecks` on
the models, where the changed line's row names its commit's author `b` and
the others `a`; what git does of each request is the version-control contract's over real git (`VersionControlTest.Linked.versionControlContractChecks`), whose blame property fails if the command line
stops clearing the hostile config's `blame.ignoreRevsFile`.

## Open questions

- **A worktree list per repository.** The list is kept per workspace, as
  the status buffer is, though every worktree of a repository lists the
  same rows. One per repository (per common directory, in the project's
  store) would share it.
- **Uncommitted work in a change.** `changes` is committed content; an
  agent's uncommitted work is its worktree's status and `fileAt` of the
  index. The review buffer diffs the base against the working file's
  buffer, so it shows uncommitted work on the files the branch changed,
  but not a file changed only in the working tree, which `changes` does
  not list. A working-tree side of `changes` would show those too.
- **The change's output limit.** One `cat-file --batch` holds every
  content of a change, under 16 MiB a stream; a larger change could not
  run. A larger named limit, or a read per file, would lift it.
- **Path spelling.** git spells a worktree's path with links resolved. The
  ` (this one)` mark and visiting the asking workspace's own row compare
  the stored root with that spelling, and miss it for a root spelled
  through a link; a find then runs, which is harmless.

- **A config root below the top level.** The status buffer takes the
  workspace's root to be the repository's top level, which it is for every
  workspace git or a `.git` marker finds. A root config declares strictly
  inside a repository has git print paths relative to the top level, which
  the buffer would join to the wrong directory. Asking git for its prefix
  would be finding the repository again; the workspace could instead store
  its top level when the finder runs git.
- **Paths that are not UTF-8.** A path git prints that is not UTF-8 makes
  the whole status unreadable. Reading it as the store's escapes would keep
  the rest.
- **Index-lock contention.** Two writes at once, or a write while another
  program holds the index lock, fail with git's message, which is said; the
  second is not retried. A commit killed past its time limit, or on quit
  while its hook runs, can leave `index.lock`, and the next write then
  says git's message.
- **Files git converts on add.** A hunk is of the raw saved file against
  the raw index blob. Under `core.autocrlf`, `eol` or `text` attributes,
  or a clean filter (LFS), every line may differ, and a staged hunk
  carries unconverted bytes into the index. Not guarded yet; one more run
  (`git ls-files --eol`, `check-attr`) could refuse such a file.
- **The message from a file on disk.** It is git's message file on
  standard input. A file under the git directory, written by the job file
  service, would do the same with more to clean up.
- **A file opened through a link.** The workspace's root is git's top
  level, which git spells with links resolved; a file opened by a path
  through a link (a temporary directory on macOS) is not under that
  spelling of the root, so it has no gutter and `vc-show` with no path
  finds no file. Resolving both, or storing the root as the open spelled
  it, would cover it.
- **Renames in blame.** git's blame follows a file renamed whole into a
  parent; the model does not, and no property renames one. A property that
  does needs the model to follow it.
- **The model's `!` pairing.** The model pairs a range-diff's changed
  commits by subject; git by the cost of the diff of their patches. They
  agree on the properties' graphs only; a model of git's cost and its
  assignment would agree everywhere.
- **The log's graph view.** The log is first-parent; a graph of every
  parent waits.
- **A range-diff of the review's hunks.** A rewritten branch's change since
  the last review is git's range-diff as text; the hunks of the diff of
  diffs as a review buffer, kept and reverted, would review it as the rest
  is.
- **Status time on a large repository.** A process per read may be too slow
  on a large repository; an in-process library can sit behind the same
  interface, as the roadmap allows.
