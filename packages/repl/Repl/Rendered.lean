import Editor.Markdown.View
import Repl.Render
import ReplApi.Session
import Std.Data.HashMap
import Std.Data.HashSet

/-!
# A REPL's Markdown items rendered

Each Markdown item of a REPL's transcript is rendered through the core's
rendered-markdown view (`Editor/Markdown/View.lean`), and its description
handed to the layout as data (`Render.Rendered`, `Repl/Render.lean`). Moved
from acp's former `Acp/Conversation/Rendered.lean` (deleted in repl-mode
phase 7) and generalised from a
conversation's prompts and messages to repl-api items.

- **A backend's URLs** (`guardUrls`): a backend that names the command its
  URLs run (`Registration.urlCommand`) has each link of its rendered items
  whose target is a URL turned into a span running that command with the
  URL as its one argument, so its own guard asks before the URL is opened;
  with none, a URL stays a URL.

- **One document an item, kept on the buffer.** The document of the item
  of the item key `k` (`Render.itemKey`) is kept on the REPL's buffer under
  `repl item <k>` (`documentKey`; `BufferId.keepDocument`). A buffer holds
  many items, each its own document, and its rich-text writes, the
  redraw's splices among them, drop no kept document. The documents live
  as long as the buffer, in process, and are never encoded: a record holds
  its items' text alone.
- **The extend rule** (`step`). A document whose source is the item's text
  is kept as it is; one whose source is a proper prefix of it, as a
  streamed item's is after an `append`, is extended by the rest
  (`Markdown.appendDocument`), so only its tail's blocks render again; any
  other, or none, is rendered whole (`Markdown.renderDocument`) with
  `options`. Extending a document whose source is a prefix of the text
  describes what rendering the whole text does (`Doc.extend`), so a stale
  one is a correct start.
- **The options** (`options`): a relative `path:line` resolves against the
  session's directory, a `.directory` or `.workspace` context's path (none
  for `.editor`, which links no relative path), and a `file:` URL is
  followed as the location of its path (`FileUrls.location`), opened in
  the editor and never handed to the system opener. Any other URL stays a
  URL, followed through `link-follow`'s check and the `url-open` job.
- **A refused parse** drops the item's document and answers none, so the
  item is drawn as its source: a parse is refused wherever no Markdown
  grammar is registered.
- **Only what a redraw writes is rendered** (`renderPieces`): the Markdown
  items among the keys `Redraw.renders` names, the same list the plan
  writes, so an unchanged item renders nothing. `kept` reads without
  rendering, for the positions a command reads (`Redraw.layoutFor`): each
  Markdown item's kept document's description when its source is the
  item's text, and none otherwise.

Pinned by `ReplTest.renderedChecks`, on the stepped loop over the models,
and in the buffer by the linked test's `renderedChecks`.
-/

namespace Repl.Rendered

open Editor
open Editor.Markdown
open ReplApi

/-- What rendering an item's text does with the document held for it (the
module docs). -/
inductive Step where
  /-- The document is of the text already. -/
  | keep (doc : Doc)
  /-- The document's source is a proper prefix of the text: extend it by
  `more`, the rest. -/
  | extend (doc : Doc) (more : String)
  /-- Render the text whole. -/
  | render

/-- The step from `held`, the document held for an item, to `text`, its text
now (the module docs). -/
def step (held : Option Doc) (text : String) : Step :=
  match held with
  | .none => .render
  | .some doc =>
    if doc.source == text then .keep doc
    else
      if text.startsWith doc.source then
        .extend doc (RichText.bytes text doc.source.utf8ByteSize text.utf8ByteSize)
      else .render

/-- The options an item of a session started in `context` is rendered with
(the module docs): its directory the root, none for the editor, and a
`file:` URL followed as the location of its path. -/
def options : Context → Options
  | .editor => { fileUrls := .location }
  | .directory path | .workspace path => { root := some ⟨path⟩, fileUrls := .location }

/-- The key the document of the item of the item key `key` is kept under on
the buffer: `repl item <key>`. -/
def documentKey (key : String) : String :=
  s!"repl item {key}"

/-- Renders `text`, the Markdown of the item of the item key `key`, with the
options of `context`, from the document the buffer `id` keeps for it
(`step`), and keeps the result; answers its rich text, or none with the
item's document dropped when the parse was refused (the module docs). -/
def renderItem (id : BufferId) (context : Context) (key text : String) :
    EditorM (Option RichText) := do
  let made ←
    match step (← id.document? (documentKey key)) text with
    | .keep doc =>
      pure (.ok doc)
    | .extend doc more =>
      Markdown.appendDocument doc more
    | .render =>
      Markdown.renderDocument text (options context)
  match made with
  | .ok doc =>
    discard <| id.keepDocument (documentKey key) (some doc)
    return some doc.richText
  | .error _ =>
    discard <| id.keepDocument (documentKey key) .none
    return .none

/-- `target` guarded by the command `command`: a URL is that command with the
URL as its one argument; any other target is as it is. -/
def guarded (command : String) : LinkTarget → LinkTarget
  | .url url => .command { command, arguments := [.str url] }
  | target => target

/-- `rich` with every URL link run through `command`, a backend's URL
command, its text and every other part as they are; with none, `rich` as
it is (the module docs). -/
def guardUrls (command : Option String) (rich : RichText) : RichText :=
  match command with
  | none => rich
  | some command =>
    { rich with
      links := rich.links.map fun link => { link with target := guarded command link.target } }

/-- The item key and Markdown source of `piece`, if it is a Markdown item. -/
def markdownOf? (piece : Render.Piece) : Option (String × String) :=
  match piece.source with
  | .item key { content := .markdown source, .. } => some (key, source)
  | _ => .none

/-- The rendered Markdown of the Markdown items among `pieces` whose keys are
among `keys`, each rendered into the buffer `id`'s documents with the
options of `context` (`renderItem`), its URLs guarded by `urlCommand`
(`guardUrls`); none for every other item (the module docs). -/
def renderPieces (id : BufferId) (context : Context) (pieces : Array Render.Piece)
    (keys : Array Render.Piece.Key) (urlCommand : Option String := none) :
    EditorM Render.Rendered := do
  let wanted : Std.HashSet Render.Piece.Key := Std.HashSet.ofArray keys
  let mut found : Std.HashMap String RichText := {}
  for piece in pieces do
    if let some (key, source) := markdownOf? piece then
      if wanted.contains piece.key then
        if let some rich← renderItem id context key source then
          found := found.insert key (guardUrls urlCommand rich)
  return fun key => found[key]?

/-- The rendered Markdown of the Markdown items among `pieces` as the buffer
`id` keeps it, rendering nothing: each item's kept document's rich text when
its source is the item's text, and none otherwise (the module docs). -/
def kept (id : BufferId) (pieces : Array Render.Piece) : EditorM Render.Rendered := do
  let mut found : Std.HashMap String RichText := {}
  for piece in pieces do
    if let some (key, source) := markdownOf? piece then
      if let some doc← id.document? (documentKey key) then
        if doc.source == source then
          found := found.insert key doc.richText
  return fun key => found[key]?

end Repl.Rendered
