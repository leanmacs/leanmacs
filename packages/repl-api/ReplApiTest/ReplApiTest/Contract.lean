import ReplApiTest.Check
import ReplApiTest.Fake

/-!
# Model tests: `ReplApiTest/Contract.lean`

`contractChecks`: the contract on the fake's pure model. It holds of every
script that keeps the protocol (`echo`, `fails`, `streams`, `markdown`,
`replaces`, `rich`, `resumable` and `completing`), and it bites: each
flawed script fails the property that sees its flaw, saying the rule it
breaks. The test driver's root, `ReplApiTest/Model.lean`, runs them.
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

/-- A check that the contract fails `script`, named `name`, on the property
`property`, saying `rule`. -/
def bitesOn (name : String) (script : Script) (property : Contract.Property) (rule : String) :
    Check :=
  { name :=
      s!"the contract fails the flawed {name} script on its property '{property.name}', saying '{rule}'"
    run := do
      let failed := Fake.failures script
      saw (failed.any fun failure => failure.startsWith property.name && mentions failure rule)
          s!"{failed}" }

/-- The checks of the contract on the fake's pure model. -/
def contractChecks : List Check :=
  [holdsOf "echo" echo, holdsOf "fails" fails, holdsOf "streams" streams,
    holdsOf "markdown" markdown, holdsOf "replaces" replaces, holdsOf "rich" rich,
    holdsOf "resumable" resumable, holdsOf "completing" completing,
    bitesOn "appendsUnknown" appendsUnknown Contract.turns Protocol.Rule.appendAdded,
    bitesOn "afterEnd" afterEnd Contract.stop Protocol.Rule.afterEnd,
    bitesOn "outsideTurn" outsideTurn Contract.turns Protocol.Rule.outsideTurn]

end ReplApiTest
