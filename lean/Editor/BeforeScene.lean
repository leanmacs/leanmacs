import Editor.Command

/-!
# A hook the loop runs before each scene

A hook the loop runs at each publish, after the step's commands and before
the scene is made (`Editor/Loop.lean`, "Before the scene"), for a package
whose change must be in the scene of the step that called for it: the
package `lsp` echoes the diagnostic under the cursor the cursor moved onto,
and closes its float on the move that leaves it. `Editor.Reconciler` runs
after the publish, so what it changes shows only from the next scene.

- **The point** is `BeforeScene`, a hook (`docs/design/extension-points.md`,
  "A hook, or a choice"): every value, in registration order.
- **When.** At each publish of a step (`Loop.Stepped.published`), before
  the key hints and the scene: after the step's commands and the first
  boundary of its history, a key release's step and the key hints' delay
  included.
- **How.** Each value runs as a command is (`Loop.dispatch`), under the
  name `before-scene <name>`: guarded, with its state requests answered
  from the state the step left. So one that is refused is rolled back
  alone, the echo area says `before-scene <name>: refused: ` and why, and
  the next still runs.
- **What it hands back.** The jobs it asked to start and the keys it asked
  to cancel join the step's, before the file checks' and the reconcilers'.
  Every other entry of its outbox is dropped: it runs no invocation, asks
  no reload and loads no theme. A view it closed is told to the input
  scheme, as a command's is.
- **What it changed**, and what it put in the echo area, is in this step's
  scene.
- **With none registered**, nothing runs, and the step is as it was.

It is core because the loop reads it, and it is API because a package
imports it to register a value. The loop reads the values with
`BeforeScene.registered`, over what it was told of the registry, and runs
them itself, as it runs the reconcilers (`Loop.hooked`), so this module
imports nothing of the loop. Pinned by `ModelTest.beforeSceneChecks`, on
the loop's driver.
-/

namespace Editor

/-- What a package settles before each scene (the module docs): a hook. -/
structure BeforeScene where
  /-- The value's name: what the echo area names it by when it is refused. -/
  name : String
  /-- Run before each scene, as a command is. -/
  settle : EditorM Unit
  deriving TypeName

/-- Every value registered at `BeforeScene`, in registration order, as
`extensions`, the registry's values by point, holds them
(`Registered.extensions`). -/
def BeforeScene.registered (extensions : Lean.Name → Array Dynamic) : Array BeforeScene :=
  (extensions (TypeName.typeName BeforeScene)).filterMap (·.get? BeforeScene)

/-- The name a value's run goes under, which the echo area says when it is
refused: `before-scene <name>`. -/
def BeforeScene.label (value : BeforeScene) : String :=
  s!"before-scene {value.name}"

end Editor
