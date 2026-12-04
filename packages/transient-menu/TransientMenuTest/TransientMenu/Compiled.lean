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
          "the package transient-menu registers its eight commands, transient-open first, then transient-save and transient-help last, its one value before the scene, transient-menu-stale, nothing at the points it reads, and one codec, its remembered values' store transient-menu-remembered"
        run :=
          pure <|
            let registered := Package.registered TransientMenu.package
            TransientMenu.package.name == "transient-menu" &&
              registered.commands.map (·.name) ==
                #["transient-open", "transient-recompute", "transient-infix", "transient-option",
                  "transient-suffix", "transient-quit", "transient-save", "transient-help"] &&
              (BeforeScene.registered fun point =>
                      (registered.extensions.filter (·.1 == point)).map (·.2)).map
                  (·.name) ==
                #["transient-menu-stale"] &&
              registered.extensions.size == 1 &&
              registered.codecs.map (·.name) == #[TransientMenu.rememberedStore.name] &&
              TransientMenu.rememberedStore.name == "transient-menu-remembered" }] ++
    (TransientApiTest.contractChecks TransientMenu.package).map fun (name, held) =>
      { name := s!"the contract of transient-api: {name}", run := pure held }

end TransientMenuTest
