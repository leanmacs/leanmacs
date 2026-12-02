import Workspace.Remembered
import WorkspaceTest.Remembered.Model

/-!
# The contract of the remembered projects' store

Properties the store of the remembered projects must have, each a file to
start from, whether the state directory is there, the reads and writes made
in order, what each read answers and the file left at the end. One list,
run three ways, so the model cannot drift from the real adapter:

- by `workspace-test`, against the pure model (`RememberedModel.Store`);
- by `workspace-test`, against the real adapter (`Workspace/RememberedDisk.lean`:
  its load and save jobs and their commands) on the loop's driver over the
  job model's files (`WorkspaceTest.rememberedStoreFailures`);
- by the workspace's linked test, against the real adapter over the
  library's file service and text store, in a temporary directory of its
  own (`WorkspaceTest.Linked.rememberedStoreContractChecks`).

A read answers the document read, or `none` when the file is refused; the
real adapter's read is its store read afresh (`RememberedDisk.ensureRead`),
and its write is a read store holding the document, written
(`RememberedDisk.writeNow`).

## Adding to this

A new rule of the file is a new property here; the model's step for it is in
`WorkspaceTest/Remembered/Model.lean`.
-/

namespace Editor.Workspace.RememberedContract

open Remembered

/-- What a property does to the store, in order. -/
inductive Op where
  /-- Reads it. -/
  | read
  /-- Writes `document`. -/
  | write (document : Document)

/-- One property. -/
structure Property where
  /-- What must hold, as a sentence. -/
  name : String
  /-- The file's bytes to start from, if there is one. -/
  start : Option ByteArray := none
  /-- Whether the state directory is there at the start. -/
  directory : Bool := true
  /-- The reads and writes, in order. -/
  operations : Array Op
  /-- What each read answers, in order: none when the file is refused. -/
  answers : Array (Option Document)
  /-- The file left at the end, if there is one. -/
  final : Option ByteArray

/-- What the model answers for `property`: each read's answer, in order, and
the file left. -/
def Property.byModel (property : Property) : Array (Option Document) × Option ByteArray :=
  let (answers, store) :=
    property.operations.foldl
      (fun (answers, store) op =>
        match op with
        | .read => (answers.push store.read, store)
        | .write document => (answers, store.write document))
      ((#[] : Array (Option Document)),
        ({ file := property.start, directory := property.directory } : RememberedModel.Store))
  (answers, store.file)

/-- Whether the model holds `property`. -/
def Property.holdsOfModel (property : Property) : Bool :=
  property.byModel == (property.answers, property.final)

/-- One record of the project `r`, of the roots `/r` and `/w`. -/
def single : Document :=
  {
    projects :=
      #[{ identity := .remote "github.com/o/r", name := "r"
          workspaces := #[{ root := "/r", used := 2 }, { root := "/w", used := 1 }] }] }

/-- A document with a record of each identity kind. -/
def everyKind : Document :=
  {
    projects :=
      #[{ identity := .remote "github.com/o/r", name := "r",
          workspaces := #[{ root := "/r", used := 3 }] },
        { identity := .commonDir "/q/.git", name := "q",
          workspaces := #[{ root := "/q", used := 2 }] },
        { identity := .root "/x", name := "x", workspaces := #[{ root := "/x", used := 4 }] },
        { identity := .declared "c", name := "c", workspaces := #[{ root := "/c", used := 1 }] }] }

/-- The bytes of `document`'s file. -/
def bytes (document : Document) : ByteArray :=
  document.render.toUTF8

/-- The properties of the store, in order. -/
def properties : List Property :=
  [{  name := "a missing file reads as an empty document and is not made"
      operations := #[.read], answers := #[some {}], final := none },
    { name := "a document written is the one read back, and the file is its text"
      operations := #[.write single, .read], answers := #[some single],
      final := some (bytes single) },
    { name := "a write into a state directory that is not there yet makes it"
      directory := false, operations := #[.write single, .read], answers := #[some single]
      final := some (bytes single) },
    { name := "of two writes the last is the one left"
      operations := #[.write everyKind, .write single, .read], answers := #[some single]
      final := some (bytes single) },
    { name := "a file that does not parse is refused and left byte for byte"
      start := some "{\"version\":1,".toUTF8, operations := #[.read], answers := #[none]
      final := some "{\"version\":1,".toUTF8 },
    { name := "a file of version 2 is refused and left byte for byte"
      start := some "{\"version\":2,\"projects\":[]}".toUTF8, operations := #[.read]
      answers := #[none], final := some "{\"version\":2,\"projects\":[]}".toUTF8 },
    { name := "a document with a record of each identity kind is read back as written"
      operations := #[.write everyKind, .read], answers := #[some everyKind]
      final := some (bytes everyKind) }]

/-- The state directory a property's store is in under `base`. -/
def stateDirectory (base : System.FilePath) : System.FilePath :=
  base / "state"

end Editor.Workspace.RememberedContract
