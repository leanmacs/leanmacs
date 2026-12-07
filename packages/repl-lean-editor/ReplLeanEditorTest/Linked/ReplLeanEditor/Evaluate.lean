import ReplLeanEditorTest.Check
import ReplLeanEditorTest.Linked.Support.Stage

/-!
# Linked tests: `ReplLeanEditor/Evaluate.lean`, on the real elaborator

An `EditorM` input's program on the editor thread, through the backend
`lean-editor` on a host stepped on the check's thread over the real
elaborator and the real evaluation adapter
(`ReplLeanEditorTest/Linked/Support/Stage.lean`), as the checks of
`ReplLeanEditorTest/Linked/ReplLeanEditor/Backend.lean` run.

- **A program that does not run to its end ends its turn**
  (`endingChecks`): one that gives up, one that breaks off, and one that
  runs a registered command that gives up (`test-gives-up`) each end their
  turn failed, with the reason an error item, and the session takes the
  next input.
-/

namespace ReplLeanEditorTest.Linked

open Editor
open Editor.Test.Linked

/-- An `EditorM` input that runs the check's command `test-gives-up` inside
itself, on the focused window. -/
def runsGivesUp : String :=
  s!"(do match (← Editor.editorState).focusedTarget? with | some target => discard <| Editor.runCommand \"{givesUpName}\" \{ target } | none => Editor.giveUp \"no window\" : Editor.EditorM Unit)"

/-- The checks of an `EditorM` input whose program does not run to its
end. -/
def endingChecks (context : HostContext) : List Check :=
  [("an EditorM input that gives up ends its turn failed with its reason, and the session takes the next input",
          "(Editor.giveUp \"no\" : Editor.EditorM Unit)", "no"),
        ("an EditorM input that breaks off ends its turn failed with its reason, and the session takes the next input",
          "(Editor.breakOff \"off\" : Editor.EditorM Unit)", "off"),
        ("an EditorM input running a command that gives up ends its turn failed with the command's reason, and the session takes the next input",
          runsGivesUp, givesUpReason)].map
    fun (name, input, reason) =>
    { name := s!"repl-mode phase 8: {name}"
      run :=
        onLean context (fun backend => turnsOf backend [input, "#eval 1 + 1"]) fun _ echo =>
          saw
            (echo ==
              s!"{checkName}: started; error {reason}; failed | started; output 2; completed")
            echo }

end ReplLeanEditorTest.Linked
