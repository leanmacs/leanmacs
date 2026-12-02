import Editor.Scene
import VcApi
import VersionControl.Hunk

/-!
# The status buffer's tree

The pure model of the status buffer (`VersionControl/Status.lean`), magit's
sectioned status: what its text is, which node each row is, which nodes are
open, what `toggle` does, where the motions land and which faces apply. It
does no I/O; the commands forward to it.

## The tree

- **The head** is row 0, `<label>: on <branch>` or `<label>: detached`
  (`headRow`). With an upstream (`Input.upstream`) a second head row
  follows (`upstreamRow`): `Upstream: <name>, ahead <a>, behind <b>`, or
  `Upstream: <name>, not found` when its commit is not there. A status with
  no files has one more row, `no changes`, whose node is the head too. A
  separate push remote, magit's push target, has no row.
- **The sections** follow, in this order (`SectionKind.all`): `Untracked
  files`, `Unstaged changes`, `Staged changes` and `Unmerged`, each a
  heading row `<heading> (<count>)`. An empty section is not drawn.
- **Membership** (`sectionsOf`), keeping the status's order in each
  section: an untracked file is in Untracked, a conflict in Unmerged; a
  change is in Staged when it has a staged change and in Unstaged when it
  has an unstaged one, so a file can be in both, as in magit; a rename is
  in Staged, and in Unstaged too when it has an unstaged change.
- **A file** is a row under its section's heading: `  <path>` untracked,
  `  <change>: <path>` unstaged (the unstaged change) and staged,
  `  renamed: <path> (from <origin>)` for a staged rename, and
  `  <conflict>: <path>` unmerged.
- **A hunk** of an open file whose diff has been read is a header row,
  `@@ -<os>,<oc> +<ns>,<nc> @@` (`hunkHeaders`): the counts are context
  plus removed lines on the old side and context plus added lines on the
  new; a side's start is its first context line's row plus one, or the
  row itself when its count is 0. The index side's row is the hunk's own;
  the other side's is that row moved by the net lines of the earlier
  hunks wholly before the hunk's context (`hunkStarts`), as git numbers
  that hunk's own lines (git merges hunks whose contexts overlap; the
  status buffer keeps one per change). An open file whose diff is not
  read yet shows no hunk rows.
- **A line** of an open hunk is a row: ` `, `-`, `+` or ` ` then the
  context before, a removed line, an added line or the context after,
  without its line feed.
- **The Stashes section** (`Input.stashes`) follows the file sections: a
  heading row `Stashes (<n>)`, then a row `  stash@{<i>} <message>` for each
  stash, newest first (`stashRows`), as magit draws them before its commit
  sections. With no stash nothing is drawn. Neither row has a key, so
  neither folds or has a place.
- **The commit sections** (`CommitSection`) follow the Stashes section, in
  this order: with an upstream, **Unpulled** (`Input.unpulled`, the
  upstream's commits `HEAD` lacks), a heading row `Unpulled from <name>
  (<n>)`, and **Unpushed** (`Input.unpushed`, `HEAD`'s commits the
  upstream lacks), `Unpushed to <name> (<n>)`, `n` the rows drawn; then
  **Recent commits** (`Input.recent`), a heading row `Recent commits`. Each
  heading is followed by a row `  <id8> <subject>` for each commit
  (`shortId`), newest first, and a section with no commit is not drawn, so
  without an upstream neither Unpulled nor Unpushed is. The tree draws
  what it is given; the read asks for `upstreamLimit`, 100, of each range
  and `recentLimit`, 10, of the log. No commit section's row has a key, so
  none folds or has a place, and an unborn branch's input, which holds no
  recent commit, draws no Recent heading.

Each row ends with a line feed, and the row `r`'s node is `nodes[r]`
(`render`).

## Identity and folds

- **A node's key** (`NodeKey`) is its section kind, its path and, for a
  hunk, its anchor (`hunkAnchors`): the row of the hunk's change, not of
  its first context line, on the side that staging another hunk does not
  move, the working file's for Unstaged and Untracked and `HEAD`'s for
  Staged. A file's hunks are apart by at least one common line, so their
  anchors differ, even for hunks near the top of the file whose context
  is cut short; and a refresh after a neighbour is staged keeps a hunk's
  identity. The head and line rows have no key. Each hunk is read as a
  `ReadHunk`: the hunk shown, and the same change located to discard
  (`onWorktree`), whose context, in Unstaged, is the working file's; its
  key is the shown hunk's.
- **The folds** (`Folds`) are overrides of the defaults: a section is
  open, a file closed and a hunk open. An override equal to the default
  is not kept. `Folds.prune` keeps the keys of the sections and files
  still in a new status and the hunks of files still there;
  `Folds.pruneHunks` drops a file's hunk keys whose anchor is not among
  the hunks just read.

## Where the cursor goes after an action

A stage, unstage or discard reads the status again, and the cursor follows
the node it acted on (`Place`, `placeOf`, `resolve`). A node's place is its
key and its ancestors', from its section down, each with its index among
its parent's drawn children; a line stands for its hunk, since lines have no
identity, and the head has no place. In the tree drawn after, the cursor
goes to the node's row while it is drawn; otherwise, working up from the
node, to the first level whose parent is drawn (the head for a section):
the parent's drawn child at the node's index, the sibling that took its
place, else its last drawn child, the sibling before it, else the parent
itself. So a gone hunk goes to the hunk now at its index, a gone only hunk
to its file, also while the file's diff is not read yet, and a gone section
to the section now at its index; the head row only when no file section is
left: the head's children are the file sections, never the Stashes heading
or a commit section's heading.

## Toggle

On a section's heading it flips the section; on a file's row it flips
the file, and asks for the file's diff when it opens a file whose diff is
not read (`Toggled.fetch`); on a hunk's header it flips the hunk; on a
line it closes the line's hunk and puts the cursor on its header. An
unmerged file does not open: the folds stay as they were and it says
`vc-status-toggle: <path> is unmerged; resolve its conflicts in the
file`. On a head row, a commit section's heading, a commit row, the Stashes
heading and a stash row nothing changes.

## Motions

The stops are the section, file and hunk rows, the Stashes heading and
its stash rows, the commit sections' headings and their commit rows
(`Node.isStop`). Next goes to the first stop below
(`nextStop`), previous to the nearest above (`previousStop`), and parent
from a line to its hunk, from a hunk to its file, from a file to its
section's heading, from a stash to the Stashes heading and from a commit to
its section's heading (`parentRow`); a section, the Stashes heading, a
commit section's heading and the head have none.
`none` is to stay put.

## Faces

A row is made of pieces (`pieced`), each with a face or none, and carries a
span over the bytes of each piece with a face, never its line feed; `render`
moves a row's spans by the row's first byte. No span covers another, and
the spans come in the order of the text.

- **A whole row**: a heading, the Stashes heading and the commit sections'
  among them, takes `vc-status.section` (`sectionFace`), the upstream's
  name in `Unpulled from <name>` included; a hunk header `diff.hunk-header`
  (`hunkHeaderFace`); a removed line `diff.removed` and an added line
  `diff.added` (`removedFace`, `addedFace`, `VersionControl/Hunk.lean`).
- **The head rows**: the branch on the head row takes `vc-status.branch`
  (`branchFace`); the upstream's name on its row `vc-status.remote`
  (`remoteFace`) when it is a remote's branch, and `vc-status.branch` when
  it is local. The rest of both, a detached head and `no changes` take
  none.
- **A file row**: its change kind (`modified`, `renamed`, `both modified`
  and the rest) takes `vc-status.change` (`changeFace`), and its path and a
  rename's origin `vc-status.file` (`fileFace`); the indent, the `: ` and
  `(from`, none.
- **A commit or a stash row**: the short id, or `stash@{n}`, takes
  `vc-status.hash` (`hashFace`), as `vc-log`'s and `vc-blame`'s short ids
  do; the subject or the message, none.

Pinned by `VersionControlTest.statusTreeChecks`.
-/

namespace Editor.VersionControl

/-- The first 8 characters of the commit id `id`, as the status buffer's
commit sections and a review name it. -/
def shortId (id : String) : String :=
  (id.take 8).toString

/-- The face of a commit's short id (`shortId`) and of a stash's
`stash@{n}`: drawn by the status buffer, `vc-log` and `vc-blame`. -/
def hashFace : FaceName :=
  ⟨"vc-status.hash"⟩

/-- The name the command that expands and collapses the node on the
cursor's row is registered under: the status buffer's `toggle`, whose
refusal this module words. -/
def toggleName : String :=
  "vc-status-toggle"

/-- A change, for a person. -/
def Change.describe : Change → String
  | .added => "added"
  | .modified => "modified"
  | .deleted => "deleted"

/-- A conflict, for a person. -/
def Conflict.describe : Conflict → String
  | .bothModified => "both modified"
  | .bothAdded => "both added"
  | .bothDeleted => "both deleted"
  | .addedByUs => "added by us"
  | .addedByThem => "added by them"
  | .deletedByUs => "deleted by us"
  | .deletedByThem => "deleted by them"

namespace StatusTree

/-- How many of `HEAD`'s commits the Recent commits section lists: 10, as
magit's. The tree draws what it is given; the read asks for this many. -/
def recentLimit : Nat :=
  10

/-- How many commits each of the Unpulled and Unpushed sections lists:
100. The tree draws what it is given; the read asks for this many. -/
def upstreamLimit : Nat :=
  100

/-- A section of commits of the status buffer ("The tree", in the module
docs). -/
inductive CommitSection where
  /-- The upstream's commits `HEAD` lacks. -/
  | unpulled
  /-- `HEAD`'s commits the upstream lacks. -/
  | unpushed
  /-- `HEAD`'s recent commits. -/
  | recent
  deriving DecidableEq, Repr

/-- A commit section's heading, the upstream's name `upstream` in it, before
any count. -/
def CommitSection.heading (upstream : String) : CommitSection → String
  | .unpulled => s!"Unpulled from {upstream}"
  | .unpushed => s!"Unpushed to {upstream}"
  | .recent => "Recent commits"

/-- A section of the status buffer ("The tree", in the module docs). -/
inductive SectionKind where
  /-- Files in the working tree and not in the index. -/
  | untracked
  /-- Files changed in the working tree against the index. -/
  | unstaged
  /-- Files changed in the index against `HEAD`. -/
  | staged
  /-- Files in conflict. -/
  | unmerged
  deriving DecidableEq, Repr

/-- Every section, in the order they are drawn. -/
def SectionKind.all : List SectionKind :=
  [.untracked, .unstaged, .staged, .unmerged]

/-- A section's heading, before its count. -/
def SectionKind.heading : SectionKind → String
  | .untracked => "Untracked files"
  | .unstaged => "Unstaged changes"
  | .staged => "Staged changes"
  | .unmerged => "Unmerged"

/-- Whether a section's files open to show hunks: all but Unmerged's. -/
def SectionKind.expandable : SectionKind → Bool
  | .unmerged => false
  | _ => true

/-- A section's stable name, which the record's codec and the job
arguments use. -/
def SectionKind.name : SectionKind → String
  | .untracked => "untracked"
  | .unstaged => "unstaged"
  | .staged => "staged"
  | .unmerged => "unmerged"

/-- The section named `name` (`SectionKind.name`), if one is. -/
def SectionKind.ofName? (name : String) : Option SectionKind :=
  SectionKind.all.find? (·.name == name)

/-- Whether a file in `state` is in the section `kind` ("The tree", in the
module docs). -/
def SectionKind.holds : SectionKind → FileState → Bool
  | .untracked, .untracked => true
  | .unstaged, .changed _ (some _) | .unstaged, .renamed _ (some _) => true
  | .staged, .changed (some _) _ | .staged, .renamed .. => true
  | .unmerged, .conflicted _ => true
  | _, _ => false

/-- The sections of `files` that are not empty, each with its files in the
status's order ("The tree", in the module docs). -/
def sectionsOf (files : Array FileStatus) : Array (SectionKind × Array FileStatus) :=
  (SectionKind.all.toArray.map fun kind => (kind, files.filter (kind.holds ·.state))).filter
    (!·.2.isEmpty)

/-- The net lines `hunk` adds on the side of section `kind` that staging
another hunk does not move, over those it has in the index: `HEAD` for
Staged, the working file otherwise. -/
def hunkDelta (kind : SectionKind) (hunk : LineHunk) : Int :=
  if kind == .staged then (hunk.removed.size : Int) - hunk.added.size
  else (hunk.added.size : Int) - hunk.removed.size

/-- The anchors of `hunks`, the hunks of one file's diff in the section
`kind`, in order ("Identity and folds", in the module docs): each hunk's
change's row in `HEAD` for Staged and in the working file otherwise.

A hunk's context comes from the index, so its change's row in the index
is exact (`before`'s size past the index side's line), while its row on
the other side is not when its context reaches back over an earlier
hunk's lines: `LineHunk.locate` floors that row at 0. So the row on the
side staging does not move is the index's, moved by the lines each
earlier hunk has on that side less those it has in the index
(`hunkDelta`). The header's starts are `hunkStarts`'. -/
def hunkAnchors (kind : SectionKind) (hunks : Array LineHunk) : Array Nat :=
  let indexRow (hunk : LineHunk) : Nat :=
    hunk.before.size + if kind == .staged then hunk.newLine else hunk.oldLine
  (hunks.foldl
      (fun (anchors, shift) hunk =>
        (anchors.push ((indexRow hunk : Int) + shift).toNat, shift + hunkDelta kind hunk))
      ((#[] : Array Nat), (0 : Int))).1

/-- The rows from 0 of the first context line of each of `hunks`, the
hunks of one file's diff in the section `kind`, as `(old, new)` ("The
tree", in the module docs).

The index side's row is the hunk's own, which is exact. The other side's
is that row moved by `hunkDelta` of each earlier hunk whose change ends at
or before it in the index: the hunks git would apply under this hunk's
lines. An earlier hunk whose change runs into this hunk's context is shown
there unapplied, so it moves nothing; `LineHunk.locate`'s row, floored at
0, would. The sum is a real row of a real text, so never negative. -/
def hunkStarts (kind : SectionKind) (hunks : Array LineHunk) : Array (Nat × Nat) :=
  let staged := kind == .staged
  let indexRow (hunk : LineHunk) : Nat := if staged then hunk.newLine else hunk.oldLine
  let indexEnd (hunk : LineHunk) : Nat :=
    indexRow hunk + hunk.before.size + if staged then hunk.added.size else hunk.removed.size
  hunks.mapIdx fun index hunk =>
    let row := indexRow hunk
    let shift :=
      (hunks.extract 0 index).foldl
        (fun sum earlier => if indexEnd earlier <= row then sum + hunkDelta kind earlier else sum)
        (0 : Int)
    let other := ((row : Int) + shift).toNat
    if staged then (other, row) else (row, other)

/-- The identity of a node that opens and closes ("Identity and folds", in
the module docs). -/
inductive NodeKey where
  /-- A section. -/
  | section (kind : SectionKind)
  /-- A file of a section, by its path. -/
  | file (kind : SectionKind) (path : String)
  /-- A hunk of a file of a section, by its anchor (`hunkAnchors`). -/
  | hunk (kind : SectionKind) (path : String) (anchor : Nat)
  deriving DecidableEq, Repr

/-- Whether a node is open when no fold says otherwise: a section and a
hunk are, a file is not. -/
def NodeKey.default : NodeKey → Bool
  | .section _ => true
  | .file .. => false
  | .hunk .. => true

/-- What a row of the status buffer is ("The tree", in the module docs). -/
inductive Node where
  /-- The head line, or the line `no changes`. -/
  | head
  /-- A section's heading, with its count of files. -/
  | section (kind : SectionKind) (count : Nat)
  /-- A file of a section. -/
  | file (kind : SectionKind) (file : FileStatus)
  /-- The header of the hunk `index` of a file's diff, with its anchor
  (`hunkAnchors`). -/
  | hunk (kind : SectionKind) (file : FileStatus) (index : Nat) (anchor : Nat) (hunk : LineHunk)
  /-- The line `row` of the hunk `index` of a file's diff, counted from its
  first context line. -/
  | line (kind : SectionKind) (file : FileStatus) (index : Nat) (row : Nat)
  /-- A commit section's heading, with the count of its rows. -/
  | commits (part : CommitSection) (count : Nat)
  /-- The commit `index` of a commit section, newest first. -/
  | commit (part : CommitSection) (index : Nat) (entry : LogEntry)
  /-- The Stashes section's heading, with the count of its rows. -/
  | stashes (count : Nat)
  /-- The stash `stash@{index}`, newest first. -/
  | stash (index : Nat) (stash : Stash)
  deriving DecidableEq, Repr

/-- The key of a node that opens and closes; none for the head and a
line. -/
def Node.key? : Node → Option NodeKey
  | .head | .commits .. | .commit .. | .stashes _ | .stash .. => none
  | .section kind _ => some (.section kind)
  | .file kind shown => some (.file kind shown.path)
  | .hunk kind shown _ anchor _ => some (.hunk kind shown.path anchor)
  | .line .. => none

/-- Whether the motions stop on a node: a section, a file, a hunk, a commit
section's heading, a commit, the Stashes heading or a stash. -/
def Node.isStop : Node → Bool
  | .section .. | .file .. | .hunk .. | .commits .. | .commit .. | .stashes _ | .stash .. => true
  | _ => false

/-- How deep a node is in the tree: the head 0, a section, a commit
section's heading and the Stashes heading 1, a file, a commit and a stash
2, a hunk 3 and a line 4. -/
def Node.depth : Node → Nat
  | .head => 0
  | .section .. | .commits .. | .stashes _ => 1
  | .file .. | .commit .. | .stash .. => 2
  | .hunk .. => 3
  | .line .. => 4

/-- The file a node is of, with its section: a file's, a hunk's or a
line's. -/
def Node.file? : Node → Option (SectionKind × FileStatus)
  | .file kind shown | .hunk kind shown .. | .line kind shown .. => some (kind, shown)
  | _ => none

/-- The overrides of the default folds ("Identity and folds", in the module
docs). -/
abbrev Folds :=
  Array (NodeKey × Bool)

/-- Whether `key` is open under `folds`. -/
def Folds.isOpen (folds : Folds) (key : NodeKey) : Bool :=
  ((folds.find? (·.1 == key)).map (·.2)).getD key.default

/-- `folds` with `key` open when `isOpen`: an override kept only when it is
not the default. -/
def Folds.set (folds : Folds) (key : NodeKey) (isOpen : Bool) : Folds :=
  let rest := folds.filter (·.1 != key)
  if isOpen == key.default then rest else rest.push (key, isOpen)

/-- `folds` with `key` flipped. -/
def Folds.flip (folds : Folds) (key : NodeKey) : Folds :=
  folds.set key (!folds.isOpen key)

/-- `folds` with only the keys of nodes still in a status of `files`: its
sections and files, and the hunks of its files. -/
def Folds.prune (folds : Folds) (files : Array FileStatus) : Folds :=
  let sections := sectionsOf files
  let present (kind : SectionKind) (path : String) :=
    sections.any fun (shown, held) => shown == kind && held.any (·.path == path)
  folds.filter fun (key, _) =>
    match key with
    | .section kind => sections.any (·.1 == kind)
    | .file kind path | .hunk kind path _ => present kind path

/-- `folds` without the hunk keys of the file `path` of the section `kind`
whose anchor is not among `anchors`. -/
def Folds.pruneHunks (folds : Folds) (kind : SectionKind) (path : String) (anchors : Array Nat) :
    Folds :=
  folds.filter fun (key, _) =>
    match key with
    | .hunk shown held anchor => !(shown == kind && held == path) || anchors.contains anchor
    | _ => true

/-- A hunk as read for the status buffer ("Identity and folds", in the module
docs): the hunk shown, staged and unstaged, and the same change located to
discard, whose context is the working file's. -/
structure ReadHunk where
  /-- The hunk shown: of the file against the index, its context the
  index's, in Unstaged and Untracked; of the index against `HEAD` in
  Staged. -/
  hunk : LineHunk
  /-- The same change located to discard (`HunkSide.discard`): in Unstaged,
  its context the working file's; elsewhere the hunk shown. -/
  onWorktree : LineHunk
  deriving DecidableEq, Repr

/-- The hunks read so far of each file shown, by its section and path. -/
abbrev Diffs :=
  Array ((SectionKind × String) × Array ReadHunk)

/-- The hunks read of the file `path` of the section `kind`, if they have
been. -/
def Diffs.find? (diffs : Diffs) (kind : SectionKind) (path : String) : Option (Array ReadHunk) :=
  (diffs.toList.find? (·.1 == (kind, path))).map (·.2)

/-- What the status buffer is drawn from. -/
structure Input where
  /-- The workspace's label. -/
  label : String
  /-- What is checked out. -/
  head : Head
  /-- The files that differ, in the status's order. -/
  files : Array FileStatus
  /-- The hunks read so far. -/
  diffs : Diffs := #[]
  /-- The overrides of the default folds. -/
  folds : Folds := #[]
  /-- `HEAD`'s recent commits, newest first, as read; none on an unborn
  branch or before the read. -/
  recent : Array LogEntry := #[]
  /-- The checked-out branch's upstream, with how `HEAD` stands against
  it; none when it has none. -/
  upstream : Option Upstream := none
  /-- The upstream's commits `HEAD` lacks, newest first, as read. -/
  unpulled : Array LogEntry := #[]
  /-- `HEAD`'s commits the upstream lacks, newest first, as read. -/
  unpushed : Array LogEntry := #[]
  /-- The stashes, newest first, as read. -/
  stashes : Array Stash := #[]
  deriving DecidableEq, Repr

/-- The status buffer drawn: its text, the node of each row, and the spans
of its faces. -/
structure Rendered where
  /-- The text, each row ended by a line feed. -/
  text : String
  /-- The node of each row, in row order. -/
  nodes : Array Node
  /-- The spans of the faces ("Faces", in the module docs). -/
  spans : Array Decoration
  deriving DecidableEq, Repr

/-- The face of a section's heading. -/
def sectionFace : FaceName :=
  ⟨"vc-status.section"⟩

/-- The face of a hunk's header. -/
def hunkHeaderFace : FaceName :=
  ⟨"diff.hunk-header"⟩

/-- The face of the branch on the head row, and of a local upstream's name. -/
def branchFace : FaceName :=
  ⟨"vc-status.branch"⟩

/-- The face of a remote upstream's name on the upstream's row. -/
def remoteFace : FaceName :=
  ⟨"vc-status.remote"⟩

/-- The face of a file row's change kind. -/
def changeFace : FaceName :=
  ⟨"vc-status.change"⟩

/-- The face of a file row's path, and of a rename's origin. -/
def fileFace : FaceName :=
  ⟨"vc-status.file"⟩

/-- A row made of `pieces` ("Faces", in the module docs): their texts
joined, and a span of each piece with a face over its bytes, counted from
the row's start. -/
def pieced (pieces : Array (String × Option FaceName)) : String × Array Decoration :=
  pieces.foldl
    (fun (text, spans) (piece, face) =>
      let start := text.utf8ByteSize
      (text ++ piece,
        match face with
        | some face =>
          if piece.isEmpty then spans
          else spans.push { start, stop := start + piece.utf8ByteSize, face }
        | none => spans))
    ("", #[])

/-- The head row of the workspace labelled `label` ("The tree", in the
module docs): what is checked out, the branch in `branchFace`. -/
def headRow (label : String) : Head → String × Array Decoration
  | .branch name => pieced #[(s!"{label}: on ", none), (name, some branchFace)]
  | .detached => pieced #[(s!"{label}: detached", none)]

/-- The upstream's head row ("The tree", in the module docs): its name, in
`remoteFace` when it is a remote's branch and `branchFace` when local, and
the ahead and behind counts, or that its commit is not found. -/
def upstreamRow (upstream : Upstream) : String × Array Decoration :=
  let face := if upstream.remote.isSome then remoteFace else branchFace
  let rest :=
    match upstream.divergence with
    | some counts => s!", ahead {counts.ahead}, behind {counts.behind}"
    | none => ", not found"
  pieced #[("Upstream: ", none), (upstream.name, some face), (rest, none)]

/-- A row of the commit or stash `name` and its text `rest`, the name in
`hashFace`. -/
def hashRow (name rest : String) : String × Array Decoration :=
  pieced #[("  ", none), (name, some hashFace), (s!" {rest}", none)]

/-- A whole row in `face`. -/
def wholeRow (text : String) (face : FaceName) : String × Array Decoration :=
  pieced #[(text, some face)]

/-- The rows of the commit section `part` of `entries`, the upstream's
name `upstream` in its heading: none when `entries` is empty, else its
heading, with its count but for Recent commits, and a row of each
commit. -/
def commitRows (upstream : String) (part : CommitSection) (entries : Array LogEntry) :
    Array (String × Node × Array Decoration) :=
  if entries.isEmpty then #[]
  else
    let title :=
      if part == .recent then part.heading upstream
      else s!"{part.heading upstream} ({entries.size})"
    let (text, spans) := wholeRow title sectionFace
    #[(text, .commits part entries.size, spans)] ++
      entries.zipIdx.map fun (entry, index) =>
        let (text, spans) := hashRow (shortId entry.id) entry.authored.subject
        (text, .commit part index entry, spans)

/-- The rows of the Stashes section of `stashes`: none when there is none,
else its heading with its count, then a row `stash@{i} <message>` of each
stash. -/
def stashRows (stashes : Array Stash) : Array (String × Node × Array Decoration) :=
  if stashes.isEmpty then #[]
  else
    let (text, spans) := wholeRow s!"Stashes ({stashes.size})" sectionFace
    #[(text, .stashes stashes.size, spans)] ++
      stashes.zipIdx.map fun (stash, index) =>
        let (text, spans) := hashRow s!"stash@\{{index}}" stash.message
        (text, .stash index stash, spans)

/-- The row of `file` in the section `kind` ("The tree" and "Faces", in the
module docs): its change kind in `changeFace`, its path and a rename's
origin in `fileFace`. -/
def fileRow (kind : SectionKind) (file : FileStatus) : String × Array Decoration :=
  let path := (file.path, some fileFace)
  let changed (word : String) := pieced #[("  ", none), (word, some changeFace), (": ", none), path]
  match kind, file.state with
  | .unstaged, .changed _ (some change) | .unstaged, .renamed _ (some change) =>
    changed change.describe
  | .staged, .changed (some change) _ => changed change.describe
  | .staged, .renamed origin _ =>
    pieced
      #[("  ", none), ("renamed", some changeFace), (": ", none), path, (" (from ", none),
        (origin, some fileFace), (")", none)]
  | .unmerged, .conflicted how => changed how.describe
  | _, _ => pieced #[("  ", none), path]

/-- The header row of `hunk` ("The tree", in the module docs). -/
def hunkHeader (hunk : LineHunk) : String :=
  let oldCount := hunk.before.size + hunk.removed.size + hunk.after.size
  let newCount := hunk.before.size + hunk.added.size + hunk.after.size
  let startOf (row count : Nat) : Nat := if count == 0 then row else row + 1
  s!"@@ -{startOf hunk.oldLine oldCount},{oldCount} +{startOf hunk.newLine newCount},{newCount} @@"

/-- The header rows of `hunks`, the hunks of one file's diff in the
section `kind`, each numbered from `hunkStarts` ("The tree", in the
module docs). -/
def hunkHeaders (kind : SectionKind) (hunks : Array LineHunk) : Array String :=
  (hunks.zip (hunkStarts kind hunks)).map fun (hunk, (oldLine, newLine)) =>
    hunkHeader
      { hunk with
        oldLine, newLine }

/-- The rows of the lines of `hunk`: each with its mark, without its line
feed, and the face it takes, if any. -/
def lineRows (hunk : LineHunk) : Array (String × Option FaceName) :=
  let row (mark : String) (face : Option FaceName) (text : String) :=
    (mark ++ (if text.endsWith "\n" then (text.dropEnd 1).toString else text), face)
  hunk.before.map (row " " none) ++ hunk.removed.map (row "-" (some removedFace)) ++
    hunk.added.map (row "+" (some addedFace)) ++
    hunk.after.map (row " " none)

/-- The rows `input` draws, each with its node and its spans, counted from
the row's start ("Faces", in the module docs). -/
def rows (input : Input) : Array (String × Node × Array Decoration) :=
  Id.run do
    let (headText, headSpans) := headRow input.label input.head
    let mut rows := #[(headText, Node.head, headSpans)]
    if let some upstream := input.upstream then
      let (text, spans) := upstreamRow upstream
      rows := rows.push (text, .head, spans)
    if input.files.isEmpty then
      rows := rows.push ("no changes", .head, #[])
    for (kind, files) in sectionsOf input.files do
      let (text, spans) := wholeRow s!"{kind.heading} ({files.size})" sectionFace
      rows := rows.push (text, .section kind files.size, spans)
      if input.folds.isOpen (.section kind) then
        for file in files do
          let (text, spans) := fileRow kind file
          rows := rows.push (text, .file kind file, spans)
          if input.folds.isOpen (.file kind file.path) then
            let hunks := ((input.diffs.find? kind file.path).getD #[]).map (·.hunk)
            let placed := (hunks.zip (hunkAnchors kind hunks)).zip (hunkHeaders kind hunks)
            for (((hunk, anchor), header), index) in placed.zipIdx do
              let (text, spans) := wholeRow header hunkHeaderFace
              rows := rows.push (text, .hunk kind file index anchor hunk, spans)
              if input.folds.isOpen (.hunk kind file.path anchor) then
                for ((line, face), row) in (lineRows hunk).zipIdx do
                  let (text, spans) := pieced #[(line, face)]
                  rows := rows.push (text, .line kind file index row, spans)
    rows := rows ++ stashRows input.stashes
    if let some upstream := input.upstream then
      rows := rows ++ commitRows upstream.name .unpulled input.unpulled
      rows := rows ++ commitRows upstream.name .unpushed input.unpushed
    rows := rows ++ commitRows "" .recent input.recent
    return rows

/-- The status buffer `input` draws ("The tree" and "Faces", in the module
docs). -/
def render (input : Input) : Rendered :=
  Id.run do
    let mut text := ""
    let mut nodes := #[]
    let mut spans := #[]
    for (row, node, rowSpans) in rows input do
      let start := text.utf8ByteSize
      spans :=
        spans ++
          rowSpans.map fun span =>
            { span with
              start := start + span.start, stop := start + span.stop }
      text := text ++ row ++ "\n"
      nodes := nodes.push node
    return { text, nodes, spans }

/-- The first stop below the row `row` of `nodes` ("Motions", in the module
docs). -/
def nextStop (nodes : Array Node) (row : Nat) : Option Nat :=
  (List.range nodes.size).find? fun index => row < index && nodes[index]?.any (·.isStop)

/-- The nearest stop above the row `row` of `nodes` ("Motions", in the
module docs). -/
def previousStop (nodes : Array Node) (row : Nat) : Option Nat :=
  (List.range (min row nodes.size)).reverse.find? fun index => nodes[index]?.any (·.isStop)

/-- The row of the parent of the row `row` of `nodes` ("Motions", in the
module docs): the nearest row above that is less deep, for a file, a hunk
or a line. -/
def parentRow (nodes : Array Node) (row : Nat) : Option Nat :=
  match nodes[row]? with
  | some node =>
    if node.depth < 2 then none
    else
      (List.range (min row nodes.size)).reverse.find? fun index =>
        nodes[index]?.any (·.depth < node.depth)
  | none => none

/-- What toggling a row comes to ("Toggle", in the module docs). -/
structure Toggled where
  /-- The folds after it. -/
  folds : Folds
  /-- The file whose diff is to be read, with its section. -/
  fetch : Option (SectionKind × FileStatus) := none
  /-- Why nothing changed, to be said. -/
  refusal : Option String := none
  /-- The row to put the cursor on. -/
  cursor : Option Nat := none
  deriving DecidableEq, Repr

/-- What toggling the row `row` of the status buffer `input` draws comes to
("Toggle", in the module docs). -/
def toggle (input : Input) (row : Nat) : Toggled :=
  let nodes := (render input).nodes
  let folds := input.folds
  match nodes[row]? with
  | some (.section kind _) => { folds := folds.flip (.section kind) }
  | some (.file .unmerged file) =>
    { folds
      refusal := some s!"{toggleName}: {file.path} is unmerged; resolve its conflicts in the file" }
  | some (.file kind file) =>
    let key := NodeKey.file kind file.path
    let opening := !folds.isOpen key
    { folds := folds.flip key
      fetch :=
        if opening && (input.diffs.find? kind file.path).isNone then some (kind, file) else none }
  | some (.hunk kind file _ anchor _) => { folds := folds.flip (.hunk kind file.path anchor) }
  | some (.line ..) =>
    match parentRow nodes row with
    | some parent =>
      match nodes[parent]? with
      | some (.hunk kind file _ anchor _) =>
        { folds := folds.set (.hunk kind file.path anchor) false
          cursor := some parent }
      | _ => { folds }
    | none => { folds }
  | _ => { folds }

/-- Where a node is in the tree ("Where the cursor goes after an action", in
the module docs): its key and those of its ancestors, from its section down,
each with its index among its parent's drawn children. A line stands for its
hunk; the head has no place. -/
abbrev Place :=
  Array (NodeKey × Nat)

/-- The rows of the drawn children of the row `parent` of `nodes`, or of the
file sections when `parent` is none, the head's: the rows below it, before
the next as shallow as it, one deeper than it. The Recent commits heading is
no file section, so a gone section's place never resolves onto it. -/
def childRows (nodes : Array Node) (parent : Option Nat) : Array Nat :=
  match parent with
  | none => (Array.range nodes.size).filter fun row => (nodes[row]? matches some (.section ..))
  | some at_ =>
    let depth := (nodes[at_]?.map (·.depth)).getD 0
    let stop :=
      ((List.range nodes.size).find? fun row => at_ < row && nodes[row]?.any (·.depth ≤ depth)).getD
        nodes.size
    (Array.range nodes.size).filter fun row =>
      at_ < row && row < stop && nodes[row]?.any (·.depth == depth + 1)

/-- The row of the node keyed `key` among `nodes`, if it is drawn. -/
def rowOfKey (nodes : Array Node) (key : NodeKey) : Option Nat :=
  (List.range nodes.size).find? fun row => nodes[row]?.any (·.key? == some key)

/-- The place of the row `row` of `nodes` ("Where the cursor goes after an
action", in the module docs): empty for the head. -/
def placeOf (nodes : Array Node) (row : Nat) : Place :=
  let start :=
    match nodes[row]? with
    | some (.line ..) => parentRow nodes row
    | some .head | none => none
    | some _ => some row
  let rec up : Nat → Option Nat → Place → Place
    | 0, _, place => place
    | _, none, place => place
    | fuel + 1, some at_, place =>
      match nodes[at_]?.bind (·.key?) with
      | none => place
      | some key =>
        let parent := parentRow nodes at_
        let index := ((childRows nodes parent).idxOf? at_).getD 0
        up fuel parent (#[(key, index)] ++ place)
  up 4 start #[]

/-- The row the cursor goes to among `nodes`, a tree drawn after an action,
for a node at `place` before it ("Where the cursor goes after an action", in
the module docs); none for no place. -/
def resolve (nodes : Array Node) (place : Place) : Option Nat :=
  let rec deepest : List Nat → Option Nat
    | [] => none
    | level :: rest =>
      match place[level]? with
      | none => deepest rest
      | some (key, index) =>
        match rowOfKey nodes key with
        | some row => some row
        | none =>
          let parent : Option (Option Nat) :=
            if level == 0 then some none
            else ((place[level - 1]?).bind fun (key, _) => rowOfKey nodes key).map some
          match parent with
          | none => deepest rest
          | some parent =>
            let children := childRows nodes parent
            match children[index]? <|> children.back? with
            | some row => some row
            | none => some (parent.getD 0)
  deepest (List.range place.size).reverse

end StatusTree

end Editor.VersionControl
