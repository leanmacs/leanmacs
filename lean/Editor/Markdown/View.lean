import Editor.Api
import Editor.Columns
import Editor.Highlight
import Editor.Language
import Editor.Markdown.Doc
import Editor.Markdown.Parse

/-!
# A rendered Markdown view of a generated buffer

The core calls a package renders a Markdown document with
(`docs/design/text-and-display.md`, "Rendered markdown, as built"): two
that make a document and write nothing, two that write a whole buffer from
one, and two that keep documents on a buffer by key for an owner that
renders Markdown into parts of its buffer.

- **`Markdown.renderDocument source options`** parses `source` once
  through the syntax tree port (`Markdown.parse`), renders every block
  (`Markdown.render`) and measures each table into align-to stops, and
  answers the document: what `renderMarkdown` writes, with no buffer
  written.
- **`Markdown.appendDocument doc more`** extends `doc` with `more`: it
  parses only the document's tail (`Doc.tail`), renders only the tail's
  blocks (`Doc.extend`) and measures only their tables, and answers the
  document: what `appendMarkdown` writes, with no buffer written.
- **`BufferId.renderMarkdown id source options`** parses `source` once
  through the syntax tree port (`Markdown.parse`), renders every block
  (`Markdown.render`), measures each table into align-to stops, and writes
  the buffer from the document's rich-text description (`Doc.richText`) in
  one `BufferId.setRichText`: its whole text, spans, stops, wrap indents,
  links and foldable ranges. Then it keeps the document itself
  (`Buffer.markdown`), which that call dropped.
- **`BufferId.appendMarkdown id more`** extends the document the buffer
  holds with `more`: it parses only the document's tail (`Doc.tail`),
  renders only the tail's blocks (`Doc.extend`), measures only their
  tables, and writes the buffer from where its text first changes
  (`Doc.firstChanged`) with one `setRichText` from that start: no byte and
  no part before it is rewritten, and every part that reaches it, a heading
  fold that crosses it among them, is the new description's. It renders
  with the root and gap the document was first rendered with. Declaring the
  folds again keeps each range's toggled state by its key (`Fold.merge`).
  Each buffer call is the buffer's check, one of the two document calls,
  then the write (`apply`).
- **`BufferId.keepDocument id key doc`** keeps `doc` on the buffer under
  `key` (`Buffer.documents`), in place of any of that key, and `none`
  drops that key's alone; **`BufferId.document? id key`** reads it. These
  are the cache of an owner that renders a document into each of several
  parts of its buffer (`acp`'s conversation, a message a key), so the next
  render of a part extends its document and renders only its tail. Unlike
  `Buffer.markdown`, which claims to describe the whole buffer, no
  rich-text write drops them; they live as long as the buffer and are
  never encoded.

Every call that parses reads the language trees (`languageTrees`, the registry's): each
grammar's tree, with the queries read from its declared files, is a
language the text is parsed with (`languagesOf`), so a fence of that
language is highlighted, and a fence's capture is drawn in the face its
tree's captures and the shipped default give it (`Highlight.faceOf`).
Where no loop runs the command the view reads the shipped table's trees,
which hold no query (the library ships none), so the parse is refused
(`parse`): a rendered view needs the declared grammars' queries. The buffer is written inside `BufferId.writing`, so a
read-only buffer is written by its owner.

**Refusals** (`Refusal`) leave the buffer as it was: an absent buffer
(`buffer`), a parse the syntax tree port refused (`parse`, the one refusal
of the document calls), and an append to a buffer that holds no document
(`notRendered`). A keep on an absent buffer is refused `noSuchBuffer`.

**Tables are measured when they are applied**: each cell is measured with
the spans over it, through the display (`Columns.measureCells`), its
columns laid out past the widest cell of each column before and the wider
of the gap and a space (`Columns.starts`), and a stop put at each later
cell's first byte (`Columns.stopsAt`). The stops are kept on their block,
so a block kept by an append keeps its stops; a theme or font change
re-measures a table only when its block is rendered again.

## Where an addition goes

| Addition | Where |
|---|---|
| A part the view writes into the buffer | A field of `RichText` (`Editor/RichText.lean`), filled by `Doc.richText`; `apply` writes it with the rest |
| A part measured at apply time | `measure`, onto `Doc.Block` |
| A refusal | A constructor of `Refusal` |
| Another call that makes a document without writing a buffer | Beside `renderDocument` and `appendDocument`, answering `Except Refusal Doc`; a buffer call over it checks the buffer, then `apply` |
| Another thing kept per part of a buffer | Beside `Buffer.documents` (`Editor/State.lean`), with a state request of its own, never on `Buffer.markdown` |

Pinned by `ModelTest.markdownViewChecks`, `ModelTest.markdownTableViewChecks`,
`ModelTest.markdownAppendChecks` and `ModelTest.markdownDocumentChecks`
(`ModelTest/Editor/Markdown/View.lean`),
on the stepped loop over the models, the syntax tree model answering the
fixtures' canned layers.
-/

namespace Editor.Markdown

/-- Why a rendered view was refused. -/
inductive Refusal where
  /-- The buffer was refused: there is none of the id. -/
  | buffer (refusal : BufferRefusal)
  /-- The buffer holds no rendered document to append to. -/
  | notRendered
  /-- The syntax tree port refused the parse. -/
  | parse (refusal : SyntaxTreeError)

/-- The language trees as the view reads them: each grammar's tree, the
language entries', config's over the shipped ones, then the declared
grammars', with the queries read from their files (`RegistryRequest.languageTrees`);
the shipped table's trees where no loop runs the command. -/
def languageTable : EditorM (List Mode.SyntaxTree) := do
  match ← RegistryRequest.ask .languageTrees with
  | some trees =>
    return trees
  | none =>
    return Language.shipped.toList.map (·.syntaxTree)

/-- The face a capture named `name` of a layer of `grammar` is drawn in, by
the captures of `trees`' first tree of that grammar over the shipped
default. -/
def facesOf (trees : List Mode.SyntaxTree) (grammar name : String) : Option FaceName :=
  match trees.find? (·.grammar == grammar) with
  | some tree => Highlight.faceOf tree.captures name
  | none => none

/-- `block`'s tables measured into align-to stops at offsets of its piece,
with `gap` between a column's widest cell and the next ("Tables are measured
when they are applied", in the module docs). -/
def measure (gap : Nat) (block : Doc.Block) : DisplayM Doc.Block := do
  if block.piece.tables.isEmpty then
    return block
  let piece := block.piece
  let cellQuery (start stop : Nat) : Display.MeasureQuery :=
    { text := RichText.bytes piece.text start stop
      decorations :=
        piece.spans.filterMap fun span =>
          if span.start < stop && start < span.stop then
            some
              { span with
                start := max span.start start - start
                stop := min span.stop stop - start }
          else none }
  let gap := max gap (← Display.measure { text := " " })
  let stops ←
    piece.tables.foldlM
        (fun stops table => do
          let widths ←
            Columns.measureCells (table.rows.map (·.map fun (start, stop) => cellQuery start stop))
          return stops ++
              Columns.stopsAt (table.rows.map (·.map (·.1))) (Columns.starts widths gap))
        #[]
  return { block with stops }

/-- `doc` with the tables of each block from `first` on measured. -/
def measureFrom (doc : Doc) (first : Nat) : DisplayM Doc := do
  let blocks ←
    doc.blocks.zipIdx.mapM fun (block, index) =>
        if index < first then pure block else measure doc.gap block
  return { doc with blocks }

/-- Renders `source`, a Markdown document, into a document without writing a
buffer (the module docs): parsed once through the syntax tree port, every
block rendered with `options` and the language table's faces, and its
tables measured. Refused with `parse` for a parse the port refused. -/
def renderDocument (source : String) (options : Options := {}) : EditorM (Except Refusal Doc) := do
  let table ← languageTable
  match ← SyntaxTree.lift (Markdown.parse table source) with
  | .error refusal =>
    return .error (.parse refusal)
  | .ok layers =>
    let doc := Markdown.render { options with faces := facesOf table } source layers
    return .ok (← measureFrom doc 0)

/-- `doc` with `more` appended, without writing a buffer (the module docs):
only its tail parsed and its blocks rendered (`Doc.extend`), with the root
and gap it was first rendered with, and their tables measured. Refused with
`parse` for a parse the port refused. -/
def appendDocument (doc : Doc) (more : String) : EditorM (Except Refusal Doc) := do
  let table ← languageTable
  match ← SyntaxTree.lift (Markdown.parse table (doc.tail more)) with
  | .error refusal =>
    return .error (.parse refusal)
  | .ok layers =>
    let extended := doc.extend more layers (facesOf table)
    -- The tail's first block is at the old last block's index, and at 0
    -- when the old document has no block, which `0 - 1` is on `Nat`.
    return .ok (← measureFrom extended (doc.blocks.size - 1))

/-- Writes `doc` into the buffer `id` from the byte `start` on: one
`setRichText` of its rich-text description (`Doc.richText`), which keeps
every part before `start` and takes the rest, the heading folds that cross
`start` among them, then the document. -/
def apply (id : BufferId) (doc : Doc) (start : Nat) : EditorM (Except Refusal Unit) := do
  match ← id.setRichText doc.richText start with
  | .error refusal =>
    return .error (.buffer refusal)
  | .ok () =>
    discard <| EditorState.ask (.setMarkdown id (some doc))
    return .ok ()

end Editor.Markdown

namespace Editor.BufferId

open Markdown

/-- Renders `source`, a Markdown document, into the buffer `id`, in place
of its text and its parts (the module docs): parsed once through the
syntax tree port, every block rendered with `options` and the language
table's faces, its tables measured, and the buffer written inside
`BufferId.writing`, the document kept for `appendMarkdown`. Refused, with the
buffer as it was, with `buffer` for an absent buffer and `parse` for a
parse the port refused. -/
def renderMarkdown (id : BufferId) (source : String) (options : Options := {}) :
    EditorM (Except Refusal Unit) := do
  let some _ := (← editorState).buffer? id | return .error (.buffer (.noSuchBuffer id))
  match ← renderDocument source options with
  | .error refusal =>
    return .error refusal
  | .ok doc =>
    Markdown.apply id doc 0

/-- Appends `more` to the Markdown document the buffer `id` holds (the
module docs): only the document's tail parsed and its blocks rendered, with
the root and gap it was first rendered with, their tables measured, and the
buffer's text rewritten from where it first changes. Refused, with the
buffer as it was, with `buffer` for an absent buffer, `notRendered` for one
that holds no document, and `parse` for a parse the port refused. -/
def appendMarkdown (id : BufferId) (more : String) : EditorM (Except Refusal Unit) := do
  let some buffer := (← editorState).buffer? id | return .error (.buffer (.noSuchBuffer id))
  let some old := buffer.markdown | return .error .notRendered
  match ← appendDocument old more with
  | .error refusal =>
    return .error refusal
  | .ok doc =>
    Markdown.apply id doc (Doc.firstChanged old doc)

/-- Keeps `doc` as the buffer `id`'s rendered document of the key `key`, in
place of any of that key, or drops that key's with `none` (the module
docs). No rich-text write drops it. Refused, with the buffer as it was,
with `noSuchBuffer` for a buffer there is none of. -/
def keepDocument (id : BufferId) (key : String) (doc : Option Doc) :
    EditorM (Except BufferRefusal Unit) :=
  EditorState.ask (.keepDocument id key doc)

/-- The rendered document the buffer `id` keeps under `key`, if it keeps
one; `none` for a buffer there is none of. -/
def document? (id : BufferId) (key : String) : EditorM (Option Doc) := do
  let some buffer := (← editorState).buffer? id | return none
  return (buffer.documents.find? (·.1 == key)).map (·.2)

end Editor.BufferId
