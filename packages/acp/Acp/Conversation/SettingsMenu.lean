import Acp.Conversation.Settings
import TransientApi

/-!
# The settings menu: the transient `agent-settings`

The conversation's menu of its session's settings
(`docs/design/agent-hosting.md`, "The settings transient, as built"), pure:
transient data, what its provider computes when it opens, and the orders
its suffix sends. It has no drawing or key-handling code of its own; the
transient implementation draws it and takes its keys.

- **The declared transient** (`transient`): `agent-settings`, titled
  `Agent settings`. Its group `Settings` holds three choices, in this
  order: the model (`m`, `--model=`, read with completion), the effort
  (`e`, `--effort=`, as the implementation's threshold says) and the mode
  (`M`, `--mode=`, by cycling). Its group `Apply` holds one suffix, `s`,
  which runs `agent-settings-apply`. As declared, no choice has
  candidates.
- **The rows** (`rows`) of a conversation, in that order: the first
  setting of kind `model` that offers choices, the same of kind `effort`,
  and of kind `mode`; with no setting of kind `mode`, the session's own
  modes, the current one the conversation's mode, which are set with
  `setMode` where every other row's value is set with `setConfigOption`. A
  kind the session does not offer has no row; a setting of kind `other`, or
  one that is on or off, which offers no choices, never has one. A
  conversation that has ended, or whose session is not open, has none.
- **What the provider computes** (`provided`): the declared transient with
  the infix of each row kept, every other dropped, the suffix kept whatever
  the rows. A kept infix is described by the setting's name (`Mode` for
  the modes), offers the choices' ids as its candidates, in the agent's
  order, labelled by their names, and shows the current value's name while
  it is unset (`placeholder`, `Settings.currentName`), so a row cycled back
  to unset, which leaves the setting alone, still says what the session is
  on. Each row opens on its current value (`Provided.initial`), when that
  value is one of its choices; one that is not leaves the row unset, its
  id the placeholder.
- **The effort follows the model.** With both rows, and the current model
  one of the model's choices, the effort row applies only while the model
  row is set to the current model, drawn inactive otherwise: the agent
  offers the current model's effort levels, so a run that changes the
  model hands no effort, and one run never sends a model with an effort of
  the old model's list.
- **The orders** (`orders`) the suffix sends of the arguments it is
  handed: one a row handed a value that differs from the row's current
  value, in row order. A row handed nothing, unset or not applying, sends
  nothing, nor does one handed its current value.

Pinned by `AcpTest.settingsMenuChecks`.
-/

namespace Acp.Conversation.SettingsMenu

open Editor
open AgentsApi
open TransientApi

/-- The transient's name, the command its localleader key runs. -/
def name : String :=
  "agent-settings"

/-- The name of its suffix's command, which sends what changed. -/
def applyName : String :=
  "agent-settings-apply"

/-- The model's argument. -/
def modelArgument : String :=
  "--model="

/-- The effort's argument. -/
def effortArgument : String :=
  "--effort="

/-- The mode's argument. -/
def modeArgument : String :=
  "--mode="

/-- The transient as declared (the module docs). -/
def transient : Transient :=
  { name
    title := "Agent settings"
    groups :=
      #[{ title := "Settings"
          infixes :=
            #[{ key := "m", description := "Model", argument := modelArgument, kind := .choice
                pick := .complete },
              { key := "e", description := "Effort", argument := effortArgument, kind := .choice
                pick := .auto },
              { key := "M", description := "Mode", argument := modeArgument, kind := .choice
                pick := .cycle }] },
        { title := "Apply"
          suffixes :=
            #[{ key := "s", description := "set what changed", command := applyName }] }] }

/-- One row of the menu: a setting of the session's, or its modes. -/
structure Row where
  /-- The argument of the infix that shows it. -/
  argument : String
  /-- The setting's id; the mode's for the modes. -/
  id : String
  /-- The setting's name, `Mode` for the modes. -/
  name : String
  /-- The id of its current value. -/
  current : String
  /-- The values it offers, in the agent's order. -/
  choices : Array SettingChoice
  /-- Whether its value is set with `setMode`, for the session's own
  modes, rather than `setConfigOption`. -/
  bySetMode : Bool := false
  deriving DecidableEq, Repr

/-- The row of the setting `setting`, shown by the infix of `argument`. -/
def Row.ofSetting (argument : String) (setting : Setting) : Row :=
  { argument, id := setting.id, name := setting.name, current := setting.value
    choices := setting.choices }

/-- The name of `row`'s current value: its choice's, or the value's id. -/
def Row.currentName (row : Row) : String :=
  ((row.choices.find? (·.id == row.current)).map (·.name)).getD row.current

/-- Whether `row`'s current value is one of its choices. -/
def Row.currentOffered (row : Row) : Bool :=
  row.choices.any (·.id == row.current)

/-- The order that sets `row` to `value`. -/
def Row.order (row : Row) (value : String) : Order :=
  if row.bySetMode then .setMode value else .setConfigOption row.id value

/-- The rows of `conversation` (the module docs): model, effort and mode, of
those the session offers. -/
def rows (conversation : Conversation) : Array Row :=
  if conversation.ended.isSome || conversation.session.isNone then #[]
  else
    let offered := Settings.offered conversation.settings
    let ofKind (kind : SettingKind) (argument : String) : Option Row :=
      (Settings.ofKind? offered kind).map (Row.ofSetting argument)
    let mode :=
      (ofKind .mode modeArgument).orElse fun _ =>
        if conversation.modes.isEmpty then none
        else
          some
            { argument := modeArgument, id := "mode", name := "Mode"
              current := conversation.mode.getD ""
              choices := conversation.modes.map fun mode => { id := mode.id, name := mode.name }
              bySetMode := true }
    #[ofKind .model modelArgument, ofKind .effort effortArgument, mode].filterMap id

/-- `declared` filled in from `row` (the module docs). -/
def fill (declared : Infix) (row : Row) : Infix :=
  { declared with
    description := row.name
    candidates := row.choices.map (·.id)
    labels := row.choices.map fun choice => { value := choice.id, text := choice.name }
    placeholder := if row.currentName.isEmpty then none else some row.currentName }

/-- The help of the effort row while it follows the model. -/
def effortHelp : String :=
  "The levels the current model offers: change the model and run, then set the effort."

/-- What the provider computes of `conversation?`, the conversation of the
origin's buffer if it has one, over `t`, the transient as declared (the
module docs). -/
def provided (conversation? : Option Conversation) (t : Transient) : Provided :=
  let held := (conversation?.map rows).getD #[]
  let rowOf (declared : Infix) : Option Row := held.find? (·.argument == declared.argument)
  let modelKey := (t.infixes.find? (·.argument == modelArgument)).map (·.key)
  let modelRow := held.find? (·.argument == modelArgument)
  let effortCondition : Option Condition :=
    match modelKey, modelRow with
    | some key, some row =>
      if row.currentOffered then some { key, test := .equals row.current, unmet := .inactive }
      else none
    | _, _ => none
  let kept (declared : Infix) : Option Infix :=
    (rowOf declared).map fun row =>
      let filled := fill declared row
      if declared.argument == effortArgument && effortCondition.isSome then
        { filled with
          condition := effortCondition, help := some effortHelp }
      else filled
  let groups := t.groups.map fun group => { group with infixes := group.infixes.filterMap kept }
  let shown := { t with groups }
  let initial :=
    shown.infixes.filterMap fun declared =>
      (rowOf declared).bind fun row =>
        if row.currentOffered then some (declared.argument ++ row.current) else none
  { transient := shown, initial := { arguments := initial } }

/-- The value `chosen` hands for `argument`, if any. -/
def valueOf? (chosen : Chosen) (argument : String) : Option String :=
  (chosen.arguments.find? (·.startsWith argument)).map fun given =>
    (given.drop argument.length).toString

/-- The orders the suffix sends for `conversation` of the arguments it is
handed, `chosen` (the module docs). -/
def orders (conversation : Conversation) (chosen : Chosen) : Array Order :=
  (rows conversation).filterMap fun row =>
    match valueOf? chosen row.argument with
    | some value => if value.isEmpty || value == row.current then none else some (row.order value)
    | none => none

end Acp.Conversation.SettingsMenu
