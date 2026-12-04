import Acp.ClaudeCode
import Acp.Conversation.Settings
import AcpTest.Check
import AgentsApiTest.Fake
import Editor.Test.Config

/-!
# Model tests: `Acp/Conversation/Settings.lean`

`agentSettingsChecks`: a conversation's readout of its model and effort,
by name, and the mode-line segment `agent-settings` that draws it from the
buffer's value: after the opening, after a settings event, after one with
no effort, a value none of a setting's choices names, and none for a
buffer with no value, a conversation that has ended or has no session; the
readout's tree read back; and the candidates `agent-set-option` offers, a
setting's choices and how a typed value is resolved; and a refused set of
a setting or of the mode said under the command that sent it. The test
driver's
root, `AcpTest/Model.lean`, runs them.
-/

namespace AcpTest

open Editor
open Editor.Test
open AgentsApi
open AgentsApiTest
open Acp.Conversation.Settings

/-- A conversation in `/work/example` whose session opened with
`settings`. -/
def settingsOpened (settings : Array Setting) : Acp.Conversation :=
  ({ number := 1, agent := Acp.defaultAgent, location := .local "/work/example",
     buffer := some 3 } :
        Acp.Conversation).opened
    { session := 1, sessionId := Contract.sessionId, settings }

/-- The texts and faces of the segment's fields in a window on a buffer
that holds `locals`. -/
def segmentTexts (locals : Array (String × Value)) : Array (String × String) :=
  (segment.fields (loopContext { loopLean with locals })).map fun field =>
    (field.text, field.face.name)

/-- The texts and faces of the segment's fields for a buffer that holds
`conversation`'s readout. -/
def readoutTexts (conversation : Acp.Conversation) : Array (String × String) :=
  segmentTexts #[(localName, (readout conversation).encode)]

/-- The candidates' texts, labels and annotations. -/
def candidateFields (candidates : Array Completion.Candidate) :
    Array (String × Option String × Option String) :=
  candidates.map fun candidate => (candidate.text, candidate.label, candidate.annotation)

/-- The checks of `Acp/Conversation/Settings.lean`. -/
def agentSettingsChecks : List Check :=
  let opened := settingsOpened Fake.openingSettings
  let secondary := "mode-line.secondary"
  [{  name :=
        "a conversation opened with a model and an effort reads Large and High, and the segment draws Large and High effort in mode-line.secondary"
      run := do
        let fields := readoutTexts opened
        saw
            (readout opened == { model := some "Large", effort := some "High" } &&
              segment.name == "agent-settings" &&
              localName == "agent-settings" &&
              fields == #[("Large", secondary), ("High effort", secondary)])
            s!"{repr (readout opened)} {fields}" },
    { name :=
        "after a settings event the segment draws the new model and effort, Small and Medium effort"
      run := do
        let fields := readoutTexts (opened.apply (.settings Fake.switchedSettings))
        saw (fields == #[("Small", secondary), ("Medium effort", secondary)]) s!"{fields}" },
    { name :=
        "after a settings event whose list has no effort the segment draws the model alone, and the effort field is gone"
      run := do
        let switched := opened.apply (.settings Fake.plainSettings)
        let fields := readoutTexts switched
        saw (fields == #[("Plain", secondary)] && (readout switched).effort.isNone) s!"{fields}" },
    { name :=
        "a buffer with no agent-settings value gives no field, and a conversation that has ended or has no session reads empty, which encodes to null and gives no field"
      run := do
        let ended := opened.apply (.ended (.exited 0))
        let unopened : Acp.Conversation :=
          { number := 2, agent := Acp.defaultAgent, location := .local "/work/example"
            settings := Fake.openingSettings }
        saw
            ((segmentTexts #[]).isEmpty && readout ended == {} && readout unopened == {} &&
              (readout ended).encode == .null &&
              (readoutTexts ended).isEmpty &&
              (readoutTexts unopened).isEmpty)
            s!"{repr (readout ended)} {repr (readout unopened)}" },
    { name := "a model whose value is none of its choices is shown by its value's id"
      run := do
        let odd :=
          opened.apply
            (.settings
              (Fake.openingSettings.map fun setting =>
                if setting.kind == .model then { setting with value := "model-new" } else setting))
        let fields := readoutTexts odd
        saw (fields == #[("model-new", secondary), ("High effort", secondary)]) s!"{fields}" },
    { name := "a readout's tree is read back as it was written, and a tree of another shape is none"
      run := do
        let readouts : List Readout :=
          [{}, { model := some "Large" }, { effort := some "High" },
            { model := some "Large", effort := some "High" }]
        saw
            (readouts.all (fun readout => Readout.decode readout.encode == some readout) &&
              (Readout.decode (.str "Large")).isNone &&
              (Readout.decode (.list [])).isNone)
            s!"{readouts.map fun readout => repr (Readout.decode readout.encode)}" },
    { name :=
        "the settings offered are those with choices, in the agent's order, each by its id, labelled by its name and annotated with its current value's name; one on or off is left out"
      run := do
        let offered := candidateFields (settingCandidates Fake.openingSettings)
        saw
            (offered ==
              #[("model", some "Model", some "Large"), ("effort", some "Effort", some "High"),
                ("mode", some "Mode", some "Auto")])
            s!"{offered}" },
    { name :=
        "a setting's choices are offered by id, labelled by name, the current one annotated current"
      run := do
        let some mode := Fake.openingSettings.find? (·.id == "mode")
          | saw false "no mode setting"
        let offered := candidateFields (choiceCandidates mode)
        saw (offered == #[("default", some "Manual", none), ("auto", some "Auto", some "current")])
            s!"{offered}" },
    { name :=
        "a typed value is sent as a choice's id, a choice's name as that choice's id, and any other text as typed"
      run := do
        let some model := Fake.openingSettings.find? (·.id == "model")
          | saw false "no model setting"
        let resolved := ["model-small", "Small", "opus"].map (resolveValue model)
        saw (resolved == ["model-small", "model-small", "opus"]) s!"{resolved}" },
    { name :=
        "a refused set of a setting is said under the command that sent it, a refused set of the mode too, and an order answered, or a refused order of another kind, is not said here"
      run := do
        let refusal : Refusal := .service (.refused "no such value")
        let sender := "agent-settings-apply"
        let option := refused? sender (.setConfigOption "model" "model-none") (.error refusal)
        let mode := refused? sender (.setMode "mode-none") (.error refusal)
        let other :=
          refused? "agent-set-option" (.setConfigOption "model" "model-none") (.error refusal)
        let answered := refused? sender (.setMode "mode-ask") (.ok {})
        let prompt := refused? sender (.prompt "hello") (.error refusal)
        saw
            (option == some "agent-settings-apply: refused: no such value" &&
              mode == some "agent-settings-apply: refused: no such value" &&
              other == some "agent-set-option: refused: no such value" &&
              answered.isNone &&
              prompt.isNone)
            s!"option {option}; mode {mode}; other {other}; answered {answered}; prompt {prompt}" }]

end AcpTest
