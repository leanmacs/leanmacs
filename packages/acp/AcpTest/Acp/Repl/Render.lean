import Acp.Repl.Render
import AcpTest.Check
import AgentsApiTest.Fake

/-!
# Model tests: `Acp/Repl/Render.lean`

`replRenderChecks`: a drawn item as the REPL shows it, pure. A tool call is
exactly what the view draws for the chat, its output cut at the view's
line count and its references resolved against the session's root; a
pending permission request is the view's, each option span running
`agent-answer <ticket> <option-id> <n>`, `n` the REPL session's number,
every other part as the view drew it (repl-mode phase 5's **criterion 4**,
the pure half); a call's hidden-lines span runs `agent-show-output <id>
<n>`, and a call shown whole is drawn with its output uncut (repl-mode
phase 6).
-/

namespace AcpTest

open AgentsApi
open AgentsApiTest
open Acp.Repl

/-- The checks of `Acp/Repl/Render.lean`. -/
def replRenderChecks : List Check :=
  [{  name :=
        "a tool call is drawn as the view draws it for the chat, cut at the view's line count, against the session's root"
      run := do
        let view := Acp.Conversation.defaultView
        let drawn := draw view 3 (some "/work/example") (.toolCall Fake.editCompleted)
        saw
            (drawn ==
              view.toolCall Fake.editCompleted
                { limit := some view.outputLines, root := some "/work/example" })
            drawn.text },
    { name :=
        "a pending permission request's option spans run agent-answer <ticket> <option-id> <n>, every other part as the view drew it"
      run := do
        let view := Acp.Conversation.defaultView
        let chat := view.permission 1 Fake.editAsked Fake.adapterOptions .pending
        let drawn := draw view 3 none (.permission 1 Fake.editAsked Fake.adapterOptions .pending)
        let answers :=
          drawn.links.filterMap fun link =>
            match link.target with
            | .command { command, arguments } =>
              if command == Acp.Conversation.answerName then some arguments else none
            | _ => none
        saw
            (drawn.text == chat.text && drawn.spans == chat.spans &&
              drawn.links.size == chat.links.size &&
              answers.toList ==
                Fake.adapterOptions.toList.map fun option => [.nat 1, .str option.id, .nat 3])
            s!"{repr answers}" },
    { name :=
        "a call's hidden-lines span runs agent-show-output <id> <n>, and a call shown whole is drawn with its output uncut"
      run := do
        let view := Acp.Conversation.defaultView
        let long :=
          { Fake.bashRunning with
            content := #[.text (String.intercalate "\n" ((List.range 40).map toString))] }
        let cut := draw view 3 none (.toolCall long)
        let whole := draw view 3 none (.wholeCall long)
        let shows :=
          cut.links.filterMap fun link =>
            match link.target with
            | .command { command, arguments } =>
              if command == Acp.Conversation.showOutputName then some arguments else none
            | _ => none
        saw
            (shows == #[[.str long.id, .nat 3]] &&
              whole.text == (view.toolCall long { limit := none }).text)
            s!"{repr shows}" }]

end AcpTest
