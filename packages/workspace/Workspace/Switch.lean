import Editor.Api
import Editor.Command.Call
import Editor.File
import Editor.Job
import ProjectApi
import Workspace.FindInProject
import Workspace.Reach
import Workspace.Remembered
import Workspace.RememberedDisk

/-!
# `project-switch`

The command that switches to a remembered project (`Workspace/Remembered.lean`):
a prompt over the projects a switcher lists (`RememberedDisk.listing`), and
the file finder (`Workspace/FindFile.lean`) opened at the chosen project's
most recently used workspace, in the window it was asked from. Written over
the editor API, the job port and the reach (`Workspace/Reach.lean`).

## What is asked

- **It reads the store first** (`RememberedDisk.ensureRead`, with itself as
  the continuation): while the load is under way, started by it or by a
  file's open, it returns and runs again once the store is read. An
  unreadable store is not refused: its sentence was said when it was read,
  and the switch lists what is kept and config's roots, and writes nothing.
- **Nothing listed** is said (`noneRemembered`), and no prompt opens.
- **The candidates** (`candidates`) are the listing's projects in its order,
  most recently used first and then config's roots never used, with the
  project of the asking buffer (`currentOf?`), if it has one, moved to the
  end, so the most likely target comes first. Each is shown by its name,
  or, when two share it, as `name (<identity>)`, as `project-forget` tells
  them apart, annotated with its most recently used root. They come from
  the source `projects`, of the category `project`, its own, so its style
  and display stay apart from `project-forget`'s. The source reads only what
  the editor keeps: the command ensures the read before it asks.

## The command

- **With a string first argument**, the prompt's answer or a direct call,
  it switches to the project it names: a blank text runs nothing; otherwise
  the candidate of exactly that text, and otherwise the first candidate, in
  the prompt's order, that the category's style matches it with
  (`matchByCategory`). Nothing matching is said (`noMatch`).
- **With anything else first** it asks, with a prompt labelled
  `switchPrompt` whose continuation is the command itself. A refused prompt
  is said (`notAsking`).

## Choosing

`choose` takes the chosen project's most recently used root and starts
the unkeyed job `project-switch-check` (`checkWork`) with an order
(`SwitchOrder`: the root and the asking view). The job asks the file port
whether a directory is still there (`File.stamp`, the rule
`Workspace.markerThere` reads a marker by), and its command (`checked`):

- **Gone** (nothing there, or a file): `project-switch: <root> is gone`
  (`gone`) is said, and nothing else: the window keeps its buffer and the
  focus, and no prompt opens.
- **Unreadable**: `unreadable` is said.
- **There**: the root is reached (`Reach.reach`, with `continuation`), as
  `find-file-in-project` reaches a worktree: a cached answer at once,
  otherwise through the unkeyed job `project-switch-find` (`findWork`),
  which runs the finder and records its answer. Then `find-file-in-workspace`
  runs at the root found, by name, in the window of the asking view
  (`FindInProject.openAt`), so the chosen file opens in that window through
  `open-file`, whose open uses the root (`RememberedDisk.use`): the switch
  writes nothing itself. A directory in no workspace any more is said
  (`noWorkspace`).

From the finder it opens, `find-file-in-another-workspace` (`C-x C-d`)
steps out to the switched-to project's workspaces, since the escape asks of
the workspace the finder searches (`Workspace/FindInProject.lean`,
"Stepping out of the finder").

## Where an addition goes

| Addition | Where |
|---|---|
| A key that runs it | A binding in the default config, under the leader (`config/default/Config/Leader.lean`, pinned by `ConfigTest.defaultConfigChecks`) |
| Where the finder opens (a new tab, a split) | A trailing field of `SwitchOrder` and an argument the reach carries, read where `continuation` hands on to `FindInProject.openAt` |
| Another sentence of a root's state | A case of `Checked`, said by `checked` |

Pinned by `WorkspaceTest.projectSwitchChecks`, on the finder checks' driver
over the job model, which also hold its source to the sources' contract
(`sourceContract`), and over the registry the package makes alone by
`WorkspaceTest.workspacePackageChecks`.
-/

namespace Editor.Workspace.Switch

open Remembered

/-- The name the command is registered under. -/
def switchName : String :=
  ProjectApi.projectSwitchName

/-- The name of the prompt's completion source. -/
def sourceName : String :=
  "projects"

/-- The category of the prompt and its source: its own. -/
def category : String :=
  "project"

/-- The label of the prompt that asks which project to switch to. -/
def switchPrompt : String :=
  "Switch to project: "

/-- The name of the job that checks the chosen root is still a
directory. -/
def checkJob : String :=
  "project-switch-check"

/-- The name of the job that finds the workspace at a root not yet found. -/
def findJob : String :=
  "project-switch-find"

/-- What is said when no project is remembered and config declares no
root. -/
def noneRemembered : String :=
  s!"{switchName}: no project is remembered"

/-- What is said when no project matches `text`. -/
def noMatch (text : String) : String :=
  s!"{switchName}: no project matches {text}"

/-- What is said when the chosen root `root` is no directory any more. -/
def gone (root : System.FilePath) : String :=
  s!"{switchName}: {root} is gone"

/-- What is said when the chosen root `root` is a directory in no workspace
any more. -/
def noWorkspace (root : System.FilePath) : String :=
  s!"{switchName}: {root} is in no workspace any more"

/-- What is said when whether `root` is there cannot be read, for `why`. -/
def unreadable (root : System.FilePath) (why : String) : String :=
  s!"{switchName}: {root} cannot be read: {why}"

/-- What is said when the command could not ask: the refusal's own sentence,
after the command's name. -/
def notAsking (refusal : PromptRefusal) : String :=
  s!"{switchName}: {refusal.describe}"

/-- The project of the buffer of the window of `view` in `state`, if it has
a workspace. -/
def currentOf? (state : EditorState) (view : ViewId) : Option Project.Identity := do
  let target ← state.target? view
  let (_, project) ← state.workspaceOf? target.window.buffer
  return project.identity

/-- The prompt's candidates ("What is asked", in the module docs), each with
its entry: `entries` in their order, the one of `current` moved to the end,
by name, annotated with the most recently used root; two of one name each
told apart by its identity. -/
def candidates (entries : Array Entry) (current : Option Project.Identity) :
    Array (Entry × Completion.Candidate) :=
  let isCurrent (entry : Entry) : Bool := current == some entry.identity
  let ordered := entries.filter (!isCurrent ·) ++ entries.filter isCurrent
  ordered.map fun entry =>
    let shared := (entries.filter (·.name == entry.name)).size > 1
    let text := if shared then s!"{entry.name} ({entry.identity.describe})" else entry.name
    (entry, { text, annotation := entry.roots[0]?.map (·.toString) })

/-- The completion source of the prompt's candidates (`candidates`), as the
editor keeps them when it is asked and from the view that asks: `projects`,
of the category `project`. -/
def source : Completion.Source :=
  { name := sourceName, category
    candidates := fun query => do
      let entries ← RememberedDisk.listing
      return (candidates entries (currentOf? (← editorState) query.view)).map (·.2) }

/-- The entry `text` names among `all`: the candidate of exactly that text,
and otherwise the first the category's style matches it with; `none` when
none matches. -/
def resolve (all : Array (Entry × Completion.Candidate)) (text : String) : EditorM (Option Entry) :=
  do
  if let some (entry, _) := all.find? (·.2.text == text) then
    return some entry
  let hits ← matchByCategory category text (all.map (·.2.text))
  return (hits[0]?.bind (all[·.index]?)).map (·.1)

/-- What the check job is started with: the root to switch to and the view
that asked. -/
structure SwitchOrder where
  /-- The chosen project's most recently used root. -/
  root : System.FilePath
  /-- The view the switch was asked from. -/
  view : ViewId
  deriving DecidableEq, Repr

/-- The order as the arguments a job is started with. -/
def SwitchOrder.arguments (order : SwitchOrder) : List Argument :=
  [.str order.root.toString, .nat order.view.index]

/-- The order `arguments` are, if they are one (`SwitchOrder.arguments`). -/
def SwitchOrder.ofArguments? : List Argument → Option SwitchOrder
  | .str root :: .nat view :: _ => some { root, view := ⟨view⟩ }
  | _ => none

/-- What the check job found at a root. -/
inductive Checked where
  /-- A directory is there. -/
  | present
  /-- Nothing is there, or a file. -/
  | gone
  /-- Whether anything is there cannot be read, for the reason given. -/
  | unreadable (why : String)
  deriving DecidableEq, Repr

/-- What reaching the chosen root comes to ("Choosing", in the module docs):
`find-file-in-workspace` run at the workspace's root in the asking view's
window, or the root said to be in no workspace; its find runs under
`project-switch-find`. -/
def continuation : Reach.Continuation :=
  { job := findJob, name := switchName, gone := noWorkspace
    reached := fun order location => FindInProject.openAt order.view location }

/-- The command the check job hands the loop ("Choosing", in the module
docs): the root said to be gone or unreadable, or reached. -/
def checked (order : SwitchOrder) (result : Checked) : EditorM Unit := do
  match result with
  | .gone =>
    message (gone order.root)
  | .unreadable why =>
    message (unreadable order.root why)
  | .present =>
    let (settings, _) ← RegistryRequest.ask .workspaceSettings
    Reach.reach continuation order.root settings.git order.view

/-- The check job: asks the file port whether a directory is at the order's
root, and finishes with `checked`. It fails only for arguments that are not
an order. -/
def checkWork (arguments : List Argument) : Work := fun _ => do
  let some order :=
    SwitchOrder.ofArguments? arguments | throw s!"{checkJob}: its arguments are not an order"
  let result : Checked :=
    match ← File.stamp order.root with
    | .error .notAFile => .present
    | .ok _ => .gone
    | .error error => .unreadable error.describe
  return checked order result

/-- The find job of a root not yet found: `Reach.work` handing on to
`continuation`. -/
def findWork : List Argument → Work :=
  Reach.work continuation

/-- Switches from `view` to the project of `entry` ("Choosing", in the module
docs): its check job started at its most recently used root. -/
def choose (view : ViewId) (entry : Entry) : EditorM Unit := do
  let some root := entry.roots[0]? | RememberedDisk.say (gone entry.name)
  let order : SwitchOrder := { root, view }
  if let .error refusal← startJob checkJob order.arguments then
    message s!"{switchName}: {refusal.describe}"

/-- `project-switch` as it is called (the module docs). -/
def switchCommand (call : Call) : EditorM Unit := do
  unless
    ← RememberedDisk.ensureRead (some { command := switchName, arguments := call.arguments }) do
    return
  let entries ← RememberedDisk.listing
  if entries.isEmpty then
    RememberedDisk.say noneRemembered
    return
  match call.arguments with
  | .str text :: _ =>
    let text := text.trimAscii.toString
    if text.isEmpty then
      return
    let view := call.target.window.id
    match ← resolve (candidates entries (currentOf? (← editorState) view)) text with
    | none =>
      RememberedDisk.say (noMatch text)
    | some entry =>
      choose view entry
  | _ =>
    if let .error refusal←
        prompt switchPrompt { command := switchName } (sources :=
          [.category category [source]]) then
      message (notAsking refusal)

end Editor.Workspace.Switch
