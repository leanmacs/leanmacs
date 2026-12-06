import Editor.Scene

/-!
# Faces

What a face looks like. The scene names faces and says nothing of how they
look (`Editor/Scene.lean`); this is the other half: a face as a set of
optional attributes, a definition that gives a name its attributes, and a
theme, which is a list of definitions.

Lean only describes. It merges nothing it sends: which face wins where two
cover the same text, and what an attribute no face sets falls back to, are
layout's rules in the Rust library (`crates/editor-layout/src/face.rs`, "The
precedence"). The one exception is for checking a theme: `Face.over` and
`Theme.merged` model layout's merge so that the completeness check
(`Editor/Theme/Check.lean`) can know a cursor's colours with no layout.
What they give is never sent or drawn, and `ConfigTest.cursorResolutionChecks`
holds the model to the real layout. What matters here is the one rule that orders a list of
definitions: **where a list defines a name more than once, a later
definition's set attributes are over an earlier one's.** So a theme is
overridden by appending to it, and config's definitions are appended to the
theme in force (`Editor/Config/Reload.lean`): a face config sets takes
config's attributes over the theme's, attribute by attribute, and a face
config stops setting is the theme's again.

A theme has a name when it is registered (`NamedTheme`), as a command does
(`Editor/Config/Registry.lean`, "Themes"). The built-in theme is the one
called `default` (`Theme.defaultName`), in force until config names another
or one is loaded. `Theme.unknown` is the one sentence said of a name no
theme is registered under, by a reload and by the command that loads a
theme.

The real binding of the display sends a theme with a scene, in the same
call, and only when the theme changed (`Editor/Display/Real.lean`).

## Units

- A colour is red, green, blue and alpha, each 0 to 255 (`Color`).
- A length is a whole number of 64ths of a logical point (`Pixels`), and a
  numeric literal is whole points: `size := some 14`. A point is one
  physical pixel on a display at scale 1 and two at scale 2: what a window
  system calls a logical pixel, not the typographic point of a 72nd of an
  inch. A theme states points, and layout in the Rust library multiplies
  each length by the scale factor of the window it lays out for, before it
  shapes (`crates/editor-layout/src/face.rs`, "Units"). So a face is the
  same apparent size on every display, and nothing here knows a scale: Lean
  multiplies nothing, and reads no scale to state a face. The type keeps
  the name `Pixels` from when a theme stated physical pixels.
- A face's lengths are its size, a line height stated as a length, and its
  vertical padding. A status field's horizontal padding is the field's own
  (`StatusField.padding`, `Editor/Scene.lean`), in whole points too, and so
  are a view's padding and the echo's (`View.padding`, `Scene.echoPadding`)
  and a window's corner clearance (`Event.Resize.corner`): layout multiplies
  each at its scale, and Lean still multiplies nothing.
- Only those lengths and paddings are points. A scene's sizes and
  rectangles (`Editor/Scene.lean`), a pointer's position and a resize's
  size (`Editor/Event.lean`) are physical pixels, as before.
- A weight is 1 to 1000: 400 is normal and 700 bold. The binding sends a
  weight outside that range as the nearest end of it.
- A size or a line height of 0 is sent as it is. The lines of such a font
  have no height, and how many of them a view shows is layout's rule
  (`crates/editor-layout/src/query.rs`, "The rows that fit").

## The built-in faces

`Theme.builtin`, the theme `default`, is the placeholder palette's theme
(`Palette.placeholder`, `Palette.theme`): it defines every face of the
vocabulary (`Face.vocabulary`, `Editor/Face/Vocabulary.lean`), `default`
first, which sets every attribute. Among them is `search-match`, which the
matches of the last search are drawn in (`Editor/Loop.lean`,
"Decorations"), and `completion-preview`, which a session at point's
region is drawn in while it holds the chosen candidate's text
(`Loop.atPointPreviewFace`): a single underline in the palette's cyan, as
`corfu.chosen` is on cyan, that sets no weight, slant, size or family, so
the previewed text is as wide as in the default face, and
`compilation.error`, `compilation.warning` and
`compilation.note`, which the compile mode's locations are drawn in
(`packages/compile/Compile.lean`, "Locations"), and `mode-line.active` and
`window-divider`, the selected window's status row and the divider between
tiled windows, which the loop names (`Loop.statusOf`, `Loop.dividerFace`),
and the markup faces (`text.heading.1` to `text.heading.6`, `text.emphasis`,
`text.strong`, `text.code-span`, `text.code-block`, `text.link`,
`text.quote`, `text.list-marker`, `text.table-header` and `text.prose`),
which markdown's captures are drawn in (`Highlight.defaultFaces`) and whose
code faces name the monospace family over the prose face's proportional one
(`Face.monospaceFamily`, `Face.proseFamily`).
Layout reads five names by itself:
`default`, under every other face; `selection`, which the selections are
drawn in; `mode-line`, under each field of a view's status line;
`echo-area`, the echo in the frame's bottom row; and `preedit`, the input
method's uncommitted text at the focused view's cursor, which the built-in
theme underlines in the text's own foreground. Any other name is whatever
a scene names and a theme or config defines: a name nothing defines sets
nothing. So a cursor in a face nothing defines has the default face's
paint, and is drawn in the paper's colour on the paper: it cannot be seen.
That is why the palette mapping gives each state of the shipped scheme its
cursor face (`Theme.cursorStates`), the paper on the palette's cursor
colour; a state config registers needs config to define its face. Its
colours are placeholders.

## Where an addition goes

A new attribute is a field of `Face` here, a field of `Face` in
`crates/editor-layout/src/face.rs`, and two words of a definition as it
crosses (`crates/editor-ffi/src/display/wire.rs`, written by
`RealDisplay.encodeFace`), and a line of `Face.over`. The vertical padding
was added so: it is neither font nor paint, and layout reads it only where
it sizes a status row. A new face a feature
draws is an entry of the vocabulary and a definition in `Palette.theme`.
A new shipped theme is a `Palette`, its theme plus the theme's own
definitions after it where it differs from the shared mapping, and a
`NamedTheme` of that in `ShippedThemes.themes`, in the package of the
shipped palettes (`packages/shipped-themes/ShippedThemes.lean`), which the
completeness check holds; Solarized is written so
(`packages/shipped-themes/ShippedThemes/Solarized.lean`). A face naming another as its base is not built.
-/

namespace Editor

/-- A colour, as one word: `0xRRGGBBAA`. -/
structure Color where
  /-- The red, green, blue and alpha bytes, red first. -/
  word : UInt32
  deriving DecidableEq, Repr

/-- The colour of `red`, `green`, `blue` and `alpha`, each 0 to 255. -/
def Color.rgba (red green blue alpha : UInt8) : Color :=
  {
    word :=
      red.toUInt32 <<< 24 ||| green.toUInt32 <<< 16 ||| blue.toUInt32 <<< 8 ||| alpha.toUInt32 }

/-- The opaque colour of `red`, `green` and `blue`, each 0 to 255. -/
def Color.rgb (red green blue : UInt8) : Color :=
  Color.rgba red green blue 255

/-- A length a face states, in 64ths of a logical point: one physical pixel
at scale 1, which layout multiplies by the window's scale factor. A numeric
literal is whole points. The name is from when a theme stated physical
pixels. -/
structure Pixels where
  /-- The length, in 64ths of a point. -/
  sixtyFourths : UInt32
  deriving DecidableEq, Repr

/-- `pixels` whole points; the longest length for more than a `Pixels`
holds. -/
def Pixels.whole (pixels : Nat) : Pixels :=
  { sixtyFourths := (min (pixels * 64) (UInt32.size - 1)).toUInt32 }

instance {pixels : Nat} : OfNat Pixels pixels :=
  ⟨Pixels.whole pixels⟩

/-- A font's slant. -/
inductive Slant where
  /-- Upright. -/
  | upright
  /-- The family's italic design. -/
  | italic
  /-- The upright design, slanted. -/
  | oblique
  deriving DecidableEq, Repr

/-- How an underline is drawn. -/
inductive UnderlineStyle where
  /-- No underline: a face sets this to take away the underline of a face
  under it. -/
  | none
  /-- One line. -/
  | single
  /-- Two lines. -/
  | double
  /-- A wavy line. -/
  | curly
  /-- A dotted line. -/
  | dotted
  /-- A dashed line. -/
  | dashed
  deriving DecidableEq, Repr

/-- An underline, as a face sets it. -/
structure Underline where
  /-- Its style. -/
  style : UnderlineStyle
  /-- Its colour; with none, the foreground of the text it is under. -/
  color : Option Color := none
  deriving DecidableEq, Repr

/-- How tall the lines of a font are. -/
inductive LineHeight where
  /-- A multiple of the font's own line height at its size, in 64ths: 64 is
  the font's own, and 96 one and a half times it. -/
  | multiple (sixtyFourths : UInt32)
  /-- A height in points, whatever the font's own: layout multiplies it by
  the window's scale factor, as it does a size. -/
  | pixels (height : Pixels)
  deriving DecidableEq, Repr

/-- A face: each attribute set, or left unset to be whatever the faces under
it make it. -/
structure Face where
  /-- The font family's name. -/
  family : Option String := none
  /-- The font's size. -/
  size : Option Pixels := none
  /-- The font's weight, 1 to 1000: 400 is normal and 700 bold. -/
  weight : Option Nat := none
  /-- The font's slant. -/
  slant : Option Slant := none
  /-- The colour of the glyphs. -/
  foreground : Option Color := none
  /-- The colour behind them. -/
  background : Option Color := none
  /-- The underline. -/
  underline : Option Underline := none
  /-- Whether a line is drawn through the glyphs. -/
  strikeThrough : Option Bool := none
  /-- The line height. -/
  lineHeight : Option LineHeight := none
  /-- The space above and below the line of a status row drawn in it, in
  points. Layout reads it only from `mode-line` and `echo-area`, where it
  makes the status rows taller (`Display.Heights`); a field's face or a
  view's status face may set it, and it is ignored there. -/
  verticalPadding : Option Pixels := none
  deriving DecidableEq, Repr

/-- The family the shipped `default` face and the code faces name:
`monospace`, a CSS generic family name, which the shaper resolves to the
platform's monospace family (`crates/editor-shape-parley`, "How a text is
shaped"). The name crosses as it is written; resolving it is the shaper's. -/
def Face.monospaceFamily : String :=
  "monospace"

/-- The family the shipped prose face (`text.prose`) names: `system-ui`, a
CSS generic family name, which the shaper resolves to the platform's
proportional user interface font, and to its `sans-serif` family where it
gives none (`crates/editor-shape-parley`, "How a text is shaped"). -/
def Face.proseFamily : String :=
  "system-ui"

/-- A definition: the attributes a name sets. -/
structure FaceDefinition where
  /-- The face's name. -/
  name : FaceName
  /-- What it sets. -/
  face : Face
  deriving DecidableEq, Repr

/-- A theme: definitions, in the order they were made. Where it defines a
name more than once, a later definition's set attributes are over an earlier
one's. -/
abbrev Theme :=
  Array FaceDefinition

/-- `upper` over `lower`: each attribute `upper` sets, and `lower`'s where
`upper` sets none. Layout's merge, modelled for the completeness check
alone ("Lean only describes", in the module docs). -/
def Face.over (upper lower : Face) : Face where
  family := upper.family <|> lower.family
  size := upper.size <|> lower.size
  weight := upper.weight <|> lower.weight
  slant := upper.slant <|> lower.slant
  foreground := upper.foreground <|> lower.foreground
  background := upper.background <|> lower.background
  underline := upper.underline <|> lower.underline
  strikeThrough := upper.strikeThrough <|> lower.strikeThrough
  lineHeight := upper.lineHeight <|> lower.lineHeight
  verticalPadding := upper.verticalPadding <|> lower.verticalPadding

/-- The face `theme` gives `name`: its definitions of `name` in order, each
later one over the ones before; the empty face for a name it does not
define. For the completeness check alone: what is sent is the definitions,
unmerged. -/
def Theme.merged (theme : Theme) (name : FaceName) : Face :=
  theme.foldl
    (fun merged definition =>
      if definition.name == name then definition.face.over merged else merged)
    {}

/-- Whether `theme` defines `name`: gives it a definition, if only an empty
one, which draws the name in the faces under it. -/
def Theme.defines (theme : Theme) (name : FaceName) : Bool :=
  theme.any (·.name == name)

/-- The editing states of the shipped Vim scheme
(`packages/evil/Evil/Vim/Default.lean`), whose cursors are drawn in the face
`cursor.` followed by the state's name (`Vim.cursorFace`). The palette
mapping gives each a cursor face; the completeness check reads the states
from the scheme itself, so a state added there and not here fails it. -/
def Theme.cursorStates : Array String :=
  #["normal", "insert", "replace", "visual", "visual-line", "minibuffer"]

/-- The named colours a theme is written from (`Palette.theme`), so that one
mapping serves a light and a dark variant. -/
structure Palette where
  /-- The default face's background. -/
  paper : Color
  /-- The default face's foreground. -/
  ink : Color
  /-- The background of a mode line, a block header and the gutter. -/
  raised : Color
  /-- The selection's background. -/
  selected : Color
  /-- Text that recedes: comments, the gutter's numbers, an inactive mode
  line's text. -/
  faint : Color
  /-- Text that stands out: the mode line's and the echo area's. -/
  strong : Color
  /-- Every cursor's background; by default the ink. -/
  cursor : Color := ink
  /-- An accent: red. -/
  red : Color
  /-- An accent: orange. -/
  orange : Color
  /-- An accent: yellow. -/
  yellow : Color
  /-- An accent: green. -/
  green : Color
  /-- An accent: cyan. -/
  cyan : Color
  /-- An accent: blue. -/
  blue : Color
  /-- An accent: violet. -/
  violet : Color
  /-- An accent: magenta. -/
  magenta : Color
  deriving DecidableEq, Repr

/-- The theme `palette` gives: `default`, which sets every attribute, with
the ink on the paper and no vertical padding; then `cursor` and a cursor
face for each of `Theme.cursorStates`, the paper on the cursor colour; then
one definition for each other face of the vocabulary
(`Editor/Face/Vocabulary.lean`), each setting only what it changes. The
mode line and the echo area are padded 3 points above and below, the owner's
picked look, so the bottom row is the same height whether it holds a
window's mode line, a prompt or the echo. Each Vim state's badge
(`mode-line.state.<state>`) is the paper on an accent, bold: normal blue,
insert green, replace red, as lualine's replace section, visual and
visual-line magenta, the minibuffer's cyan. The
selected window's status row (`mode-line.active`) is strong on selected, and
every other window's (`mode-line.inactive`) faint on the paper, so the
selected bar is lit and the others recede into the paper; the divider
between windows (`window-divider`) is a faint line. The tab
bar's chips are faint on raised, and the selected one strong on selected,
bold. The candidate list's matched ranges are blue and bold, as orderless's
first match face and `completions-common-part`; its annotations faint and
italic, as `completions-annotations`; and its group headers strong and
bold, as `vertico-group-title`. A session at point's corfu rows set
colours alone, no weight, slant or size, so a row measured in its faces is
as wide as in the default face: the chosen row the paper on cyan, as the
minibuffer's; a matched range blue; an annotation faint; and a kind blue
for a function, cyan for a variable, magenta for a type, green for a
module, orange for a keyword and faint for text or a word of no family.
The compile mode's locations are bold, an error red, a warning orange
and a note green, as Emacs's `compilation-error`, `-warning` and `-info`
inherit `error`, `warning` and `success`. A run's standard error lines
(`run.stderr`) are red and not bold, so a location's bold face still reads
over one. A language server's diagnostics take the same colours by
severity: an error's range a curly red underline and a warning's a curly
orange one, an information's a dotted green one and a hint's a dotted faint
one, each setting nothing else, so the syntax colours under them stay; and
their gutter marks and mode-line counts are bold in the same red, orange and
green (`diagnostic-mark.error`, `.warning`, `.info`). An agent conversation's
header and turn faces (`agent.`) set no family, so its header stays in the
default monospace: the agent's name is bold in the strong ink, the root and
the usage faint, the title bold, the mode cyan, and a turn's end faint and
italic; its tool output (`agent.tool-output`) sets the monospace family and
nothing else, so a tool's output stays monospace whatever it is drawn
over. A REPL buffer's faces (`repl.`): its prompt `> ` bold in cyan, a
sent input in the strong ink, output in the ink, an error red, a result
green, a diagnostic orange, a note faint and italic, as a turn's end
in an agent conversation is, and a queued input faint, as a note without
the italic. A diff's added lines are green, its removed lines red, its changed
text yellow, and its header (`diff.header`, the path) bold in the strong
ink. The status buffer's row faces (`vc-status.`), as magit's: the branch
bold in blue, a remote upstream green, a commit hash faint, a file's change
kind yellow, as a diff's changed text, and its path cyan. A transient
menu's faces (`transient.`), as magit's: a key magenta, an argument that is
passed bold in green, one that is not faint, and an option's value cyan.
The markup faces
(`text.`): a
heading is bold in blue, levels 1 to 3 at 24, 20 and 18 points and the rest
at the default's size; emphasis is italic and strong bold; a code span is
green and a code block on raised, each in the monospace family
(`Face.monospaceFamily`), so code over the prose face stays monospace, faces
merging attribute by attribute; a link is cyan with a single underline; a
quote is faint and italic; a list marker orange; a table's header row bold;
and prose (`text.prose`) sets the prose family (`Face.proseFamily`) and
nothing else. -/
def Palette.theme (palette : Palette) : Theme :=
  let on (name : String) (foreground background : Color) : FaceDefinition :=
    { name := ⟨name⟩, face := { foreground := some foreground, background := some background } }
  let ink (name : String) (foreground : Color) : FaceDefinition :=
    { name := ⟨name⟩, face := { foreground := some foreground } }
  let defined (name : String) (face : Face) : FaceDefinition := { name := ⟨name⟩, face }
  let bold (name : String) (foreground : Color) : FaceDefinition :=
    { name := ⟨name⟩, face := { foreground := some foreground, weight := some 700 } }
  let underlined (name : String) (style : UnderlineStyle) (color : Color) : FaceDefinition :=
    { name := ⟨name⟩, face := { underline := some { style, color := some color } } }
  let cursors := #["cursor"] ++ Theme.cursorStates.map (s!"cursor.{·}")
  let badge (state : String) (accent : Color) : FaceDefinition :=
    { name := ⟨s!"mode-line.state.{state}"⟩
      face := { foreground := some palette.paper, background := some accent, weight := some 700 } }
  let badges :=
    #[("normal", palette.blue), ("insert", palette.green), ("replace", palette.red),
      ("visual", palette.magenta), ("visual-line", palette.magenta), ("minibuffer", palette.cyan)]
  let headingSizes : Array (Option Pixels) := #[some 24, some 20, some 18, none, none, none]
  let headings :=
    headingSizes.mapIdx fun level size =>
      defined s!"text.heading.{level + 1}"
        { foreground := some palette.blue, weight := some 700, size }
  #[defined "default"
        { family := some Face.monospaceFamily, size := some 16, weight := some 400,
          slant := some .upright
          foreground := some palette.ink, background := some palette.paper
          underline := some { style := .none }, strikeThrough := some false
          lineHeight := some (.multiple 64), verticalPadding := some 0 }] ++
    cursors.map (on · palette.paper palette.cursor) ++
    #[defined "selection" { background := some palette.selected },
      defined "mode-line"
        { foreground := some palette.strong, background := some palette.raised
          verticalPadding := some 3 },
      defined "echo-area" { foreground := some palette.strong, verticalPadding := some 3 },
      defined "preedit" { underline := some { style := .single } }] ++
    badges.map (fun (state, accent) => badge state accent) ++
    #[defined "mode-line.buffer" { foreground := some palette.strong, weight := some 700 },
      ink "mode-line.modified" palette.orange, ink "mode-line.changed" palette.red,
      ink "mode-line.secondary" palette.faint,
      defined "mode-line.active"
        { foreground := some palette.strong, background := some palette.selected },
      on "mode-line.inactive" palette.faint palette.paper, ink "window-divider" palette.faint,
      defined "minibuffer.prompt" { foreground := some palette.cyan, weight := some 700 },
      ink "minibuffer.candidate" palette.faint, on "minibuffer.chosen" palette.paper palette.cyan,
      bold "minibuffer.match" palette.blue,
      defined "minibuffer.annotation" { foreground := some palette.faint, slant := some .italic },
      defined "minibuffer.group" { foreground := some palette.strong, weight := some 700 },
      ink "corfu.candidate" palette.ink, on "corfu.chosen" palette.paper palette.cyan,
      ink "corfu.match" palette.blue, ink "corfu.annotation" palette.faint,
      ink "corfu.kind" palette.faint, ink "corfu.kind.function" palette.blue,
      ink "corfu.kind.variable" palette.cyan, ink "corfu.kind.type" palette.magenta,
      ink "corfu.kind.module" palette.green, ink "corfu.kind.keyword" palette.orange,
      ink "corfu.kind.text" palette.faint, on "tab-bar" palette.faint palette.raised,
      defined "tab-bar.selected"
        { foreground := some palette.strong, background := some palette.selected
          weight := some 700 },
      bold "compilation.error" palette.red, bold "compilation.warning" palette.orange,
      bold "compilation.note" palette.green, ink "run.stderr" palette.red,
      underlined "diagnostic-error" .curly palette.red,
      underlined "diagnostic-warning" .curly palette.orange,
      underlined "diagnostic-info" .dotted palette.green,
      underlined "diagnostic-hint" .dotted palette.faint, bold "diagnostic-mark.error" palette.red,
      bold "diagnostic-mark.warning" palette.orange, bold "diagnostic-mark.info" palette.green,
      bold "agent.header.agent" palette.strong, ink "agent.header.root" palette.faint,
      defined "agent.header.title" { weight := some 700 }, ink "agent.header.mode" palette.cyan,
      ink "agent.header.usage" palette.faint,
      defined "agent.turn-marker" { foreground := some palette.faint, slant := some .italic },
      defined "agent.tool-output" { family := some Face.monospaceFamily },
      bold "repl.prompt" palette.cyan, ink "repl.input" palette.strong,
      ink "repl.output" palette.ink, ink "repl.error" palette.red, ink "repl.result" palette.green,
      ink "repl.diagnostic" palette.orange,
      defined "repl.note" { foreground := some palette.faint, slant := some .italic },
      ink "repl.queued" palette.faint, ink "syntax.attribute" palette.yellow,
      defined "syntax.comment" { foreground := some palette.faint, slant := some .italic },
      ink "syntax.constant" palette.violet, ink "syntax.constructor" palette.yellow,
      ink "syntax.embedded" palette.ink, ink "syntax.function" palette.cyan,
      ink "syntax.keyword" palette.blue, ink "syntax.module" palette.yellow,
      ink "syntax.number" palette.violet, ink "syntax.operator" palette.blue,
      ink "syntax.property" palette.ink, ink "syntax.punctuation" palette.faint,
      ink "syntax.string" palette.green, ink "syntax.tag" palette.blue,
      ink "syntax.type" palette.yellow, ink "syntax.variable" palette.ink,
      ink "diff.added" palette.green, ink "diff.removed" palette.red,
      ink "diff.changed" palette.yellow, bold "diff.header" palette.strong,
      on "diff.hunk-header" palette.cyan palette.raised, bold "vc-status.section" palette.strong,
      bold "vc-status.branch" palette.blue, ink "vc-status.remote" palette.green,
      ink "vc-status.hash" palette.faint, ink "vc-status.change" palette.yellow,
      ink "vc-status.file" palette.cyan, ink "transient.key" palette.magenta,
      bold "transient.argument" palette.green, ink "transient.inactive-argument" palette.faint,
      ink "transient.value" palette.cyan, on "gutter" palette.faint palette.raised,
      on "search-match" palette.paper palette.yellow,
      underlined "completion-preview" .single palette.cyan,
      defined "review-unexamined"
        { underline := some { style := .single, color := some palette.orange } },
      defined "working-set-drifted" { foreground := some palette.faint, slant := some .italic },
      defined "block-header"
        { foreground := some palette.strong, background := some palette.raised,
          weight := some 700 }] ++
    headings ++
    #[defined "text.emphasis" { slant := some .italic },
      defined "text.strong" { weight := some 700 },
      defined "text.code-span"
        { family := some Face.monospaceFamily, foreground := some palette.green },
      defined "text.code-block"
        { family := some Face.monospaceFamily, background := some palette.raised },
      defined "text.link"
        { foreground := some palette.cyan, underline := some { style := .single } },
      defined "text.quote" { foreground := some palette.faint, slant := some .italic },
      ink "text.list-marker" palette.orange, defined "text.table-header" { weight := some 700 },
      defined "text.prose" { family := some Face.proseFamily }]

/-- The palette of the built-in theme: Nord's colours. They are
placeholders. -/
def Palette.placeholder : Palette where
  paper := Color.rgb 46 52 64
  ink := Color.rgb 216 222 233
  raised := Color.rgb 59 66 82
  selected := Color.rgb 67 76 94
  faint := Color.rgb 97 110 136
  strong := Color.rgb 236 239 244
  red := Color.rgb 191 97 106
  orange := Color.rgb 208 135 112
  yellow := Color.rgb 235 203 139
  green := Color.rgb 163 190 140
  cyan := Color.rgb 136 192 208
  blue := Color.rgb 129 161 193
  violet := Color.rgb 180 142 173
  magenta := Color.rgb 191 97 106

/-- The built-in theme, the theme `default`: the placeholder palette's
(`Palette.theme`). -/
def Theme.builtin : Theme :=
  Palette.placeholder.theme

/-- A theme with the name it is registered and chosen by
(`Editor/Config/Registry.lean`, "Themes"). In force, it stands in for
`Theme.builtin` wholesale, so it defines every face it needs; a theme that
keeps the built-in faces is built as `Theme.builtin ++ #[…]`. -/
structure NamedTheme where
  /-- The theme's name. -/
  name : String
  /-- Its definitions. -/
  theme : Theme
  deriving DecidableEq, Repr

/-- The name of the built-in theme, `Theme.builtin`, registered by compiled
code: the theme in force when no config has named one. -/
def Theme.defaultName : String :=
  "default"

/-- What is said of the theme name `name` when no theme is registered under
it: by a reload whose config names it, and by the command that loads a
theme. -/
def Theme.unknown (name : String) : String :=
  s!"no theme is registered as `{name}`"

end Editor
