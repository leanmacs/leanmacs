import ConfigTest.Check
import ConfigTest.Editor.Evaluation.Contract
import Editor.Config.Evaluate
import Editor.Test.Models

/-!
# Config tests: `Editor/Config/Evaluate.lean`

The tests of the real evaluation adapter (`Editor/Config/Evaluate.lean`)
that are its own, not the port's contract: `evaluateChecks`, on an adapter
handed the environment of a config root that declares `fromConfig`, on the
base the checks share, and on adapters the evaluation source (`Real.source`)
installed into, with and without that root and a base. The root module
`ConfigTest` runs them; its module doc says what each shows.
-/

namespace ConfigTest

open Editor

/-- A fresh real adapter, handed the environment of a root that declares
`fromConfig`, and a slot started on it. -/
def evaluating (context : Context) : IO (Config.Evaluate.Real × Evaluation.Slot) := do
  let real ← Config.Evaluate.Real.new
  let base ← context.elaborator.base none #[]
  let elaborated ←
    context.elaborator.root base #[]
        { module := Config.rootModule, path := "init.lean", text := declaring #["fromConfig"] }
  let some (.root environment) := elaborated.handle
    | throw (IO.userError "the root declaring fromConfig did not elaborate")
  real.install 1 environment
  match ← real.handler .start with
  | .ok started =>
    return (real, started.slot)
  | .error reason =>
    throw (IO.userError s!"the start was refused: {reason}")

/-- The run of `input` on `slot` of `real`, or an error saying it was
refused. -/
def evaluated (real : Config.Evaluate.Real) (slot : Evaluation.Slot) (input : String) :
    IO Evaluation.Outcome := do
  match ← real.handler (.run slot input) with
  | .ok outcome =>
    return outcome
  | .error reason =>
    throw (IO.userError s!"the run of {input} was refused: {reason}")

/-- Each message of `outcome` as `<severity> <line>:<column> <text>`. -/
def shownMessages (outcome : Evaluation.Outcome) : Array String :=
  outcome.messages.map fun message =>
    let severity :=
      match message.severity with
      | .information => "information"
      | .warning => "warning"
      | .error => "error"
    s!"{severity} {message.line}:{message.column} {message.text}"

/-- What the program of `outcome` prints when run on the editor's models:
none when it has no program, and the refusal's words on the left when it is
refused. -/
def printedOf (outcome : Evaluation.Outcome) : Option (String ⊕ Option String) :=
  outcome.program.map fun program =>
    match (program.runModel Test.editorModel).1 with
    | .ok printed => .inr printed
    | .error refusal => .inl refusal.describe

/-- The generation `real` answers, or none when it refuses to. -/
def generationOf (real : Config.Evaluate.Real) : IO (Option Nat) := do
  match ← real.handler .generation with
  | .ok generation =>
    return some generation
  | .error _ =>
    return none

/-- The checks of the real evaluation adapter. -/
def evaluateChecks (context : Context) : List Check :=
  [{  name :=
        "#eval 1 + 1 is one information message 2 at 1:0, with no program, and its after slot is fresh"
      run := do
        let (real, slot) ← evaluating context
        let outcome ← evaluated real slot "#eval 1 + 1"
        saw
            (shownMessages outcome == #["information 1:0 2"] && outcome.program.isNone &&
              outcome.after != slot)
            s!"{shownMessages outcome}" },
    { name :=
        "#check and #print say what they say as information, and a name the config declares is visible"
      run := do
        let (real, slot) ← evaluating context
        let checked ← evaluated real slot "#check fromConfig"
        let printed ← evaluated real slot "#print fromConfig"
        saw
            (shownMessages checked == #["information 1:0 fromConfig : Nat"] &&
              printed.messages.size == 1 &&
              printed.messages.all (·.severity == .information))
            s!"{shownMessages checked}, {shownMessages printed}" },
    { name :=
        "a bare term of a type other than EditorM α is evaluated as #eval of it, with no program"
      run := do
        let (real, slot) ← evaluating context
        let outcome ← evaluated real slot "fromConfig + 2"
        saw (shownMessages outcome == #["information 1:0 2"] && outcome.program.isNone)
            s!"{shownMessages outcome}" },
    { name :=
        "a bare EditorM term's program prints its value with ToString, else Repr, and nothing for Unit, and keeps no environment"
      run := do
        let (real, slot) ← evaluating context
        let defined ← evaluated real slot "structure Point where\n  x : Nat\n  deriving Repr"
        let withString ← evaluated real defined.after "(pure 5 : Editor.EditorM Nat)"
        let withRepr ← evaluated real defined.after "(pure ⟨3⟩ : Editor.EditorM Point)"
        let unit ← evaluated real defined.after "(pure () : Editor.EditorM Unit)"
        saw
            (defined.messages.isEmpty && printedOf withString == some (.inr (some "5")) &&
              printedOf withRepr == some (.inr (some "{ x := 3 }")) &&
              printedOf unit == some (.inr none) &&
              withString.messages.isEmpty)
            s!"{shownMessages defined}, {repr (printedOf withString)}, {repr (printedOf withRepr)}, {repr (printedOf unit)}" },
    { name := "an EditorM program refused on the editor's models is refused with the editor's words"
      run := do
        let (real, slot) ← evaluating context
        let outcome ← evaluated real slot "(throw .noSuchText : Editor.EditorM Nat)"
        saw
            (match printedOf outcome with
            | some (.inl _) => true
            | _ => false)
            s!"{shownMessages outcome}, {repr (printedOf outcome)}" },
    { name :=
        "an EditorM term of a type with neither ToString nor Repr is an error at the term, with no program"
      run := do
        let (real, slot) ← evaluating context
        let outcome ← evaluated real slot "(pure id : Editor.EditorM (Nat → Nat))"
        saw
            (outcome.program.isNone && outcome.failed &&
              outcome.messages.all fun message => message.line == 1)
            s!"{shownMessages outcome}" },
    { name := "an error inside a bare term is at the input's own column"
      run := do
        let (real, slot) ← evaluating context
        let outcome ← evaluated real slot "Nat.succ \"x\""
        saw
            (outcome.failed &&
              outcome.messages.any fun message =>
                message.severity == .error && message.line == 1 && message.column == 9)
            s!"{shownMessages outcome}" },
    { name := "a type error on the input's second line is at that line and the string's column"
      run := do
        let (real, slot) ← evaluating context
        let outcome ← evaluated real slot "def ok := 1\ndef bad : Nat := \"x\""
        saw
            (outcome.failed &&
              outcome.messages.any fun message =>
                message.severity == .error && message.line == 2 && message.column == 17)
            s!"{shownMessages outcome}" },
    { name := "an open holds in the next input on the after slot"
      run := do
        let (real, slot) ← evaluating context
        let opened ← evaluated real slot "open Nat"
        let used ← evaluated real opened.after "#check succ"
        saw (opened.messages.isEmpty && !used.failed)
            s!"{shownMessages opened}, {shownMessages used}" },
    { name :=
        "an input that declares initialize is refused, and its after slot holds the slot's environment unchanged"
      run := do
        let (real, slot) ← evaluating context
        let outcome ←
          evaluated real slot "def before := 1\ninitialize counter : IO.Ref Nat ← IO.mkRef 0"
        let after ← evaluated real outcome.after "#check before"
        saw
            (outcome.failed && (shownMessages outcome).any (·.contains "initialize") &&
              after.failed)
            s!"{shownMessages outcome}, {shownMessages after}" },
    { name :=
        "an input that declares initialize is refused before any of it runs: an #eval that writes a file, before the initialize or after it, alone or under set_option … in, writes nothing, and the refusal is at the initialize's line"
      run := do
        let (real, slot) ← evaluating context
        IO.FS.withTempDir fun directory => do
            let writes (name : String) : String :=
              s!"#eval IO.FS.writeFile \"{(directory / name).toString}\" \"ran\""
            let plain ←
              evaluated real slot
                  s!"{writes "before"}\ninitialize counter : IO.Ref Nat ← IO.mkRef 0\n{writes "after"}"
            let nested ←
              evaluated real slot
                  s!"{writes "nestedBefore"}\nset_option pp.all true in\ninitialize nested : IO.Ref Nat ← IO.mkRef 0"
            let written ←
              ["before", "after", "nestedBefore"].filterM fun (name : String) =>
                  (directory / name).pathExists
            let refusedAt (outcome : Evaluation.Outcome) (line : Nat) : Bool :=
              outcome.failed &&
                outcome.messages.all fun message =>
                  message.severity == .error && message.line == line &&
                    message.text.contains "initialize"
            saw (written.isEmpty && refusedAt plain 2 && refusedAt nested 3)
                s!"written {written}, {shownMessages plain}, {shownMessages nested}" },
    { name :=
        "the source installs the base's environment when the files hold no root's handle, the root's when they do, each with its generation: on the base an editor name resolves and a name only the root declares does not"
      run := do
        let base ← context.elaborator.base none #[]
        let root : Config.SourceFile :=
          { module := Config.rootModule, path := "init.lean", text := declaring #["fromConfig"] }
        let some rootHandle := (← context.elaborator.root base #[] root).handle
          | throw (IO.userError "the root declaring fromConfig did not elaborate")
        -- A config module's handle: the source looks only for the root's,
        -- so the file it names is never read.
        let moduleFile : Config.LoadedFile Config.Elaborate.Handle :=
          { file := { module := "Config.Keys", path := "Config/Keys.lean", text := "" }
            handle := .module `Config.Keys "Config/Keys.olean" }
        -- Whether `#check fromConfig` and `#check Editor.EditorM` fail on a
        -- slot of an adapter the source handed `files`, and its generation.
        let checks (files : Array (Config.LoadedFile Config.Elaborate.Handle)) :
          IO (Bool × Bool × Option Nat) := do
          let real ← Config.Evaluate.Real.new
          real.source.installed 4 (some base) files
          let .ok started ← real.handler .start | throw (IO.userError "the start was refused")
          let root ← evaluated real started.slot "#check fromConfig"
          let editor ← evaluated real started.slot "#check Editor.EditorM"
          return (root.failed, editor.failed, ← generationOf real)
        let onBase ← checks #[moduleFile]
        let onRoot ← checks #[moduleFile, { file := root, handle := rootHandle }]
        saw (onBase == (true, false, some 4) && onRoot == (false, false, some 4))
            s!"{repr onBase}, {repr onRoot}" },
    { name :=
        "with no base and no root's handle the source installs nothing: a start is refused for want of an environment, and the generation stays 0"
      run := do
        let real ← Config.Evaluate.Real.new
        real.source.installed 4 none #[]
        let started ← real.handler .start
        let generation ← generationOf real
        saw
            ((match started with
              | .error reason => reason == Evaluation.noEnvironment
              | .ok _ => false) &&
              generation == some 0)
            s!"{repr generation}" }]

end ConfigTest
