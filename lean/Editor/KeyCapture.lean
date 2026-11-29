import Editor.Invocation
import Editor.Key.Notation
import Editor.Keymap
import Editor.Scene

/-!
# Key captures

A key capture is a keymap that takes every key of one view
(`docs/design/keymaps-and-modes.md`, "A key capture (built)"): while its
view is focused, the command loop walks each key in the capture alone, ahead
of the input scheme, which is not stepped (`Loop.key`, `Loop.captured`,
`Editor/Loop.lean`). A key the capture binds runs its invocation, a prefix
of a binding is pending, and any other key is said in the echo area
(`KeyCapture.notBound`), the capture holding. It is how a package's menu
refuses a key no tier of the scheme can refuse: under the Vim scheme a key
the active tier leaves unbound falls through to the state's own tables, so a
mode cannot keep `j` from moving the cursor. Emacs's transient does the same
with `overriding-terminal-local-map`.

It is mechanism and names no feature: a capture holds invocations, a
command's name and plain arguments (`Editor/Invocation.lean`), not an input
scheme's binding, so it names no scheme, and a package sets one on a view of
its own (`ViewId.capture`, `Editor/Api.lean`). The editor state holds at most
one (`EditorState.capture`, `Editor/State.lean`, "A key capture").

## The walk

`KeyCapture.walk` is one key of the capture: the keys pending so far and the
chord of the key are looked up in the capture's keymap alone
(`Keymap.walk`). A bound sequence gives its invocation and the keys that
reached it, and leaves nothing pending; a prefix of a binding is pending;
any other sequence is unbound, dropped whole with its keys, and leaves
nothing pending. That an unbound key resets the pending keys is
`Keymap.walk_unbound`'s, and is proved here of the capture too
(`KeyCapture.walk_unbound`).

The bindings are a list of key sequences, each as chords, and the keymap is
made from them when it is walked (`KeyCapture.keymap`), since a capture is
compared and a keymap has no decidable equality.

## Where an addition goes

| Addition | Where |
|---|---|
| A new outcome of a key, such as a timeout | A variant of `KeyCapture.Outcome`, its case in `KeyCapture.walk`, and its case in `Loop.captured` |
| What a captured view's key does | The capture's bindings, set by the package that owns the view; nothing here |
| What the echo area says of an unbound key | `KeyCapture.notBound` |

Pinned by `ModelTest.keyCaptureChecks`, and in the loop by
`ModelTest.keyCaptureLoopChecks`.
-/

namespace Editor

/-- A keymap that takes every key of the view `view` while it is focused:
its bindings, each a key sequence as chords and the invocation it runs, the
keys of a sequence begun and not completed, and the label an unbound key is
said with. -/
structure KeyCapture where
  /-- The view whose keys it takes. -/
  view : ViewId
  /-- What an unbound key is said not to be bound in (`notBound`). -/
  label : String
  /-- The bound sequences, each as chords, with the invocation each runs. -/
  bindings : List (List Key × Invocation)
  /-- The keys of a sequence begun and not completed. -/
  pending : List Key := []
  deriving DecidableEq, Repr

/-- What a key does in a capture. -/
inductive KeyCapture.Outcome where
  /-- It begins or continues a bound sequence: more keys are awaited. -/
  | pending
  /-- It completes the sequence `keys`, bound to `invocation`. -/
  | bound (invocation : Invocation) (keys : List Key)
  /-- The sequence `keys` it ends is bound to nothing and begins nothing. -/
  | unbound (keys : List Key)
  deriving DecidableEq, Repr

namespace KeyCapture

/-- The capture's bindings as a keymap. -/
def keymap (capture : KeyCapture) : Keymap Invocation :=
  Keymap.ofList capture.bindings

/-- One key through the capture (the module docs, "The walk"): the capture
with its pending keys after the key, and what the key did. -/
def walk (capture : KeyCapture) (key : Key) : KeyCapture × Outcome :=
  let keys := capture.pending ++ [key.chord]
  match Keymap.walk [capture.keymap] capture.pending key with
  | (_, some invocation) => ({ capture with pending := [] }, .bound invocation keys)
  | ([], none) => ({ capture with pending := [] }, .unbound keys)
  | (pending, none) => ({ capture with pending }, .pending)

/-- An unbound key resets the capture: when no binding of the capture
begins with the pending keys followed by the chord of `key`, or is that
sequence, the walk leaves nothing pending and says the keys unbound. -/
theorem walk_unbound (capture : KeyCapture) (key : Key)
    (unbound : ∀ entry ∈ capture.keymap.bindings, ¬(capture.pending ++ [key.chord]) <+: entry.1) :
    capture.walk key =
      ({ capture with pending := [] }, .unbound (capture.pending ++ [key.chord])) := by
  have reset := Keymap.walk_unbound [capture.keymap] capture.pending key (by simpa using unbound)
  simp [walk, reset]

/-- What the echo area says when the keys of the key string `keys` are bound
to nothing in the capture labelled `label`. -/
def notBound (label keys : String) : String :=
  s!"{keys}: not bound in {label}"

end KeyCapture

end Editor
