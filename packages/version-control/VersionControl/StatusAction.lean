import VcApi
import VersionControl.StatusTree

/-!
# What a stage, an unstage or a discard in the status buffer asks

The pure scope of the status buffer's writes (`VersionControl/Status.lean`):
given the tree it draws (`StatusTree.Input`), an action (`Action`: stage,
unstage or discard) and the rows it is asked on (`Rows`: the cursor's row,
or a selection's anchor and head rows), `plan` gives the requests to run, in
order, the question a discard asks first, and the place the cursor follows
(`StatusTree.Place`); or the sentence that says why it asks nothing. It does
no I/O; the commands forward to it. `writeAll` runs the requests over the
version-control port, which the editor's job runs over git and the tests
over the model, so both run the same program.

## The scope

| The cursor on | Stage | Unstage | Discard |
|---|---|---|---|
| The head | `vc-status: no file on this line` | the same | the same |
| Untracked files | `stage` of every file | refused | `discard (.untracked …)` of every file |
| Unstaged changes | `stage` of every file | refused | `discard (.files …)` of every file |
| Staged changes | refused | `unstage` of every staged path, a rename's two | each unstaged, then each restored or deleted |
| Unmerged | `stage` of every file, which resolves it | refused | refused |
| A file | today's `stageRequest` | today's `unstageRequest` | the heading's rule for that one file |
| An Unstaged hunk | `stageHunk` of the hunk shown | refused | `discard (.hunk …)` of the hunk located to discard |
| A Staged hunk | refused | `unstageHunk` of it | `unstageHunk`, then `discard (.hunk …)` of it |
| A line, no selection | its hunk's | its hunk's | its hunk's |
| A selection in one hunk | `stageHunk` of the partial hunk | `unstageHunk` of it | as its hunk's, of the partial hunk |

- **A heading's refusals**: `vc-status-stage: Staged changes has nothing to
  stage`, `vc-status-unstage: <heading> has nothing staged`, and discarding
  Unmerged, `vc-status-discard: Unmerged cannot be discarded; resolve each
  file's conflicts in the file`.
- **Discarding Unstaged changes** restores each working file from the index;
  a file only intended to be added (git's intent to add, an unstaged
  `added`) is refused by name, `vc-status-discard: <path> is intended to be
  added; unstage it first`, since the index holds no content of it.
- **Discarding Staged changes** unstages every path, then restores the
  working file of each staged modification, of each staged deletion gone
  from disk and of each rename's origin, and deletes each staged addition
  and each rename's new path, now untracked. A staged deletion whose file
  is still on disk, which the status also lists as untracked, is only
  unstaged: its file is a change discard was not asked for. A file that
  also has an unstaged change refuses the whole discard, `vc-status-discard:
  <path> has unstaged changes too; discard or stage them first`, for the
  same reason.
- **A file**: an unmerged one refuses a discard, `vc-status-discard: <path>
  is unmerged; resolve its conflicts in the file`.
- **A hunk** of an untracked file, or of a file whose change in that section
  is `added` or `deleted`, is the whole file, and an action on it is the
  action on its file, so staging a hunk never leaves an empty file where a
  deletion or an addition was meant. First, though, staging a Staged hunk
  says `vc-status-stage: <path>: this change is staged`, and unstaging an
  Unstaged or Untracked one `vc-status-unstage: <path>: this change is not
  staged`.
- **A selection**: when every selected row is the header or a line of one
  hunk, and one is a line, its removed and added lines are made a partial
  hunk (`LineHunk.partial`), `.stage` to stage, `.unstage` to unstage, and
  to discard `.discard` of the hunk located to discard in Unstaged and
  `.unstage` in Staged, that one partial hunk unstaged and then discarded.
  A selection of one row that is not a line is the cursor on that row.
  Anything else says, after the action's name: `the selection is not
  inside one hunk`, `the selection holds no change` (context lines alone),
  `<path>: the selection splits the end of the file`, or `<path> is
  <untracked|added|deleted> whole; act on the whole file`.

## The question

A discard cannot be undone, so it always asks first: `Discard the hunk of
<path>? (y or n) `, `Discard the selected lines of <path>? (y or n) `,
`Discard the changes to <path>? (y or n) `, `Delete untracked <path>? (y or
n) `, and on a heading of more than one file `Discard the <n> files of
<heading>? (y or n) ` or `Delete the <n> untracked files? (y or n) `; a
heading of one file asks as that file. An answer of `y` or `yes`, trimmed,
in any case, confirms (`confirms`, the same rule as the compile package's).

## Running it

`writeAll` runs the requests in order and stops at the first refusal,
giving how many were done and the refusal (`WriteOutcome`): a staged discard
whose discard is refused after its unstage succeeded has unstaged the
change, and lost nothing.

Pinned by `VersionControlTest.statusActionChecks`, on the model.
-/

namespace Editor.VersionControl

/-- The name the command that opens the status buffer is registered under,
and the opener it is shown for. -/
def statusName : String :=
  "vc-status"

/-- The name the command that stages the cursor's node is registered
under. -/
def stageName : String :=
  "vc-status-stage"

/-- The name the command that unstages the cursor's node is registered
under. -/
def unstageName : String :=
  "vc-status-unstage"

/-- The name the command that discards the cursor's node is registered
under. -/
def discardName : String :=
  "vc-status-discard"

/-- The name the command that answers a discard's question is registered
under: the prompt's continuation, which no key runs. -/
def discardConfirmName : String :=
  "vc-status-discard-confirm"

/-- What a command says on a row with no file. -/
def noFile : String :=
  s!"{statusName}: no file on this line"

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

end StatusView

namespace StatusAction

/-- What is asked of the status buffer's rows. -/
inductive Action where
  /-- Put the change in the index. -/
  | stage
  /-- Take the change out of the index. -/
  | unstage
  /-- Drop the change, from the working tree and, when staged, the index. -/
  | discard
  deriving DecidableEq, Repr

/-- The name of the command that asks `action`, which its refusals start
with. -/
def Action.name : Action → String
  | .stage => stageName
  | .unstage => unstageName
  | .discard => discardName

/-- The rows an action is asked on. -/
inductive Rows where
  /-- The cursor's row, with nothing selected. -/
  | cursor (row : Nat)
  /-- A selection from the row `anchor` to the row `head`, the cursor's. -/
  | selection (anchor head : Nat)
  deriving DecidableEq, Repr

/-- What an action comes to ("The scope", in the module docs). -/
structure Planned where
  /-- The requests, run in order. -/
  requests : Array Request
  /-- The question a discard asks before anything runs. -/
  confirm : Option String := none
  /-- Where the node acted on is, for the cursor to follow. -/
  place : StatusTree.Place
  deriving DecidableEq, Repr

/-- Whether `answer` confirms: `y` or `yes`, trimmed and in any case. -/
def confirms (answer : String) : Bool :=
  let answer := answer.trimAscii.toString.toLower
  answer == "y" || answer == "yes"

/-- What running the requests came to: how many were done, and the refusal
that stopped them, if one did. -/
structure WriteOutcome where
  /-- How many requests succeeded, in order. -/
  done : Nat
  /-- The refusal of the first request that failed. -/
  refusal : Option Error := none
  deriving DecidableEq, Repr

/-- One write as a program over the port; for any request that is no write,
a status read whose status is dropped. -/
def writeOne : Request → VersionControlM (Except Error Unit)
  | .stage paths => stage paths
  | .unstage paths => unstage paths
  | .stageHunk path hunk => stageHunk path hunk
  | .unstageHunk path hunk => unstageHunk path hunk
  | .discard what => VersionControl.discard what
  | _ => do
    return (← status).map fun _ => ()

/-- Runs `requests` in order, stopping at the first refusal ("Running it", in
the module docs). -/
def writeAll (requests : Array Request) : VersionControlM WriteOutcome := do
  let mut done := 0
  for request in requests do
    match ← writeOne request with
    | .ok () =>
      done := done + 1
    | .error error =>
      return { done, refusal := some error }
  return { done }

/-- The change `file` has in the section `kind`: its unstaged change in
Unstaged, its staged change in Staged, none elsewhere and for a rename. -/
def changeIn (kind : StatusTree.SectionKind) (file : FileStatus) : Option Change :=
  match kind, file.state with
  | .unstaged, .changed _ change | .unstaged, .renamed _ change => change
  | .staged, .changed change _ => change
  | _, _ => none

/-- How `file`'s change in the section `kind` is the whole file, if it is:
`untracked`, `added` or `deleted` ("The scope", in the module docs). -/
def whole? (kind : StatusTree.SectionKind) (file : FileStatus) : Option String :=
  if kind == .untracked then some "untracked"
  else
    match changeIn kind file with
    | some .added => some "added"
    | some .deleted => some "deleted"
    | _ => none

/-- Whether `file` has a change in the working tree against the index. -/
def hasUnstaged (file : FileStatus) : Bool :=
  match file.state with
  | .changed _ (some _) | .renamed _ (some _) => true
  | _ => false

/-- The question discarding `files` of the section `kind` asks ("The
question", in the module docs). -/
def filesQuestion (kind : StatusTree.SectionKind) (files : Array FileStatus) : String :=
  match files, kind with
  | #[file], .untracked => s!"Delete untracked {file.path}? (y or n) "
  | #[file], _ => s!"Discard the changes to {file.path}? (y or n) "
  | _, .untracked => s!"Delete the {files.size} untracked files? (y or n) "
  | _, _ => s!"Discard the {files.size} files of {kind.heading}? (y or n) "

/-- The requests that discard `files`, the files of the section `kind` among
the status's `all` ("The scope", in the module docs), or why it is
refused. -/
def discardFiles (all : Array FileStatus) (kind : StatusTree.SectionKind)
    (files : Array FileStatus) : Except String (Array Request) :=
  let paths := files.map (·.path)
  match kind with
  | .untracked => .ok #[.discard (.untracked paths)]
  | .unstaged =>
    match files.find? (changeIn .unstaged · == some .added) with
    | some file => .error s!"{discardName}: {file.path} is intended to be added; unstage it first"
    | none => .ok #[.discard (.files paths)]
  | .staged =>
    match files.find? hasUnstaged with
    | some file =>
      .error s!"{discardName}: {file.path} has unstaged changes too; discard or stage them first"
    | none =>
      let onDisk (file : FileStatus) : Bool :=
        all.any fun other => other.path == file.path && other.state == .untracked
      let restored :=
        files.flatMap fun file =>
          match file.state with
          | .changed (some .modified) _ => #[file.path]
          | .changed (some .deleted) _ => if onDisk file then #[] else #[file.path]
          | .renamed origin _ => #[origin]
          | _ => #[]
      let deleted :=
        files.flatMap fun file =>
          match file.state with
          | .changed (some .added) _ | .renamed .. => #[file.path]
          | _ => #[]
      .ok <|
        #[Request.unstage (files.flatMap fun file => (StatusView.staged? file).getD #[])] ++
          (if restored.isEmpty then #[] else #[.discard (.files restored)]) ++
          if deleted.isEmpty then #[] else #[.discard (.untracked deleted)]
  | .unmerged =>
    .error
      s!"{discardName}: {kind.heading} cannot be discarded; resolve each file's conflicts in the file"

/-- What `action` on the heading of the section `kind` asks. -/
def onHeading (input : StatusTree.Input) (action : Action) (kind : StatusTree.SectionKind)
    (place : StatusTree.Place) : Except String Planned := do
  let files := (((StatusTree.sectionsOf input.files).find? (·.1 == kind)).map (·.2)).getD #[]
  match action with
  | .stage =>
    if kind == .staged then
      throw s!"{stageName}: {kind.heading} has nothing to stage"
    return { requests := #[.stage (files.map (·.path))], place }
  | .unstage =>
    if kind != .staged then
      throw s!"{unstageName}: {kind.heading} has nothing staged"
    return {
        requests := #[.unstage (files.flatMap fun file => (StatusView.staged? file).getD #[])]
        place }
  | .discard =>
    return {
        requests := ← discardFiles input.files kind files,
        confirm := some (filesQuestion kind files)
        place }

/-- What `action` on the file `file` of the section `kind` asks. -/
def onFile (input : StatusTree.Input) (action : Action) (kind : StatusTree.SectionKind)
    (file : FileStatus) (place : StatusTree.Place) : Except String Planned := do
  match action with
  | .stage =>
    return { requests := #[← StatusView.stageRequest file], place }
  | .unstage =>
    return { requests := #[← StatusView.unstageRequest file], place }
  | .discard =>
    if kind == .unmerged then
      throw s!"{discardName}: {file.path} is unmerged; resolve its conflicts in the file"
    return {
        requests := ← discardFiles input.files kind #[file]
        confirm := some (filesQuestion kind #[file]), place }

/-- The refusal of `action` on a change of `file` in the section `kind` it
cannot act on: staging a staged change, unstaging one not staged. -/
def wrongSection? (action : Action) (kind : StatusTree.SectionKind) (file : FileStatus) :
    Option String :=
  match action, kind with
  | .stage, .staged => some s!"{stageName}: {file.path}: this change is staged"
  | .unstage, .unstaged | .unstage, .untracked =>
    some s!"{unstageName}: {file.path}: this change is not staged"
  | _, _ => none

/-- What `action` on the hunk `read` of the file `file` of the section `kind`
asks. -/
def onHunk (input : StatusTree.Input) (action : Action) (kind : StatusTree.SectionKind)
    (file : FileStatus) (read : StatusTree.ReadHunk) (place : StatusTree.Place) :
    Except String Planned := do
  if let some refusal := wrongSection? action kind file then
    throw refusal
  if (whole? kind file).isSome then
    return ← onFile input action kind file place
  let question := some s!"Discard the hunk of {file.path}? (y or n) "
  match action, kind with
  | .stage, _ =>
    return { requests := #[.stageHunk file.path read.hunk], place }
  | .unstage, _ =>
    return { requests := #[.unstageHunk file.path read.hunk], place }
  | .discard, .staged =>
    return {
        requests := #[.unstageHunk file.path read.hunk, .discard (.hunk file.path read.hunk)]
        confirm := question, place }
  | .discard, _ =>
    return { requests := #[.discard (.hunk file.path read.onWorktree)], confirm := question, place }

/-- The hunk of a hunk's or a line's row `row` of `nodes`: its section, file,
index and the hunk as read in `input`. -/
def hunkAt (input : StatusTree.Input) (nodes : Array StatusTree.Node) (row : Nat) :
    Option (StatusTree.SectionKind × FileStatus × Nat × StatusTree.ReadHunk) :=
  let header :=
    match nodes[row]? with
    | some (.line ..) => (StatusTree.parentRow nodes row).bind (nodes[·]?)
    | node => node
  match header with
  | some (.hunk kind file index _ _) =>
    ((input.diffs.find? kind file.path).bind (·[index]?)).map fun read => (kind, file, index, read)
  | _ => none

/-- What `action` on the selected rows `first` to `last` of `nodes` asks
("The scope", in the module docs). -/
def onSelection (input : StatusTree.Input) (nodes : Array StatusTree.Node) (action : Action)
    (first last : Nat) (place : StatusTree.Place) : Except String Planned := do
  let name := action.name
  let rows := (List.range (last + 1 - first)).map (first + ·)
  let notInside := s!"{name}: the selection is not inside one hunk"
  let some (kind, file, index, read) := hunkAt input nodes first | throw notInside
  let lines : List (Option Nat) :=
    rows.filterMap fun row =>
      match (nodes[row]? : Option StatusTree.Node) with
      | some (.line shownKind shown shownIndex at_) =>
        if shownKind == kind && shown.path == file.path && shownIndex == index then some (some at_)
        else some none
      | some (.hunk shownKind shown shownIndex _ _) =>
        if shownKind == kind && shown.path == file.path && shownIndex == index then none
        else some none
      | _ => some none
  if lines.any (·.isNone) || lines.isEmpty then
    throw notInside
  if let some refusal := wrongSection? action kind file then
    throw refusal
  if let some how := whole? kind file then
    throw s!"{name}: {file.path} is {how} whole; act on the whole file"
  let hunk := read.hunk
  let before := hunk.before.size
  let removedStop := before + hunk.removed.size
  let addedStop := removedStop + hunk.added.size
  let atRows := lines.filterMap id
  let removed :=
    (atRows.filter fun at_ => before ≤ at_ && at_ < removedStop).toArray.map (· - before)
  let added :=
    (atRows.filter fun at_ => removedStop ≤ at_ && at_ < addedStop).toArray.map (· - removedStop)
  if removed.isEmpty && added.isEmpty then
    throw s!"{name}: the selection holds no change"
  let (side, base) : HunkSide × LineHunk :=
    match action, kind with
    | .stage, _ => (.stage, read.hunk)
    | .discard, .unstaged => (.discard, read.onWorktree)
    | _, _ => (.unstage, read.hunk)
  let some part :=
    base.partial side removed
      added | throw s!"{name}: {file.path}: the selection splits the end of the file"
  let question := some s!"Discard the selected lines of {file.path}? (y or n) "
  match action, kind with
  | .stage, _ =>
    return { requests := #[.stageHunk file.path part], place }
  | .unstage, _ =>
    return { requests := #[.unstageHunk file.path part], place }
  | .discard, .staged =>
    return {
        requests := #[.unstageHunk file.path part, .discard (.hunk file.path part)]
        confirm := question, place }
  | .discard, _ =>
    return { requests := #[.discard (.hunk file.path part)], confirm := question, place }

/-- What `action` asked on `rows` of the status buffer `input` draws comes to
("The scope", in the module docs): the requests, the question and the place
to follow, or the sentence that says why it asks nothing. -/
def plan (input : StatusTree.Input) (action : Action) (rows : Rows) : Except String Planned :=
  let nodes := (StatusTree.render input).nodes
  let isLine (row : Nat) : Bool := nodes[row]? matches some (.line ..)
  let (row, selected) :=
    match rows with
    | .cursor row => (row, none)
    | .selection anchor head =>
      if anchor == head && !isLine head then (head, none)
      else (head, some (min anchor head, max anchor head))
  let place := StatusTree.placeOf nodes row
  match selected with
  | some (first, last) => onSelection input nodes action first last place
  | none =>
    match nodes[row]? with
    | some (.section kind _) => onHeading input action kind place
    | some (.file kind file) => onFile input action kind file place
    | some (.hunk ..) | some (.line ..) =>
      match hunkAt input nodes row with
      | some (kind, file, _, read) => onHunk input action kind file read place
      | none => .error noFile
    | some .head | some (.commits ..) | some (.commit ..) | some (.stashes _) | some (.stash ..) |
      none => .error noFile

end StatusAction

end Editor.VersionControl
