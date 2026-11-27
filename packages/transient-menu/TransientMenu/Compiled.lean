import Editor.Package
import Editor.Setup
import TransientApi
import TransientMenu.Commands

/-!
# The `transient-menu` package

What a host registers so that a transient opens (`TransientMenu.package`,
`Editor/Package.lean`): the five commands of `TransientMenu/Commands.lean`,
in the order `transient-open` (`TransientApi.openName`, the name the
interface package `transient-api` declares), `transient-infix`,
`transient-option`, `transient-suffix` and `transient-quit`. It registers
nothing at the point `TransientApi.Transient`, which it reads: a transient is
defined by the package that runs `TransientApi.define`.

This module is apart from `TransientMenu/Commands.lean` because it is what
a host is handed, not what config calls.

Pinned by `TransientMenuTest.compiledChecks`, which also runs the interface's
contract over it.
-/

namespace TransientMenu

open Editor

/-- The package `transient-menu`: the five commands. -/
def package : Package :=
  { name := "transient-menu"
    setup := do
      commandWith TransientApi.openName openCommand
      commandWith infixName infixCommand
      commandWith optionName optionCommand
      commandWith suffixName suffixCommand
      commandWith quitName quitCommand }

end TransientMenu
