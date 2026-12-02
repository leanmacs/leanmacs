import Editor.Api
import Editor.Command.Call
import TransientApi
import VersionControl.Commit
import VersionControl.Git
import VersionControl.Status

/-!
# The commit transient: `vc-commit-transient`

magit's commit transient (`magit-commit`, on `c`), the second user of the
interface package `transient-api` (`docs/design/keymaps-and-modes.md`,
"Transients (built)"): `commitTransient`, a transient named
`vc-commit-transient` whose switches and option are the commit request's
(`CommitSpec`, the interface package `vc-api`'s), and whose suffixes make
each kind of commit. The package defines it with `TransientApi.define`
(`VersionControl/Compiled.lean`), and the status buffer's mode puts it on its
leader suffix `c` (`VersionControl/Status.lean`, "The mode").

## The keys

magit's, each inside the transient:

| Group | Key | Infix or command | What it does |
|---|---|---|---|
| Arguments | `- a` | `--all` | Stages every tracked path as the working tree has it first |
| Arguments | `- e` | `--allow-empty` | Lifts the refusal of a tree equal to its base's |
| Arguments | `- n` | `--no-verify` | Skips the pre-commit hook |
| Arguments | `- s` | `--signoff` | Appends `Signed-off-by:` with the committer |
| Arguments | `- A` | `--author=` | The author, `Name <email>`, asked for |
| Create | `c` | `vc-commit` | Opens the message buffer; its accept commits the index |
| Edit HEAD | `e` | `vc-commit-extend` | Amends `HEAD` with the index, its message kept, at once |
| Edit HEAD | `w` | `vc-commit-reword` | Opens the message buffer filled with `HEAD`'s message; its accept rewords `HEAD`, its tree kept |
| Edit HEAD | `a` | `vc-commit-amend` | Opens the message buffer filled with `HEAD`'s message; its accept amends `HEAD` with the index |
| Edit | `f` | `vc-commit-fixup` | Commits the index as `fixup! ` and a target's subject |
| Edit | `s` | `vc-commit-squash` | Commits the index as `squash! ` and a target's subject |

Each suffix is handed the switches and option chosen as its arguments
(`TransientApi.Chosen`), and reads them with `commitSpecOf`.

## The commands

Each is gated as `vc-status` is (`readOrder`): a buffer with no workspace,
or a workspace that cannot run commands, says so and starts nothing. An
author that is not `Name <email>` is said (`Request.invalid?`) before
anything starts, and so is a commit in flight (`<command>: a commit is
running`).

- **`vc-commit-amend`** and **`vc-commit-reword`**: on a workspace whose
  status record says `HEAD` is unborn (the status buffer's recent read
  found no commit) they say `<command>: <label> has no commit yet` and
  start no job. Otherwise the keyed job `vc-commit-message-read`
  (`commitMessageJob`, keyed by the workspace) asks for `HEAD`'s full
  message (`fullMessage "HEAD"`), through an implementation that is a
  parameter, git's by default (`commitMessageWork`), with the spec chosen
  (`MessageOrder`). What it comes to (`messageRead`): the message buffer
  opened and focused, its text `HEAD`'s message, subject and body, in one
  edit, then its help block (`VersionControl/Commit.lean`, "The help
  block"), and the amend or reword spec pending, which its accept sends;
  or the refusal said. Extend, fixup and squash open no buffer, so they
  write no help block.
- **`vc-commit-extend`**: the unborn refusal; otherwise the commit job at
  once, with no message buffer (`CommitOrder.buffer` none) and the extend
  spec, the record's commit in flight set.
- **`vc-commit-fixup`** and **`vc-commit-squash`**: the unborn refusal; the
  target is the commit of the cursor's row when the command is asked in the
  workspace's kept status buffer and that row is a commit of any commit
  section (Unpulled, Unpushed or Recent commits); then the commit job at
  once. Otherwise the prompt `Fixup: ` or
  `Squash: `, its candidates the record's recent commits as their rows
  (`<id8> <subject>`), its continuation `vc-commit-fixup-pick` carrying the
  kind and the transient's arguments; with no recent commits it says so and
  asks nothing.
- **`vc-commit-fixup-pick`**, the prompt's continuation: the answer's first
  word is the full id of the recent commit whose id it begins, or else a
  revision as it is (a dashed one refused by `Request.invalid?`); an empty
  answer is said and runs nothing; then the commit job.

What a commit made says, and a refusal, is the message buffer's
(`committed`, `VersionControl/Commit.lean`).

Pinned by `VersionControlTest.commitTransientChecks` on the models, the
status buffer's driver with `transient-api`'s fake; what git does of each
spec is the version-control contract's over real git.
-/

namespace Editor.VersionControl

open TransientApi

/-- The name of the command that opens the message buffer filled with
`HEAD`'s message to amend it. -/
def amendName : String :=
  "vc-commit-amend"

/-- The name of the command that opens the message buffer filled with
`HEAD`'s message to reword it. -/
def rewordName : String :=
  "vc-commit-reword"

/-- The name of the command that amends `HEAD` with the index at once,
keeping its message. -/
def extendName : String :=
  "vc-commit-extend"

/-- The name of the command that commits a fixup of a target. -/
def fixupName : String :=
  "vc-commit-fixup"

/-- The name of the command that commits a squash of a target. -/
def squashName : String :=
  "vc-commit-squash"

/-- The name of the fixup and squash prompt's continuation. -/
def fixupPickName : String :=
  "vc-commit-fixup-pick"

/-- The name of the job that reads `HEAD`'s message for an amend or a
reword. -/
def commitMessageJob : String :=
  "vc-commit-message-read"

/-- The commit transient ("The keys", in the module docs). -/
def commitTransient : Transient :=
  { name := commitTransientName, title := "Commit"
    groups :=
      #[{ title := "Arguments"
          infixes :=
            #[{ key := "- a", description := "Stage all modified and deleted files"
                argument := "--all", kind := .switch },
              { key := "- e", description := "Allow empty commit", argument := "--allow-empty"
                kind := .switch },
              { key := "- n", description := "Disable hooks", argument := "--no-verify"
                kind := .switch },
              { key := "- s", description := "Add Signed-off-by line", argument := "--signoff"
                kind := .switch },
              { key := "- A", description := "Author", argument := "--author=",
                kind := .option }] },
        { title := "Create"
          suffixes := #[{ key := "c", description := "Commit", command := commitName }] },
        { title := "Edit HEAD"
          suffixes :=
            #[{ key := "e", description := "Extend", command := extendName },
              { key := "w", description := "Reword", command := rewordName },
              { key := "a", description := "Amend", command := amendName }] },
        { title := "Edit"
          suffixes :=
            #[{ key := "f", description := "Fixup", command := fixupName },
              { key := "s", description := "Squash", command := squashName }] }] }

/-! ## The orders -/

/-- What the read of `HEAD`'s message is started with: the workspace's read,
less its `shows`, and the amend or reword spec chosen. -/
structure MessageOrder where
  /-- The workspace's read, whose `shows` is off. -/
  read : ReadOrder
  /-- The spec chosen, an amend's or a reword's. -/
  spec : CommitSpec
  deriving DecidableEq, Repr

/-- The order as the arguments a job is started with: the read's first four,
then the spec's. -/
def MessageOrder.arguments (order : MessageOrder) : List Argument :=
  order.read.arguments.take 4 ++ order.spec.arguments

/-- The order `arguments` are, if they are one (`MessageOrder.arguments`). -/
def MessageOrder.ofArguments? : List Argument → Option MessageOrder
  | .str root :: .str git :: .str label :: .nat view :: rest =>
    match CommitSpec.split? rest with
    | some (spec, []) => some { read := { root, git, label, view := ⟨view⟩, shows := false }, spec }
    | _ => none
  | _ => none

/-! ## The commands -/

/-- The workspace's read and its status and commit records, as the command
`name` asks them of `call` ("The commands", in the module docs): `none`,
said, when the buffer has no workspace or its location cannot run commands,
when `HEAD` is unborn and `amending`, or when a commit is in flight. -/
def commitGate (name : String) (call : Call) (amending : Bool := true) :
    EditorM (Option (ReadOrder × StatusRecord × CommitRecord)) := do
  let some order ← readOrder name call | return none
  let location := Location.local order.root
  let state ← editorState
  let status := state.workspaces.get statusStore location
  let record := state.workspaces.get commitStore location
  if amending && status.unborn then
    message s!"{name}: {order.label} has no commit yet"
    return none
  if record.committing then
    message s!"{name}: a commit is running"
    return none
  return some ({ order with shows := false }, status, record)

/-- Starts the commit of `spec` in `order`'s workspace at once, with no
message buffer, its commit in flight set; an invalid spec or a refused start
is said as `name`'s. -/
def startCommit (name : String) (order : ReadOrder) (record : CommitRecord) (spec : CommitSpec) :
    EditorM Unit := do
  if let some why := (Request.commit spec).invalid? then
    message s!"{name}: {why}"
    return
  let commit : CommitOrder :=
    { root := order.root, git := order.git, label := order.label, view := order.view, spec }
  match ← startJob commitJob commit.arguments with
  | .error refusal =>
    message s!"{name}: {refusal.describe}"
  | .ok () =>
    discard <| Workspace.set commitStore (.local order.root) { record with committing := true }

/-- The command a finished read of `HEAD`'s message hands the loop ("The
commands", in the module docs): the message buffer opened with that message
and the order's spec pending, or the refusal said. -/
def messageRead (order : MessageOrder) (reply : Except Error String) : EditorM Unit := do
  let name := if order.spec.kind == .reword then rewordName else amendName
  match reply with
  | .error error =>
    message s!"{name}: {error.describe}"
  | .ok text =>
    openMessageBuffer order.read.root order.read.label order.read.view order.spec (some text)

/-- The job that reads `HEAD`'s message: asks the implementation `connect`
makes of its order's repository for it, and finishes with what it comes to
(`messageRead`). Its implementation is a parameter, git's by default. It
fails only for arguments that are not a message order. -/
def commitMessageWork (connect : String → System.FilePath → Handler := Git.handler)
    (arguments : List Argument) : Work := fun _ => do
  let some order :=
    MessageOrder.ofArguments?
      arguments | throw s!"{commitMessageJob}: its arguments are not a message order"
  return messageRead order
      (← Program.runM (connect order.read.git order.read.root) (fullMessage "HEAD"))

/-- `vc-commit-amend` or `vc-commit-reword`, as `kind` says ("The commands",
in the module docs). -/
def editMessageCommand (kind : CommitKind) (call : Call) : EditorM Unit := do
  let name := if kind == .reword then rewordName else amendName
  let some (order, _, _) ← commitGate name call | return
  let spec := commitSpecOf kind call
  if let some why := (Request.commit spec).invalid? then
    message s!"{name}: {why}"
    return
  let asked : MessageOrder := { read := order, spec }
  if let .error refusal←
      startJob commitMessageJob asked.arguments (key :=
        some s!"{commitMessageJob} {(Location.local order.root).describe}") then
    message s!"{name}: {refusal.describe}"

/-- `vc-commit-amend` ("The commands", in the module docs). -/
def amendCommand (call : Call) : EditorM Unit :=
  editMessageCommand .amend call

/-- `vc-commit-reword` ("The commands", in the module docs). -/
def rewordCommand (call : Call) : EditorM Unit :=
  editMessageCommand .reword call

/-- `vc-commit-extend` ("The commands", in the module docs). -/
def extendCommand (call : Call) : EditorM Unit := do
  let some (order, _, record) ← commitGate extendName call | return
  startCommit extendName order record (commitSpecOf .extend call)

/-- The rows the fixup and squash prompt offers: each recent commit's, as
the status buffer draws it, `<id8> <subject>`. -/
def recentRows (record : StatusRecord) : Array String :=
  record.recent.map fun entry => s!"{shortId entry.id} {entry.authored.subject}"

/-- The kind of a fixup or a squash of `target`, by `squash`. -/
def targetedKind (squash : Bool) (target : String) : CommitKind :=
  if squash then .squash target else .fixup target

/-- `vc-commit-fixup` or `vc-commit-squash`, by `squash` ("The commands", in
the module docs). -/
def targetedCommand (squash : Bool) (call : Call) : EditorM Unit := do
  let name := if squash then squashName else fixupName
  let some (order, status, record) ← commitGate name call | return
  let onRow ←
    if kept (← editorState) status == some call.target.window.buffer then
      match ← cursorNode call order status with
      | some (.commit _ _ entry) =>
        pure (some entry.id)
      | _ =>
        pure none
    else
      pure none
  match onRow with
  | some target =>
    startCommit name order record (commitSpecOf (targetedKind squash target) call)
  | none =>
    if status.recent.isEmpty then
      message s!"{name}: no recent commit to pick"
      return
    let label := if squash then "Squash: " else "Fixup: "
    let continuation : Invocation :=
      { command := fixupPickName
        arguments := .str (if squash then "squash" else "fixup") :: call.arguments }
    if let .error refusal←
        prompt label continuation (sources :=
          [.given (.ofTexts name "commit" (recentRows status))]) then
      message s!"{name}: {refusal.describe}"

/-- `vc-commit-fixup` ("The commands", in the module docs). -/
def fixupCommand (call : Call) : EditorM Unit :=
  targetedCommand false call

/-- `vc-commit-squash` ("The commands", in the module docs). -/
def squashCommand (call : Call) : EditorM Unit :=
  targetedCommand true call

/-- `vc-commit-fixup-pick`, the fixup and squash prompt's continuation: its
answer, the kind, then the transient's arguments ("The commands", in the
module docs). -/
def fixupPickCommand (call : Call) : EditorM Unit := do
  let .str answer :: .str kind :: rest := call.arguments | return
  let squash := kind == "squash"
  let name := if squash then squashName else fixupName
  let some (order, status, record) ← commitGate name call | return
  let word := ((answer.trimAscii.toString.splitOn " ").headD "").trimAscii.toString
  if word.isEmpty then
    message s!"{name}: nothing picked"
    return
  let target := ((status.recent.find? (·.id.startsWith word)).map (·.id)).getD word
  startCommit name order record
      (commitSpecOf (targetedKind squash target) { call with arguments := rest })

end Editor.VersionControl
