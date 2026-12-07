import ReplLeanEditorTest.Check
import ReplLeanEditorTest.Linked.Support.Stage

/-!
# Linked tests: a reload under a session of `lean-editor`

`reloadChecks`: the backend `lean-editor` across a config reload, on a
host stepped on the check's thread over the real elaborator and the real
evaluation adapter, on a config directory the check writes
(`ReplLeanEditorTest/Linked/Support/Stage.lean`). Its jobs are three
commands of the check's package, run one after another on session 1: the
check rewrites `init.lean` and reloads between the first and the second.

- **AC8** (repl-mode phase 8): the first input after the reload gives a
  turn whose first item is the note that a new environment started on the
  reloaded config.
- **AC9**: that input sees the new config's declaration, `fromConfig`.
- **AC10**: the input after it does not see a `def` made before the
  reload: its turn holds a diagnostic and ends failed.
-/

namespace ReplLeanEditorTest.Linked

open Editor
open Editor.Test.Linked

/-- The config after the rewrite: a root that declares `fromConfig` and
`setup`. -/
def rewrittenConfig : List (String × String) :=
  [("init.lean", "def fromConfig : Nat := 7\ndef setup : Editor.SetupM Unit := pure ()")]

/-- The session the reload checks drive: the first a check starts. -/
def reloaded : Nat :=
  1

/-- The reload check's commands: `before` starts the session and sends
`def old := 1`; `after` sends `#eval fromConfig`; `gone` sends `#eval old`
and stops the session. -/
def reloadWorks : List (String × (ReplApi.Backend → JobM String)) :=
  [("before", fun backend => do
      let session ← started backend
      return s!"{session}: {described (← turnOf backend session "def old := 1")}"),
    ("after", fun backend => do
      return described (← turnOf backend reloaded "#eval fromConfig")),
    ("gone", fun backend => do
      let said := described (← turnOf backend reloaded "#eval old")
      stopped backend reloaded
      return said)]

/-- The checks of a reload under a session. -/
def reloadChecks (context : HostContext) : List Check :=
  [{  name :=
        "repl-mode phase 8 AC8, AC9, AC10: after a reload the next input's turn starts with the note of a new environment on the reloaded config and sees the new config's declaration, and the input after it no longer sees a def made before the reload"
      run :=
        withLeanStage context reloadWorks fun session => do
          let before ← ranAfter session "before"
          writeConfig session.directory rewrittenConfig
          session.ask [.reload]
          session.step
          let after ← ranAfter session "after"
          let gone ← ranAfter session "gone"
          saw
              (before == "before: 1: started; completed" &&
                after ==
                  s!"after: started; note {ReplLeanEditor.reloadNote}; output 7; completed" &&
                gone == "gone: started; diagnostic 1:6; failed")
              s!"{before} / {after} / {gone}" }]

end ReplLeanEditorTest.Linked
