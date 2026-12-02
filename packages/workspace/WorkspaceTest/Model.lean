import WorkspaceTest.Check
import WorkspaceTest.Finder.Contract
import WorkspaceTest.Workspace.Attach
import WorkspaceTest.Workspace.Compiled
import WorkspaceTest.Workspace.Contract
import WorkspaceTest.Workspace.FindFile
import WorkspaceTest.Workspace.FindInProject
import WorkspaceTest.Workspace.Lister
import WorkspaceTest.Workspace.Modes
import WorkspaceTest.Workspace.OpenIn
import WorkspaceTest.Workspace.ProjectBuffers
import WorkspaceTest.Workspace.Projects
import WorkspaceTest.Workspace.Reach
import WorkspaceTest.Workspace.Remembered
import WorkspaceTest.Workspace.Switch
import WorkspaceTest.WorkspaceTest.FixtureSupport

/-!
# The test driver of the package `workspace`

`lake test` builds and runs this (`mise run lean-test`, through
`tools/package-set.sh test`). It links no glue and no Rust archive, so
nothing it needs reaches the core's `rustlib` target, which the task shows
by running it with a `cargo` that fails first on the `PATH`. It only
imports the test modules and runs their checks and the three contracts'
failure lists.

Each test module mirrors the module it tests: the checks of
`Workspace/<X>.lean` are in `WorkspaceTest/Workspace/<X>.lean`, and those
of the finder's contract (`WorkspaceTest/Finder/Contract.lean`, with its
pure model `WorkspaceTest/Finder/Model.lean`) in
`WorkspaceTest/Workspace/Contract.lean`, as are those of the remembered
projects' store's contract (`WorkspaceTest/Remembered/Contract.lean`, with its
pure model `WorkspaceTest/Remembered/Model.lean`); those of the package's fixture
support (`WorkspaceTest/FixtureSupport.lean`) in
`WorkspaceTest/WorkspaceTest/FixtureSupport.lean`. They run on the workspace's test
kit (`WorkspaceTest/Kit.lean`), the finder checks' driver
(`WorkspaceTest/Support/FindFile.lean`) and the core's kit. They were the
core's (`ModelTest.<name>`) while the workspaces were modules of the core,
and moved here with their sentences as they were, in the order the core ran
them.

- `workspacePackageChecks`: the `Package` value (`Workspace/Compiled.lean`)
  held to the contract of `project-api` (`ProjectApiTest.contractChecks`),
  with a check that it bites; the jobs it leaves to its owner to start
  again after a restart, never counted as stopped, `find-workspace`,
  `find-mode-markers`, `compile-list` and `remembered-projects-load`; and what it registers alone: the
  finder's command, source and job, the picker's command, source and three
  jobs, the escape's command and its one binding, `C-x C-d` in the category
  `workspace-file` (these four were `ConfigTest.shippedChecks`' over the
  core's hosts while the workspace package was among the core's); and the
  project buffer commands and source, in the category `project-buffer`
  alone, none in `buffer`; and `project-forget`, its source in the
  category `remembered-project` alone, and the remembered projects' load,
  restarted by its owner, and save; and `project-switch`, its source in the
  category `project` alone, and its check and find jobs, counted; and its
  three placed commands, each bound in the category `project` alone, `C-t`,
  `C-s` and `C-v`;
- `workspaceChecks`: a file's workspace found and attached at `files-api`'s
  `Opened` hook, and `workspace-current` (`Workspace/Attach.lean`), on the
  workspace driver;
- `workspaceListerChecks`: which command lists a workspace's files
  (`Workspace/Lister.lean`), pure: config's lister for the root,
  then for the project, then git's for a workspace git found, then the
  fallback; their exact command lines, the fallback's records without
  `./`, its exit 1 a partial listing and no other's, and a lister as plain
  arguments;
- `findFileChecks`: `find-file-in-workspace`
  (`Workspace/FindFile.lean`) on the loop's driver over the
  editor's models and the job model of the workspace driver's world, each
  lister and filter scripted by its exact command line: the eight criteria
  of project navigation's phase 2, the lister run in the buffer's workspace
  alone, config's listers, the fallback, the accept through `open-file`,
  an absolute typed answer opened as it is, a refused prompt said,
  the label, the working directory of a buffer with no workspace, the
  refusals, that no step runs a process, a fallback that exits 1
  still listing what it printed, and the text after a location typed
  into the input, the list opened matched against it, the lister and
  filter under a login-shell base and a directory source (fakes), and a
  filter that is not there said in the echo area; and the placement after
  the typed text (project-switching phase 4): a tab or a split made only
  when a file is accepted, named the workspace's label for a tab, the
  asking window unchanged, a cancel or a blank accept making nothing, and a
  word that is no placement said;
- `projectWorkspaceChecks`: the project's workspaces
  (`Workspace/Projects.lean`), pure: the worktrees in the reply's
  order, those not found labelled by `Workspace.labelOf`, then the table's
  others, one per location, the current one last; the table's label for a
  worktree it knows, a detached worktree by its directory, two entries of
  one label told apart by their annotation, and what is asked through its
  arguments' round trip, and split from what follows it;
- `findInProjectChecks`: `find-file-in-project`
  (`Workspace/FindInProject.lean`) on the finder checks' driver,
  with `/r`'s repository model and a third worktree `/u`: the five
  criteria of project navigation's phase 3, the three worktrees listed by
  `name@branch` with no file opened in two of them, the choice reaching
  `find-file-in-workspace` rooted there, by a choice or by a typed text,
  a worktree first reached added with the finder's identity and branch
  and found once, a gone worktree said, a registered workspace listed and
  refused, two of one label told apart, no project said, a project with
  no git, a failing worktree list said, and one that fails only when the
  accept lists again said by the command, with no prompt and no find; and
  the four criteria of phase 4: the escape key in the finder opening the
  picker, the choice opening the finder with the typed text, through a
  reach or the table, the escape from a finder rooted at another project's
  workspace asking of that project, the key doing nothing new in any other prompt, under
  the Vim scheme too, and config's key in the category stepping out;
- `projectBufferChecks`: `project-buffer-switch` and `project-buffers`
  (`Workspace/ProjectBuffers.lean`) on the finder checks' driver over a
  world of two projects: the switch listing exactly the asking buffer's
  project's buffers, another worktree's among them, each annotated with its
  workspace label, the choice shown and a jump recorded, another project's
  buffer never matched, no project said and no prompt opened; the list's
  text, one list per project replaced in place; and the completion
  sources' contract over the project buffer source;
- `rememberedChecks`: the remembered projects (`Workspace/Remembered.lean`,
  `Workspace/RememberedDisk.lean`, `Workspace/Forget.lean`): pure, the
  document's JSON round trip with each identity kind, a newer version and
  a non-document refused, a use (a new record, a new root of the same
  identity, no change for the most recent root, an older root made most
  recent), a forget, the listing with config's roots merged by identity or
  added, a project's candidate text, its name or, when two share it,
  `name (<identity>)`, that `project-switch` and `project-forget` share, and
  what the editor keeps read back from its store's tree; then on
  the finder checks' driver over the job model with the state directory
  `/state`, the six criteria of project-switching phase 2 but the
  contract's: a project never remembered written with its identity, name
  and root, a second worktree's root added to its record, the listing and
  the `Forget project: ` prompt after a restart, config's roots listed
  before any file is opened and never written, `project-forget` forgetting
  across a restart and saying none is remembered after; a prompt's choice
  forgotten and a text matching nothing said; a use made while the load is
  under way queued and written, `project-forget` run while a file's open
  is loading the store waiting for the load, an unparseable store said once
  and never written over, and with no state directory nothing written and
  the memory-only sentence said once;
- `projectSwitchChecks`: `project-switch` (`Workspace/Switch.lean`): pure,
  the candidates in the listing's order with the current project moved to
  the end, annotated with the most recently used root, two of one name told
  apart; then on the finder checks' driver over a world of the projects `r`
  and `q`, with the state directory `/state` holding `r`, `gone` (no
  directory) and `e` (a directory in no repository) and config's root `/c`,
  the criteria of project-switching phase 3: from a buffer of `q` every
  project listed with `q` last, the choice of `r` checked, found under
  `project-switch-find` and opening its finder, whose file opens in the
  asking window, a second switch to `r` finding nothing again, a gone root
  said with no prompt and the window unchanged, a root that is a file said
  gone and one the file port refuses to stamp said unreadable, a check job
  that cannot start and a prompt that cannot open each said, and the
  completion sources' contract over its source (the binding is
  `ConfigTest`'s); and nothing
  remembered said, a typed text resolved exactly or by the category's style
  or said to match nothing, a root in no workspace said, a switch run while
  the store loads waiting for it, and `C-x C-d` in the switched-to finder
  stepping out to `r`'s workspaces; and the criteria of project-switching
  phase 4: the order's round trip with each placement, `project-switch r
  tab` (through `project-switch-find` and on a root found before) and
  `split`/`split-vertically` opening the finder with nothing made and the
  file accepted in a new tab named `r@main` or a split, the first window
  still showing `q.lean`, a cancel leaving the layout, a word that is no
  placement said, `C-t`, `C-s` and `C-v` in the open prompt, `C-t` on a
  blank answer closing the prompt and running nothing, and
  `project-switch-tab` in another prompt said, with none asking, and
  called with `r` (a trailing word not overriding the tab);
- `openInChecks`: where a switched-to project's file opens
  (`Workspace/OpenIn.lean`): pure, the placements' words and arguments and
  the refusal's sentence; then `place` on the finder checks' driver: `here`
  making nothing, `tab` a new tab after the asking one, focused and named
  the label, the first tab unchanged, and, among three tabs, from a tab
  before and after the one in view, right after the asking tab with no
  other renamed; and `split` and `split-vertically`,
  under manual splits, a window above or left of the asking one, focused;
- `reachChecks`: reaching the workspace at a path the table has no
  answer for (`Workspace/Reach.lean`), with a probe continuation,
  on the workspace driver: the find job started and its answer recorded
  and handed on, a cached answer handed on with no job, a path in no
  repository said by the gone sentence and cached, an unregistered job
  said under the continuation's name, the arguments a caller carries
  through the find job handed on, and the order's round trip;
- `workspaceModesChecks`: the workspace's modes on markers
  (`Workspace/Modes.lean`), on the workspace driver: over the
  listing checks' world, a file under a root holding a marker turns its
  mode on through the marker search, whose listing runs after it once; over
  a world of markers (they were `CompileTest.compileHookChecks`' until the
  compile mode's tests took stand-ins for the workspace), which markers
  turn which modes on, with which roots, nearest first, a marker above the
  workspace's root or, with no workspace, outside the file's directory
  turning none on, no marker job with no contribution, a cached directory's
  second file searched with no git run, and the marker order's round
  trip;
- `fixtureSupportChecks`: the package's fixture support
  (`WorkspaceTest/FixtureSupport.lean`), pure: the default config's
  fixture runs the shipped config in an empty working directory, where the
  finder's default source with no workspace finds nothing, its lister and
  filter answered as in an empty directory; and the two-project fixture's
  tree, git outside a repository in both projects, and `beta`'s lister and
  filter answered as the real programs did.
- `workspaceFinderFailures` and `modeMarkerFailures`, failure lists: the
  properties of the workspace finder's contract and of the mode marker
  search's (`WorkspaceTest/Finder/Contract.lean`) that do not hold of the
  pure model (`World.find`, `World.presentMarkers`) or of the real finder
  and search on the job model of the property's world.
- `rememberedStoreFailures`, a failure list: the properties of the
  remembered projects' store's contract
  (`WorkspaceTest/Remembered/Contract.lean`) that do not hold of its pure
  model (`WorkspaceTest/Remembered/Model.lean`) or of its file adapter
  (`Workspace/RememberedDisk.lean`) on the loop's driver over the job
  model's files.
-/

/-- Every check of the test driver, in the order they run. -/
def WorkspaceTest.checks : List WorkspaceTest.Check :=
  WorkspaceTest.workspacePackageChecks ++ WorkspaceTest.workspaceChecks ++
    WorkspaceTest.workspaceListerChecks ++
    WorkspaceTest.findFileChecks ++
    WorkspaceTest.projectWorkspaceChecks ++
    WorkspaceTest.findInProjectChecks ++
    WorkspaceTest.projectBufferChecks ++
    WorkspaceTest.rememberedChecks ++
    WorkspaceTest.projectSwitchChecks ++
    WorkspaceTest.openInChecks ++
    WorkspaceTest.reachChecks ++
    WorkspaceTest.workspaceModesChecks ++
    WorkspaceTest.fixtureSupportChecks

/-- Runs the checks and the contracts' failure lists, and prints each that
failed; the exit status is 1 when one did. -/
def main : IO UInt32 := do
  let failed :=
    (← WorkspaceTest.failures WorkspaceTest.checks) ++ (← WorkspaceTest.workspaceFinderFailures) ++
      (← WorkspaceTest.modeMarkerFailures) ++
      (← WorkspaceTest.rememberedStoreFailures)
  for name in failed do
    IO.eprintln s!"FAILED: {name}"
  if failed.isEmpty then
    IO.println
        s!"workspace-test: {WorkspaceTest.checks.length} checks passed, {(Editor.Workspace.FinderContract.properties "/").length} properties of the workspace finder hold of its model and of the finder on the job model, {(Editor.Workspace.MarkerContract.properties "/").length} properties of the mode marker search hold of its model and of the search on the job model, and {Editor.Workspace.RememberedContract.properties.length} properties of the remembered projects' store hold of its model and of its file adapter on the job model"
    return 0
  else
    return 1
