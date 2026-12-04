import Acp.Conversation.State
import Editor.ModeLine
import Editor.Value

/-!
# The agent's settings: the readout, the segment and the candidates

What a conversation shows and offers of its session's settings
(`docs/design/agent-hosting.md`, "Setting one, and the mode line, as
built"), pure:

- **The readout** (`readout`): the current model's name and the current
  effort's, each the name of the current choice of the first setting of
  its kind (`model`, `effort`), or the value's id when the value is none of
  the setting's choices. A part is none when the session does not offer
  that kind, and both are none once the conversation has ended or has no
  session. It is kept on the conversation's buffer as the value
  `agent-settings` (`localName`), written by `acp` whenever it changes, and
  `.null` when both parts are none (`Readout.encode`).
- **The segment `agent-settings`** (`segment`): in a buffer whose value
  `agent-settings` holds a readout, the model's name (`Large`), then
  `<effort> effort` (`High effort`), each a field in `mode-line.secondary`;
  a missing part gives no field, and a buffer with no readout gives none.
  The core's default listing names it on the right, after
  `language-server` (`ModeLine.Order.standard`).
- **What `agent-set-option` offers** (`settingCandidates`,
  `choiceCandidates`): the settings that offer choices, in the agent's
  order, each by its id, labelled by its name and annotated with its
  current value's name; a setting that is on or off, which offers none, is
  left out, since the client sends every value as a choice's id. Then one
  setting's choices, by id, labelled by name, the current one annotated
  `current`.
- **What a typed value sends** (`resolveValue`): a choice's id as it is, a
  choice's name as that choice's id, and any other text as typed, since the
  agent may take aliases its list does not name; the agent decides, and the
  readout follows its answer.
- **What a refused set says** (`refused?`): a set of a setting
  (`setConfigOption`) or of the mode (`setMode`) the agent refused is said
  in the echo area under the name of the command that sent it,
  `<command>: <the refusal>`: `agent-set-option`'s or
  `agent-settings-apply`'s. An order answered, or of another kind, is not
  said here.

Pinned by `AcpTest.agentSettingsChecks`.
-/

namespace Acp.Conversation.Settings

open Editor
open AgentsApi

/-- The name of the buffer value that holds a conversation's readout. -/
def localName : String :=
  "agent-settings"

/-- The name of the mode-line segment that draws it. -/
def segmentName : String :=
  "agent-settings"

/-- The name of the current value of `setting`: its choice's, or the value's
id when it is none of its choices. -/
def currentName (setting : Setting) : String :=
  ((setting.choices.find? (·.id == setting.value)).map (·.name)).getD setting.value

/-- Whether `value` is the id of one of `setting`'s choices. -/
def offers (setting : Setting) (value : String) : Bool :=
  setting.choices.any (·.id == value)

/-- The first of `settings` of `kind`. -/
def ofKind? (settings : Array Setting) (kind : SettingKind) : Option Setting :=
  settings.find? (·.kind == kind)

/-- A conversation's model and effort, by name. -/
structure Readout where
  /-- The current model's name. -/
  model : Option String := none
  /-- The current effort's name. -/
  effort : Option String := none
  deriving DecidableEq, Repr, Inhabited

/-- What `conversation` reads (the module docs). -/
def readout (conversation : Conversation) : Readout :=
  if conversation.ended.isSome || conversation.session.isNone then {}
  else
    { model := (ofKind? conversation.settings .model).map currentName
      effort := (ofKind? conversation.settings .effort).map currentName }

/-- A readout as a tree: null when both parts are none. -/
def Readout.encode (readout : Readout) : Value :=
  if readout.model.isNone && readout.effort.isNone then .null
  else
    .record
      [("model", Conversation.optional .str readout.model),
        ("effort", Conversation.optional .str readout.effort)]

/-- The text a tree is, if it is one. -/
private def text? : Value → Option String
  | .str text => some text
  | _ => none

/-- The readout a tree is (`Readout.encode`), if it is one: null is the
empty one. -/
def Readout.decode : Value → Option Readout
  | .null => some {}
  | .record fields => do
    let model ← Conversation.optional? text? (Conversation.field fields "model")
    let effort ← Conversation.optional? text? (Conversation.field fields "effort")
    return { model, effort }
  | _ => none

/-- The fields of `agent-settings` for `context` (the module docs). -/
def fields (context : ModeLine.Context) : Array StatusField :=
  match (context.buffer.locals.find? (·.1 == localName)).bind (Readout.decode ·.2) with
  | some readout =>
    (readout.model.map fun model => #[ModeLine.field model ModeLine.secondaryFace]).getD #[] ++
      (readout.effort.map fun effort =>
            #[ModeLine.field s!"{effort} effort" ModeLine.secondaryFace]).getD
        #[]
  | none => #[]

/-- The segment `agent-settings`. -/
def segment : Segment :=
  { name := segmentName, fields }

/-- The settings `agent-set-option` offers: those with choices, in the
agent's order. -/
def offered (settings : Array Setting) : Array Setting :=
  settings.filter (!·.choices.isEmpty)

/-- The setting of `settings` that `agent-set-option` offers under `id`. -/
def setting? (settings : Array Setting) (id : String) : Option Setting :=
  (offered settings).find? (·.id == id)

/-- The candidates of the settings `agent-set-option` offers (the module
docs). -/
def settingCandidates (settings : Array Setting) : Array Completion.Candidate :=
  (offered settings).map fun setting =>
    { text := setting.id, label := some setting.name, annotation := some (currentName setting) }

/-- The candidates of `setting`'s choices (the module docs). -/
def choiceCandidates (setting : Setting) : Array Completion.Candidate :=
  setting.choices.map fun choice =>
    { text := choice.id, label := some choice.name
      annotation := if choice.id == setting.value then some "current" else none }

/-- The value `text` sends for `setting` (the module docs). -/
def resolveValue (setting : Setting) (text : String) : String :=
  if offers setting text then text
  else ((setting.choices.find? (·.name == text)).map (·.id)).getD text

/-- What the echo area says of `reply` to `order`, sent by the command
`sender` (the module docs): the refusal under `sender`'s name for a set of a
setting or of the mode, and none otherwise. -/
def refused? (sender : String) (order : Order) (reply : Except Refusal Sent) : Option String :=
  match order, reply with
  | .setConfigOption .., .error refusal => some s!"{sender}: {refusal.describe}"
  | .setMode _, .error refusal => some s!"{sender}: {refusal.describe}"
  | _, _ => none

end Acp.Conversation.Settings
