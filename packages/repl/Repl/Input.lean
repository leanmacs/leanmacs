import Editor.RichText

/-!
# A REPL buffer's input region

The rules of the input region at the end of a REPL buffer
(docs/design/repl.md, "The REPL buffer"), pure, lifted from acp's former
conversation buffer's (`Acp/Conversation/Input.lean`, deleted in repl-mode
phase 7) with its marker changed. The effectful side, which reads and clears the region, is
`Repl.lean`'s.

- **The layout.** The buffer's generated part is the transcript, each row
  ended by a line feed, followed by the marker `> ` (`marker`, comint's and
  ielm's prompt), with no line feed. The core's editable tail
  (`BufferId.setEditableFrom`) starts at the marker's end, so the input
  region is whatever the user types after the marker, on its row and on any
  rows below. With no line feed after the marker, ordinary editing reaches
  an empty region: an insert at the boundary is the tail's, `o` on the
  marker row opens a row of its own, and a backspace at the region's start
  is refused by the core's guard, as an edit of the marker row that starts
  in the marker is.
- **The input area** (`inInput`) is the marker row and the region: a head
  at or after the transcript's end. There `activate` (`RET`) sends the
  region; anywhere before it, it goes back to the region.
- **The send** trims the region's surrounding ASCII whitespace
  (`inputOf?`), so a draft started with `o` sends without its leading line
  feed; a blank region sends nothing.
- **Nothing drawn in the region.** The core places no part in an editable
  tail, and the marker's one span stops at the boundary, so what the user
  types is drawn as plain text in the buffer's default face.

Pinned by `ReplTest.inputChecks`.
-/

namespace Repl.Input

open Editor (FaceName RichText)

/-- The face of the marker and of the `> ` before each sent input. -/
def promptFace : FaceName :=
  ⟨"repl.prompt"⟩

/-- The marker that ends the generated part of a REPL buffer: the text `> `,
with no line feed, under one span of `promptFace` that stops at its end, the
boundary (the module docs). -/
def marker : RichText :=
  { text := "> ", spans := #[{ start := 0, stop := "> ".utf8ByteSize, face := promptFace }] }

/-- The marker's byte length: how far the generated part's end is past the
transcript's. -/
def markerBytes : Nat :=
  marker.text.utf8ByteSize

/-- Whether a head at `head` is in the input area, the marker row and the
region: at or after the transcript's end, `transcriptEnd` (the module
docs). -/
def inInput (head transcriptEnd : Nat) : Bool :=
  transcriptEnd ≤ head

/-- The input the region's text `region` sends: the text with its
surrounding ASCII whitespace trimmed, or none when that leaves nothing (the
module docs). -/
def inputOf? (region : String) : Option String :=
  let trimmed := region.trimAscii.toString
  if trimmed.isEmpty then none else some trimmed

end Repl.Input
