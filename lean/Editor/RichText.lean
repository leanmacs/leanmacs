import Editor.Fold
import Editor.Link
import Editor.Scene

/-!
# The rich-text description

One value that says everything a generated buffer shows
(`docs/design/text-and-display.md`, "The rich-text description, as
built"): its text and, at byte offsets of that text, each part a view
draws over it. A producer builds one and writes a buffer from it in one
call (`BufferId.setRichText`, `BufferId.appendRichText`,
`BufferId.spliceRichText`, `Editor/Api.lean`),
in place of a call per part. Pure.

- **The text** (`text`): what the buffer holds.
- **Face spans** (`spans`): byte ranges, each drawn in a face, a later one
  over an earlier one (`Decoration`, `Editor/Scene.lean`).
- **Align-to stops** (`stops`): byte offsets, each with an x in whole
  points where a cell of a row starts (`AlignStop`). The producer measures
  them (`Editor/Columns.lean`): the description is layout-complete.
- **Span targets** (`links`): byte ranges, each naming a target to follow
  (`Link`, `Editor/Link.lean`).
- **Fold ranges** (`folds`): byte ranges, each keyed by its producer, with
  a placeholder and a declared state (`Foldable`, `Editor/Fold.lean`). A
  buffer written again keeps the toggled state of each key that survives
  (`Fold.merge`).
- **Wrap indents** (`indents`): byte ranges, each with where the visual
  lines of the rows it covers start (`WrapIndent`).

It is plain in-process data for generated buffers: it is not the content
vocabulary a remote client would be sent (`docs/design/remote-clients.md`,
"The vocabulary").

- **`shift`** moves every offset of every part, and leaves the text and a
  placeholder's own spans, which are offsets of the placeholder, alone.
- **`append`** puts one description after another: the texts one after the
  other, the second's parts moved past the first's text and listed after
  the first's.
- **`textCut rich heldLength start`**, the text half of the prefix rule,
  is where writing `rich` from `start` cuts a held text of `heldLength`
  bytes and what replaces the rest: it is cut at `start`, or at the held
  text's end or the description's when either is shorter, and the rest
  replaced with the description's bytes from there. It is the one owner
  of the cut: `replaceFrom` and `BufferId.setRichText`, which edits a
  buffer's text by it, both take it from here.
- **`bytes text start stop`** is the bytes of a text between two offsets,
  the one byte slice the rich-text description and the markdown renderer
  share.
- **`replaceFrom held start rich`**, the prefix rule, is what a buffer
  holding `held` holds once it is written from `rich` from `start` on:
  - the text before the cut (`textCut`) is `held`'s, and the rest
    `rich`'s;
  - one part at a time, a part of `held` that lies before `start` is kept,
    and every part of `rich` that does not is taken. A range lies before
    `start` when it starts before it and stops at it or before; an empty
    range at `start` is the tail's. A stop lies before `start` when its
    offset does;
  - the kept parts come first, in `held`'s order, and the taken ones after,
    in `rich`'s, so spans keep their draw order;
  - a kept fold whose key a taken fold has is dropped, so each key is
    declared once, and the folds are then ordered by start, stably.
- **`splice held start stop piece`**, the splice rule, is what a buffer
  holding `held` holds once its bytes `start` to `stop` are written from
  `piece`, so a producer rewrites an item in the middle of its buffer:
  - the text is `held`'s bytes before `start`, then `piece`'s text, then
    `held`'s bytes from `stop`;
  - a part of `held` that lies before `start` (as `replaceFrom` says) is
    kept; one that starts at or after `stop` is moved by the length change,
    to `offset + length - (stop - start)` with `length` the piece's text's
    byte length; one that overlaps the range is dropped;
  - `piece`'s parts are taken, moved `start` bytes on;
  - spans keep their draw order: the kept ones, then the piece's, then the
    moved ones;
  - a held fold whose key a taken fold has is dropped, and the folds are
    ordered by start, stably, as `replaceFrom` does.

  A splice at the held text's end over no bytes is `append`, and one from
  `start` to the end is `replaceFrom … start` of a description whose tail
  from `start` is `piece`. The parts depend on `piece`'s text only through
  its length, so the state half (`EditorState.spliceRichText`) passes the
  whole piece.

## As command arguments

`toArguments` writes a description as plain `Argument`s
(`Editor/Invocation.lean`), the description's one serialisation: a job
posts it to a command of the editor thread with it, as a REPL backend's
rich item crosses (repl-api's `ReplApi/Arguments.lean`), and a package
keeps it in a store as those arguments. It writes the text, then each kind
of part, counted, in the order the structure declares them: a face span as
its range and face; an align-to stop as its offset and x; a link as its
range and its target's word and fields, a command's arguments counted and
each as itself; a fold as its range, key, placeholder text, the
placeholder's spans counted, and whether it is folded; and a wrap indent as
its range, its first-line indent and its continuation's word and number.
`take?` reads one off the front of a longer list and leaves the rest, and
`ofArguments?` reads a list that is one wholly. A truncated list, an
unknown target's or continuation's word and an argument left over read as
none, never as part of a description.

## Where an addition goes

| Addition | Where |
|---|---|
| A new part | A field here, its arm in `shift`, `concat`, `replaceFrom`, `splice`, `toArguments` and `take?`, its `Buffer` field and the three handlers of `Editor/State.lean` (`setRichText`, `appendRichText`, `spliceRichText`), and a check in `ModelTest.richTextChecks` |
| A new kind of link target or wrap continuation | Its word in `toArguments` and `take?`, and a check of it in `ModelTest.richTextChecks` |
| A new write | A function here, its request (`Editor/State/Request.lean`), its state half (`Editor/State.lean`), its `BufferId` call (`Editor/Api.lean`), and checks in `ModelTest.richTextChecks` and an Api check list (`ModelTest/Editor/Api.lean`) |
| A new producer | A module of its own that builds a `RichText` and calls `BufferId.setRichText`, `BufferId.appendRichText` or `BufferId.spliceRichText`; nothing here |

Pinned by `ModelTest.richTextChecks`.
-/

namespace Editor

/-- What a generated buffer shows: its text and the parts drawn over it, at
byte offsets of that text ("The rich-text description", in the module
docs). -/
structure RichText where
  /-- The text. -/
  text : String := ""
  /-- The face spans, a later one drawn over an earlier one. -/
  spans : Array Decoration := #[]
  /-- The align-to stops, measured by the producer. -/
  stops : Array AlignStop := #[]
  /-- The span targets. -/
  links : Array Link := #[]
  /-- The fold ranges, by key. -/
  folds : Array Foldable := #[]
  /-- The wrap indents, a later one over a row winning. -/
  indents : Array WrapIndent := #[]
  deriving DecidableEq, Repr, Inhabited

namespace RichText

/-- The bytes of `text` from `start` up to `stop`, as a string; the empty
string when they do not end between characters. -/
def bytes (text : String) (start stop : Nat) : String :=
  (String.fromUTF8? (text.toUTF8.extract start stop)).getD ""

/-- Where writing a description from a byte cuts a held text, and what
replaces the rest: the held bytes from `offset` to the end are replaced
with `fresh`. -/
structure TextCut where
  /-- The byte the held text is cut at. -/
  offset : Nat
  /-- The description's bytes from `offset` on. -/
  fresh : String
  deriving DecidableEq, Repr

/-- Where writing `rich` from the byte `start` cuts a held text of
`heldLength` bytes, and what replaces the rest (the text half of the prefix
rule, in the module docs): it is cut at `start`, or at the held text's end
or the description's when either is shorter, and the rest replaced with
the description's bytes from there. -/
def textCut (rich : RichText) (heldLength start : Nat) : TextCut :=
  let size := rich.text.utf8ByteSize
  let offset := min start (min heldLength size)
  { offset, fresh := bytes rich.text offset size }

/-- `rich` with every offset of every part moved `distance` bytes on, its
text and its placeholders' own spans as they were. -/
def shift (rich : RichText) (distance : Nat) : RichText :=
  { rich with
    spans :=
      rich.spans.map fun span =>
        { span with
          start := span.start + distance, stop := span.stop + distance }
    stops := rich.stops.map fun stop => { stop with offset := stop.offset + distance }
    links :=
      rich.links.map fun link =>
        { link with
          start := link.start + distance, stop := link.stop + distance }
    folds :=
      rich.folds.map fun fold =>
        { fold with
          start := fold.start + distance, stop := fold.stop + distance }
    indents :=
      rich.indents.map fun indent =>
        { indent with
          start := indent.start + distance, stop := indent.stop + distance } }

/-- `before`'s text then `after`'s, and `before`'s parts then `after`'s, each
as it is. -/
def concat (before after : RichText) : RichText :=
  { text := before.text ++ after.text, spans := before.spans ++ after.spans
    stops := before.stops ++ after.stops, links := before.links ++ after.links
    folds := before.folds ++ after.folds, indents := before.indents ++ after.indents }

/-- `before`, then `after` with its parts moved past `before`'s text. -/
def append (before after : RichText) : RichText :=
  before.concat (after.shift before.text.utf8ByteSize)

/-- Whether the range `start` to `stop` lies before the byte `at`: it starts
before it and stops at it or before. An empty range at `at` does not. -/
private def liesBefore (start stop at_ : Nat) : Bool :=
  start < at_ && stop ≤ at_

/-- What a buffer holding `held` holds once it is written from `rich` from
the byte `start` on (the prefix rule, in the module docs). -/
def replaceFrom (held : RichText) (start : Nat) (rich : RichText) : RichText :=
  let cut := rich.textCut held.text.utf8ByteSize start
  let part {α : Type} (range : α → Nat × Nat) (held rich : Array α) : Array α :=
    held.filter (fun item => liesBefore (range item).1 (range item).2 start) ++
      rich.filter fun item => !liesBefore (range item).1 (range item).2 start
  let taken := rich.folds.filter fun fold => !liesBefore fold.start fold.stop start
  let kept :=
    held.folds.filter fun fold =>
      liesBefore fold.start fold.stop start && !taken.any (·.key == fold.key)
  { text := bytes held.text 0 cut.offset ++ cut.fresh
    spans := part (fun span => (span.start, span.stop)) held.spans rich.spans
    stops :=
      held.stops.filter (·.offset < start) ++ rich.stops.filter fun stop => !(stop.offset < start)
    links := part (fun link => (link.start, link.stop)) held.links rich.links
    folds := (kept ++ taken).insertionSort fun a b => a.start < b.start
    indents := part (fun indent => (indent.start, indent.stop)) held.indents rich.indents }

/-- What a buffer holding `held` holds once its bytes `start` to `stop`, with
`start` at most `stop`, are written from `piece` (the splice rule, in the
module docs). The parts depend on `piece`'s text only through its length,
and never on `held`'s text. -/
def splice (held : RichText) (start stop : Nat) (piece : RichText) : RichText :=
  let length := piece.text.utf8ByteSize
  -- Only an offset at or past `stop` is moved, so the subtraction never
  -- truncates: the change may be negative.
  let moved (offset : Nat) : Nat := offset + length - (stop - start)
  let taken := piece.shift start
  let part {α : Type} (range : α → Nat × Nat) (move : α → α) (held taken : Array α) : Array α :=
    held.filter (fun item => liesBefore (range item).1 (range item).2 start) ++ taken ++
      (held.filter fun item => stop ≤ (range item).1).map move
  let folds :=
    part (fun fold => (fold.start, fold.stop))
      (fun fold =>
        { fold with
          start := moved fold.start, stop := moved fold.stop })
      (held.folds.filter fun fold => !taken.folds.any (·.key == fold.key)) taken.folds
  { text := bytes held.text 0 start ++ piece.text ++ bytes held.text stop held.text.utf8ByteSize
    spans :=
      part (fun span => (span.start, span.stop))
        (fun span =>
          { span with
            start := moved span.start, stop := moved span.stop })
        held.spans taken.spans
    stops :=
      part (fun point => (point.offset, point.offset))
        (fun point => { point with offset := moved point.offset }) held.stops taken.stops
    links :=
      part (fun link => (link.start, link.stop))
        (fun link =>
          { link with
            start := moved link.start, stop := moved link.stop })
        held.links taken.links
    folds := folds.insertionSort fun a b => a.start < b.start
    indents :=
      part (fun indent => (indent.start, indent.stop))
        (fun indent =>
          { indent with
            start := moved indent.start, stop := moved indent.stop })
        held.indents taken.indents }

/-! ### As command arguments

The description as plain `Argument`s, so it crosses from a job to the
editor thread in a posted command (`Editor.post`) and is kept in a store
as those arguments (the module docs, "As command arguments"). -/

/-- `items` as their count, then each written by `write`. -/
private def argumentArray {α : Type} (write : α → List Argument) (items : Array α) :
    List Argument :=
  .nat items.size :: items.toList.flatMap write

/-- `count` items off the front of `arguments`, each read by `item?`, oldest
first, and the rest: an accumulating loop, so a long array reads in
constant stack. -/
private def argumentMany {α : Type} (item? : List Argument → Option (α × List Argument)) :
    Nat → List Argument → Array α → Option (Array α × List Argument)
  | 0, rest, done => some (done, rest)
  | count + 1, arguments, done => do
    let (value, rest) ← item? arguments
    argumentMany item? count rest (done.push value)

/-- An array written by `argumentArray` off the front of `arguments`, each
item read by `item?`, and the rest. -/
private def argumentArray? {α : Type} (item? : List Argument → Option (α × List Argument)) :
    List Argument → Option (Array α × List Argument)
  | .nat count :: rest => argumentMany item? count rest #[]
  | _ => none

/-- A face span as arguments: its range and its face's name. -/
private def decorationArguments (span : Decoration) : List Argument :=
  [.nat span.start, .nat span.stop, .str span.face.name]

/-- A face span off the front of `arguments`, and the rest. -/
private def decoration? : List Argument → Option (Decoration × List Argument)
  | .nat start :: .nat stop :: .str face :: rest => some ({ start, stop, face := ⟨face⟩ }, rest)
  | _ => none

/-- An align-to stop as arguments: its offset and its x. -/
private def alignStopArguments (stop : AlignStop) : List Argument :=
  [.nat stop.offset, .nat stop.x]

/-- An align-to stop off the front of `arguments`, and the rest. -/
private def alignStop? : List Argument → Option (AlignStop × List Argument)
  | .nat offset :: .nat x :: rest => some ({ offset, x }, rest)
  | _ => none

/-- A link's target as arguments: its kind's word, then its fields; a
command's arguments counted, each as itself. -/
private def linkTargetArguments : LinkTarget → List Argument
  | .location path row column => [.str "location", .str path.toString, .nat row, .nat column]
  | .url url => [.str "url", .str url]
  | .reference scheme rest => [.str "reference", .str scheme, .str rest]
  | .command invocation =>
    [.str "command", .str invocation.command, .nat invocation.arguments.length] ++
      invocation.arguments

/-- One argument as itself, off the front of `arguments`, and the rest. -/
private def argument? : List Argument → Option (Argument × List Argument)
  | first :: rest => some (first, rest)
  | [] => none

/-- A link's target off the front of `arguments`, and the rest. -/
private def linkTarget? : List Argument → Option (LinkTarget × List Argument)
  | .str "location" :: .str path :: .nat row :: .nat column :: rest =>
    some (.location ⟨path⟩ row column, rest)
  | .str "url" :: .str url :: rest => some (.url url, rest)
  | .str "reference" :: .str scheme :: .str more :: rest => some (.reference scheme more, rest)
  | .str "command" :: .str command :: .nat count :: rest => do
    let (arguments, rest) ← argumentMany argument? count rest #[]
    return (.command { command, arguments := arguments.toList }, rest)
  | _ => none

/-- A link as arguments: its range, then its target. -/
private def linkArguments (link : Link) : List Argument :=
  [.nat link.start, .nat link.stop] ++ linkTargetArguments link.target

/-- A link off the front of `arguments`, and the rest. -/
private def link? : List Argument → Option (Link × List Argument)
  | .nat start :: .nat stop :: rest => do
    let (target, rest) ← linkTarget? rest
    return ({ start, stop, target }, rest)
  | _ => none

/-- A fold as arguments: its range, its key, its placeholder's text, its
placeholder's face spans, counted, and whether it is folded. -/
private def foldableArguments (fold : Foldable) : List Argument :=
  [.nat fold.start, .nat fold.stop, .str fold.key, .str fold.text] ++
    argumentArray decorationArguments fold.decorations ++
    [.bool fold.folded]

/-- A fold off the front of `arguments`, and the rest. -/
private def foldable? : List Argument → Option (Foldable × List Argument)
  | .nat start :: .nat stop :: .str key :: .str text :: rest => do
    let (decorations, rest) ← argumentArray? decoration? rest
    let .bool folded :: rest := rest | none
    return ({ start, stop, key, text, decorations, folded }, rest)
  | _ => none

/-- A wrap indent's continuation as arguments: its kind's word, then its
number. -/
private def continuationArguments : ContinuationIndent → List Argument
  | .points x => [.str "points", .nat x]
  | .lead bytes => [.str "lead", .nat bytes]

/-- A wrap indent's continuation off the front of `arguments`, and the
rest. -/
private def continuation? : List Argument → Option (ContinuationIndent × List Argument)
  | .str "points" :: .nat x :: rest => some (.points x, rest)
  | .str "lead" :: .nat bytes :: rest => some (.lead bytes, rest)
  | _ => none

/-- A wrap indent as arguments: its range, its first-line indent, then its
continuation. -/
private def wrapIndentArguments (indent : WrapIndent) : List Argument :=
  [.nat indent.start, .nat indent.stop, .nat indent.first] ++ continuationArguments indent.rest

/-- A wrap indent off the front of `arguments`, and the rest. -/
private def wrapIndent? : List Argument → Option (WrapIndent × List Argument)
  | .nat start :: .nat stop :: .nat first :: rest => do
    let (continued, rest) ← continuation? rest
    return ({ start, stop, first, rest := continued }, rest)
  | _ => none

/-- `rich` as arguments: its text, then each kind of part, counted, in the
order the description declares them (the module docs). -/
def toArguments (rich : RichText) : List Argument :=
  .str rich.text :: argumentArray decorationArguments rich.spans ++
    argumentArray alignStopArguments rich.stops ++
    argumentArray linkArguments rich.links ++
    argumentArray foldableArguments rich.folds ++
    argumentArray wrapIndentArguments rich.indents

/-- A description written by `toArguments` off the front of `arguments`,
and the rest. -/
def take? : List Argument → Option (RichText × List Argument)
  | .str text :: rest => do
    let (spans, rest) ← argumentArray? decoration? rest
    let (stops, rest) ← argumentArray? alignStop? rest
    let (links, rest) ← argumentArray? link? rest
    let (folds, rest) ← argumentArray? foldable? rest
    let (indents, rest) ← argumentArray? wrapIndent? rest
    return ({ text, spans, stops, links, folds, indents }, rest)
  | _ => none

/-- The description `arguments` are, wholly: none when anything is left
over. -/
def ofArguments? (arguments : List Argument) : Option RichText := do
  let (rich, rest) ← take? arguments
  if rest.isEmpty then
    some rich
  else
    none

end RichText

end Editor
