import Editor.InputMethod.Composing
import Editor.Value
import ModelTest.Check

/-!
# Model tests: `Editor/InputMethod/Composing.lean`

The model tests of `Editor/InputMethod/Composing.lean`:
`inputMethodComposingChecks`. The root module `ModelTest` runs them; its
module doc says what each shows.
-/

namespace ModelTest

open Editor

/-- The checks of the plain data the state holds of an input method
(`Editor/InputMethod/Composing.lean`): how an active method is kept as a
buffer-local value. -/
def inputMethodComposingChecks : List Check :=
  [{  name :=
        "an active input method kept as a plain tree is read back as itself, its name and its short name"
      run :=
        let active : InputMethod.Active := { name := "test", short := "T" }
        pure
          (InputMethod.Active.decode? active.encode == some active &&
            InputMethod.Active.decode?
                ({ name := "tex", short := "\\" } : InputMethod.Active).encode ==
              some { name := "tex", short := "\\" }) },
    { name :=
        "a plain tree that is no active method reads as none: Value.null, which a method turned off is kept as, and a record that lacks a field or holds a field of another kind"
      run :=
        pure
          ((InputMethod.Active.decode? .null).isNone &&
            (InputMethod.Active.decode? (.record [("name", .str "test")])).isNone &&
            (InputMethod.Active.decode?
                (.record [("name", .str "test"), ("short", .nat 1)])).isNone &&
            (InputMethod.Active.decode? (.str "test")).isNone) },
    { name :=
        "the core names the command that is handed the keys routed to an input method input-method-key, and the buffer-local value a method is on under input-method"
      run :=
        pure
          (InputMethod.keyCommand == "input-method-key" &&
            InputMethod.bufferLocal == "input-method") }]

end ModelTest
