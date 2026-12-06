import ReplApiTest.Check
import ReplApiTest.Protocol

/-!
# Model tests: `ReplApiTest/Protocol.lean`

`protocolChecks`: the protocol's model on hand-written traces: those that
keep its rules replay (an input's turn; items and statuses before the first
input, an input item among them; a rich item replaced by its id; an
interrupt ending its turn), and each that breaks one is refused, naming
that rule. The test driver's root, `ReplApiTest/Model.lean`, runs them.
-/

namespace ReplApiTest

open ReplApi
open Protocol

/-- A plain output item `id` of `text`. -/
def outputItem (id text : String) : Item :=
  { id, kind := .output, content := .plain text }

/-- A note item `id` of rich content: a fold over its text. -/
def richItem (id : String) (folded : Bool) : Item :=
  { id, kind := .note
    content :=
      .rich
        { text := "call\n",
          folds := #[{ start := 0, stop := 5, key := id, text := "call…", folded }] } }

/-- A trace that keeps the rules: replayed with no violation. -/
def keeps (trace : List Action) : IO Bool :=
  match replay trace with
  | .ok _ => return true
  | .error violation => saw false violation.text

/-- A trace refused for `rule`: replayed, its violation names that rule. -/
def refusedFor (rule : String) (trace : List Action) : IO Bool :=
  match replay trace with
  | .ok state => saw false s!"it replayed, to {(repr state).pretty}"
  | .error violation => saw (violation.rule == rule) violation.text

/-- An input's turn that adds `out-1` and appends to it. -/
def oneTurn : List Action :=
  [.started, .input, .event .turnStarted, .event (.add (outputItem "out-1" "2")),
    .event (.append "out-1" "\n"), .event (.turnEnded .completed)]

/-- The checks of the protocol's model. -/
def protocolChecks : List Check :=
  [{  name := "an input answered by a turn that adds an item and appends to it replays"
      run := keeps oneTurn },
    { name :=
        "items and statuses before the first input, a replayed input item among them, replay, and so do items sent before the first turn started though seen after the input"
      run :=
        keeps
          [.started, .event (.add { id := "in-0", kind := .input, content := .plain "1 + 1" }),
            .event (.add (outputItem "out-0" "2")),
            .event (.status #[{ name := "title", value := "T" }]), .input,
            .event (.add (outputItem "late-0" "x")), .event .turnStarted,
            .event (.turnEnded .completed)] },
    { name := "a rich item replaced by its id in its turn, and asked about, replays"
      run :=
        keeps
          [.started, .ask, .input, .event .turnStarted, .event (.add (richItem "call-1" true)),
            .ask, .event (.replace (richItem "call-1" false)), .event (.turnEnded .completed),
            .ask] },
    { name := "an interrupt ending its turn interrupted, then a stop ending the session, replays"
      run :=
        keeps
          [.started, .input, .event .turnStarted, .event (.add (outputItem "out-1" "1")),
            .interrupt, .event (.turnEnded .interrupted), .stop, .event (.ended .stopped)] },
    { name := "an item added outside a turn after the first turn is refused"
      run := refusedFor Rule.outsideTurn (oneTurn ++ [.event (.add (outputItem "late" "x"))]) },
    { name := "an append to an id never added is refused"
      run :=
        refusedFor Rule.appendAdded
          [.started, .input, .event .turnStarted, .event (.append "nobody" "x")] },
    { name := "an event after the session's end is refused"
      run :=
        refusedFor Rule.afterEnd
          (oneTurn ++ [.stop, .event (.ended .stopped), .event (.status #[])]) },
    { name := "an item added under an id already added is refused"
      run :=
        refusedFor Rule.addOnce
          [.started, .input, .event .turnStarted, .event (.add (outputItem "out-1" "1")),
            .event (.add (outputItem "out-1" "2"))] },
    { name := "an append to a rich item is refused"
      run :=
        refusedFor Rule.appendAdded
          [.started, .input, .event .turnStarted, .event (.add (richItem "call-1" true)),
            .event (.append "call-1" "x")] },
    { name := "a replace of an id never added is refused"
      run :=
        refusedFor Rule.replaceAdded
          [.started, .input, .event .turnStarted, .event (.replace (outputItem "nobody" "x"))] },
    { name := "a turn started with no input is refused"
      run := refusedFor Rule.turnStarted [.started, .event .turnStarted] },
    { name := "a turn ended outside a turn is refused"
      run := refusedFor Rule.turnEnded (oneTurn ++ [.event (.turnEnded .completed)]) },
    { name := "a session ended inside a turn is refused"
      run :=
        refusedFor Rule.endedOutsideTurn
          [.started, .input, .event .turnStarted, .event (.ended .stopped)] },
    { name := "a second input while a turn is in flight is refused"
      run := refusedFor Rule.input [.started, .input, .event .turnStarted, .input] },
    { name := "anything before the session's start is refused"
      run := refusedFor Rule.startedFirst [.input] },
    { name := "a trace that ends with an interrupt whose turn never ended is refused"
      run :=
        refusedFor Rule.interruptEnds
          [.started, .input, .event .turnStarted, .interrupt, .event (.add (outputItem "o" "x"))] },
    { name := "a trace that ends with a stop never followed by the session's end is refused"
      run := refusedFor Rule.stopEnds (oneTurn ++ [.stop]) }]

end ReplApiTest
