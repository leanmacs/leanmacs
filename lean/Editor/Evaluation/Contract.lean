import Editor.Command.Model
import Editor.Evaluation
import Editor.Test.Models

/-!
# The contract of the evaluation port

What every implementation of the evaluation port (`Editor/Evaluation.lean`)
answers, as one list of properties. The model
(`Editor/Evaluation/Model.lean`) is held to it by `model-test`
(`ModelTest.evaluationContractChecks`), and the real adapter over Lean's
elaborator (`Editor/Config/Evaluate.lean`) runs the same list in
`config-test` (`ConfigTest.evaluationContractChecks`), so neither can
drift from the other.

## An input, written for either side

The two sides do not read one language: the model reads its own lines and
the adapter reads Lean. So a property writes an input as `Line`s, and each
side says how an input of those lines is written (`Subject.write`), one
line of text for each, so the line a message is at is the line's place in
the list; and how a term of type `EditorM String` whose value is a text is
written (`Subject.term`). Each side says too at which column of its line a
use of an unknown name is an error (`Subject.useColumn`), since the two
write a use differently.

## A fresh adapter, and an install

A side makes a fresh adapter for each property (`Subject.make`): one that
has been handed no environment, with a way to install a config of a
generation whose root declares names (`Instance.install`), as the host
hands the adapter each install's environment.

## What it asks

- **Before an install** the generation is 0 and a start is refused
  (`Evaluation.noEnvironment`).
- **A start holds the config in force**: what its root declares is visible
  on the slot, and the start says its generation.
- **A run never changes its slot**: a definition is visible on the slot
  after it and not on the slot it ran on.
- **Messages are at the input's own line and column**: an error at the
  line of the use and the side's column, a warning at its line.
- **A term of type `EditorM String`** gives a program whose run on the
  editor's models prints its value; a command gives none.
- **An install** changes what a start gives and the generation, and
  leaves the slots started before it alone.
- **A released slot** is refused when named again, `Evaluation.noSlot`.

## What it does not ask

What a message says, and the column of anything but a use. What the
program of a term of another type than `EditorM α` is, and how a value
without `ToString` prints: that is the adapter's own
(`ConfigTest.evaluateChecks`).
-/

namespace Editor.Evaluation.Contract

/-- One line of an input a property writes. -/
inductive Line where
  /-- A definition of the name. -/
  | define (name : String)
  /-- A use of the name: an error unless it is visible. -/
  | use (name : String)
  /-- A line that is a warning. -/
  | warn
  deriving DecidableEq, Repr

/-- One adapter, fresh for a property: its handler, and how a config is
installed in it. -/
structure Instance where
  /-- The adapter's answers. -/
  handler : EvaluationHandler
  /-- Installs a config of the generation given whose root declares the
  names given, as the host hands the adapter an install's environment. -/
  install : Nat → Array String → IO Unit

/-- An implementation of the port, and how the properties are written for
it. -/
structure Subject where
  /-- A fresh adapter, handed no environment yet. -/
  make : IO Instance
  /-- The text of an input of these lines, one line of text for each. -/
  write : Array Line → String
  /-- The text of a term of type `EditorM String` whose value is the text
  given. -/
  term : String → String
  /-- The column, in its line, of the error of a use of an unknown name. -/
  useColumn : Nat

/-- One property of the evaluation port. -/
structure Property where
  /-- What must hold, as a sentence; printed when it does not. -/
  name : String
  /-- Observes the property; `true` when it holds. -/
  holds : IO Bool

/-- A start on `adapter`, or an error saying it was refused. -/
def started (adapter : Instance) : IO Started := do
  match ← adapter.handler .start with
  | .ok started =>
    return started
  | .error reason =>
    throw (IO.userError s!"the start was refused: {reason}")

/-- The run of `input` on `slot` of `adapter`, or an error saying it was
refused. -/
def ran (adapter : Instance) (slot : Slot) (input : String) : IO Outcome := do
  match ← adapter.handler (.run slot input) with
  | .ok outcome =>
    return outcome
  | .error reason =>
    throw (IO.userError s!"the run of {input} was refused: {reason}")

/-- Whether `outcome` holds no error. -/
def clean (outcome : Outcome) : Bool :=
  !outcome.failed

/-- Whether `outcome` holds a message of `severity` at `line`, and at
`column` when one is given. -/
def saysAt (outcome : Outcome) (severity : Severity) (line : Nat) (column : Option Nat := none) :
    Bool :=
  outcome.messages.any fun message =>
    message.severity == severity && message.line == line && column.all (· == message.column)

/-- What `program` prints when run on the editor's models, or none when it
is refused. -/
def printedOnModels (program : EditorM (Option String)) : Option (Option String) :=
  match (program.runModel Test.editorModel).1 with
  | .ok printed => some printed
  | .error _ => none

/-- The properties of the evaluation port, of `subject`. -/
def properties (subject : Subject) : List Property :=
  [{  name := "before an install the generation is 0 and a start is refused"
      holds := do
        let adapter ← subject.make
        let generation ← adapter.handler .generation
        let start ← adapter.handler .start
        return (match generation with
            | .ok 0 => true
            | _ => false) &&
            match start with
            | .error reason => reason == noEnvironment
            | .ok _ => false },
    { name := "a start after an install holds the config's declarations and says its generation"
      holds := do
        let adapter ← subject.make
        adapter.install 4 #["fromConfig"]
        let start ← started adapter
        let used ← ran adapter start.slot (subject.write #[.use "fromConfig"])
        let missing ← ran adapter start.slot (subject.write #[.use "neverDeclared"])
        return start.generation == 4 && clean used && missing.failed },
    { name :=
        "a run never changes the slot it is handed: a definition is visible on the slot after it and not on the slot it ran on"
      holds := do
        let adapter ← subject.make
        adapter.install 1 #["fromConfig"]
        let start ← started adapter
        let defined ← ran adapter start.slot (subject.write #[.define "made"])
        let onAfter ← ran adapter defined.after (subject.write #[.use "made"])
        let onSlot ← ran adapter start.slot (subject.write #[.use "made"])
        return clean defined && defined.after != start.slot && clean onAfter && onSlot.failed },
    { name :=
        "messages are at the input's own line and column: a use of an unknown name on line 2 is an error there at the side's column, and a warning on line 2 is a warning there"
      holds := do
        let adapter ← subject.make
        adapter.install 1 #["fromConfig"]
        let start ← started adapter
        let unknown ← ran adapter start.slot (subject.write #[.define "first", .use "neverMade"])
        let warned ← ran adapter start.slot (subject.write #[.define "second", .warn])
        return saysAt unknown .error 2 (some subject.useColumn) && !saysAt unknown .error 1 &&
            saysAt warned .warning 2 &&
            clean warned },
    { name :=
        "a term of type EditorM String gives a program whose run on the editor's models prints its value, and a command gives none"
      holds := do
        let adapter ← subject.make
        adapter.install 1 #["fromConfig"]
        let start ← started adapter
        let term ← ran adapter start.slot (subject.term "printed")
        let command ← ran adapter start.slot (subject.write #[.define "plain"])
        return clean term && (term.program.map printedOnModels) == some (some (some "printed")) &&
            command.program.isNone },
    { name :=
        "an install changes what a start holds and the generation, and leaves a slot started before it holding the old config's declarations"
      holds := do
        let adapter ← subject.make
        adapter.install 1 #["fromFirst"]
        let old ← started adapter
        adapter.install 2 #["fromSecond"]
        let generation ← adapter.handler .generation
        let new ← started adapter
        let oldFirst ← ran adapter old.slot (subject.write #[.use "fromFirst"])
        let oldSecond ← ran adapter old.slot (subject.write #[.use "fromSecond"])
        let newFirst ← ran adapter new.slot (subject.write #[.use "fromFirst"])
        let newSecond ← ran adapter new.slot (subject.write #[.use "fromSecond"])
        return (match generation with
            | .ok 2 => true
            | _ => false) &&
            old.generation == 1 &&
            new.generation == 2 &&
            clean oldFirst &&
            oldSecond.failed &&
            newFirst.failed &&
            clean newSecond },
    { name := "a released slot is refused when a run or a release names it again"
      holds := do
        let adapter ← subject.make
        adapter.install 1 #["fromConfig"]
        let start ← started adapter
        let released ← adapter.handler (.release start.slot)
        let again ← adapter.handler (.release start.slot)
        let run ← adapter.handler (.run start.slot (subject.write #[.use "fromConfig"]))
        return released.toBool &&
            (match again with
            | .error reason => reason == noSlot start.slot
            | .ok _ => false) &&
            match run with
            | .error reason => reason == noSlot start.slot
            | .ok _ => false }]

end Editor.Evaluation.Contract
