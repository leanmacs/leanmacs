import Editor.Extension
import Editor.Fold
import Editor.Jumps
import Editor.Mode

/-!
# Folding and unfolding a buffer's sections

A buffer's foldable ranges are its owner's data (`Buffer.folds`,
`Editor/Fold.lean`); this module folds and unfolds them from the keyboard
(`docs/design/text-and-display.md`, "Folds, as built"). The core holds
every decision and declares the names; the package `fold-commands`
registers them (`Folds.setup`), as `link-commands` registers the link
commands. Leaving the package out leaves folding from the keyboard out:
folds are still drawn, and still honoured by motion.

- **The folds mode** (`mode`, named `Folds.modeName`) fills `toggle` with
  `fold-toggle`. Its keymaps go after the links mode's and before a
  buffer's minor and major modes' in a buffer with any foldable range
  (`Config.Registry.activeMaps`), so on a foldable range toggling a fold
  takes precedence over the mode's own `toggle`. A buffer with no foldable
  range, such as `version-control`'s status buffer, keeps its own
  `toggle`; acp's conversation declares each tool call a foldable range,
  so its calls are toggled here.
- **Opening and closing** act on the ranges whose covered rows hold the
  cursor's row (`Editor/Fold.lean`, "Which range open, close and toggle
  act on"):

  | Command | Name | Acts on | Nothing to do |
  |---|---|---|---|
  | `toggle` | `fold-toggle` | `Fold.toggleTarget`: an open if one is folded, else a close | n/a |
  | `openAt` | `fold-open` | `Fold.openTarget`: the outermost folded one | every one unfolded: nothing changes, nothing said |
  | `closeAt` | `fold-close` | `Fold.closeTarget`: the innermost unfolded one outside the outermost folded one | the outermost folded: nothing changes, nothing said |
  | `openAll` | `fold-open-all` | every range of the buffer | in a buffer with none: `fold-open-all: no fold in the buffer` |
  | `closeAll` | `fold-close-all` | every range of the buffer | in a buffer with none: `fold-close-all: no fold in the buffer` |

  An unfold leaves the cursor where it is. A fold puts it at the start of
  the range folded (`Jumps.placeCursor`), so it is on the placeholder;
  `fold-close-all` puts it at the start of the shown fold that then holds
  its row, the outermost, and leaves it where it is when none does. A
  count is ignored. None touches the text, so its content and revision
  stay as they were.
- **Off every foldable range** `fold-toggle` runs the command the buffer's
  own modes fill `toggle` with (`RegistryRequest.roleCommand`, which never
  asks the folds mode), inside itself, with the same call, guarded against
  calling itself; with none it says `fold-toggle: no fold at the cursor`.
  This is `link-follow`'s fall-through (`Editor/Links.lean`). `fold-open`
  and `fold-close` do not fall through: they say `fold-open: no fold at the
  cursor` (or `fold-close: ...`).
- **A scheme binds the names** (`names`): the Vim scheme puts `z a`, `z o`,
  `z c`, `z R` and `z M` on them in `Vim.Default.foldCommands`, so they
  answer in every buffer, not only where the folds mode is; `toggle` alone
  is a role, the folds mode's.

## Where an addition goes

| Addition | Where |
|---|---|
| A new command over folds | A name and a command here, added to `names` and registered in `setup`, and a check in `ModelTest.foldOpenCloseChecks`; a scheme binds the name (the Vim scheme in `Vim.Default.foldCommands`); a role (`Editor/Role.lean`) and an entry in `mode` only for an action that recurs in unrelated modes |
| A new lookup over foldable ranges | `Editor/Fold.lean` |

Pinned by `ModelTest.foldToggleChecks`, `ModelTest.foldOpenCloseChecks` and
`ModelTest.foldRegenerateChecks`,
and the package's registrations by `FoldCommandsTest.foldCommandsChecks`.
-/

namespace Editor.Folds

/-- The name `toggle` is registered under. -/
def toggleName : String :=
  "fold-toggle"

/-- The name `openAt` is registered under. -/
def openName : String :=
  "fold-open"

/-- The name `closeAt` is registered under. -/
def closeName : String :=
  "fold-close"

/-- The name `openAll` is registered under. -/
def openAllName : String :=
  "fold-open-all"

/-- The name `closeAll` is registered under. -/
def closeAllName : String :=
  "fold-close-all"

/-- The names of the fold commands, in the order `setup` registers them: what
a scheme binds (the Vim scheme's `Vim.Default.foldCommands`). -/
def names : List String :=
  [toggleName, openName, closeName, openAllName, closeAllName]

/-- The folds mode: it fills `toggle` with `fold-toggle`, and its keymaps go
after the links mode's in a buffer with foldable ranges
(`Config.Registry.activeMaps`). -/
def mode : Mode :=
  { name := modeName
    roles := [(Role.toggle, toggleName)]
    roleDescs := [(Role.toggle, "Fold or unfold the section")] }

/-- The foldable ranges of the call's buffer with their rows, and the row of
the cursor's head; `none` with no cursor. -/
def atCursor (call : Call) : EditorM (Option (Array Fold.Covered × Nat)) := do
  let selection ← call.target.selection
  let some range := selection.ranges[selection.primary]? | return none
  let buffer := call.target.buffer
  let covered ← call.target.window.buffer.foldsCovered
  let row ← Fold.rowOf buffer.text (← buffer.text.byteLength) range.head
  return some (covered, row)

/-- Puts the cursor of the call's window at the start of `row`, where a
fold starting there shows its placeholder. -/
def placeAtRow (call : Call) (row : Nat) : EditorM Unit := do
  Jumps.placeCursor call.target.window.id (← call.target.buffer.text.offsetOf ⟨row, 0⟩)

/-- Folds the range `key` of `covered` in the call's buffer and puts the
cursor at its start ("Opening and closing", in the module docs). -/
def foldKey (call : Call) (covered : Array Fold.Covered) (key : String) : EditorM Unit := do
  discard <| call.target.window.buffer.setFolded key true
  if let some (_, first, _) := covered.find? (·.1.key == key) then
    placeAtRow call first

/-- `fold-toggle`: folds or unfolds the range under the cursor, or, off
every foldable range, runs the command the buffer's own modes fill `toggle`
with ("Opening and closing" and "Off every foldable range", in the module
docs). -/
def toggle (call : Call) : EditorM Unit := do
  let some (covered, row) ← atCursor call | return
  let buffer := call.target.buffer
  match Fold.toggleTarget covered row with
  | some (key, true) =>
    foldKey call covered key
  | some (key, false) =>
    discard <| call.target.window.buffer.setFolded key false
  | none =>
    match ← RegistryRequest.ask (.roleCommand buffer.major buffer.minors Role.toggle) with
    | some name =>
      -- A mode of the buffer's own that names this command would run it
      -- again for ever.
      if name == toggleName then
        message s!"{toggleName}: no fold at the cursor"
      else
        discard <| runCommand name call
    | none =>
      message s!"{toggleName}: no fold at the cursor"

/-- `fold-open`: unfolds the outermost folded range under the cursor
(`Fold.openTarget`), the cursor staying; with every range there unfolded it
does nothing ("Opening and closing", in the module docs). -/
def openAt (call : Call) : EditorM Unit := do
  let some (covered, row) ← atCursor call | return
  if (Fold.covering covered row).isEmpty then
    message s!"{openName}: no fold at the cursor"
  else if let some key := Fold.openTarget covered row then
    discard <| call.target.window.buffer.setFolded key false

/-- `fold-close`: folds the range `Fold.closeTarget` names under the cursor
and puts the cursor at its start; with the outermost range there folded it
does nothing ("Opening and closing", in the module docs). -/
def closeAt (call : Call) : EditorM Unit := do
  let some (covered, row) ← atCursor call | return
  if (Fold.covering covered row).isEmpty then
    message s!"{closeName}: no fold at the cursor"
  else if let some key := Fold.closeTarget covered row then
    foldKey call covered key

/-- Sets every range of the call's buffer folded as `folded` says, one
request a range whose state changes; says there is no fold in a buffer with
none, under the command's `name`. Answers the ranges as they were, or `none`
when there were none. -/
def setAll (call : Call) (name : String) (folded : Bool) :
    EditorM (Option (Array Fold.Covered × Nat)) := do
  let some (covered, row) ← atCursor call | return none
  if covered.isEmpty then
    message s!"{name}: no fold in the buffer"
    return none
  for (range, _) in covered do
    if range.folded != folded then
      discard <| call.target.window.buffer.setFolded range.key folded
  return some (covered, row)

/-- `fold-open-all`: unfolds every range of the buffer, the cursor
staying. -/
def openAll (call : Call) : EditorM Unit := do
  discard <| setAll call openAllName false

/-- `fold-close-all`: folds every range of the buffer, and puts the cursor
at the start of the shown fold that then holds its row, if one does. -/
def closeAll (call : Call) : EditorM Unit := do
  let some (covered, row) ← setAll call closeAllName true | return
  let shut := covered.map fun (range, first, last) => ({ range with folded := true }, first, last)
  if let some (_, first, _) := Fold.cover (Fold.shown shut) row then
    placeAtRow call first

/-- Registers the fold commands and the folds mode, under the names the core
declares (`names`, in that order): the package `fold-commands`'s `setup`,
and the core's tests'. -/
def setup : SetupM Unit := do
  commandWith toggleName toggle
  commandWith openName openAt
  commandWith closeName closeAt
  commandWith openAllName openAll
  commandWith closeAllName closeAll
  defineMode mode

end Editor.Folds
