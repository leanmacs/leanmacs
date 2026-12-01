import Editor.Text
import Editor.Text.Columns
import LspApi.Position

/-!
# A server's positions as the editor's offsets

A position a language server gave, a line and a character in the session's
encoding (`LspApi.Position`), as a byte offset of the text a snapshot holds
(`docs/design/text-and-display.md`, "Positions"): the snapshot of the
revision the server reported against. It reads the line's row
(`SnapshotId.rowContent`), converts the character to a byte column with the
core's pure conversion, which clamps as the protocol says
(`Editor.Columns`), and asks the text port for the offset of that point in
bytes (`SnapshotId.offsetOf`).

- **UTF-16** counts code units: a character past the line's end is its end,
  and one between the two units of a character is that character's start.
- **UTF-8** needs only the line's own bytes: no units are counted, and the
  byte column is only snapped to a character's start and clamped.
- **A line past the last row** is the text's end.

Pinned by `LspTest.positionsChecks`, on the text model.
-/

namespace Lsp.Positions

open Editor
open LspApi

/-- The byte column of the character `character` of `row`, counted in
`encoding` (the module docs). -/
def byteColumn (encoding : Encoding) (row : String) (character : Nat) : Nat :=
  match encoding with
  | .utf16 => Columns.byteOfUtf16 row character
  | .utf8 => Columns.byteOfUtf8 row character

/-- The byte offset of `position`, in `encoding`, in the text `snapshot`
holds (the module docs). -/
def offsetOf (snapshot : SnapshotId) (encoding : Encoding) (position : Position) : TextM Nat := do
  if position.line ≥ (← snapshot.rowCount) then
    return ← snapshot.byteLength
  let row ← snapshot.rowContent position.line
  snapshot.offsetOf ⟨position.line, byteColumn encoding row position.character⟩

/-- The position of the byte offset `offset`, in `encoding`, in the text
`snapshot` holds: the other way. Refused as the port refuses an offset that
is not a position. -/
def positionOf (snapshot : SnapshotId) (encoding : Encoding) (offset : Nat) : TextM Position := do
  let point ← snapshot.pointOf offset
  let row ← snapshot.rowContent point.row
  let character :=
    match encoding with
    | .utf16 => Columns.utf16OfByte row point.column
    | .utf8 => point.column
  return { line := point.row, character }

end Lsp.Positions
