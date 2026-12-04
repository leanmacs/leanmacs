import Editor.Api
import Editor.Command.Call

/-!
# The buffer's own indentation: `set-tab-width` and `set-indent-unit`

Two commands that set a setting of the buffer of the window they are called
with, its own (`Buffer.indentation`, `BufferId.setIndentation`), over its
language's entry, config's default and the shipped default
(`Language.Indentation.resolve`, `Editor/Language/IndentUnit.lean`). Each
sets one setting and keeps the other, changes no other buffer, and says
what it set in the echo area.

- **`set-tab-width`** sets the columns a tab reaches to, which every view
  of the buffer draws its tabs at and evil's `TAB`, fill and shift count
  by. Its first argument is a natural (`.nat n`) or a string of one
  (`.str "4"`); 0 is no tab width.
- **`set-indent-unit`** sets one level of indentation, which `TAB`, `>`,
  `<` and the re-indent write: the string `tab` is a tab, and a natural
  `n` of at least 1 (`.nat n` or a string of one) is `n` spaces.
- **With no argument** each asks for one with a prompt whose continuation
  is the command itself, as `switch-buffer` asks for a buffer
  (`Buffers.lean`); where the prompt is refused it says so (`notAsking`).
- **What it cannot read** it says (`notTabWidth`, `notIndentUnit`) and
  sets nothing.

Each message is a function here, and the checks compare the echo area with
that function, never with a sentence. The names are registered in
`Buffers/Compiled.lean`.

Pinned by `BuffersTest.indentationChecks`, on the models.
-/

namespace Editor.Buffers

/-- The name the tab width command is registered under. -/
def setTabWidthName : String :=
  "set-tab-width"

/-- The name the indent unit command is registered under. -/
def setIndentUnitName : String :=
  "set-indent-unit"

/-- The label of the prompt `set-tab-width` asks with. -/
def tabWidthPrompt : String :=
  "Tab width: "

/-- The label of the prompt `set-indent-unit` asks with. -/
def indentUnitPrompt : String :=
  "Indent unit (tab or a number of spaces): "

/-- What the echo area says when `set-tab-width` was handed `text`, which
is no tab width. -/
def notTabWidth (text : String) : String :=
  s!"{setTabWidthName}: {text} is not a tab width of at least 1"

/-- What the echo area says when `set-indent-unit` was handed `text`,
which is no indent unit. -/
def notIndentUnit (text : String) : String :=
  s!"{setIndentUnitName}: {text} is neither tab nor a number of spaces of at least 1"

/-- What the echo area says when the tab width of the buffer called `name`
was set to `columns`. -/
def tabWidthSet (name : String) (columns : Nat) : String :=
  s!"{setTabWidthName}: {name} draws a tab to the next multiple of {columns} columns"

/-- What the echo area says when the indent unit of the buffer called
`name` was set to `unit`. -/
def indentUnitSet (name : String) (unit : Language.IndentUnit) : String :=
  let said :=
    match unit with
    | .tab => "a tab"
    | .spaces count => s!"{count} spaces"
  s!"{setIndentUnitName}: {name} indents by {said}"

/-- What the echo area says when the command called `command` was called
with nothing and could not ask: the refusal's own sentence, after the
command's name. -/
def notAskingFor (command : String) (refusal : PromptRefusal) : String :=
  s!"{command}: {refusal.describe}"

/-- A natural of at least 1 that `argument` is: a natural, or a string of
one. -/
def positive? : Argument → Option Nat
  | .nat count => if count ≥ 1 then some count else none
  | .str text => text.toNat?.bind fun count => if count ≥ 1 then some count else none
  | _ => none

/-- An indent unit `argument` is: the string `tab`, or a natural of at
least 1 as spaces (`positive?`). -/
def indentUnit? (argument : Argument) : Option Language.IndentUnit :=
  match argument with
  | .str text => if text == "tab" then some .tab else (positive? argument).map .spaces
  | _ => (positive? argument).map .spaces

/-- How `argument` is said in a refusal: a string as itself, anything
else as Lean writes it. -/
def said : Argument → String
  | .str text => text
  | .nat count => toString count
  | .int value => toString value
  | .bool value => toString value

/-- Sets the setting `change` makes of the call's buffer's own indentation,
keeping the other, and says `done` with the buffer's name. -/
def changeIndentation (call : Call)
    (change : Language.Indentation.Override → Language.Indentation.Override)
    (done : String → String) : EditorM Unit := do
  let buffer := call.target.buffer
  if let .ok ()← call.target.window.buffer.setIndentation (change buffer.indentation) then
    message (done buffer.name)

/-- The command `set-tab-width` ("set-tab-width", in the module docs): its
first argument as the call's buffer's own tab width; with none it asks,
with itself as the continuation. -/
def setTabWidthCommand (call : Call) : EditorM Unit := do
  match call.arguments with
  | argument :: _ =>
    match positive? argument with
    | some columns =>
      changeIndentation call ({ · with tabWidth := some columns }) (tabWidthSet · columns)
    | none =>
      message (notTabWidth (said argument))
  | [] =>
    if let .error refusal← prompt tabWidthPrompt { command := setTabWidthName } then
      message (notAskingFor setTabWidthName refusal)

/-- The command `set-indent-unit` ("set-indent-unit", in the module docs):
its first argument as the call's buffer's own indent unit; with none it
asks, with itself as the continuation. -/
def setIndentUnitCommand (call : Call) : EditorM Unit := do
  match call.arguments with
  | argument :: _ =>
    match indentUnit? argument with
    | some unit =>
      changeIndentation call ({ · with unit := some unit }) (indentUnitSet · unit)
    | none =>
      message (notIndentUnit (said argument))
  | [] =>
    if let .error refusal← prompt indentUnitPrompt { command := setIndentUnitName } then
      message (notAskingFor setIndentUnitName refusal)

end Editor.Buffers
