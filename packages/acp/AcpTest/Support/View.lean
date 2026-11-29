import Acp.Conversation.Render
import Acp.Conversation.View
import Editor.RichText

/-!
# Test support: a styled view and the rows of a description

What more than one of `acp`'s test modules reads a conversation's text
with: `textRows`, the rows of a terminated description, and `styled`, a
config view built from the default with its `message` field replaced by one
that carries a face, a link and a fold (**criterion 1** of the
agent-chat-interface roadmap's phase 1), which the render and redraw
checks and the linked test of the buffer all use; and `markdownish`, a
canned lookup of a conversation's rendered Markdown that gives each prompt
and message a description with a prose span, a stop, a link and a fold
`code 1` built from its text (phase 2), which the redraw checks use; and
`printed`, a tool call whose output is a given number of numbered lines
(phase 3), which the view, render and redraw checks and the linked test
use.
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
    message := fun text _ =>
      let first := min 4 text.utf8ByteSize
      { text := text ++ "\n", spans := #[{ start := 0, stop := first, face := styledFace }]
        links := #[{ start := 0, stop := first, target := .url styledUrl }]
        folds := #[{ start := 0, stop := text.utf8ByteSize, key := "message", text := "…" }] } }

/-- The URL `markdownish` links each prompt's and message's first bytes to. -/
def markdownishUrl : String :=
  "https://example.invalid/x"

/-- A description as the core's rendered Markdown of `text` might be, built
from it: its text under one `text.prose` span, an align-to stop at its
first byte, a link to `markdownishUrl` over its first four bytes (or all
of them, when it has fewer) and a fold keyed `code 1` over all of it, as
every rendered document numbers its first fence's. -/
def markdownishOf (text : String) : RichText :=
  let first := min 4 text.utf8ByteSize
  { text, spans := #[{ start := 0, stop := text.utf8ByteSize, face := ⟨"text.prose"⟩ }]
    stops := #[{ offset := 0, x := 40 }]
    links := #[{ start := 0, stop := first, target := .url markdownishUrl }]
    folds := #[{ start := 0, stop := text.utf8ByteSize, key := "code 1", text := "…" }] }

/-- A canned lookup of `conversation`'s rendered Markdown (`Rendered`): each
prompt's, message's and replayed user's message's description
`markdownishOf` its text, and none for any other item. -/
def markdownish (conversation : Acp.Conversation) : Acp.Conversation.Rendered := fun index =>
  (conversation.items[index]?.bind Acp.Conversation.markdownOf?).map markdownishOf

/-- `n` lines of output, `line 1` to `line <n>`, each ended by a line feed. -/
def numberedLines (n : Nat) : String :=
  String.join ((List.range n).map fun index => s!"line {index + 1}\n")

/-- A shell command `call-bash-2` that printed `numberedLines n`, with no
location. -/
def printed (n : Nat) : ToolCall :=
  { id := "call-bash-2", title := "Run the tests", kind := "execute", status := "completed"
    content := #[.text (numberedLines n)] }

end AcpTest
