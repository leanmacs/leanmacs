import Editor.BeforeScene
import Editor.Package
import TransientApiTest.Contract
import TransientMenu.Compiled
import TransientMenuTest.Check

/-!
# Model tests: `TransientMenu/Compiled.lean`

The model tests of the `Package` value: `compiledChecks`. The test driver's
root, `TransientMenuTest/Model.lean`, runs them.
-/

namespace TransientMenuTest

open Editor

/-- The checks of the package `transient-menu`: what it registers, then each
check of `transient-api`'s contract over it, one check each. -/
def compiledChecks : List Check :=
  [{    name :=
          "the package transient-menu registers its six commands, transient-open first, its one value before the scene, transient-menu-stale, and nothing at the points it reads"
        run :=
          pure <|
            let registered := Package.registered TransientMenu.package
            TransientMenu.package.name == "transient-menu" &&
              registered.commands.map (·.name) ==
                #["transient-open", "transient-recompute", "transient-infix", "transient-option",
                  "transient-suffix", "transient-quit"] &&
              (BeforeScene.registered fun point =>
                      (registered.extensions.filter (·.1 == point)).map (·.2)).map
                  (·.name) ==
                #["transient-menu-stale"] &&
              registered.extensions.size == 1 }] ++
    (TransientApiTest.contractChecks TransientMenu.package).map fun (name, held) =>
      { name := s!"the contract of transient-api: {name}", run := pure held }

end TransientMenuTest
