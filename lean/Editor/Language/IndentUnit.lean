/-!
# Indentation: one level, and the width of a tab

A buffer's indentation is two settings (`Language.Indentation`):

- the **indent unit** (`Language.IndentUnit`), a number of spaces or a
  tab: what one level of indentation is, written by `=`, `>`/`<` and the
  commands that open a line (`Editor/Indent.lean`, `Indent.whitespace`),
  and what `TAB` inserts in insert state (`Indent.tabInsertion`);
- the **tab width**, the number of columns a tab character reaches to: the
  width layout draws a tab at (`View.tabWidth`, `Editor/Display.lean`) and
  the one evil's fill and shift count a tab as.

Each is resolved on its own (`Language.Indentation.resolve`), the first
that says one of:

1. the buffer's own setting (`Buffer.indentation`, set by the `buffers`
   package's `set-tab-width` and `set-indent-unit`);
2. the entry of the buffer's language (`Language.indentUnit`,
   `Language.tabWidth`, `Editor/Language.lean`);
3. config's default (`defaultIndentUnit`, `defaultTabWidth`,
   `Editor/Setup.lean`);
4. the shipped default, `Language.Indentation.shipped`: two spaces, and a
   tab two columns wide.

A setting left out at one level is a `none` of `Language.Indentation.Override`,
so a language that sets only its unit takes config's tab width.

No level holds a tab width of 0: a buffer's own is refused where it is
stored (`EditorState.setIndentation`, `zeroTabWidth`), a language's entry
and config's default where config is read (`Language.problems`,
`defaultTabWidth`), and the shipped one is 2. So a resolved tab width, the
one a view is drawn at and the display's queries send, is at least 1.

It is a module of its own, importing nothing, so that the questions to the
registry (`Editor/Command/Registry.lean`), which a command asks the loop for
a language's indentation with (`indentationOf`), and the state
(`Editor/State.lean`), which holds a buffer's own setting, name it without
importing the language table, which imports the commands
(`Language → Mode → Command → Command.Registry`).

Read through `Target.indentation`, `Target.indentUnit` and
`Target.tabWidth` (`Editor/Api.lean`).
-/

namespace Editor

/-- One level of a language's indentation. -/
inductive Language.IndentUnit where
  /-- This many spaces. -/
  | spaces (count : Nat)
  /-- One tab. -/
  | tab
  deriving DecidableEq, Repr

/-- A buffer's indentation, resolved: one level of it, and the columns a tab
character reaches to (the module docs). -/
structure Language.Indentation where
  /-- One level of indentation, and what `TAB` inserts. -/
  unit : Language.IndentUnit
  /-- The columns a tab character reaches to: a tab takes the columns up to
  the next multiple of it. -/
  tabWidth : Nat
  deriving DecidableEq, Repr

/-- What one level of precedence says of a buffer's indentation: each
setting, or `none` to leave it to the next level (the module docs). -/
structure Language.Indentation.Override where
  /-- One level of indentation, if this level sets it. -/
  unit : Option Language.IndentUnit := none
  /-- The tab width, if this level sets it. -/
  tabWidth : Option Nat := none
  deriving DecidableEq, Repr

/-- The shipped default, for a setting no level sets: two spaces, and a
tab two columns wide. -/
def Language.Indentation.shipped : Language.Indentation :=
  { unit := .spaces 2, tabWidth := 2 }

/-- A buffer's indentation from its own setting, its language's entry and
config's default, each setting on its own: the first of them that sets it,
else the shipped default. -/
def Language.Indentation.resolve (buffer language config : Language.Indentation.Override) :
    Language.Indentation :=
  { unit := buffer.unit <|> language.unit <|> config.unit |>.getD shipped.unit
    tabWidth := buffer.tabWidth <|> language.tabWidth <|> config.tabWidth |>.getD shipped.tabWidth }

/-- `override`, a buffer's own setting, over `fallback`, the indentation its
language resolves to with no setting of its own: each setting `override`
sets, else `fallback`'s. The one rule `Buffer.resolvedIndentation`
(`Editor/Api.lean`) and the loop's `Loop.Registered.indentationOfBuffer`
(`Editor/Command/Dispatch.lean`) both put a buffer's own setting first by. -/
def Language.Indentation.Override.over (override : Language.Indentation.Override)
    (fallback : Language.Indentation) : Language.Indentation :=
  { unit := override.unit.getD fallback.unit, tabWidth := override.tabWidth.getD fallback.tabWidth }

end Editor
