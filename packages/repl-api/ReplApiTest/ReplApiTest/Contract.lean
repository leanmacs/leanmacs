import ReplApiTest.Check
import ReplApiTest.Fake

/-!
# Model tests: `ReplApiTest/Contract.lean`

`contractChecks`: the contract on the fake's pure model. It holds of every
script that keeps the protocol (`echo`, `fails`, `streams`, `markdown`,
`replaces`, `rich`, `resumable` and `completing`), and it bites: each
flawed script fails the property that sees its flaw, saying the rule it
breaks, and so does a driver whose query queues an event
(`queryingDriver`), on the completion property. Every session a property
starts has ended when the property is done, whether it held, failed
(`resumesAnything`) or failed part way through a session (`endless`). The
test driver's root, `ReplApiTest/Model.lean`, runs them.
-/

namespace ReplApiTest

open Fake

/-- Whether `text` holds `part`. -/
def mentions (text part : String) : Bool :=
  (text.splitOn part).length > 1

/-- A check that the contract holds of `script`, named `name`. -/
def holdsOf (name : String) (script : Script) : Check :=
  { name := s!"the contract holds of the fake's {name} script"
    run := do
      let failed := Fake.failures script
      saw failed.isEmpty s!"{failed}" }

/-- A check that the contract's failures `failed` of the flawed backend
`what` fail it on the property `property`, saying `rule`. -/
def bitesWith (what : String) (failed : List String) (property : Contract.Property)
    (rule : String) : Check :=
  { name := s!"the contract fails {what} on its property '{property.name}', saying '{rule}'"
    run :=
      saw (failed.any fun failure => failure.startsWith property.name && mentions failure rule)
        s!"{failed}" }

/-- A check that the contract fails `script`, named `name`, on the property
`property`, saying `rule`. -/
def bitesOn (name : String) (script : Script) (property : Contract.Property) (rule : String) :
    Check :=
  bitesWith s!"the flawed {name} script" (Fake.failures script) property rule

/-- The driver of `script`'s pure model with a query that also queues a
status on the session it asks, as a backend whose completion sends an event
would: a flawed backend no script can be, since the fake's query leaves its
state as it was. -/
def queryingDriver (script : Script) : Contract.Driver (StateT State (Except String)) :=
  { Fake.driver script with
    ask := fun number query => do
      modify fun state =>
          match state.session? number with
          | some session =>
            state.put (session.queued #[.status #[{ name := "asked", value := "yes" }]])
          | none => state
      (Fake.driver script).ask number query }

/-- A script whose turn never ends: its beats are a turn's start and then a
status a step, more than a property reads, so every property that waits for
a turn's end fails part way through its session. -/
def endless : Script where
  onInput _ _ := #[.turnStarted] :: List.replicate (Contract.readBound + 1) #[.status #[]]

/-- A check that every session a property of the contract starts on
`script`'s pure model, run from its scenario, has been stopped and seen to
end by the time the property is done: whether or not the property held,
and whether or not it failed part way through. -/
def endsEverySession (name : String) (script : Script) : Check :=
  { name :=
      s!"every session each property of the contract starts on the fake playing the {name} script has ended when the property is done"
    run := do
      let unended :=
        Contract.properties.filterMap fun property =>
          match (property.holds (driver script) (scenario script)).run {} with
          | .ok (_, state) =>
            if state.sessions.all (·.endTaken) then none
            else some s!"{property.name}: {(repr state.sessions).pretty}"
          | .error message => some s!"{property.name}: {message}"
      saw unended.isEmpty s!"{unended}" }

/-- The checks of the contract on the fake's pure model. -/
def contractChecks : List Check :=
  [holdsOf "echo" echo, holdsOf "fails" fails, holdsOf "streams" streams,
    holdsOf "markdown" markdown, holdsOf "replaces" replaces, holdsOf "rich" rich,
    holdsOf "resumable" resumable, holdsOf "completing" completing,
    bitesOn "appendsUnknown" appendsUnknown Contract.turns Protocol.Rule.appendAdded,
    bitesOn "afterEnd" afterEnd Contract.stop Protocol.Rule.afterEnd,
    bitesOn "outsideTurn" outsideTurn Contract.turns Protocol.Rule.outsideTurn,
    bitesOn "interruptCompletes" interruptCompletes Contract.interrupt
      Contract.Failure.interruptedEnding,
    bitesOn "resumesAnything" resumesAnything Contract.resume Contract.Failure.unknownResumed,
    bitesWith "the fake's completing backend whose query queues a status"
      (Contract.failures (queryingDriver completing) run (scenario completing)) Contract.completion
      Contract.Failure.querySent,
    endsEverySession "echo" echo, endsEverySession "resumable" resumable,
    endsEverySession "flawed resumesAnything" resumesAnything, endsEverySession "endless" endless]

end ReplApiTest
