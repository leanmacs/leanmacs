import Editor.Text.Columns
import LspApi.Position

/-!
# The tests of `lsp`: applying a document's changes

A server's side of a document's changes, written for the tests: what a
server makes of a list of changes, applied in sequence, each range read in
the text the changes before it left, its positions in the session's
encoding, clamped as the protocol says (`applyChanges`). The model tests of
`Lsp/Session/Sync.lean` and the linked checks of the sessions
(`LspTest/Linked/Lsp/Session.lean`) both hold the changes sent to it: the
text it gives is the buffer's.
-/

namespace LspTest

open LspApi

/-- The byte offset of `position`, in `encoding`, in `text`: the text's end
for a line past its last. -/
def offsetIn (encoding : Encoding) (text : String) (position : Position) : Nat :=
  let rows := text.splitOn "\n"
  let before := (rows.take position.line).foldl (fun total row => total + row.utf8ByteSize + 1) 0
  match rows[position.line]? with
  | none => text.utf8ByteSize
  | some row =>
    before +
      match encoding with
      | .utf16 => Editor.Columns.byteOfUtf16 row position.character
      | .utf8 => Editor.Columns.byteOfUtf8 row position.character

/-- `text` after `change`. -/
def applyChange (encoding : Encoding) (text : String) : Change → String
  | .whole whole => whole
  | .edit range inserted =>
    let bytes := text.toUTF8
    let start := offsetIn encoding text range.start
    let stop := max start (offsetIn encoding text range.stop)
    String.fromUTF8! (bytes.extract 0 start) ++ inserted ++
      String.fromUTF8! (bytes.extract stop bytes.size)

/-- `text` after `changes`, applied in sequence. -/
def applyChanges (encoding : Encoding) (text : String) (changes : Array Change) : String :=
  changes.foldl (applyChange encoding) text

end LspTest
