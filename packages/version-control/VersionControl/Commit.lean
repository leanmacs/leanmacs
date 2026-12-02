import BuffersApi
import Editor.Api
import Editor.Command.Call
import Editor.Mode
import TransientApi
import VersionControl.Git
import VersionControl.Status
import VersionControl.Views

/-!
# The message buffer: `vc-commit`

magit's commit message buffer: a buffer to write a commit's message in, and
the commands that commit with it or give it up. Written over the editor API
(`Editor/Api.lean`), the job port and the version-control interface's
`commit` (`VcApi.lean`), through its git implementation. The commit
transient (`VersionControl/CommitTransient.lean`) opens it for a new commit,
an amend and a reword, and runs the kinds that need no message through the
same commit job. Message conventions (a template, a summary line's length,
trailers) are config's business: the buffer starts empty, or with `HEAD`'s
message for an amend or a reword, and what it holds is the message, as it
is.

## The commands

- **`vc-commit`** (`commitName`; the commit transient's `c` and
  `vc-dispatch`'s), under `vc-status`'s gate: a buffer with no workspace,
  or a workspace that cannot run commands, says so and makes nothing. Its
  arguments are a transient's (`commitSpecOf`): the switches `--all`,
  `--allow-empty`, `--no-verify` and `--signoff` and the option
  `--author=`, kept as the record's pending spec, which the next accept
  sends; with none, a plain commit. An author that is not `Name <email>` is
  said (`vc-commit: <author> is not Name <email>`) and nothing opens. When
  the workspace's record names a live message buffer it is shown and
  focused (`openMessageBuffer`). Otherwise it makes `*vc-commit: <label>*`
  (`EditorState.freeName`): empty, editable, with no file, given the
  workspace, in the mode `vc-commit`, shown where the display rules say for
  the opener `vc-commit`, and focused. An amend or a reword opens it the
  same way with `HEAD`'s message as its text, in one edit undo takes back.
  The record keeps the window it was shown in (`MessageWindow`): whether
  that window was opened for it or reused, and then the buffer it showed
  before, and the window `vc-commit` was asked from. Showing it where it is
  shown already keeps what was kept.
- **`vc-commit-accept`** (`acceptName`; the mode's leader suffix `c`, as
  magit's `C-c C-c`): only in its workspace's kept message buffer, else
  `vc-commit-accept: <buffer> is not a commit message buffer`. With a
  commit in flight it says `a commit is running`. Otherwise it reads the
  buffer's text and its revision, makes the pending spec with that text its
  message (an invalid one is said before any job), records the commit as in
  flight, and starts the unkeyed job `vc-commit-run` with the root, the git
  program, the label, the view, the buffer, the revision and the spec
  (`CommitOrder`). A commit no buffer asked for (an extend, a fixup, a
  squash) is started the same way with no buffer.
- **`vc-commit-run`** asks for the commit (`commit`). What it comes to
  (`committed`) ends the commit in flight:
  - **A commit made** removes the message buffer if its text is still at
    the revision accepted, and otherwise keeps it and says so; a commit
    with no buffer closes none. It says, by its kind (`CommitSpec.made`),
    `vc-commit: committed <first line>`, `amended HEAD: <first line>`,
    `reworded HEAD: <first line>`, `extended HEAD`, or `committed a fixup
    of <id8>` (`a squash of`), and starts the read of the workspace's kept
    status buffer, if it has one, without showing it, so its Recent
    commits show the commit at once. The gutter's watch sees `HEAD` move
    and refreshes every tracked buffer.
  - **A refusal of git's** (`failed`: nothing staged, a conflict, a hook)
    writes everything git printed into the read-only
    `*vc-commit-output: <label>*`, in place of its text, shown for the
    opener `vc-commit` without taking the focus (`showJobOutput`, which the
    remote and branch jobs show their refusals with too), so a hook's output is seen
    and not swallowed. The message buffer is kept with its text, to
    be fixed and accepted again. The echo area says `vc-commit:
    <Error.describe> (output in *vc-commit-output: <label>*)`
    (`outputSaid`).
  - **Any other refusal** (git could not run, or printed what cannot be
    read) is said in the echo area only.
- **`vc-commit-abort`** (`abortName`; the mode's leader suffix `k`, as
  magit's `C-c C-k`): in the kept message buffer, closes it as the
  editor closes any buffer, through the interface library `buffers-api`'s
  choice (`BuffersApi.buffers?`'s `close`: every window that showed it
  shows the most recent buffer left; with none it says
  `vc-commit-abort: no buffers implementation`) and forgets it; refused
  while a commit runs. A commit made closes it the same way, and keeps it
  with no buffers implementation.
- **The message window is given back** by a commit made that closes the
  buffer and by `vc-commit-abort`, before the close, as magit restores the
  window configuration (`restoreLayout`): while the kept window still shows
  the message buffer, one opened for it is closed (the last window of a tab
  is not, and shows what the close leaves it), and one reused shows the
  buffer it showed before, while that buffer is there; then the window
  `vc-commit` was asked from is focused, while it is there. A refusal, and
  a message edited since its accept, keep the window with the buffer.

## The record

Each workspace keeps a `CommitRecord` in its store (`commitStore`), as the
shell keeps what it runs (`Shell.runningStore`): the numbers of its message
buffer and its output buffer, each found by its number and never by its
name, whether a commit is in flight, the pending spec (`CommitSpec`: the
kind, switches and author the next accept sends) and the message window
(`MessageWindow`), the last two reset when the buffer is closed by a commit
or an abort. Its version is 3 since it took the message window.

## The mode

`vc-commit` (`commitMode`): no role, and the leader suffixes `c` and `k`.
Accept and abort are actions of this mode alone, so they are its locals,
not roles (`Editor/Role.lean`, "The rule for adding a role").

Pinned by `VersionControlTest.commitBufferChecks` on the loop's driver over the
editor's models, the job model and the model of a repository; what git does
of each request is the version-control contract's over real git
(`VersionControlTest.Linked.versionControlContractChecks`).
-/

namespace Editor.VersionControl

/-- The name the command that commits with the message buffer's text is
registered under. -/
def acceptName : String :=
  "vc-commit-accept"

/-- The name the command that gives the message buffer up is registered
under. -/
def abortName : String :=
  "vc-commit-abort"

/-- The name the job that commits is registered under. -/
def commitJob : String :=
  "vc-commit-run"

/-- The name of the message buffer's major mode. -/
def commitModeName : String :=
  "vc-commit"

/-- The name of the message buffer of the workspace labelled `label`. -/
def messageBufferName (label : String) : String :=
  s!"*{commitName}: {label}*"

/-- The name of the buffer a refused commit's output is written into, of the
workspace labelled `label`. -/
def outputBufferName (label : String) : String :=
  s!"*{commitName}-output: {label}*"

/-! ## The record -/

/-- The window the message buffer was shown in, and how to give it back
("The commands", in the module docs). -/
structure MessageWindow where
  /-- The window's view. -/
  view : Nat
  /-- The view `vc-commit` was asked from, focused again when the window is
  given back. -/
  origin : Nat
  /-- The buffer the window showed before the message buffer, or none when the
  window was opened for it. -/
  previous : Option Nat := none
  deriving DecidableEq, Repr

/-- What a workspace keeps of its message buffer ("The record", in the module
docs). -/
structure CommitRecord where
  /-- The number of its message buffer. -/
  buffer : Option Nat := none
  /-- The number of the buffer a refused commit's output is written into. -/
  output : Option Nat := none
  /-- Whether a commit is in flight. -/
  committing : Bool := false
  /-- The kind, switches and author the message buffer's next accept sends;
  its message is unused, the buffer's text taking its place. -/
  pending : CommitSpec := {}
  /-- The window the message buffer was shown in, while it is to be given
  back. -/
  window : Option MessageWindow := none
  deriving DecidableEq, Repr

/-- A buffer's number that may be none, as a tree. -/
def encodeNumber : Option Nat → Value
  | some index => .nat index
  | none => .null

/-- The buffer's number that may be none a tree is (`encodeNumber`), if it is
one. -/
def decodeNumber? : Value → Option (Option Nat)
  | .nat index => some (some index)
  | .null => some none
  | _ => none

/-- The name a commit kind is given among a job's arguments and in a tree,
and its target, empty for a kind with none. -/
def CommitKind.encode : CommitKind → String × String
  | .new => ("new", "")
  | .amend => ("amend", "")
  | .extend => ("extend", "")
  | .reword => ("reword", "")
  | .fixup target => ("fixup", target)
  | .squash target => ("squash", target)

/-- The kind a name and a target are (`CommitKind.encode`), if they are
one. -/
def CommitKind.decode? : String → String → Option CommitKind
  | "new", "" => some .new
  | "amend", "" => some .amend
  | "extend", "" => some .extend
  | "reword", "" => some .reword
  | "fixup", target => some (.fixup target)
  | "squash", target => some (.squash target)
  | _, _ => none

/-- A commit spec as a tree: its kind and target, its message, its four
switches and its author, or none. -/
def CommitSpec.encode (spec : CommitSpec) : Value :=
  let (kind, target) := spec.kind.encode
  .list
    [.str kind, .str target, .str spec.message, .bool spec.flags.all, .bool spec.flags.allowEmpty,
      .bool spec.flags.noVerify, .bool spec.flags.signoff,
      match spec.author with
      | some author => .str author
      | none => .null]

/-- The spec a tree is (`CommitSpec.encode`), if it is one. -/
def CommitSpec.decode? : Value → Option CommitSpec
  |
  .list
      [.str kind, .str target, .str message, .bool all, .bool allowEmpty, .bool noVerify,
        .bool signoff, author] =>
    do
    let author ←
      match author with
      | .str author =>
        some (some author)
      | .null =>
        some none
      | _ =>
        none
    return {
        kind := ← CommitKind.decode? kind target, message
        flags := { all, allowEmpty, noVerify, signoff }, author }
  | _ => none

/-- A message window that may be none, as a tree: its view, its origin and
the buffer it showed before (`encodeNumber`). -/
def MessageWindow.encode : Option MessageWindow → Value
  | some window => .list [.nat window.view, .nat window.origin, encodeNumber window.previous]
  | none => .null

/-- The message window that may be none a tree is (`MessageWindow.encode`),
if it is one. -/
def MessageWindow.decode? : Value → Option (Option MessageWindow)
  | .list [.nat view, .nat origin, previous] => do
    return some { view, origin, previous := ← decodeNumber? previous }
  | .null => some none
  | _ => none

/-- A record as a tree. -/
def CommitRecord.encode (record : CommitRecord) : Value :=
  .record
    [("buffer", encodeNumber record.buffer), ("output", encodeNumber record.output),
      ("committing", .bool record.committing), ("pending", record.pending.encode),
      ("window", MessageWindow.encode record.window)]

/-- The record a tree is (`CommitRecord.encode`), if it is one. -/
def CommitRecord.decode? : Value → Option CommitRecord
  |
  .record
      [("buffer", buffer), ("output", output), ("committing", .bool committing),
        ("pending", pending), ("window", window)] =>
    do
    return {
        buffer := ← decodeNumber? buffer, output := ← decodeNumber? output, committing
        pending := ← CommitSpec.decode? pending, window := ← MessageWindow.decode? window }
  | _ => none

/-- A workspace's record of its message buffer. Its version is 3 since it
took the message window. -/
def commitStore : Store CommitRecord :=
  { name := "vc-commit", version := 3, initial := {}, encode := CommitRecord.encode
    decode := CommitRecord.decode? }

/-- The buffer `index` names, while it names one. -/
def live (state : EditorState) (index : Option Nat) : Option BufferId :=
  (index.filter fun index => (state.buffer? ⟨index⟩).isSome).map (⟨·⟩)

/-! ## The order -/

/-- A commit spec as the arguments a job is started with: its kind and
target, its message, its four switches, and whether it names an author and
which. -/
def CommitSpec.arguments (spec : CommitSpec) : List Argument :=
  let (kind, target) := spec.kind.encode
  [.str kind, .str target, .str spec.message, .bool spec.flags.all, .bool spec.flags.allowEmpty,
    .bool spec.flags.noVerify, .bool spec.flags.signoff, .bool spec.author.isSome,
    .str (spec.author.getD "")]

/-- The spec `arguments` start with (`CommitSpec.arguments`), and the
arguments after it, if they start with one. -/
def CommitSpec.split? : List Argument → Option (CommitSpec × List Argument)
  |
  .str kind ::
      .str target ::
      .str message ::
      .bool all ::
      .bool allowEmpty :: .bool noVerify :: .bool signoff :: .bool named :: .str author :: rest =>
    do
    let kind ← CommitKind.decode? kind target
    return ({
          kind, message, flags := { all, allowEmpty, noVerify, signoff }
          author := if named then some author else none },
        rest)
  | _ => none

/-- What a commit is started with. -/
structure CommitOrder where
  /-- The repository's root, the workspace's. -/
  root : System.FilePath
  /-- The git program. -/
  git : String
  /-- The workspace's label. -/
  label : String
  /-- The view that asked. -/
  view : ViewId
  /-- The message buffer, or none for a commit no buffer asked for: an
  extend, a fixup or a squash. -/
  buffer : Option BufferId := none
  /-- The revision of its text that was accepted. -/
  revision : Nat := 0
  /-- The commit asked for, its message the buffer's text. -/
  spec : CommitSpec
  deriving DecidableEq, Repr

/-- The order as the arguments a job is started with: the message buffer's
number, or `false` for none. -/
def CommitOrder.arguments (order : CommitOrder) : List Argument :=
  [.str order.root.toString, .str order.git, .str order.label, .nat order.view.index,
      match order.buffer with
      | some buffer => .nat buffer.index
      | none => .bool false,
      .nat order.revision] ++
    order.spec.arguments

/-- The order `arguments` are, if they are one (`CommitOrder.arguments`). -/
def CommitOrder.ofArguments? : List Argument → Option CommitOrder
  | .str root :: .str git :: .str label :: .nat view :: buffer :: .nat revision :: rest => do
    let buffer : Option BufferId ←
      match buffer with
      | .nat index =>
        some (some ⟨index⟩)
      | .bool false =>
        some none
      | _ =>
        none
    match CommitSpec.split? rest with
    | some (spec, []) =>
      some { root, git, label, view := ⟨view⟩, buffer, revision, spec }
    | _ =>
      none
  | _ => none

/-- The read of the status buffer of `order`'s workspace, which does not show
it. -/
def CommitOrder.read (order : CommitOrder) : ReadOrder :=
  { root := order.root, git := order.git, label := order.label, view := order.view
    shows := false }

/-! ## The buffers and the commands -/

/-- Writes a refused job's `output` into the read-only buffer `name` of the
workspace at `location`: the one whose number `store`'s record holds
(`number`), in place of its text, while it is still there, otherwise one
made and its number written back to the record (`withNumber`); and shows
it for `opener` without taking the focus, asked from `view`. The commit job,
and the remote and branch jobs through `writeDone`
(`VersionControl/Remote.lean`), show git's output of a refusal so ("The
commands", in the module docs). -/
def showJobOutput {α : Type} (store : Store α) (number : α → Option Nat) (withNumber : α → Nat → α)
    (location : Location) (name opener : String) (view : ViewId) (output : String) : EditorM Unit :=
  do
  let state ← editorState
  let id ←
    match live state (number (state.workspaces.get store location)) with
    | some id =>
      replace id output
      pure id
    | none =>
      let some id ← readOnlyBufferOf name output location | return
      pure id
  let record := (← editorState).workspaces.get store location
  discard <| Workspace.set store location (withNumber record id.index)
  displayFor id view opener (focus := false)

/-- What the echo area says, as `name`'s, of a refusal of git's that ended as
`exit` having printed `output`, shown in the buffer `buffer`
(`showJobOutput`). -/
def outputSaid (name : String) (exit : Process.Exit) (output buffer : String) : String :=
  s!"{name}: {(Error.failed exit output).describe} (output in {buffer})"

/-- What a commit made of `spec` says ("The commands", in the module docs):
by its kind, with its message's first line where it has one. -/
def CommitSpec.made (spec : CommitSpec) : String :=
  match spec.kind with
  | .new => s!"committed {firstLine spec.message}"
  | .amend => s!"amended HEAD: {firstLine spec.message}"
  | .reword => s!"reworded HEAD: {firstLine spec.message}"
  | .extend => "extended HEAD"
  | .fixup target => s!"committed a fixup of {shortId target}"
  | .squash target => s!"committed a squash of {shortId target}"

/-- Gives back the window the message buffer `message` was shown in
(`window`), while it still shows it: closes it when it was opened for the
message, a refusal such as the last window's leaving it to the buffer's
close; has it show the buffer it showed before, while that buffer is
there, when it was reused; then focuses the window `vc-commit` was asked
from, while it is there ("The commands", in the module docs). -/
def restoreLayout (window : Option MessageWindow) (message : BufferId) : EditorM Unit := do
  let some window := window | return
  let state ← editorState
  let view : ViewId := ⟨window.view⟩
  if (state.window? view).map (·.buffer) == some message then
    match window.previous with
    | none =>
      discard <| view.close
    | some previous =>
      if let some buffer := live state (some previous) then
        discard <| view.show buffer
  let origin : ViewId := ⟨window.origin⟩
  if ((← editorState).window? origin).isSome then
    discard <| origin.focus

/-- The command a finished commit hands the loop ("The commands", in the
module docs). -/
def committed (order : CommitOrder) (reply : Except Error Unit) : EditorM Unit := do
  let location := Location.local order.root
  let record := (← editorState).workspaces.get commitStore location
  discard <| Workspace.set commitStore location { record with committing := false }
  match reply with
  | .ok () =>
    let said := s!"{commitName}: {order.spec.made}"
    let state ← editorState
    match order.buffer, live state record.buffer with
    | some asked, some id =>
      let some buffer := state.buffer? id | return
      if id == asked && (← buffer.text.revision) == order.revision then
        if let some buffers← BuffersApi.buffers? then
          restoreLayout record.window id
          buffers.close id
        let record := (← editorState).workspaces.get commitStore location
        discard <|
            Workspace.set commitStore location
              { record with
                buffer := none, pending := {}, window := none }
        message said
      else
        message s!"{said}; the message buffer was edited since, and is kept"
    | _, _ =>
      message said
    rereadKept order.read
  | .error (.failed exit output) =>
    showJobOutput commitStore (·.output) (fun record index => { record with output := some index })
        (.local order.root) (outputBufferName order.label) commitName order.view output
    message (outputSaid commitName exit output (outputBufferName order.label))
  | .error error =>
    message s!"{commitName}: {error.describe}"

/-- The commit job: commits its order's message through git, and finishes with
what it comes to (`committed`). It fails only for arguments that are not a
commit order. -/
def commitWork (arguments : List Argument) : Work := fun _ => do
  let some order :=
    CommitOrder.ofArguments? arguments | throw s!"{commitJob}: its arguments are not a commit order"
  return committed order (← Program.runM (Git.handler order.git order.root) (commit order.spec))

/-- The spec a commit of `kind` asked through a transient's suffix `call` is
sent with: the switches `--all`, `--allow-empty`, `--no-verify` and
`--signoff` and the option `--author=` its arguments hand on
(`Chosen.switchOn`, `Chosen.optionValue?`); a call with no arguments asks a
commit of `kind` alone. -/
def commitSpecOf (kind : CommitKind) (call : Call) : CommitSpec :=
  let on := TransientApi.Chosen.switchOn call
  { kind
    flags :=
      { all := on "--all", allowEmpty := on "--allow-empty", noVerify := on "--no-verify"
        signoff := on "--signoff" }
    author := TransientApi.Chosen.optionValue? call "--author=" }

/-- Shows and focuses the message buffer of the workspace at `root`, labelled
`label`, in `view`, made if it has none (`*vc-commit: <label>*`: editable,
with no file, in the mode `vc-commit`), with `pending` the spec its next
accept sends; with `text`, the buffer's text is replaced by it in one edit,
which undo takes back. -/
def openMessageBuffer (root : System.FilePath) (label : String) (view : ViewId)
    (pending : CommitSpec) (text : Option String := none) : EditorM Unit := do
  let location := Location.local root
  let state ← editorState
  let record := state.workspaces.get commitStore location
  let id ←
    match live state record.buffer with
    | some id =>
      pure id
    | none =>
      let .ok id ← createBuffer (state.freeName (messageBufferName label)) | return
      Workspace.setBufferWorkspace id location
      discard <| id.setMajorMode commitModeName
      pure id
  if let some content := text then
    if let .ok target← id.text then
      target.replaceRange 0 (← target.byteLength) content
  let before ← editorState
  let shown ← id.display view commitName
  -- A window that had none before the display was opened for the message;
  -- one that showed another buffer was reused; one that showed the message
  -- already keeps what was recorded of it.
  let window :=
    match shown with
    | .ok shownIn =>
      let origin := (before.shownIn view).index
      match before.window? shownIn with
      | none => some { view := shownIn.index, origin }
      | some was =>
        if was.buffer == id then record.window
        else some { view := shownIn.index, origin, previous := some was.buffer.index }
    | .error _ => record.window
  discard <|
      Workspace.set commitStore location
        { record with
          buffer := some id.index, pending, window }

/-- `vc-commit` ("The commands", in the module docs), under `vc-status`'s
gate (`readOrder`): with a transient's arguments, the switches and author of
the commit the message buffer will send; an author that is not `Name
<email>` is said before anything opens. -/
def commitCommand (call : Call) : EditorM Unit := do
  let some order ← readOrder commitName call | return
  let pending := commitSpecOf .new call
  if let some why := (Request.commit pending).invalid? then
    message s!"{commitName}: {why}"
    return
  openMessageBuffer order.root order.label call.target.window.id pending

/-- The message buffer `call` was made in, its workspace's root, label and
record, as the command `name` asks it; said and `none` when the buffer is
not its workspace's kept message buffer. -/
def messageOf (call : Call) (name : String) :
    EditorM (Option (System.FilePath × String × CommitRecord)) := do
  let state ← editorState
  let buffer := call.target.window.buffer
  let notMessage := s!"{name}: {call.target.buffer.name} is not a commit message buffer"
  let some (workspace, _) := state.workspaceOf? buffer |
    message notMessage;
    return none
  let .local root := workspace.location |
    message notMessage;
    return none
  let record := state.workspaces.get commitStore workspace.location
  if live state record.buffer != some buffer then
    message notMessage
    return none
  return some (root, workspace.label, record)

/-- `vc-commit-accept` ("The commands", in the module docs). -/
def acceptCommand (call : Call) : EditorM Unit := do
  let some (root, label, record) ← messageOf call acceptName | return
  if record.committing then
    message s!"{acceptName}: a commit is running"
    return
  let text := call.target.buffer.text
  let spec := { record.pending with message := ← text.read }
  if let some why := (Request.commit spec).invalid? then
    message s!"{acceptName}: {why}"
    return
  let order : CommitOrder :=
    { root, git := ← gitProgram, label, view := call.target.window.id
      buffer := some call.target.window.buffer, revision := ← text.revision, spec }
  match ← startJob commitJob order.arguments with
  | .error refusal =>
    message s!"{acceptName}: {refusal.describe}"
  | .ok () =>
    discard <| Workspace.set commitStore (.local root) { record with committing := true }

/-- `vc-commit-abort` ("The commands", in the module docs). -/
def abortCommand (call : Call) : EditorM Unit := do
  let some (root, _, record) ← messageOf call abortName | return
  if record.committing then
    message s!"{abortName}: a commit is running"
    return
  let some buffers ← BuffersApi.buffers? | message (BuffersApi.noImplementation abortName)
  restoreLayout record.window call.target.window.buffer
  buffers.close call.target.window.buffer
  discard <|
      Workspace.set commitStore (.local root)
        { record with
          buffer := none, pending := {}, window := none }

/-- The `vc-commit` mode ("The mode", in the module docs). -/
def commitMode : Mode :=
  { name := commitModeName, locals := [("c", acceptName), ("k", abortName)] }

end Editor.VersionControl
