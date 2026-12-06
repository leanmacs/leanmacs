import Editor.Api
import Editor.Language
import Editor.Loop.Driver
import Editor.Markdown.View
import Editor.Test.Driver
import Editor.Test.Keys
import Editor.Test.Loop
import Editor.Test.Markdown
import Editor.Test.Models
import Repl.Rendered
import ReplTest.Check

/-!
# Model tests: `Repl/Rendered.lean`

`renderedChecks`: how a REPL's Markdown items are rendered, modelled on
acp's (`AcpTest.renderedChecks`). Pure, `step`: no held document renders,
one of the item's own text is kept, one whose source is a proper prefix of
it is extended by exactly the rest, and any other renders. Then, on the
stepped loop driver over the editor's models, the syntax tree model
answering the core's Markdown fixtures' canned layers
(`Editor.Test.Markdown.canned`) and the loop's language table the shipped
one: an item streamed in chunks, the stream's head and then each later
chunk, keeps after each the document the core's own chain makes
(`Markdown.render` of the head, then `Doc.extend` with each tail's canned
layers), its count of block renders (`Doc.rendered`) the chain's; the
documents of two item keys are kept apart; a text with no canned answer
answers none and drops its key's document; `kept` gives a description only
when the kept source is the item's text; `renderPieces` renders only the
Markdown items among the keys it is handed; a workspace's options resolve
`view.md`'s `src/v.rs:4` against its root and the editor's link no relative
path; and a backend's `file:` links are locations, never a URL the system
opener is handed; and a backend's URL command guards its URL links
(`guardUrls`). The test driver's root, `ReplTest/Model.lean`, runs them.
-/

namespace ReplTest

open Editor
open Editor.Markdown
open Editor.Test
open Repl

/-- The workspace the rendered checks' items are rendered in. -/
def workspaceContext : ReplApi.Context :=
  .workspace "/work/example"

/-- A Markdown result item `id` of `source`'s piece, its item key `<id>#0`. -/
def markdownPiece (id source : String) : Render.Piece :=
  let key := Render.itemKey id 0
  { key := .item key, source := .item key { id, kind := .result, content := .markdown source } }

/-- The buffer `repl`, which the commands render into: the one there is, or a
new read-only one shown in `call`'s window. -/
def replBuffer (call : Call) : EditorM (Option BufferId) := do
  if let some buffer← findBuffer "repl" then
    return some buffer
  let .ok buffer ← createBuffer "repl" | return none
  discard <| buffer.setReadOnly true
  discard <| call.target.window.id.show buffer
  return some buffer

/-- Keeps whether `answer` is a description as the value `answer` of `repl`. -/
def keepReplAnswer (buffer : BufferId) (answer : Option RichText) : EditorM Unit :=
  discard <| buffer.setValue "answer" (.bool answer.isSome)

/-- The commands of the rendered checks, each on the buffer `repl`:

- `stream`: the stream's head rendered as the item `md-1#0`, the next
  chunk's index the value `chunk` of `repl`;
- `chunk`: the stream's text so far with the next chunk appended, rendered
  as `md-1#0`;
- `other`: `view.md` rendered as `other#0`;
- `unknown`: a text the model has no answer for rendered as `md-1#0`;
- `kept`: `view.md` rendered as `k#0`, then whether `kept` gives `k#0` a
  description over a piece of that text, as `kept`, and over one of
  another, as `other-kept`;
- `pieces`: `renderPieces` over two Markdown items of `view.md`, `p#0` and
  `q#0`, handed `p#0`'s key alone; whether `p#0` answered and `q#0` did
  not, as `pieces`;
- `options`: `view.md` rendered as `w#0` in the workspace and as `e#0` in
  the editor;
- `files`: `agent-file-links.md` rendered as `f#0` in the workspace. -/
def replRenderedCommands : List (String × Dispatched) :=
  [("stream", fun call => do
      let some buffer ← replBuffer call | return none
      let some head := Test.Markdown.streamChunks[0]? | return none
      keepReplAnswer buffer (← Rendered.renderItem buffer workspaceContext "md-1#0" head)
      discard <| buffer.setValue "chunk" (.nat 1)
      discard <| buffer.setValue "text" (.str head)
      return none),
    ("chunk", fun call => do
      let some buffer ← replBuffer call | return none
      let some (.nat chunk) ← buffer.value? "chunk" | return none
      let some (.str text) ← buffer.value? "text" | return none
      let some more := Test.Markdown.streamChunks[chunk]? | return none
      keepReplAnswer buffer (← Rendered.renderItem buffer workspaceContext "md-1#0" (text ++ more))
      discard <| buffer.setValue "chunk" (.nat (chunk + 1))
      discard <| buffer.setValue "text" (.str (text ++ more))
      return none),
    ("other", fun call => do
      let some buffer ← replBuffer call | return none
      keepReplAnswer buffer
          (← Rendered.renderItem buffer workspaceContext "other#0" Test.Markdown.view.source)
      return none),
    ("unknown", fun call => do
      let some buffer ← replBuffer call | return none
      keepReplAnswer buffer
          (← Rendered.renderItem buffer workspaceContext "md-1#0" "Nothing answers this.\n")
      return none),
    ("kept", fun call => do
      let some buffer ← replBuffer call | return none
      let text := Test.Markdown.view.source
      discard <| Rendered.renderItem buffer workspaceContext "k#0" text
      let same ← Rendered.kept buffer #[markdownPiece "k" text]
      let other ← Rendered.kept buffer #[markdownPiece "k" "Another text.\n"]
      discard <| buffer.setValue "kept" (.bool (same "k#0").isSome)
      discard <| buffer.setValue "other-kept" (.bool (other "k#0").isSome)
      return none),
    ("pieces", fun call => do
      let some buffer ← replBuffer call | return none
      let text := Test.Markdown.view.source
      let rendered ←
        Rendered.renderPieces buffer workspaceContext
            #[markdownPiece "p" text, markdownPiece "q" text] #[.item "p#0"]
      discard <|
          buffer.setValue "pieces" (.bool ((rendered "p#0").isSome && (rendered "q#0").isNone))
      return none),
    ("options", fun call => do
      let some buffer ← replBuffer call | return none
      let text := Test.Markdown.view.source
      discard <| Rendered.renderItem buffer workspaceContext "w#0" text
      discard <| Rendered.renderItem buffer .editor "e#0" text
      return none),
    ("files", fun call => do
      let some buffer ← replBuffer call | return none
      discard <|
          Rendered.renderItem buffer workspaceContext "f#0" Test.Markdown.agentFileLinks.source
      return none)]

/-- A driver whose window shows an empty buffer, with each of
`replRenderedCommands` on a key (`C-c` and a letter), the syntax tree model
answering the Markdown fixtures' canned layers and the loop's language
table the shipped one; `none` if making the state was refused. -/
def replRenderedDriver : Option TestDriver :=
  let keys :=
    {
      dispatchKeys
        [("C-c s", invoke "stream"), ("C-c c", invoke "chunk"), ("C-c o", invoke "other"),
          ("C-c u", invoke "unknown"), ("C-c k", invoke "kept"), ("C-c p", invoke "pieces"),
          ("C-c w", invoke "options"), ("C-c f", invoke "files")]
        replRenderedCommands with
      registered := { languages := Language.shipped.toList } }
  let model := { editorModel with syntaxTree := { once := Test.Markdown.canned } }
  (Loop.Driver.over keys (fun _ => none) (EditorState.initial ⟨640, 480⟩) model).toOption

/-- `replRenderedDriver` fed the key strings `keys`. -/
def replRenderedFed (keys : String) : Option TestDriver :=
  replRenderedDriver.map fun driver => (fedTo driver (presses keys)).1

/-- The buffer `repl` of `driver`'s state. -/
def replOf (driver : TestDriver) : Option Buffer := do
  driver.loop.state.buffer? (← driver.loop.state.findBuffer "repl")

/-- The document `repl` keeps for the item key `key`. -/
def replKept (driver : TestDriver) (key : String) : Option Doc :=
  (replOf driver).bind fun buffer =>
    (buffer.documents.find? (·.1 == Rendered.documentKey key)).map (·.2)

/-- The value `name` of `repl`. -/
def replValue (driver : TestDriver) (name : String) : Option Value := do
  driver.loop.state.value? (← driver.loop.state.findBuffer "repl") name

/-- The target of `doc`'s link over exactly the text `shown`, if any. -/
def replLinkOver (doc : Doc) (shown : String) : Option LinkTarget :=
  let description := doc.description
  (description.links.find? fun link =>
        RichText.bytes description.text link.start link.stop == shown).map
    (·.target)

/-- The core's own chain over the stream, as the shipped language table draws
a fence's captures and with the workspace's options: `stream-head.md`
rendered from its canned layers, then each later chunk appended with its
tail's (`Doc.extend`); each document on the way, the first included. -/
def replChain : Array Doc :=
  let faces := facesOf (Language.shipped.toList.map (·.syntaxTree))
  let head :=
    Markdown.render { Rendered.options workspaceContext with faces } Test.Markdown.streamHead.source
      Test.Markdown.streamHead.layers
  let tails := #[Test.Markdown.streamTail1, Test.Markdown.streamTail2, Test.Markdown.streamTail3]
  ((Test.Markdown.streamChunks.extract 1 4).zip tails).foldl
    (fun docs (chunk, tail) => docs.push (docs.back!.extend chunk tail.layers faces)) #[head]

/-- Whether `doc` is `expected` as far as the render goes: its source, its
count of block renders, its description and each block's piece and range. -/
def replRendersAs (doc expected : Doc) : Bool :=
  doc.source == expected.source && doc.rendered == expected.rendered &&
    doc.description == expected.description &&
    doc.blocks.map (fun block => (block.start, block.stop, block.piece)) ==
      expected.blocks.map fun block => (block.start, block.stop, block.piece)

/-- Whether `target` is a URL in the `file` scheme, in any case: one the
system opener would be handed. -/
def replFileUrl (target : LinkTarget) : Bool :=
  match target with
  | .url url => url.toLower.startsWith "file:"
  | _ => false

/-- The checks of `Repl/Rendered.lean`. -/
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
        "an item streamed in chunks, its head and then each later chunk, keeps after each the document the core's chain makes, its count of block renders the chain's"
      run := do
        let drivers :=
          (List.range 4).map fun chunks =>
            replRenderedFed s!"C-c s{String.join (List.replicate chunks " C-c c")}"
        let docs := drivers.map fun driver => driver.bind (replKept · "md-1#0")
        let counts := docs.map (·.map (·.rendered))
        let matched :=
          (docs.zip replChain.toList).all fun (doc, expected) => doc.any (replRendersAs · expected)
        let answered :=
          drivers.all fun driver => (driver.bind (replValue · "answer")) == some (.bool true)
        saw
            (docs.length == 4 && replChain.size == 4 && matched && answered &&
              counts == replChain.toList.map (some ·.rendered))
            s!"counts {counts}, chain {replChain.map (·.rendered)}, matched {matched}" },
    { name := "the documents of two item keys are kept apart"
      run := do
        let before := (replRenderedFed "C-c o").bind (replKept · "other#0")
        let after := (replRenderedFed "C-c o C-c s C-c c C-c c").bind (replKept · "other#0")
        saw
            (before.isSome && after == before &&
              (before.map (·.source)) == some Test.Markdown.view.source)
            s!"{(after.map (·.source))}" },
    { name := "a text the model has no answer for answers none and drops its key's document"
      run := do
        let driver := replRenderedFed "C-c s C-c u"
        let before := (replRenderedFed "C-c s").bind (replKept · "md-1#0")
        saw
            ((driver.bind (replValue · "answer")) == some (.bool false) && before.isSome &&
              (driver.map fun driver => (replKept driver "md-1#0").isNone) == some true)
            "kept" },
    { name := "kept gives a kept document's description only when its source is the item's text"
      run := do
        let driver := replRenderedFed "C-c k"
        saw
            ((driver.bind (replValue · "kept")) == some (.bool true) &&
              (driver.bind (replValue · "other-kept")) == some (.bool false))
            "kept" },
    { name := "renderPieces renders only the Markdown items among the keys it is handed"
      run := do
        let driver := replRenderedFed "C-c p"
        saw
            ((driver.bind (replValue · "pieces")) == some (.bool true) &&
              (driver.bind (replKept · "q#0")).isNone)
            "pieces" },
    { name :=
        "a workspace's options resolve view.md's src/v.rs:4 to its root's src/v.rs at row 3, and the editor's link no relative path"
      run := do
        let driver := replRenderedFed "C-c w"
        let inWorkspace := (driver.bind (replKept · "w#0")).bind (replLinkOver · "src/v.rs:4")
        let inEditor := (driver.bind (replKept · "e#0")).map (replLinkOver · "src/v.rs:4")
        saw (inWorkspace == some (.location "/work/example/src/v.rs" 3 0) && inEditor == some none)
            s!"{repr inWorkspace} {repr inEditor}" },
    { name :=
        "a backend's file: links link to their paths' locations and none to a URL the system opener is handed, and an https link still to its URL"
      run := do
        let doc := (replRenderedFed "C-c f").bind (replKept · "f#0")
        saw
            (doc.any fun doc =>
              replLinkOver doc "README.md" == some (.location "/tmp/x.command" 0 0) &&
                replLinkOver doc "file:///tmp/y.command" == some (.location "/tmp/y.command" 0 0) &&
                replLinkOver doc "the guide" == some (.url "https://example.com/guide") &&
                !doc.description.links.any (replFileUrl ·.target))
            s!"{repr (doc.map (·.description.links))}" },
    { name :=
        "a URL link of a backend that names a URL command becomes that command's span with the URL, any other link stays, and with no command the URL stays a URL"
      run := do
        let rich : RichText :=
          { text := "see the guide and v.rs"
            links :=
              #[{ start := 4, stop := 13, target := .url "https://example.com/guide" },
                { start := 18, stop := 22, target := .location "/work/v.rs" 0 0 }] }
        let guarded := Rendered.guardUrls (some "agent-open-url") rich
        let plain := Rendered.guardUrls none rich
        saw
            (guarded.links.map (·.target) ==
                #[.command
                    { command := "agent-open-url",
                      arguments := [.str "https://example.com/guide"] },
                  .location "/work/v.rs" 0 0] &&
              guarded.text == rich.text &&
              plain == rich)
            s!"{repr guarded.links}" }]

end ReplTest
