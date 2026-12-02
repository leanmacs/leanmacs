import Editor.Diff.Model
import Editor.Job.Model
import VcApi

/-!
# The fake of `vc-api`: the pure model of a repository

The interface library `vc-api`'s fake (`VcApi.lean`): a repository as a
value: what is checked out, `HEAD`'s files, the index and the working tree,
each a path and its content. `Repository.status` answers a status as a pure
function, and `Model.handle` answers each request of the version-control
port. It knows nothing of git: what git prints of a repository and the job
model that answers git's command lines are the git implementation's
(`packages/version-control/VersionControlTest/Git/Model.lean`). A consumer connects to it through
`VcApiTest.backend`, a backend whose handler answers from the model, in
place of any implementation's. `Model.readHandler` answers the
port's requests inside a job from a repository as it is, for a read whose
replies the job model's scripts do not print (the review's, the log's and
the blame's reads, `packages/version-control/VersionControl/Review.lean`,
`packages/version-control/VersionControl/Log.lean`, `packages/version-control/VersionControl/Blame.lean`).

## How it answers

- **A path** is any path of `HEAD`, the index or the working tree, taken in
  byte order.
- **A conflict entry** of the index is `conflicted`, of the kind its three
  versions name: base, ours and theirs (`Conflict.of`).
- **Otherwise** the staged change is `HEAD` against the index, and the
  unstaged change is the index against the working tree: missing on one
  side and present on the other is added or deleted, present on both and
  different is modified. A path in neither the index nor `HEAD` has no
  staged change; a path the index lacks has no unstaged change.
- **A path in the working tree and not in the index** is untracked, and so
  is a staged deletion still on disk, which is then both.
- **Renames.** A path added in the index whose content is `HEAD`'s content
  of a path deleted in the index becomes one `renamed` entry, as git's
  exact rename detection does: the added paths in path order, each taking
  the first deleted path, in path order, not taken yet. An empty file is
  paired too, as git pairs it. The renamed entry's unstaged change is the
  new path's.
- **`stage paths`**: each path's working-tree content goes into the index,
  or the path is removed from the index when the working tree lacks it. A
  path in neither the index nor the working tree refuses the whole
  request, as git does, with status 128 and nothing staged.
- **`unstage paths`**: each path's `HEAD` content goes into the index, or
  the path is removed from the index when `HEAD` lacks it.
- **`fileAt revision path`**: the content of the path at the commit the
  revision resolves to ("The graph"): `HEAD`'s, a branch's, a tag's
  (`revisions`, the tags a test makes) or a commit's, or the index's for
  the empty revision; `none` when the revision does not have it or is not
  there.
- **`watched`**: the common directory (`commonDir`), with `HEAD` and the
  index of the git directory (`gitDir`), `packed-refs`, and `refs` as a
  tree, as the git implementation answers.
- **`stageHunk path hunk`**: the index must hold `path` as a merged file
  whose lines at row `oldLine` are `before ++ removed ++ after`; those
  lines become `before ++ added ++ after`. Otherwise it is refused with
  status 1, `error: patch failed: <path>`, and nothing changes.
- **`unstageHunk path hunk`**: the same at row `newLine`, with `added` and
  `removed` swapped.
- **The position is exact** where git may apply a hunk at an offset, when
  its lines are found elsewhere: the editor's hunks are made from the index
  just read, so their position is exact, and the contract's refused hunk
  holds lines that are nowhere in the file.
- **`discard (.hunk path hunk)`**: the working file's lines `before ++
  added ++ after` become `before ++ removed ++ after`, found as `git apply`
  finds them, at an offset too (`discardLines`): first at row `newLine`,
  then the row below, the row above, two below, two above and on
  (`nearest`); a hunk whose context starts at row 0 matches only at the
  file's start, and one with no context after only at its end (git's
  `match_beginning` and `match_end`). A hunk discarded after its unstage
  meets a working file whose rows have moved with any unstaged change above
  it, which is why it is not exact. Lines found nowhere are refused with
  status 1, `error: patch failed: <path>`, a file not there with status 1,
  and nothing changes.
- **`discard (.files paths)`**: each path's working file becomes the index's
  merged content (`restoring`). As `git checkout-index` does, a path the
  index lacks is refused with status 1, `git checkout-index: <path> is not
  in the cache`, and one it holds in conflict with `… is unmerged`, the
  first of them said, and every other path is restored all the same.
- **`discard (.untracked paths)`**: each path the index does not hold is
  dropped from the working tree (`cleaning`); a path the index holds, and
  one not on disk, are passed over.
- **`commit spec`** (`committing`): `Request.invalid?` first; then, in
  git's order: `amend`, `extend` and `reword` on an unborn branch (128,
  `fatal: You have nothing to amend.`); `all` applied to the index
  (`allStaged`: each path the index holds, merged or in conflict, takes its
  working file, or is removed when the working tree lacks it; `reword`
  ignores it); a conflict entry (128); a `hook` that refuses, unless
  `noVerify` (1, what it printed); a fixup's or a squash's target that
  resolves to nothing (128, `fatal: could not lookup commit '<target>'`),
  which git looks up only after the hook ran; the tree equal to its base,
  `HEAD`'s for a new commit, a fixup and a squash, `HEAD`'s first parent's
  (or none) for the kinds that replace `HEAD`, unless `allowEmpty` (1,
  `nothing to commit`, or git's sentence that the amend would make the
  commit empty), checked before the message as git checks it; a message
  blank once cleaned (`cleanedOf`, git's `--cleanup=strip`) for
  `new`, `amend` and `reword` (1, `Aborting commit due to empty commit
  message.`). Otherwise the message is the cleaned one, `HEAD`'s
  (`extend`), or `fixup! `/`squash! ` and the target's subject and a line
  feed, with a blank line and `Signed-off-by: <committer>` appended when
  signing off; the author is `author`'s name, else the committer's for a
  new commit (at the fixed time) and `HEAD`'s author and time for the
  kinds that replace it, `author`'s name over it. `HEAD` is frozen into
  the graph under its id (`frozen`), and the new `HEAD` gets a fresh id
  whose parents are the old `HEAD` (a new commit, a fixup, a squash) or
  its parents (the others); its files are the staged index's, `HEAD`'s for
  `reword`, and the index is the staged one but for `reword`, which leaves
  it. A message gives the commit its subject (`subjectOf`, as git's `%s`
  gives it: the first paragraph after any blank lines, each line's
  trailing white space dropped, its lines joined by a space).
- **`fullMessage revision`**: `Request.invalid?` first; the revision
  resolved, or refused as `log` refuses it; then its message
  (`messageOf`): `HEAD`'s `headMessage` or a commit's `message` when it
  has one, else its subject and a line feed, which is what the writer's
  messages are; a tag's is its name and a line feed.
- **`Repository.commit subject`** (also for tests, `commit` by default)
  makes `HEAD`'s files the index's, as a commit made outside the editor
  does. It first freezes `HEAD`'s commit into the graph, with its parents,
  who wrote it (`headAuthored`) and its message, when the branch is born,
  and `HEAD` becomes a new commit whose parent it is, its subject
  `subject` and no message of its own, so a branch made from `HEAD` before
  a commit stays where it was.
- **The status's upstream**: the checked-out branch's entry of `upstreams`
  named `<remote>/<branch>`, or the branch's own name for a local one
  (`.`), its remote that entry's (none for `.`) and its branch that
  entry's, born or unborn, with its divergence (`divergenceOf`): of
  `HEAD`'s `ancestors`,
  how many the upstream's commit (`upstreamTip`: its remote-tracking
  branch's, or a local upstream's own) lacks, and the reverse, so of all
  commits, as git counts them; none when `HEAD` is unborn or the tip is not
  there. None when detached.
- **`remotes`** (`remotesOf`): each of `remotes` in byte order, its
  branches the `tracking` entries under `<name>/` that no longer remote
  name takes, `HEAD` never among them, sorted.
- **`logRange base tip limit`** (`logRangeOf`): `Request.invalid?` first;
  both names resolved, or refused as `log` refuses them; then `tip`'s
  first parents while they are not `ancestors` of `base`, at most `limit`,
  each with its parents and `authoredOf`.
- **`fetch spec`** (`fetching`): `Request.invalid?` first; a remote that is
  not in `remotes` is refused (128, `fatal: '<r>' does not appear to be a
  git repository`); otherwise each branch of its served repository becomes
  `tracking`'s `<r>/<b>`. No remote fetches each of `remotes`
  (`fetchingAll`).
- **`pull spec`** (`pulling`): refused detached, unborn and with no
  upstream (`upstreamFor`, each 128), then with `rebase` and a changed
  tracked file (128), each before anything is fetched; then the upstream's
  branch alone is fetched (for a remote; its missing branch 1, `fatal:
  couldn't find remote ref refs/heads/<m>`), and by ancestry: nothing when
  `HEAD` holds the upstream's commit; a fast-forward when `HEAD` is behind
  it (`fastForwarded`: `HEAD` frozen as `frozen` freezes it, the target
  taken out of `commits` and made `HEAD` with its files, parents, author
  and message, each path whose content differs taking the new content in
  the index and working tree, or removed, `movedTo`), refused with status 1
  when such a path is changed in the index or working tree or is untracked
  on disk (`touched`); diverged without `rebase`, 128; diverged with it
  (`rebased`), the commits of `logRangeOf target HEAD`, oldest first,
  merges dropped, each one's change against its first parent applied to
  the files so far under a fresh id `<id>-rebased`, its author and message
  kept, the upstream's commit its first new parent. The refusals after the
  fetch keep the fetched repository, as `restoring` keeps its restored
  files.
- **`push spec`** (`pushing`): refused detached (128); unborn, to the
  upstream 128 and elsewhere 1 (`error: src refspec refs/heads/<b> does
  not match any`); to the upstream with none 128; a remote that is not
  there 128. Then, with old the served branch and new `headId`: equal,
  nothing more; with `forceWithLease` and old not the tracking value (or
  absent where the tracking value is there, or the reverse), 1 (`!
  [rejected] … (stale info)`); without it, old there and not an ancestor
  of new, 1 (`(non-fast-forward)`). Otherwise the served branch and
  `tracking`'s `<r>/<branch>` become new, and `setUpstream` sets the
  branch's entry of `upstreams`. A push or a pull to a local upstream (`.`)
  moves or reads the local branch.
- **Named gaps of the remotes**: one object store, so a commit only a
  served repository has is in `commits` and could be resolved by its id
  before a fetch, where git would not resolve it (no property names an id
  it did not read from a reply); a fetch never prunes and carries no tags,
  where git follows the user's `fetch.prune` and tags; git makes
  `refs/remotes/<r>/HEAD` on a fetch, which the model does not, so a bare
  remote name resolves in git and not in the model, and `remotes` leaves
  `HEAD` out of both; the default fetch refspec is assumed; a rebase that
  conflicts (refused here with status 1, where git stops in the middle of
  a rebase) or meets a merge (dropped, as git drops it); `rebase.autoStash`;
  and a lease to a local upstream. No property meets them.
- **The stashes**: `stash` and `stashes` are answered as "The stashes"
  says, below.
- **Named gaps of a commit**: signing off always adds a blank line first,
  where git joins a message's last trailer block and does not repeat its
  last trailer; a merge in progress is not modelled; and a commit whose
  tree is empty reads as an unborn branch, since the model tells one by
  `HEAD` having no files. No property meets them.

## The graph

- **Commits**: `HEAD`'s, whose files are `committed`, its id `headId`, its
  parents `parents` and who wrote it `headAuthored`; the others in
  `commits`, by id, parents before children, none naming `HEAD`'s but a
  served repository's commit over it, each
  with who wrote it (`Commit.authored`); and each tag of `revisions`, a
  parentless commit of its files whose id is its name.
- **Who wrote a commit** (`authoredOf`): unless it says otherwise, `a` at
  2026-01-01T00:00:00Z (`fixedAuthored`), the writer's fixed author and
  time; a commit's message, when it has one, gives its subject; an empty
  subject is the commit's id, and a tag's is its name, which is what the
  writer's messages are (`VcApiTest.Linked.writeGitRepository`). `HEAD`'s
  subject is `head`, the writer's message, until a commit makes another.
- **Who commits** (`committer`): `a <a@example.com>`, the contract
  config's user, who signs off and is a new commit's author.
- **A name resolves** (`resolve`) to `HEAD`'s commit for `HEAD` and the
  checked-out branch while it is born, to a branch's commit, to a tag, to
  a remote-tracking branch's commit (after the local branches and tags, as
  git's order has it), `@{upstream}` to the upstream's commit
  (`upstreamTip`), or to a commit's id, `HEAD`'s among them; `fileAt` reads
  through it.
- **Remotes**: each of `remotes` names a served repository by its key,
  two remotes may name one, and each served repository's branches name
  commits of the one graph, a commit of a served repository alone among
  `commits`, which may be a child of `HEAD`'s; `tracking` holds the
  remote-tracking branches and `upstreams` each branch's upstream, as
  git's config holds them.
- **The merge base** (`mergeBase`) is the first of one commit's ancestors,
  breadth-first, that is also the other's. That is git's answer wherever
  the merge base is unique, as in every property's graph; a criss-cross
  history has several, and git picks one.
- **`worktrees`**: the root on `head`, then each linked worktree on its
  branch, or detached, in path order.
- **`branches`** (`branchesOf`): the checked-out branch while it is born,
  and the others, in byte order (`branchNames`), each with its entry of
  `upstreams`, and the remotes (`remotesOf`).
- **`changes revision against`**: `Request.invalid?` first; then each name
  resolved, or refused with status 1, `<name> is not a commit`; then their
  merge base, or status 1, `<revision> and <against> have no merge base`;
  then every path of either side whose content differs, sorted. The tip is
  the revision's id; an empty `against` is no base, an empty `base` and
  every file of the revision added.
- **`log revision limit`**: `Request.invalid?` first; the revision
  resolved, or refused as `changes` refuses it; then it and its first
  parents (`parentsOf`), newest first, at most `limit`, each with its
  parents and `authoredOf`.
- **`blame revision path`**: `Request.invalid?` first; the revision
  resolved, or refused; `none` when its commit lacks the path; otherwise
  each line (`linesOf`, its line feed dropped) handed down the graph
  (`blameRows`): a commit's lines outside every hunk of its parent's text
  against its own (`DiffModel.lineHunks`) pass to that parent, the first
  parent first, then each other in order, carried to their rows there, and
  on through it; what no parent has stays with the commit. That is git's
  rule when no rename or move is to be followed, as in every property's
  graph: git also follows a file renamed whole, which the model does not.
- **`rangeDiff base old new`**: `Request.invalid?` first; each name
  resolved, or refused; each range (`rangeOf`) the ancestors of its tip
  that are not `base`'s, merges dropped, oldest first; each commit's patch
  (`patchOf`) its change against its first parent, each changed path's
  hunks (`LineHunk.ofTexts` over `DiffModel.hunks`) with their rows
  dropped. A new commit is paired `=` with the first old one not yet
  paired of equal subject, author and patch, then `!` with the first of
  equal subject; the rest are `<` and `>`. git pairs `!` by the cost of
  the diff of the two patches, under `--creation-factor`, so the two agree
  where an amended commit keeps its subject and most of its patch, and two
  commits of different subjects change different files, as in every
  property's graph. The pairs are listed in git's order (range-diff.c's
  `output`): an unpaired old commit once the old ones before it are shown,
  then the unpaired new ones, then each pair, in the new range's order. The
  text is each pair's header line as git prints it, with the model's ids.
- **`addWorktree path branch start`**: `Request.invalid?` first; a path
  that is, once `normal`, the root, a linked worktree or an `occupied`
  directory is refused (128), `'<path>' already exists`. With `start`, a
  branch that exists is refused (128), and a start that resolves to
  nothing (128); otherwise the branch is made there. Without it, a missing
  branch, or one checked out at the root or in a linked worktree, is
  refused (128). Then the linked worktree is added.
- **`removeWorktree path`**: `Request.invalid?` first; the root (128, `is a
  main working tree`), a path that is no linked worktree (128) and a dirty
  one (128, `contains modified or untracked files`) are refused; otherwise
  it is dropped, and its branch kept.

## The branches

Each write takes `Request.invalid?` first, then answers in the order git
2.56.1 refuses in, its messages git's.

- **The switch** (`switching b id`), shared by a checkout and a create
  that checks out: refused with status 1 when a path whose content differs
  between `HEAD`'s files and the target's (`changedPaths`) is `touched`,
  git's `Your local changes to the following files would be overwritten by
  checkout` with each path, or, for a path untracked on disk alone, `The
  following untracked working tree files would be overwritten by
  checkout`. Otherwise the branch checked out before, if born, goes into
  `branches` at the old `headId`, `b` is taken out of `branches`, `HEAD`
  moves to `id` (`movedTo`) when it is another commit, and `head` becomes
  `b`. A path equal in both commits keeps its index and working-tree
  changes, as git carries them.
- **`checkout`** (`checkingOut`): of `.branch b`, the checked-out born
  branch changes nothing (git's `Already on`); a name that is no local
  branch, one only a remote has among them, is refused (128, `fatal:
  invalid reference: <b>`), as `--no-guess` makes git refuse it; a branch
  checked out in a linked worktree too (128, `is already used by worktree
  at`); otherwise the switch. Of `.remote ⟨r, b⟩`: no `tracking` entry
  `<r>/<b>` (128, `fatal: invalid reference: refs/remotes/<r>/<b>`), a
  local `b` (128, `a branch named '<b>' already exists`), otherwise the
  switch to its commit and `b` made there with the upstream `(b, r, b)`; a
  refused switch makes no branch.
- **`createBranch`** (`creatingBranch`): without `checkout` (git's
  `branch`) a taken name (128) before a start that resolves to nothing
  (128, `fatal: not a valid object name`), then the branch made, with no
  upstream; with it (git's `switch -c`) the start first (128, `fatal:
  invalid reference`), then the name (128), then the switch, a refused
  one leaving no branch.
- **`renameBranch`** (`renamingBranch`): an `old` that is neither a branch
  nor the checked-out one (128, `fatal: no branch named`); an unborn
  checked-out branch renames, as git lets it; `new == old` changes
  nothing; a taken `new` (128); otherwise the name changes in `head`,
  `branches`, `upstreams`, whose entry is carried over, and `linked`.
- **`deleteBranch`** (`deletingBranch`), in branch.c's order: a branch
  checked out at the root or in a linked worktree (1, `cannot delete
  branch '<b>' used by worktree at`), forced or not; no such branch (1,
  `branch '<b>' not found`); without `force`, not `merged`
  (`Error.notMerged`); otherwise the branch and its entry of `upstreams`
  are gone. Merged (`merged`, git's `branch_merged`) is the branch's commit
  among the `ancestors` of its upstream's commit, when it has an upstream
  that is there, else of `HEAD`'s, never on an unborn `HEAD`: so a branch
  merged to its upstream and not to `HEAD` deletes without force, as git
  deletes it with a warning.
- **`setUpstream`** (`settingUpstream`): a branch that is not a born local
  branch (128, `fatal: branch '<b>' does not exist`); an upstream that is
  not there, a `tracking` entry or, for `.`, a local branch's commit (128,
  `the requested upstream branch '<ref>' does not exist`); a local branch
  as its own upstream changes nothing (git warns); otherwise the entry of
  `upstreams` is set.
- **Named gaps of the branches**: git carries a local change whose content
  equals the target's, which the model refuses; a branch name's format
  (`check-ref-format`) is left to git, and the model takes any name; and an
  upstream whose remote is gone. No property meets them.

## The stashes

Each write takes `Request.invalid?` first, then answers as git 2.56.1 does,
in its order and with its messages.

- **A stash** is an entry of `stashes`, newest first, whose id is a commit
  of `commits` with the parents `base`, the live `headId` at the save, and
  `<id>-index`, then `<id>-untracked` when untracked files were saved. Its
  files are the saved working tree; the index commit's (parent `base`) the
  saved index; the untracked commit's, which has no parent, the untracked
  files alone. So `log`, `changes`, `fileAt` and `resolve` read a stash
  with no code of their own, and a stash's review is its commit against
  its first parent. `HEAD` is not frozen by a save: `headId` and `parents`
  stay as they were, so a stash applies right after it; a later commit
  freezes `HEAD` under that same id, and the stash's parent stays
  readable.
- **`stash (.save spec)`** (`stashing`), in git's order: an unborn branch
  (128, `You do not have the initial commit yet`), even with nothing
  changed; a conflict entry (128, `<p>: needs merge`); nothing to save,
  no staged change, no unstaged change and no untracked file asked for
  (`.ok`, the repository unchanged); `index` with nothing staged (128, `No
  staged changes`); `index` with a path that has both a staged and an
  unstaged change (128, nothing saved). Otherwise the commits are made
  under a fresh id, `stash<n>`, `n` the size of `commits`, and by scope:
  `both` puts the index and every tracked working file (a path of the index
  or of `HEAD`) back to `committed`; `index` puts each staged path back to
  `HEAD` in the index and the working tree; `worktree` sets every working
  file of the index to the index's content. With `includeUntracked` the
  untracked files are dropped from the working tree. The entry goes first,
  its message `On <b>: <message>`, each run of white space in the message
  one space (`foldedSpaces`), or `WIP on <b>: <headId, 7 characters>
  <subject>` for an empty one, `b` `(no branch)` when detached
  (`stashMessage`).
- **`stashAt ref`**: the entry at `ref.index`, refused as
  `Error.staleStash` unless it is there and has `ref.id`.
- **`stash (.apply ref)`** (`applyingStash`), with `--index`'s rules and
  git's refusals, in this order: a conflict entry (128); a stash whose
  first parent is not the current `headId` (status 1); staged changes in
  the stash over an index that differs from `HEAD` (128); a path the stash
  changes, its base against its index or its working tree, that is
  `touched` (128, `Your local changes to the following files would be
  overwritten by merge`); an untracked file of the stash already on disk
  (128, `<p> already exists, no checkout`). Otherwise the index takes the
  index commit's content of each path it changes, the working tree the
  stash's of each path it changes, and the untracked files are written.
- **`stash (.pop ref)`** is an apply, then a drop; **`stash (.drop ref)`**
  takes the entry out of `stashes`, its commits kept in `commits`, as
  unreachable objects stay in git (`droppingStash`). Each takes `stashAt`
  first.
- **Named gaps of the stashes**: the abbreviation in a `WIP` line, which
  follows git's `core.abbrev`; an index-only stash of a path with both
  staged and unstaged changes, which git takes the staged hunks out of by a
  reverse patch, or saves and then fails with 128 when they overlap, where
  the model refuses with 128 and saves nothing; a stash applied onto
  another commit, which git merges or conflicts, where the model refuses
  with status 1; git's unstaging of the current index when it refuses a
  stash with staged changes; and the window between an implementation's
  read of the list and its write, which the stale guard cannot close. No
  property meets them.

The contract (`VcApiTest/Contract.lean`) is what says the model and an
implementation agree.
-/

namespace Editor.VersionControl.Model

/-- An entry of the index. -/
inductive Entry where
  /-- A file, merged, holding `content`. -/
  | file (content : String)
  /-- A conflict: the merge's base, ours and theirs, each where the index
  holds it. -/
  | conflict (base ours theirs : Option String)
  deriving DecidableEq, Repr

/-- Who wrote a commit of the model unless it says otherwise: `a`, at
2026-01-01T00:00:00Z, the writer's fixed author and time; an empty subject
is the commit's id, which the writer's message is. -/
def fixedAuthored : Authored :=
  { author := "a", time := 1767225600, subject := "" }

/-- A commit of the model's graph: its parents, its files and who wrote
it. -/
structure Commit where
  /-- Its parents' ids, the first parent first. -/
  parents : Array String := #[]
  /-- Its files, each a path and its content. -/
  files : Array (String × String)
  /-- Who wrote it, when, and its subject; an empty subject is its id. -/
  authored : Authored := fixedAuthored
  /-- Its message, as stored; empty for one that is its subject and a line
  feed, which is what the writer's messages are. A message gives the commit
  its subject. -/
  message : String := ""
  deriving DecidableEq, Repr

/-- A linked worktree. -/
structure Linked where
  /-- Its directory, beside the root: `/<name>` for the root `/r`. -/
  path : System.FilePath
  /-- Its branch, or none when it is detached at `HEAD`'s commit. -/
  branch : Option String
  /-- Whether it holds an untracked file, so that removing it is refused. -/
  dirty : Bool := false
  deriving DecidableEq, Repr

/-- A repository, as a value. -/
structure Repository where
  /-- What is checked out: a branch is unborn while `committed` is empty. -/
  head : Head := .branch "main"
  /-- `HEAD`'s files, each a path and its content; none on an unborn
  branch. -/
  committed : Array (String × String) := #[]
  /-- The index. -/
  index : Array (String × Entry) := #[]
  /-- The working tree's files. -/
  worktree : Array (String × String) := #[]
  /-- Named revisions besides `HEAD` (tags), each with its files. -/
  revisions : Array (String × Array (String × String)) := #[]
  /-- The repository's git directory. -/
  gitDir : System.FilePath := "/r/.git"
  /-- Its common git directory: the git directory, but for a linked
  worktree's. -/
  commonDir : System.FilePath := "/r/.git"
  /-- A pre-commit hook that refuses every commit, printing this: its first
  line on its standard output and the rest on its standard error. -/
  hook : Option String := none
  /-- The main worktree's directory. -/
  root : System.FilePath := "/r"
  /-- Commits besides `HEAD`'s, by id, parents before children. None names
  `HEAD`'s commit as a parent but a commit a served repository alone has, a
  child of `HEAD` on a remote. -/
  commits : Array (String × Commit) := #[]
  /-- Branches besides the checked-out one, each a name and a commit's id. -/
  branches : Array (String × String) := #[]
  /-- The parents of `HEAD`'s commit, each the id of one of `commits`. -/
  parents : Array String := #[]
  /-- `HEAD`'s commit's id; its files are `committed`. -/
  headId : String := "head"
  /-- Who wrote `HEAD`'s commit, when, and its subject: `head`, the
  writer's message, unless a commit made another. -/
  headAuthored : Authored := { fixedAuthored with subject := "head" }
  /-- `HEAD`'s message, as stored; empty for its subject and a line feed. A
  message gives `HEAD` its subject. -/
  headMessage : String := ""
  /-- Who commits, `Name <email>`: the contract config's user, who signs
  off and is a new commit's author. -/
  committer : String := "a <a@example.com>"
  /-- The linked worktrees. -/
  linked : Array Linked := #[]
  /-- Directories beside the root that hold a file and are no worktree,
  each `/<name>` for the root `/r`: git makes no worktree in one. -/
  occupied : Array System.FilePath := #[]
  /-- Each remote: its name and the key of the served repository it fetches
  from and pushes to. Two remotes may name one key. -/
  remotes : Array (String × String) := #[]
  /-- Each served repository, by key: its branches, each a name and the id
  of a commit of the graph (`commits`, or `headId`). A commit only a served
  repository has is in `commits` too ("The graph", in the module docs). -/
  served : Array (String × Array (String × String)) := #[]
  /-- Each remote-tracking branch, `<remote>/<branch>`, and its commit's
  id. -/
  tracking : Array (String × String) := #[]
  /-- Each local branch's upstream: the branch, the remote (`.` for a local
  branch) and the branch there, as `branch.<b>.remote` and
  `branch.<b>.merge` less `refs/heads/` say it. -/
  upstreams : Array (String × String × String) := #[]
  /-- The stashes, newest first, each a commit of `commits` ("The stashes",
  in the module docs). -/
  stashes : Array Stash := #[]
  deriving DecidableEq, Repr

/-- `path` with its spelling made one: no empty or `.` component, and each
`..` taking the component before it away, as git resolves a worktree's path
when the model's directories hold no link. -/
def normal (path : System.FilePath) : System.FilePath :=
  let parts :=
    (path.toString.splitOn "/").foldl
      (fun (kept : Array String) part =>
        if part.isEmpty || part == "." then kept
        else if part == ".." then kept.pop else kept.push part)
      #[]
  let joined := "/".intercalate parts.toList
  if path.isAbsolute then ⟨"/" ++ joined⟩ else ⟨joined⟩

/-- The value `entries` holds for `path`. -/
def lookup {α : Type} (entries : Array (String × α)) (path : String) : Option α :=
  (entries.find? (·.1 == path)).map (·.2)

/-- `entries` with `path` holding `value`, in place of what it held. -/
def setting {α : Type} (entries : Array (String × α)) (path : String) (value : α) :
    Array (String × α) :=
  (entries.filter (·.1 != path)).push (path, value)

/-- `entries` without `path`. -/
def without {α : Type} (entries : Array (String × α)) (path : String) : Array (String × α) :=
  entries.filter (·.1 != path)

/-- The kind of conflict whose base, ours and theirs are each there or
not. -/
def conflictOf (base ours theirs : Option String) : Conflict :=
  match base.isSome, ours.isSome, theirs.isSome with
  | true, true, true => .bothModified
  | false, true, true => .bothAdded
  | true, false, false => .bothDeleted
  | false, true, false => .addedByUs
  | false, false, true => .addedByThem
  | true, false, true => .deletedByUs
  | true, true, false => .deletedByThem
  | false, false, false => .bothDeleted

/-- How a file went from `old` to `new`, each its content where it is
there. -/
def changeOf (old new : Option String) : Option Change :=
  match old, new with
  | none, none => none
  | none, some _ => some .added
  | some _, none => some .deleted
  | some old, some new => if old == new then none else some .modified

/-- `message` as git's `--cleanup=strip` leaves it, its comment character
`#`: each line that starts with `#` dropped, each line's trailing white
space dropped, runs of empty lines made one, leading and trailing empty
lines dropped, and a final line feed; empty when it is blank. -/
def cleanedOf (message : String) : String :=
  let lines := ((message.splitOn "\n").filter (!·.startsWith "#")).map (·.trimAsciiEnd.toString)
  let kept :=
    lines.foldl
      (fun (kept : List String) line =>
        if line.isEmpty && (kept.head?.all (·.isEmpty)) then kept else line :: kept)
      []
  let kept := (kept.dropWhile (·.isEmpty)).reverse
  String.join (kept.map (· ++ "\n"))

/-- The name of `who`, `Name <email>`: what comes before ` <`. -/
def nameOf (who : String) : String :=
  (who.splitOn " <").headD who

namespace Repository

/-- Every path of `HEAD`, the index and the working tree, once, in byte
order. -/
def paths (repository : Repository) : Array String :=
  let all :=
    repository.committed.map (·.1) ++ repository.index.map (·.1) ++ repository.worktree.map (·.1)
  (all.qsort fun a b => decide (a < b)).foldl
    (fun (kept : Array String) path => if kept.back? == some path then kept else kept.push path) #[]

/-- The content the index holds for `path`, when it holds a merged file. -/
def indexed? (repository : Repository) (path : String) : Option String :=
  match lookup repository.index path with
  | some (.file content) => some content
  | _ => none

/-- The states of `path` before renames are paired: its change or conflict,
then untracked. -/
def statesOf (repository : Repository) (path : String) : Array FileStatus :=
  let tracked : Array FileStatus :=
    match lookup repository.index path with
    | some (.conflict base ours theirs) =>
      #[{ path, state := .conflicted (conflictOf base ours theirs) }]
    | some (.file content) =>
      let staged := changeOf (lookup repository.committed path) (some content)
      let unstaged := changeOf (some content) (lookup repository.worktree path)
      if staged.isSome || unstaged.isSome then #[{ path, state := .changed staged unstaged }]
      else #[]
    | none =>
      if (lookup repository.committed path).isSome then
        #[{ path, state := .changed (some .deleted) none }]
      else #[]
  let untracked : Array FileStatus :=
    if (lookup repository.index path).isNone && (lookup repository.worktree path).isSome then
      #[{ path, state := .untracked }]
    else #[]
  tracked ++ untracked

/-- `files`, in path order, with renames paired ("Renames", in the module
docs): each pair is one `renamed` entry at the new path, and the origin's
staged deletion is dropped. -/
def paired (repository : Repository) (files : Array FileStatus) : Array FileStatus :=
  let deleted := (files.filter (·.state == .changed (some .deleted) none)).map (·.path)
  let added := (files.filter fun file => file.state matches .changed (some .added) _).map (·.path)
  let pairs :=
    added.foldl
      (fun (pairs : Array (String × String)) path =>
        match repository.indexed? path with
        | some content =>
          match
            deleted.find? fun origin =>
              !pairs.any (·.2 == origin) && lookup repository.committed origin == some content with
          | some origin => pairs.push (path, origin)
          | none => pairs
        | none => pairs)
      #[]
  files.filterMap fun file =>
    if file.state == .changed (some .deleted) none && pairs.any (·.2 == file.path) then none
    else
      match pairs.find? (·.1 == file.path), file.state with
      | some (_, origin), .changed (some .added) unstaged =>
        some { file with state := .renamed origin unstaged }
      | _, _ => some file

/-- `repository` with `path` staged: the working tree's content in the
index, or the path removed from it when the working tree lacks it. -/
def stageOne (repository : Repository) (path : String) : Repository :=
  match lookup repository.worktree path with
  | some content => { repository with index := setting repository.index path (.file content) }
  | none => { repository with index := without repository.index path }

/-- `repository` with `path` unstaged: `HEAD`'s content in the index, or the
path removed from it when `HEAD` lacks it. -/
def unstageOne (repository : Repository) (path : String) : Repository :=
  match lookup repository.committed path with
  | some content => { repository with index := setting repository.index path (.file content) }
  | none => { repository with index := without repository.index path }

/-- The checked-out branch's name, if `HEAD` is on one. -/
def checkedOut (repository : Repository) : Option String :=
  match repository.head with
  | .branch name => some name
  | .detached => none

/-- The commit of the local branch `branch`: `HEAD`'s for the checked-out one
while it is born, another's its own. -/
def branchTip (repository : Repository) (branch : String) : Option String :=
  if repository.checkedOut == some branch then
    if repository.committed.isEmpty then none else some repository.headId
  else lookup repository.branches branch

/-- The checked-out branch's upstream, the remote (`.` for a local branch)
and the branch there; none when detached or it has none. -/
def upstreamOf (repository : Repository) : Option (String × String) := do
  let branch ← repository.checkedOut
  let (_, remote, merge) ← repository.upstreams.find? (·.1 == branch)
  return (remote, merge)

/-- The name of the upstream `merge` of `remote`, as git names it:
`<remote>/<merge>`, or the branch's own name for a local upstream. -/
def upstreamNameOf (remote merge : String) : String :=
  if remote == "." then merge else s!"{remote}/{merge}"

/-- The commit of the checked-out branch's upstream: its remote-tracking
branch's, or a local upstream's own; none when it is not there. -/
def upstreamTip (repository : Repository) : Option String := do
  let (remote, merge) ← repository.upstreamOf
  if remote == "." then
    repository.branchTip merge
  else
    lookup repository.tracking s!"{remote}/{merge}"

/-- The commit id `name` names ("The graph", in the module docs): `HEAD` and
the checked-out branch name `HEAD`'s commit while the branch is born, a
branch its commit, a tag itself, a remote-tracking branch its commit,
`@{upstream}` the upstream's commit (`upstreamTip`), and a commit's id
itself, `HEAD`'s among them; `none` for a name that is none of these. -/
def resolve (repository : Repository) (name : String) : Option String :=
  if name == "HEAD" || repository.checkedOut == some name then
    if repository.committed.isEmpty then none else some repository.headId
  else
    if name == "@{upstream}" then repository.upstreamTip
    else
      match lookup repository.branches name with
      | some id => some id
      | none =>
        if (lookup repository.revisions name).isSome then some name
        else
          match lookup repository.tracking name with
          | some id => some id
          | none =>
            if (lookup repository.commits name).isSome then some name
            else
              if name == repository.headId && !repository.committed.isEmpty then some name else none

/-- The files of the commit `id`: `HEAD`'s, a commit's, or a tag's. -/
def filesAt (repository : Repository) (id : String) : Option (Array (String × String)) :=
  if id == repository.headId && !repository.committed.isEmpty then some repository.committed
  else
    match lookup repository.commits id with
    | some commit => some commit.files
    | none => lookup repository.revisions id

/-- The parents of the commit `id`; a tag's commit has none. -/
def parentsOf (repository : Repository) (id : String) : Array String :=
  if id == repository.headId then repository.parents
  else ((lookup repository.commits id).map (·.parents)).getD #[]

/-- The commit `id` and its ancestors, breadth-first, the commit first, each
once. -/
def ancestors (repository : Repository) (id : String) : Array String :=
  let fuel := repository.commits.size + 2
  (List.range fuel).foldl
      (fun ((seen, frontier) : Array String × Array String) _ =>
        let next :=
          frontier.foldl
            (fun (next : Array String) at_ =>
              (repository.parentsOf at_).foldl
                (fun next parent =>
                  if seen.contains parent || next.contains parent then next else next.push parent)
                next)
            #[]
        (seen ++ next, next))
      (#[id], #[id]) |>.1

/-- How `HEAD` stands against its upstream's commit: of `HEAD`'s ancestors,
how many the upstream's lack, and the reverse, so of all commits, as git
counts them; none when `HEAD` is unborn or the upstream's commit is not
there. -/
def divergenceOf (repository : Repository) : Option Divergence := do
  if repository.committed.isEmpty then
    none
  let tip ← repository.upstreamTip
  let ours := repository.ancestors repository.headId
  let theirs := repository.ancestors tip
  return {
      ahead := (ours.filter (!theirs.contains ·)).size
      behind := (theirs.filter (!ours.contains ·)).size }

/-- The status of `repository` ("How it answers", in the module docs): its
files, and its upstream with how `HEAD` stands against it, none when
detached. -/
def status (repository : Repository) : Status :=
  { head := repository.head
    files := sorted (repository.paired (repository.paths.flatMap repository.statesOf))
    upstream :=
      repository.upstreamOf.map fun (remote, merge) =>
        { name := upstreamNameOf remote merge, remote := if remote == "." then none else some remote
          branch := merge, divergence := repository.divergenceOf } }

/-- The merge base of the commits `a` and `b`: the first of `a`'s ancestors,
breadth-first, that is also `b`'s. Where the merge base is unique, as in
every property's graph, that is git's. -/
def mergeBase (repository : Repository) (a b : String) : Option String :=
  let ofB := repository.ancestors b
  (repository.ancestors a).find? ofB.contains

/-- The files of `revision` (`fileAt`'s), through `resolve`; `none` for a
revision that is not there. -/
def filesOf (repository : Repository) (revision : String) : Option (Array (String × String)) :=
  (repository.resolve revision).bind repository.filesAt

/-- The content of `path` at `revision` ("How it answers", in the module
docs): the index's for the empty revision. -/
def fileAt (repository : Repository) (revision path : String) : Option String :=
  if revision.isEmpty then repository.indexed? path
  else (repository.filesOf revision).bind (lookup · path)

/-- What `watched` answers of `repository`: its common directory, with
`HEAD` and the index of its git directory, `packed-refs`, and `refs` as a
tree. -/
def watchedOf (repository : Repository) : Watched :=
  { directory := repository.commonDir
    paths :=
      #[repository.gitDir / "HEAD", repository.gitDir / "index",
        repository.commonDir / "packed-refs"]
    trees := #[repository.commonDir / "refs"] }

/-- `repository` with the commit `HEAD` is frozen into the graph under its
id, with its parents, who wrote it and its message, and `HEAD` given a fresh
id; nothing is frozen on an unborn branch. -/
def frozen (repository : Repository) : Repository :=
  if repository.committed.isEmpty then repository
  else
    let headId := s!"{repository.headId}-{repository.commits.size}"
    { repository with
      commits :=
        repository.commits.push
          (repository.headId,
            { parents := repository.parents, files := repository.committed
              authored := repository.headAuthored, message := repository.headMessage })
      headId }

/-- `repository` with its index committed as a commit whose subject is
`subject`: `HEAD`'s files are the index's merged files, as `git commit`
without `-a` makes them, and the commit `HEAD` was is frozen into the graph
with who wrote it and its message. -/
def commit (repository : Repository) (subject : String := "commit") : Repository :=
  let frozen :=
    if repository.committed.isEmpty then repository
    else { repository.frozen with parents := #[repository.headId] }
  { frozen with
    headAuthored := { repository.headAuthored with subject }
    headMessage := ""
    committed :=
      repository.index.filterMap fun (path, entry) =>
        match entry with
        | .file content => some (path, content)
        | .conflict .. => none }

/-- `content` with its lines `old` at row `row` replaced by `new`, when they
are there. -/
def replaceLines (content : String) (row : Nat) (old new : Array String) : Option String :=
  let lines := linesOf content
  if row + old.size ≤ lines.size && lines.extract row (row + old.size) == old then
    some (String.join (lines.extract 0 row ++ new ++ lines.extract (row + old.size)).toList)
  else none

/-- `repository` with the lines `old` at row `row` of the index's `path`
replaced by `new`, or the refusal git gives a patch that does not apply. -/
def applyLines (repository : Repository) (path : String) (row : Nat) (old new : Array String) :
    Except Error Repository :=
  match (repository.indexed? path).bind (replaceLines · row old new) with
  | some content => .ok { repository with index := setting repository.index path (.file content) }
  | none => .error (.failed (.code 1) s!"error: patch failed: {path}")

/-- The merged files of the index, sorted by path. -/
def indexFiles (repository : Repository) : Array (String × String) :=
  (repository.index.filterMap fun (path, entry) =>
        match entry with
        | .file content => some (path, content)
        | .conflict .. => none).qsort
    fun a b => decide (a.1 < b.1)

/-- The subject of a commit whose message is `message`, as git's `%s` gives
it: the first paragraph after any blank lines, each line's trailing white
space dropped, its lines joined by a space. -/
def subjectOf (message : String) : String :=
  let lines := ((message.splitOn "\n").map (·.trimAsciiEnd.toString)).dropWhile (·.isEmpty)
  " ".intercalate (lines.takeWhile (!·.isEmpty))

/-- The worktrees of `repository` (`worktrees`): the main one, then each
linked one in path order. -/
def worktreesOf (repository : Repository) : Array Worktree :=
  #[{ path := repository.root, head := repository.head }] ++
    (repository.linked.map fun linked =>
          ({  path := linked.path
              head :=
                match linked.branch with
                | some branch => .branch branch
                | none => .detached } :
            Worktree)).qsort
      fun a b => decide (a.path.toString < b.path.toString)

/-- The local branches of `repository` (`branches`): the checked-out one
while it is born, and every other, in byte order. -/
def branchNames (repository : Repository) : Array String :=
  let current :=
    match repository.checkedOut with
    | some name => if repository.committed.isEmpty then #[] else #[name]
    | none => #[]
  (current ++ repository.branches.map (·.1)).qsort fun a b => decide (a < b)

/-- Whether a branch named `name` exists: the checked-out one while it is
born, or another. -/
def hasBranch (repository : Repository) (name : String) : Bool :=
  repository.branchNames.contains name

/-- The commit id `name` names, or the refusal of a name that names none:
status 1, `<name> is not a commit`. -/
def resolved (repository : Repository) (name : String) : Except Error String :=
  match repository.resolve name with
  | some id => .ok id
  | none => .error (Error.notACommit name)

/-- Who wrote the commit `id` ("The graph", in the module docs): `HEAD`'s
`headAuthored`, a commit's `authored`, and for a tag the fixed author with
its name as its subject; a message's subject (`subjectOf`) is taken over
the one written, and an empty subject is the commit's id. -/
def authoredOf (repository : Repository) (id : String) : Authored :=
  let named (authored : Authored) (message : String) : Authored :=
    let authored :=
      if message.isEmpty then authored else { authored with subject := subjectOf message }
    if authored.subject.isEmpty then { authored with subject := id } else authored
  if id == repository.headId && !repository.committed.isEmpty then
    named repository.headAuthored repository.headMessage
  else
    match lookup repository.commits id with
    | some commit => named commit.authored commit.message
    | none => { fixedAuthored with subject := id }

/-- The message of the commit `id` ("`fullMessage`", in the module docs):
`HEAD`'s or a commit's own when it has one, else its subject and a line
feed; a tag's is its name and a line feed. -/
def messageOf (repository : Repository) (id : String) : String :=
  let stored :=
    if id == repository.headId && !repository.committed.isEmpty then repository.headMessage
    else ((lookup repository.commits id).map (·.message)).getD ""
  if stored.isEmpty then (repository.authoredOf id).subject ++ "\n" else stored

/-- How many commits a walk of the graph may take: each commit and tag
once, and `HEAD`'s. -/
def fuel (repository : Repository) : Nat :=
  repository.commits.size + repository.revisions.size + 2

/-- The log of `revision` ("`log`", in the module docs): it and its first
parents, newest first, at most `limit`, or why it is refused. -/
def logOf (repository : Repository) (revision : String) (limit : Nat) :
    Except Error (Array LogEntry) := do
  let id ← repository.resolved revision
  let (entries, _) :=
    (List.range (min limit repository.fuel)).foldl
      (fun ((entries, next) : Array LogEntry × Option String) _ =>
        match next with
        | none => (entries, none)
        | some id =>
          let parents := repository.parentsOf id
          (entries.push { id, parents, authored := repository.authoredOf id }, parents[0]?))
      (#[], some id)
  return entries

/-- `repository` with every tracked path staged as the working tree has it,
as `git commit --all` stages it: each path the index holds, merged or in
conflict, takes its working file, or is removed when the working tree lacks
it; a path the index does not hold is left out. -/
def allStaged (repository : Repository) : Repository :=
  { repository with
    index :=
      repository.index.filterMap fun (path, _) =>
        (lookup repository.worktree path).map fun content => (path, .file content) }

/-- `files` sorted by path. -/
def sortedFiles (files : Array (String × String)) : Array (String × String) :=
  files.qsort fun a b => decide (a.1 < b.1)

/-- What the commit `spec` asks for comes to in `repository` ("`commit`", in
the module docs): the repository after it, or why it is refused, in git's
order. -/
def committing (repository : Repository) (spec : CommitSpec) : Except Error Repository := do
  let amending := spec.kind matches .amend | .extend | .reword
  let born := !repository.committed.isEmpty
  if amending && !born then
    throw (.failed (.code 128) "fatal: You have nothing to amend.")
  let staged :=
    if spec.flags.all && !(spec.kind matches .reword) then repository.allStaged else repository
  if staged.index.any (·.2 matches .conflict ..) then
    throw (.failed (.code 128) "error: Committing is not possible because you have unmerged files.")
  if let some printed := repository.hook then
    unless spec.flags.noVerify do
      throw (.failed (.code 1) printed.trimAsciiEnd.toString)
  let targetSubject (target : String) : Except Error String :=
    match repository.resolve target with
    | some id => .ok (repository.authoredOf id).subject
    | none => .error (.failed (.code 128) s!"fatal: could not lookup commit '{target}'")
  let made ←
    match spec.kind with
    | .fixup target =>
      pure (some s!"fixup! {← targetSubject target}\n")
    | .squash target =>
      pure (some s!"squash! {← targetSubject target}\n")
    | _ =>
      pure none
  let tree := if spec.kind matches .reword then repository.committed else staged.indexFiles
  let base :=
    if amending then ((repository.parents[0]?).bind repository.filesAt).getD #[]
    else repository.committed
  if !spec.flags.allowEmpty && sortedFiles tree == sortedFiles base then
    throw <|
        .failed (.code 1) <|
        if amending then
          "You asked to amend the most recent commit, but doing so would make\nit empty. You can repeat your command with --allow-empty, or you can\nremove the commit entirely with \"git reset HEAD^\"."
        else "nothing to commit"
  let message ←
    match spec.kind, made with
    | _, some made =>
      pure made
    | .extend, _ =>
      pure (repository.messageOf repository.headId)
    | _, _ =>
      let cleaned := cleanedOf spec.message
      if cleaned.isEmpty then
        throw (.failed (.code 1) "Aborting commit due to empty commit message.")
      pure cleaned
  let message :=
    if spec.flags.signoff then message ++ s!"\nSigned-off-by: {repository.committer}\n" else message
  let authored : Authored :=
    if amending then
      let head := repository.authoredOf repository.headId
      { head with author := (spec.author.map nameOf).getD head.author }
    else { fixedAuthored with author := nameOf (spec.author.getD repository.committer) }
  let after := repository.frozen
  return {
      after with
      parents := if amending then repository.parents else if born then #[repository.headId] else #[]
      committed := tree
      index := if spec.kind matches .reword then repository.index else staged.index
      headAuthored := { authored with subject := subjectOf message }
      headMessage := message }

/-- The content of `path` in the commit `id`, if it has the path. -/
def contentAt (repository : Repository) (id path : String) : Option String :=
  (repository.filesAt id).bind (lookup · path)

/-- The line hunks of `old` against `new`, as rows of their lines, none
empty on both sides. -/
def rowHunks (old new : String) : Array DiffModel.Hunk :=
  (DiffModel.lineHunks (DiffModel.lines old.toUTF8) (DiffModel.lines new.toUTF8) 100000).filter
    fun hunk => hunk.oldStart != hunk.oldStop || hunk.newStart != hunk.newStop

/-- The rows of `rows` (each a line of the blamed file and its row in
`new`) that a parent whose text is `old` has unchanged, each carried to its
row in `old`, and the rows it does not have. -/
def carried (old new : String) (rows : Array (Nat × Nat)) : Array (Nat × Nat) × Array (Nat × Nat) :=
  let hunks := rowHunks old new
  rows.foldl
    (fun ((moved, kept) : Array (Nat × Nat) × Array (Nat × Nat)) (line, row) =>
      if hunks.any fun hunk => hunk.newStart ≤ row && row < hunk.newStop then
        (moved, kept.push (line, row))
      else
        let before := hunks.filter (·.newStop ≤ row)
        let shift := before.foldl (fun shift hunk => shift + (hunk.oldStop - hunk.oldStart : Nat)) 0
        let back := before.foldl (fun back hunk => back + (hunk.newStop - hunk.newStart : Nat)) 0
        (moved.push (line, row - back + shift), kept))
    (#[], #[])

/-- The commit that last changed each line of `rows` (each a line of the
blamed file and its row in the commit `id`'s `content` of `path`): each
passed to the first parent, then each other, whose file has it unchanged,
and on through that parent; the commit's own otherwise. -/
def blameRows (repository : Repository) (path : String) :
    Nat → String → String → Array (Nat × Nat) → Array (Nat × String)
  | 0, id, _, rows => rows.map fun (line, _) => (line, id)
  | fuel + 1, id, content, rows =>
    let (passed, left) :=
      (repository.parentsOf id).foldl
        (fun ((passed, left) : Array (String × String × Array (Nat × Nat)) × Array (Nat × Nat))
            parent =>
          match repository.contentAt parent path with
          | none => (passed, left)
          | some old =>
            let (moved, kept) := carried old content left
            (passed.push (parent, old, moved), kept))
        (#[], rows)
    left.map (fun (line, _) => (line, id)) ++
      passed.flatMap fun (parent, old, moved) =>
        if moved.isEmpty then #[] else repository.blameRows path fuel parent old moved

/-- The blame of `path` at `revision` ("`blame`", in the module docs): `none`
when the revision lacks the path, or why it is refused. -/
def blameOf (repository : Repository) (revision path : String) : Except Error (Option Blame) := do
  let id ← repository.resolved revision
  let some content := repository.contentAt id path | return none
  let texts := linesOf content
  let rows := (Array.range texts.size).map fun row => (row, row)
  let owners := repository.blameRows path repository.fuel id content rows
  let lines :=
    (Array.range texts.size).map fun row =>
      { id := ((owners.find? (·.1 == row)).map (·.2)).getD id
        text := (texts[row]?.getD "").dropSuffix "\n" |>.toString : BlameLine }
  let commits :=
    lines.foldl
      (fun (commits : Array (String × Authored)) line =>
        if commits.any (·.1 == line.id) then commits
        else commits.push (line.id, repository.authoredOf line.id))
      #[]
  return some { commits, lines }

/-- The commits of `base..tip`, merges left out, oldest first. -/
def rangeOf (repository : Repository) (base tip : String) : Array String :=
  let excluded := repository.ancestors base
  ((repository.ancestors tip).filter fun id =>
      !excluded.contains id && (repository.parentsOf id).size ≤ 1).reverse

/-- The change the commit `id` makes against its first parent, as range-diff
compares it: each path whose content differs, with its hunks, their rows
dropped. -/
def patchOf (repository : Repository) (id : String) : Array (String × Array LineHunk) :=
  let newFiles := (repository.filesAt id).getD #[]
  let oldFiles := (((repository.parentsOf id)[0]?).bind repository.filesAt).getD #[]
  let paths :=
    ((oldFiles.map (·.1) ++ newFiles.map (·.1)).qsort fun a b => decide (a < b)).foldl
      (fun (kept : Array String) path => if kept.back? == some path then kept else kept.push path)
      #[]
  paths.filterMap fun path =>
    let (old, new) := (lookup oldFiles path, lookup newFiles path)
    if old == new then none
    else
      let (old, new) := (old.getD "", new.getD "")
      some
        (path,
          (DiffModel.hunks old new 100000).map fun hunk =>
            { LineHunk.ofTexts .stage old new hunk with
              oldLine := 0, newLine := 0 })

/-- The header line git prints of a range-diff pair: each side's index, padded
to `width`, and the commit's id, or dashes, the mark, and the subject. -/
def rangeLine (width : Nat) (old new : Option (Nat × String)) (mark subject : String) : String :=
  let side : Option (Nat × String) → String
    | some (index, id) =>
      let number := toString index
      s!"{String.ofList (List.replicate (width - number.length) ' ')}{number}:  {(id.take 7).toString}"
    | none => s!"{String.ofList (List.replicate (width - 1) ' ')}-:  -------"
  s!"{side old} {mark} {side new} {subject}\n"

/-- The range-diff of `base..old` against `base..new` ("`rangeDiff`", in the
module docs), or why it is refused. -/
def rangeDiffOf (repository : Repository) (base old new : String) : Except Error RangeDiff := do
  let base ← repository.resolved base
  let old ← repository.resolved old
  let new ← repository.resolved new
  let olds := repository.rangeOf base old
  let news := repository.rangeOf base new
  let same (a b : String) : Bool :=
    (repository.authoredOf a).subject == (repository.authoredOf b).subject &&
      (repository.authoredOf a).author == (repository.authoredOf b).author &&
      repository.patchOf a == repository.patchOf b
  let similar (a b : String) : Bool :=
    (repository.authoredOf a).subject == (repository.authoredOf b).subject
  let pairing (matches_ : Array (Option (Nat × RangeRelation))) (relation : RangeRelation)
    (holds : String → String → Bool) : Array (Option (Nat × RangeRelation)) :=
    (Array.range news.size).foldl
      (fun matches_ j =>
        if (matches_[j]?.join).isSome then matches_
        else
          match
            (Array.range olds.size).find? fun i =>
              !matches_.any (·.any (·.1 == i)) && holds (olds[i]?.getD "") (news[j]?.getD "") with
          | some i => matches_.set! j (some (i, relation))
          | none => matches_)
      matches_
  let matches_ := pairing (pairing (Array.replicate news.size none) .same same) .changed similar
  let matched (i : Nat) : Bool := matches_.any (·.any (·.1 == i))
  let width := (toString (max olds.size news.size)).length
  let subjectOf (id : String) := (repository.authoredOf id).subject
  let at_ (ids : Array String) (index : Nat) : Option (Nat × String) :=
    ids[index]?.map (index + 1, ·)
  let (pairs, text) :=
    Id.run do
      let mut i := 0
      let mut j := 0
      let mut shown : Array Bool := Array.replicate olds.size false
      let mut pairs : Array RangePair := #[]
      let mut text := ""
      for _ in [0:olds.size + news.size + 1] do
        while i < olds.size && (shown[i]?.getD false) do
          i := i + 1
        if i ≥ olds.size && j ≥ news.size then
          break
        if i < olds.size && !matched i then
          pairs := pairs.push { old := some (i + 1), new := none, relation := .removed }
          text := text ++ rangeLine width (at_ olds i) none "<" (subjectOf (olds[i]?.getD ""))
          i := i + 1
          continue
        while j < news.size && (matches_[j]?.join).isNone do
          pairs := pairs.push { old := none, new := some (j + 1), relation := .added }
          text := text ++ rangeLine width none (at_ news j) ">" (subjectOf (news[j]?.getD ""))
          j := j + 1
        if let some (a, relation) := matches_[j]?.join then
          pairs := pairs.push { old := some (a + 1), new := some (j + 1), relation }
          let mark := if relation == .same then "=" else "!"
          text :=
            text ++ rangeLine width (at_ olds a) (at_ news j) mark (subjectOf (news[j]?.getD ""))
          shown := shown.set! a true
          j := j + 1
      return (pairs, text)
  return { pairs, text }

/-- The change of `revision` against its merge base with `against`
("`changes`", in the module docs), or why it is refused. -/
def changesOf (repository : Repository) (revision against : String) : Except Error Changes := do
  let resolved := repository.resolved
  let new ← resolved revision
  let base ←
    if against.isEmpty then
      pure ""
    else
      let old ← resolved against
      let some base :=
        repository.mergeBase new
          old | throw (.failed (.code 1) s!"{revision} and {against} have no merge base")
      pure base
  let oldFiles := if base.isEmpty then #[] else (repository.filesAt base).getD #[]
  let newFiles := (repository.filesAt new).getD #[]
  let paths :=
    ((oldFiles.map (·.1) ++ newFiles.map (·.1)).qsort fun a b => decide (a < b)).foldl
      (fun (kept : Array String) path => if kept.back? == some path then kept else kept.push path)
      #[]
  return {
      base, tip := new
      files :=
        paths.filterMap fun path =>
          let (old, new) := (lookup oldFiles path, lookup newFiles path)
          if old == new then none else some { path, old, new } }

/-- Where the branch `branch` is checked out, if it is: the root or a linked
worktree's directory. -/
def checkedOutAt (repository : Repository) (branch : String) : Option System.FilePath :=
  if repository.checkedOut == some branch then some repository.root
  else (repository.linked.find? (·.branch == some branch)).map (·.path)

/-- `repository` with a worktree added at `path` ("`addWorktree`", in the
module docs), or why it is refused, as git refuses it. The path `spelled`
is taken as git takes it, made `normal`: a trailing separator or a `..`
names the directory it would on disk. -/
def addingWorktree (repository : Repository) (spelled : System.FilePath) (branch : String)
    (start : Option String) : Except Error Repository := do
  let path := normal spelled
  if
      path == repository.root || repository.linked.any (·.path == path) ||
        repository.occupied.contains path then
    throw (.failed (.code 128) s!"fatal: '{spelled}' already exists")
  match start with
  | some start =>
    if repository.hasBranch branch then
      throw (.failed (.code 128) s!"fatal: a branch named '{branch}' already exists")
    let some id :=
      repository.resolve start | throw (.failed (.code 128) s!"fatal: invalid reference: {start}")
    return { repository with
        branches := repository.branches.push (branch, id)
        linked := repository.linked.push { path, branch := some branch } }
  | none =>
    if !repository.hasBranch branch then
      throw (.failed (.code 128) s!"fatal: invalid reference: {branch}")
    if let some at_ := repository.checkedOutAt branch then
      throw (.failed (.code 128) s!"fatal: '{branch}' is already used by worktree at '{at_}'")
    return { repository with linked := repository.linked.push { path, branch := some branch } }

/-- `repository` with the linked worktree at `path` removed
("`removeWorktree`", in the module docs), or why it is refused, as git
refuses it. -/
def removingWorktree (repository : Repository) (path : System.FilePath) : Except Error Repository :=
  do
  if path == repository.root then
    throw (.failed (.code 128) s!"fatal: '{path}' is a main working tree")
  let some linked :=
    repository.linked.find?
      (·.path == path) | throw (.failed (.code 128) s!"fatal: '{path}' is not a working tree")
  if linked.dirty then
    throw
        (.failed (.code 128)
          s!"fatal: '{path}' contains modified or untracked files, use --force to delete it")
  return { repository with linked := repository.linked.filter (·.path != path) }

/-- The rows a discarded hunk is looked for at in a text of `size` lines,
nearest first, as `git apply` looks (apply.c's `find_pos`): `row`, clamped
to `size`, then the row below, the row above, two below, two above, and on
over the rows on one side once the other's are spent. -/
def nearest (row size : Nat) : Array Nat :=
  let start := min row size
  let rank (at_ : Nat) : Nat :=
    if at_ ≥ start then 2 * (at_ - start) - (if at_ == start then 0 else 1) else 2 * (start - at_)
  (Array.range (size + 1)).qsort fun a b => rank a < rank b

/-- `repository` with the reverse of `hunk` applied to the working file of
`path` ("How it answers", in the module docs): its lines `before ++ added ++
after` become `before ++ removed ++ after` where they are found first among
the rows `nearest` its row `newLine`, those of a hunk whose context starts at
row 0 only at the start and those of one with no context after only at the
end; or the refusal git gives a patch that does not apply. -/
def discardLines (repository : Repository) (path : String) (hunk : LineHunk) :
    Except Error Repository :=
  match lookup repository.worktree path with
  | none => .error (.failed (.code 1) s!"error: {path}: No such file or directory")
  | some content =>
    let lines := linesOf content
    let preimage := hunk.before ++ hunk.added ++ hunk.after
    -- git's `match_beginning`: the patch's `+` start, which reversing makes
    -- the side it looks for, is 0 or 1.
    let start := if preimage.isEmpty then hunk.newLine else hunk.newLine + 1
    let fits (at_ : Nat) : Bool :=
      at_ + preimage.size ≤ lines.size && lines.extract at_ (at_ + preimage.size) == preimage &&
        (start > 1 || at_ == 0) &&
        (!hunk.after.isEmpty || at_ + preimage.size == lines.size)
    match (nearest hunk.newLine lines.size).find? fits with
    | some at_ =>
      let restored :=
        lines.extract 0 at_ ++ hunk.before ++ hunk.removed ++ hunk.after ++
          lines.extract (at_ + preimage.size)
      .ok
        { repository with
          worktree := setting repository.worktree path (String.join restored.toList) }
    | none => .error (.failed (.code 1) s!"error: patch failed: {path}")

/-- `repository` with the working file of each of `paths` restored from the
index's merged entry ("How it answers", in the module docs), and, as git
answers, the refusal of the first path the index lacks or holds in conflict,
the others restored all the same. -/
def restoring (repository : Repository) (paths : Array String) : Except Error Unit × Repository :=
  let after :=
    paths.foldl
      (fun (after : Repository) path =>
        match after.indexed? path with
        | some content => { after with worktree := setting after.worktree path content }
        | none => after)
      repository
  let refusal :=
    paths.findSome? fun path =>
      match lookup repository.index path with
      | some (.file _) => none
      | some (.conflict ..) => some s!"git checkout-index: {path} is unmerged"
      | none => some s!"git checkout-index: {path} is not in the cache"
  match refusal with
  | some message => (.error (.failed (.code 1) message), after)
  | none => (.ok (), after)

/-- `repository` with each of `paths` that the index does not hold deleted
from the working tree ("How it answers", in the module docs). -/
def cleaning (repository : Repository) (paths : Array String) : Repository :=
  { repository with
    worktree :=
      repository.worktree.filter fun (path, _) =>
        !(paths.contains path && (lookup repository.index path).isNone) }

/-- The remotes of `repository` (`remotes`): each in byte order, its branches
the remote-tracking branches under `<name>/` that no longer remote name
takes, `HEAD` left out, sorted. -/
def remotesOf (repository : Repository) : Array Remote :=
  let names := (repository.remotes.map (·.1)).qsort fun a b => decide (a < b)
  let ownerOf (tracked : String) : Option String :=
    (names.filter fun name => tracked.startsWith (name ++ "/")).foldl
      (fun (best : Option String) name =>
        match best with
        | some kept => if name.length > kept.length then some name else some kept
        | none => some name)
      none
  names.map fun name =>
    { name
      branches :=
        ((repository.tracking.filterMap fun (tracked, _) =>
              if ownerOf tracked == some name then
                  let branch := (tracked.drop (name.length + 1)).toString
                  if branch == "HEAD" then none else some branch
              else none).qsort
          fun a b => decide (a < b)) }

/-- The log range `base..tip` ("`logRange`", in the module docs): `tip` and
its first parents while they are not ancestors of `base`, newest first, at
most `limit`, or why it is refused. -/
def logRangeOf (repository : Repository) (base tip : String) (limit : Nat) :
    Except Error (Array LogEntry) := do
  let base ← repository.resolved base
  let entries ← repository.logOf tip limit
  let excluded := repository.ancestors base
  return entries.toList.takeWhile (fun entry => !excluded.contains entry.id) |>.toArray

/-- The served repository the remote `remote` names: its branches; none for
a remote that is not there. -/
def servedOf (repository : Repository) (remote : String) : Option (Array (String × String)) := do
  let key ← lookup repository.remotes remote
  return (lookup repository.served key).getD #[]

/-- The refusal of a remote that is not there, as git refuses a fetch or a
push of one: status 128. -/
def unknownRemote (remote : String) : Error :=
  .failed (.code 128) s!"fatal: '{remote}' does not appear to be a git repository"

/-- `repository` with the remote `remote` fetched ("`fetch`", in the module
docs): each of its served repository's branches made its remote-tracking
branch `<remote>/<branch>`; or the refusal of a remote that is not there. -/
def fetching (repository : Repository) (remote : String) : Except Error Repository := do
  let some branches := repository.servedOf remote | throw (unknownRemote remote)
  return { repository with
      tracking :=
        branches.foldl (fun tracking (branch, id) => setting tracking s!"{remote}/{branch}" id)
          repository.tracking }

/-- `repository` with every remote fetched, in turn. -/
def fetchingAll (repository : Repository) : Repository :=
  repository.remotes.foldl
    (fun (after : Repository) (remote, _) => (after.fetching remote).toOption.getD after) repository

/-- The refusal of a pull or a push to the upstream of the checked-out
branch, in the order git meets them, or the branch, its upstream's remote
and branch: detached (128), unborn (128) and with no upstream (128). -/
def upstreamFor (repository : Repository) : Except Error (String × String × String) := do
  let some branch :=
    repository.checkedOut | throw (.failed (.code 128) "fatal: You are not currently on a branch.")
  if repository.committed.isEmpty then
    throw (.failed (.code 128) s!"fatal: {branch} has no commit yet")
  let some (remote, merge) :=
    repository.upstreamOf | throw (.failed (.code 128) s!"fatal: The current branch {branch} has no upstream branch.")
  return (branch, remote, merge)

/-- Whether a path git's merge would change to a new content is changed in
the index or the working tree, or is untracked on disk where it would
write. -/
def touched (repository : Repository) (path : String) : Bool :=
  let committed := lookup repository.committed path
  match lookup repository.index path with
  | some (.file content) =>
    committed != some content || lookup repository.worktree path != some content
  | some (.conflict ..) => true
  | none => committed.isSome || (lookup repository.worktree path).isSome

/-- Every path whose content differs between `old` and `new`, in byte
order. -/
def changedPaths (old new : Array (String × String)) : Array String :=
  ((old.map (·.1) ++ new.map (·.1)).qsort fun a b => decide (a < b)).foldl
      (fun (kept : Array String) path => if kept.back? == some path then kept else kept.push path)
      #[] |>.filter
    fun path => lookup old path != lookup new path

/-- `entries` with `path` holding what `make` makes of its content in `files`,
or without it when `files` lacks it. -/
def placing {α : Type} (files : Array (String × String)) (entries : Array (String × α))
    (path : String) (make : String → α) : Array (String × α) :=
  match lookup files path with
  | some content => setting entries path (make content)
  | none => without entries path

/-- `repository` with `HEAD` made the commit whose parents, files, author
and message are given under `id`, the commit `HEAD` was frozen into the
graph first, and each path whose content differs between the old `HEAD` and
the new taking the new content, or removed, in the index and the working
tree. -/
def movedTo (repository : Repository) (id : String) (commit : Commit) : Repository :=
  let after := repository.frozen
  let paths := changedPaths repository.committed commit.files
  { after with
    headId := id
    parents := commit.parents
    committed := commit.files
    headAuthored := commit.authored
    headMessage := commit.message
    commits := without after.commits id
    index := paths.foldl (fun index path => placing commit.files index path Entry.file) after.index
    worktree :=
      paths.foldl (fun worktree path => placing commit.files worktree path fun content => content)
        after.worktree }

/-- `repository` fast-forwarded to the commit `target` ("`pull`", in the
module docs), or the refusal git gives when a path the merge changes is
changed in the index or the working tree: status 1. -/
def fastForwarded (repository : Repository) (target : String) : Except Error Repository := do
  let some commit := lookup repository.commits target | return repository
  let blocked := (changedPaths repository.committed commit.files).filter repository.touched
  unless blocked.isEmpty do
    throw <|
        .failed (.code 1) <|
        "error: Your local changes to the following files would be overwritten by merge:\n" ++
          String.join (blocked.toList.map (s!"\t{·}\n"))
  return repository.movedTo target commit

/-- `repository` with `HEAD`'s first-parent commits since its merge base with
`target` replayed onto `target` ("`pull`", in the module docs): each
commit's change against its first parent applied to the files so far, under
a fresh id, `<id>-rebased`, its author and message kept, the last made
`HEAD`; or a refusal with status 1 when a path it changes is not as its
first parent had it, a conflict, which is a named gap. -/
def rebased (repository : Repository) (target : String) : Except Error Repository := do
  let some targetFiles := repository.filesAt target | return repository
  let entries ← repository.logRangeOf target repository.headId repository.fuel
  let replayed := entries.reverse.filter (·.parents.size ≤ 1)
  let mut files := targetFiles
  let mut parent := target
  let mut made : Array (String × Commit) := #[]
  for entry in replayed do
    let own := (repository.filesAt entry.id).getD #[]
    let before := ((entry.parents[0]?).bind repository.filesAt).getD #[]
    for path in changedPaths before own do
      if lookup files path != lookup before path then
        throw (.failed (.code 1) s!"error: could not apply {entry.id}... {path}")
      files :=
        match lookup own path with
        | some content => setting files path content
        | none => without files path
    let id := s!"{entry.id}-rebased"
    let message :=
      if entry.id == repository.headId then repository.headMessage
      else ((lookup repository.commits entry.id).map (·.message)).getD ""
    made :=
      made.push
        (id,
          { parents := #[parent], files := sortedFiles files
            authored := repository.authoredOf entry.id, message })
    parent := id
  let some (last, head) := made.back? | return repository
  let after := { repository with commits := repository.commits ++ made.pop }
  return after.movedTo last head

/-- What the pull `spec` asks for comes to in `repository` ("`pull`", in the
module docs): the reply and the repository after it, the fetched one on the
refusals after the fetch. -/
def pulling (repository : Repository) (spec : PullSpec) : Except Error Unit × Repository :=
  match repository.upstreamFor with
  | .error error => (.error error, repository)
  | .ok (_, remote, merge) =>
    let dirty := repository.status.files.filter (·.state != .untracked)
    if spec.rebase && !dirty.isEmpty then
      let unstaged :=
        dirty.any fun file => file.state matches .changed _ (some _) | .renamed _ (some _)
      let message :=
        if unstaged then "error: cannot pull with rebase: You have unstaged changes."
        else "error: cannot pull with rebase: Your index contains uncommitted changes."
      (.error (.failed (.code 128) message), repository)
    else
      let fetched : Except Error (Repository × String) :=
        if remote == "." then
          match repository.branchTip merge with
          | some id => .ok (repository, id)
          | none =>
            .error (.failed (.code 1) s!"fatal: couldn't find remote ref refs/heads/{merge}")
        else
          match repository.servedOf remote with
          | none => .error (unknownRemote remote)
          | some branches =>
            match lookup branches merge with
            | none =>
              .error (.failed (.code 1) s!"fatal: couldn't find remote ref refs/heads/{merge}")
            | some id =>
              .ok
                ({ repository with
                    tracking := setting repository.tracking s!"{remote}/{merge}" id },
                  id)
      match fetched with
      | .error error => (.error error, repository)
      | .ok (fetched, target) =>
        let head := repository.headId
        if (fetched.ancestors head).contains target then (.ok (), fetched)
        else
          let result :=
            if (fetched.ancestors target).contains head then fetched.fastForwarded target
            else
              if spec.rebase then fetched.rebased target
              else .error (.failed (.code 128) "fatal: Not possible to fast-forward, aborting.")
          match result with
          | .ok after => (.ok (), after)
          | .error error => (.error error, fetched)

/-- What the push `spec` asks for comes to in `repository` ("`push`", in the
module docs): the repository after it, or why it is refused, in git's
order. -/
def pushing (repository : Repository) (spec : PushSpec) : Except Error Repository := do
  let (branch, remote, merge) ←
    match spec.target with
    | none =>
      repository.upstreamFor
    | some target =>
      do
        let some branch :=
          repository.checkedOut | throw (.failed (.code 128) "fatal: You are not currently on a branch.")
        if target.remote != "." && (repository.servedOf target.remote).isNone then
          throw (unknownRemote target.remote)
        if repository.committed.isEmpty then
          throw (.failed (.code 1) s!"error: src refspec refs/heads/{branch} does not match any")
        pure (branch, target.remote, target.branch)
  let new := repository.headId
  let upstreamSet (after : Repository) : Repository :=
    if spec.setUpstream then
      { after with
        upstreams := (after.upstreams.filter (·.1 != branch)).push (branch, remote, merge) }
    else after
  let rejected (why : String) : Error :=
    .failed (.code 1) s!" ! [rejected]        {branch} -> {merge} ({why})"
  if remote == "." then
    let old := repository.branchTip merge
    if let some old := old then
      unless (repository.ancestors new).contains old || spec.forceWithLease do
        throw (rejected "non-fast-forward")
    return upstreamSet { repository with branches := setting repository.branches merge new }
  let some branches := repository.servedOf remote | throw (unknownRemote remote)
  let key := (lookup repository.remotes remote).getD remote
  let tracked := s!"{remote}/{merge}"
  let old := lookup branches merge
  if old != some new then
    if spec.forceWithLease then
      if old != lookup repository.tracking tracked then
        throw (rejected "stale info")
    else
      if let some old := old then
        unless (repository.ancestors new).contains old do
          throw (rejected "non-fast-forward")
  return upstreamSet
      { repository with
        served := setting repository.served key (setting branches merge new)
        tracking := setting repository.tracking tracked new }

/-- The branches of `repository` (`branches`): each local branch of
`branchNames`, with its entry of `upstreams`, and the remotes
(`remotesOf`). -/
def branchesOf (repository : Repository) : Branches :=
  { locals :=
      repository.branchNames.map fun name =>
        { name
          upstream :=
            (repository.upstreams.find? (·.1 == name)).map fun (_, remote, branch) =>
              { remote, branch } }
    remotes := repository.remotesOf }

/-- `repository` with `branch` checked out at the commit `id` ("The
branches", in the module docs), or git's refusal of a checkout that would
overwrite a local change, or an untracked file, with status 1: the branch
checked out before kept at its commit, `branch` taken out of `branches`,
and `HEAD` moved to `id` (`movedTo`) when it is another commit, each path
equal in both commits keeping its changes. -/
def switching (repository : Repository) (branch id : String) : Except Error Repository := do
  let files := (repository.filesAt id).getD #[]
  let changed := changedPaths repository.committed files
  let untracked (path : String) : Bool :=
    (lookup repository.index path).isNone && (lookup repository.committed path).isNone
  let blocked := changed.filter repository.touched
  let listed (paths : Array String) : String := String.join (paths.toList.map (s!"\t{·}\n"))
  let local_ := blocked.filter (!untracked ·)
  unless local_.isEmpty do
    throw <|
        .failed (.code 1) <|
        "error: Your local changes to the following files would be overwritten by checkout:\n" ++
          listed local_ ++
          "Please commit your changes or stash them before you switch branches.\nAborting"
  unless blocked.isEmpty do
    throw <|
        .failed (.code 1) <|
        "error: The following untracked working tree files would be overwritten by checkout:\n" ++
          listed blocked ++
          "Please move or remove them before you switch branches.\nAborting"
  let kept :=
    match repository.checkedOut with
    | some old =>
      if repository.committed.isEmpty then repository.branches
      else setting repository.branches old repository.headId
    | none => repository.branches
  let moved :=
    if id == repository.headId && !repository.committed.isEmpty then repository
    else
      let commit :=
        (lookup repository.commits id).getD { files, authored := repository.authoredOf id }
      repository.movedTo id commit
  return { moved with
      head := .branch branch, branches := without kept branch }

/-- `repository` with `target` checked out ("The branches", in the module
docs), or why it is refused, as `git switch --no-guess` and `git switch
--track -c` refuse it. -/
def checkingOut (repository : Repository) : CheckoutTarget → Except Error Repository
  | .branch branch => do
    if repository.checkedOut == some branch && !repository.committed.isEmpty then
      return repository
    if !repository.hasBranch branch then
      throw (.failed (.code 128) s!"fatal: invalid reference: {branch}")
    if let some linked := repository.linked.find? (·.branch == some branch) then
      throw
          (.failed (.code 128) s!"fatal: '{branch}' is already used by worktree at '{linked.path}'")
    repository.switching branch ((lookup repository.branches branch).getD "")
  | .remote target => do
    let some id :=
      lookup repository.tracking
        s!"{target.remote}/{target.branch}" | throw (.failed (.code 128) s!"fatal: invalid reference: refs/remotes/{target.remote}/{target.branch}")
    if repository.hasBranch target.branch then
      throw (.failed (.code 128) s!"fatal: a branch named '{target.branch}' already exists")
    let after ← repository.switching target.branch id
    return { after with
        upstreams :=
          (after.upstreams.filter (·.1 != target.branch)).push
            (target.branch, target.remote, target.branch) }

/-- `repository` with the branch `spec` asks for made ("The branches", in
the module docs), or why it is refused, in the order of git's two commands:
`git branch` refuses a taken name before a start that is not there, `git
switch -c` the start first. -/
def creatingBranch (repository : Repository) (spec : BranchSpec) : Except Error Repository := do
  let taken := repository.hasBranch spec.name
  let takenError : Error :=
    .failed (.code 128) s!"fatal: a branch named '{spec.name}' already exists"
  if spec.checkout then
    let some id :=
      repository.resolve
        spec.start | throw (.failed (.code 128) s!"fatal: invalid reference: {spec.start}")
    if taken then
      throw takenError
    repository.switching spec.name id
  else
    if taken then
      throw takenError
    let some id :=
      repository.resolve
        spec.start | throw (.failed (.code 128) s!"fatal: not a valid object name: '{spec.start}'")
    return { repository with branches := repository.branches.push (spec.name, id) }

/-- `repository` with the local branch `old` renamed `new` ("The branches",
in the module docs), its upstream carried over, or why it is refused. -/
def renamingBranch (repository : Repository) (old new : String) : Except Error Repository := do
  if !repository.hasBranch old && repository.checkedOut != some old then
    throw (.failed (.code 128) s!"fatal: no branch named '{old}'")
  if new == old then
    return repository
  if repository.hasBranch new then
    throw (.failed (.code 128) s!"fatal: a branch named '{new}' already exists")
  let renamed (name : String) : String := if name == old then new else name
  return {
      repository with
      head := if repository.checkedOut == some old then .branch new else repository.head
      branches := repository.branches.map fun (name, id) => (renamed name, id)
      upstreams :=
        repository.upstreams.map fun (name, remote, merge) => (renamed name, remote, merge)
      linked :=
        repository.linked.map fun linked => { linked with branch := linked.branch.map renamed } }

/-- Whether the local branch `branch` is fully merged, as git's
`branch_merged` decides it: its commit is among the ancestors of its
upstream's commit, when it has an upstream that is there, else of `HEAD`'s;
never when `HEAD` is unborn. -/
def merged (repository : Repository) (branch : String) : Bool :=
  let upstream : Option String := do
    let (_, remote, merge) ← repository.upstreams.find? (·.1 == branch)
    if remote == "." then
      repository.branchTip merge
    else
      lookup repository.tracking s!"{remote}/{merge}"
  let reference :=
    upstream <|> if repository.committed.isEmpty then none else some repository.headId
  match reference, repository.branchTip branch with
  | some reference, some tip => (repository.ancestors reference).contains tip
  | _, _ => false

/-- `repository` with the local branch `spec` names deleted, its upstream
with it ("The branches", in the module docs), or why it is refused, in git's
order. -/
def deletingBranch (repository : Repository) (spec : DeleteSpec) : Except Error Repository := do
  let branch := spec.name
  if let some at_ := repository.checkedOutAt branch then
    throw (.failed (.code 1) s!"error: cannot delete branch '{branch}' used by worktree at '{at_}'")
  if !repository.hasBranch branch then
    throw (.failed (.code 1) s!"error: branch '{branch}' not found")
  if !spec.force && !repository.merged branch then
    throw (.notMerged branch s!"error: the branch '{branch}' is not fully merged")
  return { repository with
      branches := without repository.branches branch
      upstreams := repository.upstreams.filter (·.1 != branch) }

/-- `repository` with `upstream` made the local branch `branch`'s upstream
("The branches", in the module docs), or why it is refused. -/
def settingUpstream (repository : Repository) (branch : String) (upstream : RemoteBranch) :
    Except Error Repository := do
  if (repository.branchTip branch).isNone then
    throw (.failed (.code 128) s!"fatal: branch '{branch}' does not exist")
  let (ref, there) :=
    if upstream.remote == "." then
      (s!"refs/heads/{upstream.branch}", (repository.branchTip upstream.branch).isSome)
    else
      (s!"refs/remotes/{upstream.remote}/{upstream.branch}",
        (lookup repository.tracking s!"{upstream.remote}/{upstream.branch}").isSome)
  if !there then
    throw (.failed (.code 128) s!"fatal: the requested upstream branch '{ref}' does not exist")
  if upstream.remote == "." && upstream.branch == branch then
    return repository
  return { repository with
      upstreams :=
        (repository.upstreams.filter (·.1 != branch)).push
          (branch, upstream.remote, upstream.branch) }

/-! ## The stashes -/

/-- `message` with each run of white space one space and none at either end,
as git's reflog keeps a stash's message. -/
def foldedSpaces (message : String) : String :=
  (message.toList.foldl
      (fun ((out, space) : String × Bool) character =>
        if character.isWhitespace then (out, true)
        else ((if space && !out.isEmpty then out.push ' ' else out).push character, false))
      ("", false)).1

/-- The branch a stash's message names: the checked-out one, or `(no branch)`
when detached. -/
def stashBranch (repository : Repository) : String :=
  repository.checkedOut.getD "(no branch)"

/-- What git says of `HEAD` in a stash's messages: its id's first 7
characters and its subject. -/
def stashHead (repository : Repository) : String :=
  s!"{(repository.headId.take 7).toString} {(repository.authoredOf repository.headId).subject}"

/-- The message a stash saved with `message` is listed with ("The stashes",
in the module docs): `On <b>: <message folded>`, or `WIP on <b>: <head>` for
an empty one. -/
def stashMessage (repository : Repository) (message : String) : String :=
  match foldedSpaces message with
  | "" => s!"WIP on {repository.stashBranch}: {repository.stashHead}"
  | folded => s!"On {repository.stashBranch}: {folded}"

/-- The paths whose index content differs from `HEAD`'s, a conflict
aside. -/
def stagedPaths (repository : Repository) : Array String :=
  repository.paths.filter fun path =>
    !(lookup repository.index path matches some (.conflict ..)) &&
      lookup repository.committed path != repository.indexed? path

/-- The paths the index holds whose working file differs from it. -/
def unstagedPaths (repository : Repository) : Array String :=
  repository.paths.filter fun path =>
    (repository.indexed? path).isSome && repository.indexed? path != lookup repository.worktree path

/-- The working tree's files the index does not hold, sorted. -/
def untrackedFiles (repository : Repository) : Array (String × String) :=
  sortedFiles (repository.worktree.filter fun (path, _) => (lookup repository.index path).isNone)

/-- `repository` with a stash saved as `spec` asks ("The stashes", in the
module docs), or why it is refused, in git's order. -/
def stashing (repository : Repository) (spec : StashSpec) : Except Error Repository := do
  if let some detail := (Request.stash (.save spec)).invalid? then
    throw (.invalid detail)
  if repository.committed.isEmpty then
    throw (.failed (.code 128) "You do not have the initial commit yet")
  if let some (path, _) := repository.index.find? (·.2 matches .conflict ..) then
    throw (.failed (.code 128) s!"{path}: needs merge")
  let staged := repository.stagedPaths
  let unstaged := repository.unstagedPaths
  let untracked := if spec.includeUntracked then repository.untrackedFiles else #[]
  if staged.isEmpty && unstaged.isEmpty && untracked.isEmpty then
    return repository
  if spec.scope == .index then
    if staged.isEmpty then
      throw (.failed (.code 128) "No staged changes")
    if let some path := staged.find? unstaged.contains then
      throw
          (.failed (.code 128)
            s!"error: {path} has staged and unstaged changes, which the model stashes no index of alone")
  let id := s!"stash{repository.commits.size}"
  let base := repository.headId
  let listed := repository.stashMessage spec.message
  let indexFiles := repository.indexFiles
  let saved :=
    if spec.scope == .index then indexFiles
    else
      sortedFiles
        (repository.index.filterMap fun (path, _) =>
          (lookup repository.worktree path).map (path, ·))
  let subject (what : String) : Authored :=
    { fixedAuthored with subject := s!"{what} on {repository.stashBranch}: {repository.stashHead}" }
  let untrackedCommits : Array (String × Commit) :=
    if untracked.isEmpty then #[]
    else #[(s!"{id}-untracked", { files := untracked, authored := subject "untracked files" })]
  let made : Array (String × Commit) :=
    #[(s!"{id}-index", { parents := #[base], files := indexFiles, authored := subject "index" })] ++
      untrackedCommits ++
      #[(id,
          { parents := #[base, s!"{id}-index"] ++ untrackedCommits.map (·.1), files := saved
            authored := { fixedAuthored with subject := listed } })]
  let after :=
    { repository with
      commits := repository.commits ++ made
      stashes := #[({ id, message := listed } : Stash)] ++ repository.stashes }
  let toHead (files : Array (String × String)) (paths : Array String) :=
    paths.foldl (fun files path => placing repository.committed files path fun content => content)
      files
  let after : Repository :=
    match spec.scope with
    | .both =>
      let tracked := repository.index.map (·.1) ++ repository.committed.map (·.1)
      { after with
        index := repository.committed.map fun (path, content) => (path, Entry.file content)
        worktree := toHead after.worktree tracked }
    | .index =>
      { after with
        index :=
          staged.foldl (fun index path => placing repository.committed index path Entry.file)
            after.index
        worktree := toHead after.worktree staged }
    | .worktree =>
      { after with
        worktree :=
          repository.index.foldl
            (fun worktree (path, entry) =>
              match entry with
              | .file content => setting worktree path content
              | .conflict .. => worktree)
            after.worktree }
  return { after with
      worktree := after.worktree.filter fun (path, _) => !untracked.any (·.1 == path) }

/-- The stash `ref` names ("The stashes", in the module docs): the entry at
its place, or `staleStash` when that is another or there is none. -/
def stashAt (repository : Repository) (ref : StashRef) : Except Error Stash :=
  match repository.stashes[ref.index]? with
  | some stash => if stash.id == ref.id then .ok stash else .error (.staleStash ref.index ref.id)
  | none => .error (.staleStash ref.index ref.id)

/-- `repository` with the stash `stash` applied as git's `stash apply
--index` applies it ("The stashes", in the module docs), or why it is
refused, in git's order. -/
def applyingStash (repository : Repository) (stash : Stash) : Except Error Repository := do
  if let some (path, _) := repository.index.find? (·.2 matches .conflict ..) then
    throw (.failed (.code 128) s!"error: {path}: needs merge")
  let some commit :=
    lookup repository.commits
      stash.id | throw (.failed (.code 128) s!"error: {stash.id} is not a stash")
  let base := commit.parents[0]?.getD ""
  if base != repository.headId then
    throw (.failed (.code 1) s!"error: the model applies {stash.id} only onto {base}")
  let baseFiles := repository.committed
  let indexFiles :=
    ((commit.parents[1]?.bind (lookup repository.commits ·)).map (·.files)).getD baseFiles
  let untracked := ((commit.parents[2]?.bind (lookup repository.commits ·)).map (·.files)).getD #[]
  let staged := changedPaths baseFiles indexFiles
  let changed := changedPaths baseFiles commit.files
  if !staged.isEmpty && !repository.stagedPaths.isEmpty then
    throw (.failed (.code 128) "error: Conflicts in index. Try without --index.")
  let blocked := (changed ++ staged.filter (!changed.contains ·)).filter repository.touched
  unless blocked.isEmpty do
    throw <|
        .failed (.code 128) <|
        "error: Your local changes to the following files would be overwritten by merge:\n" ++
          String.join (blocked.toList.map (s!"\t{·}\n"))
  if let some (path, _) :=
      untracked.find? fun (path, _) => (lookup repository.worktree path).isSome then
    throw (.failed (.code 128) s!"{path} already exists, no checkout")
  return {
      repository with
      index :=
        staged.foldl (fun index path => placing indexFiles index path Entry.file) repository.index
      worktree :=
        untracked.foldl (fun worktree (path, content) => setting worktree path content)
          (changed.foldl
            (fun worktree path => placing commit.files worktree path fun content => content)
            repository.worktree) }

/-- `repository` without the stash at `index`; its commits stay in
`commits`, as unreachable objects stay in git. -/
def droppingStash (repository : Repository) (index : Nat) : Repository :=
  { repository with stashes := repository.stashes.eraseIdxIfInBounds index }

end Repository

/-- The model's answer to `request` in `repository`, and the repository
after it ("How it answers", in the module docs). -/
def handle : (request : Request) → Repository → request.Reply × Repository
  | .status, repository => (.ok repository.status, repository)
  | .stage paths, repository =>
    match
      paths.find? fun path =>
        (lookup repository.index path).isNone && (lookup repository.worktree path).isNone with
    | some path =>
      (.error (.failed (.code 128) s!"fatal: pathspec '{path}' did not match any files\n"),
        repository)
    | none => (.ok (), paths.foldl Repository.stageOne repository)
  | .unstage paths, repository => (.ok (), paths.foldl Repository.unstageOne repository)
  | .fileAt revision path, repository => (.ok (repository.fileAt revision path), repository)
  | .watched, repository => (.ok repository.watchedOf, repository)
  | .stageHunk path hunk, repository =>
    match
      repository.applyLines path hunk.oldLine (hunk.before ++ hunk.removed ++ hunk.after)
        (hunk.before ++ hunk.added ++ hunk.after) with
    | .ok after => (.ok (), after)
    | .error error => (.error error, repository)
  | .unstageHunk path hunk, repository =>
    match
      repository.applyLines path hunk.newLine (hunk.before ++ hunk.added ++ hunk.after)
        (hunk.before ++ hunk.removed ++ hunk.after) with
    | .ok after => (.ok (), after)
    | .error error => (.error error, repository)
  | request@(.commit spec), repository =>
    match request.invalid? with
    | some detail => (.error (.invalid detail), repository)
    | none =>
      match repository.committing spec with
      | .ok after => (.ok (), after)
      | .error error => (.error error, repository)
  | .worktrees, repository => (.ok repository.worktreesOf, repository)
  | .branches, repository => (.ok repository.branchesOf, repository)
  | request@(.changes revision against), repository =>
    match request.invalid? with
    | some detail => (.error (.invalid detail), repository)
    | none => (repository.changesOf revision against, repository)
  | request@(.addWorktree path branch start), repository =>
    match request.invalid? with
    | some detail => (.error (.invalid detail), repository)
    | none =>
      match repository.addingWorktree path branch start with
      | .ok after => (.ok (), after)
      | .error error => (.error error, repository)
  | request@(.removeWorktree path), repository =>
    match request.invalid? with
    | some detail => (.error (.invalid detail), repository)
    | none =>
      match repository.removingWorktree path with
      | .ok after => (.ok (), after)
      | .error error => (.error error, repository)
  | request@(.log revision limit), repository =>
    match request.invalid? with
    | some detail => (.error (.invalid detail), repository)
    | none => (repository.logOf revision limit, repository)
  | request@(.blame revision path), repository =>
    match request.invalid? with
    | some detail => (.error (.invalid detail), repository)
    | none => (repository.blameOf revision path, repository)
  | request@(.rangeDiff base old new), repository =>
    match request.invalid? with
    | some detail => (.error (.invalid detail), repository)
    | none => (repository.rangeDiffOf base old new, repository)
  | .discard (.hunk path hunk), repository =>
    match repository.discardLines path hunk with
    | .ok after => (.ok (), after)
    | .error error => (.error error, repository)
  | .discard (.files paths), repository => repository.restoring paths
  | .discard (.untracked paths), repository => (.ok (), repository.cleaning paths)
  | request@(.fullMessage revision), repository =>
    match request.invalid? with
    | some detail => (.error (.invalid detail), repository)
    | none => ((repository.resolved revision).map repository.messageOf, repository)
  | request@(.fetch spec), repository =>
    match request.invalid?, spec.remote with
    | some detail, _ => (.error (.invalid detail), repository)
    | none, some remote =>
      match repository.fetching remote with
      | .ok after => (.ok (), after)
      | .error error => (.error error, repository)
    | none, none => (.ok (), repository.fetchingAll)
  | request@(.pull spec), repository =>
    match request.invalid? with
    | some detail => (.error (.invalid detail), repository)
    | none => repository.pulling spec
  | request@(.push spec), repository =>
    match request.invalid? with
    | some detail => (.error (.invalid detail), repository)
    | none =>
      match repository.pushing spec with
      | .ok after => (.ok (), after)
      | .error error => (.error error, repository)
  | .remotes, repository => (.ok repository.remotesOf, repository)
  | request@(.logRange base tip limit), repository =>
    match request.invalid? with
    | some detail => (.error (.invalid detail), repository)
    | none => (repository.logRangeOf base tip limit, repository)
  | request@(.checkout target), repository => written request repository (·.checkingOut target)
  | request@(.createBranch spec), repository => written request repository (·.creatingBranch spec)
  | request@(.renameBranch old new), repository =>
    written request repository (·.renamingBranch old new)
  | request@(.deleteBranch spec), repository => written request repository (·.deletingBranch spec)
  | request@(.setUpstream branch upstream), repository =>
    written request repository (·.settingUpstream branch upstream)
  | request@(.stash (.save spec)), repository => written request repository (·.stashing spec)
  | request@(.stash (.apply ref)), repository =>
    written request repository fun repository => do
      repository.applyingStash (← repository.stashAt ref)
  | request@(.stash (.pop ref)), repository =>
    written request repository fun repository => do
      let applied ← repository.applyingStash (← repository.stashAt ref)
      return applied.droppingStash ref.index
  | request@(.stash (.drop ref)), repository =>
    written request repository fun repository => do
      let _ ← repository.stashAt ref
      return repository.droppingStash ref.index
  | .stashes, repository => (.ok repository.stashes, repository)
where
  /-- The reply to the write `request` that `write` makes of `repository`:
  `Request.invalid?` first, then the repository after it, or its refusal
  with the repository as it was. -/
  written (request : Request) (repository : Repository)
    (write : Repository → Except Error Repository) : Except Error Unit × Repository :=
    match request.invalid? with
    | some detail => (.error (.invalid detail), repository)
    | none =>
      match write repository with
      | .ok after => (.ok (), after)
      | .error error => (.error error, repository)

/-- The model as an implementation of the port inside a job: each request
answered as `handle` answers it in `repository`, the repository it gives
back dropped. So a read that only asks runs over the model on the job
model, as the review's read does in the model checks
(`packages/version-control/VersionControl/Review.lean`). -/
def readHandler (repository : Repository) : Handler := fun request =>
  pure (handle request repository).1

end Editor.VersionControl.Model

namespace VcApiTest

open Editor

/-- A backend over the model of `repository`: its handler answers every
request from the repository as it is (`Model.readHandler`), whatever
program and root it is connected with, named `git` as the backend a
consumer chooses (`VcApi.connect?`). A consumer's tests register it in
place of an implementation's. -/
def backend (repository : VersionControl.Model.Repository) : VcApi.Backend :=
  { name := VcApi.gitBackendName,
    connect := fun _ _ => VersionControl.Model.readHandler repository }

/-- The values registered at each extension point when `backends` alone
are registered at `VcApi.Backend`: what a test hands a job registered over
the point (`JobRegistration.workWith`) in place of a host's registry. -/
def backendValues (backends : Array VcApi.Backend) (key : Lean.Name) : Array Dynamic :=
  if key == TypeName.typeName VcApi.Backend then backends.map (.mk ·) else #[]

end VcApiTest
