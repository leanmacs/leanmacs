import Editor.Api
import Editor.Command.Call
import Editor.Command.Registry

/-!
# Evil's search case commands

Vim's `'ignorecase'` and `'smartcase'` (`docs/design/keymaps-and-modes.md`,
"Motions as built"): how a search folds case is the core's rule
(`Editor/State.lean`, "The search's case"; the text port's `SearchCase`,
`Editor/Text.lean`, "Search"). These commands set its state.

- **`ignore-case-mode`** (`ignoreCaseModeCommand`) chooses `ignorecase`: a
  leading `true` or `false` argument chooses it on or off, and none toggles
  what is in effect (`ignoreCaseOn`), as `search-highlight-mode` does. It
  says nothing, as Vim's `:set` does not. The ex names `ignorecase` (on),
  `noignorecase` (off) and `ignorecase!` (toggle) run it
  (`Evil/Compiled.lean`).
- **`smart-case-mode`** (`smartCaseModeCommand`) chooses `smartcase` the
  same way; the ex names `smartcase`, `nosmartcase` and `smartcase!` run
  it. `smartcase` does nothing without `ignorecase`, as in Vim.
- **The searches read them when they run** (`searchCaseOf`,
  `Evil/Motions.lean`), so `n` after a change of setting folds by the new
  one.

Pinned by `EvilTest.evilSearchOptionsChecks`.
-/

namespace Editor.Evil

/-- Whether `ignorecase` is in effect: a command's choice, read from the
state, or else config's setting, asked of the registry. -/
def ignoreCaseOn : EditorM Bool := do
  return (← editorState).ignoreCase.getD (← RegistryRequest.ask .searchCase).ignoreCase

/-- Whether `smartcase` is in effect: a command's choice, read from the
state, or else config's setting, asked of the registry. -/
def smartCaseOn : EditorM Bool := do
  return (← editorState).smartCase.getD (← RegistryRequest.ask .searchCase).smartCase

/-- The name `ignoreCaseModeCommand` is registered under. -/
def ignoreCaseModeName : String :=
  "ignore-case-mode"

/-- The name `smartCaseModeCommand` is registered under. -/
def smartCaseModeName : String :=
  "smart-case-mode"

/-- What a call's first argument chooses: `true` or `false`, and with none
the opposite of `current`, a toggle. -/
def chosenOrToggled (call : Call) (current : EditorM Bool) : EditorM Bool := do
  match call.arguments with
  | .bool on :: _ =>
    pure on
  | _ =>
    return !(← current)

/-- Chooses `ignorecase`: a `true` or `false` first argument chooses it on
or off; with none it toggles what is in effect. It says nothing. -/
def ignoreCaseModeCommand (call : Call) : EditorM Unit := do
  chooseIgnoreCase (← chosenOrToggled call ignoreCaseOn)

/-- Chooses `smartcase`: a `true` or `false` first argument chooses it on
or off; with none it toggles what is in effect. It says nothing. -/
def smartCaseModeCommand (call : Call) : EditorM Unit := do
  chooseSmartCase (← chosenOrToggled call smartCaseOn)

end Editor.Evil
