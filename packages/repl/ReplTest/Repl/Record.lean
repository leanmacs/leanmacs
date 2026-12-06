import Repl.Record
import ReplApiTest.Fake
import ReplTest.Check

/-!
# Model tests: `Repl/Record.lean`

`recordChecks`: a REPL's record reads back as itself through its arguments
and through its store's tree: one holding opening items, a turn of rich
content in flight, a turn ended and a note, its status's fields and a
landing of each stage, in each phase and turn state; and a tree that is
not a record's is refused. A refused input of the record's session closes
its turn not taken and one of an earlier session is only noted; an
accepted input's reply puts only a turn waiting for its start in flight,
so one arriving after its turn's events leaves the turn as they put it; a
refused interrupt or stop is only noted, and an accepted one changes
nothing (`Record.ordered`). A session's end closes every turn not yet ended
(`Record.ended`). A batch's events move the turn, the phase and the
transcript (`Record.apply`, `Record.applyBatch`), and a status replaces
the field of its name in place and appends a new one (`mergeFields`); a
start opens a starting record (`Record.started`); a restart starts afresh
(`Record.restarted`); a send and a clear are refused, or accepted, as the
record's phase and turn say (`Record.send`, `Record.clear`); a send's
landing replaces its view's (`Record.land`); and whether a turn has ended
(`Record.turnEnded`). The test driver's root, `ReplTest/Model.lean`, runs
them.
-/

namespace ReplTest

open ReplApi
open ReplApiTest
open Repl

/-- A record whose session 1 is open and idle, its transcript empty. -/
private def opened : Record :=
  { number := 1, buffer := 0, backend := "fake-lean", context := .editor, session := some 1
    phase := .open }

/-- Why `result` was refused, if it was. -/
private def refusal? : Except Refused Record → Option Refused
  | .error why => some why
  | .ok _ => none

/-- The record `result` accepted, if it did. -/
private def accepted? : Except Refused Record → Option Record
  | .ok record => some record
  | .error _ => none

/-- A record with something in every field. -/
private def full : Record :=
  { number := 3, buffer := 7, backend := "fake-agent", context := .workspace "/work/example"
    session := some 2, phase := .open, turn := .inFlight, restarting := true
    transcript :=
      {
        blocks :=
          #[.opening #[Fake.plainItem "in-0" .input "1 + 1", Fake.plainItem "out-0" .output "2"],
            .turn
              { input := "x", started := true
                items := #[Fake.plainItem "diag-1" (.diagnostic 1 0) "unknown identifier"]
                ending := some (.failed "the evaluation failed") },
            .note "session restarted",
            .turn
              { input := "run", started := true
                items :=
                  #[{ id := "call-2", kind := .note,
                      content := .rich (Fake.richCall 2 "pending") }] }] }
    status := #[{ name := "title", value := "Fake session" }]
    landings :=
      #[{ view := 0, turn := 2, placed := 40 },
        { view := 1, turn := 1, placed := 12, stage := .landed }] }

/-- The checks of a REPL's record. -/
def recordChecks : List Check :=
  [{  name :=
        "a record holding a rich item, a landing of each stage and every field reads back as itself through its arguments and its tree"
      run := do
        saw
            (Record.ofArguments? full.toArguments == some full &&
              Record.decode full.encode == some full &&
              store.decode (store.encode #[full]) == some #[full] &&
              store.name == "repl-sessions")
            (repr full.toArguments).pretty },
    { name := "each phase and turn state reads back, and a fresh record does"
      run := do
        let fresh : Record :=
          { number := 1, buffer := 0, backend := "fake-lean", context := .editor }
        let each :=
          [Phase.starting, .open, .ended "stopped"].all fun phase =>
            [TurnState.idle, .pending, .inFlight].all fun turn =>
              let record :=
                { fresh with
                  phase, turn }
              Record.ofArguments? record.toArguments == some record
        saw (each && Record.decode fresh.encode == some fresh) "phases" },
    { name :=
        "a refused input of the record's session closes its turn not taken, notes the refusal and idles the turn; an accepted one puts it in flight"
      run := do
        let pending : Record :=
          { number := 1, buffer := 0, backend := "fake-lean", context := .editor
            session := some 1, phase := .open, turn := .pending
            transcript := ({} : Transcript).send "x" }
        let refused := pending.ordered 1 "repl-send" (.input "x") (.error .ended)
        let taken := pending.ordered 1 "repl-send" (.input "x") (.ok ())
        saw
            (refused.turn == .idle &&
              refused.transcript.blocks ==
                #[.turn { input := "x", ending := some (.failed Transcript.notTakenWords) },
                  .note "repl-send: the session has ended"] &&
              taken.turn == .inFlight &&
              taken.transcript == pending.transcript)
            (repr refused).pretty },
    { name :=
        "a refused input of an earlier session is only noted: the current session's turn waiting for its start is left as it is"
      run := do
        let restarted : Record :=
          { number := 1, buffer := 0, backend := "fake-lean", context := .editor
            session := some 2, phase := .open, turn := .pending
            transcript :=
              ((({} : Transcript).send "x").close Transcript.sessionEndedWords).send "y" }
        let late := restarted.ordered 1 "repl-send" (.input "x") (.error .ended)
        saw
            (late.turn == .pending &&
              late.transcript.blocks ==
                restarted.transcript.blocks.push (.note "repl-send: the session has ended"))
            (repr late).pretty },
    { name :=
        "an accepted input's reply that arrives after its turn has started leaves the turn as its events put it: an ended turn stays idle and takes the next send, and a turn in flight stays in flight"
      run := do
        let sent : Record :=
          { opened with
            turn := .pending, transcript := ({} : Transcript).send "x" }
        let started := sent.apply .turnStarted
        let finished := started.apply (.turnEnded .completed)
        let lateAfterEnd := finished.ordered 1 "repl-send" (.input "x") (.ok ())
        let lateInFlight := started.ordered 1 "repl-send" (.input "x") (.ok ())
        saw
            (started.turn == .inFlight && finished.turn == .idle && lateAfterEnd.turn == .idle &&
              lateAfterEnd == finished &&
              accepted? (lateAfterEnd.send "y") ==
                some
                  { finished with
                    turn := .pending, transcript := finished.transcript.send "y" } &&
              lateInFlight.turn == .inFlight &&
              lateInFlight == started)
            (repr lateAfterEnd).pretty },
    { name :=
        "a refused interrupt or stop is noted as its sender and the refusal, leaving the turn and the phase as they were"
      run := do
        let inFlight : Record :=
          { opened with
            turn := .inFlight, transcript := (({} : Transcript).send "x").apply .turnStarted }
        let interrupt :=
          inFlight.ordered 1 "repl-interrupt" .interrupt (.error (.refused "not now"))
        let stop := inFlight.ordered 1 "repl-restart" .stop (.error (.noSession 1))
        saw
            (interrupt.transcript.blocks ==
                inFlight.transcript.blocks.push (.note "repl-interrupt: refused: not now") &&
              interrupt == { inFlight with transcript := interrupt.transcript } &&
              stop.transcript.blocks ==
                inFlight.transcript.blocks.push (.note "repl-restart: no session 1") &&
              stop == { inFlight with transcript := stop.transcript })
            (repr (interrupt, stop)).pretty },
    { name := "an accepted interrupt or stop leaves the record as it was"
      run := do
        let inFlight : Record :=
          { opened with
            turn := .inFlight, transcript := (({} : Transcript).send "x").apply .turnStarted }
        saw
            (inFlight.ordered 1 "repl-interrupt" .interrupt (.ok ()) == inFlight &&
              inFlight.ordered 1 "repl-restart" .stop (.ok ()) == inFlight)
            (repr (inFlight.ordered 1 "repl-interrupt" .interrupt (.ok ()))).pretty },
    { name :=
        "a session's end closes the turn waiting for its start and the one in flight, notes the end once, and forgets the session, its turn and its landings"
      run := do
        let midTurn : Record :=
          { number := 1, buffer := 0, backend := "fake-lean", context := .editor
            session := some 1, phase := .open, turn := .inFlight
            transcript :=
              (({} : Transcript).send "x").applyBatch
                { events := #[.turnStarted, .add (Fake.plainItem "out-1" .output "partial")] }
            landings := #[{ view := 0, turn := 0, placed := 4 }] }
        let ended := midTurn.ended "no session 1"
        let again := ended.ended "the session has ended"
        saw
            (ended.turn == .idle && ended.session == none && ended.landings.isEmpty &&
              ended.phase == .ended "no session 1" &&
              ended.transcript.blocks ==
                #[.turn
                    { input := "x", started := true
                      items := #[Fake.plainItem "out-1" .output "partial"]
                      ending := some (.failed Transcript.sessionEndedWords) },
                  .note "session ended: no session 1"] &&
              again == ended)
            (repr ended).pretty },
    { name :=
        "a batch's events move the record: a turn's start puts it in flight, its end idles it, the session's end ends the phase in its words, and every event reaches the transcript"
      run := do
        let sent : Record :=
          { opened with
            turn := .pending, transcript := ({} : Transcript).send "x" }
        let output := Fake.plainItem "out-1" .output "2"
        let started := sent.apply .turnStarted
        let added := started.apply (.add output)
        let finished := added.apply (.turnEnded .completed)
        let gone := started.apply (.ended (.exited 3))
        let batch : Batch := { events := #[.turnStarted, .add output, .turnEnded .completed] }
        saw
            (started.turn == .inFlight && added.turn == .inFlight &&
              added.transcript == (sent.transcript.apply .turnStarted).apply (.add output) &&
              finished.turn == .idle &&
              finished.phase == .open &&
              finished.transcript == sent.transcript.applyBatch batch &&
              sent.applyBatch batch == finished &&
              gone.phase == .ended "exited 3" &&
              gone.turn == .idle &&
              gone.transcript == started.transcript.apply (.ended (.exited 3)))
            (repr finished).pretty },
    { name :=
        "a status event replaces the field of its name in place and appends a field of a new name, each once, keeping the others, the transcript and the turn"
      run := do
        let held : Record :=
          { opened with
            turn := .inFlight
            status :=
              #[{ name := "title", value := "First" }, { name := "mode", value := "ask" },
                { name := "usage", value := "1" }] }
        let changed :=
          held.apply
            (.status #[{ name := "mode", value := "plan" }, { name := "cost", value := "0.01" }])
        let again := changed.apply (.status #[{ name := "cost", value := "0.02" }])
        saw
            (changed.status ==
                #[{ name := "title", value := "First" }, { name := "mode", value := "plan" },
                  { name := "usage", value := "1" }, { name := "cost", value := "0.01" }] &&
              again.status ==
                #[{ name := "title", value := "First" }, { name := "mode", value := "plan" },
                  { name := "usage", value := "1" }, { name := "cost", value := "0.02" }] &&
              changed.transcript == held.transcript &&
              changed.turn == .inFlight &&
              changed.phase == held.phase)
            (repr again.status).pretty },
    { name :=
        "a started session opens a starting record with its number; an open or ended record ignores a late start"
      run := do
        let starting : Record :=
          { opened with
            session := none, phase := .starting }
        let ended : Record :=
          { opened with
            session := none, phase := .ended "stopped" }
        saw
            (starting.started 4 ==
                { starting with
                  session := some 4, phase := .open } &&
              opened.started 4 == opened &&
              ended.started 4 == ended)
            (repr (starting.started 4)).pretty },
    { name :=
        "a restart starts afresh in the same record: starting, idle, no session, no landing, no restart waiting, and the restart noted"
      run := do
        let held : Record :=
          { opened with
            turn := .inFlight, restarting := true, transcript := ({} : Transcript).send "x"
            landings := #[{ view := 0, turn := 0, placed := 4 }]
            status := #[{ name := "title", value := "Kept" }] }
        let fresh := held.restarted
        saw
            (fresh ==
              { held with
                phase := .starting, turn := .idle, session := none, restarting := false
                landings := #[], transcript := held.transcript.note "session restarted" })
            (repr fresh).pretty },
    { name :=
        "a send is refused before the session starts, after it ends and while a turn waits or is in flight, in that order; accepted, the input is a turn waiting for its start"
      run := do
        let starting : Record :=
          { opened with
            phase := .starting, turn := .inFlight }
        let ended : Record :=
          { opened with
            phase := .ended "stopped", turn := .pending }
        let pending : Record := { opened with turn := .pending }
        let inFlight : Record := { opened with turn := .inFlight }
        let accepted := opened.send "1 + 1"
        saw
            (refusal? (starting.send "x") == some .notStarted &&
              refusal? (ended.send "x") == some .ended &&
              refusal? (pending.send "x") == some .inFlight &&
              refusal? (inFlight.send "x") == some .inFlight &&
              accepted? accepted ==
                some
                  { opened with
                    turn := .pending, transcript := opened.transcript.send "1 + 1" } &&
              Refused.notStarted.words == "the session is not started yet" &&
              Refused.ended.words == "the session has ended" &&
              Refused.inFlight.words == "a turn is in flight")
            (repr (accepted? accepted)).pretty },
    { name :=
        "a clear empties the transcript and drops the landings, keeping the session and the status; it is refused while a turn waits or is in flight"
      run := do
        let held : Record :=
          { opened with
            transcript := ({} : Transcript).note "gone"
            landings := #[{ view := 0, turn := 0, placed := 4 }]
            status := #[{ name := "title", value := "Kept" }] }
        let pending : Record := { held with turn := .pending }
        let inFlight : Record := { held with turn := .inFlight }
        saw
            (accepted? held.clear ==
                some
                  { held with
                    transcript := {}, landings := #[] } &&
              refusal? pending.clear == some .inFlight &&
              refusal? inFlight.clear == some .inFlight)
            (repr (accepted? held.clear)).pretty },
    { name := "a landing of a view replaces that view's landing and keeps the other views'"
      run := do
        let held : Record :=
          { opened with
            landings :=
              #[{ view := 0, turn := 0, placed := 4 }, { view := 1, turn := 0, placed := 9 }] }
        let landed := held.land { view := 0, turn := 1, placed := 20 }
        saw
            (landed.landings ==
              #[{ view := 1, turn := 0, placed := 9 }, { view := 0, turn := 1, placed := 20 }])
            (repr landed.landings).pretty },
    { name :=
        "a turn has ended once its ending is written or its session has ended, and a turn the transcript does not hold has not"
      run := do
        let running : Record :=
          { opened with
            transcript :=
              ((({} : Transcript).send "x").applyBatch
                    { events := #[.turnStarted, .turnEnded .completed] }).send
                "y" }
        let ended : Record := { running with phase := .ended "stopped" }
        saw
            (running.turnEnded 0 && !running.turnEnded 1 && !running.turnEnded 2 &&
              ended.turnEnded 1)
            "ended" },
    { name := "a tree that is no record's is refused"
      run := do
        saw
            (Record.decode (.nat 1) == none && Record.decode (.list [.record []]) == none &&
              Record.ofArguments? (full.toArguments ++ [.nat 0]) == none &&
              Record.ofArguments? (full.toArguments.dropLast) == none)
            "refused" }]

end ReplTest
