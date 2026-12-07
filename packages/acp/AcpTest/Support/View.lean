import Acp.Conversation.View
import Editor.RichText

/-!
# Test support: the rows of a description and a printed tool call

What more than one of `acp`'s test modules reads a conversation's text
with: `textRows`, the rows of a terminated description, which the view,
queue and list checks read; and `printed`, a tool call whose output is a
given number of numbered lines (agent-chat-interface phase 3), which the
view checks and the linked test use.
-/

namespace AcpTest

open AgentsApi
open Editor (RichText)

/-- The rows of `rich`'s text, each without its line feed: a terminated text
(`ConversationView.terminated`) is one row a line feed. -/
def textRows (rich : RichText) : Array String :=
  if rich.text.isEmpty then #[] else (rich.text.splitOn "\n").toArray.pop

/-- `n` lines of output, `line 1` to `line <n>`, each ended by a line feed. -/
def numberedLines (n : Nat) : String :=
  String.join ((List.range n).map fun index => s!"line {index + 1}\n")

/-- A shell command `call-bash-2` that printed `numberedLines n`, with no
location. -/
def printed (n : Nat) : ToolCall :=
  { id := "call-bash-2", title := "Run the tests", kind := "execute", status := "completed"
    content := #[.text (numberedLines n)] }

end AcpTest
