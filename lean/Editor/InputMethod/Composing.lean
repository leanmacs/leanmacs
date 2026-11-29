import Editor.Scene
import Editor.Value

/-!
# Input methods: the data the state holds

What the editor state keeps of an input method that the editor runs itself,
as Emacs runs a Quail package (`docs/design/keymaps-and-modes.md`, "Input
methods"): the names the core declares for one, which method a buffer has
on, a composition in progress and what the method answers a key with. It is
plain data, below `Editor.State`, so the state can hold it: the rules over
it and the call a method makes are in `Editor/InputMethod.lean`, above
`Editor.Command`, which `Editor.State` cannot import. It imports only
`Editor.Value` and `Editor.Scene` (for `ViewId`).

- **`keyCommand`** is the name the core runs a key routed to the buffer's
  method under. A package registers the method's engine there
  (`packages/input-methods`), as a package registers completion at point's
  `at-point-triggered`. With none registered, no key is routed. The core
  runs it with the buffer's method's name (`Active.name`) as its one
  argument, the method it read to route the key, so the command composes
  with that method and reads no buffer of its own.
- **`bufferLocal`** is the buffer-local value a method is on under: an
  `Active` kept as a plain tree (`Active.encode`). `Value.null` means the
  method was turned off, and no value that it was never set. `Active.decode?`
  reads both as none. The three are told apart by their readers: the
  decision made when a buffer's major mode is entered writes only into a
  value never set (`packages/input-methods`, `InputMethods.activate`), and a
  prompt copies whichever its asker has (`EditorState.openPrompt`).
- **`Composing`** is a composition in progress: the view it is in and the
  method's own state, which the core never reads. The engine encodes and
  decodes it. Because it is in the editor state, a rollback, a restart's
  dropped input and the publish's reconciler cover it as they cover the rest
  of the state.
- **`Outcome`** is what the method answers a key with, which the loop
  carries out (`Editor/Loop.lean`, "Input methods"): the state to compose
  with next, the preedit to show, the text to commit, the guidance for the
  echo area, and whether the key is handed on to the input scheme.

## Where an addition goes

| Addition | Where |
|---|---|
| A new fact the state holds of a composition | A field of `Composing`, here |
| A new part of a method's answer | A field of `Outcome` with a default, here, and its step in `Loop.composeKey` |
| A new rule over a composition, or a new call | `Editor/InputMethod.lean` |

Pinned by `ModelTest.inputMethodComposingChecks`.
-/

namespace Editor

namespace InputMethod

/-- The name of the command the loop runs for a key routed to the buffer's
input method (`InputMethod.routes?`): the method's engine, which a package
registers. It is run with the method's name as its one argument. -/
def keyCommand : String :=
  "input-method-key"

/-- The name a buffer keeps the input method it has on under, as a
buffer-local value (`Active.encode`). -/
def bufferLocal : String :=
  "input-method"

/-- The input method a buffer has on: its name, by which the method is
looked up, and its short name, which the mode line shows. -/
structure Active where
  /-- The method's name. -/
  name : String
  /-- The method's short name. -/
  short : String
  deriving BEq, Repr

/-- An active method as a plain tree: a record of its two fields. -/
def Active.encode (active : Active) : Value :=
  .record [("name", .str active.name), ("short", .str active.short)]

/-- The active method a plain tree stands for (`Active.encode`), if it is
one: `Value.null`, a method turned off, is none. -/
def Active.decode? : Value → Option Active
  | .record [("name", .str name), ("short", .str short)] => some { name, short }
  | _ => none

/-- A composition in progress: the view it is in, and the method's own
state, which only the method reads. -/
structure Composing where
  /-- The view the method is composing in. -/
  view : ViewId
  /-- The method's state, as the method encodes it. -/
  state : Value
  deriving BEq, Repr

/-- What an input method answers a key with, which the loop carries out in
this order: it commits `commit`, leaving each cursor `cursorBack`
characters before the commit's end, then composes with `state` showing
`preedit`, then shows `guidance` in the echo area, and then, when `handOn`
holds, steps the key through the input scheme. -/
structure Outcome where
  /-- The method's state to compose with next; none when it is composing
  nothing. -/
  state : Option Value
  /-- The text to show at the cursor while composing; empty for none. -/
  preedit : String := ""
  /-- The text to commit, as a committed text is; empty for none. -/
  commit : String := ""
  /-- What to show in the echo area: the candidates; empty for nothing. -/
  guidance : String := ""
  /-- Whether the key is handed on to the input scheme after the rest. -/
  handOn : Bool := false
  /-- The characters before the end of the commit the cursor is left at: 0
  leaves it after the commit, 1 before its last character (`⟨⟩` leaves it
  between the brackets). Read only when the commit is inserted. -/
  cursorBack : Nat := 0
  deriving BEq, Repr

end InputMethod

end Editor
