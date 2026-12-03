import Editor.Extension

/-!
# The interface package `evil-api`

The interface package of evil (`docs/design/extension-points.md`, "Three
layers"): the contract between the default package `evil`, which
implements it, and whatever reaches evil's commands by their names. A name
another package reaches is part of the contract a replacement must keep,
so it is declared here, in the interface package, and a reacher names the
constant, never the text ("Reaches by name"):

- completion at point (`packages/at-point/AtPoint.lean`) runs
  `insert-newline` and `insert-tab` when its `RET` and `TAB` find no
  session open, and names `insertNewlineName` and `insertTabName`.
  `insert-tab` says what it typed (`retype`), which at-point does not, so
  the last change's recording gets exactly what it inserted: the buffer's
  indent unit, a tab or spaces padded to a stop;
- the Edit menu's Undo and Redo, and `s-z` and `s-Z`
  (`packages/menu/Menu/Compiled.lean`), run `undo` and `redo`: the default
  package `menu` requires this package and names `undoName` and
  `redoName`. The core's own at-point stand-in
  (`lean/Editor/Test/AtPoint.lean`) names the first two as text, since the
  core cannot import a package.

It also declares the name the Vim scheme goes by (`schemeName`,
`InputScheme.name`), which is a reach of the scheme, not of a command: a
mode tunes its bare keys for the Vim scheme by that name (`Mode.tuned`,
`docs/design/keymaps-and-modes.md`, "Hand-tuned keys"), and a package
that tunes keys for Vim names the constant: the version-control package
does, for `vc-status`'s keys
(`packages/version-control/VersionControl/Status.lean`). It is no command's name, so it
is not among `names`, which the contract check holds an implementation to.

It declares one package's setting (`docs/design/extension-points.md`, "A
package's setting"), the text width the Vim scheme's format operators `gq`
and `gw` fill to: the extension point `TextWidth`, and the setting
`EvilApi.textWidth`, which config calls as `EvilApi.textWidth 20` and which
registers its value at that point. Config gives it at most once: a `setup`
that calls it twice is refused (`Config.Registrations.settingTwice`), so no
value silently wins over another. With no value registered the width is
`defaultTextWidth`, 79, and a value of 0 reads as that default, as Vim reads
`textwidth=0` (`packages/evil/Evil/Fill.lean`, `Evil.Fill.width`).

It still registers no behaviour. A package that supplies another input
scheme implements it to answer those reaches in evil's place.

Its test library publishes a fake (`EvilApiTest.fake`) and the contract
check every implementation runs (`EvilApiTest.contractChecks`).
-/

namespace EvilApi

/-- The name the command that breaks the line at the selections, where
typing is text, is registered under. -/
def insertNewlineName : String :=
  "insert-newline"

/-- The name the command that types the buffer's indent unit at the
selections, where typing is text, is registered under: a tab, or spaces to
the next stop. It says what it typed at the primary range (`retype`). -/
def insertTabName : String :=
  "insert-tab"

/-- The name the command that undoes a step of the buffer's history is
registered under. -/
def undoName : String :=
  "undo"

/-- The name the command that redoes a step of the buffer's history is
registered under. -/
def redoName : String :=
  "redo"

/-- The name the Vim scheme goes by (`InputScheme.name`), which a mode's
hand-tuned keys for it name (`Mode.Tuning.scheme`), and the name of the
scheme package evil supplies. -/
def schemeName : String :=
  "vim"

/-- The extension point of the text width the format operators fill to:
its value is a number of columns. -/
structure TextWidth where
  /-- The columns a filled line may take at most. -/
  columns : Nat
  deriving TypeName

/-- The text width with no value registered, or with 0: Vim's width when
`textwidth` is 0 on an 80-column screen. -/
def defaultTextWidth : Nat :=
  79

/-- The package's setting, called in config: the format operators fill to
`columns`, 0 meaning `defaultTextWidth`. It registers a value at
`TextWidth`, named after this function so that a `setup` that calls it
twice is refused (`Extension.setting`, `Config.Registrations.settingTwice`). -/
def textWidth (columns : Nat) : Editor.SetupM Unit :=
  Editor.Extension.setting "EvilApi.textWidth" ({ columns } : TextWidth)

/-- Every command name this interface declares: the names an implementation must
register, which the contract check holds it to. -/
def names : Array String :=
  #[insertNewlineName, insertTabName, undoName, redoName]

end EvilApi
