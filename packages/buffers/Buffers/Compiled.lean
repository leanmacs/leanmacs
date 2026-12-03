import Buffers
import Buffers.Indentation
import Editor.Extension
import Editor.Package

/-!
# The `buffers` package: the buffer commands

What a host registers so that it has the buffer commands
(`Buffers.lean`): the package `buffers` (`Buffers.package`,
`Editor/Package.lean`), whose `setup` registers them and the buffer source.
A host registers it for the owner `buffers` when its loop starts, before
any config (`Editor/Config/Packages.lean`).

- **The commands**: `switch-buffer`, `list-buffers` and
  `close-buffer`, each a command that is given what it was called with
  (`commandWith`).
  - `switch-buffer` shows the buffer its first argument, a string, names,
    exactly or by fuzzy match, in the window it was called with
    (`Buffers.switchCommand`). With no string it asks with a prompt whose
    candidates are the open buffers' names, and whose continuation is
    `switch-buffer` itself. A host must be handed the minibuffer's
    commands too (`packages/minibuffer/Minibuffer/Compiled.lean`) for that prompt to be
    answered.
  - `list-buffers` shows the buffer list, a text view of the open buffers
    (`Buffers.listCommand`).
  - `close-buffer` closes the buffer its first argument names, or the
    buffer of the window it was called with, unless it has unsaved changes
    (`Buffers.closeCommand`).
  - The ex names `b`, `ls` and `bd` are bound to these three, by their
    names in `buffers-api` (`packages/ex/Ex/Compiled.lean`).
  - `set-tab-width` and `set-indent-unit` set the buffer's own tab width
    and indent unit (`Buffers.setTabWidthCommand`,
    `Buffers.setIndentUnitCommand`, `Buffers/Indentation.lean`), asking
    with a prompt when called with nothing, as `switch-buffer` asks.

- **The source**: the buffer completion source, so config can ask for it
  by name.
- **The value** of the interface library `buffers-api`'s choice
  `BuffersApi.Buffers`, named `buffers`: `close`, which version control's
  commit closes its message buffer with.

This module is apart from `Buffers.lean` because it is what a host is
handed, not what config calls: the set's base, through the package's entry
module (`Buffers/EditorPackage.lean`), brings both to config.

Pinned by `BuffersTest.bufferCommandChecks`,
`BuffersTest.indentationChecks` and `BuffersTest.buffersPackageChecks`, on
the models.
-/

namespace Editor.Buffers

/-- The package `buffers`: the buffer commands and the buffer completion
source. -/
def package : Package :=
  { name := "buffers"
    setup := do
      Extension.add ({ name := BuffersApi.implementationName, close } : BuffersApi.Buffers)
      commandWith switchName switchCommand
      commandWith listName listCommand
      commandWith closeName closeCommand
      commandWith setTabWidthName setTabWidthCommand
      commandWith setIndentUnitName setIndentUnitCommand
      defineSource source }

end Editor.Buffers
