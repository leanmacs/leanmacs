import Editor.Api
import Editor.Command.Call
import ProjectApi
import Workspace.Remembered
import Workspace.RememberedDisk

/-!
# `project-forget`

The command that drops a project from the remembered projects
(`Workspace/Remembered.lean`), written over the editor API and the store's
adapter (`Workspace/RememberedDisk.lean`).

- **It reads the store first** (`RememberedDisk.ensureRead`, with itself as
  the continuation): while the load is under way, started by it or by a
  file's open, it returns and runs again once the store is read.
- **An unreadable store** is said (`Remembered.unreadableSentence`), and
  nothing is forgotten.
- **Nothing remembered** is said (`noneRemembered`), and no prompt opens.
- **With a string first argument** it forgets the project it names: the
  candidate of exactly that text, and otherwise the first candidate, in the
  prompt's order, that the completion style of the category
  `remembered-project` matches it with (`matchByCategory`). The document is
  written (`RememberedDisk.writeNow`) and `project-forget: forgot <name>` is
  said (`forgot`). Nothing matching is said (`noMatch`).
- **With anything else first** it asks, with a prompt labelled
  `forgetPrompt` whose continuation is the command itself. The candidates
  are the remembered projects, most recently used first, each by its name
  annotated with its most recently used root; two of one name are each shown
  as `name (<identity>)`, as `find-file-in-project` tells two labels apart
  (`candidates`). They come from the source `remembered-projects`, of the
  category `remembered-project`, its own, so a switcher's categories stay
  apart. A refused prompt is said (`notAsking`).
- **Only remembered projects are listed.** A root config declares cannot be
  forgotten, since config would list it again. A forgotten project whose
  workspace is still open is remembered again by the next file opened
  there.
- **With no state directory** the first sentence it says also says, once a
  run, that projects are kept for this run only
  (`Remembered.memoryOnlySentence`, `Kept.said`).

Pinned by `WorkspaceTest.rememberedChecks`.
-/

namespace Editor.Workspace.Forget

open Remembered

/-- The name the command is registered under. -/
def forgetName : String :=
  ProjectApi.projectForgetName

/-- The name of the prompt's completion source. -/
def sourceName : String :=
  "remembered-projects"

/-- The category of the prompt and its source: its own. -/
def category : String :=
  "remembered-project"

/-- The label of the prompt that asks which project to forget. -/
def forgetPrompt : String :=
  "Forget project: "

/-- What is said when no project is remembered. -/
def noneRemembered : String :=
  s!"{forgetName}: no project is remembered"

/-- What is said when no remembered project matches `text`. -/
def noMatch (text : String) : String :=
  s!"{forgetName}: no remembered project matches {text}"

/-- What is said when the project called `name` was forgotten. -/
def forgot (name : String) : String :=
  s!"{forgetName}: forgot {name}"

/-- What is said when the command could not ask: the refusal's own sentence,
after the command's name. -/
def notAsking (refusal : PromptRefusal) : String :=
  s!"{forgetName}: {refusal.describe}"

/-- The prompt's candidates, as `kept` is ("`project-forget`", in the module
docs), each with its record: most recently used first, by name, annotated
with the most recently used root; two of one name each told apart by its
identity. -/
def candidates (kept : Kept) : Array (Record × Completion.Candidate) :=
  let records := kept.document.recent
  records.map fun record =>
    let shared := (records.filter (·.name == record.name)).size > 1
    let text := if shared then s!"{record.name} ({record.identity.describe})" else record.name
    (record, { text, annotation := record.latest?.map (·.toString) })

/-- The completion source of the prompt's candidates (`candidates`), as the
store is when it is asked: `remembered-projects`, of the category
`remembered-project`. -/
def source : Completion.Source :=
  { name := sourceName, category
    candidates := fun _ => do
      return (candidates (keptOf (← editorState))).map (·.2) }

/-- The record `text` names, as `kept` is: the candidate of exactly that text,
and otherwise the first the category's style matches it with; `none` when
none matches. -/
def resolve (kept : Kept) (text : String) : EditorM (Option Record) := do
  let all := candidates kept
  if let some (record, _) := all.find? (·.2.text == text) then
    return some record
  let hits ← matchByCategory category text (all.map (·.2.text))
  return (hits[0]?.bind (all[·.index]?)).map (·.1)

/-- Says `text`, and, the first time a run with no state directory, that
projects are kept for this run only. -/
def say (text : String) : EditorM Unit := do
  let kept := keptOf (← editorState)
  if kept.disk == .memoryOnly && !kept.said then
    setKept { kept with said := true }
    message s!"{text}; {memoryOnlySentence}"
  else
    message text

/-- `project-forget` as it is called (the module docs). -/
def forgetCommand (call : Call) : EditorM Unit := do
  unless
    ← RememberedDisk.ensureRead (some { command := forgetName, arguments := call.arguments }) do
    return
  let state ← editorState
  let kept := keptOf state
  if let .unreadable reason := kept.disk then
    let path := (state.stateDirectory.map storeFile).getD "remembered-projects.json"
    message (unreadableSentence path reason)
    return
  if kept.document.projects.isEmpty then
    say noneRemembered
    return
  match call.arguments with
  | .str text :: _ =>
    match ← resolve kept text with
    | none =>
      say (noMatch text)
    | some record =>
      setKept { kept with document := kept.document.forget record.identity }
      RememberedDisk.writeNow
      say (forgot record.name)
  | _ =>
    if let .error refusal←
        prompt forgetPrompt { command := forgetName } (sources :=
          [.category category [source]]) then
      message (notAsking refusal)

end Editor.Workspace.Forget
