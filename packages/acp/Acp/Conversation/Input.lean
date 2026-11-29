import Acp.Conversation.View
import Editor.RichText

/-!
# A conversation buffer's input region

The rules of the input region at the end of a conversation buffer
(`docs/design/agent-hosting.md`, "The input region"), pure. The effectful
side, which reads and clears the region, is `Acp/Conversation.lean`'s.

- **The layout.** The buffer's generated part is the transcript (the
  header, its empty row and the items, each ended by a line feed) followed
  by the marker `-- prompt: ` (`marker`), with no line feed. The core's
  editable tail (`BufferId.setEditableFrom`) starts at the marker's end, so
  the input region is whatever the user types after the marker, on its row
  and on any rows below. With no line feed after the marker, ordinary
  editing reaches an empty region: an insert at the boundary is the tail's,
  `o` on the marker row opens a row of its own, and a backspace at the
  region's start, which would delete the marker's last byte, is refused
  by the core's guard, as an edit of the marker row that starts in the
  marker is. The `-- ` matches the conversation's other notes.
- **The input area** (`inInput`) is the marker row and the region: a head
  at or after the transcript's end. There `activate` (`RET`) sends the
  region; anywhere before it, it follows the tool call on the row.
- **The send** trims the region's surrounding ASCII whitespace
  (`promptOf?`), so a draft started with `o` sends without its leading line
  feed; a blank region sends nothing. The send is `agent-prompt`'s, its
  refusals the same text; once it started, the region is cleared.
- **No Markdown in the region.** The region is never handed to the
  rendered-markdown view, the core places no part in an editable tail, and
  the marker's one span stops at the boundary, so what the user types is
  drawn as plain text in the buffer's default face.

Pinned by `AcpTest.inputChecks`.
-/

namespace Acp.Conversation.Input

open Editor (RichText)

/-- The marker that ends the generated part of a conversation buffer: the
text `-- prompt: `, with no line feed, under one span of `turnFace` that
stops at its end, the boundary (the module docs). -/
def marker : RichText :=
  faced turnFace "-- prompt: "

/-- The marker's byte length: how far the generated part's end is past the
transcript's. -/
def markerBytes : Nat :=
  marker.text.utf8ByteSize

/-- Whether a head at `head` is in the input area, the marker row and the
region: at or after the transcript's end, `transcriptEnd` (the module
docs). -/
def inInput (head transcriptEnd : Nat) : Bool :=
  transcriptEnd ≤ head

/-- The prompt the region's text `region` sends: the text with its
surrounding ASCII whitespace trimmed, or none when that leaves nothing (the
module docs). -/
def promptOf? (region : String) : Option String :=
  let trimmed := region.trimAscii.toString
  if trimmed.isEmpty then none else some trimmed

end Acp.Conversation.Input
