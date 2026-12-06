import Editor.Api
import Editor.Store
import Editor.Test.Markdown
import Repl
import ReplApiTest.Fake
import ReplTest.Linked.Support.Stage

/-!
# Linked tests' support: rich output on the stepped stage

What the linked checks of rich output share (`ReplTest/Linked/Repl/Rendered.lean`,
`ReplTest/Linked/Repl/Redraw.lean`): the scripts they play, the fake command
a command span runs, and the probes they read the buffer's parts with.

- **The scripts.** `viewReply`, a result item of `view.md`'s Markdown in
  one beat; `streamedMarkdown`, `stream-head.md` added, then each later
  chunk of the core's stream (`Editor.Test.Markdown.streamChunks`) appended,
  one a beat; `wholeMarkdown`, `stream.md` added in one beat, the same item
  id; `grows`, the note `n`, `running`, and the output `o`, `after` and
  `last`, the note replaced on the next beat by three rows; and
  `twinFolds`, two rich items `a` and `b`, each declaring a folded fold
  keyed `output`. Each Markdown text is a fixture's, the only texts the
  stage's syntax tree answers (`withRepl`'s `markdown`).
- **The fake command** `fake-run` (`fakeRunPackage`), which records each
  call's arguments, in words, in the test's unscoped store `repl-test-ran`,
  and its probe `test-probe-ran`: `ran: <the last call>`, or `ran: none`.
- **The probes**: `test-probe-parts` (every span with its face, link with
  its text and target, fold with its key and state, and stop of the focused
  buffer), `test-probe-faces-over <text>` (the faces of the spans that cover
  the first `text` of the generated part), `test-probe-folds`,
  `test-probe-shown` (what the REPL's last redraw wrote), `test-probe-place`
  (what the focused view shows and its cursor's row) and
  `test-cursor-to-text <text>` (the cursor on the first `text` of the
  generated part) and `test-probe-drawn` (the folds the buffer's views draw
  as placeholders, with their rows).
-/

namespace ReplTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open ReplApi
open ReplApiTest

/-- The item id of the Markdown scripts' item. -/
def markdownId : String :=
  "md-1"

/-- `viewReply`: an input's turn adds a result item of `view.md`'s Markdown
in one beat, and ends on the next. -/
def viewReply : Fake.Script where
  onInput _ _ :=
    [#[.turnStarted,
        .add
          { id := markdownId, kind := .result,
            content := .markdown Editor.Test.Markdown.view.source }],
      #[.turnEnded .completed]]

/-- `streamedMarkdown`: an input's turn adds a result item of
`stream-head.md`, then appends each later chunk of the stream, one a beat,
ending with the last. -/
def streamedMarkdown : Fake.Script where
  onInput _ _ :=
    let chunks := Editor.Test.Markdown.streamChunks
    let head := chunks[0]?.getD ""
    let appends :=
      (chunks.extract 1 chunks.size).toList.map fun chunk => #[Event.append markdownId chunk]
    [#[.turnStarted, .add { id := markdownId, kind := .result, content := .markdown head }]] ++
      appends ++
      [#[.turnEnded .completed]]

/-- `wholeMarkdown`: an input's turn adds a result item of `stream.md`, the
stream's whole text, in one beat, and ends on the next. -/
def wholeMarkdown : Fake.Script where
  onInput _ _ :=
    [#[.turnStarted,
        .add
          { id := markdownId, kind := .result,
            content := .markdown Editor.Test.Markdown.stream.source }],
      #[.turnEnded .completed]]

/-- `grows`: an input's turn adds the note `n`, `running`, and the output
`o`, `after`, `last`, `more` and `end`; the next beat replaces `n` with three rows; the
turn ends on the one after. -/
def grows : Fake.Script where
  onInput _ _ :=
    [#[.turnStarted, .add (Fake.plainItem "n" .note "running"),
        .add (Fake.plainItem "o" .output "after\nlast\nmore\nend")],
      #[.replace (Fake.plainItem "n" .note "done\nwith\nthree rows")], #[.turnEnded .completed]]

/-- A rich item `id` of the title `<id> head` and the row `<id> body`, folded
behind `(<id> folded)` under the fold key `output`. -/
def twin (id : String) : Item :=
  let title := s!"{id} head"
  let body := s!"{id} body"
  { id, kind := .output
    content :=
      .rich
        { text := s!"{title}\n{body}\n"
          folds :=
            #[{ start := title.utf8ByteSize + 1, stop := title.utf8ByteSize + body.utf8ByteSize + 2
                key := "output", text := s!"({id} folded)", folded := true }] } }

/-- `twinFolds`: an input's turn adds the rich items `a` and `b`, each with a
fold keyed `output`, folded; it ends on the next beat. -/
def twinFolds : Fake.Script where
  onInput _ _ := [#[.turnStarted, .add (twin "a"), .add (twin "b")], #[.turnEnded .completed]]

/-- The fake command a command span runs (the module docs). -/
def fakeRunName : String :=
  "fake-run"

/-- What `fake-run` was called with, oldest first, in the unscoped store
`repl-test-ran`. -/
def ranStore : Store (Array String) :=
  { name := "repl-test-ran", version := 1, initial := #[]
    encode := fun all => .list (all.toList.map .str)
    decode := fun
      | .list items =>
        items.toArray.mapM fun
          | .str text => some text
          | _ => none
      | _ => none }

/-- An argument in words. -/
def argumentWords : Argument → String
  | .str text => text
  | .nat value => toString value
  | argument => toString (repr argument)

/-- The check's command that says, in the echo area, the last call of
`fake-run`: `ran: fake-run <arguments>`, or `ran: none`. -/
def ranProbe : String :=
  "test-probe-ran"

/-- The package of the fake command `fake-run`, which records each call's
arguments, and its probe (the module docs). -/
def fakeRunPackage : Package :=
  { name := "repl-test-fake-run"
    setup := do
      commandWith fakeRunName fun call => do
          let all := (← editorState).workspaces.getUnscoped ranStore
          let words := " ".intercalate (fakeRunName :: call.arguments.map argumentWords)
          Workspace.setUnscoped ranStore (all.push words)
      commandWith ranProbe fun _ => do
          let all := (← editorState).workspaces.getUnscoped ranStore
          message s!"ran: {all.back?.getD "none"}" }

/-- `target` in words: `url <url>`, `location <path> <row>`, `command <name>
<arguments>` or `reference <scheme>:<rest>`. -/
def targetWords : LinkTarget → String
  | .url url => s!"url {url}"
  | .location path row _ => s!"location {path} {row}"
  | .command invocation =>
    " ".intercalate ("command" :: invocation.command :: invocation.arguments.map argumentWords)
  | .reference scheme rest => s!"reference {scheme}:{rest}"

/-- The check's command that says, in the echo area, the focused buffer's
parts: `parts: spans [<face> <start>-<stop>, …]; links [<start>-<stop>
"<text>"=<target>, …]; folds [<key> <start>-<stop> <folded|shown>, …];
stops [<offset>@<x>, …]`, each line feed of a link's text written ` | `. -/
def partsProbe : String :=
  "test-probe-parts"

/-- The check's command that says, in the echo area, the faces of the spans
of the focused buffer that cover the first occurrence of its text in the
generated part: `faces: <face>, …`, or `faces: none found`. -/
def facesOverProbe : String :=
  "test-probe-faces-over"

/-- The check's command that says, in the echo area, the focused buffer's
folds: `folds: [<key> <start>-<stop> <folded|shown>, …]`. -/
def foldsProbe : String :=
  "test-probe-folds"

/-- The check's command that says, in the echo area, the folds the focused
buffer's views draw as their placeholders (`BufferId.shownFolds`), each its
placeholder and the rows it covers: `drawn: [<placeholder> <first
row>-<last row>, …]`. -/
def drawnProbe : String :=
  "test-probe-drawn"

/-- The check's command that says, in the echo area, the keys of the pieces
the focused REPL buffer's last redraw wrote: `shown: wrote [<key>, …]`, an
item `<item key>`, or `shown: none`. -/
def shownProbe : String :=
  "test-probe-shown"

/-- The check's command that says, in the echo area, what the focused view
shows and its cursor's row: `place: <file path, or buffer name> <row>`. -/
def placeProbe : String :=
  "test-probe-place"

/-- The check's command that puts the focused view's cursor on the first byte
of the first occurrence of its text in the generated part. -/
def cursorToText : String :=
  "test-cursor-to-text"

/-- The text of `call`'s argument, whole. -/
def argumentText (call : Call) : String :=
  match call.arguments with
  | .str text :: _ => text.trimAscii.toString
  | _ => ""

/-- The first byte of the first occurrence of `needle` in `text`, if any. -/
def offsetOf? (text needle : String) : Option Nat :=
  match text.splitOn needle with
  | first :: _ :: _ => some first.utf8ByteSize
  | _ => none

/-- A piece's key in words: an item its item key. -/
def keyWords : Repl.Render.Piece.Key → String
  | .input turn => s!"input {turn}"
  | .item key => key
  | .ending turn => s!"ending {turn}"
  | .note index => s!"note {index}"
  | .queue => "queue"

/-- The generated part of the buffer `call` targets. -/
def generatedOf (call : Call) : EditorM String := do
  let text := call.target.buffer.text
  text.slice 0 (← call.target.window.buffer.generatedEnd text)

/-- The probes and commands of rich output (the module docs). -/
def richProbePackage : Package :=
  { name := "repl-test-rich"
    setup := do
      commandWith partsProbe fun call => do
          let some buffer := (← editorState).buffer? call.target.window.buffer
            | message "parts: none"
          let text ← call.target.buffer.text.slice 0 (← call.target.buffer.text.byteLength)
          let spans :=
            buffer.spans.toList.map fun span => s!"{span.face.name} {span.start}-{span.stop}"
          let links :=
            buffer.links.toList.map fun link =>
              s!"{link.start}-{link.stop} \"{rowsText (RichText.bytes text link.start link.stop)}\"={targetWords link.target}"
          let folds :=
            buffer.folds.toList.map fun fold =>
              s!"{fold.key} {fold.start}-{fold.stop} {if fold.folded then "folded" else "shown"}"
          let stops := buffer.stops.toList.map fun stop => s!"{stop.offset}@{stop.x}"
          message
              s!"parts: spans [{", ".intercalate spans}]; links [{", ".intercalate links}]; folds [{", ".intercalate folds}]; stops [{", ".intercalate stops}]"
      exCommand partsProbe partsProbe (takes := .text)
      commandWith facesOverProbe fun call => do
          let some buffer := (← editorState).buffer? call.target.window.buffer
            | message "faces: none found"
          let needle := argumentText call
          let some start := offsetOf? (← generatedOf call) needle | message "faces: none found"
          let stop := start + needle.utf8ByteSize
          let faces :=
            (buffer.spans.filter fun span => span.start ≤ start && stop ≤ span.stop).toList.map
              (·.face.name)
          message s!"faces: {", ".intercalate faces}"
      exCommand facesOverProbe facesOverProbe (takes := .text)
      commandWith foldsProbe fun call => do
          let some buffer := (← editorState).buffer? call.target.window.buffer
            | message "folds: none"
          let folds :=
            buffer.folds.toList.map fun fold =>
              s!"{fold.key} {fold.start}-{fold.stop} {if fold.folded then "folded" else "shown"}"
          message s!"folds: [{", ".intercalate folds}]"
      commandWith drawnProbe fun call => do
          let drawn :=
            (← call.target.window.buffer.shownFolds).toList.map fun (fold, first, last) =>
              s!"{fold.text} {first}-{last}"
          message s!"drawn: [{", ".intercalate drawn}]"
      commandWith shownProbe fun call => do
          let some record ← Repl.ofBuffer? call.target.window.buffer | message "shown: none"
          let some shown ← Repl.shown? record.number | message "shown: none"
          message s!"shown: wrote [{", ".intercalate (shown.wrote.toList.map keyWords)}]"
      commandWith placeProbe fun call => do
          let some buffer := (← editorState).buffer? call.target.window.buffer
            | message "place: none"
          let shown := (buffer.file.map (·.path.toString)).getD buffer.name
          let row ← Repl.Generated.cursorRow call.target.window.id call.target.buffer.text
          message s!"place: {shown} {(row.map toString).getD "none"}"
      commandWith cursorToText fun call => do
          let some offset := offsetOf? (← generatedOf call) (argumentText call) | return
          Jumps.placeCursor call.target.window.id offset
      exCommand cursorToText cursorToText (takes := .text) }

/-- The packages the rich checks hand as extra: the fake command's and the
rich probes'. -/
def richPackages : Array Package :=
  #[fakeRunPackage, richProbePackage]

end ReplTest.Linked
