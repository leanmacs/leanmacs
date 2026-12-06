import Repl.Record
import ReplApiTest.Fake
import ReplTest.Check

/-!
# Model tests: `Repl/Record.lean`

`recordChecks`: a REPL's record reads back as itself through its arguments
and through its store's tree: one holding opening items, a turn of rich
content in flight, a turn ended and a note, its status's fields and a
landing of each stage, in each phase and turn state; and a tree that is
not a record's is refused. The test driver's root, `ReplTest/Model.lean`,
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
    { name := "a tree that is no record's is refused"
      run := do
        saw
            (Record.decode (.nat 1) == none && Record.decode (.list [.record []]) == none &&
              Record.ofArguments? (full.toArguments ++ [.nat 0]) == none &&
              Record.ofArguments? (full.toArguments.dropLast) == none)
            "refused" }]

end ReplTest
