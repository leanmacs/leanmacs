import Editor.Api
import Editor.Command.Call
import Editor.Jumps
import Editor.Mode
import EvilApi
import FilesApi
import VersionControl.Git
import VersionControl.StatusAction
import VersionControl.StatusTree
import VersionControl.Views

/-!
# The status buffer: `vc-status`

magit's status buffer, one per workspace: a read-only buffer of generated
text, a head line and then a section for each kind of change, whose files
expand to their hunks, with commands to expand and collapse the node on the
cursor's row, move between nodes, visit its file, and stage, unstage and
discard at every level: a heading, a file, a hunk or a selection of a
hunk's lines.
Written over the editor API (`Editor/Api.lean`), the job port
(`Editor/Job.lean`) and the version-control interface
(`Editor/VersionControl.lean`), through its git implementation
(`VersionControl/Git.lean`). A command may not wait and a job may,
so a read is the command that starts the job `vc-status-read`, the job,
which asks git, and the command it finishes with (`shown`), which writes
the buffer; a file's hunks are read the same way ("The diff pipeline"). The commands, the jobs and the mode as compiled code registers
them are in `VersionControl/Compiled.lean`.

## The repository

The status buffer's repository is the root of the workspace of the buffer
it is opened from: the stored location a file's open found and recorded
once (`docs/design/projects.md`), read from the table and never derived
again. This module defines no finder. A buffer with no workspace opens no
status buffer, and says so; a workspace whose location cannot run commands
(`Location.can`) is refused, since git cannot run there. The root is taken
to be the repository's top level, which it is for every workspace git or a
`.git` marker finds (`docs/design/version-control.md`, "Open questions").

## The view

The text, the node of each row, the folds, `toggle`, the motions and the
faces are the tree's (`VersionControl/StatusTree.lean`), which this module
forwards to: a head line, and with an upstream a second one naming it with
the ahead and behind counts, then the sections Untracked files, Unstaged
changes, Staged changes and Unmerged, their files, an open file's hunks and
an open hunk's lines, then, with an upstream, Unpulled and Unpushed, the
commits on each side, then Recent commits, `HEAD`'s last commits. What a stage, an unstage or a discard asks of the
cursor's node or the selection is `VersionControl/StatusAction.lean`'s,
the explicit forms of a file's stage and unstage
(`StatusView.stageRequest`, `StatusView.unstageRequest`) among it. What
else is decided of a file is pure, and tested on values the model gives
(`StatusView`):

- **A file is deleted** (`StatusView.deleted`) when it is gone from the
  working tree: its unstaged change is a deletion, a rename's included, or
  it is a staged deletion the status does not also list as untracked,
  which it does while the file is still on disk. A conflict is never
  deleted: the status cannot say whether its file is on disk, and the
  file is where its resolution is written.

## The record

Each workspace keeps a `StatusRecord` in its store (`statusStore`): the
number of its status buffer, found by it and never by its name; the head
and the files last shown; the folds, overrides of the tree's defaults by
node identity (`StatusTree.Folds`), so a refresh after a stage keeps what
was open; the hunks read of each file shown (`StatusTree.Diffs`), each to
show and to discard (`StatusTree.ReadHunk`); the follow, the view whose
cursor follows the node a write acted on and where that node was, until
the record is settled (`StatusRecord.settled`: every open file of a
section that expands has its hunks read); and the generation of the read
they belong to, which each read and each write that did something moves
on, and which a diff started before is dropped by; and `HEAD`'s recent
commits and whether `HEAD` was found unborn, as the recent read last read
them (`LogEntry.encode`, `Authored.encode`); the upstream the last read
read (`Upstream.encode`); and the unpulled and unpushed commits, the
remotes (`Remote.encode`), the local branches with their upstreams
(`LocalBranch.encode`) and the stashes (`Stash.encode`), as the recent read
last read them, the remotes for the fetch and push transients' prompts,
the branches and remotes for the branch transient's, and the stashes for
the Stashes section and the stash transient. The repository read a fetch,
pull, push or branch transient starts when it opens
(`VersionControl/RepositoryRead.lean`) writes the local branches and the
remotes too, and the head and the upstream while no status buffer is kept,
with no generation moved. The buffer's
text is always the tree's render of the record (`StatusRecord.input`,
`redraw`): every write of the record redraws it, each view keeping its
cursor's row, and sets its spans. The store's version is 7 since the record
took the stashes; it is not kept across a restart.

## The recent read

After each read is written (`shown`), the job `vc-status-recent`
(`recentJob`, `recentReadWork`) starts, keyed by the workspace
(`recentKeyOf`), so a later read's replaces one in flight, with the read,
its generation and whether the status it read has an upstream whose
commit is there (`RecentOrder`). It runs one program (`recentProgram`,
read as a `RecentRead`): `log "HEAD"` of `StatusTree.recentLimit` (10)
commits, `branches`, which holds the remotes too, `stashes`, and with an
upstream the two ranges, `logRange "HEAD"
"@{upstream}"`, the unpulled, and `logRange "@{upstream}" "HEAD"`, the
unpushed, each of `StatusTree.upstreamLimit` (100) commits, through an
implementation that is a parameter, git's by default, as the log's is
(`connect`). What it comes to
(`recentShown`): a record of another generation drops it; commits are kept
and drawn, the record not unborn; `HEAD` refused as not a commit
(`Error.notACommit "HEAD"`) keeps none, says nothing and marks the record
`unborn`, which the commit transient's amending commands read; any other
refusal keeps none and is said, `vc-status: <describe>`. The branches'
local branches and remotes, the stashes and the ranges are kept, the
ranges none when not asked; a refusal of the branches, of the stashes or
of a range is said the same and leaves that part empty, the branches'
both. The record is
written with `keep`, so the buffer is redrawn and a follow moved, but only
when what is drawn changes. Until it lands, the rows the last read drew
stay drawn: a read keeps them, and writes only the upstream the status
read with the files.

## The commands

- **`vc-status`** (`statusName`), in the focused buffer: with no workspace
  it says `vc-status: <buffer> has no workspace`, and a location that
  cannot run commands `vc-status: <label> cannot run commands`; each makes
  no buffer and starts no job. Otherwise it starts the job
  `vc-status-read`, keyed by the workspace (`keyOf`), so a second read
  replaces the first, with the root, the git program config's workspace
  settings name, the label, the asking view, and whether to show it.
- **What the read comes to** (`shown`): a failure says `vc-status:
  <Error.describe>`, opens nothing, and leaves a shown buffer's text as it
  was. A status is written to the record as its next generation, with its
  head and files, the folds pruned to the nodes still in it
  (`Folds.prune`) and no hunks: those read before a stage would be stale.
  It replaces the kept buffer's text inside `BufferId.writing`, each view
  of it keeping its cursor's row, clamped to the text, and marks the
  drawn text as the buffer's saved state (`UndoTree.markSaved`), so a
  redraw, which is not an edit the user made, leaves the buffer unmodified
  and its mode line shows no modified mark; or makes the
  buffer: read-only, named `*vc-status: <label>*` or the first free name
  of that (`EditorState.freeName`), given the workspace, in the mode
  `vc-status`. Its spans are set. Each file that is open, still there and
  in a section that expands has its diff read again (below). When the
  read shows it, the buffer is shown where the display rules say for the
  opener `vc-status`, from the asking view, or the focused view when that
  is gone, and focused when no rule says otherwise.
- **`vc-status-refresh`** (`refreshName`, the mode's `refresh`): in its
  workspace's kept status buffer, it starts the read without showing it; in
  any other buffer it says `vc-status-refresh: <buffer> is not a status
  buffer`, as each command below does.
- **The cursor's node** (`cursorNode`) is the tree's node of the cursor's
  row; its file is a file's, a hunk's or a line's. On the head or a
  heading, a commit section's and the Stashes heading among them,
  `vc-status-visit` says `vc-status: no file on this line`, and so do the
  stage, unstage and discard on any row of a commit section or of the
  Stashes section.
- **`vc-status-visit`** (`visitName`, the mode's `activate`): on a commit
  row of any commit section it opens that commit's change in a review buffer,
  as the log's visit does, through the opener compiled code hands it
  (`openCommit`: `startCommitReview`, which this module cannot import); on
  a stash row it opens the stash's commit the same way, its change against
  its first parent, the commit it was made on: the index's and the working
  tree's changes as one tree, its untracked files not shown;
  elsewhere it opens the
  cursor's node's file at `<root>/<path>` in the window, at its first row
  (the files implementation's `visit`, `FilesApi.files?`; with none it says
  `vc-status-visit: no files implementation`). A deleted file
  (`StatusView.deleted`) says `vc-status-visit: <path> is deleted` and
  opens nothing.
- **`vc-status-stage`**, **`vc-status-unstage`** and
  **`vc-status-discard`** (`stageName`, `unstageName`, `discardName`, the
  mode's leader suffixes `s`, `u` and `x`; `onCursor`) act on the rows
  they are asked on (`selectionRowsOf`): the primary range's anchor and
  head rows, a selection while the input scheme reports it is selecting
  or when the two rows differ, and otherwise the cursor's row. What that
  comes to is `StatusAction.plan`'s: a heading's files, a file, a hunk, or
  the selected lines of one hunk, or a refusal, which is said, and on the
  head row `vc-status: no file on this line`. A stage or an unstage starts
  the unkeyed job `vc-status-apply` with the root, the git program, the
  label, the view, the place of the node acted on and the requests
  (`ApplyOrder`).
- **A discard asks first**: it opens the prompt (`prompt`, `Editor/Api.lean`)
  with the plan's question, its continuation `vc-status-discard-confirm`
  (`discardConfirmName`) carrying the write order, so the hunk is fixed
  when the question is asked; a prompt that cannot open is said,
  `vc-status-discard: <PromptRefusal.describe>`. The continuation takes
  the answer first: a yes (`StatusAction.confirms`) starts the write, and
  anything else runs nothing and says `vc-status-discard: nothing
  discarded`.
- **What a write comes to** (`applied`): the job runs the requests in
  order until one is refused (`StatusAction.writeAll`). A refusal says
  `vc-status: <Error.describe>`. When one request or more was done, the
  record takes the follow, the asking view and the place, and a new
  generation, so a diff of the read before the write, still in flight, is
  dropped and cannot settle the follow before the read after it lands; and
  the keyed read starts without showing the buffer, so it shows the new
  state; a
  staged discard refused after its unstage succeeded is then shown
  unstaged, and nothing is lost.
- **The follow**: each redraw after the read, by `shown` and by `keep` for
  each file fetched or diffed, puts the follow's view's cursor at the row
  `StatusTree.resolve` gives for the place, while that view shows the
  buffer (`following`), and clears the follow once the record is settled.
  So after a hunk is staged the cursor sits on its file while the diff is
  read again, then on the hunk that took its place. A toggle, a motion, a
  read that failed and a diff the service refused clear the follow, so a
  late diff never moves a cursor the user moved.
- **`vc-status-toggle`** (`toggleName`, the mode's `toggle`): expands or
  collapses the cursor's node (`StatusTree.toggle`). It says the tree's
  refusal on an unmerged file; otherwise it writes the folds, redraws,
  puts the cursor on the row the tree names, if it names one, and reads
  the diff of a file opened with none read. It stages nothing.
- **`vc-status-next`**, **`vc-status-previous`** and
  **`vc-status-parent`** (`nextName`, `previousName`, `parentName`): put
  the cursor at the start of the next stop, the previous stop or the
  parent the tree names (`StatusTree.nextStop`, `previousStop`,
  `parentRow`), and stay put where it names none.

## The diff pipeline

A file's hunks are read lazily, as two jobs, from the inputs staging a hunk
uses (`VersionControl/Stage.lean`), so the hunks shown are the hunks a
stage applies:

1. **`vc-status-fetch`** (`statusFetchWork`) is keyed by the root, the
   section and the path, so a read's fetch replaces one in flight. It
   reads the two sides: for Untracked, nothing and the working file
   (`File.load`, under `FilesApi.loadLimit`); for Unstaged, the index
   (`fileAt ""`) and the working file, a file not found read as empty, for
   a deletion; for Staged, `HEAD` (`fileAt "HEAD"` of the rename's origin,
   or the path) and the index. A side git says is missing reads as empty.
   It creates no snapshot, so cancelling it leaks nothing.
2. **`statusFetched`**: a record of another generation drops it, and the
   runner releases a held load. A read or a load that failed says
   `vc-status: <path>: <describe>`, closes the file and redraws. Otherwise
   each side is made a snapshot (`snapshotOf`, or `JobSnapshotId.adopt`
   for a load), and `vc-status-diff` started; a refused start releases
   both and is said.
3. **`vc-status-diff`** (`statusDiffWork`) asks for the hunks
   (`Diff.hunks`, under `FilesApi.diffLineLimit`). It is unkeyed: a keyed
   restart would cancel a job whose command releases snapshots.
4. **`statusDiffed`** locates each hunk with its context
   (`LineHunk.locate`, `.stage` for Unstaged and Untracked and `.unstage`
   for Staged, over `snapshotLines`), as `vc-stage-hunk` does, and an
   Unstaged hunk a second time, `.discard`, its context the working
   file's, the hunk a discard reverses (`StatusTree.ReadHunk`); and
   releases both snapshots on every path. A record of another generation
   drops it, and a refusal of the diff service is said. Otherwise the
   hunks are stored, the file's hunk folds pruned to them
   (`Folds.pruneHunks`), and the buffer redrawn.

## The mode

`vc-status` (`mode`), whose buffer is read-only to editing commands
(`Editor/Command/Dispatch.lean`, "Read-only buffers"). It fills three
roles, `refresh` with `vc-status-refresh`, `activate` with
`vc-status-visit` and `toggle` with `vc-status-toggle`, and has the leader
suffixes `s`, `u`, `x`, `c`, `f`, `F`, `P`, `b`, `z`, `w`, `n`, `p`, `^` and `?`: `x` is
`vc-status-discard` (magit's key is `k`, which is a motion here), `c` is
`vc-commit-transient`, the commit transient, whose `c` opens the message
buffer (`VersionControl/CommitTransient.lean`,
`VersionControl/Commit.lean`), `f`, `F` and `P` are `vc-fetch-transient`,
`vc-pull-transient` and `vc-push-transient`, the fetch, pull and push
transients (`VersionControl/RemoteTransient.lean`), `b` is
`vc-branch-transient`, the branch transient
(`VersionControl/BranchTransient.lean`), `z` is `vc-stash-transient`, the
stash transient (`VersionControl/StashTransient.lean`), `w` is
`vc-worktrees`, which opens the worktree list
(`VersionControl/Worktrees.lean`), `n`, `p` and `^` are the motions, and
`?` is `vc-dispatch`, the transient that lists the status buffer's commands
(`VersionControl/Dispatch.lean`; magit's `h` and `?`, `h` being a motion
here). Each scheme's role table puts the roles' keys.

Under the Vim scheme it has bare keys too, evil-collection-magit's
(`vimKeys`, tuned for the scheme by its name, `EvilApi.schemeName`, in the
mode's `tuned`; `docs/design/keymaps-and-modes.md`, "Hand-tuned keys"):
each suffix that evil-collection gives a key gets it, and nothing new is
added. `s` stages, `u` unstages, `x` discards (evil-collection's key for
magit's `k`), `c`, `f`, `F`, `P` and `b` open the commit, fetch, pull,
push and branch transients, `Z` the stash transient and `%` the worktree
list (evil-collection's `use-z-for-folds` keys, since `z` is a live prefix
of the scroll commands here), `?` opens `vc-dispatch`, and `C-j`, `C-k`
and `g h` are the next, previous and parent motions. They shadow Vim's `u`,
`x`, `c`, `f`, `F`, `P`, `b`, `%` and `?`, which in this read-only buffer is
the point. `j`, `k`, `n`, `p`, `^`, `g g`, `v` and `V` stay Vim's, the roles
keep `TAB`, `RET` and `g r`, and every suffix stays under the localleader.
Under a scheme of another name none of these keys is bound.

Pinned by `VersionControlTest.statusViewChecks` on the model's values,
`statusBufferChecks`, `statusSectionChecks` and `statusVimKeyChecks` (the
bare keys, under the test scheme named as the Vim scheme is) on the loop's driver over
the editor's models, the job model, the model of files and the model of a
repository; what git does of each request is the version-control
contract's over real git
(`VersionControlTest.Linked.versionControlContractChecks`).
-/

namespace Editor.VersionControl

/-- The name the command that reads the status again is registered
under. -/
def refreshName : String :=
  "vc-status-refresh"

/-- The name the command that visits the cursor's file is registered
under. -/
def visitName : String :=
  "vc-status-visit"

/-- The name the command that moves the cursor to the next node is
registered under. -/
def nextName : String :=
  "vc-status-next"

/-- The name the command that moves the cursor to the previous node is
registered under. -/
def previousName : String :=
  "vc-status-previous"

/-- The name the command that moves the cursor to its node's parent is
registered under. -/
def parentName : String :=
  "vc-status-parent"

/-- The name the command that opens the message buffer
(`VersionControl/Commit.lean`) is registered under, and the opener its
buffers are shown for: the commit transient's `c` and `vc-dispatch`'s. -/
def commitName : String :=
  "vc-commit"

/-- The name of the commit transient (`VersionControl/CommitTransient.lean`),
the command `TransientApi.define` registers for it: the status buffer's
leader suffix `c`. -/
def commitTransientName : String :=
  "vc-commit-transient"

/-- The name of the fetch transient (`VersionControl/RemoteTransient.lean`),
the command `TransientApi.define` registers for it: the status buffer's
leader suffix `f`. -/
def fetchTransientName : String :=
  "vc-fetch-transient"

/-- The name of the pull transient, the status buffer's leader suffix
`F`. -/
def pullTransientName : String :=
  "vc-pull-transient"

/-- The name of the push transient, the status buffer's leader suffix
`P`. -/
def pushTransientName : String :=
  "vc-push-transient"

/-- The name of the branch transient (`VersionControl/BranchTransient.lean`),
the command `TransientApi.define` registers for it: the status buffer's
leader suffix `b`. -/
def branchTransientName : String :=
  "vc-branch-transient"

/-- The name of the stash transient (`VersionControl/StashTransient.lean`),
the command `TransientApi.define` registers for it: the status buffer's
leader suffix `z`. -/
def stashTransientName : String :=
  "vc-stash-transient"

/-- The name the command that opens the worktree list
(`VersionControl/Worktrees.lean`) is registered under, and the opener
its buffer is shown for: the status buffer's leader suffix `w`. -/
def worktreesName : String :=
  "vc-worktrees"

/-- The name of the `vc-dispatch` transient (`VersionControl/Dispatch.lean`),
the command `TransientApi.define` registers for it: the status buffer's
leader suffix `?`. -/
def dispatchName : String :=
  "vc-dispatch"

/-- The name the job that reads a status is registered under. -/
def readJob : String :=
  "vc-status-read"

/-- The name the job that reads `HEAD`'s recent commits for the Recent
commits section is registered under. -/
def recentJob : String :=
  "vc-status-recent"

/-- The name the job that stages or unstages is registered under. -/
def applyJob : String :=
  "vc-status-apply"

/-- The name the job that reads the two sides of a file's diff is
registered under. -/
def statusFetchJob : String :=
  "vc-status-fetch"

/-- The name the job that diffs the two sides of a file is registered
under. -/
def statusDiffJob : String :=
  "vc-status-diff"

/-- The name of the status buffer's major mode. -/
def modeName : String :=
  "vc-status"

/-! ## The view -/

namespace StatusView

/-- Whether `file`'s file is gone from the working tree, among the status's
`files` ("The view", in the module docs). -/
def deleted (files : Array FileStatus) (file : FileStatus) : Bool :=
  match file.state with
  | .changed _ (some .deleted) | .renamed _ (some .deleted) => true
  | .changed (some .deleted) none =>
    !files.any fun other => other.path == file.path && other.state == .untracked
  | _ => false

end StatusView

/-! ## The record -/

/-- A change as a tree. -/
def Change.encode : Change → Value
  | .added => .str "added"
  | .modified => .str "modified"
  | .deleted => .str "deleted"

/-- The change a tree is (`Change.encode`), if it is one. -/
def Change.decode? : Value → Option Change
  | .str "added" => some .added
  | .str "modified" => some .modified
  | .str "deleted" => some .deleted
  | _ => none

/-- Every kind of conflict. -/
def Conflict.all : List Conflict :=
  [.bothModified, .bothAdded, .bothDeleted, .addedByUs, .addedByThem, .deletedByUs, .deletedByThem]

/-- A change that may be none as a tree. -/
def encodeChange : Option Change → Value
  | some change => change.encode
  | none => .null

/-- The change that may be none a tree is (`encodeChange`), if it is one. -/
def decodeChange? : Value → Option (Option Change)
  | .null => some none
  | tree => some <$> Change.decode? tree

/-- A state as a tree. -/
def FileState.encode : FileState → Value
  | .changed staged unstaged =>
    .record [("changed", .list [encodeChange staged, encodeChange unstaged])]
  | .renamed origin unstaged => .record [("renamed", .list [.str origin, encodeChange unstaged])]
  | .untracked => .str "untracked"
  | .conflicted how => .record [("conflicted", .str how.describe)]

/-- The state a tree is (`FileState.encode`), if it is one. -/
def FileState.decode? : Value → Option FileState
  | .record [("changed", .list [staged, unstaged])] =>
    return .changed (← decodeChange? staged) (← decodeChange? unstaged)
  | .record [("renamed", .list [.str origin, unstaged])] =>
    return .renamed origin (← decodeChange? unstaged)
  | .str "untracked" => some .untracked
  | .record [("conflicted", .str how)] => (Conflict.all.find? (·.describe == how)).map .conflicted
  | _ => none

/-- A file as a tree: its path and its state. -/
def FileStatus.encode (file : FileStatus) : Value :=
  .list [.str file.path, file.state.encode]

/-- The file a tree is (`FileStatus.encode`), if it is one. -/
def FileStatus.decode? : Value → Option FileStatus
  | .list [.str path, state] =>
    (fun state => ({ path, state } : FileStatus)) <$> FileState.decode? state
  | _ => none

/-- What is checked out as a tree. -/
def Head.encode : Head → Value
  | .branch name => .record [("branch", .str name)]
  | .detached => .str "detached"

/-- What is checked out a tree is (`Head.encode`), if it is. -/
def Head.decode? : Value → Option Head
  | .record [("branch", .str name)] => some (.branch name)
  | .str "detached" => some .detached
  | _ => none

/-- A section as a tree: its name. -/
def StatusTree.SectionKind.encode (kind : StatusTree.SectionKind) : Value :=
  .str kind.name

/-- The section a tree is (`SectionKind.encode`), if it is one. -/
def StatusTree.SectionKind.decode? : Value → Option StatusTree.SectionKind
  | .str name => StatusTree.SectionKind.ofName? name
  | _ => none

/-- A node's key as a tree. -/
def StatusTree.NodeKey.encode : StatusTree.NodeKey → Value
  | .section kind => .record [("section", kind.encode)]
  | .file kind path => .record [("file", .list [kind.encode, .str path])]
  | .hunk kind path anchor => .record [("hunk", .list [kind.encode, .str path, .nat anchor])]

/-- The key a tree is (`NodeKey.encode`), if it is one. -/
def StatusTree.NodeKey.decode? : Value → Option StatusTree.NodeKey
  | .record [("section", kind)] => .section <$> StatusTree.SectionKind.decode? kind
  | .record [("file", .list [kind, .str path])] =>
    (fun kind => .file kind path) <$> StatusTree.SectionKind.decode? kind
  | .record [("hunk", .list [kind, .str path, .nat anchor])] =>
    (fun kind => .hunk kind path anchor) <$> StatusTree.SectionKind.decode? kind
  | _ => none

/-- Lines as a tree, each kept as it is, its line feed or none. -/
def encodeLines (lines : Array String) : Value :=
  .list (lines.toList.map .str)

/-- The lines a tree is (`encodeLines`), if it is. -/
def decodeLines? : Value → Option (Array String)
  | .list lines =>
    lines.toArray.mapM fun
      | .str line => some line
      | _ => none
  | _ => none

/-- A hunk as a tree: its rows and its four runs of lines. -/
def LineHunk.encode (hunk : LineHunk) : Value :=
  .list
    [.nat hunk.oldLine, .nat hunk.newLine, encodeLines hunk.before, encodeLines hunk.removed,
      encodeLines hunk.added, encodeLines hunk.after]

/-- The hunk a tree is (`LineHunk.encode`), if it is one. -/
def LineHunk.decode? : Value → Option LineHunk
  | .list [.nat oldLine, .nat newLine, before, removed, added, after] =>
    return {
        oldLine, newLine, before := ← decodeLines? before, removed := ← decodeLines? removed
        added := ← decodeLines? added, after := ← decodeLines? after }
  | _ => none

/-- A read hunk as a tree: the hunk shown and the hunk to discard. -/
def StatusTree.ReadHunk.encode (read : StatusTree.ReadHunk) : Value :=
  .list [read.hunk.encode, read.onWorktree.encode]

/-- The read hunk a tree is (`ReadHunk.encode`), if it is one. -/
def StatusTree.ReadHunk.decode? : Value → Option StatusTree.ReadHunk
  | .list [hunk, onWorktree] =>
    return { hunk := ← LineHunk.decode? hunk, onWorktree := ← LineHunk.decode? onWorktree }
  | _ => none

/-- A place as a tree: each of its keys with its index. -/
def StatusTree.Place.encode (place : StatusTree.Place) : Value :=
  .list (place.toList.map fun (key, index) => .list [key.encode, .nat index])

/-- The place a tree is (`Place.encode`), if it is one. -/
def StatusTree.Place.decode? : Value → Option StatusTree.Place
  | .list entries =>
    entries.toArray.mapM fun
      | .list [key, .nat index] => (·, index) <$> StatusTree.NodeKey.decode? key
      | _ => none
  | _ => none

/-- Who wrote a commit, as a tree: the author, the author time and the
subject. -/
def Authored.encode (authored : Authored) : Value :=
  .list [.str authored.author, .nat authored.time, .str authored.subject]

/-- Who wrote a commit, as a tree is it (`Authored.encode`), if it is. -/
def Authored.decode? : Value → Option Authored
  | .list [.str author, .nat time, .str subject] => some { author, time, subject }
  | _ => none

/-- A commit of a log as a tree: its id, its parents and who wrote it. -/
def LogEntry.encode (entry : LogEntry) : Value :=
  .list [.str entry.id, .list (entry.parents.toList.map .str), entry.authored.encode]

/-- The commit of a log a tree is (`LogEntry.encode`), if it is one. -/
def LogEntry.decode? : Value → Option LogEntry
  | .list [.str id, .list parents, authored] => do
    let parents ←
      parents.toArray.mapM fun
          | .str parent => some parent
          | _ => none
    return { id, parents, authored := ← Authored.decode? authored }
  | _ => none

/-- An upstream as a tree: its name, its remote or null, its branch, and its
counts or null. -/
def Upstream.encode (upstream : Upstream) : Value :=
  .list
    [.str upstream.name,
      match upstream.remote with
      | some remote => .str remote
      | none => .null,
      .str upstream.branch,
      match upstream.divergence with
      | some counts => .list [.nat counts.ahead, .nat counts.behind]
      | none => .null]

/-- The upstream a tree is (`Upstream.encode`), if it is one. -/
def Upstream.decode? : Value → Option Upstream
  | .list [.str name, remote, .str branch, divergence] => do
    let remote ←
      match remote with
      | .str remote =>
        some (some remote)
      | .null =>
        some none
      | _ =>
        none
    let divergence ←
      match divergence with
      | .list [.nat ahead, .nat behind] =>
        some (some ⟨ahead, behind⟩)
      | .null =>
        some none
      | _ =>
        none
    return { name, remote, branch, divergence }
  | _ => none

/-- A remote as a tree: its name and its branches. -/
def Remote.encode (remote : Remote) : Value :=
  .list [.str remote.name, .list (remote.branches.toList.map .str)]

/-- The remote a tree is (`Remote.encode`), if it is one. -/
def Remote.decode? : Value → Option Remote
  | .list [.str name, .list branches] => do
    let branches ←
      branches.toArray.mapM fun
          | .str branch => some branch
          | _ => none
    return { name, branches }
  | _ => none

/-- A local branch as a tree: its name, and its upstream's remote and branch
or null. -/
def LocalBranch.encode (branch : LocalBranch) : Value :=
  .list
    [.str branch.name,
      match branch.upstream with
      | some upstream => .list [.str upstream.remote, .str upstream.branch]
      | none => .null]

/-- The local branch a tree is (`LocalBranch.encode`), if it is one. -/
def LocalBranch.decode? : Value → Option LocalBranch
  | .list [.str name, .list [.str remote, .str branch]] =>
    some { name, upstream := some { remote, branch } }
  | .list [.str name, .null] => some { name }
  | _ => none

/-- A stash as a tree: its id and its message. -/
def Stash.encode (stash : Stash) : Value :=
  .list [.str stash.id, .str stash.message]

/-- The stash a tree is (`Stash.encode`), if it is one. -/
def Stash.decode? : Value → Option Stash
  | .list [.str id, .str message] => some { id, message }
  | _ => none

/-- Whose cursor follows which node across the read after a write ("The
commands", in the module docs). -/
structure Follow where
  /-- The number of the view that asked for the write. -/
  view : Nat
  /-- Where the node acted on was. -/
  place : StatusTree.Place
  deriving DecidableEq, Repr

/-- A follow as a tree, or none. -/
def Follow.encode : Option Follow → Value
  | some follow => .record [("view", .nat follow.view), ("place", follow.place.encode)]
  | none => .null

/-- The follow a tree is (`Follow.encode`), if it is one: `some none` for
none. -/
def Follow.decode? : Value → Option (Option Follow)
  | .null => some none
  | .record [("view", .nat view), ("place", place)] =>
    (fun place => some { view, place }) <$> StatusTree.Place.decode? place
  | _ => none

/-- What a workspace keeps of its status buffer ("The record", in the module
docs). -/
structure StatusRecord where
  /-- The number of its status buffer. -/
  buffer : Option Nat := none
  /-- What was checked out when it was last read. -/
  head : Head := .detached
  /-- The files last shown, in the status's order. -/
  files : Array FileStatus := #[]
  /-- The overrides of the tree's default folds. -/
  folds : StatusTree.Folds := #[]
  /-- The hunks read of each file shown, since the last read. -/
  diffs : StatusTree.Diffs := #[]
  /-- The node a view's cursor follows until the record is settled, after a
  write. -/
  follow : Option Follow := none
  /-- The generation of the last read or write that did something, which a
  diff started before it is dropped by. -/
  generation : Nat := 0
  /-- `HEAD`'s recent commits, newest first, as the recent read last read
  them ("The recent read", in the module docs). -/
  recent : Array LogEntry := #[]
  /-- Whether the recent read last found `HEAD` unborn. -/
  unborn : Bool := false
  /-- The checked-out branch's upstream, as the last read read it. -/
  upstream : Option Upstream := none
  /-- The upstream's commits `HEAD` lacks, as the recent read last read
  them. -/
  unpulled : Array LogEntry := #[]
  /-- `HEAD`'s commits the upstream lacks, as the recent read last read
  them. -/
  unpushed : Array LogEntry := #[]
  /-- The remotes, as the recent read last read them, which the fetch and
  push transients' prompts offer. -/
  remotes : Array Remote := #[]
  /-- The local branches with their upstreams, as the recent read last read
  them, which the branch transient's prompts offer. -/
  branches : Array LocalBranch := #[]
  /-- The stashes, newest first, as the recent read last read them, which
  the Stashes section draws and the stash transient acts on. -/
  stashes : Array Stash := #[]
  deriving DecidableEq, Repr

/-- A record as a tree. -/
def StatusRecord.encode (record : StatusRecord) : Value :=
  .record
    [("buffer",
        match record.buffer with
        | some index => .nat index
        | none => .null),
      ("head", record.head.encode), ("files", .list (record.files.toList.map (·.encode))),
      ("folds",
        .list (record.folds.toList.map fun (key, isOpen) => .list [key.encode, .bool isOpen])),
      ("diffs",
        .list
          (record.diffs.toList.map fun ((kind, path), hunks) =>
            .list [kind.encode, .str path, .list (hunks.toList.map (·.encode))])),
      ("follow", Follow.encode record.follow), ("generation", .nat record.generation),
      ("recent", .list (record.recent.toList.map (·.encode))), ("unborn", .bool record.unborn),
      ("upstream", (record.upstream.map (·.encode)).getD .null),
      ("unpulled", .list (record.unpulled.toList.map (·.encode))),
      ("unpushed", .list (record.unpushed.toList.map (·.encode))),
      ("remotes", .list (record.remotes.toList.map (·.encode))),
      ("branches", .list (record.branches.toList.map (·.encode))),
      ("stashes", .list (record.stashes.toList.map (·.encode)))]

/-- The record a tree is (`StatusRecord.encode`), if it is one. -/
def StatusRecord.decode? : Value → Option StatusRecord
  |
  .record
      [("buffer", buffer), ("head", head), ("files", .list files), ("folds", .list folds),
        ("diffs", .list diffs), ("follow", follow), ("generation", .nat generation),
        ("recent", .list recent), ("unborn", .bool unborn), ("upstream", upstream),
        ("unpulled", .list unpulled), ("unpushed", .list unpushed), ("remotes", .list remotes),
        ("branches", .list branches), ("stashes", .list stashes)] =>
    do
    let buffer ←
      match buffer with
      | .nat index =>
        some (some index)
      | .null =>
        some none
      | _ =>
        none
    let folds ←
      folds.toArray.mapM fun
          | .list [key, .bool isOpen] => (·, isOpen) <$> StatusTree.NodeKey.decode? key
          | _ => none
    let diffs ←
      diffs.toArray.mapM fun
          | .list [kind, .str path, .list hunks] => do
            return ((← StatusTree.SectionKind.decode? kind, path),
                ← hunks.toArray.mapM StatusTree.ReadHunk.decode?)
          | _ => none
    let upstream ←
      match upstream with
      | .null =>
        some none
      | value =>
        some <$> Upstream.decode? value
    return {
        buffer, head := ← Head.decode? head, files := ← files.toArray.mapM FileStatus.decode?
        folds, diffs, follow := ← Follow.decode? follow, generation
        recent := ← recent.toArray.mapM LogEntry.decode?, unborn, upstream
        unpulled := ← unpulled.toArray.mapM LogEntry.decode?
        unpushed := ← unpushed.toArray.mapM LogEntry.decode?
        remotes := ← remotes.toArray.mapM Remote.decode?
        branches := ← branches.toArray.mapM LocalBranch.decode?
        stashes := ← stashes.toArray.mapM Stash.decode? }
  | _ => none

/-- What the tree draws of `record` for the workspace labelled `label`. -/
def StatusRecord.input (record : StatusRecord) (label : String) : StatusTree.Input :=
  { label, head := record.head, files := record.files, diffs := record.diffs, folds := record.folds,
    recent := record.recent, upstream := record.upstream, unpulled := record.unpulled
    unpushed := record.unpushed, stashes := record.stashes }

/-- Whether every file of `record` that is open, in a section that expands,
has its hunks read: then a follow has gone where it goes ("The commands", in
the module docs). -/
def StatusRecord.settled (record : StatusRecord) : Bool :=
  (StatusTree.sectionsOf record.files).all fun (kind, files) =>
    !kind.expandable ||
      files.all fun file =>
        !record.folds.isOpen (.file kind file.path) || (record.diffs.find? kind file.path).isSome

/-- A workspace's record of its status buffer. -/
def statusStore : Store StatusRecord :=
  { name := "vc-status", version := 7, initial := {}, encode := StatusRecord.encode
    decode := StatusRecord.decode? }

/-- The kept status buffer of `record`, while its number still names a
buffer. -/
def kept (state : EditorState) (record : StatusRecord) : Option BufferId :=
  (record.buffer.filter fun index => (state.buffer? ⟨index⟩).isSome).map (⟨·⟩)

/-! ## The orders -/

/-- The job key of the reads of the repository at `root`. -/
def keyOf (root : System.FilePath) : String :=
  s!"{statusName} {(Location.local root).describe}"

/-- What a read is started with. -/
structure ReadOrder where
  /-- The repository's root, the workspace's. -/
  root : System.FilePath
  /-- The git program. -/
  git : String
  /-- The workspace's label. -/
  label : String
  /-- The view that asked. -/
  view : ViewId
  /-- Whether the buffer is shown once it is written. -/
  shows : Bool
  deriving DecidableEq, Repr

/-- The order as the arguments a job is started with. -/
def ReadOrder.arguments (order : ReadOrder) : List Argument :=
  [.str order.root.toString, .str order.git, .str order.label, .nat order.view.index,
    .bool order.shows]

/-- The order `arguments` are, if they are one (`ReadOrder.arguments`). -/
def ReadOrder.ofArguments? : List Argument → Option ReadOrder
  | [.str root, .str git, .str label, .nat view, .bool shows] =>
    some { root, git, label, view := ⟨view⟩, shows }
  | _ => none

/-- What the recent read is started with ("The recent read", in the module
docs): the read it follows, less its `shows`, that read's generation, and
whether its status has an upstream with a divergence, so the two ranges
are asked. -/
structure RecentOrder where
  /-- The read it follows, whose `shows` is off. -/
  read : ReadOrder
  /-- The generation of the read it follows. -/
  generation : Nat
  /-- Whether the status just read has an upstream whose commit is there. -/
  upstream : Bool := false
  deriving DecidableEq, Repr

/-- The order as the arguments a job is started with: the read's first four,
then the generation and whether to read the ranges. -/
def RecentOrder.arguments (order : RecentOrder) : List Argument :=
  order.read.arguments.take 4 ++ [.nat order.generation, .bool order.upstream]

/-- The order `arguments` are, if they are one (`RecentOrder.arguments`). -/
def RecentOrder.ofArguments? : List Argument → Option RecentOrder
  | [.str root, .str git, .str label, .nat view, .nat generation, .bool upstream] =>
    some { read := { root, git, label, view := ⟨view⟩, shows := false }, generation, upstream }
  | _ => none

/-- The job key of the recent reads of the repository at `root`, so a later
read's replaces one in flight. -/
def recentKeyOf (root : System.FilePath) : String :=
  s!"{recentJob} {(Location.local root).describe}"

/-- A hunk as job arguments: its rows, then its four runs of lines, each
joined. The one encoding of a hunk a job is started with: the status
buffer's writes carry it, and so does `vc-stage-hunk`'s apply
(`applyArguments`, `VersionControl/Stage.lean`). -/
def hunkArguments (hunk : LineHunk) : List Argument :=
  [.nat hunk.oldLine, .nat hunk.newLine, .str (String.join hunk.before.toList),
    .str (String.join hunk.removed.toList), .str (String.join hunk.added.toList),
    .str (String.join hunk.after.toList)]

/-- The hunk at the start of `arguments` (`hunkArguments`), each run split at
its line feeds again, and the arguments after it. -/
def hunkSplit? : List Argument → Option (LineHunk × List Argument)
  |
  .nat oldLine :: .nat newLine :: .str before :: .str removed :: .str added :: .str after :: rest =>
    some (LineHunk.make oldLine newLine before removed added after, rest)
  | _ => none

/-- Paths as job arguments: how many, then each. -/
def pathArguments (paths : Array String) : List Argument :=
  .nat paths.size :: paths.toList.map .str

/-- The paths at the start of `arguments` (`pathArguments`), and the
arguments after them. -/
def pathsSplit? : List Argument → Option (Array String × List Argument)
  | .nat count :: rest => do
    let paths ←
      (rest.take count).toArray.mapM fun
          | .str path => some path
          | _ => none
    if paths.size == count then
      some (paths, rest.drop count)
    else
      none
  | _ => none

/-- A write as job arguments: its kind, then its paths or its path and hunk;
any request that is no write as a status read's, `status`. -/
def Request.writeArguments : Request → List Argument
  | .stage paths => .str "stage" :: pathArguments paths
  | .unstage paths => .str "unstage" :: pathArguments paths
  | .stageHunk path hunk => .str "stageHunk" :: .str path :: hunkArguments hunk
  | .unstageHunk path hunk => .str "unstageHunk" :: .str path :: hunkArguments hunk
  | .discard (.hunk path hunk) => .str "discardHunk" :: .str path :: hunkArguments hunk
  | .discard (.files paths) => .str "discardFiles" :: pathArguments paths
  | .discard (.untracked paths) => .str "discardUntracked" :: pathArguments paths
  | _ => [.str "status"]

/-- The write at the start of `arguments` (`Request.writeArguments`), and the
arguments after it. -/
def Request.writeSplit? : List Argument → Option (Request × List Argument)
  | .str "stage" :: rest => (pathsSplit? rest).map fun (paths, rest) => (.stage paths, rest)
  | .str "unstage" :: rest => (pathsSplit? rest).map fun (paths, rest) => (.unstage paths, rest)
  | .str "stageHunk" :: .str path :: rest =>
    (hunkSplit? rest).map fun (hunk, rest) => (.stageHunk path hunk, rest)
  | .str "unstageHunk" :: .str path :: rest =>
    (hunkSplit? rest).map fun (hunk, rest) => (.unstageHunk path hunk, rest)
  | .str "discardHunk" :: .str path :: rest =>
    (hunkSplit? rest).map fun (hunk, rest) => (.discard (.hunk path hunk), rest)
  | .str "discardFiles" :: rest =>
    (pathsSplit? rest).map fun (paths, rest) => (.discard (.files paths), rest)
  | .str "discardUntracked" :: rest =>
    (pathsSplit? rest).map fun (paths, rest) => (.discard (.untracked paths), rest)
  | .str "status" :: rest => some (.status, rest)
  | _ => none

/-- A node's key as job arguments. -/
def StatusTree.NodeKey.arguments : StatusTree.NodeKey → List Argument
  | .section kind => [.str "section", .str kind.name]
  | .file kind path => [.str "file", .str kind.name, .str path]
  | .hunk kind path anchor => [.str "hunk", .str kind.name, .str path, .nat anchor]

/-- The key at the start of `arguments` (`NodeKey.arguments`), and the
arguments after it. -/
def StatusTree.NodeKey.split? : List Argument → Option (StatusTree.NodeKey × List Argument)
  | .str "section" :: .str kind :: rest =>
    (StatusTree.SectionKind.ofName? kind).map fun kind => (.section kind, rest)
  | .str "file" :: .str kind :: .str path :: rest =>
    (StatusTree.SectionKind.ofName? kind).map fun kind => (.file kind path, rest)
  | .str "hunk" :: .str kind :: .str path :: .nat anchor :: rest =>
    (StatusTree.SectionKind.ofName? kind).map fun kind => (.hunk kind path anchor, rest)
  | _ => none

/-- A place as job arguments: how many keys, then each key and its
index. -/
def StatusTree.Place.arguments (place : StatusTree.Place) : List Argument :=
  .nat place.size :: place.toList.flatMap fun (key, index) => key.arguments ++ [.nat index]

/-- The place at the start of `arguments` (`Place.arguments`), and the
arguments after it. -/
def StatusTree.Place.split? : List Argument → Option (StatusTree.Place × List Argument)
  | .nat count :: rest =>
    (List.range count).foldlM
      (fun ((place, rest) : StatusTree.Place × List Argument) _ => do
        let (key, rest) ← StatusTree.NodeKey.split? rest
        match rest with
        | .nat index :: rest =>
          some (place.push (key, index), rest)
        | _ =>
          none)
      (#[], rest)
  | _ => none

/-- What a write is started with ("The commands", in the module docs): the
read it is followed by, the requests, run in order, and where the node
acted on was, for the cursor to follow. -/
structure ApplyOrder where
  /-- The read that follows it, whose `shows` is off. -/
  read : ReadOrder
  /-- The requests, run in order. -/
  requests : Array Request
  /-- Where the node acted on was. -/
  place : StatusTree.Place := #[]
  deriving DecidableEq, Repr

/-- The order as the arguments a job is started with: the read's, less its
`shows`, then the place, then how many requests and each. -/
def ApplyOrder.arguments (order : ApplyOrder) : List Argument :=
  order.read.arguments.take 4 ++ order.place.arguments ++
    .nat order.requests.size :: order.requests.toList.flatMap Request.writeArguments

/-- The order `arguments` are, if they are one (`ApplyOrder.arguments`). -/
def ApplyOrder.ofArguments? : List Argument → Option ApplyOrder
  | .str root :: .str git :: .str label :: .nat view :: rest => do
    let (place, rest) ← StatusTree.Place.split? rest
    let .nat count :: rest := rest | none
    let (requests, rest) ←
      (List.range count).foldlM
          (fun ((requests, rest) : Array Request × List Argument) _ => do
            let (request, rest) ← Request.writeSplit? rest
            return (requests.push request, rest))
          (#[], rest)
    if !rest.isEmpty then
      none
    return { read := { root, git, label, view := ⟨view⟩, shows := false }, requests, place }
  | _ => none

/-- What reading a file's diff is started with ("The diff pipeline", in the
module docs): the read it is of, less its `shows`, the read's generation,
the file's section, its path and the origin of a staged rename. -/
structure DiffOrder where
  /-- The read it is of, whose `shows` is off. -/
  read : ReadOrder
  /-- The generation of the read the file was shown by. -/
  generation : Nat
  /-- The file's section. -/
  kind : StatusTree.SectionKind
  /-- The file's path. -/
  path : String
  /-- The path it was renamed from, empty when it was not. -/
  origin : String
  deriving DecidableEq, Repr

/-- The order as the arguments a job is started with: the read's first
four, then the generation, the section's name, the path and the origin. -/
def DiffOrder.arguments (order : DiffOrder) : List Argument :=
  order.read.arguments.take 4 ++
    [.nat order.generation, .str order.kind.name, .str order.path, .str order.origin]

/-- The order at the start of `arguments`, if they start with one, and the
arguments after it. -/
def DiffOrder.split? : List Argument → Option (DiffOrder × List Argument)
  |
  .str root ::
      .str git ::
      .str label :: .nat view :: .nat generation :: .str kind :: .str path :: .str origin :: rest =>
    (StatusTree.SectionKind.ofName? kind).map fun kind =>
      ({  read := { root, git, label, view := ⟨view⟩, shows := false }, generation, kind, path
          origin }, rest)
  | _ => none

/-- The order `arguments` are, if they are one (`DiffOrder.arguments`). -/
def DiffOrder.ofArguments? (arguments : List Argument) : Option DiffOrder :=
  match DiffOrder.split? arguments with
  | some (order, []) => some order
  | _ => none

/-- The key of a file's fetch: by the root, the section and the path, so a
fetch of a later read replaces one in flight. -/
def DiffOrder.key (order : DiffOrder) : String :=
  s!"{statusFetchJob} {order.read.root} {order.kind.name} {order.path}"

/-- What a file's diff job is started with: its order and the snapshots of
its two sides. -/
structure SnapshotsOrder where
  /-- What reading the diff was started with. -/
  order : DiffOrder
  /-- The snapshot of the old side. -/
  old : SnapshotId
  /-- The snapshot of the new side. -/
  new : SnapshotId
  deriving DecidableEq, Repr

/-- The order as the arguments a job is started with: the diff order's, then
the two snapshots. -/
def SnapshotsOrder.arguments (order : SnapshotsOrder) : List Argument :=
  order.order.arguments ++ [.nat order.old.index, .nat order.new.index]

/-- The order `arguments` are, if they are one (`SnapshotsOrder.arguments`). -/
def SnapshotsOrder.ofArguments? (arguments : List Argument) : Option SnapshotsOrder := do
  match ← DiffOrder.split? arguments with
  | (order, [.nat old, .nat new]) =>
    some { order, old := ⟨old⟩, new := ⟨new⟩ }
  | _ =>
    none

/-- Releases both snapshots of `order`. -/
def SnapshotsOrder.release (order : SnapshotsOrder) : EditorM Unit := do
  order.old.release
  order.new.release

/-! ## The buffer and the commands -/

/-- The name of the status buffer of the workspace labelled `label`. -/
def bufferName (label : String) : String :=
  s!"*{statusName}: {label}*"

/-- What a command says of a refusal of the version-control interface. -/
def failed (error : Error) : String :=
  s!"{statusName}: {error.describe}"

/-- Starts the read of `order`, keyed by its root; a start that is refused
is said. -/
def startRead (order : ReadOrder) : EditorM Unit := do
  if let .error refusal← startJob readJob order.arguments (key := some (keyOf order.root)) then
    message s!"{statusName}: {refusal.describe}"

/-- Starts the read of `order` once a write may have changed its workspace,
if the workspace keeps a status buffer, so that buffer shows the
repository as the write left it: the one re-read the jobs that write share
(the apply's, the commit's, the remote and branch jobs'). -/
def rereadKept (order : ReadOrder) : EditorM Unit := do
  let state ← editorState
  if (kept state (state.workspaces.get statusStore (.local order.root))).isSome then
    startRead order

/-- The row of the cursor of `view` showing `text`, if it has one. -/
def cursorRow (view : ViewId) (text : TextId) : EditorM (Option Nat) := do
  match ← view.selection with
  | .ok selection =>
    return some (← selectionRow text selection)
  | .error _ =>
    return none

/-- Replaces the text of the status buffer `id` with `content`, inside
`writing`, each view of it keeping its cursor's row, clamped to the
text. The drawn text is marked as the buffer's saved state
(`UndoTree.markSaved`): a redraw is not an edit the user made, so the buffer
stays unmodified and its mode line shows no modified mark. -/
def replace (id : BufferId) (content : String) : EditorM Unit := do
  let .ok text ← id.text | return
  let state ← editorState
  let mut rows := #[]
  for window in state.windows.filter (·.buffer == id) do
    if let some row← cursorRow window.id text then
      rows := rows.push (window.id, row)
  id.writing do
      text.replaceRange 0 (← text.byteLength) content
  if let .ok synced← id.synced then
    discard <| EditorState.ask (.setHistory id synced.history.markSaved)
  let count ← text.lineCount
  for (view, row) in rows do
    Jumps.placeCursor view (← text.offsetOf ⟨min row (count - 1), 0⟩)

/-- Draws `record` into the status buffer `id` of the workspace labelled
`label`: its text replaced, each view keeping its cursor's row, and its
spans set. -/
def redraw (id : BufferId) (label : String) (record : StatusRecord) : EditorM Unit := do
  let rendered := StatusTree.render (record.input label)
  replace id rendered.text
  discard <| id.setSpans rendered.spans

/-- `record` once its follow has moved its view's cursor ("The commands", in
the module docs): to the row `StatusTree.resolve` gives among `nodes`, the
tree of the status buffer `id` just drawn, while that view shows `id`; its
follow cleared once the record is settled. -/
def following (id : BufferId) (nodes : Array StatusTree.Node) (record : StatusRecord) :
    EditorM StatusRecord := do
  let some follow := record.follow | return record
  let view : ViewId := ⟨follow.view⟩
  if let some row := StatusTree.resolve nodes follow.place then
    if ((← editorState).window? view).any (·.buffer == id) then
      if let .ok text← id.text then
        Jumps.placeCursor view (← text.offsetOf ⟨row, 0⟩)
  return if record.settled then { record with follow := none } else record

/-- Writes `record` as the record of the workspace at `location`, labelled
`label`, and redraws its kept status buffer, if it has one, moving its
follow's cursor (`following`). -/
def keep (label : String) (location : Location) (record : StatusRecord) : EditorM Unit := do
  let mut record := record
  if let some id := kept (← editorState) record then
    redraw id label record
    record ← following id (StatusTree.render (record.input label)).nodes record
  discard <| Workspace.set statusStore location record

/-- One side of a file's diff, as its fetch read it: a text, or a load the
job holds. -/
inductive Side where
  /-- Content read through git, or nothing. -/
  | text (content : String)
  /-- A file loaded from disk, held by the job. -/
  | loaded (snapshot : JobSnapshotId)

/-- A side made a snapshot ("The diff pipeline", in the module docs). -/
def Side.snapshot : Side → EditorM SnapshotId
  | .text content => snapshotOf content
  | .loaded held => do
    return ← held.adopt

/-- The hunks of `hunks`, each located with its context over the snapshots
of `order` ("The diff pipeline", in the module docs): an Unstaged hunk twice,
to stage and to discard. -/
def locateHunks (order : SnapshotsOrder) (hunks : Except DiffError Diff.Hunks) :
    TextM (Except DiffError (Array StatusTree.ReadHunk)) := do
  match hunks with
  | .error error =>
    return .error error
  | .ok hunks =>
    let old ← snapshotLines order.old
    let new ← snapshotLines order.new
    let side : HunkSide := if order.order.kind == .staged then .unstage else .stage
    let located ←
      hunks.mapM fun hunk => do
          let shown ← LineHunk.locate side old new hunk
          let onWorktree ←
            if order.order.kind == .unstaged then
              LineHunk.locate .discard old new hunk
            else
              pure shown
          return ({ hunk := shown, onWorktree } : StatusTree.ReadHunk)
    return .ok located

/-- The command a finished diff hands the loop ("The diff pipeline", in the
module docs): both snapshots are released, whatever came of it. -/
def statusDiffed (order : SnapshotsOrder) (hunks : Except DiffError Diff.Hunks) : EditorM Unit := do
  let located ←
    tryCatch (locateHunks order hunks) fun error => do
        order.release
        throw error
  order.release
  let diff := order.order
  let location := Location.local diff.read.root
  let record := (← editorState).workspaces.get statusStore location
  if record.generation != diff.generation then
    return
  match located with
  | .error error =>
    message s!"{statusName}: {diff.path}: {error.describe}"
    if record.follow.isSome then
      discard <| Workspace.set statusStore location { record with follow := none }
  | .ok hunks =>
    let key := (diff.kind, diff.path)
    keep diff.read.label location
        { record with
          diffs := (record.diffs.filter (·.1 != key)).push (key, hunks)
          folds :=
            record.folds.pruneHunks diff.kind diff.path
              (StatusTree.hunkAnchors diff.kind (hunks.map (·.hunk))) }

/-- The diff job: the hunks of the old side against the new, and finishes with
what they come to (`statusDiffed`). It fails only for arguments that are not
a diff's. -/
def statusDiffWork (arguments : List Argument) : Work := fun _ => do
  let some order :=
    SnapshotsOrder.ofArguments?
      arguments | throw s!"{statusDiffJob}: its arguments are not a diff order"
  return statusDiffed order
      (← Diff.hunks (.snapshot order.old) (.snapshot order.new) FilesApi.diffLineLimit)

/-- The command a finished fetch hands the loop ("The diff pipeline", in the
module docs). -/
def statusFetched (order : DiffOrder) (sides : Except String (Side × Side)) : EditorM Unit := do
  let location := Location.local order.read.root
  let record := (← editorState).workspaces.get statusStore location
  if record.generation != order.generation then
    return
  match sides with
  | .error why =>
    message s!"{statusName}: {order.path}: {why}"
    keep order.read.label location
        { record with folds := record.folds.set (.file order.kind order.path) false }
  | .ok (old, new) =>
    let diff : SnapshotsOrder := { order, old := ← old.snapshot, new := ← new.snapshot }
    if let .error refusal← startJob statusDiffJob diff.arguments then
      diff.release
      message s!"{statusName}: {refusal.describe}"

/-- The fetch job: reads the two sides of its order's file ("The diff
pipeline", in the module docs), and finishes with what they come to
(`statusFetched`). It fails only for arguments that are not a diff
order. -/
def statusFetchWork (arguments : List Argument) : Work := fun _ => do
  let some order :=
    DiffOrder.ofArguments?
      arguments | throw s!"{statusFetchJob}: its arguments are not a diff order"
  let handler := Git.handler order.read.git order.read.root
  let read (revision path : String) : JobM (Except String Side) := do
    match ← Program.runM handler (fileAt revision path) with
    | .ok content =>
      return .ok (.text (content.getD ""))
    | .error error =>
      return .error error.describe
  let load (missingIsEmpty : Bool) : JobM (Except String Side) := do
    match ← File.load (order.read.root / order.path) FilesApi.loadLimit with
    | .ok loaded =>
      return .ok (.loaded loaded.snapshot)
    | .error .notFound =>
      return if missingIsEmpty then .ok (.text "") else .error FileError.notFound.describe
    | .error error =>
      return .error error.describe
  let both (old new : Except String Side) : Except String (Side × Side) := do
    return (← old, ← new)
  let sides ←
    match order.kind with
    | .untracked =>
      pure (both (.ok (.text "")) (← load false))
    | .unstaged =>
      pure (both (← read "" order.path) (← load true))
    | .staged =>
      pure
          (both (← read "HEAD" (if order.origin.isEmpty then order.path else order.origin))
            (← read "" order.path))
    | .unmerged =>
      pure (.error s!"{order.path} is unmerged")
  return statusFetched order sides

/-- Starts reading the diff of `file` of the section `kind`, shown by the
read of generation `generation` of the status buffer of `read`, keyed by
its file; a start that is refused is said. -/
def startFetch (read : ReadOrder) (generation : Nat) (kind : StatusTree.SectionKind)
    (file : FileStatus) : EditorM Unit := do
  let origin :=
    match file.state with
    | .renamed origin _ => origin
    | _ => ""
  let order : DiffOrder :=
    { read := { read with shows := false }, generation, kind, path := file.path, origin }
  if let .error refusal← startJob statusFetchJob order.arguments (key := some order.key) then
    message s!"{statusName}: {refusal.describe}"

/-- What the recent read read ("The recent read", in the module docs):
`HEAD`'s log, the branches with the remotes, the stashes, and, when asked,
the unpulled and the unpushed ranges. -/
structure RecentRead where
  /-- `HEAD`'s last commits. -/
  log : Except Error (Array LogEntry)
  /-- The local branches and the remotes. -/
  branches : Except Error Branches
  /-- The stashes, newest first. -/
  stashes : Except Error (Array Stash) := .ok #[]
  /-- The upstream's commits `HEAD` lacks and `HEAD`'s the upstream lacks;
  none when not asked. -/
  ranges : Option (Except Error (Array LogEntry) × Except Error (Array LogEntry)) := none

/-- The program of the recent read: `HEAD`'s log of `StatusTree.recentLimit`
commits, the branches with the remotes, the stashes, and when `upstream`
the ranges `HEAD..@{upstream}` and `@{upstream}..HEAD`, each of
`StatusTree.upstreamLimit` commits. -/
def recentProgram (upstream : Bool) : VersionControlM RecentRead := do
  let recent ← log "HEAD" StatusTree.recentLimit
  let branches ← branches
  let stashes ← stashes
  if upstream then
    let unpulled ← logRange "HEAD" "@{upstream}" StatusTree.upstreamLimit
    let unpushed ← logRange "@{upstream}" "HEAD" StatusTree.upstreamLimit
    return { log := recent, branches, stashes, ranges := some (unpulled, unpushed) }
  else
    return { log := recent, branches, stashes }

/-- The command a finished recent read hands the loop ("The recent read", in
the module docs): a record of another generation drops it; commits are kept
and drawn; an unborn `HEAD` keeps none, says nothing and marks the record
unborn; any other refusal keeps none and is said. The branches and the
remotes, from one read, the stashes and the ranges are kept, the ranges
none when not asked; a refusal of any is said and leaves it empty. The
buffer is redrawn only when what it draws changes. -/
def recentShown (order : RecentOrder) (read : RecentRead) : EditorM Unit := do
  let location := Location.local order.read.root
  let old := (← editorState).workspaces.get statusStore location
  if old.generation != order.generation then
    return
  let said {α : Type} (reply : Except Error (Array α)) : EditorM (Array α) := do
    match reply with
    | .ok values =>
      return values
    | .error error =>
      message (failed error)
      return #[]
  let record :=
    match read.log with
    | .ok entries =>
      { old with
        recent := entries, unborn := false }
    | .error error =>
      { old with
        recent := #[], unborn := error == Error.notACommit "HEAD" }
  if let .error error := read.log then
    unless record.unborn do
      message (failed error)
  let (branches, remotes) ←
    match read.branches with
    | .ok read =>
      pure (read.locals, read.remotes)
    | .error error =>
      message (failed error)
      pure (#[], #[])
  let stashes ← said read.stashes
  let (unpulled, unpushed) ←
    match read.ranges with
    | some (unpulled, unpushed) =>
      pure (← said unpulled, ← said unpushed)
    | none =>
      pure (#[], #[])
  let record :=
    { record with
      remotes, branches, stashes, unpulled, unpushed }
  if record.input order.read.label == old.input order.read.label then
    discard <| Workspace.set statusStore location record
  else
    keep order.read.label location record

/-- The recent read job: asks the implementation `connect` makes of its
order's repository for what the recent read reads (`recentProgram`), and
finishes with what it comes to (`recentShown`). Its implementation is a
parameter, git's by default, as the log's is. It fails only for arguments
that are not a recent order. -/
def recentReadWork (connect : String → System.FilePath → Handler := Git.handler)
    (arguments : List Argument) : Work := fun _ => do
  let some order :=
    RecentOrder.ofArguments? arguments | throw s!"{recentJob}: its arguments are not a recent order"
  return recentShown order
      (← Program.runM (connect order.read.git order.read.root) (recentProgram order.upstream))

/-- Starts the recent read that follows the read `order` of generation
`generation`, keyed by its root, asking for the ranges when `upstream`; a
start that is refused is said. -/
def startRecent (order : ReadOrder) (generation : Nat) (upstream : Bool := false) : EditorM Unit :=
  do
  let recent : RecentOrder := { read := { order with shows := false }, generation, upstream }
  if let .error refusal←
      startJob recentJob recent.arguments (key := some (recentKeyOf order.root)) then
    message s!"{statusName}: {refusal.describe}"

/-- The command a finished read hands the loop ("What the read comes to", in
the module docs). -/
def shown (order : ReadOrder) (reply : Except Error Status) : EditorM Unit := do
  match reply with
  | .error error =>
    message (failed error)
    let location := Location.local order.root
    let record := (← editorState).workspaces.get statusStore location
    if record.follow.isSome then
      discard <| Workspace.set statusStore location { record with follow := none }
  | .ok status =>
    let location := Location.local order.root
    let state ← editorState
    let old := state.workspaces.get statusStore location
    let record : StatusRecord :=
      { old with
        head := status.head, files := status.files, folds := old.folds.prune status.files
        diffs := #[], generation := old.generation + 1, upstream := status.upstream }
    let rendered := StatusTree.render (record.input order.label)
    let id ←
      match kept state old with
      | some id =>
        replace id rendered.text
        pure id
      | none =>
        let some id ← readOnlyBufferOf (bufferName order.label) rendered.text location | return
        discard <| id.setMajorMode modeName
        pure id
    discard <| id.setSpans rendered.spans
    let record ← following id rendered.nodes { record with buffer := some id.index }
    discard <| Workspace.set statusStore location record
    for (kind, files) in StatusTree.sectionsOf status.files do
      if kind.expandable then
        for file in files do
          if record.folds.isOpen (.file kind file.path) then
            startFetch order record.generation kind file
    startRecent order record.generation
        (status.upstream.any fun upstream => upstream.divergence.isSome)
    if order.shows then
      displayFor id order.view statusName

/-- The read job: asks its order's repository for its status through git,
and finishes with what it comes to (`shown`). It fails only for arguments
that are not a read order. -/
def readWork (arguments : List Argument) : Work := fun _ => do
  let some order :=
    ReadOrder.ofArguments? arguments | throw s!"{readJob}: its arguments are not a read order"
  return shown order (← Program.runM (Git.handler order.git order.root) status)

/-- The command a finished write hands the loop ("The commands", in the module
docs): a refusal is said, and when one request or more was done the record
takes the follow of the order's view and place and a new generation, so a
diff of the read before the write is dropped and cannot settle the follow,
and the status is read again into the buffer, without showing it. -/
def applied (order : ApplyOrder) (outcome : StatusAction.WriteOutcome) : EditorM Unit := do
  if let some error := outcome.refusal then
    message (failed error)
  if outcome.done > 0 then
    let location := Location.local order.read.root
    let record := (← editorState).workspaces.get statusStore location
    discard <|
        Workspace.set statusStore location
          { record with
            follow := some { view := order.read.view.index, place := order.place }
            generation := record.generation + 1 }
    startRead order.read

/-- The write job: runs its order's requests through git in order, stopping
at the first refusal (`StatusAction.writeAll`), and finishes with what that
comes to (`applied`): how many were done, and the refusal, if one stopped
the run. A staged discard whose discard is refused after its unstage was
done leaves the change unstaged, and nothing is lost. It fails only for
arguments that are not a write order. -/
def applyWork (arguments : List Argument) : Work := fun _ => do
  let some order :=
    ApplyOrder.ofArguments? arguments | throw s!"{applyJob}: its arguments are not a write order"
  return applied order
      (←
        Program.runM (Git.handler order.read.git order.read.root)
            (StatusAction.writeAll order.requests))

/-- The git program config's workspace settings name. -/
def gitProgram : EditorM String := do
  return (← RegistryRequest.ask .workspaceSettings).1.git

/-- The read `call` asks of its buffer's workspace, shown, or why there is
none, unsaid: the buffer has no workspace, or its location cannot run
commands. The gate of `readOrder`, for a caller that says nothing, such as
the repository read a transient's opening starts
(`VersionControl/RepositoryRead.lean`). -/
def readOrder? (call : Call) : EditorM (Except String ReadOrder) := do
  match (← editorState).workspaceOf? call.target.window.buffer with
  | none =>
    return .error s!"{call.target.buffer.name} has no workspace"
  | some (workspace, _) =>
    match workspace.location with
    | .local root =>
      if workspace.location.can.runCommands then
        return .ok
            { root, git := ← gitProgram, label := workspace.label, view := call.target.window.id
              shows := true }
      else
        return .error s!"{workspace.label} cannot run commands"
    | _ =>
      return .error s!"{workspace.label} cannot run commands"

/-- The read the command `name` asks of the focused buffer's workspace, shown:
`none`, said, when the buffer has no workspace or its location cannot run
commands ("The commands", in the module docs). `vc-status`'s gate, which
`vc-worktrees` shares. -/
def readOrder (name : String) (call : Call) : EditorM (Option ReadOrder) := do
  match ← readOrder? call with
  | .ok order =>
    return some order
  | .error problem =>
    message s!"{name}: {problem}"
    return none

/-- `vc-status` ("The commands", in the module docs). Its arguments are
ignored. -/
def statusCommand (call : Call) : EditorM Unit := do
  if let some order← readOrder statusName call then
    startRead order

/-- The read of the status buffer `call` was made in, as the command `name`
asks it, with the files it shows; said and `none` when the buffer is not its
workspace's kept status buffer. -/
def statusOf (call : Call) (name : String) : EditorM (Option (ReadOrder × StatusRecord)) := do
  let state ← editorState
  let buffer := call.target.window.buffer
  let notStatus := s!"{name}: {call.target.buffer.name} is not a status buffer"
  let some (workspace, _) := state.workspaceOf? buffer |
    message notStatus;
    return none
  let .local root := workspace.location |
    message notStatus;
    return none
  let record := state.workspaces.get statusStore workspace.location
  if kept state record != some buffer then
    message notStatus
    return none
  let order : ReadOrder :=
    { root, git := ← gitProgram, label := workspace.label, view := call.target.window.id
      shows := false }
  return some (order, record)

/-- The tree's node of the row of `call`'s cursor in the status buffer of
`order` drawn from `record` ("The commands", in the module docs). -/
def cursorNode (call : Call) (order : ReadOrder) (record : StatusRecord) :
    EditorM (Option StatusTree.Node) := do
  return (StatusTree.render (record.input order.label)).nodes[← cursorRowOf call]?

/-- The file of the node of `call`'s cursor, if it has one. -/
def cursorFile (call : Call) (order : ReadOrder) (record : StatusRecord) :
    EditorM (Option FileStatus) := do
  return ((← cursorNode call order record).bind (·.file?)).map (·.2)

/-- `vc-status-refresh` ("The commands", in the module docs). -/
def refreshCommand (call : Call) : EditorM Unit := do
  let some (order, _) ← statusOf call refreshName | return
  startRead order

/-- `vc-status-visit` ("The commands", in the module docs): on a commit row
it opens that commit's change, and on a stash row the stash's commit's,
through `openCommit`, which compiled code
hands it (`VersionControl/Compiled.lean`: the review's `startCommitReview`,
which this module cannot import). -/
def visitCommand (openCommit : ReadOrder → String → EditorM Unit) (call : Call) : EditorM Unit := do
  let some (order, record) ← statusOf call visitName | return
  match ← cursorNode call order record with
  | some (.commit _ _ entry) =>
    openCommit order entry.id
    return
  | some (.stash _ stash) =>
    openCommit order stash.id
    return
  | _ =>
    pure ()
  let some file ← cursorFile call order record | message noFile
  if StatusView.deleted record.files file then
    message s!"{visitName}: {file.path} is deleted"
  else
    match ← FilesApi.files? with
    | some files =>
      files.visit call.target.window.id (order.root / file.path) { row := 0, column := 0 } true true
    | none =>
      message (FilesApi.noImplementation visitName)

/-- Starts the write `order`; a start that is refused is said. -/
def startWrite (order : ApplyOrder) : EditorM Unit := do
  if let .error refusal← startJob applyJob order.arguments then
    message s!"{statusName}: {refusal.describe}"

/-- The rows `call` asks on ("The commands", in the module docs): its primary
range's anchor and head rows, a selection while the input scheme says it is
selecting or when the two rows differ, and otherwise the cursor's row. -/
def selectionRowsOf (call : Call) : EditorM StatusAction.Rows := do
  let selection ← call.target.selection
  let text := call.target.buffer.text
  let range := selection.ranges[selection.primary]?
  let anchor := (← text.pointOf ((range.map (·.anchor)).getD 0)).row
  let head := (← text.pointOf ((range.map (·.head)).getD 0)).row
  return if call.report.selecting || anchor != head then .selection anchor head else .cursor head

/-- The command that asks `action` of the cursor's node or the selection
("The commands", in the module docs): what it plans is started, or, for a
discard, asked first through the prompt, whose continuation carries it; a
refusal is said. -/
def onCursor (action : StatusAction.Action) (call : Call) : EditorM Unit := do
  let some (order, record) ← statusOf call action.name | return
  match StatusAction.plan (record.input order.label) action (← selectionRowsOf call) with
  | .error sentence =>
    message sentence
  | .ok planned =>
    let write : ApplyOrder :=
      { read := order, requests := planned.requests, place := planned.place }
    match planned.confirm with
    | none =>
      startWrite write
    | some question =>
      if let .error refusal←
          prompt question { command := discardConfirmName, arguments := write.arguments } then
        message s!"{discardName}: {refusal.describe}"

/-- `vc-status-toggle` ("The commands", in the module docs). -/
def toggleCommand (call : Call) : EditorM Unit := do
  let some (order, record) ← statusOf call toggleName | return
  let toggled := StatusTree.toggle (record.input order.label) (← cursorRowOf call)
  if let some refusal := toggled.refusal then
    message refusal
    return
  let record :=
    { record with
      folds := toggled.folds, follow := none }
  discard <| Workspace.set statusStore (.local order.root) record
  redraw call.target.window.buffer order.label record
  if let some row := toggled.cursor then
    Jumps.placeCursor call.target.window.id (← call.target.buffer.text.offsetOf ⟨row, 0⟩)
  if let some (kind, file) := toggled.fetch then
    startFetch order record.generation kind file

/-- The motion `name` that moves the cursor to the row `target` names among
the tree's nodes, or leaves it where it is ("The commands", in the module
docs). -/
def moveCommand (name : String) (target : Array StatusTree.Node → Nat → Option Nat) (call : Call) :
    EditorM Unit := do
  let some (order, record) ← statusOf call name | return
  if record.follow.isSome then
    discard <| Workspace.set statusStore (.local order.root) { record with follow := none }
  let nodes := (StatusTree.render (record.input order.label)).nodes
  if let some row := target nodes (← cursorRowOf call) then
    Jumps.placeCursor call.target.window.id (← call.target.buffer.text.offsetOf ⟨row, 0⟩)

/-- `vc-status-next` ("The commands", in the module docs). -/
def nextCommand (call : Call) : EditorM Unit :=
  moveCommand nextName StatusTree.nextStop call

/-- `vc-status-previous` ("The commands", in the module docs). -/
def previousCommand (call : Call) : EditorM Unit :=
  moveCommand previousName StatusTree.previousStop call

/-- `vc-status-parent` ("The commands", in the module docs). -/
def parentCommand (call : Call) : EditorM Unit :=
  moveCommand parentName StatusTree.parentRow call

/-- `vc-status-stage` ("The commands", in the module docs). -/
def stageCommand (call : Call) : EditorM Unit :=
  onCursor .stage call

/-- `vc-status-unstage` ("The commands", in the module docs). -/
def unstageCommand (call : Call) : EditorM Unit :=
  onCursor .unstage call

/-- `vc-status-discard` ("The commands", in the module docs). -/
def discardCommand (call : Call) : EditorM Unit :=
  onCursor .discard call

/-- `vc-status-discard-confirm`, the discard question's continuation: its
answer, then the write order the question was asked with. A yes starts the
write; anything else discards nothing, and says so. -/
def discardConfirmCommand (call : Call) : EditorM Unit := do
  let .str answer :: rest := call.arguments | return
  let some order := ApplyOrder.ofArguments? rest | return
  if StatusAction.confirms answer then
    startWrite order
  else
    message s!"{discardName}: nothing discarded"

/-- The keys `vc-status` tunes for the Vim scheme, evil-collection-magit's
("The mode", in the module docs): each key string and the command it
runs. -/
def vimKeys : List (String × String) :=
  [("s", stageName), ("u", unstageName), ("x", discardName), ("c", commitTransientName),
    ("f", fetchTransientName), ("F", pullTransientName), ("P", pushTransientName),
    ("b", branchTransientName), ("Z", stashTransientName), ("%", worktreesName),
    ("?", dispatchName), ("C-j", nextName), ("C-k", previousName), ("g h", parentName)]

/-- The `vc-status` mode ("The mode", in the module docs). -/
def mode : Mode :=
  { name := modeName
    roles := [(Role.refresh, refreshName), (Role.activate, visitName), (Role.toggle, toggleName)]
    locals :=
      [("s", stageName), ("u", unstageName), ("x", discardName), ("c", commitTransientName),
        ("f", fetchTransientName), ("F", pullTransientName), ("P", pushTransientName),
        ("b", branchTransientName), ("z", stashTransientName), ("w", worktreesName),
        ("n", nextName), ("p", previousName), ("^", parentName), ("?", dispatchName)]
    tuned := [{ scheme := EvilApi.schemeName, keys := vimKeys }] }

end Editor.VersionControl
