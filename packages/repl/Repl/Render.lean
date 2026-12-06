import Repl.Input
import Repl.Transcript
import ReplApi.Layout
import Std.Data.HashMap

/-!
# How a REPL's transcript is drawn

The text and parts of a REPL buffer's generated part (docs/design/repl.md,
"The REPL buffer" and "Rich output"), pure: the transcript as a sequence of
pieces, each drawn on its own, then the input region's marker
(`Repl/Input.lean`), with where each turn starts, where each turn's output
starts and where the transcript ends (`Positions`). It takes no backend, so
every backend's transcript is drawn alike.

## Pieces

The generated part before the marker is a sequence of pieces (`Piece`),
each with a key that stays its own for as long as the piece exists
(`Piece.Key`) and a source, which decides whether it changed: rendering is
never compared. Each piece's rows end in a line feed, so every piece
starts and ends at a row start. In order (`pieces`):

- each opening item, sent before the first input, `.item k`;
- each turn's input row, `.input t`, `t` its number in `Transcript.turns`;
  then its items, `.item k`; then its ending's note, `.ending t`, empty
  while the turn has not ended and when it completed;
- each note of the REPL's own, `.note n`, the `n`-th note block;
- the queue, its note and rows, `.queue`, empty when nothing is queued. It
  is always there, so an empty transcript is the one empty queue piece.

**An item's key** (`itemKey`) is `<id>#<n>`, `n` the count of earlier items
of the same id in the transcript: 0 within a session, 1 or more only for a
later session's reuse of an id after a restart. Every fold an item's
content declares is scoped by it, `<item key>: <fold key>` (`scopeFolds`),
the rule `AgentsApi.ConversationView.scope` uses, so two items' folds never
share a key, and a rewrite of the item keeps each fold's toggled state. The
layout is repl-api's (`ReplApi.Layout`), so a backend's own commands read
the folds by it.

## How each piece is drawn (`pieceRows`)

- **A turn's input row** is `> ` in `repl.prompt` and the input in
  `repl.input`, ended by a line feed.
- **An item** is its content. An input item gets `> ` in `repl.prompt`
  before it, as a sent input does, and a diagnostic `<line>:<column>: ` in
  `repl.diagnostic`. An item with no text, of any content, writes no row.
  - Plain text is in its kind's face (`kindFace`): an input `repl.input`,
    output `repl.output`, an error `repl.error`, a result `repl.result`, a
    diagnostic `repl.diagnostic` (over its line and column too) and a note
    `repl.note`, ended by a line feed unless it ends with one, the face
    over the text alone.
  - Markdown is its document's rich text, by the item's key (`Rendered`,
    which `Repl/Rendered.lean` fills), its folds scoped, ended by a line
    feed (`terminated`). No kind face is laid under it: its own faces
    (`text.prose`, `text.code-block`, ...) are its look. With no document
    (the parse was refused) it is its source, drawn as plain text is.
  - Rich content is its description as the backend gave it, every part
    kept, its folds scoped, ended by a line feed.
- **A turn's ending** is `-- interrupted`, or `-- failed: <words>`, in
  `repl.note`; nothing for a turn that completed or has not ended.
- **A note** of the REPL's own is `-- <text>` in `repl.note`.
- **The queue** (`Transcript.queued`), when it holds an input, is the note
  `-- queued`, or `-- queued (paused)`, then each queued input, oldest
  first, as `> ` in `repl.prompt` and its text in `repl.queued`. Its rows
  are no turn's start, and the transcript ends after them, before the
  marker.

## Where things are (`Positions`)

Each turn's input row's first byte, and an input item's (`turnStarts`), in
order; each turn's input row's first byte by the turn's number
(`turnRows`); each turn's first byte of its first non-empty item, by the
turn's number (`outputStarts`); and the transcript's end, where the marker
starts (`transcriptEnd`). They are read from the pieces and the byte length
of each (`layoutOf`), so a buffer written item by item reads them from the
extents it keeps (`Repl/Redraw.lean`) with no render. `layout` is the whole
render: every piece drawn, then the marker, with its positions.

Pinned by `ReplTest.renderChecks`.
-/

namespace Repl.Render

open ReplApi
open Editor (FaceName RichText)

/-- The face of a sent input's text. -/
def inputFace : FaceName :=
  ⟨"repl.input"⟩

/-- The face of an output item. -/
def outputFace : FaceName :=
  ⟨"repl.output"⟩

/-- The face of an error item. -/
def errorFace : FaceName :=
  ⟨"repl.error"⟩

/-- The face of a result item. -/
def resultFace : FaceName :=
  ⟨"repl.result"⟩

/-- The face of a diagnostic item. -/
def diagnosticFace : FaceName :=
  ⟨"repl.diagnostic"⟩

/-- The face of a note: a note item, a turn's ending, the REPL's own. -/
def noteFace : FaceName :=
  ⟨"repl.note"⟩

/-- The face of a queued input's text. -/
def queuedFace : FaceName :=
  ⟨"repl.queued"⟩

/-- The face an item of `kind` is drawn in. -/
def kindFace : Kind → FaceName
  | .input => inputFace
  | .output => outputFace
  | .error => errorFace
  | .result => resultFace
  | .diagnostic .. => diagnosticFace
  | .note => noteFace

/-- Whether an item's content holds no text: plain text, Markdown's source or
a rich description's text empty. -/
def contentEmpty : Content → Bool
  | .plain text => text.isEmpty
  | .markdown source => source.isEmpty
  | .rich description => description.text.isEmpty

/-- `text` under `face`, ended by a line feed unless it ends with one, the
span over `text` alone. -/
def row (face : FaceName) (text : String) : RichText :=
  let ended := if text.endsWith "\n" then text else text ++ "\n"
  { text := ended, spans := #[{ start := 0, stop := text.utf8ByteSize, face }] }

/-- `rich`, ended by a line feed when its text is not empty and does not end
with one, every part kept as it is: the reader's rule
(`AgentsApi.ConversationView.terminated`). -/
def terminated (rich : RichText) : RichText :=
  if rich.text.isEmpty || rich.text.endsWith "\n" then rich
  else { rich with text := rich.text ++ "\n" }

/-- `rich` with each fold key scoped by `name`, `<name>: <key>`, every other
part, and each fold's range, placeholder and state, kept as they are (the
module docs; `AgentsApi.ConversationView.scope`). -/
def scopeFolds (name : String) (rich : RichText) : RichText :=
  { rich with
    folds := rich.folds.map fun fold => { fold with key := ReplApi.Layout.foldKey name fold.key } }

/-- The key of an item of `id` that `occurrence` earlier items of the
transcript share their id with: `<id>#<occurrence>` (the module docs). -/
def itemKey (id : String) (occurrence : Nat) : String :=
  ReplApi.Layout.itemKey id occurrence

/-- Each Markdown item's rendered description, by its item key: none for an
item with no document, which is then drawn as its source. -/
abbrev Rendered :=
  String → Option RichText

/-- A sent input's rows: `> ` in the prompt face, then the input in the input
face, ended by a line feed. -/
def inputRows (input : String) : RichText :=
  RichText.append Input.marker (row inputFace input)

/-- The rows of an item's content (the module docs), the item's key `key`
and its kind `kind`, its Markdown from `rendered`. -/
def contentRows (rendered : Rendered) (key : String) (kind : Kind) : Content → RichText
  | .plain text => row (kindFace kind) text
  | .markdown source =>
    match rendered key with
    | some rich => terminated (scopeFolds key rich)
    | none => row (kindFace kind) source
  | .rich description => terminated (scopeFolds key description)

/-- An item's rows (the module docs), its key `key`, its Markdown from
`rendered`; empty for an item with no text. -/
def itemRows (rendered : Rendered) (key : String) (item : Item) : RichText :=
  if contentEmpty item.content then {}
  else
    match item.kind, item.content with
    | .diagnostic line column, .plain text => row diagnosticFace s!"{line}:{column}: {text}"
    | .diagnostic line column, content =>
      let label := s!"{line}:{column}: "
      RichText.append
        { text := label,
          spans := #[{ start := 0, stop := label.utf8ByteSize, face := diagnosticFace }] }
        (contentRows rendered key item.kind content)
    | .input, content => RichText.append Input.marker (contentRows rendered key .input content)
    | kind, content => contentRows rendered key kind content

/-- A note's row: `-- <text>` in the note face. -/
def noteRows (text : String) : RichText :=
  row noteFace s!"-- {text}"

/-- The note a turn's ending adds, if any. -/
def endingNote : TurnEnding → Option String
  | .completed => none
  | .interrupted => some "interrupted"
  | .failed words => some s!"failed: {words}"

/-- The rows of the queue `queued`, paused or not: the note `queued` (or
`queued (paused)`), then each input as `> ` in the prompt face and its text
in the queued face; nothing for an empty queue. -/
def queueRows (queued : Array String) (paused : Bool) : RichText :=
  if queued.isEmpty then {}
  else
    queued.foldl (fun rows text => rows.append (RichText.append Input.marker (row queuedFace text)))
      (noteRows (if paused then "queued (paused)" else "queued"))

/-- The key of a piece of the generated part (the module docs, "Pieces"). -/
inductive Piece.Key where
  /-- The input row of the turn numbered `turn`. -/
  | input (turn : Nat)
  /-- The item of the item key `key` (`itemKey`). -/
  | item (key : String)
  /-- The ending's note of the turn numbered `turn`. -/
  | ending (turn : Nat)
  /-- The `index`-th note of the REPL's own. -/
  | note (index : Nat)
  /-- The queue. -/
  | queue
  deriving DecidableEq, Repr, Inhabited, Hashable

/-- What a piece is drawn from, which decides whether it changed. -/
inductive Piece.Source where
  /-- A turn's input. -/
  | input (text : String)
  /-- An item, of the item key `key`. -/
  | item (key : String) (item : Item)
  /-- A turn's ending's note, none while it has none. -/
  | ending (note : Option String)
  /-- A note of the REPL's own. -/
  | note (text : String)
  /-- The queued inputs, and whether the queue is paused. -/
  | queue (queued : Array String) (paused : Bool)
  deriving DecidableEq, Repr, Inhabited

/-- One piece of the generated part (the module docs, "Pieces"). -/
structure Piece where
  /-- Its key. -/
  key : Piece.Key
  /-- What it is drawn from. -/
  source : Piece.Source
  deriving DecidableEq, Repr, Inhabited

/-- Whether `piece` draws no row, whatever is rendered: an item with no text,
a turn's ending with no note, an empty queue. -/
def Piece.blank (piece : Piece) : Bool :=
  match piece.source with
  | .item _ item => contentEmpty item.content
  | .ending note => note.isNone
  | .queue queued _ => queued.isEmpty
  | .input _ | .note _ => false

/-- The pieces of `transcript`, in order (the module docs, "Pieces"). -/
def pieces (transcript : Transcript) : Array Piece :=
  Id.run do
    let mut out : Array Piece := #[]
    let mut seen : Std.HashMap String Nat := {}
    let mut turn := 0
    let mut notes := 0
    for block in transcript.blocks do
      let items :=
        match block with
        | .opening items => items
        | .turn held => held.items
        | .note _ => #[]
      if let .turn held := block then
        out := out.push { key := .input turn, source := .input held.input }
      for item in items do
        let occurrence := seen.getD item.id 0
        seen := seen.insert item.id (occurrence + 1)
        let key := itemKey item.id occurrence
        out := out.push { key := .item key, source := .item key item }
      match block with
      | .turn held =>
        out := out.push { key := .ending turn, source := .ending (held.ending.bind endingNote) }
        turn := turn + 1
      | .note text =>
        out := out.push { key := .note notes, source := .note text }
        notes := notes + 1
      | .opening _ =>
        pure ()
    return out.push { key := .queue, source := .queue transcript.queued transcript.paused }

/-- The rows of `piece` (the module docs, "How each piece is drawn"), its
Markdown from `rendered`. -/
def pieceRows (rendered : Rendered) (piece : Piece) : RichText :=
  match piece.source with
  | .input text => inputRows text
  | .item key item => itemRows rendered key item
  | .ending note => (note.map noteRows).getD {}
  | .note text => noteRows text
  | .queue queued paused => queueRows queued paused

/-- Where things are in a REPL buffer's generated part (the module docs). -/
structure Positions where
  /-- The first byte of each turn's input row, and of each input item, in
  order. -/
  turnStarts : Array Nat := #[]
  /-- The first byte of each turn's input row, by the turn's number: where a
  send's landing puts the cursor first. -/
  turnRows : Array Nat := #[]
  /-- The first byte of each turn's first non-empty item, by the turn's
  number; none for a turn with none yet. -/
  outputStarts : Array (Option Nat) := #[]
  /-- Where the transcript ends and the marker starts. -/
  transcriptEnd : Nat := 0
  deriving DecidableEq, Repr, Inhabited

/-- The first byte of the turn `turn`'s first non-empty item, if it has
one. -/
def Positions.outputStart (positions : Positions) (turn : Nat) : Option Nat :=
  (positions.outputStarts[turn]?).join

/-- The positions of a generated part of `pieces`, each of the byte length
at its index in `lengths` (the module docs, "Where things are"). -/
def layoutOf (pieces : Array Piece) (lengths : Array Nat) : Positions :=
  Id.run do
    let mut positions : Positions := {}
    let mut here := 0
    -- The turn being read, with its first non-empty item's start so far.
    let mut current : Option (Option Nat) := none
    for (piece, length) in pieces.zip lengths do
      match piece.source with
      | .input _ =>
        positions :=
          { positions with
            turnStarts := positions.turnStarts.push here
            turnRows := positions.turnRows.push here }
        current := some none
      | .item _ item =>
        if 0 < length then
          if item.kind == .input then
            positions := { positions with turnStarts := positions.turnStarts.push here }
          if current == some none then
            current := some (some here)
      | .ending _ =>
        positions := { positions with outputStarts := positions.outputStarts.push current.join }
        current := none
      | .note _ | .queue .. =>
        pure ()
      here := here + length
    return { positions with transcriptEnd := here }

/-- How a transcript is laid out whole: its positions, and the generated
part, every piece then the marker. -/
structure Layout extends Positions where
  /-- The generated part: the transcript, then the marker. -/
  rich : RichText
  deriving Repr

/-- The whole layout of `transcript` (the module docs), its Markdown from
`rendered`, none by default, so Markdown is drawn as its source. -/
def layout (transcript : Transcript) (rendered : Rendered := fun _ => none) : Layout :=
  let pieces := pieces transcript
  let rows := pieces.map (pieceRows rendered)
  { toPositions := layoutOf pieces (rows.map (·.text.utf8ByteSize))
    rich := (rows.foldl RichText.append {}).append Input.marker }

end Repl.Render
