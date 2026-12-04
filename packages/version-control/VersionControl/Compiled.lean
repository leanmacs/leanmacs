import Editor.Extension
import Editor.Package
import TransientApi
import VersionControl.Blame
import VersionControl.Branch
import VersionControl.BranchTransient
import VersionControl.Commit
import VersionControl.CommitTransient
import VersionControl.Dispatch
import VersionControl.Gutter
import VersionControl.Log
import VersionControl.Remote
import VersionControl.RemoteTransient
import VersionControl.Review
import VersionControl.Show
import VersionControl.Stage
import VersionControl.Stash
import VersionControl.StashTransient
import VersionControl.Status
import VersionControl.Worktrees

/-!
# The `version-control` and `version-control-gutter` packages

What a host registers so that `vc-status` runs
(`VersionControl/Status.lean`): the package `version-control`
(`VersionControl.package`, `Editor/Package.lean`), and, for the gutter, the
package `version-control-gutter` (`VersionControl.gutterPackage`). A host
of a set that holds this Lake package registers each for the owner of its
name when its loop starts, before any config
(`Editor/Config/Packages.lean`), after the `shell` package: the entry module
(`VersionControl/EditorPackage.lean`) lists both, the gutter's second.

The `version-control` package:

- **The commands**: `vc-status`, which opens the status buffer
  of the focused buffer's workspace (`VersionControl.statusCommand`);
  `vc-status-refresh`, `vc-status-visit` and `vc-status-toggle`, the
  status buffer's mode's `refresh`, `activate` and `toggle`, the visit
  handed the review's `startCommitReview` to open a commit row's change; and
  `vc-status-stage`, `vc-status-unstage` and `vc-status-discard`, its
  leader suffixes `s`, `u` and `x`, which act on the cursor's heading,
  file, hunk or selected lines, with `vc-status-discard-confirm`, which no
  key runs, the continuation of the question a discard asks; and
  `vc-status-next`, `vc-status-previous` and
  `vc-status-parent`, its leader suffixes `n`, `p` and `^`; `vc-dispatch`,
  its leader suffix `?`, the command `TransientApi.define` registers for the
  transient `VersionControl.dispatch` (`VersionControl/Dispatch.lean`),
  which lists the status buffer's commands; `vc-show`, which opens a file at a revision as a read-only buffer
  (`VersionControl.showCommand`, `VersionControl/Show.lean`);
  `vc-stage-hunk` and `vc-unstage-hunk`, which stage and unstage the hunk
  on the cursor's line of a file buffer
  (`VersionControl/Stage.lean`); and `vc-commit`, which opens the message
  buffer, with `vc-commit-accept` and `vc-commit-abort`, its mode's
  suffixes `c` and `k`, and `vc-commit-help`, which no key runs, the step
  that writes its help block (`VersionControl/Commit.lean`); `vc-commit-amend`,
  `vc-commit-reword`, `vc-commit-extend`, `vc-commit-fixup` and
  `vc-commit-squash`, the commit transient's suffixes, with
  `vc-commit-fixup-pick`, which no key runs, the continuation of the
  fixup's and the squash's prompt, and `vc-commit-transient`, the status
  buffer's leader suffix `c`, the command `TransientApi.define` registers
  for the transient `VersionControl.commitTransient`
  (`VersionControl/CommitTransient.lean`); `vc-fetch-upstream`,
  `vc-fetch-elsewhere` and `vc-fetch-all`, the fetch transient's
  suffixes, with `vc-fetch-pick`, which no key runs, the continuation of
  the fetch's prompt, and `vc-fetch-transient`, the status buffer's leader
  suffix `f`; `vc-pull-upstream`, the pull transient's suffix, and
  `vc-pull-transient`, its leader suffix `F`; `vc-push-upstream` and
  `vc-push-elsewhere`, the push transient's suffixes, with `vc-push-pick`,
  the continuation of the push's prompt, and `vc-push-transient`, its
  leader suffix `P`, each transient's command the one `TransientApi.define`
  registers for `VersionControl.fetchTransient`, `pullTransient` and
  `pushTransient` (`VersionControl/RemoteTransient.lean`), each defined
  with its provider (`fetchProvider`, `pullProvider`, `pushProvider`) at
  the point `TransientApi.Provider`; `vc-branch-checkout`,
  `vc-branch-create-checkout`, `vc-branch-create`, `vc-branch-rename`,
  `vc-branch-delete` and `vc-branch-set-upstream`, the branch transient's
  suffixes, with `vc-branch-pick`, which no key runs, the continuation of
  its prompts and its delete question, `vc-branch-delete-force`, the
  continuation of the question a delete refused as not fully merged asks,
  and `vc-branch-transient`, the status buffer's leader suffix `b`, the
  command `TransientApi.define` registers for
  `VersionControl.branchTransient` (`VersionControl/BranchTransient.lean`),
  defined with its provider (`branchProvider`);
  `vc-stash-both`, `vc-stash-index`, `vc-stash-worktree`, `vc-stash-apply`,
  `vc-stash-pop` and `vc-stash-drop`, the stash transient's suffixes, with
  `vc-stash-message`, which no key runs, the continuation of a save's
  message prompt, `vc-stash-drop-confirm`, the continuation of a drop's
  question, and `vc-stash-transient`, the status buffer's leader suffix
  `z`, the command `TransientApi.define` registers for
  `VersionControl.stashTransient` (`VersionControl/StashTransient.lean`);
  and `vc-worktrees`, the status
  buffer's leader suffix `w`, which opens the worktree list, with
  `vc-worktrees-refresh` and `vc-worktrees-visit`, its mode's `refresh`
  and `activate` (`VersionControl/Worktrees.lean`); and
  `vc-review`, which opens the review buffer of a branch's change, with
  `vc-review-refresh`, its mode's `refresh`, and `vc-review-keep` and
  `vc-review-revert`, its leader suffixes `k` and `r`, and
  `vc-review-since`, which opens the change since the commit the last
  review recorded (`VersionControl/Review.lean`); `vc-log`, which
  opens a branch's log, with `vc-log-visit` and `vc-log-refresh`, its
  mode's `activate` and `refresh` (`VersionControl/Log.lean`); and
  `vc-blame`, which opens a file's blame, with `vc-blame-visit`, its mode's
  `activate` (`VersionControl/Blame.lean`).
- **The jobs**: `vc-status-read`, which reads a repository's
  status and shows it (`VersionControl.readWork`), and `vc-status-recent`,
  which reads `HEAD`'s recent commits, the remotes and, with an upstream,
  the unpulled and unpushed commits for the status buffer's commit
  sections (`VersionControl.recentReadWork`); `vc-repository-read`, which
  reads the head, the upstream, the branches and the remotes when the
  fetch, pull, push or branch transient opens
  (`VersionControl.repositoryReadWork`,
  `VersionControl/RepositoryRead.lean`); `vc-status-apply`,
  which stages, unstages or discards and then starts a read
  (`VersionControl.applyWork`); `vc-status-fetch` and `vc-status-diff`,
  which read the two sides of a file the status buffer expands and diff
  them (`VersionControl.statusFetchWork`, `VersionControl.statusDiffWork`); and `vc-show-read`, which reads a file at a
  revision and shows it (`VersionControl.showWork`); `vc-hunk-fetch`,
  `vc-hunk-diff` and `vc-hunk-apply`, the steps of staging a hunk; and
  `vc-commit-run`, which commits, and `vc-commit-message-read`, which reads
  `HEAD`'s message for an amend or a reword
  (`VersionControl.commitMessageWork`); `vc-remote-run`, which fetches,
  pulls or pushes (`VersionControl.remoteWork`,
  `VersionControl/Remote.lean`), and `vc-branch-run`, which checks out,
  makes, renames or deletes a branch or sets its upstream
  (`VersionControl.branchWork`, `VersionControl/Branch.lean`), and
  `vc-stash-run`, which saves, applies, pops or drops a stash
  (`VersionControl.stashWork`, `VersionControl/Stash.lean`); `vc-worktrees-read`, which reads the
  worktree list and shows it (`VersionControl.listWork`), and
  `vc-worktree-find`, which finds a listed worktree's workspace and opens
  its status (`VersionControl.visitFindWork`); `vc-review-read` and
  `vc-review-diff`, the steps of the review (`VersionControl.reviewReadWork`,
  `VersionControl.reviewDiffWork`); `vc-log-read`, which reads a log and
  shows it (`VersionControl.logReadWork`), and `vc-blame-read`, which reads a
  blame and shows it (`VersionControl.blameReadWork`). A host that is not handed them shows no
  status, and says so when one is asked for. `vc-status-apply`,
  `vc-hunk-apply`, `vc-commit-run`, `vc-remote-run`, `vc-branch-run` and `vc-stash-run` are reported: one
  running when the process ends is said stopped by the next start's
  restore.
- **Kept across a restart**: a workspace's reviews (`vc-review`), their
  rounds and decisions, the number of their review buffer dropped, which
  means nothing in the next process. Not the status, commit, remote,
  branch, stash, worktree and log records, which hold buffer numbers.
- **The modes**: `vc-status`, the status buffer's major mode
  (`VersionControl.mode`), `vc-commit`, the message buffer's
  (`VersionControl.commitMode`), `vc-worktrees`, the worktree list's
  (`VersionControl.worktreesMode`), `vc-review`, the review buffer's
  (`VersionControl.reviewMode`), `vc-log`, the log buffer's
  (`VersionControl.logMode`), and `vc-blame`, the blame buffer's
  (`VersionControl.blameMode`).
- **The segment**: the mode line's `review`, a review
  buffer's counts (`VersionControl.reviewSegment`), which the default
  order lists (`ModeLine.Order.standard`).
- **The ex names** (`exCommand`), each bound to the command of its name,
  in this order, which the ex names' completion source keeps. `vc-status`
  takes nothing: it opens the status buffer of the workspace of the buffer
  the line was asked from. `vc-show` takes text, a revision and a path: it
  opens that file at that revision as a read-only buffer. `vc-stage-hunk`
  and `vc-unstage-hunk` take nothing: they stage, or unstage, the hunk on
  the cursor's line of the focused file buffer. No key binds them; binding
  one is config's. `vc-commit` takes nothing: it opens the message buffer.
  `vc-worktrees` takes nothing: it opens the worktree list of the focused
  buffer's workspace's repository. `vc-commit-accept` and `vc-commit-abort`
  take nothing: they commit with the message buffer's text, and give it up.
  `vc-review` takes text, a branch, or nothing for the main worktree's: it
  opens the review buffer of `HEAD`'s change against that branch.
  `vc-review-since` takes nothing: it opens the change since the commit the
  last review recorded. `vc-log` takes text, a revision, or nothing for
  `HEAD`: it opens the log buffer of that revision's commits. `vc-blame`
  takes text, a revision, or nothing for `HEAD`: it opens the blame of the
  focused buffer's file at that revision. A host must be handed the `ex`
  package (`packages/ex/Ex/Compiled.lean`) for a line to run them; neither
  package names the other.

It registers seven transients at `transient-api`'s point
`TransientApi.Transient`, `vc-dispatch`, `vc-commit-transient`,
`vc-fetch-transient`, `vc-pull-transient`, `vc-push-transient`,
`vc-branch-transient` and `vc-stash-transient`, through
`TransientApi.define`, which needs an implementation of `transient-open`
(the default package `transient-menu`) to open them.

It registers the git implementation as the version-control backend of the
interface library `vc-api` (`VcApi.Backend`, named `git`, connecting with
`Git.handler`), which working-set's write and find-in-project's jobs
connect through. Together with the gutter's package it is held to
`vc-api`'s registration check (`VcApiTest.registrationChecks`).

It registers a value before the scene at `Editor.BeforeScene`,
`vc-commit-comments` (`commentScene`, `VersionControl/Commit.lean`), which
draws the message buffers' `#` lines in the comment face.

The `version-control-gutter` package: the gutter's command,
`vc-gutter-moved`, which its watch job posts
(`VersionControl/Gutter.lean`), and its jobs, `vc-gutter-head`,
`vc-gutter-diff` and `vc-gutter-refs`. A host that is not handed it tracks
no buffer, and its windows have no gutter.

This module is apart from `VersionControl/Status.lean` because it is
what a host is handed, not what config calls.

Pinned by `VersionControlTest.versionControlPackageChecks` and
`VersionControlTest.statusBufferChecks`, on the models.
-/

namespace Editor.VersionControl

/-- The package `version-control`: the status buffer's commands and those
of the buffers it opens and the transients it defines, their jobs, their modes, the mode line's segment
`review`, the `vc-…` ex names, the backend `git` at `VcApi.Backend`, and
the message buffers' comment face before the scene. -/
def package : Package :=
  { name := "version-control"
    setup := do
      Extension.add ({ name := VcApi.gitBackendName, connect := Git.handler } : VcApi.Backend)
      Extension.add commentScene
      commandWith statusName statusCommand
      commandWith refreshName refreshCommand
      commandWith visitName
          (visitCommand fun read id => startCommitReview read.root read.git read.label read.view id)
      commandWith toggleName toggleCommand
      commandWith stageName stageCommand
      commandWith unstageName unstageCommand
      commandWith discardName discardCommand
      commandWith discardConfirmName discardConfirmCommand
      commandWith nextName nextCommand
      commandWith previousName previousCommand
      commandWith parentName parentCommand
      TransientApi.define dispatch
      commandWith showName showCommand
      commandWith stageHunkName stageHunkCommand
      commandWith unstageHunkName unstageHunkCommand
      commandWith commitName commitCommand
      commandWith acceptName acceptCommand
      commandWith abortName abortCommand
      commandWith helpName helpCommand
      commandWith amendName amendCommand
      commandWith rewordName rewordCommand
      commandWith extendName extendCommand
      commandWith fixupName fixupCommand
      commandWith squashName squashCommand
      commandWith fixupPickName fixupPickCommand
      TransientApi.define commitTransient
      commandWith fetchUpstreamName fetchUpstreamCommand
      commandWith fetchElsewhereName fetchElsewhereCommand
      commandWith fetchAllName fetchAllCommand
      commandWith fetchPickName fetchPickCommand
      TransientApi.define fetchTransient (provider := some fetchProvider)
      commandWith pullUpstreamName pullUpstreamCommand
      TransientApi.define pullTransient (provider := some pullProvider)
      commandWith pushUpstreamName pushUpstreamCommand
      commandWith pushElsewhereName pushElsewhereCommand
      commandWith pushPickName pushPickCommand
      TransientApi.define pushTransient (provider := some pushProvider)
      commandWith branchCheckoutName branchCheckoutCommand
      commandWith branchCreateCheckoutName branchCreateCheckoutCommand
      commandWith branchCreateName branchCreateCommand
      commandWith branchRenameName branchRenameCommand
      commandWith deleteName branchDeleteCommand
      commandWith branchSetUpstreamName branchSetUpstreamCommand
      commandWith branchPickName branchPickCommand
      commandWith deleteForceName deleteForceCommand
      TransientApi.define branchTransient (provider := some branchProvider)
      commandWith stashBothName stashBothCommand
      commandWith stashIndexName stashIndexCommand
      commandWith stashWorktreeName stashWorktreeCommand
      commandWith stashApplyName stashApplyCommand
      commandWith stashPopName stashPopCommand
      commandWith stashDropName stashDropCommand
      commandWith stashMessageName stashMessageCommand
      commandWith stashDropConfirmName stashDropConfirmCommand
      TransientApi.define stashTransient
      commandWith worktreesName worktreesCommand
      commandWith worktreesRefreshName worktreesRefreshCommand
      commandWith worktreesVisitName worktreesVisitCommand
      commandWith reviewName reviewCommand
      commandWith reviewRefreshName reviewRefreshCommand
      commandWith reviewKeepName reviewKeepCommand
      commandWith reviewRevertName reviewRevertCommand
      commandWith reviewSinceName reviewSinceCommand
      commandWith logName logCommand
      commandWith logVisitName logVisitCommand
      commandWith logRefreshName logRefreshCommand
      commandWith blameName blameCommand
      commandWith blameVisitName blameVisitCommand
      workJob readJob readWork
      workJob recentJob recentReadWork
      workJob repositoryReadJob repositoryReadWork
      workJob applyJob applyWork (reported := true)
      workJob statusFetchJob statusFetchWork
      workJob statusDiffJob statusDiffWork
      workJob showJob showWork
      workJob hunkFetchJob hunkFetchWork
      workJob hunkDiffJob hunkDiffWork
      workJob hunkApplyJob hunkApplyWork (reported := true)
      workJob commitJob commitWork (reported := true)
      workJob commitMessageJob commitMessageWork
      workJob helpJob helpWork
      workJob remoteJob remoteWork (reported := true)
      workJob branchJob branchWork (reported := true)
      workJob stashJob stashWork (reported := true)
      workJob worktreesReadJob listWork
      Extension.workJob ProjectApi.Workspaces worktreeFindJob visitFindWork
      workJob reviewReadJob reviewReadWork
      workJob reviewDiffJob reviewDiffWork
      workJob logReadJob logReadWork
      workJob blameReadJob blameReadWork
      reviewStore.keptAcrossRestart (keep := fun kept => { kept with buffer := none })
      for mode in [mode, commitMode, worktreesMode, reviewMode, logMode, blameMode] do
        defineMode mode
      defineSegment reviewSegment.name reviewSegment.fields
      exCommand "vc-status" statusName
      exCommand "vc-show" showName (takes := .text)
      exCommand "vc-stage-hunk" stageHunkName
      exCommand "vc-unstage-hunk" unstageHunkName
      exCommand "vc-commit" commitName
      exCommand "vc-worktrees" worktreesName
      exCommand "vc-commit-accept" acceptName
      exCommand "vc-commit-abort" abortName
      exCommand "vc-review" reviewName (takes := .text)
      exCommand "vc-review-since" reviewSinceName
      exCommand "vc-log" logName (takes := .text)
      exCommand "vc-blame" blameName (takes := .text) }

/-- The package `version-control-gutter`: the gutter's command,
`vc-gutter-moved`, which its watch job posts
(`VersionControl/Gutter.lean`), and its jobs, `vc-gutter-head`,
`vc-gutter-diff` and `vc-gutter-refs`. A host that is not handed it tracks
no buffer, and its windows have no gutter. Its jobs are registered
restarted (`workJob … (restarted := true)`): its reconciler starts them
again for each buffer it tracks once a restore puts it back, so one
running at a restart is not counted as stopped by it. -/
def gutterPackage : Package :=
  { name := "version-control-gutter"
    setup := do
      commandWith movedName movedCommand
      workJob headJob headWork (restarted := true)
      workJob diffJob diffWork (restarted := true)
      workJob refsJob refsWork (restarted := true) }

end Editor.VersionControl
