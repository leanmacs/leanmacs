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
words; every answer, none, a buffer and each refusal, reads back from the
answer store's tree as itself, and another tree as nothing; and
`ReplApi.open` with no REPL registered says `repl-open: no such command`
and answers `noRepl`, and with a `repl-open` that answers nothing answers
`unanswered`, each leaving the answer store empty, over a driver hosted
over a test package whose command asks for a request. The test driver's root,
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

/-- An answer of `ReplApi.open` in words. -/
def answeredWords : Except OpenRefusal BufferId → String
  | .ok id => s!"made {id.index}"
  | .error refusal => s!"refused {repr refusal}"

/-- A test package whose command `test-ask-open` asks for `fullOpen` with
`ReplApi.open`, and says what it answered and whether the answer store is
empty after. -/
def askingPackage : Package :=
  { name := "repl-api-open-asker"
    setup := do
      commandWith askOpen fun call => do
          let answered ← ReplApi.open call.target fullOpen
          let said := (← editorState).echo
          let left := (← editorState).workspaces.getUnscoped answerStore
          message s!"{said} / answered {answeredWords answered} / left {left.isNone}" }

/-- A package registering a `repl-open` that answers nothing. -/
def mutePackage : Package :=
  { name := "repl-api-open-mute", setup := commandWith openName fun _ => pure () }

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
          [OpenRefusal.notARequest, .noBackend "nobody", .noWorkspaceAt "/work/nowhere", .notMade,
                .noRepl, .unanswered].map
            OpenRefusal.describe
        saw
            (words ==
              ["repl-open: give an open request", "repl-open: no backend named nobody",
                "repl-open: no workspace at /work/nowhere",
                "repl-open: the REPL buffer could not be made", "repl-open: no such command",
                "repl-open: gave no answer"])
            s!"{words}" },
    { name :=
        "every answer of an open, none, a buffer and each refusal, reads back from the answer store's tree as itself, and another tree as nothing"
      run := do
        let answers : List (Option OpenAnswer) :=
          [none, some (.ok 7), some (.error .notARequest), some (.error (.noBackend "nobody")),
            some (.error (.noWorkspaceAt "/work/nowhere")), some (.error .notMade),
            some (.error .noRepl), some (.error .unanswered)]
        let back := answers.map fun answer => answerStore.decode (answerStore.encode answer)
        -- Compared by tree: an answer has no `BEq` of its own.
        let same :=
          (answers.zip back).all fun (answer, read) =>
            read.map OpenAnswer.encode == some (OpenAnswer.encode answer)
        let other := answerStore.decode (.list [.str "made"])
        saw (same && other.isNone) s!"{answers.length} answers; other {other.isSome}" },
    { name :=
        "ReplApi.open with no REPL registered says repl-open has no such command, and answers noRepl, the answer store left empty"
      run := do
        let echo :=
          (hostedDriver #[askingPackage]).map fun driver =>
            (hostedRan driver { command := askOpen }).loop.state.echo
        saw
            (echo ==
              some
                "repl-open: no such command / answered refused ReplApi.OpenRefusal.noRepl / left true")
            s!"{echo}" },
    { name :=
        "ReplApi.open over a repl-open that answers nothing answers unanswered, the answer store left empty"
      run := do
        let echo :=
          (hostedDriver #[askingPackage, mutePackage]).map fun driver =>
            (hostedRan driver { command := askOpen }).loop.state.echo
        saw (echo == some " / answered refused ReplApi.OpenRefusal.unanswered / left true")
            s!"{echo}" }]

end ReplApiTest
