import ReplApiTest.Check
import ReplApiTest.Fake

/-!
# Model tests: `ReplApiTest/Fake.lean`

`fakeChecks`: the fake backend's pure state machine. An input queues its
first beat alone and its turn's end only after steps; an interrupt drops
the held beats and queues what the script sends for it; a stop queues the
end, and a `next` after the end has been taken is refused as ended; a
resume of a known id queues the history first, and of an unknown one is
refused; a completion query answers the script's candidates and leaves the
state as it was; an unknown session is refused; and `rich`'s item holds its
fold and its command span with arguments, and a later beat replaces it by
its id. The test driver's root, `ReplApiTest/Model.lean`, runs them.
-/

namespace ReplApiTest

open ReplApi
open Fake

/-- `state` after a session of `script` is started fresh, and the session's
number, 0 when refused. -/
def startedOf (script : Script) (state : State := {}) (resume : Option String := none) :
    Nat × State :=
  match state.start script { context := .editor, resume } with
  | (.ok started, after) => (started.session, after)
  | (.error _, after) => (0, after)

/-- The events a `next` of `number` takes from `state`, and the state after;
none when it would wait or is refused. -/
def takenOf (number : Nat) (state : State) : Option (Array Event) × State :=
  match state.take number with
  | (some (.ok batch), after) => (some batch.events, after)
  | (_, after) => (none, after)

/-- `state` after `order` to `number`, the reply dropped. -/
def orderedOf (script : Script) (number : Nat) (order : Order) (state : State) : State :=
  (state.order script number order).2

/-- Whether two replies are the same. -/
def sameReply {ε α : Type} [BEq ε] [BEq α] : Except ε α → Except ε α → Bool
  | .ok first, .ok second => first == second
  | .error first, .error second => first == second
  | _, _ => false

/-- A reply in words. -/
def replyText {ε α : Type} [Repr ε] [Repr α] : Except ε α → String
  | .ok value => s!"ok {(repr value).pretty}"
  | .error refusal => s!"refused {(repr refusal).pretty}"

/-- The checks of the fake's pure state machine. -/
def fakeChecks : List Check :=
  [{  name :=
        "an input queues its turn's first beat alone, and the turn ends only once the test steps it"
      run := do
        let (number, state) := startedOf echo
        let state := orderedOf echo number (.input "1 + 1") state
        let (first, state) := takenOf number state
        let (waits, state) := takenOf number state
        let (second, _) := takenOf number (state.step number)
        saw
            (first == some #[.turnStarted, .add (plainItem "out-1" .output "1 + 1")] &&
              waits == none &&
              second == some #[.turnEnded .completed])
            s!"{(repr first).pretty}, {(repr waits).pretty}, {(repr second).pretty}" },
    { name := "an interrupt drops the held beats and queues the script's interrupt"
      run := do
        let (number, state) := startedOf streams
        let state := orderedOf streams number (.input "x") state
        let (_, state) := takenOf number state
        let state := orderedOf streams number .interrupt state
        let (interrupted, state) := takenOf number state
        let (stepped, _) := takenOf number (state.step number)
        saw (interrupted == some #[.turnEnded .interrupted] && stepped == none)
            s!"{(repr interrupted).pretty}, then {(repr stepped).pretty}" },
    { name :=
        "a stop queues the end, an order after it is refused as ended, and a next after the end was taken is refused as ended"
      run := do
        let (number, state) := startedOf echo
        let state := orderedOf echo number .stop state
        let (refusedOrder, state) := state.order echo number (.input "late")
        let (ending, state) := takenOf number state
        let (after, _) := state.take number
        saw
            (ending == some #[.ended .stopped] && sameReply refusedOrder (.error .ended) &&
              (after matches some (.error .ended)))
            s!"{(repr ending).pretty}, {replyText refusedOrder}" },
    { name := "a stop while a turn is in flight ends the turn interrupted before the session's end"
      run := do
        let (number, state) := startedOf echo
        let state := orderedOf echo number (.input "1") state
        let (_, state) := takenOf number state
        let (ending, _) := takenOf number (orderedOf echo number .stop state)
        saw (ending == some #[.turnEnded .interrupted, .ended .stopped]) (repr ending).pretty },
    { name :=
        "a resume of a known id queues the history, then the opening, and answers the id it can be resumed by; of an unknown id it is refused, starting nothing"
      run := do
        let (number, state) := startedOf resumable (resume := some resumableId)
        let started :=
          ({} : State).start resumable { context := .editor, resume := some resumableId }
        let (replayed, _) := takenOf number state
        let (unknown, after) :=
          ({} : State).start resumable { context := .editor, resume := some "other" }
        saw
            (replayed ==
                some
                  (resumedHistory ++ #[.status #[{ name := "title", value := "Fake session" }]]) &&
              sameReply started.1 (.ok { session := 1, resumeId := some resumableId }) &&
              sameReply unknown (.error (.cannotResume "other")) &&
              after == {})
            (repr replayed).pretty },
    { name :=
        "a completion query answers the script's candidates with their annotations, and leaves the state as it was"
      run := do
        let (number, state) := startedOf completing
        let state := orderedOf completing number (.input "x") state
        let answer : Except Refusal (Option Completion) :=
          state.ask completing number (.complete "#ev" 3)
        let answersNone : Except Refusal (Option Completion) :=
          state.ask echo number (.complete "#ev" 3)
        let (_, driven) :=
          ((Fake.driver completing).ask number (.complete "#ev" 3)).run state |>.toOption.getD
            ((.error .ended), {})
        saw
            (sameReply answer (.ok (some evCandidates)) && sameReply answersNone (.ok none) &&
              driven == state &&
              evCandidates.candidates.map (·.annotation) ==
                #[some "evaluates a term", some "evaluates a term with sorry"])
            (replyText answer) },
    { name := "an unknown session is refused for an order, a next and a query"
      run := do
        let (_, state) := startedOf echo
        let order := (state.order echo 7 (.input "x")).1
        let (next, _) := state.take 7
        let query := state.ask echo 7 (.complete "" 0)
        saw
            (sameReply order (.error (.noSession 7)) &&
              (next matches some (.error (.noSession 7))) &&
              (query matches .error (.noSession 7)))
            (replyText order) },
    { name :=
        "rich's item declares a fold with its placeholder and a span that runs fake-run with arguments, and a later beat replaces that item by its id"
      run := do
        let (number, state) := startedOf rich
        let state := orderedOf rich number (.input "x") state
        let (first, state) := takenOf number state
        let (second, _) := takenOf number (state.step number)
        let added :=
          (first.getD #[]).findSome? fun
            | .add item => some item
            | _ => none
        let replaced :=
          (second.getD #[]).findSome? fun
            | .replace item => some item
            | _ => none
        let declares :=
          match added.map (·.content) with
          | some (.rich description) =>
            description.folds.any (fun fold => fold.text == "fake-run (folded)" && fold.folded) &&
              description.links.any fun link =>
                link.target ==
                  .command { command := "fake-run", arguments := [.str "call-1", .nat 2] }
          | _ => false
        saw
            (declares && (added.map (·.id)) == some "call-1" &&
              (replaced.map (·.id)) == some "call-1" &&
              replaced != added)
            s!"{(repr added).pretty}, {(repr replaced).pretty}" }]

end ReplApiTest
