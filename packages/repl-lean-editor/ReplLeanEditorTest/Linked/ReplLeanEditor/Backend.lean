import ReplApiTest.Linked.Contract
import ReplLeanEditorTest.Check
import ReplLeanEditorTest.Linked.Support.Stage

/-!
# Linked tests: `ReplLeanEditor/Backend.lean`, on the real elaborator

The backend `lean-editor` through jobs on a host stepped on the check's
thread over the real elaborator and the real evaluation adapter
(`ReplLeanEditorTest/Linked/Support/Stage.lean`). A check runs as jobs of
its own package's, each over the backend by name, saying what it saw in
the echo area; every session a check starts is stopped before its job
ends. None is of the wiring set: the adapter answers on the job's own
thread, the check's here.

- **AC1** (repl-mode phase 8; `contractChecks`): each of `repl-api`'s
  contract properties (`ReplApiTest.Contract.properties`), driven through
  the backend (`Contract.Driver.ofBackend`), holds, one check a property:
  the inputs `#eval 1 + 1` and `def x := 2`, the interruptible `#eval x`,
  whose turn is in flight after its first batch, since its evaluation
  waits for the editor thread to take its post, the query `.complete
  "#ev" 3`, and no resumable id.
- **AC2** (`backendChecks`): `#eval 1 + 1` is one output item `2`, and the
  turn ends completed.
- **AC3**: a `def` is visible to a later input.
- **AC4**: with the buffer `notes.txt` focused (`notesName`), a bare `EditorM` term that reads the
  focused buffer's name gives a result item `notes.txt`.
- **AC5**: an `EditorM` term that inserts into `notes.txt` ends its turn
  completed, and the buffer's text then holds the insertion.
- **AC6**: a type error on an input's second line is a diagnostic at that
  line and the string's column, and the turn ends failed.
- **AC7**: a failed input keeps the definitions before it.
-/

namespace ReplLeanEditorTest.Linked

open Editor
open Editor.Test.Linked

/-- The contract's scenario on the stage. -/
def scenario : ReplApiTest.Contract.Scenario :=
  { context := .editor, inputs := ("#eval 1 + 1", "def x := 2"), interruptible := "#eval x"
    query := .complete "#ev" 3 }

/-- The name of the check's command and job. -/
def checkName : String :=
  "test-lean-editor"

/-- Runs `work` as the check's job on a stage, and hands `check` what it
said, unquoted, with the session. -/
def onLean (context : HostContext) (work : ReplApi.Backend → JobM String)
    (check : Session → String → IO Bool) : IO Bool :=
  withLeanStage context [(checkName, work)] fun session => do
    check session (← ranAfter session checkName)

/-- The checks of repl-api's contract over the backend `lean-editor`. -/
def contractChecks (context : HostContext) : List Check :=
  ReplApiTest.Contract.properties.map fun property =>
    { name := s!"repl-mode phase 8 AC1: lean-editor over the real elaborator: {property.name}"
      run := do
        onLean context
            (fun backend => do
              let (held, saw) ←
                property.holds (ReplApiTest.Contract.Driver.ofBackend backend fun _ => pure ())
                    scenario
              return s!"held {held}: {saw}")
            fun _ echo => saw (echo.startsWith s!"{checkName}: held true") echo }

/-- The checks of the backend's evaluations on the real elaborator. -/
def backendChecks (context : HostContext) : List Check :=
  [{  name := "repl-mode phase 8 AC2: #eval 1 + 1 is one output item 2, and the turn ends completed"
      run :=
        onLean context (fun backend => turnsOf backend ["#eval 1 + 1"]) fun _ echo =>
          saw (echo == s!"{checkName}: started; output 2; completed") echo },
    { name := "repl-mode phase 8 AC3: a def is visible to a later input"
      run :=
        onLean context
          (fun backend => turnsOf backend ["def double (n : Nat) := 2 * n", "#eval double 21"])
          fun _ echo =>
          saw (echo == s!"{checkName}: started; completed | started; output 42; completed") echo },
    { name :=
        "repl-mode phase 8 AC4: with notes.txt focused, a bare EditorM term reading the focused buffer's name gives a result item notes.txt"
      run :=
        withLeanStage context
          [(checkName, fun backend =>
              turnsOf backend
                ["(do return ((← Editor.editorState).focusedTarget?.map (·.buffer.name)).getD \"\" : Editor.EditorM String)"])]
          fun session => do
          discard <| ranAfter session notesName
          let echo ← ranAfter session checkName
          saw (echo == s!"{checkName}: started; result notes.txt; completed") echo },
    { name :=
        "repl-mode phase 8 AC5: an EditorM term inserting into notes.txt ends its turn completed, and the buffer's text then holds the insertion"
      run :=
        withLeanStage context
          [(checkName, fun backend =>
              turnsOf backend
                ["(do if let some id ← Editor.findBuffer \"notes.txt\" then discard <| Editor.BufferId.insertAt id 0 \"added \" : Editor.EditorM Unit)"])]
          fun session => do
          discard <| ranAfter session notesName
          let echo ← ranAfter session checkName
          let text ← ranAfter session notesProbe
          saw (echo == s!"{checkName}: started; completed" && text == "notes: added first line\n")
              s!"{echo}, {text}" },
    { name :=
        "repl-mode phase 8 AC6: a type error on an input's second line is a diagnostic at that line and the string's column, and the turn ends failed"
      run :=
        onLean context (fun backend => turnsOf backend ["def ok := 1\ndef bad : Nat := \"x\""])
          fun _ echo => saw (echo == s!"{checkName}: started; diagnostic 2:17; failed") echo },
    { name := "repl-mode phase 8 AC7: a failed input keeps the definitions before it"
      run :=
        onLean context
          (fun backend => turnsOf backend ["def a := 1", "def b : Nat := \"x\"", "#eval a"])
          fun _ echo =>
          saw
            (echo ==
              s!"{checkName}: started; completed | started; diagnostic 1:15; failed | started; output 1; completed")
            echo }]

end ReplLeanEditorTest.Linked
