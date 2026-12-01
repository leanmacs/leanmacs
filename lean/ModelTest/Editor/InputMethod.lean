import Editor.Event
import Editor.InputMethod
import Editor.InputMethod.Composing
import Editor.InputScheme
import Editor.State
import Editor.Text.Model
import Editor.Value
import ModelTest.Check
import ModelTest.Support.InputMethod

/-!
# Model tests: `Editor/InputMethod.lean`

The model tests of `Editor/InputMethod.lean`: `inputMethodChecks`. The root
module `ModelTest` runs them; its module doc says what each shows.
-/

namespace ModelTest

open Editor

/-- The initial state, its buffer 0 keeping `value` under the input method's
buffer-local name when there is one, and its composition `composing`; `none`
if making it was refused. -/
def methodState (value : Option Value := some testMethod.encode)
    (composing : Option InputMethod.Composing := none) : Option EditorState :=
  let program : TextM EditorState := do
    let state ← EditorState.initial ⟨640, 480⟩
    let state :=
      match value with
      | some value => methodOn state value
      | none => state
    return { state with composing }
  ((program.runModel {}).1).toOption

/-- The checks of the rules over an input method (`Editor/InputMethod.lean`):
which method a buffer has on, and which keys go to it. -/
def inputMethodChecks : List Check :=
  let routes (state : Option EditorState) (report : InputScheme.Report := {})
    (pending : List Key := []) (registered : Bool := true) (key : Key := keyOf "a") : Bool :=
    state.any fun state => InputMethod.routes? state report pending registered key
  let composing : InputMethod.Composing := { view := ⟨0⟩, state := .str "\\" }
  [{  name :=
        "a buffer's input method is the one its buffer-local value holds; none when the value was never set, when it is Value.null (turned off), and when it is no method"
      run :=
        let activeOf (value : Option Value) : Option (Option InputMethod.Active) :=
          (methodState value).bind fun state => (state.buffer? ⟨0⟩).map InputMethod.active?
        pure
          (activeOf (some testMethod.encode) == some (some testMethod) &&
            activeOf none == some none &&
            activeOf (some .null) == some none &&
            activeOf (some (.str "test")) == some none) },
    { name :=
        "a printable key goes to the method when the focused view's buffer has one on, the view takes text, nothing is pending and a command is registered under input-method-key"
      run := pure (routes (methodState)) },
    { name :=
        "a key does not go to the method when the buffer has none on, and when it was turned off"
      run := pure (!routes (methodState none) && !routes (methodState (some .null))) },
    { name := "a key does not go to the method when the scheme reports the view takes no text"
      run := pure !(routes (methodState) (report := { takesText := false })) },
    { name := "a key does not go to the method when the scheme has keys pending"
      run := pure !(routes (methodState) (pending := [keyOf "C-x"])) },
    { name := "a key does not go to the method when no command is registered under input-method-key"
      run := pure !(routes (methodState) (registered := false)) },
    { name :=
        "a key that prints nothing does not go to the method while it composes nothing, and does while it composes in the focused view"
      run :=
        pure
          (!routes (methodState) (key := keyOf "C-n") &&
            !routes (methodState) (key := keyOf "<Escape>") &&
            routes (methodState (composing := some composing)) (key := keyOf "C-n") &&
            routes (methodState (composing := some composing)) (key := keyOf "<Escape>")) },
    { name :=
        "a composition in another view routes no key that prints nothing, and while composing the other conditions still hold"
      run :=
        let elsewhere := methodState (composing := some { composing with view := ⟨7⟩ })
        let here := methodState (composing := some composing)
        pure
          (!routes elsewhere (key := keyOf "C-n") && routes elsewhere &&
            !routes here (report := { takesText := false }) (key := keyOf "C-n") &&
            !routes here (registered := false) (key := keyOf "C-n")) },
    { name :=
        "backBytes counts the UTF-8 bytes of the last n characters: ⟨⟩ and 1 give 3, 0 gives 0, and n past the text's length gives the whole text's bytes"
      run :=
        pure
          (InputMethod.backBytes "⟨⟩" 1 == 3 && InputMethod.backBytes "⟨⟩" 0 == 0 &&
            InputMethod.backBytes "a⟨⟩" 9 == 7 &&
            InputMethod.backBytes "ab" 1 == 1) },
    { name :=
        "a method's answer leaves the cursor at the end of its commit unless it says otherwise"
      run := pure (({ state := none } : InputMethod.Outcome).cursorBack == 0) }]

end ModelTest
