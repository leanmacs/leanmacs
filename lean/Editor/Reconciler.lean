import Editor.Command

/-!
# Reconcilers from packages

A hook the loop runs after each publish (`Editor/Loop.lean`, "Reconcilers
from packages"), for a package that keeps something in step with what the
editor shows: which buffers are shown, what their texts are at, which are
gone. It is the packages' counterpart of the core's own reconcilers, which
the loop runs at the same moment (auto-reload's, the prompt's jobs', the
version-control gutter's, `Editor/Gutter/Track.lean`, and the session
journal's, `Editor/Restore.lean`). No other point tells a package that a
buffer was shown, edited or closed: `FilesApi.Opened` is run before a
buffer is shown, and for buffers a restore opens and never shows, and a
job that polled would publish a scene many times a second while idle.

- **The point** is `Reconciler`, a hook (`docs/design/extension-points.md`,
  "A hook, or a choice"): every value, in registration order.
- **When.** After each publish of a step (`Loop.Stepped.published`), after
  the gutter's reconciler and before the session journal's.
- **How.** Each value runs as a command is (`Loop.dispatch`), under the
  name `reconcile <name>`: guarded, with its state requests answered from
  the state the publish left. So one that is refused is rolled back alone,
  the echo area says `reconcile <name>: refused: ` and why, and the next
  still runs.
- **What it hands back.** The jobs it asked to start and the keys it asked
  to cancel join the step's, after the gutter's. Every other entry of its
  outbox (`EditorState.Outbox`) is dropped: it runs no invocation, asks no
  reload and loads no theme.
- **What it changed** is in the loop's state, and shows from the next
  scene: it publishes none of its own, as the gutter's reconciler does.
- **With none registered**, nothing runs, and the step is as it was.

It is core because the loop reads it, and it is API because a package
imports it to register a value. The loop reads the values with
`Reconciler.registered`, over what it was told of the registry, and runs
them itself (`Loop.reconciled`), so this module imports nothing of the
loop. Pinned by `ModelTest.reconcilerChecks`, on the loop's driver.
-/

namespace Editor

/-- What a package keeps in step after each publish (the module docs): a
hook. -/
structure Reconciler where
  /-- The value's name: what the echo area names it by when it is refused. -/
  name : String
  /-- Run after each publish, as a command is. -/
  reconcile : EditorM Unit
  deriving TypeName

/-- Every value registered at `Reconciler`, in registration order, as
`extensions`, the registry's values by point, holds them
(`Registered.extensions`). -/
def Reconciler.registered (extensions : Lean.Name → Array Dynamic) : Array Reconciler :=
  (extensions (TypeName.typeName Reconciler)).filterMap (·.get? Reconciler)

/-- The name a reconciler's run goes under, which the echo area says when it
is refused: `reconcile <name>`. -/
def Reconciler.label (reconciler : Reconciler) : String :=
  s!"reconcile {reconciler.name}"

end Editor
