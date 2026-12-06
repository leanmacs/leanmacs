import ReplApi.Event

/-!
# The protocol's rules, as a pure model

What a client of a REPL backend sees of one session, as a state machine
(docs/design/repl.md, "The protocol's rules"): the client's actions (the
start, an input, an interrupt, a stop, a query) and the session's events, in
the order they were observed. Its rules are the contract's invariants:

- the session's start comes first, once;
- an input is sent only to an open session, never ended, with no turn
  pending or in flight: the client sends one input a turn;
- a turn starts only after an input whose turn has not started, and ends
  only while one is in flight;
- an item is added under an id not added before; an append is only to an
  added item of plain text or Markdown, and a replace only of an added
  item;
- an item event is in a turn, or before the first turn: a resumed session
  replays its history that way. The first turn's start marks where the
  backend took the first input, since what it sent before that may be
  seen after the client sent it, the two crossing on the long poll;
- a status may come at any time before the end;
- the session ends only outside a turn, once, and nothing follows its end;
- a query changes nothing;
- at the trace's end, an interrupt was followed by its turn's end, and a
  stop by the session's end.

`State.step` is the one transition function and `replay` its checker over a
trace, which the contract runs on what it observed of a backend
(`ReplApiTest/Contract.lean`). A refusal names the rule broken (`Rule`).
-/

namespace ReplApiTest.Protocol

open ReplApi

-- The rules, each as the sentence a violation names.
namespace Rule

/-- The session's start comes first, once. -/
def startedFirst : String :=
  "the session's start comes first, once"

/-- One input a turn. -/
def input : String :=
  "an input is sent only to an open session with no turn pending or in flight"

/-- A turn starts after its input. -/
def turnStarted : String :=
  "a turn starts only after an input whose turn has not started"

/-- A turn ends while in flight. -/
def turnEnded : String :=
  "a turn ends only while one is in flight"

/-- An id is added once. -/
def addOnce : String :=
  "an item is added only under an id not added before"

/-- An append is to an added appendable item. -/
def appendAdded : String :=
  "an append is only to an added item of plain text or Markdown"

/-- A replace is of an added item. -/
def replaceAdded : String :=
  "a replace is only of an added item"

/-- Items outside a turn only before the first turn. -/
def outsideTurn : String :=
  "an item event is outside a turn only before the first turn"

/-- The session ends outside a turn, once. -/
def endedOutsideTurn : String :=
  "the session ends only outside a turn, once"

/-- Nothing follows the end. -/
def afterEnd : String :=
  "nothing follows the session's end"

/-- An interrupt ends its turn. -/
def interruptEnds : String :=
  "an interrupt is followed by its turn's end"

/-- A stop ends the session. -/
def stopEnds : String :=
  "a stop is followed by the session's end"

end Rule

/-- One thing observed of a session: the client's, or an event of the
backend's. -/
inductive Action where
  /-- The session was started. -/
  | started
  /-- The client sent an input, and the backend took it. -/
  | input
  /-- The client sent an interrupt. -/
  | interrupt
  /-- The client sent a stop. -/
  | stop
  /-- The client asked a query. -/
  | ask
  /-- The session sent `event`. -/
  | event (event : Event)
  deriving DecidableEq, Repr, Inhabited

/-- What the client keeps of the session. -/
structure State where
  /-- Whether the session was started. -/
  opened : Bool := false
  /-- Whether it has ended. -/
  ended : Bool := false
  /-- The inputs sent. -/
  inputs : Nat := 0
  /-- The turns started. -/
  turns : Nat := 0
  /-- Whether an input was sent whose turn has not started. -/
  pending : Bool := false
  /-- Whether a turn is in flight. -/
  inTurn : Bool := false
  /-- Whether an interrupt was sent whose turn has not ended. -/
  interrupting : Bool := false
  /-- Whether a stop was sent. -/
  stopping : Bool := false
  /-- Every item added, by id, with whether it is appendable now. -/
  items : Array (String × Bool) := #[]
  deriving DecidableEq, Repr, Inhabited

namespace State

/-- The state of a session not yet started. -/
def init : State :=
  {}

/-- Whether an item event is allowed now: in a turn, or before the first. -/
def itemsAllowed (state : State) : Bool :=
  state.inTurn || state.turns == 0

/-- The state after the item event `event`, or the rule it breaks. -/
def item (state : State) : Event → Except String State
  | .add item =>
    if state.items.any (·.1 == item.id) then .error Rule.addOnce
    else .ok { state with items := state.items.push (item.id, item.content.appendable) }
  | .append id _ => if state.items.contains (id, true) then .ok state else .error Rule.appendAdded
  | .replace item =>
    match state.items.findIdx? (·.1 == item.id) with
    | some index =>
      .ok { state with items := state.items.set! index (item.id, item.content.appendable) }
    | none => .error Rule.replaceAdded
  | _ => .ok state

/-- The state after `action`, or the rule it breaks. -/
def step (state : State) (action : Action) : Except String State :=
  if !state.opened then
    match action with
    | .started => .ok { state with opened := true }
    | _ => .error Rule.startedFirst
  else
    match action with
    | .started => .error Rule.startedFirst
    | .input =>
      if state.ended || state.pending || state.inTurn then .error Rule.input
      else
        .ok
          { state with
            inputs := state.inputs + 1, pending := true }
    | .interrupt =>
      .ok { state with interrupting := state.interrupting || state.pending || state.inTurn }
    | .stop => .ok { state with stopping := !state.ended }
    | .ask => .ok state
    | .event event =>
      if state.ended then .error Rule.afterEnd
      else
        match event with
        | .turnStarted =>
          if state.pending then
            .ok
              { state with
                pending := false, inTurn := true, turns := state.turns + 1 }
          else .error Rule.turnStarted
        | .turnEnded _ =>
          if state.inTurn then
            .ok
              { state with
                inTurn := false, interrupting := false }
          else .error Rule.turnEnded
        | .status _ => .ok state
        | .ended _ =>
          if state.inTurn then .error Rule.endedOutsideTurn
          else
            .ok
              { state with
                ended := true, stopping := false, interrupting := false }
        | event => if state.itemsAllowed then state.item event else .error Rule.outsideTurn

/-- The rule the trace's end breaks in `state`, if any: an interrupt whose
turn has not ended, or a stop not followed by the end. -/
def atEnd (state : State) : Option String :=
  if state.interrupting then some Rule.interruptEnds
  else if state.stopping then some Rule.stopEnds else none

end State

/-- The first step a trace breaks, or its end. -/
structure Violation where
  /-- The step's index, from 0; the trace's length for its end. -/
  index : Nat
  /-- The step, or none for the trace's end. -/
  action : Option Action
  /-- The rule it breaks. -/
  rule : String
  deriving Repr

/-- The state `actions` reach from `state`, the first of them at `index`, or
the first step refused. -/
def replayFrom (state : State) (index : Nat) : List Action → Except Violation State
  | [] =>
    match state.atEnd with
    | some rule => .error { index, action := none, rule }
    | none => .ok state
  | action :: rest =>
    match state.step action with
    | .ok after => replayFrom after (index + 1) rest
    | .error rule => .error { index, action := some action, rule }

/-- The state a trace reaches from the initial state, or the first step it
breaks: the checker the contract runs on an observed trace. -/
def replay (actions : List Action) : Except Violation State :=
  replayFrom State.init 0 actions

/-- A violation as a sentence, naming its rule. -/
def Violation.text (violation : Violation) : String :=
  match violation.action with
  | some action =>
    s!"step {violation.index}, {(repr action).pretty}, breaks the rule: {violation.rule}"
  | none => s!"the trace's end breaks the rule: {violation.rule}"

end ReplApiTest.Protocol
