import Editor.Package
import Editor.Setup
import TransientApi
import TransientMenu.Commands

/-!
# The `transient-menu` package

What a host registers so that a transient opens (`TransientMenu.package`,
`Editor/Package.lean`): the six commands of `TransientMenu/Commands.lean`,
in the order `transient-open` (`TransientApi.openName`) and
`transient-recompute` (`TransientApi.recomputeName`), the names the
interface package `transient-api` declares, `transient-infix`,
`transient-option`, `transient-suffix` and `transient-quit`. It registers
nothing at the points `TransientApi.Transient` and `TransientApi.Provider`,
which it reads: a transient, and its provider, are defined by the package
that runs `TransientApi.define`.

This module is apart from `TransientMenu/Commands.lean` because it is what
a host is handed, not what config calls.

Pinned by `TransientMenuTest.compiledChecks`, which also runs the interface's
contract over it.
-/

namespace TransientMenu

open Editor

/-- The package `transient-menu`: the six commands. -/
def package : Package :=
  { name := "transient-menu"
    setup := do
      commandWith TransientApi.openName openCommand
      commandWith TransientApi.recomputeName recomputeCommand
      commandWith infixName infixCommand
      commandWith optionName optionCommand
      commandWith suffixName suffixCommand
      commandWith quitName quitCommand }

end TransientMenu
