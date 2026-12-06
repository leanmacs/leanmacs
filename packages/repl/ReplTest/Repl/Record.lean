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
its turn not taken and one of an earlier session is only noted
(`Record.ordered`), and a session's end closes every turn not yet ended
(`Record.ended`). The test driver's root, `ReplTest/Model.lean`,
runs them.
-/

namespace ReplTest

open ReplApi
open ReplApiTest
open Repl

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
    { name := "a tree that is no record's is refused"
      run := do
        saw
            (Record.decode (.nat 1) == none && Record.decode (.list [.record []]) == none &&
              Record.ofArguments? (full.toArguments ++ [.nat 0]) == none &&
              Record.ofArguments? (full.toArguments.dropLast) == none)
            "refused" }]

end ReplTest
