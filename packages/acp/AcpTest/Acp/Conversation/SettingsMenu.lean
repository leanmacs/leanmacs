import Acp.ClaudeCode
import Acp.Conversation.SettingsMenu
import AcpTest.Check
import AgentsApiTest.Fake

/-!
# Model tests: `Acp/Conversation/SettingsMenu.lean`

`settingsMenuChecks`: the transient `agent-settings` as declared, well
formed, its rows and keys; what its provider computes of a conversation:
the model, effort and mode rows of the session's settings, in that order,
each a choice of the setting's choices, labelled by name, its placeholder
the current value's name and its initial value the current one; only the
rows of the kinds the session offers, the mode from the session's own
modes when no setting offers it, none of a setting of another kind, one on
or off, or a second of a kind, and none at all with no conversation, a
session not open or an ended one; a current value none of the choices
names left unset, its id the placeholder; the effort row inactive once the
model row is changed, and not handed on; the mode row the setting's, sent
as a set of it, when the session offers both a setting of kind mode and
its own modes; what the menu opened with, each row's argument and value,
and its tree; and the orders the suffix sends: one for each row handed a
value that differs from the value it opened with, in row order, a set of
the setting, or of the mode for the modes' row, none for a row the agent
moved since the opening and the user left alone, and none for the
session's current value. Each
conversation is built in code from `agents-api`'s fake's settings and
modes. The test driver's root, `AcpTest/Model.lean`, runs them.
-/

namespace AcpTest

open Editor
open AgentsApi
open AgentsApiTest
open TransientApi
open Acp.Conversation.SettingsMenu

/-- A conversation in `/work/example` whose session opened with `settings`,
the modes `modes` and the mode `mode`. -/
def menuOpened (settings : Array Setting) (modes : Array AgentsApi.Mode := #[])
    (mode : Option String := none) : Acp.Conversation :=
  ({ number := 1, agent := Acp.defaultAgent, location := .local "/work/example",
     buffer := some 3 } :
        Acp.Conversation).opened
    { session := 1, sessionId := Contract.sessionId, settings, modes, mode }

/-- What the provider computes of `conversation`, over the declared
transient. -/
def providedOf (conversation : Option Acp.Conversation) : Provided :=
  provided conversation transient

/-- The keys of a transient's infixes, in order. -/
def infixKeys (t : Transient) : Array String :=
  t.infixes.map (·.key)

/-- The arguments of `chosen`. -/
def argumentsOf (chosen : Chosen) : Array String :=
  chosen.arguments

/-- What a suffix's call hands, as `Chosen.optionValue?` reads it: the
value of each argument of `pairs`. -/
def handed (pairs : List (String × String)) (argument : String) : Option String :=
  pairs.lookup argument

/-- The index of the infix of key `key` in `t`, 0 when it has none. -/
def infixIndex (t : Transient) (key : String) : Nat :=
  (t.infixes.findIdx? (·.key == key)).getD 0

/-- The checks of `Acp/Conversation/SettingsMenu.lean`. -/
def settingsMenuChecks : List Check :=
  let opened := menuOpened Fake.openingSettings
  [{  name :=
        "agent-settings is well formed: a group Settings of the choices m (model, by completion), e (effort, by the implementation's threshold) and M (mode, by cycling), then a group Apply whose s runs agent-settings-apply"
      run := do
        let infixes := transient.infixes
        let suffixes := transient.suffixes
        saw
            (transient.problem? == none && transient.name == name && name == "agent-settings" &&
              applyName == "agent-settings-apply" &&
              transient.title == "Agent settings" &&
              transient.groups.map (·.title) == #["Settings", "Apply"] &&
              infixKeys transient == #["m", "e", "M"] &&
              infixes.map (·.argument) == #[modelArgument, effortArgument, modeArgument] &&
              infixes.all (·.kind == .choice) &&
              infixes.map (·.pick) == #[.complete, .auto, .cycle] &&
              infixes.all (·.candidates.isEmpty) &&
              suffixes.map (fun suffix => (suffix.key, suffix.command)) == #[("s", applyName)])
            s!"{repr transient}" },
    { name :=
        "over a session's model, effort and mode settings the menu keeps m, e and M in that order, named as the settings, each offering the choices' ids labelled by their names, showing the current value's name and opening on the current value"
      run := do
        let computed := providedOf (some opened)
        let t := computed.transient
        let infixes := t.infixes
        let labels :=
          infixes.map fun declared => declared.labels.map fun label => (label.value, label.text)
        let initial := argumentsOf computed.initial
        let shown :=
          infixes.filterMap fun declared =>
            (initial.find? (·.startsWith declared.argument)).bind fun given =>
              declared.label? (given.drop declared.argument.length).toString
        saw
            (t.problem? == none && infixKeys t == #["m", "e", "M"] &&
              infixes.map (·.description) == #["Model", "Effort", "Mode"] &&
              infixes.map (·.candidates) ==
                #[#["model-large", "model-small", "model-plain"], #["low", "medium", "high", "max"],
                  #["default", "auto"]] &&
              labels[0]? ==
                some
                  #[("model-large", "Large"), ("model-small", "Small"), ("model-plain", "Plain")] &&
              infixes.map (·.placeholder) == #[some "Large", some "High", some "Auto"] &&
              initial == #["--model=model-large", "--effort=high", "--mode=auto"] &&
              shown == #["Large", "High", "Auto"] &&
              t.suffixes.map (·.command) == #[applyName])
            s!"{repr computed}" },
    { name :=
        "only the rows of the kinds the session offers: m and M once the effort is gone, M alone from the session's own modes with no settings, and none, the suffix kept, with nothing offered, no conversation, a session not open or an ended conversation"
      run := do
        let plain := (providedOf (some (menuOpened Fake.plainSettings))).transient
        let fromModes := providedOf (some (menuOpened #[] Contract.modes (some "mode-auto")))
        let nothing := (providedOf (some (menuOpened #[]))).transient
        let noConversation := (providedOf none).transient
        let unopened : Acp.Conversation :=
          { number := 2, agent := Acp.defaultAgent, location := .local "/work/example"
            settings := Fake.openingSettings }
        let notOpen := (providedOf (some unopened)).transient
        let ended := (providedOf (some (opened.apply (.ended (.exited 0))))).transient
        let empties := [nothing, noConversation, notOpen, ended]
        saw
            (infixKeys plain == #["m", "M"] && infixKeys fromModes.transient == #["M"] &&
              fromModes.transient.infixes.map (·.candidates) == #[#["mode-ask", "mode-auto"]] &&
              fromModes.transient.infixes.map (·.description) == #["Mode"] &&
              fromModes.transient.infixes.map (·.placeholder) == #[some "Auto"] &&
              argumentsOf fromModes.initial == #["--mode=mode-auto"] &&
              empties.all fun t =>
                t.infixes.isEmpty && t.suffixes.map (·.command) == #[applyName] &&
                  t.problem? == none)
            s!"plain {infixKeys plain}; modes {repr fromModes}; empties {empties.map infixKeys}" },
    { name :=
        "a setting of another kind and one that is on or off give no row, and only the first setting of a kind does"
      run := do
        let settings : Array Setting :=
          #[{ id := "fast", name := "Fast mode", kind := .other, value := "on"
              choices := #[{ id := "on", name := "On" }, { id := "off", name := "Off" }] },
            { id := "thinking", name := "Thinking", kind := .effort, value := "true" },
            { id := "model", name := "Model", kind := .model, value := "model-large"
              choices := Fake.modelChoices },
            { id := "model-2", name := "Second model", kind := .model, value := "other"
              choices := #[{ id := "other", name := "Other" }] }]
        let t := (providedOf (some (menuOpened settings))).transient
        saw
            (infixKeys t == #["m"] && t.infixes.map (·.description) == #["Model"] &&
              t.infixes.map (·.candidates) == #[#["model-large", "model-small", "model-plain"]])
            s!"{repr t}" },
    { name :=
        "a current value none of a row's choices names leaves the row unset, its id the placeholder"
      run := do
        let odd :=
          Fake.openingSettings.map fun setting =>
            if setting.kind == .model then { setting with value := "model-new" } else setting
        let computed := providedOf (some (menuOpened odd))
        saw
            (argumentsOf computed.initial == #["--effort=high", "--mode=auto"] &&
              (computed.transient.infixes[0]?.bind (·.placeholder)) == some "model-new" &&
              computed.transient.problem? == none)
            s!"{repr computed}" },
    { name :=
        "the effort row applies only while the model row is the session's model, drawn inactive otherwise, so a changed model leaves the effort out of what the suffix is handed"
      run := do
        let computed := providedOf (some opened)
        let t := computed.transient
        let condition := t.infixes[1]?.bind (·.condition)
        let changed := computed.initial.set t (infixIndex t "m") "model-small"
        saw
            (condition == some { key := "m", test := .equals "model-large", unmet := .inactive } &&
              t.applying computed.initial == #[true, true, true] &&
              t.applying changed == #[true, false, true] &&
              t.infixShown changed 1 &&
              argumentsOf (changed.handed t) == #["--model=model-small", "--mode=auto"] &&
              (t.infixes[1]?.bind (·.help)).isSome)
            s!"{repr condition}; {repr (changed.handed t)}" },
    { name :=
        "the suffix sends one order a row handed a value that differs from the session's, in row order: none for the opening values, no arguments or rows unset, one set of the model for the model alone, the model then the mode for both, and a set of the mode for the session's own modes"
      run := do
        let modesOnly := menuOpened #[] Contract.modes (some "mode-auto")
        let send (conversation : Acp.Conversation) (pairs : List (String × String)) :=
          orders conversation (opening conversation).values (handed pairs)
        let initial :=
          send opened
            [(modelArgument, "model-large"), (effortArgument, "high"), (modeArgument, "auto")]
        let none := send opened []
        let modelAlone := send opened [(modelArgument, "model-small"), (modeArgument, "auto")]
        let both := send opened [(modelArgument, "model-small"), (modeArgument, "default")]
        let setMode := send modesOnly [(modeArgument, "mode-ask")]
        let unchangedMode := send modesOnly [(modeArgument, "mode-auto")]
        saw
            (initial.isEmpty && none.isEmpty &&
              modelAlone == #[.setConfigOption "model" "model-small"] &&
              both ==
                #[.setConfigOption "model" "model-small", .setConfigOption "mode" "default"] &&
              setMode == #[.setMode "mode-ask"] &&
              unchangedMode.isEmpty)
            s!"initial {repr initial}; model {repr modelAlone}; both {repr both}; mode {repr setMode}" },
    { name :=
        "with both a setting of kind mode and the session's own modes, the mode row is the setting's: its choices offered, and a changed mode sent as a set of the setting, never setMode"
      run := do
        let both := menuOpened Fake.openingSettings Contract.modes (some "mode-auto")
        let t := (providedOf (some both)).transient
        let mode := t.infixes.find? (·.argument == modeArgument)
        let sent := orders both (opening both).values (handed [(modeArgument, "default")])
        saw
            ((mode.map (·.candidates)) == some #["default", "auto"] &&
              sent == #[.setConfigOption "mode" "default"])
            s!"mode {repr mode}; sent {repr sent}" },
    { name :=
        "the opening records each row's argument and the value it opened with, in row order, and none of a conversation with no rows; it survives its tree"
      run := do
        let recorded := opening opened
        let empty := opening (menuOpened #[])
        saw
            (recorded.number == opened.number &&
              recorded.values ==
                #[(modelArgument, "model-large"), (effortArgument, "high"),
                  (modeArgument, "auto")] &&
              empty.values.isEmpty &&
              Opening.decode recorded.encode == some recorded &&
              Opening.decode (.nat 1) == none)
            s!"{repr recorded}" },
    { name :=
        "the suffix compares each handed value with the value its row opened with, not the session's now: a row handed its opening value sends nothing though the agent moved it since, one handed a new value is sent, one handed the session's new value sends nothing, and with no opening recorded the session's value stands in"
      run := do
        let moved :=
          opened.apply
            (.settings
              (Fake.openingSettings.map fun setting =>
                if setting.id == "mode" then Fake.modeSetting "default" else setting))
        let recorded := (opening opened).values
        let untouched :=
          orders moved recorded (handed [(modelArgument, "model-small"), (modeArgument, "auto")])
        let toNow := orders moved recorded (handed [(modeArgument, "default")])
        let unrecorded := orders moved #[] (handed [(modeArgument, "auto")])
        saw
            (untouched == #[.setConfigOption "model" "model-small"] && toNow.isEmpty &&
              unrecorded == #[.setConfigOption "mode" "auto"])
            s!"untouched {repr untouched}; to now {repr toNow}; unrecorded {repr unrecorded}" }]

end AcpTest
