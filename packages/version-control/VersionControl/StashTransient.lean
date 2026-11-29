import Editor.Api
import TransientApi
import VersionControl.RemoteTransient
import VersionControl.Stash
import VersionControl.Status
import VersionControl.StatusAction

/-!
# The stash transient: `vc-stash-transient`

magit's stash transient (`magit-stash` on `z`), the seventh user of the
interface package `transient-api` (`docs/design/keymaps-and-modes.md`,
"Transients (built)"): `stashTransient`, whose suffixes start the stash job
(`VersionControl/Stash.lean`) with the interface package `vc-api`'s stash
request. The package defines it with `TransientApi.define`
(`VersionControl/Compiled.lean`), and the status buffer's mode puts it on
its leader suffix `z` (`VersionControl/Status.lean`, "The mode").

## The keys

magit's, inside the transient:

| Group | Key | Infix or command | What it does |
|---|---|---|---|
| Arguments | `- u` | `--include-untracked` | Also saves the untracked files, and removes them |
| Stash | `z` | `vc-stash-both` | Asks `Stash message: `, then saves the index and the working tree |
| | `i` | `vc-stash-index` | The same, the staged changes alone |
| | `w` | `vc-stash-worktree` | The same, both, keeping the index (git's `--keep-index`) |
| Use | `a` | `vc-stash-apply` | Applies the stash of the cursor's row, and keeps it |
| | `p` | `vc-stash-pop` | Applies the stash of the cursor's row, and drops it |
| | `k` | `vc-stash-drop` | Asks `Drop stash@{<i>}? (y or n) `, then drops it |

Each suffix is handed the switches chosen as its arguments
(`TransientApi.Chosen.switchOn`).

## The commands

Each is gated as the fetch, pull and push transients' are (`remoteGate`): a
buffer with no workspace, or a workspace that cannot run commands, says so
and starts nothing. Each reads the workspace's status record: its files
and whether `HEAD` was found unborn, as the last reads read them, and its
stashes, as the last recent read read them.

- **`vc-stash-both`**, **`vc-stash-index`** and **`vc-stash-worktree`**:
  the spec (`StashSpec`) is the suffix's scope, with `includeUntracked` when
  `--include-untracked` is chosen. Before anything starts, each of these is
  said, and nothing starts: the request refused before anything runs
  (`Request.invalid?`, an index-only save with untracked files),
  `<command>: an index-only stash takes no untracked files`; an unborn
  record, `<command>: <label> has no commit yet`; and a record with
  nothing to save (`StashView.nothingToSave?`), `<command>: no local
  changes to save`, or for an index-only save with nothing staged
  `<command>: no staged changes to save`. Otherwise the prompt `Stash
  message: ` opens, continuing with `vc-stash-message`
  (`stashMessageName`), which carries the spec: the answer, trimmed, is the
  message, and an empty one the system's own. Done: `stashed the index and
  the working tree`, `stashed the index` or `stashed the working tree`,
  each with `, untracked files too` when asked (`StashView.savedSaid`).
- **`vc-stash-apply`**, **`vc-stash-pop`** and **`vc-stash-drop`** act on
  the stash of the cursor's row when asked in the kept status buffer
  (`StatusTree.Node.stash`), named by its place and its id; anywhere else
  they say `<command>: no stash on this line` and start nothing. An apply
  and a pop start the job at once: done `applied stash@{<i>}`, `popped
  stash@{<i>}`. A drop asks `Drop stash@{<i>}? (y or n) `, continuing with
  `vc-stash-drop-confirm` (`stashDropConfirmName`), which carries the order:
  a yes (`StatusAction.confirms`) starts the drop, done `dropped
  stash@{<i>}`; anything else says `vc-stash-drop: nothing dropped` and
  starts nothing.

Pinned by `VersionControlTest.stashTransientChecks` on the models, the
status buffer's driver with `transient-api`'s fake; what git does of each
request is the version-control contract's over real git.
-/

namespace Editor.VersionControl

open TransientApi

/-- The name of the command that saves the index and the working tree. -/
def stashBothName : String :=
  "vc-stash-both"

/-- The name of the command that saves the staged changes alone. -/
def stashIndexName : String :=
  "vc-stash-index"

/-- The name of the command that saves both, keeping the index. -/
def stashWorktreeName : String :=
  "vc-stash-worktree"

/-- The name of the command that applies the stash of the cursor's row. -/
def stashApplyName : String :=
  "vc-stash-apply"

/-- The name of the command that pops the stash of the cursor's row. -/
def stashPopName : String :=
  "vc-stash-pop"

/-- The name of the command that drops the stash of the cursor's row. -/
def stashDropName : String :=
  "vc-stash-drop"

/-- The name of the continuation of the message prompt of a save. -/
def stashMessageName : String :=
  "vc-stash-message"

/-- The name of the continuation of the question a drop asks. -/
def stashDropConfirmName : String :=
  "vc-stash-drop-confirm"

/-- The switch that saves the untracked files too. -/
def includeUntrackedArgument : String :=
  "--include-untracked"

/-- The stash transient ("The keys", in the module docs). -/
def stashTransient : Transient :=
  { name := stashTransientName, title := "Stash"
    groups :=
      #[{ title := "Arguments"
          infixes :=
            #[{ key := "- u", description := "Also save untracked files"
                argument := includeUntrackedArgument, kind := .switch }] },
        { title := "Stash"
          suffixes :=
            #[{ key := "z", description := "both", command := stashBothName },
              { key := "i", description := "index", command := stashIndexName },
              { key := "w", description := "worktree", command := stashWorktreeName }] },
        { title := "Use"
          suffixes :=
            #[{ key := "a", description := "apply", command := stashApplyName },
              { key := "p", description := "pop", command := stashPopName },
              { key := "k", description := "drop", command := stashDropName }] }] }

/-! ## The pure helpers -/

namespace StashView

/-- Why a save as `spec` of a repository whose files are `files` has nothing
to save, if it has none: no file with a staged or an unstaged change, nor
a conflict, and no untracked file asked for; for an index-only save,
nothing staged. -/
def nothingToSave? (spec : StashSpec) (files : Array FileStatus) : Option String :=
  let staged :=
    files.any fun file => file.state matches .changed (some _) _ | .renamed .. | .conflicted _
  let unstaged :=
    files.any fun file =>
      file.state matches .changed _ (some _) | .renamed _ (some _) | .conflicted _
  let untracked := spec.includeUntracked && files.any (·.state == .untracked)
  if !staged && !unstaged && !untracked then some "no local changes to save"
  else if spec.scope == .index && !staged then some "no staged changes to save" else none

/-- What a save as `spec` says once done. -/
def savedSaid (spec : StashSpec) : String :=
  let what :=
    match spec.scope with
    | .both => "stashed the index and the working tree"
    | .index => "stashed the index"
    | .worktree => "stashed the working tree"
  if spec.includeUntracked then s!"{what}, untracked files too" else what

end StashView

/-- The command that speaks for a save of `scope`. -/
def StashScope.commandName : StashScope → String
  | .both => stashBothName
  | .index => stashIndexName
  | .worktree => stashWorktreeName

/-! ## The commands -/

/-- `vc-stash-both`, `vc-stash-index` or `vc-stash-worktree`, by `scope`
("The commands", in the module docs). -/
def stashSaveWith (scope : StashScope) (call : Call) : EditorM Unit := do
  let name := scope.commandName
  let some (order, record) ← remoteGate name call | return
  let spec : StashSpec :=
    { scope, includeUntracked := Chosen.switchOn call includeUntrackedArgument }
  if let some why := (Request.stash (.save spec)).invalid? then
    message s!"{name}: {why}"
    return
  if record.unborn then
    message s!"{name}: {order.label} has no commit yet"
    return
  if let some why := StashView.nothingToSave? spec record.files then
    message s!"{name}: {why}"
    return
  if let .error refusal←
      prompt "Stash message: "
        { command := stashMessageName
          arguments := ((Request.stash (.save spec)).stashArguments.getD []) } then
    message s!"{name}: {refusal.describe}"

/-- `vc-stash-both` ("The commands", in the module docs). -/
def stashBothCommand (call : Call) : EditorM Unit :=
  stashSaveWith .both call

/-- `vc-stash-index` ("The commands", in the module docs). -/
def stashIndexCommand (call : Call) : EditorM Unit :=
  stashSaveWith .index call

/-- `vc-stash-worktree` ("The commands", in the module docs). -/
def stashWorktreeCommand (call : Call) : EditorM Unit :=
  stashSaveWith .worktree call

/-- `vc-stash-message`, the message prompt's continuation: its answer, then
the save's spec ("The commands", in the module docs). -/
def stashMessageCommand (call : Call) : EditorM Unit := do
  let .str answer :: rest := call.arguments | return
  let some (.stash (.save spec)) := Request.stashSplit? rest | return
  let name := spec.scope.commandName
  let some (order, _) ← remoteGate name call | return
  let spec := { spec with message := answer.trimAscii.toString }
  startStash name
      { read := order, request := .stash (.save spec), name, done := StashView.savedSaid spec }

/-- The stash of the cursor's row of the kept status buffer `call` is asked
in, for the command `name`, with the workspace's read; said and `none`
anywhere else. -/
def stashOnRow (name : String) (call : Call) : EditorM (Option (ReadOrder × StashRef)) := do
  let some (order, record) ← remoteGate name call | return none
  if kept (← editorState) record == some call.target.window.buffer then
    if let some (.stash index entry) := ← cursorNode call order record then
      return some (order, { index, id := entry.id })
  message s!"{name}: no stash on this line"
  return none

/-- `vc-stash-apply` ("The commands", in the module docs). -/
def stashApplyCommand (call : Call) : EditorM Unit := do
  let some (order, stash) ← stashOnRow stashApplyName call | return
  startStash stashApplyName
      { read := order, request := .stash (.apply stash), name := stashApplyName
        done := s!"applied stash@\{{stash.index}}" }

/-- `vc-stash-pop` ("The commands", in the module docs). -/
def stashPopCommand (call : Call) : EditorM Unit := do
  let some (order, stash) ← stashOnRow stashPopName call | return
  startStash stashPopName
      { read := order, request := .stash (.pop stash), name := stashPopName
        done := s!"popped stash@\{{stash.index}}" }

/-- `vc-stash-drop` ("The commands", in the module docs): asks first. -/
def stashDropCommand (call : Call) : EditorM Unit := do
  let some (order, stash) ← stashOnRow stashDropName call | return
  let drop : StashOrder :=
    { read := order, request := .stash (.drop stash), name := stashDropName
      done := s!"dropped stash@\{{stash.index}}" }
  if let .error refusal←
      prompt s!"Drop stash@\{{stash.index}}? (y or n) "
        { command := stashDropConfirmName, arguments := drop.arguments } then
    message s!"{stashDropName}: {refusal.describe}"

/-- `vc-stash-drop-confirm`, the drop question's continuation: its answer,
then the order. A yes starts the drop; anything else drops nothing, and
says so. -/
def stashDropConfirmCommand (call : Call) : EditorM Unit := do
  let .str answer :: rest := call.arguments | return
  let some order := StashOrder.ofArguments? rest | return
  if StatusAction.confirms answer then
    startStash order.name order
  else
    message s!"{stashDropName}: nothing dropped"

end Editor.VersionControl
