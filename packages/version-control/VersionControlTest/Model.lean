import VersionControlTest.Check
import VersionControlTest.VersionControl.Blame
import VersionControlTest.VersionControl.Branch
import VersionControlTest.VersionControl.BranchTransient
import VersionControlTest.VersionControl.Commit
import VersionControlTest.VersionControl.CommitTransient
import VersionControlTest.VersionControl.Compiled
import VersionControlTest.VersionControl.Dispatch
import VersionControlTest.VersionControl.Git
import VersionControlTest.VersionControl.Git.Model
import VersionControlTest.VersionControl.Gutter
import VersionControlTest.VersionControl.HistoryRead
import VersionControlTest.VersionControl.Hunk
import VersionControlTest.VersionControl.Log
import VersionControlTest.VersionControl.Plumbing
import VersionControlTest.VersionControl.Porcelain
import VersionControlTest.VersionControl.Remote
import VersionControlTest.VersionControl.RemoteTransient
import VersionControlTest.VersionControl.RepositoryRead
import VersionControlTest.VersionControl.Review
import VersionControlTest.VersionControl.ReviewHunks
import VersionControlTest.VersionControl.Show
import VersionControlTest.VersionControl.Stage
import VersionControlTest.VersionControl.Stash
import VersionControlTest.VersionControl.StashTransient
import VersionControlTest.VersionControl.Status
import VersionControlTest.VersionControl.StatusAction
import VersionControlTest.VersionControl.StatusTree
import VersionControlTest.VersionControl.Views
import VersionControlTest.VersionControl.Worktrees
import VersionControlTest.VersionControlTest.FixtureSupport

/-!
# The test driver of the package `version-control`

`lake test` builds and runs this (`mise run lean-test`, through
`tools/package-set.sh test`). It links no glue and no Rust archive, so
nothing it needs reaches the core's `rustlib` target, which the task shows
by running it with a `cargo` that fails first on the `PATH`. It only
imports the test modules and runs their checks.

Each test module mirrors the module it tests: the checks of
`VersionControl/<X>.lean` are in `VersionControlTest/VersionControl/<X>.lean`,
and those of git's half of the repository model
(`VersionControlTest/Git/Model.lean`) in
`VersionControlTest/VersionControl/Git/Model.lean`. They run with no git:
against what git printed, captured as fixtures
(`VersionControlTest/Support/Git.lean` says how), the model of a repository
(`vc-api`'s fake, `VcApiTest/Fake.lean`) and the job model, on the
version-control checks' driver (`VersionControlTest/Support/VersionControl.lean`)
and the core's kit. They were the core's (`ModelTest.<name>`) while
version control was modules of the core, and moved here with their
sentences as they were, in the order the core ran them, but for two checks
of `versionControlPackageChecks` new with the move (which jobs it reports
and which codec it registers, which `ModelTest.packageSetChecks` held over
the core's list).

- `versionControlPackageChecks`: the two `Package` values
  (`VersionControl/Compiled.lean`): `vc-api`'s registration check and that
  it bites, the twelve `vc-` ex names, the gutter's three jobs restarted by
  their owner, the six jobs reported, and the one codec, `vc-review`;
- `versionControlParserChecks`: the reader of git's porcelain status
  (`VersionControl/Porcelain.lean`), on the fixtures, an upstream with
  its counts and one not fetched among them, and the records it refuses;
- `versionControlPlumbingChecks`: the readers of git's plumbing
  (`VersionControl/Plumbing.lean`): the worktree list, the branches,
  a raw diff, a batch of blobs, the remotes, a branch's upstream, a
  branch's configured upstream, the branches with their upstreams and the
  stash list, and what each refuses;
- `versionControlHistoryParserChecks`: the readers of git's history
  (`VersionControl/HistoryRead.lean`): a log, a blame with two
  authors and a commit named twice, and a range-diff of each relation, on
  fixtures, and what each refuses;
- `gitModelChecks`: git's half of that model
  (`VersionControl/Git/Model.lean`): the real parser reads what its
  printer prints as the model's status, in every state and for every
  repository of the contract, an upstream's among them with its remote and
  branch as configured, through the git implementation's status read on
  the job model, and the real readers its log range, remotes and upstream;
  its local branches' refs, and the git implementation's branches, each
  branch's existence read and each branch write on the job model; and its
  stash list, read back by the real reader, and the git implementation's
  stashes on the job model, none when the stash ref's read exits 1;
- `versionControlGitChecks`, `versionControlWorktreeGitChecks`,
  `versionControlHistoryGitChecks` and `versionControlShowChecks`: the git
  implementation (`VersionControl/Git.lean`) on the job model: its
  status read of each of the contract's repositories on the job model that
  prints it (`Repository.jobModel`), the
  command lines it runs for the status and its writes, for worktrees,
  branches and changes, for a log, a blame, a range-diff and a change
  against no base, for `show` and `watched`, and for a fetch, a pull, a
  push (each one plain run under the network environment, terminal prompts
  off and nothing fed, within the network time limit and past the read's,
  the reads before it keeping the read's), the remotes and a log range,
  the branches' four reads and each branch write (a checkout and a
  checked-out create under the commit's environment within the worktree
  time limit, a delete refused without force read as not fully merged only
  when the branch exists, is checked out nowhere and no worktree is
  rebasing or bisecting), each stash save's command line by scope and
  switch, an apply, a pop and a drop after the list's two reads, a stale
  entry refused with no write, and the stashes with none, their
  environments and limits, and how it reads what they answer;
- `hunkChecks`: the pure core of staging a hunk
  (`VersionControl/Hunk.lean`) and the patch the git implementation
  feeds `git apply` (`Git.patch`);
- `reviewHunkChecks`, `reviewOrderChecks` and `reviewRecordChecks`: the
  pure core of the review buffer (`VersionControl/ReviewHunks.lean`):
  a change's hunks with their context and git's numbers, on strings; the
  order of a change's files, over the change the version-control model
  gives; and the record, its counts and the hunk at an offset;
- `statusTreeChecks`: the status buffer's tree
  (`VersionControl/StatusTree.lean`), on values: the sections and their
  rows, the node of every row, the hunk headers and anchors, the spans,
  whole rows' and those within a row (the branch, the upstream's name, a
  commit's or stash's hash, a file's change kind and path), the folds and their pruning, `toggle`, and the next, previous and parent
  rows from every row; the Recent commits section, the upstream's head
  row and the Unpulled and Unpushed sections, and the Stashes section, its
  rows, stops and parent, drawn before the commit sections;
- `statusActionChecks`: what a stage, an unstage or a discard in the status
  buffer asks (`VersionControl/StatusAction.lean`), planned on rows of the
  tree a model repository draws and run over the model: a heading, a file,
  a hunk and a selection of each action, the whole-file rule, every
  refusal and question, no file on a stash row, and running the requests
  until one is refused;
  with the check of the explicit stage and unstage requests' refusals,
  which moved from `statusViewChecks` with them;
- `statusViewChecks` and `worktreeViewChecks`: the pure views of the status
  buffer (`VersionControl/Status.lean`), its record's codec among them,
  with hunks read twice, a follow, an upstream, its ranges, the
  remotes and the stashes, its write order's job arguments for
  every kind of write and a place, and when its record is settled, and
  of the worktree list (`VersionControl/Worktrees.lean`), on values the
  model gives;
- `statusSectionChecks`: the status buffer's sections on the driver below:
  expanding and collapsing files, an untracked file, an unmerged file and a
  section, the folds a refresh after a stage keeps, the hunks shown equal
  to those `vc-stage-hunk` stages, the motions, a diff of an older read
  dropped, a file the file model refuses to load, and the cursor following
  the node a stage acted on, to its new row and, through the diff read
  again, to the hunk that took its place, and a toggle, a motion, a diff
  the service refuses and a status read git refuses clearing that follow;
  the Recent commits section; and the upstream's head lines and the
  Unpulled and Unpushed sections a branch behind, diverged from, not
  fetched against or without an upstream draws, a refused range said;
- `statusVimKeyChecks`: the status buffer's bare keys for the Vim scheme,
  on that driver under the test scheme named as the Vim scheme is
  (`EvilApi.schemeName`): `s` on a file's row stages it and `u` on a
  staged file's row unstages it, each of the fourteen keys the mode tunes
  yields its command with nothing pending, none of them runs its command
  under the test scheme by its own name, and the localleader's `s` and the
  role keys `TAB`, `RET` and `g r` still run their commands; and, with a
  stand-in for the Vim scheme's own keys behind the mode's keymaps, `j`,
  `k` and `g g` still move the cursor, a bare `n`, `p`, `^`, `v` or `V`
  still reaches the scheme's own key, the localleader's `n`, `p` and `^`
  still move between sections, and a selection of a hunk's lines staged by
  the bare `s` feeds what the localleader's `s` feeds, a selection over
  several file rows refused by both alike;
- `stashSectionChecks`: the Stashes section on that driver: a repository
  with two stashes listing both, newest first, after the last file section
  and before the commit sections, one with none drawing no heading, a
  refused stashes read said and drawing none, and activating a stash row
  opening its change, against the commit it was made on, in a review
  buffer;
- `statusBufferChecks`, `worktreeBufferChecks`, `revisionBufferChecks`
  (`vc-show`, `VersionControl/Show.lean`), `stageHunkChecks`
  (`VersionControl/Stage.lean`) and `commitBufferChecks` (the
  message buffer, `VersionControl/Commit.lean`): the commands, the status
  buffer's stage and discard on a heading, a hunk and a selection, a
  discard's question answered no and yes, a staged discard git refuses
  after its unstage succeeded, read again and shown unstaged, and a commit
  made and an abort giving the message window back (a split opened for it
  closed, a reused window showing its buffer again, the window
  `vc-commit` was asked from focused, also after `vc-commit` asked again
  while the message was shown) while a refusal keeps it, and the message
  buffer's help block (its keys looked up, its staged files, the comment
  face, a message of `#` lines alone refused, the `#` lines dropped at
  accept, a help read after an abort or during a commit editing nothing),
  among them, on
  the loop's driver over the editor's models, the job model, the model of
  files and the model of a repository in `/r`, whose git answers as the
  model does; and, with no implementation of an interface they reach
  registered (`Editor.Test.withoutExtension`), what each says or does:
  `vc-status-visit` and `vc-stage-hunk` with no files implementation,
  `vc-worktrees-visit` with no workspace implementation, each saying so and
  starting no job, and a commit made and `vc-commit-abort` with no buffers
  implementation, which keep the message buffer;
- `dispatchChecks`: `vc-dispatch` (`VersionControl/Dispatch.lean`): the
  transient at the point with its twelve suffixes, registered right after
  `vc-status-parent` and on the mode's `?`, and, on the status buffer's
  driver with `transient-api`'s fake, each suffix pressed doing what its
  command does run directly, `b` and `z` opening the branch and stash
  transients, stage running `git add` of the file at point
  alone;
- `commitTransientChecks`: the commit transient
  (`VersionControl/CommitTransient.lean`), on the status buffer's driver
  with `transient-api`'s fake: the localleader `c` opening it, the help
  block naming the mode's localleader keys, commit with
  `--signoff` and with no switch, each other switch sending its own
  argument and the four together, amend filling the message buffer with
  `HEAD`'s full message and sending an amend once accepted, reword, extend
  starting the commit at once, the amending kinds, fixup and squash
  refused on an unborn branch with no job, a fixup and a squash of the
  commit row under the cursor and one of each picked through the prompt,
  an author given and one refused, and the other refusals: no recent
  commit to pick, an empty answer, a dashed revision (one that begins no
  recent id committing as typed), a commit in flight, and a read of
  `HEAD`'s message refused;
- `remoteJobChecks`: the remote job (`VersionControl/Remote.lean`), on
  the status buffer's driver with `transient-api`'s fake: a push git
  refuses writing its output into the output buffer, shown without the
  focus and said, a second refusal replacing its text, a success making
  none, a pull refused after its fetch moved `origin/main` reading the
  status buffer again, which runs whenever git ran, a run that could not
  start said alone and reading nothing, and its order's arguments;
- `remoteTransientChecks`: the fetch, pull and push transients
  (`VersionControl/RemoteTransient.lean`), on that driver, its git the
  job model's and the world after a push the model's: the localleader `P`,
  `f` and `F` opening them with only the repository read run, the push
  transient opened from a file buffer describing `u` as the upstream once
  the read lands and pushing, `u` as each provider computes it, push to
  upstream sending the
  push and the Unpushed section gone after it, `--force-with-lease` and
  `--set-upstream` sent when toggled, fetch from upstream fetching its
  remote alone, the configured one where the upstream's name would
  mislead, pull with and without `--rebase`, fetch all and elsewhere,
  push elsewhere's candidates and an answer naming no remote, the
  refusals with no upstream, a second fetch replacing the first, and the
  pure helpers;
- `repositoryReadChecks`: the repository read
  (`VersionControl/RepositoryRead.lean`), on that driver: from a file
  buffer, the head, the upstream, the branches and the remotes written and
  the transient recomputed, with no status buffer made; with a kept status
  buffer, the branches and remotes alone; a read of an older generation
  dropped; a refusal said as the transient's and writing nothing, git
  that could not run said nothing; and from a buffer with no workspace,
  the push and branch transients opening as declared with no read, no git
  and nothing said;
- `branchJobChecks`: the branch job (`VersionControl/Branch.lean`), on
  that driver, started by a command of the checks' own: its order's
  arguments for each branch write, a success said and the status read
  again, a checkout git refuses writing git's whole message into the output
  buffer, shown without the focus and said, a second refusal replacing its
  text, a delete refused as not fully merged asking whether to force it,
  and a run that could not start said alone and reading nothing;
- `branchTransientChecks`: the branch transient
  (`VersionControl/BranchTransient.lean`), on that driver, its git the job
  model's and the world after each write the model's: the localleader `b`
  opening it with only the repository read run; opened from a file buffer,
  its group Configure naming the branch once the read lands and checkout
  offering the repository's branches, with no status buffer made; checkout of a local branch moving the head
  line, and of a remote-only branch picked through completion, narrowed
  and put in the prompt, as a new branch tracking it; create and checkout
  at the cursor's commit row, at `HEAD` from a file row, and create at
  `HEAD`; delete confirmed, refused as not fully merged and forced once
  confirmed again, or declined at either question; rename and set upstream
  sending their commands; each prompt's label and exact candidates; nothing
  picked, an unknown answer, a detached set upstream, and a create or a
  create and checkout on an unborn branch, asking nothing; the pure helpers;
  and the transient at the point on the mode's `b`;
- `stashJobChecks`: the stash job (`VersionControl/Stash.lean`), on that
  driver, started by a command of the checks' own: its order's arguments
  for every operation, a save said and the status read again, its Stashes
  section listing the new entry first, a pop git refuses writing git's
  whole message into the output buffer, shown without the focus and said,
  and a drop of a stale entry said by its place and id, running no `git
  stash` and reading the status again;
- `stashTransientChecks`: the stash transient
  (`VersionControl/StashTransient.lean`), on that driver, its git the job
  model's and the world after each write the model's: each save choice,
  both with a message, index-only, worktree-only and with untracked files,
  sending its command line alone of the four, said, and the Stashes section
  gaining the entry; opening it running no git; an index-only save with
  untracked files, a record with nothing to save and an unborn one said,
  asking nothing; drop on a stash row asking first, accepted (the list's
  two reads, then the drop, the section losing it) and declined (nothing
  sent), and on a file row saying no stash; apply and pop on a stash row
  starting at once; the pure helpers; and the transient at the point on
  the mode's `z`;
- `gutterChecks`: the version-control gutter
  (`VersionControl/Gutter.lean`) on that driver and the model of
  watches, whose waiting jobs it holds parked: the head fetched, the marks
  of a diff, and what a commit made outside the editor and HEAD moving
  while a fetch or a diff runs change;
- `reviewBufferChecks`: the review buffer
  (`VersionControl/Review.lean`) on that driver (and `vc-review`
  kept across a restart without its buffer's number), its read run over
  the version-control interface's model (`Model.readHandler`): the four
  criteria of the excerpts roadmap's phase 4, its refusals, refresh, the
  old buffers a round that ends early removes, the rounds its store keeps,
  the commit each records and the store's migration, edits through its
  excerpts, a commit's review, and `vc-review-since`, into a review buffer
  and, past a rewritten branch, the range-diff buffer; and, with no files
  implementation registered, a changed file left out as a refused load is;
- `logViewChecks` and `logBufferChecks`, `blameViewChecks` and
  `blameBufferChecks`: the log buffer (`VersionControl/Log.lean`)
  and the blame view (`VersionControl/Blame.lean`), their pure views
  on values and their commands on that driver, their reads over the
  interface's model: what each lists, with each commit's author, the
  short ids' spans in the hash face, and the review a row's visit opens;
- `fixtureSupportChecks`: the package's fixture support
  (`VersionControlTest/FixtureSupport.lean`), pure: the fixture
  `vc-dispatch`'s setup, its directory and seeds, and its git, which
  answers the status read before the stage, scripts the stage of the file
  at point alone, and answers the read after it with that file staged, and
  the remotes' reads with none; and the fixture `vc-push`'s setup, its
  directory and seeds, and its git, whose finder names the repository's
  root from the link, and whose status is one commit ahead before the push
  to the upstream and even after it;
- `versionControlViewsChecks`: what the version-control buffers share
  (`VersionControl/Views.lean`), on values: a day as the log's and
  the blame's rows show it;
-/

/-- Every check of the test driver, in the order they run. -/
def VersionControlTest.checks : List VersionControlTest.Check :=
  VersionControlTest.versionControlPackageChecks ++ VersionControlTest.versionControlParserChecks ++
    VersionControlTest.versionControlPlumbingChecks ++
    VersionControlTest.versionControlHistoryParserChecks ++
    VersionControlTest.gitModelChecks ++
    VersionControlTest.versionControlGitChecks ++
    VersionControlTest.versionControlWorktreeGitChecks ++
    VersionControlTest.versionControlHistoryGitChecks ++
    VersionControlTest.hunkChecks ++
    VersionControlTest.reviewHunkChecks ++
    VersionControlTest.reviewOrderChecks ++
    VersionControlTest.reviewRecordChecks ++
    VersionControlTest.versionControlShowChecks ++
    VersionControlTest.statusTreeChecks ++
    VersionControlTest.statusActionChecks ++
    VersionControlTest.statusViewChecks ++
    VersionControlTest.statusBufferChecks ++
    VersionControlTest.statusVimKeyChecks ++
    VersionControlTest.statusSectionChecks ++
    VersionControlTest.stashSectionChecks ++
    VersionControlTest.dispatchChecks ++
    VersionControlTest.worktreeViewChecks ++
    VersionControlTest.worktreeBufferChecks ++
    VersionControlTest.revisionBufferChecks ++
    VersionControlTest.gutterChecks ++
    VersionControlTest.stageHunkChecks ++
    VersionControlTest.commitBufferChecks ++
    VersionControlTest.commitTransientChecks ++
    VersionControlTest.remoteJobChecks ++
    VersionControlTest.remoteTransientChecks ++
    VersionControlTest.repositoryReadChecks ++
    VersionControlTest.branchJobChecks ++
    VersionControlTest.branchTransientChecks ++
    VersionControlTest.stashJobChecks ++
    VersionControlTest.stashTransientChecks ++
    VersionControlTest.reviewBufferChecks ++
    VersionControlTest.logViewChecks ++
    VersionControlTest.logBufferChecks ++
    VersionControlTest.blameViewChecks ++
    VersionControlTest.blameBufferChecks ++
    VersionControlTest.versionControlViewsChecks ++
    VersionControlTest.fixtureSupportChecks

/-- Runs the checks and prints each that failed; the exit status is 1 when
one did. -/
def main : IO UInt32 := do
  let failed ← VersionControlTest.failures VersionControlTest.checks
  for name in failed do
    IO.eprintln s!"FAILED: {name}"
  if failed.isEmpty then
    IO.println s!"version-control-test: {VersionControlTest.checks.length} checks passed"
    return 0
  else
    return 1
