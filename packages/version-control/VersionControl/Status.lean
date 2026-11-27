import Editor.Api
import Editor.Command.Call
import Editor.Jumps
import Editor.Mode
import FilesApi
import VersionControl.Git
import VersionControl.StatusTree
import VersionControl.Views

/-!
# The status buffer: `vc-status`

magit's status buffer, one per workspace: a read-only buffer of generated
text, a head line and then a section for each kind of change, whose files
expand to their hunks, with commands to expand and collapse the node on the
cursor's row, move between nodes, and visit, stage and unstage its file.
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
forwards to: a head line, then the sections Untracked files, Unstaged
changes, Staged changes and Unmerged, their files, an open file's hunks and
an open hunk's lines. What else is decided of a file is pure, and tested on
values the model gives (`StatusView`):

- **The explicit forms** (`StatusView.stageRequest`,
  `StatusView.unstageRequest`) stage a file that is untracked, conflicted
  or has an unstaged change, and unstage one with a staged change, a staged
  rename by both its paths, so it goes back to an unstaged deletion and an
  untracked file; each refuses, with a sentence, a file with nothing to
  stage or nothing staged.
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
was open; the hunks read of each file shown (`StatusTree.Diffs`); and the
generation of the read they belong to, which a diff of an older read is
dropped by. The buffer's text is always the tree's render of the record
(`StatusRecord.input`, `redraw`): every write of the record redraws it,
each view keeping its cursor's row, and sets its spans. The store's version
is 3 since each hunk is kept as read twice (`StatusTree.ReadHunk`); it is not kept across a
restart.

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
  of it keeping its cursor's row, clamped to the text; or makes the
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
  heading, `vc-status-visit`, `vc-status-stage` and `vc-status-unstage`
  say `vc-status: no file on this line`.
- **`vc-status-visit`** (`visitName`, the mode's `activate`): opens the
  cursor's node's file at `<root>/<path>` in the window, at its first row
  (the files implementation's `visit`, `FilesApi.files?`; with none it says
  `vc-status-visit: no files implementation`). A deleted file
  (`StatusView.deleted`) says `vc-status-visit: <path> is deleted` and
  opens nothing.
- **`vc-status-stage`** and **`vc-status-unstage`** (`stageName`,
  `unstageName`, the mode's leader suffixes `s` and `u`): start the
  unkeyed job `vc-status-apply` with the root, the git program, the label,
  the view and the request of the cursor's node's whole file, or say the
  refusal sentence when there is nothing to do. The job runs it; what it
  comes to (`applied`) says `vc-status: <Error.describe>` of a failure,
  and otherwise starts the keyed read without showing it, so the buffer
  shows the new state.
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
suffixes `s`, `u`, `c`, `w`, `n`, `p` and `^`: `c` is `vc-commit`, which
opens the message buffer (`VersionControl/Commit.lean`), `w` is
`vc-worktrees`, which opens the worktree list
(`VersionControl/Worktrees.lean`), and `n`, `p` and `^` are the motions. It
needs no key of its own: each scheme's role table puts its keys on the
roles.

Pinned by `VersionControlTest.statusViewChecks` on the model's values,
`statusBufferChecks` and `statusSectionChecks` on the loop's driver over
the editor's models, the job model, the model of files and the model of a
repository; what git does of each request is the version-control
contract's over real git
(`VersionControlTest.Linked.versionControlContractChecks`).
-/

namespace Editor.VersionControl

/-- The name the command that opens the status buffer is registered under,
and the opener it is shown for. -/
def statusName : String :=
  "vc-status"

/-- The name the command that reads the status again is registered
under. -/
def refreshName : String :=
  "vc-status-refresh"

/-- The name the command that visits the cursor's file is registered
under. -/
def visitName : String :=
  "vc-status-visit"

/-- The name the command that stages the cursor's file is registered
under. -/
def stageName : String :=
  "vc-status-stage"

/-- The name the command that unstages the cursor's file is registered
under. -/
def unstageName : String :=
  "vc-status-unstage"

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
buffers are shown for: the status buffer's leader suffix `c`. -/
def commitName : String :=
  "vc-commit"

/-- The name the command that opens the worktree list
(`VersionControl/Worktrees.lean`) is registered under, and the opener
its buffer is shown for: the status buffer's leader suffix `w`. -/
def worktreesName : String :=
  "vc-worktrees"

/-- The name the job that reads a status is registered under. -/
def readJob : String :=
  "vc-status-read"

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

/-- Whether `state` has something to stage: it is untracked, conflicted, or
changed in the working tree. -/
def stageable : FileState → Bool
  | .changed _ (some _) | .renamed _ (some _) | .untracked | .conflicted _ => true
  | _ => false

/-- The paths that unstage `file`, when it has something staged: a rename's
both. -/
def staged? (file : FileStatus) : Option (Array String) :=
  match file.state with
  | .changed (some _) _ => some #[file.path]
  | .renamed origin _ => some #[file.path, origin]
  | _ => none

/-- What staging `file` asks, or why it asks nothing. -/
def stageRequest (file : FileStatus) : Except String Request :=
  if stageable file.state then .ok (.stage #[file.path])
  else .error s!"{stageName}: {file.path} has nothing to stage"

/-- What unstaging `file` asks, or why it asks nothing. -/
def unstageRequest (file : FileStatus) : Except String Request :=
  match staged? file with
  | some paths => .ok (.unstage paths)
  | none => .error s!"{unstageName}: {file.path} has nothing staged"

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
  /-- The generation of the last read, which a diff started for an older one
  is dropped by. -/
  generation : Nat := 0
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
      ("generation", .nat record.generation)]

/-- The record a tree is (`StatusRecord.encode`), if it is one. -/
def StatusRecord.decode? : Value → Option StatusRecord
  |
  .record
      [("buffer", buffer), ("head", head), ("files", .list files), ("folds", .list folds),
        ("diffs", .list diffs), ("generation", .nat generation)] =>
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
    return {
        buffer, head := ← Head.decode? head, files := ← files.toArray.mapM FileStatus.decode?
        folds, diffs, generation }
  | _ => none

/-- What the tree draws of `record` for the workspace labelled `label`. -/
def StatusRecord.input (record : StatusRecord) (label : String) : StatusTree.Input :=
  { label, head := record.head, files := record.files, diffs := record.diffs,
    folds := record.folds }

/-- A workspace's record of its status buffer. -/
def statusStore : Store StatusRecord :=
  { name := "vc-status", version := 3, initial := {}, encode := StatusRecord.encode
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

/-- What a write is started with: the read it is followed by, and the
request, a stage or an unstage. -/
structure ApplyOrder where
  /-- The read that follows it, whose `shows` is off. -/
  read : ReadOrder
  /-- The request. -/
  request : Request
  deriving DecidableEq, Repr

/-- The order as the arguments a job is started with: the read's, less its
`shows`, then the request's kind and its paths. -/
def ApplyOrder.arguments (order : ApplyOrder) : List Argument :=
  let (kind, paths) :=
    match order.request with
    | .stage paths => ("stage", paths)
    | .unstage paths => ("unstage", paths)
    | _ => ("status", #[])
  (order.read.arguments.take 4) ++ .str kind :: paths.toList.map .str

/-- The order `arguments` are, if they are one (`ApplyOrder.arguments`). -/
def ApplyOrder.ofArguments? : List Argument → Option ApplyOrder
  | .str root :: .str git :: .str label :: .nat view :: .str kind :: rest => do
    let paths ←
      rest.toArray.mapM fun
          | .str path => some path
          | _ => none
    let request ←
      match kind with
      | "stage" =>
        some (Request.stage paths)
      | "unstage" =>
        some (.unstage paths)
      | _ =>
        none
    return { read := { root, git, label, view := ⟨view⟩, shows := false }, request }
  | _ => none

/-- A write as a program over the port: a stage or an unstage, and for any
other request a status read, whose status is dropped. -/
def write : Request → VersionControlM (Except Error Unit)
  | .stage paths => stage paths
  | .unstage paths => unstage paths
  | _ => do
    return (← status).map fun _ => ()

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

/-- The row of the cursor of `view` showing `text`, if it has one. -/
def cursorRow (view : ViewId) (text : TextId) : EditorM (Option Nat) := do
  match ← view.selection with
  | .ok selection =>
    return some (← selectionRow text selection)
  | .error _ =>
    return none

/-- Replaces the text of the status buffer `id` with `content`, inside
`writing`, each view of it keeping its cursor's row, clamped to the
text. -/
def replace (id : BufferId) (content : String) : EditorM Unit := do
  let .ok text ← id.text | return
  let state ← editorState
  let mut rows := #[]
  for window in state.windows.filter (·.buffer == id) do
    if let some row← cursorRow window.id text then
      rows := rows.push (window.id, row)
  id.writing do
      text.replaceRange 0 (← text.byteLength) content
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

/-- Writes `record` as the record of the workspace at `location`, labelled
`label`, and redraws its kept status buffer, if it has one. -/
def keep (label : String) (location : Location) (record : StatusRecord) : EditorM Unit := do
  discard <| Workspace.set statusStore location record
  if let some id := kept (← editorState) record then
    redraw id label record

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

/-- The command a finished read hands the loop ("What the read comes to", in
the module docs). -/
def shown (order : ReadOrder) (reply : Except Error Status) : EditorM Unit := do
  match reply with
  | .error error =>
    message (failed error)
  | .ok status =>
    let location := Location.local order.root
    let state ← editorState
    let old := state.workspaces.get statusStore location
    let record : StatusRecord :=
      { old with
        head := status.head, files := status.files, folds := old.folds.prune status.files
        diffs := #[], generation := old.generation + 1 }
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
    discard <| Workspace.set statusStore location { record with buffer := some id.index }
    for (kind, files) in StatusTree.sectionsOf status.files do
      if kind.expandable then
        for file in files do
          if record.folds.isOpen (.file kind file.path) then
            startFetch order record.generation kind file
    if order.shows then
      displayFor id order.view statusName

/-- The read job: asks its order's repository for its status through git,
and finishes with what it comes to (`shown`). It fails only for arguments
that are not a read order. -/
def readWork (arguments : List Argument) : Work := fun _ => do
  let some order :=
    ReadOrder.ofArguments? arguments | throw s!"{readJob}: its arguments are not a read order"
  return shown order (← Program.runM (Git.handler order.git order.root) status)

/-- The command a finished write hands the loop: a failure is said, and
otherwise the status is read again into the buffer, without showing it. -/
def applied (order : ApplyOrder) (reply : Except Error Unit) : EditorM Unit := do
  match reply with
  | .error error =>
    message (failed error)
  | .ok () =>
    startRead order.read

/-- The write job: runs its order's request through git, and finishes with
what it comes to (`applied`). It fails only for arguments that are not a
write order. -/
def applyWork (arguments : List Argument) : Work := fun _ => do
  let some order :=
    ApplyOrder.ofArguments? arguments | throw s!"{applyJob}: its arguments are not a write order"
  return applied order
      (← Program.runM (Git.handler order.read.git order.read.root) (write order.request))

/-- The git program config's workspace settings name. -/
def gitProgram : EditorM String := do
  return (← RegistryRequest.ask .workspaceSettings).1.git

/-- The read the command `name` asks of the focused buffer's workspace, shown:
`none`, said, when the buffer has no workspace or its location cannot run
commands ("The commands", in the module docs). `vc-status`'s gate, which
`vc-worktrees` shares. -/
def readOrder (name : String) (call : Call) : EditorM (Option ReadOrder) := do
  match (← editorState).workspaceOf? call.target.window.buffer with
  | none =>
    message s!"{name}: {call.target.buffer.name} has no workspace"
    return none
  | some (workspace, _) =>
    match workspace.location with
    | .local root =>
      if workspace.location.can.runCommands then
        return some
            { root, git := ← gitProgram, label := workspace.label, view := call.target.window.id
              shows := true }
      else
        message s!"{name}: {workspace.label} cannot run commands"
        return none
    | _ =>
      message s!"{name}: {workspace.label} cannot run commands"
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

/-- What a command says on a row with no file. -/
def noFile : String :=
  s!"{statusName}: no file on this line"

/-- `vc-status-refresh` ("The commands", in the module docs). -/
def refreshCommand (call : Call) : EditorM Unit := do
  let some (order, _) ← statusOf call refreshName | return
  startRead order

/-- `vc-status-visit` ("The commands", in the module docs). -/
def visitCommand (call : Call) : EditorM Unit := do
  let some (order, record) ← statusOf call visitName | return
  let some file ← cursorFile call order record | message noFile
  if StatusView.deleted record.files file then
    message s!"{visitName}: {file.path} is deleted"
  else
    match ← FilesApi.files? with
    | some files =>
      files.visit call.target.window.id (order.root / file.path) { row := 0, column := 0 } true true
    | none =>
      message (FilesApi.noImplementation visitName)

/-- Starts the write `request` for the status buffer of `order`. -/
def startWrite (order : ReadOrder) (request : Request) : EditorM Unit := do
  if let .error refusal← startJob applyJob (ApplyOrder.arguments { read := order, request }) then
    message s!"{statusName}: {refusal.describe}"

/-- The command `name` that applies `choose` to the cursor's file: its
request is started, and a refusal said. -/
def onCursorFile (name : String) (choose : FileStatus → Except String Request) (call : Call) :
    EditorM Unit := do
  let some (order, record) ← statusOf call name | return
  let some file ← cursorFile call order record | message noFile
  match choose file with
  | .ok request =>
    startWrite order request
  | .error sentence =>
    message sentence

/-- `vc-status-toggle` ("The commands", in the module docs). -/
def toggleCommand (call : Call) : EditorM Unit := do
  let some (order, record) ← statusOf call toggleName | return
  let toggled := StatusTree.toggle (record.input order.label) (← cursorRowOf call)
  if let some refusal := toggled.refusal then
    message refusal
    return
  let record := { record with folds := toggled.folds }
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
  onCursorFile stageName StatusView.stageRequest call

/-- `vc-status-unstage` ("The commands", in the module docs). -/
def unstageCommand (call : Call) : EditorM Unit :=
  onCursorFile unstageName StatusView.unstageRequest call

/-- The `vc-status` mode ("The mode", in the module docs). -/
def mode : Mode :=
  { name := modeName
    roles := [(Role.refresh, refreshName), (Role.activate, visitName), (Role.toggle, toggleName)]
    locals :=
      [("s", stageName), ("u", unstageName), ("c", commitName), ("w", worktreesName),
        ("n", nextName), ("p", previousName), ("^", parentName)] }

end Editor.VersionControl
