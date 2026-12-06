import Editor.Package
import Editor.Setup
import Editor.Test.Hosted
import ReplApi.Open
import ReplApiTest.Check

/-!
# Model tests: `ReplApi/Open.lean`

`openChecks`: an open request with every field given, and one with every
default, reads back from its arguments as itself; a request with a field
missing or one left over, or of another kind, is none; each refusal's
words; and `ReplApi.open` with no REPL registered says `repl-open: no such
command` and answers false, over a driver hosted over a test package whose
command asks for a request. The test driver's root,
`ReplApiTest/Model.lean`, runs them.
-/

namespace ReplApiTest

open Editor
open Editor.Test
open ReplApi

/-- A request with every field given. -/
def fullOpen : Open :=
  { backend := "claude-code", context := .workspace "/work/example"
    resume := some "sess-0001", tag := some "1 claude-code", name := some "*agent: x*"
    input := some "Read notes.txt.", visit := false, opener := "agent-start" }

/-- The name of the test package's command that asks for `fullOpen`. -/
def askOpen : String :=
  "test-ask-open"

/-- A test package whose command `test-ask-open` asks for `fullOpen` with
`ReplApi.open`, and says what it answered. -/
def askingPackage : Package :=
  { name := "repl-api-open-asker"
    setup := do
      commandWith askOpen fun call => do
          let answered ← ReplApi.open call.target fullOpen
          let said := (← editorState).echo
          message s!"{said} / answered {answered}" }

/-- The checks of the open request. -/
def openChecks : List Check :=
  [{  name :=
        "an open request reads back from its arguments as itself, every field given or every default"
      run := do
        let plain : Open := { backend := "fake-lean", context := .editor }
        let back := [fullOpen, plain].map fun request => Open.ofArguments? request.toArguments
        saw (back == [some fullOpen, some plain]) (repr back).pretty },
    { name :=
        "an open request with a field missing, one left over, or of another kind's word reads as none"
      run := do
        let arguments := fullOpen.toArguments
        let missing := Open.ofArguments? arguments.dropLast
        let extra := Open.ofArguments? (arguments ++ [.bool true])
        let other := Open.ofArguments? (.str "start" :: arguments.drop 1)
        let typed := Open.ofArguments? [.str "claude-code"]
        saw (missing.isNone && extra.isNone && other.isNone && typed.isNone)
            (repr [missing, extra, other, typed]).pretty },
    { name := "each refusal of repl-open says what was refused, under repl-open"
      run := do
        let words :=
          [OpenRefusal.notARequest, .noBackend "nobody", .noWorkspaceAt "/work/nowhere"].map
            OpenRefusal.describe
        saw
            (words ==
              ["repl-open: give an open request", "repl-open: no backend named nobody",
                "repl-open: no workspace at /work/nowhere"])
            s!"{words}" },
    { name :=
        "ReplApi.open with no REPL registered says repl-open has no such command, and answers false"
      run := do
        let echo :=
          (hostedDriver #[askingPackage]).map fun driver =>
            (hostedRan driver { command := askOpen }).loop.state.echo
        saw (echo == some "repl-open: no such command / answered false") s!"{echo}" }]

end ReplApiTest
