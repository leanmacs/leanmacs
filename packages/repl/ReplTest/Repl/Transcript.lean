import Repl.Transcript
import ReplApiTest.Fake
import ReplTest.Check

/-!
# Model tests: `Repl/Transcript.lean`

`transcriptChecks`: a REPL's transcript through the beats of `repl-api`'s
fake scripts (`ReplApiTest/Fake.lean`). A sent input is a turn at once,
and its items land in it, after its input and before any note; appends
extend an item; a replace keeps the item's place; an append and a replace
reach the last item of their id alone, so a later session's reuse of an id
leaves the earlier session's item as it was; an interrupted or failed
turn keeps its ending; items a session sent before its first input are
opening items before the first turn, one that crosses an input not yet
taken among them; the session's end is a note; a turn closed not taken, or
by its session's end before its start or mid-turn, is never matched again,
so the next input's turn takes the next start and items, and the next
session's opening items are an opening block; a clear empties its blocks.
The queue of inputs sent mid-turn: enqueued oldest first, dequeued oldest
first, paused, and cleared with its count; a clear keeps it, and no send,
note, close or event touches it. The test driver's root, `ReplTest/Model.lean`, runs them.
-/

namespace ReplTest

open ReplApi
open ReplApiTest
open Repl

/-- `transcript` with `text` sent and every beat of `script`'s turn for it,
the `turn`-th, applied in order. -/
def playedTurn (script : Fake.Script) (turn : Nat) (text : String) (transcript : Transcript) :
    Transcript :=
  (script.onInput turn text).foldl (fun held beat => held.applyBatch { events := beat })
    (transcript.send text)

/-- The transcript of `script` sent `inputs` in order, each turn run to its
end. -/
def played (script : Fake.Script) (inputs : List String) : Transcript :=
  inputs.zipIdx.foldl (fun held (text, index) => playedTurn script (index + 1) text held) {}

/-- The checks of the transcript. -/
def transcriptChecks : List Check :=
  [{  name :=
        "a sent input is a turn not yet started, and echo's turns each hold their input and its output item, completed"
      run := do
        let sent := ({} : Transcript).send "1 + 1"
        let shown := played Fake.echo ["1 + 1", "2"]
        saw
            (sent.turns == #[{ input := "1 + 1" }] &&
              shown.turns ==
                #[{ input := "1 + 1", started := true
                    items := #[Fake.plainItem "out-1" .output "1 + 1"], ending := some .completed },
                  { input := "2", started := true, items := #[Fake.plainItem "out-2" .output "2"]
                    ending := some .completed }] &&
              shown.blocks.size == 2)
            (repr shown).pretty },
    { name := "streamed appends extend the item, in its turn"
      run := do
        let shown := played Fake.streams ["go"]
        let firstBeat :=
          ({} : Transcript).send "go" |>.applyBatch
            { events := (Fake.streams.onInput 1 "go").headD #[] }
        saw
            (shown.turns.map (·.items) == #[#[Fake.plainItem "out-1" .output "one two three"]] &&
              firstBeat.turns.map (·.items) == #[#[Fake.plainItem "out-1" .output ""]] &&
              firstBeat.turns.map (·.inFlight) == #[true])
            (repr shown).pretty },
    { name := "streamed Markdown extends its source"
      run := do
        let shown := played Fake.markdown ["go"]
        saw
            (shown.turns.map (·.items) ==
              #[#[{ id := "md-1", kind := .result,
                    content := .markdown "# Result\n\n- **one**\n" }]])
            (repr shown).pretty },
    { name := "a replace keeps the item's place, and a rich item is replaced whole"
      run := do
        let notes := played Fake.replaces ["go"]
        let rich := played Fake.rich ["go"]
        let streamed :=
          (({} : Transcript).send "go").applyBatch
            {
              events :=
                #[.turnStarted, .add (Fake.plainItem "a" .output "first"),
                  .add (Fake.plainItem "b" .note "running"),
                  .add (Fake.plainItem "c" .output "last"),
                  .replace (Fake.plainItem "b" .note "done")] }
        saw
            (notes.turns.map (·.items) == #[#[Fake.plainItem "note-1" .note "done"]] &&
              rich.turns.map (·.items) ==
                #[#[{ id := "call-1", kind := .note,
                      content := .rich (Fake.richCall 1 "completed") }]] &&
              streamed.turns.map (fun turn => turn.items.map (·.id)) == #[#["a", "b", "c"]] &&
              streamed.turns.map (fun turn => turn.items[1]?) ==
                #[some (Fake.plainItem "b" .note "done")])
            (repr streamed).pretty },
    { name :=
        "an append and a replace reach only the last item of their id: after a session's end, a later session's item of the same id is the one changed"
      run := do
        let restarted (transcript : Transcript) : Transcript :=
          (transcript.apply (.ended .stopped)).note "session restarted"
        let streamed := playedTurn Fake.streams 1 "go" (restarted (played Fake.streams ["go"]))
        let firstBeat :=
          ({} : Transcript).send "go" |>.applyBatch
            { events := (Fake.replaces.onInput 1 "go").headD #[] }
        let replaced := playedTurn Fake.replaces 1 "go" (restarted firstBeat)
        let itemsOf (transcript : Transcript) : Array (Array Item) := transcript.turns.map (·.items)
        saw
            (itemsOf streamed ==
                #[#[Fake.plainItem "out-1" .output "one two three"],
                  #[Fake.plainItem "out-1" .output "one two three"]] &&
              itemsOf replaced ==
                #[#[Fake.plainItem "note-1" .note "running"],
                  #[Fake.plainItem "note-1" .note "done"]])
            s!"{repr (itemsOf streamed)} {repr (itemsOf replaced)}" },
    { name := "a failed turn keeps its items in order and its ending, and an interrupted one its"
      run := do
        let failed := played Fake.fails ["x"]
        let interrupted :=
          ((({} : Transcript).send "slow").applyBatch
                { events := (Fake.echo.onInput 1 "slow").headD #[] }).applyBatch
            { events := Fake.echo.onInterrupt }
        saw
            (failed.turns ==
                #[{ input := "x", started := true
                    items :=
                      #[Fake.plainItem "err-1" .error "unknown identifier 'x'",
                        Fake.plainItem "diag-1" (.diagnostic 1 0) "unknown identifier"]
                    ending := some (.failed "the evaluation failed") }] &&
              interrupted.turns.map (·.ending) == #[some .interrupted])
            (repr failed).pretty },
    { name :=
        "items sent before the first input are opening items before the first turn, an item that crosses an input not yet taken among them, and later items land in the turn"
      run := do
        let opened := ({} : Transcript).applyBatch { events := Fake.resumedHistory }
        let crossed :=
          (opened.send "1 + 1").applyBatch
            {
              events :=
                #[.add (Fake.plainItem "late" .note "replayed late"), .turnStarted,
                  .add (Fake.plainItem "out-1" .output "2")] }
        saw
            (opened.blocks ==
                #[.opening
                    #[Fake.plainItem "in-0" .input "1 + 1", Fake.plainItem "out-0" .output "2"]] &&
              crossed.blocks ==
                #[.opening
                    #[Fake.plainItem "in-0" .input "1 + 1", Fake.plainItem "out-0" .output "2",
                      Fake.plainItem "late" .note "replayed late"],
                  .turn
                    { input := "1 + 1", started := true
                      items := #[Fake.plainItem "out-1" .output "2"] }])
            (repr crossed).pretty },
    { name := "a status changes nothing, and the session's end is a note after the turns"
      run := do
        let shown := played Fake.echo ["1"]
        let ended :=
          (shown.apply (.status #[{ name := "title", value := "t" }])).apply (.ended (.exited (-1)))
        saw
            (shown.apply (.status #[{ name := "title", value := "t" }]) == shown &&
              ended.blocks.back? == some (.note "session ended: exited -1") &&
              Ending.words .stopped == "stopped" &&
              Ending.words (.failed "gone") == "failed: gone")
            (repr ended).pretty },
    { name :=
        "an input the backend refused is closed not taken, and the next input's turn takes the next start and its items"
      run := do
        let shown :=
          (((({} : Transcript).send "x").close Transcript.notTakenWords).send "y").applyBatch
            { events := #[.turnStarted, .add (Fake.plainItem "out-1" .output "y")] }
        saw
            (shown.turns ==
              #[{ input := "x", ending := some (.failed Transcript.notTakenWords) },
                { input := "y", started := true, items := #[Fake.plainItem "out-1" .output "y"] }])
            (repr shown).pretty },
    { name :=
        "a session that ends before it takes a sent input closes that turn, so the next session's first turn takes the next start and its items"
      run := do
        let ended := ((({} : Transcript).send "x").apply (.ended .stopped)).note "session restarted"
        let shown :=
          (ended.send "y").applyBatch
            { events := #[.turnStarted, .add (Fake.plainItem "out-1" .output "y")] }
        saw
            (shown.turns ==
                #[{ input := "x", ending := some (.failed Transcript.sessionEndedWords) },
                  { input := "y", started := true,
                    items := #[Fake.plainItem "out-1" .output "y"] }] &&
              shown.blocks.size == 4)
            (repr shown).pretty },
    { name :=
        "a session that ends mid-turn closes the turn in flight, so the next session's opening items are an opening block after it"
      run := do
        let midTurn :=
          (({} : Transcript).send "x").applyBatch
            { events := #[.turnStarted, .add (Fake.plainItem "out-1" .output "partial")] }
        let closed := (midTurn.close Transcript.sessionEndedWords).note "session restarted"
        let ended := (midTurn.apply (.ended (.failed "gone"))).note "session restarted"
        let opening := Fake.plainItem "in-0" .input "replayed"
        let x : Turn :=
          { input := "x", started := true, items := #[Fake.plainItem "out-1" .output "partial"]
            ending := some (.failed Transcript.sessionEndedWords) }
        saw
            ((closed.apply (.add opening)).blocks ==
                #[.turn x, .note "session restarted", .opening #[opening]] &&
              (ended.apply (.add opening)).blocks ==
                #[.turn x, .note "session ended: failed: gone", .note "session restarted",
                  .opening #[opening]])
            (repr (ended.apply (.add opening))).pretty },
    { name := "a clear empties the transcript, and a note is added after what is there"
      run := do
        let shown := (played Fake.echo ["1", "2"]).note "session restarted"
        saw
            (shown.clear == {} && shown.blocks.back? == some (.note "session restarted") &&
              shown.turns.size == 2)
            (repr shown).pretty },
    { name :=
        "the queue: enqueue appends oldest first, dequeue gives the oldest and the rest, a pause sets the flag, and clearing the queue empties and unpauses it and says how many it cleared"
      run := do
        let queued := (({} : Transcript).enqueue "b").enqueue "c"
        let paused := queued.pauseQueue
        let (cleared, count) := paused.clearQueue
        saw
            (queued.queued == #["b", "c"] && !queued.paused &&
              queued.dequeue? == some ("b", { queued with queued := #["c"] }) &&
              ({} : Transcript).dequeue? == none &&
              paused.paused &&
              paused.queued == #["b", "c"] &&
              cleared.queued.isEmpty &&
              !cleared.paused &&
              count == 2 &&
              ({} : Transcript).clearQueue == ({}, 0))
            (repr paused).pretty },
    { name :=
        "a clear empties the blocks and keeps the queue and its pause; a send, a note, a close and every event keep the queue and its pause"
      run := do
        let held := ((played Fake.echo ["1"]).enqueue "b").pauseQueue
        let midTurn :=
          (held.send "x").applyBatch
            { events := #[.turnStarted, .add (Fake.plainItem "out-2" .output "partial")] }
        let events : List Event :=
          [.turnStarted, .add (Fake.plainItem "o" .output "a"), .append "o" "b",
            .replace (Fake.plainItem "o" .note "c"), .turnEnded .interrupted,
            .status #[{ name := "title", value := "t" }], .ended .stopped]
        let keeps (transcript : Transcript) : Bool :=
          transcript.queued == #["b"] && transcript.paused
        saw
            (held.clear.blocks.isEmpty && keeps held.clear && keeps (held.send "x") &&
              keeps (held.note "n") &&
              keeps (held.close "why") &&
              keeps midTurn &&
              events.all (fun event => keeps (held.apply event) && keeps (midTurn.apply event)) &&
              keeps (held.apply (.add (Fake.plainItem "opening" .note "early"))))
            (repr midTurn).pretty }]

end ReplTest
