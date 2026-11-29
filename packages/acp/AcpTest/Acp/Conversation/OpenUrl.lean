import Acp.Conversation.OpenUrl
import Acp.Conversation.References
import AcpTest.Check
import Editor.Api
import Editor.Links
import Editor.Role
import Editor.Test.Driver
import Editor.Test.Hosted
import Editor.Test.Minibuffer
import Editor.Test.Models
import Editor.Test.Prompts

/-!
# Model tests: `Acp/Conversation/OpenUrl.lean`

`openUrlChecks`: following an agent's guarded URL link
(agent-chat-interface phase 6's **criterion 4**, acp's half), on a hosted
driver over the core's test kit's minibuffer, the core's links mode
(`Links.setup`) and acp's two commands, in a read-only buffer whose one
link is the guarded target of `openUrl`. `activate` on the link asks
`Open <url>? (y or n) ` and hands nothing to the system opener; `y` or
`yes`, trimmed, in any case, hands exactly that URL to the opener's model
through the core's `url-open`; any other answer opens nothing and says so;
a cancelled prompt runs nothing; and a text that is no URL is refused
before any prompt. The test driver's root, `AcpTest/Model.lean`, runs them.
-/

namespace AcpTest

open Editor
open Editor.Test
open Acp.Conversation.References
open Acp.Conversation.OpenUrl

/-- The URL of the open-url checks' one link. -/
def openUrl : String :=
  "https://e.x/a b"

/-- The test package of the open-url checks: the core's links mode, acp's
two commands, `fill`, which makes the read-only buffer `agent` of one row
whose word is a link to `openUrl` guarded and shows it, and `refuse`, which
runs `agent-open-url` with the text `example.com`. -/
def openUrlPackage : Package :=
  { name := "open-url-test"
    setup := do
      Links.setup
      commandWith openUrlName openUrlCommand
      commandWith confirmUrlName confirmUrlCommand
      commandWith "fill" fun call => do
          let .ok id ← createBuffer "agent" "link\n" | return
          discard <| id.setLinks #[{ start := 0, stop := 4, target := guarded (.url openUrl) }]
          discard <| id.setReadOnly true
          discard <| call.target.window.id.show id
      commandWith "refuse" fun call =>
          openUrlCommand { call with arguments := [.str "example.com"] } }

/-- A hosted driver over the kit's minibuffer and `openUrlPackage`, `C-c f`
bound to `fill` and `C-c r` to `refuse`, the registry's active keymaps
first, so `activate` reaches the links mode on a link and the minibuffer's
mode in the minibuffer; `none` if making the state was refused. -/
def openUrlDriver : Option TestDriver :=
  let registry := hostedRegistry #[Minibuffer.package, openUrlPackage]
  let base :=
    hostedKeys registry [("C-c f", { command := "fill" }), ("C-c r", { command := "refuse" })]
  let keys :=
    { base with
      maps := fun state view =>
        registry.activeMaps TestScheme.scheme state view ++ base.maps state view }
  let jobs (name : String) : Option (List Argument → Work) :=
    (registry.findJob? name).map (·.registration.workWith registry.extensionsAt)
  (Loop.Driver.over keys jobs (EditorState.initial ⟨640, 480⟩) editorModel).toOption

/-- `openUrlDriver` with the buffer `agent` shown and `activate` pressed on
its link. -/
def openUrlAsked : Option TestDriver :=
  openUrlDriver.map fun driver => (fedTo driver (presses "C-c f" ++ rolePresses Role.activate)).1

/-- `openUrlAsked` answered `answer` and accepted, every job settled. -/
def openUrlAnswered (answer : String) : Option TestDriver :=
  openUrlAsked.map fun driver =>
    hostedSettled (fedTo driver ([.commit answer] ++ rolePresses Role.activate)).1

/-- The checks of `Acp/Conversation/OpenUrl.lean`. -/
def openUrlChecks : List Check :=
  [{  name :=
        "following an agent's URL link asks Open <url>? (y or n) and hands nothing to the opener"
      run := do
        let some asked := openUrlAsked | return false
        saw
            (asked.loop.state.prompt.map (·.label) == some (openLabel openUrl) &&
              asked.jobs.urlOpener.opened.isEmpty &&
              asked.pending.isEmpty)
            s!"{asked.loop.state.prompt.map (·.label)}; {asked.loop.state.echo}" },
    { name := "y or yes opens exactly that URL through url-open"
      run := do
        let answered := [" Yes ", "y"].filterMap openUrlAnswered
        saw
            (answered.length == 2 &&
              answered.all fun driver =>
                driver.jobs.urlOpener.opened == #[openUrl] && driver.loop.state.prompt.isNone)
            s!"{answered.map (·.jobs.urlOpener.opened)}" },
    { name := "any other answer opens nothing and says so"
      run := do
        let some answered := openUrlAnswered "n" | return false
        saw
            (answered.jobs.urlOpener.opened.isEmpty &&
              answered.loop.state.echo == s!"agent-open-url: did not open {openUrl}")
            answered.loop.state.echo },
    { name := "a cancelled prompt runs nothing"
      run := do
        let some asked := openUrlAsked | return false
        let cancelled := hostedSettled (fedTo asked (rolePresses Role.quit)).1
        saw
            (cancelled.loop.state.prompt.isNone && cancelled.jobs.urlOpener.opened.isEmpty &&
              !(cancelled.loop.state.echo.startsWith openUrlName))
            cancelled.loop.state.echo },
    { name := "a text that is no URL is refused before any prompt"
      run := do
        let some driver := openUrlDriver | return false
        let refused := hostedSettled (fedTo driver (presses "C-c r")).1
        saw
            (refused.loop.state.prompt.isNone && refused.jobs.urlOpener.opened.isEmpty &&
              refused.loop.state.echo == "agent-open-url: `example.com` is not a URL")
            refused.loop.state.echo }]

end AcpTest
