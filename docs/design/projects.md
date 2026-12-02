# Projects, workspaces and locations

Which codebase a buffer belongs to, and which checkout of it. Work in
several projects, and in several worktrees of one repository, must not
bleed together: one compilation buffer, one error list and one shell output
shared by everything is what this design exists to prevent. The shell and
compile features are the first that need it; every later feature that
scopes state by codebase or by checkout reads the same values.

The workspaces are the default package `workspace` (`packages/workspace/`)
since the features-as-packages roadmap's phase 6, and the data and the
table stay the core's. Built in `lean/Editor/Workspace.lean` (the data and
the table), `lean/Editor/SearchRoot.lean` (what a search covers, the
core's), `packages/workspace/Workspace/Finder.lean` (the finder),
`packages/workspace/WorkspaceTest/Finder/Model.lean` and `packages/workspace/WorkspaceTest/Finder/Contract.lean`
(its model and its contract), `packages/workspace/Workspace/Attach.lean` (a
buffer's workspace and `workspace-current`),
`packages/workspace/Workspace/Lister.lean` (which command lists a workspace's
files), `packages/workspace/Workspace/FindFile.lean` (`find-file-in-workspace`),
`packages/workspace/Workspace/Projects.lean` (the project's workspaces),
`packages/workspace/Workspace/FindInProject.lean` (`find-file-in-project`),
`packages/workspace/Workspace/ProjectBuffers.lean` (the project's buffers),
`packages/workspace/Workspace/Remembered.lean`,
`packages/workspace/Workspace/RememberedDisk.lean` and
`packages/workspace/Workspace/Forget.lean` (the remembered projects and
`project-forget`) and `packages/workspace/Workspace/Compiled.lean` (their
registrations).

## Three layers

- **A project is a codebase.** It is identified by its repository, not by a
  path, by one rule:
  1. a name config declares for a root it declares (`declared`);
  2. otherwise the normalised URL of its `origin` remote (`remote`), so two
     clones of one repository, or a remote checkout of it, are one project;
  3. otherwise its common git directory (`commonDir`), so the worktrees of
     a repository with no remote are one project;
  4. otherwise, for a directory that is no repository, its root (`root`).

  Its name follows the same order: the declared name; the last component of
  the normalised origin; the last component of the directory that holds the
  common git directory; the root's last component.
- **A workspace is one checkout of a project**: its location, which holds
  its one root, set when it is first found and never derived again
  ([agent-hosting.md](agent-hosting.md), "Workspace identity is one stored
  root"); the branch checked out there, or none; and its project. The main
  checkout and each linked worktree of a repository are separate workspaces
  of one project. Two workspaces of one project are shown apart by their
  label, `name@branch`, or `name@<the root's last component>` when the
  checkout is detached or has no branch.
- **A location is where the workspace's files and commands are**:
  - `local root`: on this machine; files and processes go through the
    existing ports.
  - `reachable kind target root`: on a machine a command reaches, a
    Kubernetes pod (`kube`), a container (`docker`), a host (`ssh`).
    Modelled; no adapter is built.
  - `branchOnly remote branch`: somewhere the editor cannot reach, known only
    by the git remote and the branch its work comes back on, a remote agent
    session's. Checking that branch out makes a local workspace of the same
    project.

  A location says what it can do (`Location.can`): read files, run
  commands, watch files. Only `local` can do any of them. A feature asks
  the workspace's location and never assumes the local machine.

### Normalising an origin

`git@host:path`, `ssh://[user@]host[:port]/path` and
`http(s)://[user@]host/path` are each `host/path`, with the host lowercased
and a trailing `/` and `.git` dropped. So `git@github.com:o/r.git`,
`https://github.com/o/r`, `ssh://git@github.com/o/r.git` and
`https://github.com/o/r.git/` are one project, `github.com/o/r`. A remote
of no form this knows, a local path, keeps its path with the same tidying.

## The finder

`Workspace.find` answers "the workspace of this local directory". It is a
port with a pure model and a real implementation (`AGENTS.md`, "ports and
adapters"): the real one is a job over the existing process and file
requests, so it needs no new binding, and the model (`World.find`) is a
world of repositories, marker files and whether git is installed. One
contract (`Workspace.FinderContract`) holds both: `model-test` runs it
against the model and against the real finder on the job model of the
world, and `contract-test` against the real finder over the library's
process and file services, with the world written to a temporary directory
and a fixture standing in for git (`tests/workspaces/git`).

The search for a minor mode's markers within a workspace
(`Workspace.presentMarkers`, "A buffer's workspace") shares the marker
adapter's rule, and is held the same three ways by a contract of its own
(`Workspace.MarkerContract`), its model `World.presentMarkers`.

The adapters are tried in order; the first that answers wins.

1. **Config**: the deepest workspace root config declares
   (`workspace root (project)` in `setup`) that holds the directory. It is
   pure, and no process is run. A root that is not absolute, and one root
   declared twice, refuse the `setup`.
2. **Git**: in the directory,

   ```
   git rev-parse --path-format=absolute --show-toplevel --git-common-dir --abbrev-ref HEAD
   git remote get-url origin
   ```

   each through `Process.runWithin`, so it gets its directory's
   environment, with `GIT_DIR` and `GIT_WORK_TREE` removed, 64 KiB of
   output and 5 s at most. The top level is the root; the common directory
   and the origin identify the project; `HEAD` as the third line is a
   detached checkout. `--path-format=absolute` makes git print the common
   directory absolute in a main checkout too, where it otherwise prints
   `.git`; a relative one is still resolved against the directory. A status
   other than 0, a refusal (git missing is `notFound`), a run past its limit
   or output that is not three lines means git does not answer. An `origin`
   run that does not exit 0 means there is no `origin`.
3. **Markers**: the nearest directory, the one asked about or an ancestor,
   holding one of `.git`, `mise.toml`, `Cargo.toml`, `lakefile.lean` and
   `.project`, nearest first and then in that order, read through the file
   port's stamps. A main checkout's `.git` is a directory, which the stamp
   request refuses as `notAFile`: that counts as there. The workspace is its
   own project, identified by its root.

None answering is no workspace: features fall back to the file's directory
(`BufferId.workingDirectory`, `fileDirectory`), and say so where it matters.

**An unborn branch is a limitation.** In a repository with no commit,
`--abbrev-ref HEAD` fails, so git does not answer and the `.git` marker
does: the workspace is rooted right but is its own project, with no branch.

## Listing a workspace's files

Which command lists a workspace's files is a choice made in Lean, with an
order, as finding one is: `Workspace.lister settings workspace` answers it
as a value (`Workspace.Lister`: its origin, its program and arguments,
whether its records end in a NUL, and a prefix its records lose), and runs
nothing. The first that answers wins:

1. **Config, for the workspace's root**: `workspaceLister root program
   arguments (nul := …)` in `setup`, matched against the workspace's root
   with a trailing `/` aside.
2. **Config, for its project**: `projectLister identity program arguments
   (nul := …)`, which every workspace of the project shares. A root's
   lister is used before its project's, as the more specific declaration.
3. **Git**, for a workspace git found, run as the finder's git program in
   git's environment (`GIT_DIR` and `GIT_WORK_TREE` removed):

   ```
   git ls-files -z --cached --others --exclude-standard
   ```

   Git applies its own ignore rules, `.gitignore` at every level,
   `info/exclude` and the global excludes file, so the editor never
   reimplements them; untracked files that are not ignored are listed.
4. **The fallback**, for any other workspace and for none:

   ```
   find . -type f -not -path '*/.git/*' -print0
   ```

   Its records lose their leading `./`. `find` exits 1 when it meets a
   directory it cannot read (a root-owned one, or one macOS's privacy
   controls guard under `$HOME`) or an entry that vanishes while it walks,
   and still prints every other file, so the fallback declares 1 a partial
   listing (`Lister.partialListing`): the files it read are listed, not
   none. Git's lister and config's declare none, so any exit of theirs
   but 0 fails the source.

Each runs at the workspace's root, and no shell sees its arguments.

**Which adapter found a workspace is read from its branch**
(`Workspace.foundByGit`): only the git adapter gives a branch
(`Found.ofGit`), while config and the markers give none and a registered
workspace is not local, so a local workspace with a branch is one git
found. A workspace does not record its adapter: that would change the
finder's contract and its model for one bit the branch already carries. An
adapter that gives a branch without git (jj) changes the rule with it.

Config's listers are refused for a root that is not absolute, for a program
that names a relative path, which every process service refuses (a
project's own script runs as `sh` with the script as its argument), and
for one root or one project given a lister twice. An install replaces them
(`Registry.workspaceListers`), and the loop is told them in the workspace
settings (`Workspace.Settings.listers`, `RegistryRequest.workspaceSettings`).

No lister is chosen for a location that is not on this machine: the finder
refuses it first (below). The listers are Projectile's, as prior art:
`projectile-git-command`, `git ls-files -zco --exclude-standard`, and
`projectile-generic-command`, `find . -type f -print0`.

## `find-file-in-workspace`

A prompt over the files of a workspace, as Projectile's
`projectile-find-file` and consult's `consult-fd` are: its source,
`workspace-files`, in the category `workspace-file`, is a source a command
filters ([concurrency.md](concurrency.md), "Sources a command filters"),
whose lister is the workspace's (above) and whose filter is fzf, both run
at the root, in the source's job. Its candidates are paths relative to the
root.

- **What is searched.** A workspace location handed as the command's
  argument (`Location.arguments`) names the workspace the table has there;
  otherwise it is the workspace of the focused buffer. A buffer with no
  workspace is searched in its file's directory, or for a buffer with no
  file in the editor's working directory, as `:!` runs there: both ask
  the state's one rule (`EditorState.commandDirectoryOf`), with the
  fallback lister. Arguments that
  name no location, a count or a register a key hands, are ignored, and
  what follows a location is left for the typed text a later phase hands.
- **The label** names what is searched: `Find file in r@feature: `, the
  workspace's `name@branch`, or the directory searched for a buffer with no
  workspace.
- **Refusals.** A workspace whose location cannot both read files and run
  commands (`Location.can`) is refused, naming it:
  `find-file-in-workspace: r@main is reachable through ssh host at
  /srv/r, where files cannot be listed`. A location the table does not
  know is refused with `no workspace is known at …`. Either way no prompt
  opens and no process starts.
- **The prompt's place is the root, and its context the lister**
  (`prompt`'s `place` and `context`): the source's job reads both from its
  query, so which lister answered is recorded with the prompt, and a test
  or a message can name it (`Candidates.context`).
- **Accepting** runs the command again, as its own continuation, with the
  answer, `true` and the root: the answer, under the root, is opened by
  running `open-file` by name (`runCommand`), so config's override of
  `open-file` still applies, and the file opens in the window the prompt
  was asked from.
- **No key waits.** The command opens the prompt and returns; the lister
  and fzf run only in the source's job, on the pool, and a new text
  cancels it, which kills its child. Measured in
  [concurrency.md](concurrency.md), "A key in the workspace finder,
  measured".

The default config binds `SPC p f` and `SPC SPC` to it (`config/default/Config/Leader.lean`); the scheme binds no key.

## The project's workspaces and `find-file-in-project`

The table knows only the checkouts in which a file has been opened.
`find-file-in-project` is a picker over every checkout of the focused
buffer's project, whose continuation is `find-file-in-workspace` rooted at
the one chosen.

- **The project's workspaces** (`Workspace.Projects.entries`, pure) are
  the union of the version-control interface's `worktrees` for the focused
  workspace's repository ([version-control.md](version-control.md)) and
  the table's workspaces of the same project, de-duplicated by location.
  The worktrees come first, in the reply's order, the main one first; then
  each workspace of the table no worktree matched, in table order: a
  registered workspace that is not local, or a separate clone of the same
  origin.
- **Labels.** A worktree the table knows takes the table's label. Any
  other is labelled by the same rule a workspace is, `Workspace.labelOf`,
  with the project's name and its head as the branch, so a detached
  worktree is `name@<directory>`. Each is annotated with its root, or
  `Location.describe` for a location with none, and the current workspace
  is listed last. Where two share a label, as a session registered on
  `main` beside the local `r@main` does, each is listed as `<label>
  (<annotation>)`, so every one can be chosen.
- **Git only for a workspace git found** (`Workspace.foundByGit`): a
  project found by config or by markers, or a focused workspace that is
  not local, lists the table's workspaces of the project and runs no git.
  A project known only by its root lists its one workspace.
- **The source**, `project-workspaces` in the category
  `project-workspace`, answers later, once, from its job, which runs
  `git worktree list`; a failure is said as `project-workspaces: <why>`.
  No key waits on git.
- **Accepting** lists the worktrees again in the job
  `project-workspace-choose`, since the answer is a label and the closed
  prompt's candidates are gone; it is resolved as `search-bindings`
  resolves its answer, the entry of that exact text, else the first hit of
  the category's style. It is the same pure list, so it matches what was
  shown unless git changed in between. A blank answer runs nothing.
- **A workspace the table has** runs `find-file-in-workspace` there, by
  name, with its location as the argument, so a registered workspace that
  cannot read files reaches that command's refusal. **A worktree the
  table does not know** is reached as below ("Reaching a workspace not yet
  found"), with `find-file-in-workspace` as the continuation and
  `project-workspace-find` as its job. A worktree whose directory is gone says
  `find-file-in-project: <path> is not a repository any more`. A worktree
  that config roots under a declared project is found into that project,
  not the one it was listed under, and recorded as the finder answers it.
- **A buffer with no workspace** has no project: the command says
  `find-file-in-project: <buffer> is in no project` and opens nothing.

The default config binds `SPC p w` to it (`config/default/Config/Leader.lean`;
`SPC p p` was it until project-switching phase 3 moved that key to
`project-switch`, "Switching projects: `project-switch`"); the scheme binds no key. Stepping out of the file
finder into this picker with the typed text is phase 4's (below).

### Reaching a workspace not yet found

`vc-worktrees-visit` and `find-file-in-project` both name a worktree the
table may not know yet and then act on its workspace. The shared part is
the workspace layer's (`Editor/Workspace/Reach.lean`), and since the
features-as-packages roadmap's phase 5 a caller in another feature reaches
it through the interface package `project-api` (`packages/project-api/ProjectApi.lean`,
staged in the core in phase 5 and a package of its own since phase 6):
the order and the continuation are the interface's types, and the
workspace package registers its `reach` and `work` as the
`ProjectApi.Workspaces` value, which `vc-worktrees-visit` reaches through
`ProjectApi.workspaces?` and registers its find job over
(`Extension.workJob`). Each command supplies only a continuation: what it does with the workspace's location,
the job name its find runs under, the name a refused start is said under,
and its sentence for a directory in no repository.

- **A cached answer** under the current config generation is handed to the
  continuation at once; a cached miss says the gone sentence. Neither
  starts a job.
- **Otherwise** the continuation's job runs the finder on the path with the
  workspace settings, and its command records the answer as a file's open
  records it (`recordWorkspace`), so the workspace's identity, branch and
  store are the finder's and nothing builds a workspace a second way. Then
  the continuation is handed the root found, or the gone sentence is said.
- **Two job names, one work.** `vc-worktree-find` and
  `project-workspace-find` register the same work over different
  continuations. A job is started by name with plain arguments and the
  continuation is code, which the arguments cannot carry; one name would
  need the workspace layer to know version control, or the continuation to
  become a command run by name.

## Stepping out of the finder

From inside the workspace finder, a key steps out to the project's
workspaces without losing what was typed: `ws/fin`, the key, choose the
other worktree, and the finder there opens with `ws/fin` typed and its
list matched against it. Built by project navigation's phase 4
(`packages/workspace/Workspace/FindInProject.lean`).

- **The key** is `C-x C-d`, bound by compiled code to
  `find-file-in-another-workspace` in the keymap of the prompt category
  `workspace-file` alone, so it holds only while the workspace finder is
  open and takes no key from another prompt or buffer. Why that key, and
  the category keymap it is in, is in
  [keymaps-and-modes.md](keymaps-and-modes.md) ("The minibuffer", "Active
  keymaps"). Config binds another key the same way:
  `bindKey "C-o e" "find-file-in-another-workspace" (category := some
  "workspace-file")`.
- **What it does.** It reads the finder's text and the root it searches,
  closes the finder (which cancels its listing job), and asks
  `find-file-in-project`'s picker from the window the finder was asked
  from, of the project of the workspace at the finder's root when the
  table has one there, else of the asking buffer's. So the finder
  `project-switch` opens in another project's workspace steps out to that
  project's workspaces, not the asking buffer's. The picker's own input starts
  empty: the text is for the finder the choice opens.
- **The text is carried** after what is asked in the picker's
  continuation, then on the choose order, then to `find-file-in-workspace`
  as an argument after the location, which types it into the input
  (`FindFile.typedArguments`), so the source's first job is asked with it.
  A worktree the table does not know is reached with the text as an
  argument the reach's order carries (`Reach.Order.carried`) through the
  find job.
- **A buffer with no project** is refused as `find-file-in-project`
  refuses it, after the finder has closed, so the message shows: a prompt
  hides the echo row. Run with no prompt open, or in a prompt of another
  category, it says so and changes nothing.
- **Deferred**: going back from the picker to the first finder. Leaving
  the picker is the minibuffer's cancel.

## A buffer's workspace

- **On open.** When a file opens into a buffer (`Files.opened`), the files
  feature runs the interface library `files-api`'s hook `FilesApi.Opened`,
  where the workspace package registers `Workspace.attach`, so the buffer is
  handed to it and files names no workspace module. The finder's answer for the file's
  directory is cached in the editor state, stamped with the config
  generation it was found under; a cached answer under the current
  generation is the buffer's at once and starts no job, so a second file of
  a directory asks git nothing. Otherwise the compiled job `find-workspace`
  runs the finder, and its command records the answer (the workspace and
  its project added, or a workspace found again keeping its root, its
  project and its store and taking its new branch) and gives the buffer its
  workspace, while the buffer still holds a file in that directory. A host
  that registers no find job finds none, and says nothing.
- **What the buffer keeps** is a buffer-local value (`"workspace"`): its
  workspace's location, encoded. The workspace itself is in the editor
  state's table, so a buffer never holds a second copy of what a workspace
  is.
- **The config generation** is a counter the registry bumps on every
  install (`Registry.generation`). A reload that installs is a new
  generation, so the next file opened asks git again: the cache is dropped
  as an install drops the cache of children's environments. Reloading a
  buffer from its file leaves its workspace.
- **A buffer with no file** takes the workspace of the buffer it was made
  from (`BufferId.inheritWorkspace`), or none. A workspace's shell output
  buffer, `*shell output: <label>*`, is made with the workspace of the
  buffer `:!` ran in (`packages/shell/Shell.lean`), so a `:!` typed in it
  runs in that workspace again; outside any workspace it is `*shell
  output*`, with none. A workspace's compilation buffer,
  `*compilation: <label>*` (`packages/compile/Compile.lean`, the compile
  mode's package), is made with the
  workspace of the buffer `compile` ran in, so `compile`, `recompile` and
  `kill-compilation` in it act on that workspace; a directory scope's has
  no workspace and keeps its directory in its `compile-directory` local
  instead. Each is found by the number its scope keeps, never by its name.
- **Modes on markers.** Once a file's workspace is known, from the cache
  or from the find job's command, the job `find-mode-markers` looks for
  the registered compile contributions' marker files from the file's
  directory up to and including the workspace's root, and never above it,
  so one worktree's modes are found within that worktree; a file with no
  workspace looks in its own directory alone. A marker is there by the
  marker adapter's rule, a directory included. Each mode with a marker
  there is on, rooted at its nearest marker's directory, or an outermost
  mode's farthest within the workspace, which may be below the
  workspace's root; the buffer keeps them as its local `marker-modes`,
  nearest first, and has each as a minor mode
  ([keymaps-and-modes.md](keymaps-and-modes.md), "A buffer's modes"). With
  no contribution registered no job starts; the shipped `cargo-mode`,
  `lake-mode` and `mise-mode` are registered in every host.

## What lives where

| State | Where | Examples |
|---|---|---|
| What belongs to one checkout | The workspace's store, keyed by location (for a local workspace, its root) | Buffers, shell output, the compilation buffer, its last line, its run in flight and the on-modes it started with, its error list and current location (`compile`), the commands each mode's listing gave at its root, such as mise's tasks (`compile-listings`), running jobs |
| What belongs to the codebase whichever checkout is open | The project's store, keyed by identity | Command history (`:!` lines, `shell-history`; compile lines, `compile-history`) |
| What a workspace keeps across a restart | A file under the editor's state directory, one directory a workspace: `<state>/workspaces/<key>/`, the key the workspace's root, absolute, with `%` written `%25` and `/` written `%2F` (`WorkingSet.key`), so one directory per root, reversible, and computable by an agent | Its working sets, `working-sets.json` (navigation-and-windows phase 5) |
| The editor-wide record of projects, across restarts | One file under the editor's state directory, `<state>/remembered-projects.json`; while the editor runs, the unscoped store `remembered-projects` | The projects whose workspaces the finder has placed a buffer in, each with its roots and their use order (project-switching phase 2, "Remembered projects and `project-forget`") |
| What belongs to the buffers outside any workspace, which have no project either | The unscoped store, one for the editor (`Workspace.Table.unscoped`) | The `:!` history and the `*shell output*` buffer of such buffers; their compile history (`compile-history`), each directory scope's compile record by directory (`compile-directories`), and their modes' listings by mode and root (`compile-listings`) |

The stores are `Value` trees by name, as a buffer's locals are, so a
reload leaves them; they live as long as the session, and **across a
restart only by opt-in** (session-restore phase 2): the session index
records every workspace and project of the table, with the cells of the
stores whose owner registered a codec (`Store.keptAcrossRestart`,
[lean-runtime.md](lean-runtime.md), "Persistence across a restart"), and a
restore puts the table back before any buffer is attached, so a restored
file buffer finds its workspace. Of the shipped stores, `shell-history`
and `vc-review` opt in, and so, in a set that holds the opt-in `acp`,
does the agent table, `agents-table`, a project store whose records lose
at the index's write what died with their sessions' processes
([agent-hosting.md](agent-hosting.md), "The agent table and resume, as
built"); the others hold buffer numbers or a run in
flight, or are per run, and start empty. The directory cache is not kept:
the next run asks again. The unscoped store
is read with `Workspace.Table.getUnscoped` and written with
`Workspace.setUnscoped`, and is never refused: it is always there.

A workspace is identified by its one root, so a key per root is per
workspace: the main checkout and each linked worktree keep their own
working sets. Nothing is kept in the checkout or the git directory: a file
there would show in `git status`, the version-control interface is meant to
be neutral, and a workspace that is no repository would have nowhere to
keep it. While the editor runs, a workspace's working sets are its store
`working-sets` like any other; only jobs read and write the file, lazily
and through the job port's file request ([lean-runtime.md](lean-runtime.md),
"Where state lives"). A removed worktree's directory stays under
`workspaces/`; clean-up is not built.

What config gives a project, such as its commands and settings for a mode
(`projectCommands`), is not kept in any store: it is read by the project's
identity from config's latest as the loop is told it, so a reload's change
is read at once.

A command run for a buffer runs in its workspace's root, or, with no
workspace, in its file's directory, with no separator at its end. A
buffer with neither runs in the editor's working directory
(`EditorState.workingDirectory`), which each host sets once from its own
process's working directory: the window mode's and the headless mode's
alike. It is `/` until a host sets it. The rule is decided once, on the
state (`EditorState.workingDirectoryOf`, which `BufferId.workingDirectory`
forwards to, and `EditorState.commandDirectoryOf`, the directory it comes
to on this machine), and every command that runs something for a buffer,
`:!` and `find-file-in-workspace` among them, asks it. A feature declares a
`Store α` (`lean/Editor/Store.lean`) and reads and writes it through
`Workspace.Table.get` and `Workspace.set`, or `getOfProject` and
`Project.set`. They are compiled state that follows `Store`'s encoding, not
cells config declares.

## Registering a workspace that is not local

A non-local workspace is made, not found: a remote agent session, or a later
remote adapter, registers it with `Workspace.register location remote
branch` (`StateRequest.registerWorkspace`). Its project is its remote's, so
a remote session's workspace sits beside the local checkouts of the same
repository. A local location is refused: local workspaces are found.

## `workspace-current`

The compiled command `workspace-current` says the focused buffer's
workspace in the echo area: its label, its location, its branch and what
its location can do; its project's name and identity; and the project's
other open workspaces by label. A buffer with no workspace says so, with
the directory used instead, or that it has no file. Here a workspace is
open when the table has it: found or registered this session.

## The project's buffers: `project-buffer-switch` and `project-buffers`

The workspace package's `project-buffer-switch` and `project-buffers`
(`packages/workspace/Workspace/ProjectBuffers.lean`) are the buffer switch
and list of one project. The project is the asking buffer's: the project of
the workspace of the buffer of the window the command was called with
("A buffer's workspace"). Its buffers are the open buffers whose workspace
belongs to that project, across all of its worktrees, most recently used
first; a buffer outside any workspace belongs to no project. No new store
is kept: the workspace table already holds every buffer's workspace and
project.

- **The switch** opens a prompt labelled `Project buffer: ` over the
  completion source `project-buffers`, whose candidates are the project's
  buffers' names, the asking buffer last, each annotated with its
  workspace's label (`name@branch`), so a buffer of one worktree is told
  from one of another. A typed text accepted with nothing chosen is
  resolved by the style of the category `project-buffer`; a buffer of
  another project is never matched. Switching is a jump, as
  `switch-buffer`'s is.
- **The source's category is `project-buffer`, not `buffer`.**
  `switch-buffer`'s prompt asks every source of the category `buffer`,
  so a source registered there would add to the global list. The global
  `buffers` source, `switch-buffer` and `list-buffers`
  (`packages/buffers/Buffers.lean`) are unchanged and list every open
  buffer; the buffers package knows nothing of projects.
- **No project.** From a buffer with no workspace, `*scratch*` among them,
  each says `<command>: <buffer> is in no project`, and the switch opens
  no prompt.
- **The list** is a buffer with no file, one per project, whose text is
  one line per buffer of the project: a mark (`+` for unsaved changes), the
  name, the workspace's label and, for a file, its path. It is marked with
  the buffer-local value `project-buffers` and given the asking buffer's
  workspace, so a later list from any buffer of the project, the list
  among them, finds it by the mark and its project and replaces its text.
- **Keys.** The package binds none. The default config binds `SPC p b` to
  `project-buffer-switch`; the `SPC b` keys stay the global ones.

## Remembered projects and `project-forget`

The workspace table holds only the workspaces found or registered this run.
A switcher across projects (project-switching phase 3) needs those opened in
earlier runs too, as Projectile's known projects are. So the workspace
package keeps one editor-wide record of projects
(`packages/workspace/Workspace/Remembered.lean`, the pure core;
`packages/workspace/Workspace/RememberedDisk.lean`, its file;
`packages/workspace/Workspace/Forget.lean`, `project-forget`).

- **The file** is `<state>/remembered-projects.json`, beside `workspaces/`
  and `session/`: JSON, versioned as the working sets' file is,
  `{"version":1,"projects":[{"identity":{"remote":"github.com/o/r"},"name":"r","workspaces":[{"root":"/r","used":7}]}]}`.
  An identity is one of `{"remote":…}`, `{"commonDir":…}`, `{"root":…}` and
  `{"declared":…}`. There is one record per project identity, never per
  path, and each root of the project's workspaces that has been found
  appears in it once. Only local workspaces are recorded: a registered one is
  never found.
- **When a project is recorded.** Each time the finder places a buffer in
  a local workspace (`Workspace.attach`'s cached answer, or `found`), the
  workspace's project and root are used (`RememberedDisk.use`): a new
  identity is a new record, a new root is added to its record, and a root
  that is not already the most recently used becomes so. Opening many
  files of one workspace writes once.
- **The time each workspace was last used is a use order, not a clock
  time.** The job port has no wall clock ([agent-hosting.md](agent-hosting.md)),
  so `used` is one more than the highest in the file, which carries across
  runs because it is read from it. A switcher needs only the order: the
  most recently used root of a project, and the projects most recently used
  first. A wall clock on the job port is core work, not done here.
- **Read once, lazily** ([lean-runtime.md](lean-runtime.md), "As built, the
  state directory"): the first time a file is placed in a workspace, or
  `project-forget` runs, the load job `remembered-projects-load` is started;
  a session restore opens its files the same way, so in practice it is read
  at start-up. A start waits on no disk, and no query reads it: the store is
  held in the unscoped store `remembered-projects`, with no restart codec,
  since the file is its persistence. Uses made while the load is under way
  are queued and applied on top of the file's document, and a command that
  asks for the store then (`project-forget`) waits for the load and runs
  once it is done, never against an empty document. A missing file is an
  empty document; one that does not parse, or is newer than this editor's,
  is said once (`remembered projects: <path> cannot be read: <reason>; it is
  left as it is`) and never written over. With no state directory the
  projects are kept for this run only, and the first `project-forget` says
  so once.
- **Written on change**, by the save job `remembered-projects-save`: the
  state directory made, then the file replaced by an atomic save. A refused
  save says `remembered projects not saved: <reason>`.
- **Config's roots are listed live.** A root declared in `setup` (`workspace
  root (project)`) is listed among the remembered projects before any file
  under it has been opened, and never written to the file: `Remembered.listed`
  is the file's projects, most recently used first, then each config root
  not already there, added to the record of its identity (`.declared name`,
  or `.root path` with no name) or an entry of its own with no use.
  `project-switch` reads it (`RememberedDisk.listing`; "Switching projects:
  `project-switch`").
- **A missing root stays listed.** Nothing checks or prunes directories, so
  an unmounted volume does not lose its record; `project-switch` says a
  missing root when it is chosen ("Switching projects: `project-switch`").
- **`project-forget`** opens a prompt labelled `Forget project: ` over the
  source `remembered-projects`, in its own category `remembered-project`:
  the remembered projects, most recently used first, each by name annotated
  with its most recently used root, two of one name each shown with its
  identity. A typed text is resolved as the exact candidate, then by the
  category's style. It says `project-forget: forgot <name>`,
  `project-forget: no remembered project matches <text>` or
  `project-forget: no project is remembered` (with no prompt), and writes
  the file. Only the file's projects are listed: a config root cannot be
  forgotten, since config would list it again. A forgotten project whose
  workspace is still open is remembered again by the next file opened
  there, as intended.

Pinned by `WorkspaceTest.rememberedChecks` on the finder checks' driver over
the job model (the phase's acceptance criteria 1 to 5); and the store's
contract (`packages/workspace/WorkspaceTest/Remembered/Contract.lean`, its
pure model `WorkspaceTest/Remembered/Model.lean`) against the model and the
adapter on the job model by `workspace-test`
(`WorkspaceTest.rememberedStoreFailures`), and against the adapter over the
library's file service and text store by the package's linked test
(`WorkspaceTest.Linked.rememberedStoreContractChecks`): criterion 6, with
`workspace-test` and the linked test standing for `model-test` and
`contract-test` in this package, as for the finder.

## Switching projects: `project-switch`

`project-switch` (`packages/workspace/Workspace/Switch.lean`, project-switching
phases 3 and 4) moves between projects, where `find-file-in-project` moves
between the workspaces of one. The default config binds `SPC p p` to it and
`SPC p w` to `find-file-in-project`. Its calling form is `project-switch
<text> [<placement>]`: the project's text, then where its chosen file opens.

- **What it lists.** A prompt labelled `Switch to project: ` over the source
  `projects`, in its own category `project`: the remembered projects and
  config's roots as `Remembered.listed` gives them, most recently used
  first, each by its name (two of one name each shown with its identity, as
  `project-forget` shows them) annotated with its most recently used root.
  The project of the buffer it is asked from, if it has a workspace, is
  listed last, so the most likely target comes first. It reads the store
  first, waiting for a load under way as `project-forget` does; with
  nothing listed it says `project-switch: no project is remembered` and
  opens no prompt. An unreadable store is not refused: what is kept and
  config's roots are listed, and nothing is written.
- **Choosing.** A typed text is resolved as the exact candidate, then by
  the category's style; none says `project-switch: no project matches
  <text>`. The chosen project's most recently used root is checked by the
  job `project-switch-check`, through the file port (a directory there,
  `File.stamp`'s `notAFile`). A root that is gone (nothing there, or a
  file) says `project-switch: <root> is gone`, and nothing opens: the
  window keeps its buffer and the focus.
- **Opening.** A root that is there is reached as `find-file-in-project`
  reaches a worktree ("Reaching a workspace not yet found"): a cached answer
  at once, otherwise through `project-switch-find`, which runs the finder
  and records its answer. Then `find-file-in-workspace` runs there by name
  in the window the switch was asked from, so the chosen file opens where
  the placement says, and that open uses the root, which makes the project
  the most recently used. A directory in no workspace any more says
  `project-switch: <root> is in no workspace any more`.
- **The placement** (`packages/workspace/Workspace/OpenIn.lean`) is chosen
  per call: `here`, the window the switch was asked from (also with none);
  `tab`, a new tab after that window's; `split`, a new window above it; or
  `split-vertically`, a new window left of it, the new one focused, as
  `tab-new`, `window-split` and `window-split-vertically` make them. A word
  that names none says `project-switch: <word> is no placement: here, tab,
  split or split-vertically`, and nothing else happens. The placement
  travels with the switch: on the check order, through the reach as an
  argument the order carries, and to `find-file-in-workspace` after its
  typed text, which keeps it in its prompt's continuation with the
  workspace's label.
- **Made only once a file is chosen.** The finder makes the tab or window
  when it accepts a file, and opens the file there through `open-file`;
  nothing is made when it opens, so `minibuffer-cancel` leaves the tabs and
  windows as they were, and so does a blank accept.
- **The prompt's keys.** In the project prompt, `RET` opens here, and
  `C-t`, `C-s` and `C-v` run `project-switch-tab`, `project-switch-split`
  and `project-switch-split-vertically` on the same answer: each closes
  the prompt and switches to what its accept would answer, with its
  placement. So one `SPC p p` covers all four. Compiled code binds the
  three in the prompt category `project` alone, so they hold only there,
  and config binds others with `bindKey … (category := some "project")`;
  `C-s` and `C-v` are this editor's Vim split keys, `C-t` the common
  finder key for a tab. Run with no prompt open, each asks as
  `project-switch` does, carrying its placement; in another prompt it says
  `<command>: the open prompt is not project-switch's`.
- **A tab is named, not owned.** A tab opened for a project is named after
  the workspace's label (`beta@beta`), as `tab-rename` would name it. It
  does not own the project: the project in play is still that of the
  focused buffer ("The project's buffers"), so `project-buffer-switch` in
  that tab lists the project's buffers because they belong to it, and
  `switch-buffer` still lists every open buffer. A tab that owns a project,
  as edmacs's tabspaces do, is not built; it can follow if the rule derived
  from the focused buffer proves too loose.
- **Stepping out.** `C-x C-d` in the finder it opened steps out to the
  switched-to project's workspaces ("Stepping out of the finder"). A
  placement is not carried through the escape: the picker's choice opens in
  the asking window.

Pinned by `WorkspaceTest.projectSwitchChecks` on the finder checks' driver
over the job model, the placement and its place by
`WorkspaceTest.openInChecks` and `WorkspaceTest.findFileChecks`, the keys by
`WorkspaceTest.workspacePackageChecks`, the bindings of `SPC p p` by
`ConfigTest.defaultConfigChecks`, and the two-project workflow by the
package's headless fixture `packages/workspace/tests/headless/two-projects`:
from a buffer of `alpha`, `SPC p p` and `C-t` on `beta` open `beta.txt` in a
new tab named `beta@beta`, where `SPC p b` lists `beta.txt` alone and
`SPC b b` every open buffer.

### What "open" means

A project is open when a buffer of it is: the project buffer list ("The
project's buffers") is the project's open buffers. A project can be opened,
by `project-switch`, when it is remembered or config declares its root
("Remembered projects and `project-forget`"). Opening it means opening a
file of it through its workspace's finder, in the current window, a new tab
or a split, chosen per call. Nothing about a tab or a window holds the
project. Between those, `workspace-current` lists every workspace found or
registered this session, and `find-file-in-project` every worktree of the
repository, found or not. Scoping the other pickers by the workspaces with
a live buffer is `project-scoped-buffers-and-pickers`.

## Who uses it

- `navigation-and-windows` phase 3 (the project and file picker): the
  workspace root. It was not built as a phase of its own: the workspace
  finder, `find-file-in-workspace`, is it.
- `navigation-and-windows` phase 4 (built): `project-search` searches what
  `find-file-in-workspace` would list, by the same rule, the core's
  (`Workspace.searchRoot`, `lean/Editor/SearchRoot.lean`, which
  `Workspace.FindFile.searched` adds the lister to): the location's workspace, or the
  buffer's, or the directory a command run for the buffer would use; a
  location that cannot read files and run commands is refused. It does not
  list through the workspace's lister: the library's grep service walks the
  root with ripgrep's `ignore`, which reimplements git's rules where the
  lister asks git (`git ls-files`). They differ at the edges: a file
  force-added though an ignore file names it is listed by the finder and
  left out of a search, and a `.gitignore` is honoured outside a repository
  too ([rust-library.md](rust-library.md), "Project search, as built").
- `version-control`: worktree lifecycle makes workspaces; a jj adapter is a
  new step of the finder (a step of `Workspace.find`, a clause of
  `World.find` and a contract property). Phase 1 (built): the status
  buffer's repository is the stored root of the workspace of the buffer it
  is opened from, read from the table; it defines no finder, and a buffer
  with no workspace opens no status buffer. Its record (the status
  buffer's number and the files last shown) is the workspace's
  (`VersionControl.statusStore`), and its read job is keyed by the
  workspace ([version-control.md](version-control.md)).
- `acp-agents`: a session's workspace, a local workspace; registering a
  remote session's workspace waits for remote transports, later work.
- `shell-and-compile` phase 2 (built): `:!` runs in the workspace's root,
  or the file's directory, or the editor's working directory, and refuses
  to run for a location that cannot run commands; its history is the
  project's (`Shell.historyStore`), its output buffer and what it runs the
  workspace's (`Shell.outputStore`, `Shell.runningStore`), each in the
  unscoped store for a buffer outside any workspace.
- `shell-and-compile` phase 3 (built): `compile` runs in the workspace's
  root, and a buffer with no workspace uses its file's directory, or the
  editor's working directory, as a workspace of its own; it refuses a
  location that cannot run commands. Its record (the compilation buffer's
  number, the last line and the run in flight) is the workspace's
  (`Compile.store`), or the unscoped store's by directory
  (`Compile.directoryStore`); its history is the project's
  (`Compile.historyStore`). Its job is keyed by the workspace, so
  compiles in two worktrees run at once.
- `shell-and-compile` phase 4 (built): the locations a compilation's
  output gives and the current one are fields of that same record, so each
  workspace (or directory scope) has its own error list; `next-error` and
  `previous-error` step through the focused buffer's workspace's list, and
  a rerun resets that workspace's list only.
- `shell-and-compile` phase 5 (built): a compile contribution's markers
  are looked for from a buffer's file up to its workspace's root, which
  bounds them, so a marker above the root turns no mode on and each
  worktree finds its own; a mode's root may be below the workspace's root,
  and `compile` runs there, its output still in the workspace's
  compilation buffer. Config's commands and settings for a project, by its
  identity, are read from config's latest at their extension point
  (`Compile.hook`), not copied into the project's store, so
  every worktree of the codebase offers them, no other project does, and a
  reload's change is read at once.
  The on-modes a run started with are part of the workspace's record.
- `shell-and-compile` phase 6 (built): the shipped `cargo-mode`,
  `lake-mode` and `mise-mode` turn on per workspace, so two worktrees of
  one repository each have their own modes and roots. `mise-mode`'s tasks
  are listed in each worktree's own root and kept in that workspace's
  store (`compile-listings`), so each worktree offers its own tasks, while
  both share the project's compile history and config's commands for it.
- `project-navigation` phase 2 (built): `find-file-in-workspace` lists
  the focused buffer's workspace's files with the lister chosen for it,
  config's, git's or the fallback, and refuses a location that cannot read
  files (above).
- `project-navigation` phase 3 (built): `find-file-in-project` lists the
  project's workspaces, the repository's worktrees and the table's, finds
  a worktree not yet found when it is chosen, and runs
  `find-file-in-workspace` there (above).
- `project-navigation` phase 4 (built): `C-x C-d` in the workspace finder
  steps out to the project's workspaces, and the finder of the one chosen
  opens with the text typed before the escape ("Stepping out of the
  finder").
- `project-switching` phase 1 (built): `project-buffer-switch` and
  `project-buffers` list the open buffers of the asking buffer's project,
  across its worktrees, each with its workspace label ("The project's
  buffers"); `SPC p b` in the default config.
- `project-switching` phase 2 (built): the remembered projects, an
  editor-wide record of the projects whose workspaces were found, kept
  under the state directory across restarts, with config's roots listed
  live, and `project-forget` ("Remembered projects and `project-forget`").
- `project-switching` phase 3 (built): `project-switch` lists the
  remembered projects, the current one last, and opens the file finder in
  the chosen project's most recently used workspace ("Switching projects:
  `project-switch`"); `SPC p p` in the default config, with
  `find-file-in-project` moved to `SPC p w`.
- `project-switching` phase 4 (built): the switched-to project's file
  opens in the window, a new tab named after its workspace's label, or a
  split, chosen per call by `project-switch`'s placement or by `C-t`,
  `C-s` and `C-v` in its prompt, the tab or window made only once a file is
  chosen; and the package's headless fixture of the two-project workflow
  ("Switching projects: `project-switch`").
- Tasks `project-scoped-buffers-and-pickers` (scoping the other pickers by
  workspace; the buffer list is the project buffer list above) and
  `remote-workspace-execution` (running in a `reachable` location).

## Open questions

- **Branch staleness.** A workspace's branch is what git said when a file
  of it was last found. A checkout made afterwards in a terminal is not
  seen until the next find, which a cached directory does not make until
  a reload. A file watch on `HEAD`, or asking again on a timer, would fix
  it.
- **Symlinked paths.** A directory is matched as a string, as a buffer's
  path is. A file reached through a symbolic link is cached under that
  spelling, while git prints the real top level; two spellings of one
  directory ask git twice and agree on the workspace.
