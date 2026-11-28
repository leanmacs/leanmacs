import Editor.Scene
import Lsp.Diagnostics
import Lsp.Diagnostics.Echo
import Lsp.Reported

/-!
# Every diagnostic at the cursor, in full

What `diagnostic-show` floats beside the cursor
(`docs/design/language-servers.md`, "Diagnostics shown, as built"), as
pure functions of the store's items carried to the buffer's revision.

- **Which** (`atCursorAll`): every item whose range holds the cursor, else
  every one whose start is on its row (`Echo.under`, the echo's rule),
  the most severe first, then in the order reported.
- **The text** (`floatText`): each diagnostic is a header line, its
  severity's word, then every line of its message as it was sent; a blank
  line separates two. Each header is a span in its severity's mark face
  (`Severity.markFace`), the float buffer's own spans.

Pinned by `LspTest.showChecks`.
-/

namespace Lsp.Diagnostics.Show

open Editor

/-- The items `diagnostic-show` floats for the cursor at `cursor` on the row
from `rowStart` up to `rowStop`, none on the last row (the module docs,
"Which"). -/
def atCursorAll (items : Array Reported.Item) (cursor rowStart : Nat) (rowStop : Option Nat) :
    Array Reported.Item :=
  (Echo.under items cursor rowStart rowStop).insertionSort fun a b =>
    rank a.severity > rank b.severity

/-- The float's text of `items`, and the spans of its headers (the module
docs, "The text"). -/
def floatText (items : Array Reported.Item) : String × Array Decoration :=
  Id.run do
    let mut text := ""
    let mut spans : Array Decoration := #[]
    for item in items do
      unless text.isEmpty do
        text := text ++ "\n\n"
      let header := Reported.severityWord item.severity
      let start := text.utf8ByteSize
      spans :=
        spans.push
          { start, stop := start + header.utf8ByteSize, face := Severity.markFace item.severity }
      text := text ++ header ++ "\n" ++ item.message
    return (text, spans)

end Lsp.Diagnostics.Show
