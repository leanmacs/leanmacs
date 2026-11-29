import Acp.Conversation.References
import Acp.Conversation.Render
import Editor.Markdown.View

/-!
# A conversation's prompts and messages rendered as Markdown

Each prompt, message and replayed user's message of a conversation
(`markdownOf?`) is rendered through the core's rendered-markdown view
(`Editor/Markdown/View.lean`), and its description handed to the view's
field as data (`Rendered`, `Acp/Conversation/Render.lean`).

- **One document an item, kept on the buffer.** The item at index `i`'s
  document is kept on the conversation's buffer under `item <i>`
  (`itemKey`; `BufferId.keepDocument`, `Buffer.documents`). A buffer
  holds many messages, each its own document, and its rich-text writes,
  the redraw's splices among them, drop no kept document. The documents
  live as long as the buffer, in process, and are never encoded: a
  conversation's store holds its items' text alone.
- **The extend rule** (`step`). A document whose source is the item's
  text is kept as it is; one whose source is a proper prefix of it, as a
  streamed reply's is after a chunk (`Conversation.apply`'s `.chunk` only
  appends), is extended by the rest (`Markdown.appendDocument`), so only
  its tail's blocks render again, counted by `Doc.rendered`; any other, or
  none, is rendered whole (`Markdown.renderDocument`) with `options`. A document
  whose source is a prefix of the text is always a correct start, since
  extending it describes what rendering the whole text does, so a stale
  one, after a resume into the buffer, is harmless.
- **Agent text launches nothing** (`options`). An item is rendered with
  the conversation's root, against which a `path:line` resolves, and with
  a `file:` URL followed as the location of its path (`FileUrls.location`,
  `Editor/Markdown/Target.lean`, "A `file:` URL"): following one opens the
  file in the editor, and never hands the URL to the system opener, which
  could start the program or run the script it names. The messages are
  the agent's text, a replayed user's message comes over the agent's
  stream too, and a prompt is rendered as a message is, while a link's text
  hides its destination. The document keeps the option, so an extended one
  follows its tail's links alike. Any other URL (`https`, `mailto`) is
  still a URL in the document, but the description the view is handed
  (`described`, which `renderItem` and `kept` give) has every URL target
  guarded (`References.guardUrls`, `Acp/Conversation/References.lean`):
  the command `agent-open-url <url>`, which shows the whole destination in
  `Open <url>? (y or n) ` and opens it only on `y` (agent-chat-interface
  phase 6), whatever the link's text said.
- **A refused parse** drops the item's document and answers none, so the
  reader shows the text as one plain line, as before the view rendered
  Markdown: a parse is refused before the declared grammars' registration
  has answered, and wherever no Markdown grammar is registered.
- **Only what a redraw writes is rendered** (`renderItems`): the items
  `Redraw.renders` names, the same list the plan writes, so an unchanged
  message renders nothing. `kept` reads without rendering, for a map of
  rows a command reads (`agent-follow-call`): an item's kept document's
  description when its source is the item's text, and none otherwise.

Pinned by `AcpTest.renderedChecks`, on the stepped loop over the models,
and in the buffer by the linked test's `renderedChecks`.
-/

namespace Acp.Conversation.Rendered

-- `Rendered.none` is of this namespace, so `none` alone names it here:
-- the option's constructor is written `.none`.
open Editor
open Editor.Markdown
open Acp.Conversation (Rendered itemKey markdownOf?)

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

/-- The options an item's text is rendered with ("Agent text launches
nothing", in the module docs): the conversation's root `root`, against
which a `path:line` resolves, and a `file:` URL followed as the location of
its path, never handed to the system opener. -/
def options (root : String) : Options :=
  { root := some ⟨root⟩, fileUrls := .location }

/-- The description an item's document `doc` gives the view: its rich text
with every URL target guarded (`References.guardUrls`), so following one
asks before it is opened ("Agent text launches nothing", in the module
docs). The document itself, the core's, keeps its URLs. -/
def described (doc : Doc) : RichText :=
  References.guardUrls doc.richText

/-- Renders `text`, the item at `index`'s, as Markdown with `options`, from
the document the buffer `id` keeps for it (`step`), and keeps the result;
answers its description, or none with the item's document dropped when the
parse was refused (the module docs). -/
def renderItem (id : BufferId) (root : String) (index : Nat) (text : String) :
    EditorM (Option RichText) := do
  let key := itemKey index
  let made ←
    match step (← id.document? key) text with
    | .keep doc =>
      pure (.ok doc)
    | .extend doc more =>
      Markdown.appendDocument doc more
    | .render =>
      Markdown.renderDocument text (options root)
  match made with
  | .ok doc =>
    discard <| id.keepDocument key (some doc)
    return some (described doc)
  | .error _ =>
    discard <| id.keepDocument key .none
    return .none

/-- The rendered Markdown of `conversation`'s items among `indices`, each
rendered into the buffer `id`'s documents (`renderItem`); none for every
other index and for an item that is no prompt or message. -/
def renderItems (id : BufferId) (conversation : Conversation) (indices : Array Nat) :
    EditorM Rendered := do
  let mut found : Array (Nat × RichText) := #[]
  for index in indices do
    if let some text := conversation.items[index]?.bind markdownOf? then
      if let some rich← renderItem id conversation.root index text then
        found := found.push (index, rich)
  return fun index => (found.find? (·.1 == index)).map (·.2)

/-- The rendered Markdown of `conversation`'s items as the buffer `id`
keeps it, rendering nothing: each item's kept document's description when
its source is the item's text, and none otherwise (the module docs). -/
def kept (id : BufferId) (conversation : Conversation) : EditorM Rendered := do
  let mut found : Array (Nat × RichText) := #[]
  for (item, index) in conversation.items.zipIdx do
    if let some text := markdownOf? item then
      if let some doc← id.document? (itemKey index) then
        if doc.source == text then
          found := found.push (index, described doc)
  return fun index => (found.find? (·.1 == index)).map (·.2)

end Acp.Conversation.Rendered
