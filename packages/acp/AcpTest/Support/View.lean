import Acp.Conversation.View
import Editor.RichText

/-!
# Test support: a styled view and the rows of a description

What more than one of `acp`'s test modules reads a conversation's text
with: `textRows`, the rows of a terminated description, and `styled`, a
config view built from the default with its `message` field replaced by one
that carries a face, a link and a fold (**criterion 1** of the
agent-chat-interface roadmap's phase 1), which the render and redraw
checks and the linked test of the buffer all use.
-/

namespace AcpTest

open AgentsApi
open Editor (RichText)

/-- The rows of `rich`'s text, each without its line feed: a terminated text
(`ConversationView.terminated`) is one row a line feed. -/
def textRows (rich : RichText) : Array String :=
  if rich.text.isEmpty then #[] else (rich.text.splitOn "\n").toArray.pop

/-- The face `styled` draws a message's first bytes in. -/
def styledFace : Editor.FaceName :=
  ⟨"agent.message"⟩

/-- The URL `styled` links a message's first bytes to. -/
def styledUrl : String :=
  "https://example.invalid"

/-- A config view built from the default with the message field replaced:
a message's text, a span of `styledFace` and a link to `styledUrl` over its
first four bytes (or all of them, when it has fewer), and a fold keyed
`message` over its text. -/
def styled : ConversationView :=
  { Acp.Conversation.defaultView with
    message := fun text =>
      let first := min 4 text.utf8ByteSize
      { text := text ++ "\n", spans := #[{ start := 0, stop := first, face := styledFace }]
        links := #[{ start := 0, stop := first, target := .url styledUrl }]
        folds := #[{ start := 0, stop := text.utf8ByteSize, key := "message", text := "…" }] } }

end AcpTest
