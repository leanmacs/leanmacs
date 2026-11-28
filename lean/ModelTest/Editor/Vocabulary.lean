import Editor.Api
import Editor.Extension
import Editor.Package
import Editor.Test.Hosted
import Editor.Vocabulary
import ModelTest.Check

/-!
# Model tests: `Editor/Vocabulary.lean`

The model tests of `Editor/Vocabulary.lean`: `vocabularyChecks`, of the
extension point a package's or config's `setup` contributes a motion at
(`Vocabulary.Motion`, "A motion may be contributed"), on the registry
packages make as a host installs them (`hostedRegistry`). The motions'
own behaviour is their reader's: evil's checks hold what evil's move and
operate commands make of a contributed motion
(`EvilTest.evilContributedChecks`). The root module `ModelTest` runs them;
its module doc says what each shows.
-/

namespace ModelTest

open Editor
open Editor.Test

/-- A motion called `name`, taken by an operator by `reach`, that leads
nowhere. -/
def heldMotion (name : String) (reach : Vocabulary.Reach := .exclusive) : Vocabulary.Motion :=
  { name, reach, target := fun _ origin => pure { head := origin.head } }

/-- A package that registers the motions `m`, exclusive, and `n`,
inclusive, at the vocabulary's point. -/
def motionPackage : Package :=
  { name := "motions"
    setup := do
      Extension.add (heldMotion "m")
      Extension.add (heldMotion "n" .inclusive) }

/-- The name and the reach of each motion registered in `registry`, as a
command reads them (`Extension.values`), in order. -/
def heldMotions (registry : Config.Registry) : Option (Array (String × Vocabulary.Reach)) :=
  hostedAsked registry do
    return (← Extension.values Vocabulary.Motion).map fun motion => (motion.name, motion.reach)

/-- The reach of the motion of `name` a command chooses in `registry`
(`Extension.named`): the latest of that name; `some none` when there is
none. -/
def chosenReach (registry : Config.Registry) (name : String) : Option (Option Vocabulary.Reach) :=
  hostedAsked registry do
    return (← Extension.named Vocabulary.Motion (·.name) name).map (·.reach)

/-- The checks of the vocabulary's extension point
(`Editor/Vocabulary.lean`, "A motion may be contributed"). -/
def vocabularyChecks : List Check :=
  [{  name :=
        "a motion a package registers with Extension.add is answered by Extension.values Vocabulary.Motion, in registration order"
      run :=
        pure <|
          heldMotions (hostedRegistry #[motionPackage]) ==
            some #[("m", .exclusive), ("n", .inclusive)] },
    { name :=
        "config's motion of a package's name comes after the package's and is the one chosen by name; a reload that drops it leaves the package's alone"
      run :=
        pure <|
          let configured := hostedRegistry #[motionPackage] (Extension.add (heldMotion "m" .lines))
          let dropped := hostedReloaded configured (pure ())
          heldMotions configured == some #[("m", .exclusive), ("n", .inclusive), ("m", .lines)] &&
            chosenReach configured "m" == some (some .lines) &&
            heldMotions dropped == some #[("m", .exclusive), ("n", .inclusive)] &&
            chosenReach dropped "m" == some (some .exclusive) &&
            chosenReach dropped "x" == some none }]

end ModelTest
