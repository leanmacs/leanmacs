import Workspace.Remembered

/-!
# The pure model of the remembered projects' store

The model of the port the remembered projects are read and written through
(`Workspace/RememberedDisk.lean`): the store file, as bytes or none, and
whether the state directory is there. A read of a missing file is an empty
document; a read of a file that does not parse, or whose version is newer
than this editor's, is refused and leaves the file as it is; a write makes
the directory and sets the file to the document's text. The store's
contract (`WorkspaceTest/Remembered/Contract.lean`) holds it and the real
adapter to the same properties.
-/

namespace Editor.Workspace.RememberedModel

open Remembered

/-- The store as the model holds it. -/
structure Store where
  /-- The file's bytes, if there is one. -/
  file : Option ByteArray := none
  /-- Whether the state directory is there. -/
  directory : Bool := false

/-- What a read of `store` answers: the document, or `none` when the file is
refused. -/
def Store.read (store : Store) : Option Document :=
  match store.file with
  | none => some {}
  | some bytes => (Document.read bytes).toOption

/-- `store` once `document` is written: the directory made, and the file the
document's text. -/
def Store.write (store : Store) (document : Document) : Store :=
  { store with
    file := some document.render.toUTF8, directory := true }

end Editor.Workspace.RememberedModel
