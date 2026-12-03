import Editor.Api
import Editor.File
import Editor.Job
import FilesApi
import Workspace.Remembered

/-!
# Remembered projects on disk

The real adapter of the remembered projects' store (`Workspace/Remembered.lean`):
their file under the editor's state directory, `<state>/remembered-projects.json`
(`Remembered.storeFile`), read and written through the job port's file
request, as the working sets' are (`packages/working-set/WorkingSet/Disk.lean`).
A job cannot read a file's bytes or make text, so each read and write is a
job and its command.

## When it is read

Once a run, lazily, the first time it is needed (`ensureRead`): the first
file the finder places in a workspace (`use`, from `Workspace.attach` and
`Workspace.found`), or `project-forget`. At start-up the files a session
puts back are opened as any other is, so in practice it is read then. No
query reads the disk.

- **Read, unreadable or in memory only**: it can be used now (`true`).
- **With no state directory** the projects live in memory only
  (`Disk.memoryOnly`), and `true`.
- **Not read**: the job `remembered-projects-load` is started, keyed by its
  name (`loadWork`), the store is `reading`, the continuation, if any, is
  queued (`Kept.waiting`), and `false`. A start that is refused leaves the
  projects in memory only, silently, so a host without the job is
  unchanged.
- **Being read**: the continuation, if any, is queued beside the earlier
  ones, no other load is started, and `false`. So a command that asks while
  a file's open is reading it runs once the read is done, never against
  the empty document and never lost.
- **Its command** (`readStore`) adopts the loaded text, reads it and
  releases it. A missing file is an empty document; one that cannot be
  loaded, does not parse or is newer than this editor's makes the store
  unreadable for the run: said once (`Remembered.unreadableSentence`), and
  never written over. On a read the uses made meanwhile (`Kept.pending`) are
  applied in order and, if any changed the document, it is written. Then
  every queued command runs again (`invoke`), in order.

## When it is written

Whenever the document changes while it is read (`writeNow`): a new project,
a new root, a use of a root that is not already the most recently used, or a
forget. The command renders the document, takes a snapshot of a text made of
it, releases the text, and starts `remembered-projects-save` (`saveWork`):
the state directory made with its parents, then the snapshot saved over the
file, whatever is there, by the file service's atomic save. Its command
(`savedStore`) releases the snapshot and says a refusal
(`Remembered.notSavedSentence`). Nothing is written while the store is not
read, is unreadable or is in memory only.

## A use

`use` is what attach calls when the finder places a buffer in a local
workspace: the read is ensured, and the use is applied to the document at
once (`Document.use`), written when it changed and the store is read, or,
while the store is being read, queued.

## Saying

`say` is how the commands over the store, `project-forget` and
`project-switch`, say a sentence: with no state directory the first
sentence said in a run also says that projects are kept for this run only
(`Remembered.memoryOnlySentence`, `Kept.said`).

Pinned by `WorkspaceTest.rememberedChecks`, on the finder checks' driver
over the job model, and by the store's contract
(`WorkspaceTest/Remembered/Contract.lean`) against this adapter on the job
model (`WorkspaceTest.rememberedStoreFailures`) and over the library's file
service (`WorkspaceTest.Linked.rememberedStoreContractChecks`).
-/

namespace Editor.Workspace.RememberedDisk

open Remembered

/-- The name of the job that reads the remembered projects. -/
def loadJob : String :=
  "remembered-projects-load"

/-- The name of the job that saves the remembered projects. -/
def saveJob : String :=
  "remembered-projects-save"

/-- Makes sure the remembered projects are read ("When it is read", in the
module docs): `true` when they can be used now; `false` when their load is
under way, and `continuation`, if any, runs once it is done. -/
def ensureRead (continuation : Option Invocation) : EditorM Bool := do
  let state ← editorState
  let kept := keptOf state
  match kept.disk with
  | .read | .memoryOnly | .unreadable _ =>
    return true
  | .reading =>
    if let some continuation := continuation then
      setKept { kept with waiting := kept.waiting.push continuation }
    return false
  | .notRead =>
    let some directory := state.stateDirectory |
      do
        setKept { kept with disk := .memoryOnly }
        return true
    match ← startJob loadJob [.str (storeFile directory).toString] (key := some loadJob) with
    | .ok () =>
      setKept
          { kept with
            disk := .reading, waiting := kept.waiting ++ continuation.toArray }
      return false
    | .error _ =>
      -- A host with no load job keeps them in memory, and says nothing.
      setKept { kept with disk := .memoryOnly }
      return true

/-- The uses `pending` applied in order to `document`, and whether any
changed it. -/
def applied (document : Document) (pending : Array (Project × System.FilePath)) : Document × Bool :=
  pending.foldl
    (fun (document, changed) (project, root) =>
      let (next, changedNow) := document.use project root
      (next, changed || changedNow))
    (document, false)

/-- The command of a write ("When it is written", in the module docs): the
document rendered and its save started. Nothing while the store is not
read. -/
def writeNow : EditorM Unit := do
  let state ← editorState
  let kept := keptOf state
  unless kept.disk == .read do
    return
  let some directory := state.stateDirectory | return
  let text ← createText kept.document.render
  let snapshot ← (text.snapshot : TextM SnapshotId)
  (text.release : TextM Unit)
  let arguments :=
    [.nat snapshot.index, .str directory.toString, .str (storeFile directory).toString]
  if let .error refusal← startJob saveJob arguments then
    (snapshot.release : TextM Unit)
    message (notSavedSentence refusal.describe)

/-- What a load of the file at `path` comes to ("When it is read", in the
module docs), and then every command waiting for it, run again. -/
def readStore (path : String) (reply : Except FileError File.Loaded) : EditorM Unit := do
  let kept := keptOf (← editorState)
  unless kept.disk == .reading do
    return
  let read : Except String Document ←
    match reply with
    | .error .notFound =>
      pure (.ok {})
    | .error error =>
      pure (.error error.describe)
    | .ok loaded =>
      let text ← loaded.snapshot.toText
      let content ← (text.read : TextM String)
      (text.release : TextM Unit)
      pure (Document.read content.toUTF8)
  match read with
  | .ok document =>
    let (document, changed) := applied document kept.pending
    setKept
        { kept with
          disk := .read, document, pending := #[], waiting := #[] }
    if changed then
      writeNow
  | .error reason =>
    let (document, _) := applied kept.document kept.pending
    setKept
        { kept with
          disk := .unreadable reason, document, pending := #[], waiting := #[] }
    message (unreadableSentence path reason)
  for continuation in kept.waiting do
    invoke continuation

/-- The load job: loads the file its argument names, and finishes with what
it comes to (`readStore`). It fails only for arguments that are not a
load's. -/
def loadWork (arguments : List Argument) : Work := fun _ => do
  let .str path :: _ := arguments | throw s!"{loadJob}: its arguments are not a load's"
  return readStore path (← File.load path FilesApi.loadLimit)

/-- What a save of the file came to: the snapshot it saved released, and a
refusal said. -/
def savedStore (snapshot : Nat) (reply : Except FileError Unit) : EditorM Unit := do
  (SnapshotId.release ⟨snapshot⟩ : TextM Unit)
  if let .error error := reply then
    message (notSavedSentence error.describe)

/-- The save job: makes the state directory and saves the snapshot over the
file, and finishes with what that came to (`savedStore`). -/
def saveWork (arguments : List Argument) : Work := fun _ => do
  let .nat snapshot :: .str directory :: .str path :: _ :=
    arguments | throw s!"{saveJob}: its arguments are not a save's"
  match ← File.makeDirectory directory with
  | .error error =>
    return savedStore snapshot (.error error)
  | .ok () =>
    let reply ← File.save (.snapshot ⟨snapshot⟩) path .whatever
    return savedStore snapshot (reply.map fun _ => ())

/-- The workspace at `root` of `project` used ("A use", in the module docs):
applied at once and written when it changed the read document, or queued
while the store is being read. -/
def use (project : Project) (root : System.FilePath) : EditorM Unit := do
  discard <| ensureRead none
  let kept := keptOf (← editorState)
  match kept.disk with
  | .notRead | .reading =>
    setKept { kept with pending := kept.pending.push (project, root) }
  | _ =>
    let (document, changed) := kept.document.use project root
    if changed then
      setKept { kept with document }
      if kept.disk == .read then
        writeNow

/-- Says `text`, and, the first time a run with no state directory, that
projects are kept for this run only. -/
def say (text : String) : EditorM Unit := do
  let kept := keptOf (← editorState)
  if kept.disk == .memoryOnly && !kept.said then
    setKept { kept with said := true }
    message s!"{text}; {memoryOnlySentence}"
  else
    message text

/-- What a switcher lists now (`Remembered.listed`): the kept projects and
config's roots. -/
def listing : EditorM (Array Entry) := do
  let (settings, _) ← RegistryRequest.ask .workspaceSettings
  return listed (keptOf (← editorState)) settings.roots

end Editor.Workspace.RememberedDisk
