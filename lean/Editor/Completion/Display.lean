import Editor.Completion.Candidate
import Editor.Scene

/-!
# Completion displays

What draws a listing of candidates: a display. It is an interface like the
editor's ports, with a pure model (`Display.plain`), the core's own display
(`Display.unregistered`), the displays that ship, which the `completion`
package registers (`packages/completion/Completion/Displays.lean`), and a contract every
display is held to (`Editor/Completion/DisplayContract.lean`). The loop asks the prompt's
display at each publish (`EditorState.displayed`, `Editor/State.lean`;
`Loop.candidateListView`, `Editor/Loop.lean`), chosen by the prompt's
category (`Displaying`).

## A display

- **A name**, which config registers it under and chooses it by
  (`defineDisplay`, `useDisplay`, `useDisplayFor`, `Editor/Setup.lean`).
- **A function from what it is shown to a sheet** (`Showing`, `Sheet`):
  the whole listing, each candidate with the ranges of its text that
  matched, the choice, where its window started in the last scene and
  whether the listing holds two groups or more; it answers its rows, top
  to bottom, each a text with spans of it in faces, and where its window
  starts now.

It is a pure Lean function, as a style is a program over the fuzzy port
alone: it reads no state and asks no port, so it cannot be refused or
interrupted, and the loop may run config's display inside the publish, as
it runs config's mode-line segments. Neither the prompt nor the minibuffer
appears in what it is shown, so a session at point can hand its own
candidates to the same interface. A listing need not be a prompt's or a
session's, nor have typed text: the key hints are a listing with nothing
chosen and no typed text, of the category `key`, shown by the display
chosen for `key` (`Editor/Completion/Keys.lean`, `EditorState.displayed`).

Nothing in it is a program the state holds: the state keeps the sheet the
last publish answered (data) and where its window started, never a
display. The host builds `Displaying` from the registry at every step
(`Config.Registry.displaying`), so a reload changes it from the next
scene.

## Choosing one

`Displaying` is what the loop is handed (`Loop.Keys.displaying`): a default
display, for a category the display config chose for it, and the display
of a session at point (`atPoint`). `displayFor` answers a prompt's
display: its category's, or the default for a category with none and for a
prompt with no category. `atPointFor` answers a session at point's: its
category's when config chose one, else the at-point display, else the
default. In the default set the at-point display is `corfu`, the
`completion` package's default (`useDisplayAtPoint`, `Editor/Setup.lean`),
which config's `useDisplayAtPoint` overrides
(`Config.Registry.atPointDisplayEntry`).

With no choice made, the default display is the one **registered first**,
by the rule of styles (`Editor/Completion/Style.lean`, "Choosing one"): in
the default set `minibuffer`, the `completion` package's. With no display
registered at all the core uses its own, `Display.unregistered`: the
interface's model, `Display.plain "plain"`, registered by no package and
answered as the owner `compiled`'s (`Config.Registry.displayEntry`). A host
that is told of no registry hands `Displaying.unregistered`. A name no
display is registered under is said in the install report
(`Display.unknown`).

## A row's aligned cell

A row may say where an aligned cell of it starts (`Row.alignAt`, a byte
offset of its text): every aligned row of a sheet starts that cell at one
align-to stop (`AlignStop`, `Editor/Scene.lean`), as `corfu` lines up its
annotations. The display reads no width: the view measures each aligned
row's text before its cell in its faces (`Loop.sheetStops`,
`Editor/Loop.lean`) and the stops follow the rule here
(`Sheet.alignStops`): the cell starts past the widest of those prefixes,
which hold the gap before it, as a column starts past the widest cell
before it (`Editor/Columns.lean`).

## Where a session at point lists

`Placement` says where a session at point's sheet is drawn: in a float at
its region's start, sized to its rows and widest row (`float`, the core's
default, as corfu lists), or in the minibuffer's place, as a prompt's is
(`minibuffer`). It is data: config chooses it (`atPointPlacement`,
`Editor/Setup.lean`), the state holds it (`EditorState.atPointPlacement`)
and the loop reads it (`Editor/Loop.lean`, "Completion at point"). The
display answers the same sheet either way.

## Where an addition goes

| Addition | Where |
|---|---|
| Something more a display is handed | A field of `Showing` |
| Something more a row says | A field of `Row` |
| A new display that ships | A value in the `completion` package (`packages/completion/Completion/Displays.lean`), in `Displays.shipped`, and run by `CompletionTest`'s display checks (`minibufferDisplayChecks`, `corfuDisplayChecks`) |
| The display a session at point is shown with | A package's default or config's choice, `useDisplayAtPoint` (`Editor/Setup.lean`), resolved by `Config.Registry.atPointDisplayEntry` |
| A rule every display keeps | A property of `Editor/Completion/DisplayContract.lean` |
| A placement other than the minibuffer's place | For a session at point, a constructor of `Placement` and its case in `EditorState.candidateListRect?`; for a prompt, a later phase's (`rdm:task/completion-float-displays`) |

Pinned by `ModelTest.displayContractChecks` (the contract, on the model and
the core's own display) and `completionDisplayChecks` (the model, the
choice and the align-to stops). The shipped displays are pinned by
`CompletionTest.minibufferDisplayChecks` and `CompletionTest.corfuDisplayChecks`.
-/

namespace Editor.Completion

/-- What a display is handed: the listing and the choice, and where its
window started last. -/
structure Showing where
  /-- The whole listing, in order, each with its ranges. -/
  listed : Array Listed := #[]
  /-- The choice: an index of `listed`, or none. -/
  chosen : Option Nat := none
  /-- The index the window started at in the last scene. -/
  first : Nat := 0
  /-- Whether the listing holds two groups or more, computed when it was
  made (`grouped`). -/
  grouped : Bool := false
  /-- The category of what is listed, or none. -/
  category : Option String := none
  deriving DecidableEq, Repr

/-- One row a display shows: its text, with no line feed, and spans of it
in faces, row-relative, a later one drawn over an earlier one. -/
structure Row where
  /-- What it says. -/
  text : String
  /-- Spans of `text` in faces, as byte offsets of the row. -/
  decorations : Array Decoration := #[]
  /-- Where the row's aligned cell starts, as a byte offset of `text`, a
  character boundary; `none` for a row with no aligned cell (the module
  docs, "A row's aligned cell"). -/
  alignAt : Option Nat := none
  deriving DecidableEq, Repr

/-- What a display answers: its rows, top to bottom, and where its window
starts now. -/
structure Sheet where
  /-- The rows, top to bottom. -/
  rows : Array Row := #[]
  /-- The index of the listing the window starts at. -/
  first : Nat := 0
  deriving DecidableEq, Repr

/-- What draws a listing of candidates. -/
structure Display where
  /-- The name it is registered and chosen under. -/
  name : String
  /-- What it shows of `showing`. -/
  sheet : Showing → Sheet

/-- Where a session at point's list is drawn (the module docs, "Where a
session at point lists"). -/
inductive Placement where
  /-- In a float at its region's start, sized to its rows and widest row:
  the core's default, as corfu lists. -/
  | float
  /-- In the minibuffer's place, as a prompt's is. -/
  | minibuffer
  deriving DecidableEq, Repr, Inhabited

/-- The displays a host hands the loop: a default, and one per category
when chosen. -/
structure Displaying where
  /-- The display of a prompt whose category has none chosen, and of one
  with no category. -/
  default : Display
  /-- The display of a category; `none` for one that falls to the
  default. -/
  byCategory : String → Option Display := fun _ => none
  /-- The display of a session at point whose category has none chosen;
  `none` for the default. -/
  atPoint : Option Display := none

/-- The display a listing of `category` is shown with: the one chosen for
it, else the default. -/
def Displaying.displayFor (displaying : Displaying) (category : Option String) : Display :=
  (category.bind displaying.byCategory).getD displaying.default

/-- The display a session at point listing `category` is shown with: the
one chosen for it, else the at-point display, else the default. -/
def Displaying.atPointFor (displaying : Displaying) (category : Option String) : Display :=
  (category.bind displaying.byCategory).getD (displaying.atPoint.getD displaying.default)

/-- `text` with each line feed replaced by a space: the same bytes, one
line. -/
def oneLine (text : String) : String :=
  text.map fun char => if char == '\n' then ' ' else char

/-- The text of a sheet, as a view shows it: its rows joined by line feeds,
each line feed in a row replaced by a space, which keeps its byte count. -/
def Sheet.text (sheet : Sheet) : String :=
  "\n".intercalate (sheet.rows.toList.map (oneLine ·.text))

/-- The decorations of a sheet over its text (`Sheet.text`): each row's,
offset by the bytes of the rows before it and their line feeds. -/
def Sheet.decorations (sheet : Sheet) : Array Decoration :=
  (sheet.rows.foldl
      (fun (all, offset) row =>
        (all ++
            row.decorations.map fun decoration =>
              { decoration with
                start := decoration.start + offset, stop := decoration.stop + offset },
          offset + row.text.utf8ByteSize + 1))
      (#[], 0)).1

/-- The align-to stops of `sheet`'s text (`Sheet.text`; the module docs,
"A row's aligned cell"), given `widths`, where `widths[i]` is how wide row
`i`'s text before its aligned cell is, in whole points (ignored for a row
with none): one stop for each aligned row, at its cell's offset in the
sheet's text, every one at the widest of those widths over the aligned
rows. A sheet with no aligned row has none. -/
def Sheet.alignStops (sheet : Sheet) (widths : Array Nat) : Array AlignStop :=
  let aligned :=
    (sheet.rows.foldl
        (fun (aligned, offset, index) row =>
          (match row.alignAt with
            | some at' => aligned.push (offset + at', widths[index]?.getD 0)
            | none => aligned,
            offset + row.text.utf8ByteSize + 1, index + 1))
        ((#[] : Array (Nat × Nat)), 0, 0)).1
  let x := aligned.foldl (fun x (_, width) => max x width) 0
  aligned.map fun (offset, _) => { offset, x }

/-- Whether `listed` holds two groups or more: two of its candidates'
groups differ. It stops at the first difference. -/
def grouped (listed : Array Listed) : Bool :=
  match listed[0]? with
  | some first => listed.any (·.candidate.group != first.candidate.group)
  | none => false

/-- The model of a display: one called `name` that shows every listed
candidate's text one a row, `"> "` before the chosen one and `"  "` before
the rest, with no faces, its window always at 0. The fake display of the
tests. -/
def Display.plain (name : String) : Display :=
  { name
    sheet := fun showing =>
      {
        rows :=
          showing.listed.mapIdx fun index listed =>
            {
              text :=
                (if showing.chosen == some index then "> " else "  ") ++ oneLine listed.text } } }

/-- The core's own display, for a registry where no display is registered:
the interface's own model, `Display.plain "plain"`. It is registered by no
package; the registry answers it as the owner `compiled`'s
(`Config.Registry.displayEntry`). -/
def Display.unregistered : Display :=
  Display.plain "plain"

/-- What the report says of a display chosen under `name` that no display
is registered under. -/
def Display.unknown (name : String) : String :=
  s!"no completion display is registered under `{name}`"

/-- The displaying a host hands when it is told of no display: the core's
own display (`Display.unregistered`) for every listing. -/
def Displaying.unregistered : Displaying :=
  { default := Display.unregistered }

end Editor.Completion
