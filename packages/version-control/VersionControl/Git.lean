import Editor.Workspace
import VcApi
import VersionControl.HistoryRead
import VersionControl.Plumbing
import VersionControl.Porcelain

/-!
# The git implementation of the version-control interface

`Git.handler git root` answers each request of the version-control port
(`Editor/VersionControl.lean`) by running `git` in the repository's root as
a job: each run is one `Process.runWithin` (`Editor/Job.lean`), or a fed
`Process.runWithInput` for a hunk, a hunk's discard, a commit, a change's
blobs and the empty tree, one for each request but `status`, which is two
when git names an upstream, `fileAt`, which is two, `changes`, which is
five, or four against no base, `addWorktree`, which is up to three, `log`,
which is two, `blame`, which is up to three, `rangeDiff`, which is
four, `fullMessage`, which is two, `pull` and `push` to the upstream,
which are three, `push` elsewhere and `remotes`, which are two,
`logRange`, which is three, `branches`, which is four, `deleteBranch`
refused without force, which is three, `stashes`, which is two, or one
with no stash, and a stash's apply, pop and drop, which are three, so the
child gets its directory's
environment, and
is killed with its process group when the job is cancelled. No new binding is needed. Its model is
`VersionControl/Model.lean`, and both are held to the contract
(`VersionControl/Contract.lean`).

## The command lines

git runs under the user's config, so each flag pins what that config could
change:

- **status**: `git -c status.renames=true -c diff.renames=true status
  --porcelain=v2 -z --branch --untracked-files=all --find-renames`.
  `--find-renames` turns renames on, but leaves copies as the config says,
  and a config of `copies` would make git print copy records; the two `-c`
  pin rename detection at renames, never copies, for each key that can
  set it (`status.renames`, and `diff.renames`, which status reads when
  the first is not set). A `-c` outranks every config file. `-z` ends each
  record with a NUL and never quotes a path; `--branch` adds the headers
  that say what is checked out; `--untracked-files=all` lists untracked
  files one per file, so the status buffer has one line per file. Read by
  `parseStatus` (`VersionControl/Porcelain.lean`). The contract
  runs this under a config asking for copies and for no untracked files
  (`VersionControlTest.Linked.pinnedAwayConfig`). When it names an
  upstream (`# branch.upstream`) of a branch, `git config -z --get-regexp
  ^branch\..*\.(remote|merge)$` follows (`upstreamConfigArguments`), read
  by `parseBranchConfig` (`VersionControl/Plumbing.lean`) for that branch's
  keys alone, so the status's upstream carries its remote and branch as
  configured (`Porcelain.Printed.withConfig`), never split out of its name:
  a remote's name may hold `/` or begin another's. It reads configuration,
  not refs, so an unborn branch's upstream has them too, where
  `for-each-ref`'s `%(upstream:remotename)` prints nothing. An exit of 1 is
  no key set; an upstream whose keys are not both set is `unparsable`.
- **stage**: `git add --all -- <paths>`: a path that is gone is removed
  from the index, and a conflict is resolved.
- **unstage**: `git reset -q -- <paths>`, which works on an unborn branch,
  where `git restore --staged` does not.
- **fileAt**: two plumbing runs, not `git show`. First `git rev-parse
  --verify --quiet <revision>:<path>`, which exits 1 and says nothing when
  the revision does not have the path or is not there: that is `none`.
  Otherwise it prints the object's id, and `git cat-file blob <id>` prints
  its bytes, which are decoded by the store's escape rule
  (`File.decodeBytes`); a directory's id is a tree, which `cat-file blob`
  refuses, so a directory is `failed`. `git show` is not used: its failure
  for a missing path cannot be told from a bad revision but by its
  message, and on a blob it applies a user's `textconv` filter, which
  plumbing never does. The empty revision is `:<path>`, the index.
- **watched**: `git rev-parse --git-dir --git-common-dir`, two lines, each
  resolved against the root when relative, so both are spelled as the root
  is. The answer is the common directory, with `HEAD` and `index` of the
  git directory (a linked worktree's own, under the common one),
  `packed-refs` of the common directory, and its `refs` as a tree.
  Output that is not two lines is `unparsable`.
- **stageHunk**: `git -c apply.whitespace=nowarn -c
  apply.ignoreWhitespace=false apply --cached -`, fed the hunk's patch
  (`patch`). The two `-c` pin what a user's config could change:
  `apply.whitespace=fix` would rewrite trailing spaces and a carriage
  return on added lines, and `apply.ignoreWhitespace=change` would match
  context loosely. Never `--unidiff-zero`, `--recount`, `-C<n>` or
  `--3way`: every context line must match the index exactly, or git
  refuses and the index is untouched, the main guard against a wrong
  patch. `--cached` never touches the working tree.
- **unstageHunk**: the same with `--reverse`, fed the patch of the hunk of
  the index against `HEAD`, so git matches its `+` side, the context and
  the index's lines, against the index.
- **discard a hunk**: `git -c core.autocrlf=false -c apply.whitespace=nowarn
  -c apply.ignoreWhitespace=false apply --reverse -`, fed the hunk's
  discard patch (`discardPatch`). There is no `--cached`, so only the
  working tree changes and the index is never read. `--reverse` matches
  the patch's `+` side, the context and the added lines, against the
  working file. A hunk discarded after its unstage meets a working file
  whose rows have moved with any unstaged change above it, so git is let
  find it at an offset, as it does by default: it looks from the start of
  the reversed patch's `-` side (apply.c's `find_pos`, from the fragment's
  new position once reversed), then one row below, one above, and on. So
  the discard patch starts both its sides at `newLine`, the hunk's row in
  the text it is applied to, where `patch` starts the `-` side at
  `oldLine`, the index's or `HEAD`'s row. The `+` side starting at row 0 or
  1 makes git match it only at the file's start, and a hunk with no
  context after only at its end, as the model does. `core.autocrlf=false`
  stops a user's config from rewriting the working file's line ends on the
  way in; no contract property shows that pin under today's hostile
  config, a named gap. The other two `-c` pin whitespace as for staging.
- **discard files**: `git checkout-index --force -- <paths>`, plumbing: it
  writes each path's index entry to the working tree and runs no
  `post-checkout` hook, which `git checkout -- <path>` and `git restore`
  both run (checkout.c's `checkout_paths`). A path the index lacks or holds
  in conflict makes it exit 1, each other path restored all the same.
- **discard untracked files**: `git clean --force --quiet -- <paths>`.
  `--force` pins `clean.requireForce`; without `-x` an ignored file is never
  deleted, and a tracked path is never deleted. With a path given, git
  deletes a file in an untracked directory without `-d`, and leaves the
  directory. No paths runs nothing: a `git clean` of no path would delete
  every untracked file, and a `checkout-index` of none does nothing, so
  discarding no files runs nothing either.
- **commit** (`commitArguments`), every kind run as `git -c
  core.commentChar=# commit`: the message buffer writes its help block
  as lines that start with `#` (`VersionControl/Commit.lean`), so a
  user's `core.commentChar` (or `core.commentString`) may not change which
  lines are comments. By kind: a new commit `--file=- --cleanup=strip`,
  fed the message: never an argument, so no length limit and no leading
  `-` read as an option, and no temporary file. git keeps a `#` line of a
  message given with `--file` under its default cleanup, `whitespace`;
  `--cleanup=strip` drops those lines and cleans white space as
  `whitespace` does, whatever a user's `commit.cleanup` says. The message
  buffer has already dropped them at accept, so this is the second of two
  strips, which agree. An amend adds `--amend` first; a reword
  `--amend --only`, which with no path commits `HEAD`'s tree with the new
  message and leaves the index staged. An extend is `--amend --no-edit
  --cleanup=verbatim`: `--no-edit` reuses `HEAD`'s message with no editor,
  and `--cleanup=verbatim` keeps it byte for byte, where a user's
  `commit.cleanup=strip` would apply to it. A fixup and a squash are
  `--fixup=<target>` or `--squash=<target>` with `--no-edit`, which make
  `fixup! <subject>` or `squash! <subject>` with no editor (a squash opens
  one without it). Those three are fed nothing. Then the switches, in this
  order: `--all` (never for a reword, which `--only` excludes),
  `--allow-empty`, `--no-verify`, `--signoff`; then `--author=<author>`,
  one argument, which `Request.invalid?` has held to `Name <email>`, so
  git never reads it as a pattern to search authors with. No kind ever
  launches an editor.
- **fullMessage**: the revision resolved as `changes` resolves a name, so a
  refusal reads the same, then `git cat-file commit <id>`, read by
  `parseCommitMessage` (`VersionControl/HistoryRead.lean`): everything
  after the headers' empty line. It is plumbing, so no `log.*` config or
  `i18n.logOutputEncoding` applies, and the message is byte-exact.
- **worktrees**: `git worktree list --porcelain -z` (git 2.36 and later),
  which never quotes a path, read by `parseWorktrees`
  (`VersionControl/Plumbing.lean`): a bare main repository is
  dropped, the linked worktrees sorted by path after the first.
- **branches**: four runs. `git for-each-ref --format=%(refname)
  refs/heads/`, each full name with `refs/heads/` stripped
  (`parseBranches`), never `%(refname:short)`, which git shortens
  differently when a tag shares a branch's name; the configured upstreams
  (`upstreamConfigArguments`, an exit of 1 none set); and the remotes' two
  reads (below). Each branch takes its upstream from the configuration
  through `parseBranchConfig`, as the status's does, so the two never
  disagree (`Plumbing.branchesOf`).
- **checkout**: a local branch `git switch --no-guess <b>`, where
  `--no-guess` pins `checkout.guess`, so a name only a remote has is
  refused (128), never made from it; a remote-tracking branch `git switch
  --track -c <b> refs/remotes/<r>/<b>`, its full ref, so a local branch
  named like it is never read in its place. Each runs as making a worktree
  does (`worktreeCommand`, `worktreeTime`): git runs the `post-checkout`
  hook, and a large tree takes time. A checkout over a local change is
  git's refusal (1), with what it said.
- **createBranch**: `git branch --no-track <name> <start>`, plain, or
  checked out `git switch --no-track -c <name> <start>` as a checkout
  runs. `--no-track` pins `branch.autoSetupMerge`, so a new branch never
  takes an upstream.
- **renameBranch**: `git branch -m <old> <new>`, which carries the
  branch's configuration.
- **deleteBranch**: `git branch -d <b>`, or forced `git branch -D <b>`. A
  delete without force git refuses with status 1 is read by two plumbing
  runs and a read in each worktree: when `git rev-parse --verify --quiet
  refs/heads/<b>` (`branchExistsArguments`) exits 0, the worktree list
  shows no worktree on the branch, and no worktree has a rebase or a
  bisect in progress (`mayBeBusy`: none of the files `git rev-parse
  --path-format=absolute --git-path` names for `rebase-merge/head-name`,
  `rebase-apply/head-name` and `BISECT_START`, `busyArguments`, is there),
  the reply is `notMerged b` with git's standard error. git's branch.c
  counts a branch a worktree rebases or bisects as checked out there,
  though the worktree list shows that worktree detached; once the branch
  exists and no worktree is on it or busy, it has no other refusal of
  that status left. Otherwise, a worktree that cannot be asked among it,
  it is git's refusal. git's wording is never read: it is localized and
  has changed.
- **setUpstream**: `git branch --set-upstream-to=<ref> <b>`, `<ref>` the
  full `refs/heads/<x>` for a local upstream (`.`) and
  `refs/remotes/<r>/<x>` otherwise.
- **stashes**: `git rev-parse --verify --quiet refs/stash`
  (`stashRefArguments`), whose exit of 1 is no stash, an empty list; then
  `git log --walk-reflogs --no-show-signature --no-color -z
  --format=%H%x00%gs refs/stash --` (`stashListArguments`), read by
  `parseStashes` (`VersionControl/Plumbing.lean`). The ref is read first
  because the list read exits 128 when there is no `refs/stash`, which
  cannot be told from another refusal but by its message. `rev-list
  --walk-reflogs` leaves `%gs` empty, so it is `log`, with `--no-color`
  pinning colour and `--no-show-signature` pinning `log.showSignature`; a
  stash's commits are unsigned, so no hostile setting can show that pin, a
  named gap.
- **stash** (`stashArguments`): a save `git stash push --quiet`, then
  `--staged` for an index-only save or `--keep-index` for a worktree-only
  one, then `--include-untracked` when asked, then `--message=<m>` when the
  message is not empty: one argument, so a message is never read as an
  option. An apply `git stash apply --index --quiet refs/stash@{n}`, a pop
  the same with `pop`, and a drop `git stash drop --quiet refs/stash@{n}`:
  the full ref, so a branch named `stash` is never read instead, and
  `--index`, so a pop gives back what was staged as staged. An apply, a pop
  and a drop first read the list (`stashesIn`) and are refused as
  `staleStash` unless the entry at `n` has the id asked for, nothing run. A
  save, an apply and a pop rewrite the working tree as a checkout does, so
  they run as making a worktree does (`worktreeCommand`, `worktreeTime`); a
  drop runs as a plain write. A save with nothing to save exits 0 and saves
  nothing. A run that exits non-zero is git's refusal.
- **changes**: `git rev-parse --verify --quiet <name>^{commit}` for each
  name, so the merge base and the diff are of one pair of commits even if
  a branch moves meanwhile; an exit of 1 is `<name> is not a commit`, with
  status 1, as the model refuses it. Then `git merge-base <R> <A>`, whose
  exit of 1 with nothing said is `<revision> and <against> have no merge
  base`; `git diff-tree -r -z --no-renames <M> <R>`, plumbing, so no
  textconv, external diff or colour, with `--no-renames` pinning it against
  `diff.renames=copies` (`parseRawDiff`, which drops a change of mode
  alone); and one `git cat-file --batch` fed each distinct blob id a line,
  without `--textconv` or `--filters`, so it prints raw blobs, read by
  their sizes (`parseBatch`). Its output must name every id asked for, as
  a blob, or the change is `unparsable`. A submodule's side is never read:
  it is `Subproject commit <id>`. Each content is decoded by the store's
  escape rule.
- **changes against no base** (an empty `against`): the revision resolved,
  then `git hash-object -t tree --stdin` fed nothing, which prints the
  empty tree's id in the repository's own hash, then the raw diff of the
  revision against it and the batch as above; there is no merge base, and
  the reply's base is empty. The reply's tip is always the revision's
  resolved id.
- **log**: the revision resolved as `changes` resolves a name, so a
  refusal reads the same, then `git rev-list --first-parent
  --max-count=<limit> --no-commit-header --encoding=UTF-8
  --format=%H%x00%P%x00%an%x00%at%x00%s <id> --`, read by `parseLog`
  (`VersionControl/HistoryRead.lean`). `rev-list` is plumbing, so no
  `log.*` config (`log.showSignature`, `log.mailmap`, `log.decorate`)
  applies; `--no-commit-header` (git 2.33) leaves only the format, and
  `--encoding=UTF-8` pins `i18n.logOutputEncoding`.
- **blame**: the revision resolved, then `git rev-parse --verify --quiet
  <id>:<path>`, whose exit of 1 is `none`, then `git blame --porcelain
  --ignore-revs-file= <id> -- <path>`, read by `parseBlame`. The empty
  `--ignore-revs-file=` clears a user's `blame.ignoreRevsFile`, which
  would hand an ignored commit's lines to its parents.
- **rangeDiff**: each of its three names resolved, then `git range-diff
  --no-color --no-notes --creation-factor=60 <base> <old> <new>` on the
  ids, git's three-argument form, `<base>..<old>` against `<base>..<new>`,
  read by `parseRangeDiff`. `--no-color` and `--no-notes` pin its text, and
  `--creation-factor=60` pins git's default.
- **addWorktree**: `git rev-parse --verify --quiet refs/heads/<branch>`
  first. With a start, its exit of 0 is refused (128, `a branch named
  '<branch>' already exists`); without one, its exit of 1 is refused (128)
  as an invalid reference: `git worktree add <path> <name>` would
  otherwise detach at a tag or a commit of that name, or make a branch
  from a remote one. Then `git worktree add --quiet -b <branch> <path>
  <start>`, or `git worktree add --quiet <path> <branch>`. git makes a new
  branch before it checks the path, so when `-b` exits non-zero, `git
  branch -D <branch>` deletes what it made, and the reply is git's
  refusal: the branch was not there before, and `-D` refuses a branch a
  worktree has checked out, such as one whose `post-checkout` hook
  failed. This holds whatever spelling of the path git refuses (a trailing
  separator, a `..`, a link) and a non-empty directory, without the
  implementation resolving paths itself. A run that could not finish
  (timed out or cancelled) deletes nothing.
- **removeWorktree**: `git -c status.showUntrackedFiles=normal worktree
  remove <path>`. Under a user's `status.showUntrackedFiles=no`, git would
  not see an untracked file, and would delete it with the worktree.
- **fetch**: `git fetch <remote>`, or `git fetch --all` for every remote,
  one network run (below).
- **The upstream's reads** (`upstreamIn`): `git symbolic-ref --quiet
  HEAD`, which prints the checked-out branch's full ref, an unborn one's
  too, and exits 1 when `HEAD` is detached (`fatal: You are not currently
  on a branch.`, 128); then `git for-each-ref
  --format=%(upstream:remotename)%00%(upstream:remoteref)
  refs/heads/<b>`, read by `parseUpstream` (`VersionControl/Plumbing.lean`):
  nothing for an unborn branch (`fatal: <b> has no commit yet`, 128), a NUL
  alone for no upstream (`fatal: The current branch <b> has no upstream
  branch.`, 128), else its remote and merged ref. A branch's name holds no
  glob character, so the pattern matches it alone. The implementation
  reads them itself, so git's own no-upstream pull, which fetches `origin`
  and then fails, never runs, and the refusals are the model's exactly.
- **pull**: the upstream's reads, then `git pull --no-rebase --ff-only
  <remote> <ref>`, or `git pull --rebase <remote> <ref>`. `--no-rebase`
  pins a user's `pull.rebase`, and `--ff-only` refuses a merge, which this
  interface never makes: a diverged branch is refused (128, `fatal: Not
  possible to fast-forward, aborting.`). The explicit remote and ref fetch
  that one branch and move its remote-tracking branch alone. `--rebase`
  passes straight to git, which refuses it with a changed tracked file
  before anything is fetched.
- **push**: to the upstream, the upstream's reads; elsewhere, the head
  ref's read alone. Then `git push`, `--force-with-lease` and
  `--set-upstream` when asked, in that order, then the remote and an
  explicit refspec, `refs/heads/<b>:<ref>`, the upstream's merged ref or
  `refs/heads/<branch>` of the target, so `push.default`,
  `remote.pushDefault` and `branch.<b>.pushRemote` change nothing. An
  unborn branch's push elsewhere is git's own refusal (1, `error: src
  refspec refs/heads/<b> does not match any`).
- **remotes**: `git remote`, the names sorted, then `git for-each-ref
  --format=%(refname) refs/remotes/`, read together by `parseRemotes`;
  `refs/remotes/<r>/HEAD`, which a fetch makes, is left out.
- **logRange**: each of its names resolved as `changes` resolves a name,
  then `git rev-list --first-parent --max-count=<limit>
  --no-commit-header --encoding=UTF-8 --format=… <tip> ^<base> --`, read by
  `parseLog` as a log is. git walks the tip's first parents and leaves out
  every ancestor of the base; once one is met, all below it are too.
- **Before any run**, `Request.invalid?` refuses a name that starts with
  `-` and a relative worktree path, so no name is read as an option.
- **The patch** (`patch path hunk reverse`) is pure: a `diff --git` header
  and `---`/`+++` lines naming the path C-quoted (`quoted`), always, so a
  space, a quote or a byte past ASCII reads back as itself; one `@@ -o,oc
  +n,nc @@` line, a side's start its row plus one, or the row itself when
  its count is 0 (`-0,0` for an empty index file), as git prints it; then
  the context before, the removed lines, the added lines and the context
  after, each line that lacks a line feed followed by `\ No newline at end
  of file`. For staging `n` is `o`, since nothing before the hunk changes;
  for unstaging `n` is the index's row; a discard's patch (`discardPatch`)
  starts both at `newLine`. Its text is turned back into bytes
  by the store's rule (`File.encodeText`), so an escape is its byte again.
- **The environment** (`environment`): the editor's, less `GIT_DIR`,
  `GIT_WORK_TREE` and `GIT_INDEX_FILE`, so git answers for the root and its
  own index; with `GIT_OPTIONAL_LOCKS=0`, so a status read never takes the
  index lock, as magit's do, and a read cannot make a stage fail; and with
  `GIT_LITERAL_PATHSPECS=1`, so a path holding `*` or `:` is a path, not a
  pattern.
  A commit runs under `commitEnvironment`, the same less
  `GIT_LITERAL_PATHSPECS`: git hands its environment to hooks, and a hook
  running `git diff -- '*.rs'` must see a pattern. A commit passes no
  pathspec, so nothing is lost.
- **A network run** (`runNetwork`, a fetch's, a pull's or a push's) is one
  plain `Process.runWithin` of `networkCommand`, fed nothing, so its
  standard input is closed (the process rules: only a fed run has a pipe),
  under `networkEnvironment`: `commitEnvironment`, since git hands it to a
  `pre-push` hook or a rebase's, which must see pathspecs as patterns, with
  `GIT_TERMINAL_PROMPT=0`, so git never prompts on a terminal. Credential
  helpers, `GIT_ASKPASS` and agents in the editor's environment still work:
  nothing else is removed. A named gap: ssh reads a passphrase or a host
  key's question from the terminal device, not from git; the child runs in
  its own process group with no input, so such a prompt is stopped or
  refused, and the run ends at `networkTime` at the latest.
- **The limits**: `statusOutput` (16 MiB) of each stream and `gitTime`
  (30 s), named constants of policy. A run past either is `couldNotRun`
  with `outputTooLarge` or `timedOut`, never a parse of output cut short.
  A commit has `commitTime` (10 minutes) in place of `gitTime`, because a
  pre-commit hook may run linters or tests, and a commit killed while its
  hook runs could leave `index.lock` behind. Making and removing a
  worktree run under `commitEnvironment` and `worktreeTime` (10 minutes):
  checking out a large tree takes time, and git runs the `post-checkout`
  hook, which must see pathspecs as patterns. A fetch, a pull and a push
  have `networkTime` (10 minutes): a large repository's fetch, a `pre-push`
  hook. A change's streams are held
  to `statusOutput` too, so its contents together are; past it the change
  could not run, never a partial one.

## The replies

- A run the process service refuses (git is not there, the root is not
  there) is `couldNotRun`.
- A run that exits 0 is read: a status by the parser, whose refusal is
  `unparsable`; a write is a success. A `fileAt`'s first run that exits 1
  is `none`.
- Any other exit, or a signal, is `failed`, with git's standard error,
  decoded by the store's escape rule (`File.decodeBytes`). A refused commit
  is `failed` with its standard error and then its standard output: git
  says `nothing to commit` on its standard output, and sends a hook's
  standard output to its standard error. A refused fetch, pull or push is
  read the same: git's progress and errors are on its standard error, a
  pull's `Updating` on its standard output.
-/

namespace Editor.VersionControl.Git

/-- The most bytes of each stream a git run may write: 16 MiB. -/
def statusOutput : Nat :=
  16 * 1024 * 1024

/-- How long a git run may take, in milliseconds. -/
def gitTime : Nat :=
  30000

/-- How long a commit may take, in milliseconds: 10 minutes, for a hook that
runs linters or tests. -/
def commitTime : Nat :=
  600000

/-- How long making or removing a worktree may take, in milliseconds: 10
minutes, for checking out a large tree and its `post-checkout` hook. -/
def worktreeTime : Nat :=
  600000

/-- How long a fetch, a pull or a push may take, in milliseconds: 10 minutes,
for a large repository's fetch and a `pre-push` hook. -/
def networkTime : Nat :=
  600000

/-- The environment of every git run: the editor's, with `GIT_DIR`,
`GIT_WORK_TREE` and `GIT_INDEX_FILE` removed, so git answers for the
directory it runs in and its own index, with `GIT_OPTIONAL_LOCKS=0`, so a
read never takes the index lock, and with `GIT_LITERAL_PATHSPECS=1`, so a
path is never read as a pattern. -/
def environment : Process.Environment :=
  { unset := Workspace.Git.environment.unset.push "GIT_INDEX_FILE"
    set := #[("GIT_OPTIONAL_LOCKS", "0"), ("GIT_LITERAL_PATHSPECS", "1")] }

/-- The arguments of a status read, rename detection pinned at renames
("The command lines", in the module docs). -/
def statusArguments : Array String :=
  #["-c", "status.renames=true", "-c", "diff.renames=true", "status", "--porcelain=v2", "-z",
    "--branch", "--untracked-files=all", "--find-renames"]

/-- The environment of a commit: `environment` less `GIT_LITERAL_PATHSPECS`,
which git would hand its hooks ("The command lines", in the module docs). -/
def commitEnvironment : Process.Environment :=
  { environment with set := environment.set.filter (·.1 != "GIT_LITERAL_PATHSPECS") }

/-- The environment of a fetch, a pull or a push: `commitEnvironment`, since
git hands it to hooks (`pre-push`, a rebase's), with `GIT_TERMINAL_PROMPT=0`,
so git never prompts on a terminal. Credential helpers, `GIT_ASKPASS` and
agents in the editor's environment still work: nothing else is removed
("The command lines", in the module docs). -/
def networkEnvironment : Process.Environment :=
  { commitEnvironment with set := commitEnvironment.set.push ("GIT_TERMINAL_PROMPT", "0") }

/-- The arguments of a fetch of `spec`'s remote, or of every remote. -/
def fetchArguments (spec : FetchSpec) : Array String :=
  match spec.remote with
  | some remote => #["fetch", remote]
  | none => #["fetch", "--all"]

/-- The arguments of a pull of `ref` from `remote`: with `--rebase`, or
`--no-rebase --ff-only`, which pins a user's `pull.rebase` and refuses a
merge. -/
def pullArguments (spec : PullSpec) (remote ref : String) : Array String :=
  if spec.rebase then #["pull", "--rebase", remote, ref]
  else #["pull", "--no-rebase", "--ff-only", remote, ref]

/-- The arguments of a push of the branch `branch` to `destination` of
`remote`, an explicit refspec, after `spec`'s switches. -/
def pushArguments (spec : PushSpec) (branch remote destination : String) : Array String :=
  #["push"] ++ (if spec.forceWithLease then #["--force-with-lease"] else #[]) ++
    (if spec.setUpstream then #["--set-upstream"] else #[]) ++
    #[remote, s!"refs/heads/{branch}:{destination}"]

/-- The arguments of the remotes' names read. -/
def remoteListArguments : Array String :=
  #["remote"]

/-- The arguments of the remote-tracking refs' read. -/
def remoteRefsArguments : Array String :=
  #["for-each-ref", "--format=%(refname)", "refs/remotes/"]

/-- The arguments of the checked-out branch's read: its full ref, or an exit
of 1 when `HEAD` is detached. -/
def headRefArguments : Array String :=
  #["symbolic-ref", "--quiet", "HEAD"]

/-- The arguments of the upstream's read of the local branch `branch`: its
remote and merged ref, separated by a NUL. A branch's name holds no glob
character, so the pattern matches it alone. -/
def upstreamArguments (branch : String) : Array String :=
  #["for-each-ref", "--format=%(upstream:remotename)%00%(upstream:remoteref)",
    s!"refs/heads/{branch}"]

/-- The arguments of the read of every branch's configured remote and merged
ref, which a status naming an upstream runs ("The command lines", in the
module docs). -/
def upstreamConfigArguments : Array String :=
  #["config", "-z", "--get-regexp", "^branch\\..*\\.(remote|merge)$"]

/-- The arguments of a hunk's apply to the index, fed its patch: reversed for
an unstage. -/
def applyArguments (reverse : Bool) : Array String :=
  #["-c", "apply.whitespace=nowarn", "-c", "apply.ignoreWhitespace=false", "apply", "--cached"] ++
    (if reverse then #["--reverse"] else #[]) ++
    #["-"]

/-- The arguments of a hunk's discard, fed its patch (`discardPatch`): git's
apply, reversed, on the working tree, with line ends and whitespace pinned
("The command lines", in the module docs). -/
def discardApplyArguments : Array String :=
  #["-c", "core.autocrlf=false", "-c", "apply.whitespace=nowarn", "-c",
    "apply.ignoreWhitespace=false", "apply", "--reverse", "-"]

/-- The arguments that restore `paths`' working files from the index. -/
def restoreArguments (paths : Array String) : Array String :=
  #["checkout-index", "--force", "--"] ++ paths

/-- The arguments that delete `paths`, those the index does not hold, from the
working tree. -/
def cleanArguments (paths : Array String) : Array String :=
  #["clean", "--force", "--quiet", "--"] ++ paths

/-- The arguments of the commit `spec` asks for ("The command lines", in the
module docs): the comment character pinned to `#`, then `commit`, its
kind's, then its switches in a fixed order, then its author. A new commit, an amend and a reword are fed their message. -/
def commitArguments (spec : CommitSpec) : Array String :=
  let kind :=
    match spec.kind with
    | .new => #["--file=-", "--cleanup=strip"]
    | .amend => #["--amend", "--file=-", "--cleanup=strip"]
    | .reword => #["--amend", "--only", "--file=-", "--cleanup=strip"]
    | .extend => #["--amend", "--no-edit", "--cleanup=verbatim"]
    | .fixup target => #[s!"--fixup={target}", "--no-edit"]
    | .squash target => #[s!"--squash={target}", "--no-edit"]
  let switch (on : Bool) (argument : String) : Array String := if on then #[argument] else #[]
  #["-c", "core.commentChar=#", "commit"] ++ kind ++
    switch (spec.flags.all && !(spec.kind matches .reword)) "--all" ++
    switch spec.flags.allowEmpty "--allow-empty" ++
    switch spec.flags.noVerify "--no-verify" ++
    switch spec.flags.signoff "--signoff" ++
    (spec.author.map (#[s!"--author={·}"])).getD #[]

/-- What the commit `spec` asks for is fed: its message for a new commit, an
amend and a reword, and nothing for the kinds that make their own. -/
def commitInput (spec : CommitSpec) : ByteArray :=
  match spec.kind with
  | .new | .amend | .reword => File.encodeText spec.message
  | .extend | .fixup _ | .squash _ => .empty

/-- The arguments that print the commit object `id`: its headers, an empty
line and its message. -/
def commitObjectArguments (id : String) : Array String :=
  #["cat-file", "commit", id]

/-- The three octal digits of `byte`. -/
def octal (byte : UInt8) : String :=
  let digit (value : Nat) : Char := Char.ofNat (48 + value % 8)
  String.ofList [digit (byte.toNat / 64), digit (byte.toNat / 8), digit byte.toNat]

/-- `path` C-quoted, as git reads a quoted path in a patch: in double quotes,
with `\"` and `\\` escaped, and each control byte and each byte past ASCII
as a backslash and three octal digits. -/
def quoted (path : String) : String :=
  let body :=
    path.toUTF8.foldl
      (fun (out : String) byte =>
        if byte == 34 then out ++ "\\\""
        else
          if byte == 92 then out ++ "\\\\"
          else
            if byte < 32 || byte ≥ 127 then out ++ "\\" ++ octal byte
            else out.push (Char.ofNat byte.toNat))
      ""
  "\"" ++ body ++ "\""

/-- The patch of `hunk` of `path`, reversed for an unstage ("The patch", in
the module docs). -/
def patch (path : String) (hunk : LineHunk) (reverse : Bool) : String :=
  let oldCount := hunk.before.size + hunk.removed.size + hunk.after.size
  let newCount := hunk.before.size + hunk.added.size + hunk.after.size
  let startOf (row count : Nat) : Nat := if count == 0 then row else row + 1
  let oldStart := startOf hunk.oldLine oldCount
  let newStart := startOf (if reverse then hunk.newLine else hunk.oldLine) newCount
  let line (mark : String) (text : String) : String :=
    mark ++ text ++ if text.endsWith "\n" then "" else "\n\\ No newline at end of file\n"
  let (a, b) := (quoted s!"a/{path}", quoted s!"b/{path}")
  s!"diff --git {a} {b}\n--- {a}\n+++ {b}\n@@ -{oldStart},{oldCount} +{newStart},{newCount} @@\n" ++
    String.join (hunk.before.map (line " ")).toList ++
    String.join (hunk.removed.map (line "-")).toList ++
    String.join (hunk.added.map (line "+")).toList ++
    String.join (hunk.after.map (line " ")).toList

/-- The patch that discards `hunk` of `path`, fed to `git apply --reverse`
("The patch", in the module docs): reversed, with its `-` side starting at
the hunk's row in the working file too, `newLine`, since a reversed patch's
`-` side is where git looks for it from. -/
def discardPatch (path : String) (hunk : LineHunk) : String :=
  patch path { hunk with oldLine := hunk.newLine } true

/-- The arguments that stage `paths`. -/
def stageArguments (paths : Array String) : Array String :=
  #["add", "--all", "--"] ++ paths

/-- The arguments that unstage `paths`. -/
def unstageArguments (paths : Array String) : Array String :=
  #["reset", "-q", "--"] ++ paths

/-- The arguments of the first run of a `fileAt`: the id of `path` at
`revision`, or an exit of 1 when it has none. -/
def revisionArguments (revision path : String) : Array String :=
  #["rev-parse", "--verify", "--quiet", s!"{revision}:{path}"]

/-- The arguments of the second run of a `fileAt`: the bytes of the blob
`id`. -/
def blobArguments (id : String) : Array String :=
  #["cat-file", "blob", id]

/-- The arguments of the worktree list read. -/
def worktreeListArguments : Array String :=
  #["worktree", "list", "--porcelain", "-z"]

/-- The arguments of the branch list read. -/
def branchArguments : Array String :=
  #["for-each-ref", "--format=%(refname)", "refs/heads/"]

/-- The arguments that resolve `name` to a commit's id, or exit 1 when it
names none. -/
def resolveArguments (name : String) : Array String :=
  #["rev-parse", "--verify", "--quiet", s!"{name}^\{commit}"]

/-- The arguments of a merge base's read: the merge base of the commits `a`
and `b`. -/
def mergeBaseArguments (a b : String) : Array String :=
  #["merge-base", a, b]

/-- The arguments of a raw diff of the commit `new` against `old`, renames
off. -/
def diffTreeArguments (old new : String) : Array String :=
  #["diff-tree", "-r", "-z", "--no-renames", old, new]

/-- The arguments of a batch read of blobs, fed their ids, one a line. -/
def batchArguments : Array String :=
  #["cat-file", "--batch"]

/-- The format of a log's records: the id, the parents, the author's name,
the author time and the subject, separated by NULs. -/
def logFormat : String :=
  "--format=%H%x00%P%x00%an%x00%at%x00%s"

/-- The arguments of a log of the commit `id`, along first parents, at most
`limit` commits. -/
def logArguments (id : String) (limit : Nat) : Array String :=
  #["rev-list", "--first-parent", s!"--max-count={limit}", "--no-commit-header", "--encoding=UTF-8",
    logFormat, id, "--"]

/-- The arguments of a log range of the commit `tip` less the ancestors of
the commit `base`, along first parents, at most `limit` commits. -/
def logRangeArguments (tip base : String) (limit : Nat) : Array String :=
  #["rev-list", "--first-parent", s!"--max-count={limit}", "--no-commit-header", "--encoding=UTF-8",
    logFormat, tip, s!"^{base}", "--"]

/-- The arguments of a blame of `path` at the commit `id`, a user's
`blame.ignoreRevsFile` cleared. -/
def blameArguments (id path : String) : Array String :=
  #["blame", "--porcelain", "--ignore-revs-file=", id, "--", path]

/-- The arguments of a range-diff of `base..old` against `base..new`, each a
commit's id. -/
def rangeDiffArguments (base old new : String) : Array String :=
  #["range-diff", "--no-color", "--no-notes", "--creation-factor=60", base, old, new]

/-- The arguments that print the id of the empty tree, fed nothing. -/
def emptyTreeArguments : Array String :=
  #["hash-object", "-t", "tree", "--stdin"]

/-- The arguments that check that a local branch named `branch` exists. -/
def branchExistsArguments (branch : String) : Array String :=
  #["rev-parse", "--verify", "--quiet", s!"refs/heads/{branch}"]

/-- The arguments that print, run in a worktree, the absolute paths of the
files of its git directory that are there while a rebase of either backend
or a bisect is in progress in it, one a line: the ones git's branch.c reads
to count a branch a worktree rebases or bisects as checked out there. -/
def busyArguments : Array String :=
  #["rev-parse", "--path-format=absolute", "--git-path", "rebase-merge/head-name", "--git-path",
    "rebase-apply/head-name", "--git-path", "BISECT_START"]

/-- The arguments that delete the local branch `branch`, forced (`-D`) or
not (`-d`, refused for a branch not fully merged); git refuses either while
a worktree has it checked out. -/
def deleteBranchArguments (branch : String) (force : Bool) : Array String :=
  #["branch", if force then "-D" else "-d", branch]

/-- The arguments of a checkout of `target`: a local branch with
`--no-guess`, which pins `checkout.guess`, so a name only a remote has is
refused, never made from it; a remote-tracking branch as a new local branch
of its name tracking it, named by its full ref, so a local branch named like
it is never read in its place. -/
def checkoutArguments : CheckoutTarget → Array String
  | .branch name => #["switch", "--no-guess", name]
  | .remote target =>
    #["switch", "--track", "-c", target.branch, s!"refs/remotes/{target.remote}/{target.branch}"]

/-- The arguments that make the branch `spec` asks for: `git switch -c` when
it is checked out, `git branch` otherwise, each with `--no-track`, which
pins `branch.autoSetupMerge`. -/
def createArguments (spec : BranchSpec) : Array String :=
  if spec.checkout then #["switch", "--no-track", "-c", spec.name, spec.start]
  else #["branch", "--no-track", spec.name, spec.start]

/-- The arguments that rename the local branch `old` to `new`. -/
def renameArguments (old new : String) : Array String :=
  #["branch", "-m", old, new]

/-- The arguments that make `upstream` the local branch `branch`'s upstream,
named by its full ref: `refs/heads/<b>` for a local one (`.`), else
`refs/remotes/<r>/<b>`. -/
def setUpstreamArguments (branch : String) (upstream : RemoteBranch) : Array String :=
  let ref :=
    if upstream.remote == "." then s!"refs/heads/{upstream.branch}"
    else s!"refs/remotes/{upstream.remote}/{upstream.branch}"
  #["branch", s!"--set-upstream-to={ref}", branch]

/-- The arguments that make a worktree at `path` on `branch`: a new branch
at `start`, or the existing branch. -/
def addWorktreeArguments (path : System.FilePath) (branch : String) : Option String → Array String
  | some start => #["worktree", "add", "--quiet", "-b", branch, path.toString, start]
  | none => #["worktree", "add", "--quiet", path.toString, branch]

/-- The arguments that remove the linked worktree at `path`, untracked files
pinned visible: under a user's `status.showUntrackedFiles=no`, git would
not see an untracked file and would delete it with the worktree. -/
def removeWorktreeArguments (path : System.FilePath) : Array String :=
  #["-c", "status.showUntrackedFiles=normal", "worktree", "remove", path.toString]

/-- The arguments that check whether there is a stash: the newest stash's
id, or an exit of 1 when there is none. -/
def stashRefArguments : Array String :=
  #["rev-parse", "--verify", "--quiet", "refs/stash"]

/-- The arguments of the stash list's read: each stash's id and reflog
subject, separated and ended by NULs, newest first (`Plumbing.parseStashes`),
`log.showSignature` and colour pinned. -/
def stashListArguments : Array String :=
  #["log", "--walk-reflogs", "--no-show-signature", "--no-color", "-z", "--format=%H%x00%gs",
    "refs/stash", "--"]

/-- The arguments of the stash write `op` ("The command lines", in the module
docs): a save with its scope's switch, `--include-untracked` and its message
as the value of `--message=`; an apply, a pop and a drop of the full
`refs/stash@{n}`, so a branch named `stash` is never read instead, apply and
pop with `--index`. -/
def stashArguments : StashOp → Array String
  | .save spec =>
    #["stash", "push", "--quiet"] ++
      (match spec.scope with
      | .both => #[]
      | .index => #["--staged"]
      | .worktree => #["--keep-index"]) ++
      (if spec.includeUntracked then #["--include-untracked"] else #[]) ++
      (if spec.message.isEmpty then #[] else #[s!"--message={spec.message}"])
  | .apply stash => #["stash", "apply", "--index", "--quiet", s!"refs/stash@\{{stash.index}}"]
  | .pop stash => #["stash", "pop", "--index", "--quiet", s!"refs/stash@\{{stash.index}}"]
  | .drop stash => #["stash", "drop", "--quiet", s!"refs/stash@\{{stash.index}}"]

/-- The arguments of `watched`. -/
def watchedArguments : Array String :=
  #["rev-parse", "--git-dir", "--git-common-dir"]

/-- The command that runs `git` with `arguments` in `root`. -/
def command (git : String) (root : System.FilePath) (arguments : Array String) : Process.Command :=
  { program := git, arguments, environment, directory := root }

/-- The command that makes or removes a worktree from `root` with
`arguments`, under `commitEnvironment`, since git runs the `post-checkout`
hook. -/
def worktreeCommand (git : String) (root : System.FilePath) (arguments : Array String) :
    Process.Command :=
  { program := git, arguments, environment := commitEnvironment, directory := root }

/-- The command that makes the commit `spec` asks for in `root`, under
`commitEnvironment`. -/
def commitCommand (git : String) (root : System.FilePath) (spec : CommitSpec) : Process.Command :=
  { program := git, arguments := commitArguments spec, environment := commitEnvironment
    directory := root }

/-- The command that runs a fetch, a pull or a push with `arguments` in
`root`, under `networkEnvironment`. -/
def networkCommand (git : String) (root : System.FilePath) (arguments : Array String) :
    Process.Command :=
  { program := git, arguments, environment := networkEnvironment, directory := root }

/-- `bytes` decoded by the store's escape rule, with trailing white space
dropped. -/
def said (bytes : ByteArray) : String :=
  (File.decodeBytes bytes).trimAsciiEnd.toString

/-- What a run came to: the run, when it exited 0, or why not, a refusal
saying what `message` takes of the run ("The replies", in the module
docs). -/
def outcome (reply : Except ProcessError Process.Ran)
    (message : Process.Ran → String := fun ran => said ran.stderr) : Except Error Process.Ran :=
  match reply with
  | .error error => .error (.couldNotRun error)
  | .ok ran =>
    match ran.exit with
    | .code 0 => .ok ran
    | exit => .error (.failed exit (message ran))

/-- Runs `git` with `arguments` in `root`, under the limits: the run, when it
exited 0, or why not ("The replies", in the module docs). -/
def run (git : String) (root : System.FilePath) (arguments : Array String) :
    JobM (Except Error Process.Ran) := do
  return outcome (← Process.runWithin (command git root arguments) statusOutput gitTime)

/-- A refused commit's message: its standard error, then its standard output,
each when it said something. -/
def bothSaid (ran : Process.Ran) : String :=
  "\n".intercalate ([said ran.stderr, said ran.stdout].filter (!·.isEmpty))

/-- What a write's run came to: a success, or why not. -/
def written (ran : Except Error Process.Ran) : Except Error Unit :=
  ran.map fun _ => ()

/-- What `git rev-parse --git-dir --git-common-dir` printed in `root`, read
("The command lines", in the module docs). -/
def watchedOf (root : System.FilePath) (stdout : ByteArray) : Except Error Watched :=
  let lines := ((File.decodeBytes stdout).splitOn "\n").filter (!·.isEmpty)
  match lines with
  | [gitDir, commonDir] =>
    let resolved (path : String) : System.FilePath :=
      if (path : System.FilePath).isAbsolute then path else root / path
    let (gitDir, commonDir) := (resolved gitDir, resolved commonDir)
    .ok {
        directory := commonDir,
        paths := #[gitDir / "HEAD", gitDir / "index", commonDir / "packed-refs"]
        trees := #[commonDir / "refs"] }
  | _ => .error (.unparsable s!"rev-parse printed {lines.length} lines, not two")

/-- The commit id `name` names, through `rev-parse`, or the refusal of a name
that names none ("`changes`", in the module docs). -/
def resolveIn (git : String) (root : System.FilePath) (name : String) :
    JobM (Except Error String) := do
  match ← run git root (resolveArguments name) with
  | .error (.failed (.code 1) _) =>
    return .error (Error.notACommit name)
  | .error error =>
    return .error error
  | .ok ran =>
    let id := (File.decodeBytes ran.stdout).trimAscii.toString
    return if id.isEmpty then .error (.unparsable "rev-parse printed no object id") else .ok id

/-- The ids of the blobs `changes` reads, each once, in order: every side of
a change that is there and is not a submodule's commit. -/
def blobIds (changes : Array Plumbing.RawChange) : Array String :=
  (changes.flatMap fun change =>
        #[(change.oldMode, change.oldId), (change.newMode, change.newId)]).foldl
    (fun (ids : Array String) (mode, id) =>
      if mode == Plumbing.absentMode || mode == Plumbing.gitlinkMode || ids.contains id then ids
      else ids.push id)
    #[]

/-- The content of a side of a change, its mode `mode` and its id `id`, from
the blobs read: `none` where the side lacks the path, and a submodule's
commit as git prints it. -/
def sideContent (blobs : Array (String × ByteArray)) (mode id : String) :
    Except Error (Option String) :=
  if mode == Plumbing.absentMode then .ok none
  else
    if mode == Plumbing.gitlinkMode then .ok (some s!"Subproject commit {id}\n")
    else
      match blobs.find? (·.1 == id) with
      | some (_, bytes) => .ok (some (File.decodeBytes bytes))
      | none => .error (.unparsable s!"cat-file did not print {id}")

/-- The contents of `changes`' blobs, read with one `cat-file --batch`: none
is run when there are none. -/
def readBlobs (git : String) (root : System.FilePath) (changes : Array Plumbing.RawChange) :
    JobM (Except Error (Array (String × ByteArray))) := do
  let ids := blobIds changes
  if ids.isEmpty then
    return .ok #[]
  let fed := String.join (ids.toList.map (· ++ "\n")) |>.toUTF8
  match
    outcome (← Process.runWithInput (command git root batchArguments) fed statusOutput gitTime) with
  | .error error =>
    return .error error
  | .ok ran =>
    return (Plumbing.parseBatch ran.stdout).mapError .unparsable

/-- The id of the empty tree in the repository at `root`, in its own hash
("`changes`", in the module docs). -/
def emptyTreeIn (git : String) (root : System.FilePath) : JobM (Except Error String) := do
  match
    outcome
      (←
        Process.runWithInput (command git root emptyTreeArguments) .empty statusOutput gitTime) with
  | .error error =>
    return .error error
  | .ok ran =>
    let id := (File.decodeBytes ran.stdout).trimAscii.toString
    return if id.isEmpty then .error (.unparsable "hash-object printed no object id") else .ok id

/-- The change of `revision` against its merge base with `against`, or
against no base when `against` is empty ("`changes`", in the module
docs). -/
def changesIn (git : String) (root : System.FilePath) (revision against : String) :
    JobM (Except Error Changes) := do
  let new ←
    match ← resolveIn git root revision with
    | .ok id =>
      pure id
    | .error error =>
      return .error error
  let (base, from_) ←
    if against.isEmpty then
      match ← emptyTreeIn git root with
      | .ok empty =>
        pure ("", empty)
      | .error error =>
        return .error error
    else
      let old ←
        match ← resolveIn git root against with
        | .ok id =>
          pure id
        | .error error =>
          return .error error
      match ← run git root (mergeBaseArguments new old) with
      | .error (.failed (.code 1) "") =>
        return .error (.failed (.code 1) s!"{revision} and {against} have no merge base")
      | .error error =>
        return .error error
      | .ok ran =>
        let base := (File.decodeBytes ran.stdout).trimAscii.toString
        if base.isEmpty then
          return .error (.unparsable "merge-base printed no object id")
        pure (base, base)
  let raw ←
    match ← run git root (diffTreeArguments from_ new) with
    | .error error =>
      return .error error
    | .ok ran =>
      match Plumbing.parseRawDiff ran.stdout with
      | .ok raw =>
        pure raw
      | .error why =>
        return .error (.unparsable why)
  let blobs ←
    match ← readBlobs git root raw with
    | .ok blobs =>
      pure blobs
    | .error error =>
      return .error error
  let files ←
    match
      raw.mapM fun change => do
        return ({
              path := change.path, old := ← sideContent blobs change.oldMode change.oldId
              new := ← sideContent blobs change.newMode change.newId } :
            FileChange) with
    | .ok files =>
      pure files
    | .error error =>
      return .error error
  return .ok { base, tip := new, files := files.qsort fun a b => decide (a.path < b.path) }

/-- What a run that printed `ran` reads as by `parse`, or `unparsable`. -/
def parsed {α : Type} (parse : ByteArray → Except String α) (ran : Except Error Process.Ran) :
    Except Error α :=
  ran.bind fun ran => (parse ran.stdout).mapError .unparsable

/-- The log of `revision` ("`log`", in the module docs). -/
def logIn (git : String) (root : System.FilePath) (revision : String) (limit : Nat) :
    JobM (Except Error (Array LogEntry)) := do
  match ← resolveIn git root revision with
  | .error error =>
    return .error error
  | .ok id =>
    return parsed HistoryRead.parseLog (← run git root (logArguments id limit))

/-- The message of the commit `revision` names ("`fullMessage`", in the module
docs). -/
def fullMessageIn (git : String) (root : System.FilePath) (revision : String) :
    JobM (Except Error String) := do
  match ← resolveIn git root revision with
  | .error error =>
    return .error error
  | .ok id =>
    return parsed HistoryRead.parseCommitMessage (← run git root (commitObjectArguments id))

/-- The blame of `path` at `revision` ("`blame`", in the module docs). -/
def blameIn (git : String) (root : System.FilePath) (revision path : String) :
    JobM (Except Error (Option Blame)) := do
  let id ←
    match ← resolveIn git root revision with
    | .ok id =>
      pure id
    | .error error =>
      return .error error
  match ← run git root (revisionArguments id path) with
  | .error (.failed (.code 1) _) =>
    return .ok none
  | .error error =>
    return .error error
  | .ok _ =>
    return (parsed HistoryRead.parseBlame (← run git root (blameArguments id path))).map some

/-- The range-diff of `base..old` against `base..new` ("`rangeDiff`", in the
module docs). -/
def rangeDiffIn (git : String) (root : System.FilePath) (base old new : String) :
    JobM (Except Error RangeDiff) := do
  let mut ids := #[]
  for name in [base, old, new] do
    match ← resolveIn git root name with
    | .ok id =>
      ids := ids.push id
    | .error error =>
      return .error error
  let (base, old, new) := (ids[0]!, ids[1]!, ids[2]!)
  return parsed HistoryRead.parseRangeDiff (← run git root (rangeDiffArguments base old new))

/-- Runs a fetch, a pull or a push with `arguments` in `root`: one plain run,
fed nothing, so its standard input is closed, under `networkTime`; a
refusal says git's standard error, then its standard output. -/
def runNetwork (git : String) (root : System.FilePath) (arguments : Array String) :
    JobM (Except Error Unit) := do
  return written
      (outcome (← Process.runWithin (networkCommand git root arguments) statusOutput networkTime)
        bothSaid)

/-- The checked-out branch's name, or the refusal of a detached `HEAD`:
status 128, as git refuses a pull or a push of one. -/
def headBranchIn (git : String) (root : System.FilePath) : JobM (Except Error String) := do
  match ← run git root headRefArguments with
  | .error (.failed (.code 1) _) =>
    return .error (.failed (.code 128) "fatal: You are not currently on a branch.")
  | .error error =>
    return .error error
  | .ok ran =>
    let ref := (File.decodeBytes ran.stdout).trimAscii.toString
    if ref.startsWith Plumbing.headsPrefix then
      return .ok (ref.drop Plumbing.headsPrefix.length).toString
    else
      return .error (.unparsable s!"symbolic-ref printed {ref.quote}")

/-- The checked-out branch, its upstream's remote and merged ref, or the
refusal of a detached `HEAD`, an unborn branch or one with no upstream, each
status 128 ("`pull`", in the module docs). -/
def upstreamIn (git : String) (root : System.FilePath) :
    JobM (Except Error (String × String × String)) := do
  let branch ←
    match ← headBranchIn git root with
    | .ok branch =>
      pure branch
    | .error error =>
      return .error error
  match parsed Plumbing.parseUpstream (← run git root (upstreamArguments branch)) with
  | .error error =>
    return .error error
  | .ok .unborn =>
    return .error (.failed (.code 128) s!"fatal: {branch} has no commit yet")
  | .ok .none =>
    return .error
        (.failed (.code 128) s!"fatal: The current branch {branch} has no upstream branch.")
  | .ok (.at remote ref) =>
    return .ok (branch, remote, ref)

/-- A push as `spec` asks ("`push`", in the module docs): the checked-out
branch to its upstream, or to `spec`'s target. -/
def pushIn (git : String) (root : System.FilePath) (spec : PushSpec) : JobM (Except Error Unit) :=
  do
  let found ←
    match spec.target with
    | none =>
      pure (← upstreamIn git root)
    | some target =>
      pure
          ((← headBranchIn git root).map fun branch =>
            (branch, target.remote, s!"refs/heads/{target.branch}"))
  match found with
  | .error error =>
    return .error error
  | .ok (branch, remote, destination) =>
    runNetwork git root (pushArguments spec branch remote destination)

/-- The log range `base..tip` ("`logRange`", in the module docs): each name
resolved, then the range read. -/
def logRangeIn (git : String) (root : System.FilePath) (base tip : String) (limit : Nat) :
    JobM (Except Error (Array LogEntry)) := do
  let base ←
    match ← resolveIn git root base with
    | .ok id =>
      pure id
    | .error error =>
      return .error error
  match ← resolveIn git root tip with
  | .error error =>
    return .error error
  | .ok tip =>
    return parsed HistoryRead.parseLog (← run git root (logRangeArguments tip base limit))

/-- The remotes ("`remotes`", in the module docs): their names, then their
remote-tracking refs. -/
def remotesIn (git : String) (root : System.FilePath) : JobM (Except Error (Array Remote)) := do
  match ← run git root remoteListArguments with
  | .error error =>
    return .error error
  | .ok names =>
    match ← run git root remoteRefsArguments with
    | .error error =>
      return .error error
    | .ok refs =>
      return (Plumbing.parseRemotes names.stdout refs.stdout).mapError .unparsable

/-- Makes a worktree ("`addWorktree`", in the module docs): first checks
whether `branch` is a local branch, refusing a new branch that is one, or
an existing branch that is not, before `git worktree add` runs; and when
git refuses to make a new branch's worktree, deletes the branch git made
before it refused. -/
def addWorktreeIn (git : String) (root : System.FilePath) (path : System.FilePath) (branch : String)
    (start : Option String) : JobM (Except Error Unit) := do
  let isBranch ←
    match ← run git root (branchExistsArguments branch) with
    | .error (.failed (.code 1) _) =>
      pure false
    | .error error =>
      return .error error
    | .ok _ =>
      pure true
  match start, isBranch with
  | some _, true =>
    return .error (.failed (.code 128) s!"fatal: a branch named '{branch}' already exists")
  | none, false =>
    return .error (.failed (.code 128) s!"fatal: invalid reference: {branch}")
  | _, _ =>
    pure ()
  let made :=
    outcome
      (←
        Process.runWithin (worktreeCommand git root (addWorktreeArguments path branch start))
            statusOutput worktreeTime)
  if start.isSome && made matches .error (.failed ..) then
    discard <| run git root (deleteBranchArguments branch true)
  return written made

/-- The branches ("`branches`", in the module docs): the local branches'
names, the configured upstreams (an exit of 1 is none), then the remotes'
two reads, put together by `Plumbing.branchesOf`. -/
def branchesIn (git : String) (root : System.FilePath) : JobM (Except Error Branches) := do
  let names ←
    match parsed Plumbing.parseBranches (← run git root branchArguments) with
    | .ok names =>
      pure names
    | .error error =>
      return .error error
  let config ←
    match ← run git root upstreamConfigArguments with
    | .ok read =>
      pure read.stdout
    | .error (.failed (.code 1) _) =>
      pure .empty
    | .error error =>
      return .error error
  match ← remotesIn git root with
  | .error error =>
    return .error error
  | .ok remotes =>
    return (Plumbing.branchesOf names config remotes).mapError .unparsable

/-- Runs a checkout's or a checked-out create's `arguments` in `root`, as
making a worktree runs: under `commitEnvironment`, since git runs the
`post-checkout` hook, within `worktreeTime`. -/
def runSwitch (git : String) (root : System.FilePath) (arguments : Array String) :
    JobM (Except Error Unit) := do
  return written
      (outcome (← Process.runWithin (worktreeCommand git root arguments) statusOutput worktreeTime))

/-- The stashes ("`stashes`", in the module docs): none when `git rev-parse
--verify --quiet refs/stash` exits 1, else the list read. -/
def stashesIn (git : String) (root : System.FilePath) : JobM (Except Error (Array Stash)) := do
  match ← run git root stashRefArguments with
  | .error (.failed (.code 1) _) =>
    return .ok #[]
  | .error error =>
    return .error error
  | .ok _ =>
    return parsed Plumbing.parseStashes (← run git root stashListArguments)

/-- A stash write ("The command lines", in the module docs): a save runs at
once, as a checkout runs; an apply, a pop and a drop first read the list and
are refused as `staleStash` unless the entry at their place has their id,
then run, an apply and a pop as a checkout runs, a drop plainly. -/
def stashIn (git : String) (root : System.FilePath) (op : StashOp) : JobM (Except Error Unit) := do
  let stash ←
    match op with
    | .save _ =>
      return ← runSwitch git root (stashArguments op)
    | .apply stash | .pop stash | .drop stash =>
      pure stash
  match ← stashesIn git root with
  | .error error =>
    return .error error
  | .ok listed =>
    unless listed[stash.index]?.any (·.id == stash.id) do
      return .error (.staleStash stash.index stash.id)
  match op with
  | .drop _ =>
    return written (← run git root (stashArguments op))
  | _ =>
    runSwitch git root (stashArguments op)

/-- Whether a rebase or a bisect may be in progress in the worktree at
`worktree`: whether any file `busyArguments` names is there, or it cannot
be told (git refused, printed other than three absolute paths, or a stamp
was refused). -/
def mayBeBusy (git : String) (worktree : System.FilePath) : JobM Bool := do
  let .ok ran ← run git worktree busyArguments | return true
  let paths := ((File.decodeBytes ran.stdout).splitOn "\n").filter (!·.isEmpty)
  if paths.length != 3 then
    return true
  for path in paths do
    match ← File.stamp path with
    | .ok none =>
      pure ()
    | _ =>
      return true
  return false

/-- Deletes a branch as `spec` asks ("`deleteBranch`", in the module docs): a
delete without force git refuses with status 1 is `notMerged` when the
branch exists, no worktree has it checked out, and no worktree may be
rebasing or bisecting (`mayBeBusy`), since git's branch.c counts a branch
a worktree rebases or bisects as checked out there, though the worktree
list shows that worktree detached; that leaves a not fully merged branch
the only refusal of that status. Any other refusal is git's. -/
def deleteBranchIn (git : String) (root : System.FilePath) (spec : DeleteSpec) :
    JobM (Except Error Unit) := do
  match ← run git root (deleteBranchArguments spec.name spec.force) with
  | .ok _ =>
    return .ok ()
  | .error (.failed (.code 1) output) =>
    if spec.force then
      return .error (.failed (.code 1) output)
    let exists_ := (← run git root (branchExistsArguments spec.name)) matches .ok _
    let worktrees :=
      match parsed Plumbing.parseWorktrees (← run git root worktreeListArguments) with
      | .ok worktrees => some worktrees
      | .error _ => none
    match worktrees with
    | some worktrees =>
      if exists_ && !worktrees.any (·.head == .branch spec.name) then
        if !(← worktrees.anyM fun worktree => mayBeBusy git worktree.path) then
          return .error (.notMerged spec.name output)
      return .error (.failed (.code 1) output)
    | none =>
      return .error (.failed (.code 1) output)
  | .error error =>
    return .error error

/-- The git implementation, running `git` in `root` ("The command lines",
"The replies", in the module docs). -/
def handler (git : String) (root : System.FilePath) : Handler
  | .status => do
    match ← run git root statusArguments with
    | .error error =>
      return .error error
    | .ok ran =>
      match Porcelain.parseStatus ran.stdout with
      | .error why =>
        return .error (.unparsable why)
      | .ok printed =>
        match printed.tracking, printed.status.head with
        | some _, .branch branch =>
          let config ←
            match ← run git root upstreamConfigArguments with
            | .ok read =>
              pure read.stdout
            | .error (.failed (.code 1) _) =>
              pure .empty
            | .error error =>
              return .error error
          match Plumbing.parseBranchConfig branch config >>= printed.withConfig with
          | .ok read =>
            return .ok read
          | .error why =>
            return .error (.unparsable why)
        | _, _ =>
          return .ok printed.status
  | .stage paths => do
    return written (← run git root (stageArguments paths))
  | .unstage paths => do
    return written (← run git root (unstageArguments paths))
  | .fileAt revision path => do
    match ← run git root (revisionArguments revision path) with
    | .error (.failed (.code 1) _) =>
      return .ok none
    | .error error =>
      return .error error
    | .ok found =>
      let id := (File.decodeBytes found.stdout).trimAscii.toString
      if id.isEmpty then
        return .error (.unparsable "rev-parse printed no object id")
      match ← run git root (blobArguments id) with
      | .error error =>
        return .error error
      | .ok blob =>
        return .ok (some (File.decodeBytes blob.stdout))
  | .watched => do
    match ← run git root watchedArguments with
    | .error error =>
      return .error error
    | .ok ran =>
      return watchedOf root ran.stdout
  | .stageHunk path hunk => do
    let fed := File.encodeText (patch path hunk false)
    return written
        (outcome
          (←
            Process.runWithInput (command git root (applyArguments false)) fed statusOutput
                gitTime))
  | .unstageHunk path hunk => do
    let fed := File.encodeText (patch path hunk true)
    return written
        (outcome
          (←
            Process.runWithInput (command git root (applyArguments true)) fed statusOutput gitTime))
  | request@(.commit spec) => do
    match request.invalid? with
    | some detail =>
      return .error (.invalid detail)
    | none =>
      return written
          (outcome
            (←
              Process.runWithInput (commitCommand git root spec) (commitInput spec) statusOutput
                  commitTime)
            bothSaid)
  | .worktrees => do
    match ← run git root worktreeListArguments with
    | .error error =>
      return .error error
    | .ok ran =>
      return (Plumbing.parseWorktrees ran.stdout).mapError .unparsable
  | .branches => branchesIn git root
  | request@(.changes revision against) => do
    match request.invalid? with
    | some detail =>
      return .error (.invalid detail)
    | none =>
      changesIn git root revision against
  | request@(.addWorktree path branch start) => do
    match request.invalid? with
    | some detail =>
      return .error (.invalid detail)
    | none =>
      addWorktreeIn git root path branch start
  | request@(.removeWorktree path) => do
    match request.invalid? with
    | some detail =>
      return .error (.invalid detail)
    | none =>
      return written
          (outcome
            (←
              Process.runWithin (worktreeCommand git root (removeWorktreeArguments path))
                  statusOutput worktreeTime))
  | request@(.log revision limit) => do
    match request.invalid? with
    | some detail =>
      return .error (.invalid detail)
    | none =>
      logIn git root revision limit
  | request@(.blame revision path) => do
    match request.invalid? with
    | some detail =>
      return .error (.invalid detail)
    | none =>
      blameIn git root revision path
  | request@(.rangeDiff base old new) => do
    match request.invalid? with
    | some detail =>
      return .error (.invalid detail)
    | none =>
      rangeDiffIn git root base old new
  | .discard (.hunk path hunk) => do
    let fed := File.encodeText (discardPatch path hunk)
    return written
        (outcome
          (←
            Process.runWithInput (command git root discardApplyArguments) fed statusOutput gitTime))
  | .discard (.files paths) => do
    if paths.isEmpty then
      return .ok ()
    return written (← run git root (restoreArguments paths))
  | .discard (.untracked paths) => do
    if paths.isEmpty then
      return .ok ()
    return written (← run git root (cleanArguments paths))
  | request@(.fullMessage revision) => do
    match request.invalid? with
    | some detail =>
      return .error (.invalid detail)
    | none =>
      fullMessageIn git root revision
  | request@(.fetch spec) => do
    match request.invalid? with
    | some detail =>
      return .error (.invalid detail)
    | none =>
      runNetwork git root (fetchArguments spec)
  | request@(.pull spec) => do
    match request.invalid? with
    | some detail =>
      return .error (.invalid detail)
    | none =>
      match ← upstreamIn git root with
      | .error error =>
        return .error error
      | .ok (_, remote, ref) =>
        runNetwork git root (pullArguments spec remote ref)
  | request@(.push spec) => do
    match request.invalid? with
    | some detail =>
      return .error (.invalid detail)
    | none =>
      pushIn git root spec
  | .remotes => remotesIn git root
  | request@(.logRange base tip limit) => do
    match request.invalid? with
    | some detail =>
      return .error (.invalid detail)
    | none =>
      logRangeIn git root base tip limit
  | request@(.checkout target) => do
    match request.invalid? with
    | some detail =>
      return .error (.invalid detail)
    | none =>
      runSwitch git root (checkoutArguments target)
  | request@(.createBranch spec) => do
    match request.invalid? with
    | some detail =>
      return .error (.invalid detail)
    | none =>
      if spec.checkout then
        runSwitch git root (createArguments spec)
      else
        return written (← run git root (createArguments spec))
  | request@(.renameBranch old new) => do
    match request.invalid? with
    | some detail =>
      return .error (.invalid detail)
    | none =>
      return written (← run git root (renameArguments old new))
  | request@(.deleteBranch spec) => do
    match request.invalid? with
    | some detail =>
      return .error (.invalid detail)
    | none =>
      deleteBranchIn git root spec
  | request@(.setUpstream branch upstream) => do
    match request.invalid? with
    | some detail =>
      return .error (.invalid detail)
    | none =>
      return written (← run git root (setUpstreamArguments branch upstream))
  | request@(.stash op) => do
    match request.invalid? with
    | some detail =>
      return .error (.invalid detail)
    | none =>
      stashIn git root op
  | .stashes => stashesIn git root

end Editor.VersionControl.Git
