import Editor.Text
import Editor.Text.Columns
import LspApi.Position

/-!
# A document's changes from the edit log, pure

The changes a session is sent for one version of a document
(`docs/design/language-servers.md`, "Sessions from Lean, as built"), pure
over what the editor side read (`Lsp/Session.lean`), and pinned by
`LspTest.syncChecks`:

- **Incremental**, from the patch of the buffer's text since the last
  version's revision (`TextId.changesSince`): each edit becomes an edit of
  its old span, whose points, which count bytes, are converted to the
  session's encoding over the rows of the last version's text
  (`Editor.Columns`), with the new span's text. The changes are in reverse
  order of position, the last edit first: the protocol applies a list of
  changes in sequence, and the edits do not overlap, so each range read in
  the old text stays a range of the text the changes before it left.
- **Full**: the whole text now.
-/

namespace Lsp.Session.Sync

open LspApi

/-- The column `bytes` bytes into `row`, counted in `encoding`: UTF-16 code
units, or the bytes as they are. -/
def column (encoding : Encoding) (row : String) (bytes : Nat) : Nat :=
  match encoding with
  | .utf16 => Editor.Columns.utf16OfByte row bytes
  | .utf8 => bytes

/-- The position of the point `point`, its column in bytes, in `encoding`,
over `rowAt`, the rows of the text it is a point of. -/
def position (encoding : Encoding) (rowAt : Nat → String) (point : Editor.Point) : Position :=
  { line := point.row, character := column encoding (rowAt point.row) point.column }

/-- The incremental changes of `edits`, each an edit of the patch with the
text of its new span, over `rowAt`, the rows of the text before them, in
`encoding`: the last edit first (the module docs). -/
def incremental (encoding : Encoding) (rowAt : Nat → String)
    (edits : Array (Editor.Edit × String)) : Array Change :=
  edits.reverse.map fun (edit, text) =>
    .edit
      { start := position encoding rowAt edit.old.startPoint
        stop := position encoding rowAt edit.old.stopPoint } text

/-- The full change: the whole text `text`. -/
def full (text : String) : Array Change :=
  #[.whole text]

end Lsp.Session.Sync
