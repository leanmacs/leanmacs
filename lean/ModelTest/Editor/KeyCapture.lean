import Editor.Event
import Editor.Invocation
import Editor.Key.Notation
import Editor.KeyCapture
import Editor.Scene
import Editor.Test.Keys
import ModelTest.Check

/-!
# Model tests: `Editor/KeyCapture.lean`

The model tests of `Editor/KeyCapture.lean`: `keyCaptureChecks`. The root
module `ModelTest` runs them; its module doc says what each shows.
-/

namespace ModelTest

open Editor
open Editor.Test

/-- A capture of view 3 labelled `menu`: `x` runs `run`, `- s` runs
`toggle`, and the shifted `A` runs `shout`. -/
def menuCapture : KeyCapture :=
  { view := ⟨3⟩, label := "menu"
    bindings :=
      [(keys "x", invoke "run"), (keys "- s", invoke "toggle"), (keys "A", invoke "shout")] }

/-- The capture after the keys `text`, one at a time, and what the last of
them did; `none` for no keys. -/
def walkedThrough (capture : KeyCapture) (text : String) :
    Option (KeyCapture × KeyCapture.Outcome) :=
  (keys text).foldl
    (fun walked key =>
      let from_ := (walked.map (·.1)).getD capture
      some (from_.walk key))
    none

/-- The checks of a key capture's walk (`Editor/KeyCapture.lean`), on keys
built in code. -/
def keyCaptureChecks : List Check :=
  [{  name :=
        "a key the capture binds alone runs its invocation, with that key, and leaves nothing pending"
      run :=
        pure <|
          walkedThrough menuCapture "x" == some (menuCapture, .bound (invoke "run") (keys "x")) },
    { name :=
        "the first key of a two-key binding is pending in the capture and runs nothing; the second completes it with both keys"
      run :=
        pure <|
          match walkedThrough menuCapture "-", walkedThrough menuCapture "- s" with
          | some (after, .pending), some (done, .bound invocation typed) =>
            after.pending == keys "-" && done.pending == [] && invocation == invoke "toggle" &&
              typed == keys "- s"
          | _, _ => false },
    { name :=
        "a key the capture does not bind resets what was pending and names the keys it ends; the capture's view, label and bindings are kept"
      run :=
        pure <|
          match walkedThrough menuCapture "z", walkedThrough menuCapture "- z" with
          | some (once, .unbound alone), some (twice, .unbound both) =>
            once == menuCapture && alone == keys "z" && twice == menuCapture &&
              both == keys "- z" &&
              Key.notations both == "- z" &&
              KeyCapture.notBound menuCapture.label (Key.notations both) == "- z: not bound in menu"
          | _, _ => false },
    { name :=
        "a shifted letter from a window, with its physical key and shift held, is matched as its chord"
      run :=
        pure <|
          let typed : Key :=
            { logical := .character "A", physical := .code "KeyA", modifiers := { shift := true } }
          menuCapture.walk typed == (menuCapture, .bound (invoke "shout") [typed.chord]) },
    { name := "the walk that resets is the proved one: an unbound key's outcome is the theorem's"
      run :=
        pure <|
          menuCapture.walk (charKey "q") ==
            ({ menuCapture with pending := [] }, .unbound (menuCapture.pending ++ [charKey "q"])) }]

end ModelTest
