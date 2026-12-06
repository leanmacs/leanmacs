/-!
# Where a send lands the sending view's cursor

The rule that puts the cursor of the view a send was made from on the
first line of the turn's output, and holds it there while the output
streams, so the reply is read from the top (docs/design/repl.md, "Settled
rules", rules 2 to 6), pure. `Repl.lean` records a landing at the send and
steps each landing of a buffer after each write (`Landing.step`).

- **At the send**, when the sending view's cursor was in the input area,
  the cursor is put at the start of the turn's input row, and that row
  becomes the view's top row. The landing is `awaiting`, `placed` there.
  A send made from the transcript records no landing: the reader has
  chosen their place.
- **When the turn's first output appears** (its `outputStart`), the cursor
  is moved to that output's first byte, the first line of the output, and
  the landing is `landed` (`place`, then `hold`). The view is a kept view
  (`Repl/Generated/Follow.lean`): its top row and its cursor hold while the
  output streams.
- **At the turn's end**, a landing still live whose view shows the
  transcript's last row (the reply fits on screen) puts the cursor back at
  the region's end (`toInput`), so a short evaluation leaves the user ready
  to type; one whose view does not is dropped, so a long reply stays where
  it is read from. A turn whose first output and its end come in the same
  write does both, in that order: the cursor is placed on the output, then
  returned to the input or left there (`place`, then `toInput` or
  `drop`).
- **A landing is live** only while the view's selection is collapsed and
  its head is where the landing last placed it. A moved cursor, or a
  selection being made, drops it (`drop`), and nothing moves that view.
- **A write that moves the view's head** (a replace of an item above it,
  `Repl/Generated.lean`) moves a landing placed at the head before the
  write to the head after it (`moved`), so the landing stays live: the
  cursor is still where the landing put it, on the same text.
- **Only the sending view** gets a landing: every other view of the buffer
  follows if its cursor is in the input area and is kept otherwise.

Pinned by `ReplTest.landingChecks`.
-/

namespace Repl

/-- How far a landing has come. -/
inductive Landing.Stage where
  /-- Waiting for the turn's first output: the cursor is on the turn's
  input row. -/
  | awaiting
  /-- On the first line of the turn's output. -/
  | landed
  deriving DecidableEq, Repr, Inhabited

/-- A send's landing in one view (the module docs). -/
structure Landing where
  /-- The view's number. -/
  view : Nat
  /-- The turn's number in the transcript (`Transcript.turns`). -/
  turn : Nat
  /-- Where it last put the view's cursor. -/
  placed : Nat
  /-- How far it has come. -/
  stage : Landing.Stage := .awaiting
  deriving DecidableEq, Repr, Inhabited

/-- What a landing does once the cursor is on the output's first line. -/
inductive Landing.After where
  /-- Hold `landing`, landed there: the turn has not ended. -/
  | hold (landing : Landing)
  /-- Put the cursor back at the region's end and drop the landing: the
  turn ended in the same write, and the view shows the transcript's last
  row. -/
  | toInput
  /-- Drop the landing and move nothing more: the turn ended in the same
  write, and the view does not show the transcript's last row. -/
  | drop
  deriving DecidableEq, Repr

/-- What a landing does after a write. -/
inductive Landing.Step where
  /-- Nothing: the turn has no output yet and has not ended. -/
  | keep
  /-- Put the cursor at `offset`, the output's first byte, then do
  `after`. -/
  | place (offset : Nat) (after : Landing.After)
  /-- Put the cursor back at the region's end and drop the landing. -/
  | toInput
  /-- Drop the landing and move nothing. -/
  | drop
  deriving DecidableEq, Repr

/-- What `landing` does after a write (the module docs), given the view's
cursor's `head`, whether its selection is `collapsed`, the turn's
`outputStart`, whether the turn has `ended`, and whether the view shows the
transcript's last row (`lastShown`). A turn whose first output and end come
in the same write places the cursor on the output first, then ends as the
end says (`Landing.After`). -/
def Landing.step (landing : Landing) (head : Nat) (collapsed : Bool) (outputStart : Option Nat)
    (ended lastShown : Bool) : Landing.Step :=
  if !collapsed || head != landing.placed then .drop
  else
    match landing.stage, outputStart with
    | .awaiting, some offset =>
      .place offset
        (if !ended then
          .hold
            { landing with
              placed := offset, stage := .landed }
        else if lastShown then .toInput else .drop)
    | _, _ => if !ended then .keep else if lastShown then .toInput else .drop

/-- `landing` after a write that moved its view's head from `before` to
`after`: placed at `after` when it was placed at `before`, and as it was
otherwise (the module docs). -/
def Landing.moved (landing : Landing) (before after : Nat) : Landing :=
  if landing.placed == before then { landing with placed := after } else landing

end Repl
