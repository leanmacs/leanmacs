import Acp.Conversation.References
import Acp.Conversation.Rendered
import AcpTest.Acp.Conversation.State
import AcpTest.Check
import Editor.Api
import Editor.Language
import Editor.Loop.Driver
import Editor.Markdown.View
import Editor.Test.Driver
import Editor.Test.Keys
import Editor.Test.Loop
import Editor.Test.Markdown
import Editor.Test.Models

/-!
# Model tests: `Acp/Conversation/Rendered.lean`

`renderedChecks`: how a conversation's prompts and messages are rendered
as Markdown. Pure, `step`: no held document renders, one of the item's own
text is kept, one whose source is a proper prefix of it is extended by
exactly the rest, and any other renders. Then, on the stepped loop driver
over the editor's models, the syntax tree model answering the core's
Markdown fixtures' canned layers (`Editor.Test.Markdown.canned`) and the
loop's language table the shipped one, as the core's rendered-view checks
are (`ModelTest.markdownDriver`): a reply streamed into one item, the
stream's head and then each later chunk, has after each the document the
core's own chain makes (`Markdown.render` of the head, then `Doc.extend`
with each tail's canned layers), its count of block renders
(`Doc.rendered`) the chain's and its blocks before the tail the previous
document's (agent-chat-interface phase 2's **criterion 5**); a document at
another index is kept apart; a text with no answer answers none and drops
its index's document; a prompt and a message of one text are rendered
alike (**criterion 2**, acp's half); `kept` gives a document's
description only when its source is the item's text; and an agent's
`file:` links (`agent-file-links.md`), in a prompt and a message, link to
their paths' locations and none to a URL the system opener is handed, an
`https` link still to its URL in the document (`Rendered.options`); and
the description `renderItems` and `kept` give for them holds no URL
target, the `https` link the guarded `agent-open-url` command with its
destination and the `file:` links still locations (`Rendered.described`,
agent-chat-interface phase 6). The test driver's root,
`AcpTest/Model.lean`, runs them.
-/

namespace AcpTest

open Editor
open Editor.Markdown
open Editor.Test
open Acp.Conversation

/-- A conversation of the workspace `/work/example` whose items are `items`. -/
def holding (items : Array Item) : Acp.Conversation :=
  { example1 with items }

/-- `target` in words: `url <url>`, `location <path> <row>`, `command
<name> <arguments>` or `reference <scheme>:<rest>`. -/
def targetWords : LinkTarget → String
  | .url url => s!"url {url}"
  | .location path row _ => s!"location {path} {row}"
  | .command invocation =>
    let arguments :=
      invocation.arguments.map fun
        | .str value => value
        | argument => toString (repr argument)
    s!"command {" ".intercalate (invocation.command :: arguments)}"
  | .reference scheme rest => s!"reference {scheme}:{rest}"

/-- Each link of `rich` as the text it is over, `=`, and its target in words
(`targetWords`), joined by `; `. -/
def linkWords (rich : RichText) : String :=
  "; ".intercalate
    (rich.links.toList.map fun link =>
      s!"{RichText.bytes rich.text link.start link.stop}={targetWords link.target}")

/-- The buffer `conv`, which the commands render into: the one there is, or
a new read-only one shown in `call`'s window. -/
def convBuffer (call : Call) : EditorM (Option BufferId) := do
  if let some conv← findBuffer "conv" then
    return some conv
  let .ok buffer ← createBuffer "conv" | return none
  discard <| buffer.setReadOnly true
  discard <| call.target.window.id.show buffer
  return some buffer

/-- Keeps whether `answer` is a description as the value `answer` of `conv`. -/
def keepAnswer (conv : BufferId) (answer : Option Editor.RichText) : EditorM Unit :=
  discard <| conv.setValue "answer" (.bool answer.isSome)

/-- The commands of the rendered checks, each on the buffer `conv`:

- `stream`: the stream's head rendered as item 1, the next chunk's index
  the value `chunk` of `conv`;
- `chunk`: the stream's text so far with the next chunk appended,
  rendered as item 1;
- `other`: `view.md` rendered as item 3;
- `unknown`: a text the model has no answer for rendered as item 1;
- `alike`: a conversation of a prompt and a message of `view.md`'s text
  rendered whole (`renderItems`), whether the two are described alike and
  at all kept as `alike`;
- `kept`: `view.md` rendered as item 0, then whether `kept` gives item 0 a
  description in a conversation whose item 0 has that text, as `kept`, and
  in one whose item 0 has another, as `other-kept`;
- `files`: a conversation of a prompt and a message of
  `agent-file-links.md`'s text rendered whole (`renderItems`), kept as
  items 0 and 1;
- `guarded`: the same conversation rendered whole, then read with `kept`,
  each of the four descriptions' links in words (`linkWords`) as the value
  `guarded`, joined by ` | `. -/
def renderedCommands : List (String × Dispatched) :=
  let root := example1.root
  [("stream", fun call => do
      let some conv ← convBuffer call | return none
      let some head := Test.Markdown.streamChunks[0]? | return none
      keepAnswer conv (← Rendered.renderItem conv root 1 head)
      discard <| conv.setValue "chunk" (.nat 1)
      discard <| conv.setValue "text" (.str head)
      return none),
    ("chunk", fun call => do
      let some conv ← convBuffer call | return none
      let some (.nat chunk) ← conv.value? "chunk" | return none
      let some (.str text) ← conv.value? "text" | return none
      let some more := Test.Markdown.streamChunks[chunk]? | return none
      keepAnswer conv (← Rendered.renderItem conv root 1 (text ++ more))
      discard <| conv.setValue "chunk" (.nat (chunk + 1))
      discard <| conv.setValue "text" (.str (text ++ more))
      return none),
    ("other", fun call => do
      let some conv ← convBuffer call | return none
      keepAnswer conv (← Rendered.renderItem conv root 3 Test.Markdown.view.source)
      return none),
    ("unknown", fun call => do
      let some conv ← convBuffer call | return none
      keepAnswer conv (← Rendered.renderItem conv root 1 "Nothing answers this.\n")
      return none),
    ("alike", fun call => do
      let some conv ← convBuffer call | return none
      let text := Test.Markdown.view.source
      let rendered ←
        Rendered.renderItems conv (holding #[.prompt text none, .message (some "msg-1") text])
            #[0, 1]
      discard <| conv.setValue "alike" (.bool ((rendered 0).isSome && rendered 0 == rendered 1))
      return none),
    ("kept", fun call => do
      let some conv ← convBuffer call | return none
      let text := Test.Markdown.view.source
      discard <| Rendered.renderItem conv root 0 text
      let same ← Rendered.kept conv (holding #[.message (some "msg-1") text])
      let other ← Rendered.kept conv (holding #[.message (some "msg-1") "Another text.\n"])
      discard <| conv.setValue "kept" (.bool (same 0).isSome)
      discard <| conv.setValue "other-kept" (.bool (other 0).isSome)
      return none),
    ("files", fun call => do
      let some conv ← convBuffer call | return none
      let text := Test.Markdown.agentFileLinks.source
      discard <|
          Rendered.renderItems conv (holding #[.prompt text none, .message (some "msg-1") text])
            #[0, 1]
      return none),
    ("guarded", fun call => do
      let some conv ← convBuffer call | return none
      let text := Test.Markdown.agentFileLinks.source
      let conversation := holding #[.prompt text none, .message (some "msg-1") text]
      let rendered ← Rendered.renderItems conv conversation #[0, 1]
      let kept ← Rendered.kept conv conversation
      let described :=
        [rendered 0, rendered 1, kept 0, kept 1].map fun rich => (rich.map linkWords).getD "none"
      discard <| conv.setValue "guarded" (.str (" | ".intercalate described))
      return none)]

/-- A driver whose window shows an empty buffer, with each of
`renderedCommands` on a key (`C-c` and a letter), the syntax tree model
answering the Markdown fixtures' canned layers and the loop's language
table the shipped one; `none` if making the state was refused. -/
def renderedDriver : Option TestDriver :=
  let keys :=
    {
      dispatchKeys
        [("C-c s", invoke "stream"), ("C-c c", invoke "chunk"), ("C-c o", invoke "other"),
          ("C-c u", invoke "unknown"), ("C-c a", invoke "alike"), ("C-c k", invoke "kept"),
          ("C-c f", invoke "files"), ("C-c g", invoke "guarded")]
        renderedCommands with
      registered := { languages := Language.shipped.toList } }
  let model := { editorModel with syntaxTree := { once := Test.Markdown.canned } }
  (Loop.Driver.over keys (fun _ => none) (EditorState.initial ⟨640, 480⟩) model).toOption

/-- `renderedDriver` fed the key strings `keys`. -/
def renderedFed (keys : String) : Option TestDriver :=
  renderedDriver.map fun driver => (fedTo driver (presses keys)).1

/-- The buffer `conv` of `driver`'s state. -/
def convOf (driver : TestDriver) : Option Buffer := do
  driver.loop.state.buffer? (← driver.loop.state.findBuffer "conv")

/-- The document `conv` keeps for the item at `index`. -/
def keptAt (driver : TestDriver) (index : Nat) : Option Doc :=
  (convOf driver).bind fun buffer => (buffer.documents.find? (·.1 == itemKey index)).map (·.2)

/-- The value `name` of `conv`. -/
def convValue (driver : TestDriver) (name : String) : Option Value := do
  driver.loop.state.value? (← driver.loop.state.findBuffer "conv") name

/-- The target of `doc`'s link over exactly the text `shown`, if any. -/
def linkOver (doc : Doc) (shown : String) : Option LinkTarget :=
  let description := doc.description
  (description.links.find? fun link =>
        RichText.bytes description.text link.start link.stop == shown).map
    (·.target)

/-- Whether `target` is a URL in the `file` scheme, in any case: one the
system opener would be handed. -/
def fileUrl (target : LinkTarget) : Bool :=
  match target with
  | .url url => url.toLower.startsWith "file:"
  | _ => false

/-- The core's own chain over the stream, as the shipped language table
draws a fence's captures and with the conversation's options
(`Rendered.options`): `stream-head.md` rendered from its canned layers,
then each later chunk appended with its tail's (`Doc.extend`); each
document on the way, the first included. -/
def coreChain : Array Doc :=
  let faces := facesOf (Language.shipped.toList.map (·.syntaxTree))
  let head :=
    Markdown.render { Rendered.options example1.root with faces } Test.Markdown.streamHead.source
      Test.Markdown.streamHead.layers
  let tails := #[Test.Markdown.streamTail1, Test.Markdown.streamTail2, Test.Markdown.streamTail3]
  ((Test.Markdown.streamChunks.extract 1 4).zip tails).foldl
    (fun docs (chunk, tail) => docs.push (docs.back!.extend chunk tail.layers faces)) #[head]

/-- Whether `doc` is `expected` as far as the render goes: its source, its
count of block renders, its description and each block's piece and range,
the stops measured at apply time aside. -/
def rendersAs (doc expected : Doc) : Bool :=
  doc.source == expected.source && doc.rendered == expected.rendered &&
    doc.description == expected.description &&
    doc.blocks.map (fun block => (block.start, block.stop, block.piece)) ==
      expected.blocks.map fun block => (block.start, block.stop, block.piece)

/-- The checks of `Acp/Conversation/Rendered.lean`. -/
def renderedChecks : List Check :=
  [{  name :=
        "step renders with no held document, keeps one of the item's own text, extends one whose source is a proper prefix by exactly the rest, and renders over one whose source is not a prefix"
      run := do
        let held : Doc := { source := "Some text" }
        let words : Rendered.Step → String
          | .keep doc => s!"keep {doc.source}"
          | .extend doc more => s!"extend {doc.source}+{more}"
          | .render => "render"
        let steps :=
          #[Rendered.step none "Some text", Rendered.step (some held) "Some text",
                Rendered.step (some held) "Some text, and more.",
                Rendered.step (some held) "Other text"].map
            words
        saw (steps == #["render", "keep Some text", "extend Some text+, and more.", "render"])
            s!"{steps}" },
    { name :=
        "a reply streamed into one item, its head and then each later chunk, keeps after each the document the core's chain makes, its count of block renders the chain's and its blocks before the tail the previous document's"
      run := do
        let drivers :=
          (List.range 4).map fun chunks =>
            renderedFed s!"C-c s{String.join (List.replicate chunks " C-c c")}"
        let docs := drivers.map fun driver => driver.bind (keptAt · 1)
        let counts := docs.map (·.map (·.rendered))
        let matched :=
          (docs.zip coreChain.toList).all fun (doc, expected) => doc.any (rendersAs · expected)
        let prefixes :=
          (docs.zip (docs.drop 1)).all fun (before, after) =>
            match before, after with
            | some before, some after =>
              before.blocks.pop == after.blocks.extract 0 (before.blocks.size - 1)
            | _, _ => false
        let answered :=
          drivers.all fun driver => (driver.bind (convValue · "answer")) == some (.bool true)
        saw
            (docs.length == 4 && coreChain.size == 4 && matched && prefixes && answered &&
              counts == coreChain.toList.map (some ·.rendered))
            s!"counts {counts}, chain {coreChain.map (·.rendered)}, matched {matched}, prefixes {prefixes}" },
    { name := "a document at another index is kept apart, unchanged by the first index's chunks"
      run := do
        let before := (renderedFed "C-c o").bind (keptAt · 3)
        let after := (renderedFed "C-c o C-c s C-c c C-c c").bind (keptAt · 3)
        saw
            (before.isSome && after == before &&
              (before.map (·.source)) == some Test.Markdown.view.source)
            s!"{(after.map (·.source))}" },
    { name := "a text the model has no answer for answers none and drops that index's document"
      run := do
        let driver := renderedFed "C-c s C-c u"
        let before := (renderedFed "C-c s").bind (keptAt · 1)
        saw
            ((driver.bind (convValue · "answer")) == some (.bool false) && before.isSome &&
              (driver.map fun driver => (keptAt driver 1).isNone) == some true)
            "kept" },
    { name :=
        "a prompt and a message of one text are rendered through the same view: renderItems gives the two the same description"
      run := do
        saw ((renderedFed "C-c a").bind (convValue · "alike") == some (.bool true)) "alike" },
    { name := "kept gives a kept document's description only when its source is the item's text"
      run := do
        let driver := renderedFed "C-c k"
        saw
            ((driver.bind (convValue · "kept")) == some (.bool true) &&
              (driver.bind (convValue · "other-kept")) == some (.bool false))
            "kept" },
    { name :=
        "an agent's file: links, in a prompt and a message alike, link to their paths' locations and none to a URL the system opener is handed, and an https link still to its URL"
      run := do
        let driver := renderedFed "C-c f"
        let docs := [0, 1].map fun index => driver.bind (keptAt · index)
        let targets := docs.map fun doc => (doc.map fun doc => doc.description.links.map (·.target))
        saw
            (docs.all fun doc =>
              doc.any fun doc =>
                linkOver doc "README.md" == some (.location "/tmp/x.command" 0 0) &&
                  linkOver doc "file:///tmp/y.command" == some (.location "/tmp/y.command" 0 0) &&
                  linkOver doc "the diagram" == some (.location "/tmp/z.app" 0 0) &&
                  linkOver doc "the guide" == some (.url "https://example.com/guide") &&
                  !doc.description.links.any (fileUrl ·.target))
            s!"{repr targets}" },
    { name :=
        "the description an item renders to holds no URL target: the agent's https link is the open-url command with its destination, its file: links still locations"
      run := do
        let described :=
          "README.md=location /tmp/x.command 0; file:///tmp/y.command=location /tmp/y.command 0; " ++
            "the diagram=location /tmp/z.app 0; " ++
            s!"the guide=command {References.openUrlName} https://example.com/guide"
        let expected := " | ".intercalate (List.replicate 4 described)
        let seen := (renderedFed "C-c g").bind (convValue · "guarded")
        saw (seen == some (.str expected)) s!"{repr seen}" }]

end AcpTest
