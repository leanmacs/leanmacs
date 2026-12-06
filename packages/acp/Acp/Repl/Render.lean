import Acp.Conversation.View
import Acp.Repl.Map

/-!
# acp as a REPL backend: drawing a tool call or a permission request

How an item the conversation's view draws (`Drawn`, `Acp/Repl/Map.lean`)
becomes a REPL item's rich text (docs/design/agent-hosting.md, "acp as a
REPL backend, as built"), pure:

- **A tool call** is drawn by the chosen view's `toolCall`, as the chat
  draws it: with its fold, its location's span and its output cut at the
  view's own line count (`ToolCallShown`), its references resolved against
  the session's root. The REPL scopes its fold keys by item.
- **A permission request** is drawn by the view's `permission`, with where
  it stands, and each of its option spans, which run `agent-answer <ticket>
  <option-id>` in the chat, is retargeted (`retarget`) to
  `agent-answer <ticket> <option-id> <n>`, `n` the REPL session's number,
  so the answer finds its session by number and not from the calling
  buffer, which is no conversation's.

Pinned by `AcpTest.replRenderChecks`.
-/

namespace Acp.Repl

open AgentsApi
open Editor (RichText Link LinkTarget)

/-- `rich` with each link that runs `agent-answer <ticket> <option-id>` made
to run `agent-answer <ticket> <option-id> <session>`; every other part as it
was. -/
def retarget (session : Nat) (rich : RichText) : RichText :=
  { rich with
    links :=
      rich.links.map fun link =>
        match link.target with
        | .command { command, arguments := [.nat ticket, .str option] } =>
          if command == Acp.Conversation.answerName then
            { link with
              target :=
                .command { command, arguments := [.nat ticket, .str option, .nat session] } }
          else link
        | _ => link }

/-- `drawn` as `view` draws it for the REPL session `session`, whose root is
`root` (the module docs). -/
def draw (view : ConversationView) (session : Nat) (root : Option System.FilePath) :
    Drawn → RichText
  | .toolCall call => view.toolCall call { limit := some view.outputLines, root }
  | .permission ticket call options state =>
    retarget session (view.permission ticket call options state)

end Acp.Repl
