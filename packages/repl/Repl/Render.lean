import Repl.Input
import Repl.Transcript

/-!
# How a REPL's transcript is drawn

The text and faces of a REPL buffer's generated part (docs/design/repl.md,
"The REPL buffer"), pure: the transcript, then the input region's marker
(`Repl/Input.lean`), with where each turn starts, where each turn's output
starts and where the transcript ends (`Layout`). It takes no backend, so
every backend's transcript is drawn alike.

- **A turn** is its input row, `> ` in `repl.prompt` and the input in
  `repl.input`, ended by a line feed, then its items, then its ending's
  note when it did not complete: `-- interrupted`, or `-- failed: <words>`.
- **An item** is its text, ended by a line feed unless it ends with one, in
  its kind's face over its text (`kindFace`): output `repl.output`, an error
  `repl.error`, a result `repl.result`, a diagnostic `repl.diagnostic`
  after `<line>:<column>: `, and a note `repl.note`. An input item is drawn
  as a sent input is, `> ` and its text. An empty item writes no row.
  Markdown is drawn as its source and rich content as its description's
  text, its parts dropped (phase 4 renders both).
- **A note** of the REPL's own is `-- <text>` in `repl.note`.
- **The queue** (`Transcript.queued`), when it holds an input, is drawn
  after the blocks: the note `-- queued`, or `-- queued (paused)`, then
  each queued input, oldest first, as `> ` in `repl.prompt` and its text in
  `repl.queued`. Its rows are no turn's start, and the transcript ends
  after them, before the marker.
- **Where things are** (`Layout`): each turn's input row's first byte, and
  an input item's (`turnStarts`), in order; each turn's input row's first
  byte by the turn's number (`turnRows`); each turn's first byte of its
  first non-empty item, by the turn's number (`outputStart`); and the
  transcript's end, where the marker starts (`transcriptEnd`).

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

/-- The text an item's content holds, as this phase draws it: plain text,
Markdown's source, or a rich description's text. -/
def contentText : Content → String
  | .plain text => text
  | .markdown source => source
  | .rich description => description.text

/-- `text` under `face`, ended by a line feed unless it ends with one, the
span over `text` alone. -/
def row (face : FaceName) (text : String) : RichText :=
  let ended := if text.endsWith "\n" then text else text ++ "\n"
  { text := ended, spans := #[{ start := 0, stop := text.utf8ByteSize, face }] }

/-- A sent input's rows: `> ` in the prompt face, then the input in the input
face, ended by a line feed. -/
def inputRows (input : String) : RichText :=
  RichText.append Input.marker (row inputFace input)

/-- An item's rows, empty for an item with no text (the module docs). -/
def itemRows (item : Item) : RichText :=
  let text := contentText item.content
  if text.isEmpty then {}
  else
    match item.kind with
    | .input => inputRows text
    | .diagnostic line column => row diagnosticFace s!"{line}:{column}: {text}"
    | kind => row (kindFace kind) text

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

/-- How a transcript is laid out (the module docs). -/
structure Layout where
  /-- The generated part: the transcript, then the marker. -/
  rich : RichText
  /-- The first byte of each turn's input row, and of each input item, in
  order. -/
  turnStarts : Array Nat
  /-- The first byte of each turn's input row, by the turn's number: where a
  send's landing puts the cursor first. -/
  turnRows : Array Nat
  /-- The first byte of each turn's first non-empty item, by the turn's
  number; none for a turn with none yet. -/
  outputStarts : Array (Option Nat)
  /-- Where the transcript ends and the marker starts. -/
  transcriptEnd : Nat
  deriving Repr

/-- The first byte of the turn `turn`'s first non-empty item, if it has
one. -/
def Layout.outputStart (layout : Layout) (turn : Nat) : Option Nat :=
  (layout.outputStarts[turn]?).join

/-- What the drawing so far holds: the transcript's description, the turn
starts and the output starts. -/
private structure Drawn where
  rich : RichText := {}
  turnStarts : Array Nat := #[]
  turnRows : Array Nat := #[]
  outputStarts : Array (Option Nat) := #[]

/-- `drawn` with `piece` after it. -/
private def Drawn.put (drawn : Drawn) (piece : RichText) : Drawn :=
  { drawn with rich := drawn.rich.append piece }

/-- Where the drawing so far ends. -/
private def Drawn.here (drawn : Drawn) : Nat :=
  drawn.rich.text.utf8ByteSize

/-- `drawn` with `items` after it, each input item a turn start; and the
first byte of the first non-empty one, if any. -/
private def Drawn.items (drawn : Drawn) (items : Array Item) : Drawn × Option Nat :=
  items.foldl
    (fun (drawn, first) item =>
      let rows := itemRows item
      if rows.text.isEmpty then (drawn, first)
      else
        let here := drawn.here
        let drawn :=
          if item.kind == .input then { drawn with turnStarts := drawn.turnStarts.push here }
          else drawn
        (drawn.put rows, first.orElse fun _ => some here))
    (drawn, none)

/-- The layout of `transcript` (the module docs). -/
def layout (transcript : Transcript) : Layout :=
  let drawn :=
    transcript.blocks.foldl
      (fun drawn block =>
        match block with
        | .opening items => (drawn.items items).1
        | .turn turn =>
          let drawn :=
            { drawn with
              turnStarts := drawn.turnStarts.push drawn.here,
              turnRows := drawn.turnRows.push drawn.here }
          let drawn := drawn.put (inputRows turn.input)
          let (drawn, first) := drawn.items turn.items
          let drawn := { drawn with outputStarts := drawn.outputStarts.push first }
          match turn.ending.bind endingNote with
          | some text => drawn.put (noteRows text)
          | none => drawn
        | .note text => drawn.put (noteRows text))
      ({} : Drawn)
  let drawn := drawn.put (queueRows transcript.queued transcript.paused)
  { rich := drawn.rich.append Input.marker, turnStarts := drawn.turnStarts,
    turnRows := drawn.turnRows
    outputStarts := drawn.outputStarts, transcriptEnd := drawn.here }

end Repl.Render
