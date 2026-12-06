import Repl.Redraw
import ReplTest.Repl.Render
import ReplTest.Support.Beats

/-!
# Model tests: `Repl/Redraw.lean`

`redrawChecks`, `writeChecks` then `layoutForChecks`.

`writeChecks`: a REPL buffer redrawn item by item. `whole` of an empty
transcript is one write of the marker alone, and its record holds the one
blank queue piece; a plan from a transcript to itself writes nothing; a
replace by id is one write over exactly the replaced item's extent, every
other extent unchanged; an append to a streamed item is one write over that
item alone; an item added to the turn in flight with two inputs queued is
one insertion at the queue piece's start, the queue and the marker
untouched; a turn ending `interrupted` inserts its ending's note, and a
turn's completed end and its start write nothing; a clear is one deletion
of every block, the queue kept; two changes with an unchanged piece between
them are two writes, in descending start; and a record of other keys,
another byte total or another REPL gives `whole`. For every step of the
walk through the scripts, the queue, a restart and a clear
(`ReplTest/Support/Beats.lean`), the plan's writes applied in order with
the splice rule to the previous transcript's whole text give the next
one's, every part included, each write starts and stops at a row start, the
record after it is `whole`'s, and `renders` names exactly what the plan
wrote. The record's codec round-trips and reads a malformed tree as none.

`layoutForChecks`: where `layoutFor` reads positions from, over two
turns, the first answered by a Markdown item rendered to four rows where
its source has two (`markdownTurns`, `markdownRendered`): a record that
describes the transcript gives the positions of its extents' byte
lengths, rendering nothing; a record of other keys, of another REPL, or
none gives those of the transcript rendered again, its Markdown from
`rendered`; and either way the second turn starts after the rendered
rows, at the `> b` row of the rendered text. The test driver's root,
`ReplTest/Model.lean`, runs them.
-/

namespace ReplTest

open ReplApi
open ReplApiTest
open Repl
open Repl.Render
open Repl.Redraw

/-- Rendered Markdown of none: each Markdown item drawn as its source. -/
def noMarkdown : Rendered := fun _ => none

/-- The record `whole` leaves of the REPL 1's buffer showing `transcript`. -/
def wholeShown (transcript : Transcript) : Shown :=
  (whole 1 noMarkdown transcript 0).shown

/-- The generated part's length of a buffer showing `transcript` whole. -/
def wholeLength (transcript : Transcript) : Nat :=
  (wholeShown transcript).length + Input.markerBytes

/-- The plan from `previous`, shown as `whole` left it, to `next`. -/
def planFrom (previous next : Transcript) : Plan :=
  plan noMarkdown (some previous) (some (wholeShown previous)) 1 next (wholeLength previous)

/-- `rich` with `writes` applied in order by the splice rule. -/
def applied (rich : Editor.RichText) (writes : Array Write) : Editor.RichText :=
  writes.foldl (fun held write => held.splice write.start write.stop write.piece) rich

/-- Whether `offset` is at a row start of `text`. -/
def atRowStart (text : String) (offset : Nat) : Bool :=
  offset == 0 || Editor.RichText.bytes text (offset - 1) offset == "\n"

/-- The byte `key`'s piece starts at in `shown`, and its extent. -/
def extentOf (shown : Shown) (key : Piece.Key) : Option (Nat × Extent) := do
  let at_ ← shown.keys.findIdx? (· == key)
  return ((starts shown)[at_]?.getD 0, ← shown.extents[at_]?)

/-- `transcript` with the batch of `events` applied. -/
def withEvents (transcript : Transcript) (events : Array Event) : Transcript :=
  transcript.applyBatch { events }

/-- A turn `go` in flight holding the note `note-1`, `running`, and the output
`after`. -/
def runningThenAfter : Transcript :=
  withEvents (({} : Transcript).send "go")
    #[.turnStarted, .add (Fake.plainItem "note-1" .note "running"),
      .add (Fake.plainItem "after" .output "after")]

/-- The source of `markdownTurns`' Markdown item: two rows. -/
def markdownSource : String :=
  "# A\nbody"

/-- `markdownSource` as rendered: four rows, more bytes than the source's. -/
def markdownDescribed : Editor.RichText :=
  { text := "A\n\nbody\nmore" }

/-- Rendered Markdown of the item key `md#0` alone, as `markdownDescribed`. -/
def markdownRendered : Rendered := fun key => if key == "md#0" then some markdownDescribed else none

/-- Two ended turns: `a`, answered by the Markdown item `id` of
`markdownSource`, then `b`, answered by the output `x`. -/
def markdownTurns (id : String := "md") : Transcript :=
  let first :=
    withEvents (({} : Transcript).send "a")
      #[.turnStarted, .add { id, kind := .result, content := .markdown markdownSource },
        .turnEnded .completed]
  withEvents (first.send "b")
    #[.turnStarted, .add (Fake.plainItem "x" .output "x"), .turnEnded .completed]

/-- The checks of `layoutFor`: where things are read from. -/
def layoutForChecks : List Check :=
  [{  name :=
        "layoutFor reads the positions from a record that describes the transcript, its extents' byte lengths, rendering nothing"
      run := do
        let transcript := markdownTurns
        let shown := (whole 1 markdownRendered transcript 0).shown
        let grown :=
          { shown with
            extents := shown.extents.map fun extent => { extent with bytes := extent.bytes + 1 } }
        let read := layoutFor noMarkdown 1 transcript (some shown)
        saw
            (read == layoutOf (pieces transcript) (shown.extents.map (·.bytes)) &&
              read == (layout transcript markdownRendered).toPositions &&
              read != (layout transcript).toPositions &&
              layoutFor markdownRendered 1 transcript (some grown) ==
                layoutOf (pieces transcript) (grown.extents.map (·.bytes)))
            (repr read).pretty },
    { name :=
        "layoutFor renders the transcript again, its Markdown from rendered, for a record of other keys, of another REPL, or none"
      run := do
        let transcript := markdownTurns
        let expected := (layout transcript markdownRendered).toPositions
        let otherKeys := (whole 1 noMarkdown (markdownTurns "other") 0).shown
        let otherRepl := { (whole 1 noMarkdown transcript 0).shown with number := 2 }
        let read :=
          [some otherKeys, some otherRepl, none].map (layoutFor markdownRendered 1 transcript)
        saw
            (read.all (· == expected) && expected != (layout transcript).toPositions &&
              otherKeys.keys != (pieces transcript).map (·.key) &&
              otherKeys.keys.size == (pieces transcript).size)
            (repr read).pretty },
    { name :=
        "a Markdown item rendered to more rows than its source moves the turn starts after it to the rendered text's rows, read from the record and rendered again alike"
      run := do
        let transcript := markdownTurns
        let text := (layout transcript markdownRendered).rich.text
        let second := ("> a\n" ++ markdownDescribed.text ++ "\n").utf8ByteSize
        let fromRecord :=
          layoutFor noMarkdown 1 transcript (some (whole 1 markdownRendered transcript 0).shown)
        let renderedAgain := layoutFor markdownRendered 1 transcript none
        let rows (rendered : Rendered) : List Nat :=
          ((pieces transcript).filter (·.key == .item "md#0")).toList.map fun piece =>
            (Extent.of (pieceRows rendered piece)).rows
        saw
            (rows markdownRendered == [4] && rows noMarkdown == [2] &&
              fromRecord.turnStarts == #[0, second] &&
              renderedAgain.turnStarts == #[0, second] &&
              atRowStart text second &&
              Editor.RichText.bytes text second (second + 4) == "> b\n" &&
              (layout transcript).turnStarts ==
                #[0, ("> a\n" ++ markdownSource ++ "\n").utf8ByteSize])
            s!"{repr fromRecord.turnStarts} {repr renderedAgain.turnStarts} {repr text}" }]

/-- The checks of `Repl/Redraw.lean`'s writes and its record. -/
def writeChecks : List Check :=
  [{  name :=
        "whole of an empty transcript is one write of the marker alone, and its record holds the one blank queue piece"
      run := do
        let made := whole 1 noMarkdown {} 0
        saw
            (made.writes == #[{ start := 0, stop := 0, piece := Input.marker }] &&
              made.shown.keys == #[.queue] &&
              made.shown.extents == #[{ bytes := 0, rows := 0 }] &&
              made.shown.number == 1)
            (repr made).pretty },
    { name := "a plan from a transcript to itself writes nothing"
      run := do
        let transcript := played Fake.echo ["1", "2"]
        let made := planFrom transcript transcript
        saw
            (made.writes.isEmpty && made.shown.wrote.isEmpty &&
              made.shown.keys == (wholeShown transcript).keys &&
              made.shown.extents == (wholeShown transcript).extents)
            (repr made).pretty },
    { name :=
        "a replace by id is one write over exactly the replaced item's extent, every other extent unchanged"
      run := do
        let next :=
          withEvents runningThenAfter
            #[.replace (Fake.plainItem "note-1" .note "done\nwith\nthree rows")]
        let made := planFrom runningThenAfter next
        let before := wholeShown runningThenAfter
        let some (start, extent) := extentOf before (.item "note-1#0") | return false
        let others (shown : Shown) :=
          (shown.keys.zip shown.extents).filter (·.1 != .item "note-1#0")
        saw
            (made.writes.map (fun write => (write.start, write.stop)) ==
                #[(start, start + extent.bytes)] &&
              made.writes.map (·.piece.text) == #["done\nwith\nthree rows\n"] &&
              others made.shown == others before &&
              made.shown.wrote == #[.item "note-1#0"])
            (repr made).pretty },
    { name := "an append to a streamed item is one write over that item alone"
      run := do
        let beats := turnBeats Fake.streams 1 "go" {}
        let some previous := beats[2]? | return false
        let some next := beats[3]? | return false
        let made := planFrom previous next
        let some (start, extent) := extentOf (wholeShown previous) (.item "out-1#0") | return false
        saw
            (made.writes.map (fun write => (write.start, write.stop, write.piece.text)) ==
                #[(start, start + extent.bytes, "one two \n")] &&
              made.shown.wrote == #[.item "out-1#0"])
            (repr made).pretty },
    { name :=
        "an item added to the turn in flight with two inputs queued is one insertion at the queue piece's start, the queue and the marker untouched"
      run := do
        let previous := ((runningThenAfter.enqueue "b").enqueue "c")
        let next := withEvents previous #[.add (Fake.plainItem "late" .output "late")]
        let made := planFrom previous next
        let some (queueStart, queue) := extentOf (wholeShown previous) .queue | return false
        saw
            (made.writes.map (fun write => (write.start, write.stop, write.piece.text)) ==
                #[(queueStart, queueStart, "late\n")] &&
              0 < queue.bytes &&
              (extentOf made.shown .queue).map (·.2) == some queue &&
              made.shown.wrote == #[.item "late#0"])
            (repr made).pretty },
    { name :=
        "a turn ending interrupted inserts its ending's note, and a turn's completed end and its start write nothing"
      run := do
        let sent := ({} : Transcript).send "go"
        let started := withEvents sent #[.turnStarted]
        let interrupted := withEvents runningThenAfter #[.turnEnded .interrupted]
        let completed := withEvents runningThenAfter #[.turnEnded .completed]
        let made := planFrom runningThenAfter interrupted
        let some (endingStart, _) :=
          extentOf (wholeShown runningThenAfter) (.ending 0) | return false
        saw
            (made.writes.map (fun write => (write.start, write.stop, write.piece.text)) ==
                #[(endingStart, endingStart, "-- interrupted\n")] &&
              made.shown.wrote == #[.ending 0] &&
              (planFrom runningThenAfter completed).writes.isEmpty &&
              (planFrom sent started).writes.isEmpty)
            (repr made).pretty },
    { name := "a clear is one deletion of every block, and the queue piece is kept"
      run := do
        let previous := (played Fake.echo ["1", "2"]).enqueue "b"
        let made := planFrom previous previous.clear
        let some (queueStart, _) := extentOf (wholeShown previous) .queue | return false
        saw
            (made.writes.map (fun write => (write.start, write.stop, write.piece.text)) ==
                #[(0, queueStart, "")] &&
              made.shown.keys == #[.queue] &&
              made.shown.wrote.isEmpty)
            (repr made).pretty },
    { name := "two changes with an unchanged piece between them are two writes, in descending start"
      run := do
        let previous :=
          withEvents (({} : Transcript).send "go")
            #[.turnStarted, .add (Fake.plainItem "a" .output "a"),
              .add (Fake.plainItem "b" .output "b"), .add (Fake.plainItem "c" .output "c")]
        let next :=
          withEvents previous
            #[.replace (Fake.plainItem "a" .output "A"), .replace (Fake.plainItem "c" .output "C")]
        let made := planFrom previous next
        saw
            (made.writes.map (fun write => (write.start, write.stop, write.piece.text)) ==
                #[(9, 11, "C\n"), (5, 7, "A\n")] &&
              made.shown.wrote == #[.item "a#0", .item "c#0"])
            (repr made).pretty },
    { name := "a record of other keys, another byte total or another REPL gives whole"
      run := do
        let previous := runningThenAfter
        let next := withEvents previous #[.append "after" " more"]
        let shown := wholeShown previous
        let length := wholeLength previous
        let isWhole (made : Plan) : Bool :=
          made.writes.map (fun write => (write.start, write.stop)) == #[(0, length)] &&
            made.shown.wrote == (wholeShown next).keys
        saw
            (isWhole (plan noMarkdown (some previous) (some (wholeShown next)) 1 next length) &&
              isWhole
                (plan noMarkdown (some previous)
                  (some { shown with extents := shown.extents.push { bytes := 1, rows := 0 } }) 1
                  next length) &&
              isWhole
                (plan noMarkdown (some previous) (some { shown with number := 2 }) 1 next length) &&
              isWhole (plan noMarkdown none (some shown) 1 next length) &&
              isWhole (plan noMarkdown (some previous) none 1 next length) &&
              !isWhole (planFrom previous next))
            (repr (planFrom previous next)).pretty },
    { name :=
        "for every step of the walk through the scripts, the queue, a restart and a clear, the writes applied in order give the next whole text and parts, each at a row start, the record after them is whole's, and renders names what the plan wrote"
      run := do
        let steps := walkthrough.zip (walkthrough.extract 1 walkthrough.size)
        let failing :=
          steps.filter fun (previous, next) =>
            let made := planFrom previous next
            let held := (layout previous).rich
            let after := applied held made.writes
            let expected := wholeShown next
            after != (layout next).rich ||
              !made.writes.all
                  (fun write =>
                    atRowStart held.text write.start && atRowStart held.text write.stop) ||
              (made.writes.zip (made.writes.extract 1 made.writes.size)).any
                (fun (later, earlier) => later.start < earlier.stop) ||
              made.shown.keys != expected.keys ||
              made.shown.extents != expected.extents ||
              renders (some previous) (some (wholeShown previous)) 1 next (wholeLength previous) !=
                made.shown.wrote
        saw (failing.isEmpty && 30 < steps.size) s!"{steps.size} {repr (failing.map (·.2))}" },
    { name := "the record's codec round-trips, and a malformed tree reads as none"
      run := do
        let shown :=
          { (wholeShown ((played Fake.echo ["1"]).note "n")) with
            wrote := #[.input 0, .item "out-1#0"] }
        let malformed : List Editor.Value :=
          [.nat 1, .list [.nat 1, .list [], .list [], .list [], .null],
            .list [.nat 1, .list [.list [.str "item"]], .list [.list [.nat 1, .nat 1]], .list []],
            .list [.nat 1, .list [.list [.str "queue"]], .list [], .list []]]
        saw
            (Shown.decode shown.encode == some shown &&
              shownStore.decode (shownStore.encode #[shown, wholeShown {}]) ==
                some #[shown, wholeShown {}] &&
              malformed.all (Shown.decode · == none))
            (repr shown).pretty }]

/-- The checks of `Repl/Redraw.lean`: its writes and its record, then where
the positions a command reads come from. -/
def redrawChecks : List Check :=
  writeChecks ++ layoutForChecks

end ReplTest
