import Editor.Api
import Editor.Config.Packages
import Editor.InputScheme
import Editor.InputScheme.Test
import Editor.Invocation
import Editor.Keymap
import Editor.Loop.Driver
import Editor.Role
import Editor.State
import Editor.Test.Driver
import Editor.Test.Keys
import Editor.Test.Loop
import Editor.Test.Models
import EvilApi
import Repl.Compiled

/-!
# The test scheme under the Vim scheme's name, over a REPL buffer

What the REPL mode's key checks (`ReplTest.modeChecks`) run on: a driver of
the loop over the editor's models whose one window shows a buffer in the
mode `repl`, its keymaps made from `Repl.package`'s registered mode, as a
host's registry holds it, for a scheme whose bindings are the test
scheme's; and the send keys' checks (`ReplTest.sendModeChecks`), the same
over a buffer with the minor mode `repl-source` (`sourceDriver`).

- **`vimNamed`**: the test scheme under the Vim scheme's name
  (`EvilApi.schemeName`), so the mode's keymaps bind the keys it tunes for
  Vim, with Vim's role keys `j` and `k` for `next-item` and
  `previous-item`, so a mode that filled those roles would take `j` and
  `k`. How the real Vim scheme treats a tuned key is evil's checks', and
  the real scheme's `j`, `k`, `C-n` and `C-p` over a REPL buffer are the
  fixture set's fixture
  `tests/packages/repl-fakes/tests/headless/vim-transcript`.
- **The stand-in for Vim's own line motions**: `j` and `k` bound to
  `row-down` and `row-up` behind the mode's keymaps, as the Vim scheme's
  own keymaps sit behind a mode's (VersionControlTest's `vimOwnBindings`).
-/

namespace ReplTest

open Editor
open Editor.Test

/-- The test scheme under the Vim scheme's name, with Vim's `j` and `k` for
the item roles (the module docs). -/
def vimNamed : InputScheme :=
  { TestScheme.scheme with
    name := EvilApi.schemeName
    roles :=
      TestScheme.roles.map fun (role, held) =>
        if role == Role.nextItem then (role, keys "j")
        else if role == Role.previousItem then (role, keys "k") else (role, held) }

/-- The stand-in for Vim's own `j` and `k` (the module docs). -/
def vimOwnBindings : List (String × Invocation) :=
  [("j", invoke "row-down"), ("k", invoke "row-up")]

/-- `make-repl`: a buffer in the mode `repl`, shown in the call's window. -/
def makeRepl : Dispatched := fun call => do
  let .ok id ← createBuffer "*repl: test*" "> 1\n1\n> " | return none
  discard <| id.setMajorMode Repl.modeName
  discard <| call.target.window.id.show id
  return none

/-- `make-source`: a buffer with the minor mode `repl-source`
(`Repl/Send.lean`), shown in the call's window. -/
def makeSource : Dispatched := fun call => do
  let .ok id ← createBuffer "Main.lean" "def x := 1\n" | return none
  discard <| id.addMinorMode Repl.Send.modeName
  discard <| call.target.window.id.show id
  return none

/-- The keys of the mode checks: the REPL mode's keymaps made for `scheme`,
a scheme whose bindings are the test scheme's, then the stand-in for Vim's
own keys, with `make-repl` and `make-source`. -/
def replKeysFor (scheme : InputScheme)
    (same : scheme.Binding = TestScheme.scheme.Binding := by rfl) : Loop.Keys TestScheme.scheme :=
  let keys := dispatchKeys vimOwnBindings [("make-repl", makeRepl), ("make-source", makeSource)]
  let registry := ({} : Config.Registry).replaceModes .compiled Repl.package.registered.modes
  { keys with
    maps := fun state view =>
      let active : List (Keymap TestScheme.scheme.Binding) :=
        same ▸ registry.activeMaps scheme state view
      active ++ keys.maps state view
    registered :=
      { keys.registered with
        entering := fun name => (Repl.package.registered.modes.find? (·.name == name)).map ([·]) } }

/-- A driver whose window shows a buffer in the mode `repl`, its keymaps
made for `scheme` (`replKeysFor`); none if making the state was refused. -/
def replDriver (scheme : InputScheme)
    (same : scheme.Binding = TestScheme.scheme.Binding := by rfl) : Option TestDriver :=
  (Loop.Driver.over (replKeysFor scheme same) (fun _ => none) (EditorState.initial ⟨640, 480⟩)
        editorModel).toOption.map
    fun driver => (driver.stepped (driver.loop.invoke driver.handed (invoke "make-repl"))).1

/-- A driver whose window shows a buffer with the minor mode `repl-source`,
its keymaps made for `scheme` (`replKeysFor`); none if making the state was
refused. -/
def sourceDriver (scheme : InputScheme)
    (same : scheme.Binding = TestScheme.scheme.Binding := by rfl) : Option TestDriver :=
  (Loop.Driver.over (replKeysFor scheme same) (fun _ => none) (EditorState.initial ⟨640, 480⟩)
        editorModel).toOption.map
    fun driver => (driver.stepped (driver.loop.invoke driver.handed (invoke "make-source"))).1

/-- What the keys `text` yield, and the keys left pending, typed from rest
for the focused view of `driver` under `scheme`'s keymaps. -/
def yieldedIn (driver : TestDriver) (text : String) : List (Option Invocation) × List Key :=
  yieldedOf driver (Editor.Test.keys text)
where
  /-- What `pressed` yield, and the keys left pending. -/
  yieldedOf (driver : TestDriver) (pressed : List Key) : List (Option Invocation) × List Key :=
    let state := driver.loop.state
    let (after, yields) :=
      TestScheme.scheme.feed (driver.keys.maps state) state.frame.focused TestScheme.scheme.init
        pressed
    (yields, TestScheme.scheme.pending after)

end ReplTest
