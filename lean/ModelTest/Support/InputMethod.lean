import Editor.Event
import Editor.InputMethod.Composing
import Editor.State
import Editor.Test.Keys

/-!
# Model tests: support: InputMethod

The input method the checks of the core's input-method stage turn on
(`testMethod`), the state with it on (`methodOn`) and the one key a key
string names (`keyOf`). Shared by the test
modules of `Editor/InputMethod.lean` and `Editor/Loop.lean`; it holds no
checks of its own.
-/

namespace ModelTest

open Editor

/-- The method the checks turn on: `test`, shown as `T`. -/
def testMethod : InputMethod.Active :=
  { name := "test", short := "T" }

/-- `state` with `value` kept under the input method's buffer-local name in
its buffer 0: by default the method `test`, on. -/
def methodOn (state : EditorState) (value : Value := testMethod.encode) : EditorState :=
  (state.setValue ⟨0⟩ InputMethod.bufferLocal value).2

/-- The key the key string `text` names: its first chord. -/
def keyOf (text : String) : Key :=
  (Editor.Test.keys text).headD { logical := .unidentified }

end ModelTest
