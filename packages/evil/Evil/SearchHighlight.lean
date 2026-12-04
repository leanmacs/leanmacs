import Editor.Api
import Editor.Command.Call
import Editor.Command.Registry

/-!
# Evil's search highlight commands

Vim's `'hlsearch'` and `:nohlsearch` (`docs/design/keymaps-and-modes.md`,
"Motions as built"): whether the loop draws the last search's matches is
the core's rule (`Editor/State.lean`, "The search highlight";
`Editor/Loop.lean`, "Decorations"). These commands set its state.

- **`search-highlight-mode`** (`searchHighlightModeCommand`) chooses the
  highlight: a leading `true` or `false` argument chooses it on or off, and
  none toggles what is in effect (`searchHighlightOn`), as
  `auto-reload-mode` does. Choosing clears the hidden state, as setting
  Vim's `'hlsearch'` does. It says nothing, as Vim's `:set` does not. The
  ex names `hlsearch` (on) and `hlsearch!` (toggle) run it
  (`Evil/Compiled.lean`).
- **`hide-search-highlight`** (`hideSearchHighlightCommand`) hides the
  matches until the next kept search, Vim's `:nohlsearch`, and leaves the
  choice as it was. It says nothing. Every spelling from `noh` to
  `nohlsearch` runs it.
- **A search shows the matches again** by being kept (`setLastSearch`):
  `/`, `?`, `n`, `N`, `*` and `#`, alone or under an operator, also when
  they fail, as Vim's `do_search` resets `no_hlsearch` before it looks. A
  cancelled `/` and a `*` with no word hand back no search, and so keep
  them hidden, as in Vim.

Pinned by `EvilTest.evilSearchHighlightChecks`.
-/

namespace Editor.Evil

/-- Whether the search highlight is in effect: a command's choice, read
from the state, or else config's setting, asked of the registry. -/
def searchHighlightOn : EditorM Bool := do
  return (← editorState).searchHighlight.getD (← RegistryRequest.ask .searchHighlight)

/-- The name `searchHighlightModeCommand` is registered under. -/
def searchHighlightModeName : String :=
  "search-highlight-mode"

/-- The name `hideSearchHighlightCommand` is registered under. -/
def hideSearchHighlightName : String :=
  "hide-search-highlight"

/-- Chooses the search highlight: a `true` or `false` first argument
chooses it on or off; with none it toggles what is in effect. It says
nothing. -/
def searchHighlightModeCommand (call : Call) : EditorM Unit := do
  let on ←
    match call.arguments with
    | .bool on :: _ =>
      pure on
    | _ =>
      do
        let current ← searchHighlightOn
        pure !current
  chooseSearchHighlight on

/-- Hides the last search's matches until the next kept search, Vim's
`:nohlsearch`. It says nothing. -/
def hideSearchHighlightCommand (_ : Call) : EditorM Unit :=
  hideSearchHighlight

end Editor.Evil
