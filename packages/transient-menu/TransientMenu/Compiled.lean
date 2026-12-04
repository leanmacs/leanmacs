import Editor.Package
import Editor.Setup
import TransientApi
import TransientMenu.Commands

/-!
# The `transient-menu` package

What a host registers so that a transient opens (`TransientMenu.package`,
`Editor/Package.lean`): the eight commands of `TransientMenu/Commands.lean`,
in the order `transient-open` (`TransientApi.openName`) and
`transient-recompute` (`TransientApi.recomputeName`), the names the
interface package `transient-api` declares, `transient-infix`,
`transient-option`, `transient-suffix`, `transient-quit`,
`transient-save` and `transient-help`; one value before the scene at `Editor.BeforeScene`,
`transient-menu-stale` (`staleScene`), which recomputes a menu whose
recompute waited on a prompt once the prompt has closed; and one codec,
which keeps the remembered values' store, `transient-menu-remembered`
(`rememberedStore`), across a restart (`Store.keptAcrossRestart`). It registers nothing at the points
`TransientApi.Transient` and `TransientApi.Provider`,
which it reads: a transient, and its provider, are defined by the package
that runs `TransientApi.define`.

This module is apart from `TransientMenu/Commands.lean` because it is what
a host is handed, not what config calls.

Pinned by `TransientMenuTest.compiledChecks`, which also runs the interface's
contract over it.
-/

namespace TransientMenu

open Editor

/-- The package `transient-menu`: the eight commands, the value before the
scene and the remembered values' codec. -/
def package : Package :=
  { name := "transient-menu"
    setup := do
      commandWith TransientApi.openName openCommand
      commandWith TransientApi.recomputeName recomputeCommand
      commandWith infixName infixCommand
      commandWith optionName optionCommand
      commandWith suffixName suffixCommand
      commandWith quitName quitCommand
      commandWith saveName saveCommand
      commandWith helpName helpCommand
      Extension.add staleScene
      rememberedStore.keptAcrossRestart }

end TransientMenu
