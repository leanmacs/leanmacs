import Editor.Api
import Editor.Command.Call
import Editor.Completion.Filtering
import Editor.Job
import Editor.SearchRoot
import Editor.Workspace
import FilesApi
import Workspace.Lister
import Workspace.OpenIn

/-!
# `find-file-in-workspace`

The finder of a workspace's files: a prompt over a source a command
filters (`Editor/Completion/Filtering.lean`), whose lister is the one
`Workspace.lister` chooses for the workspace (`Workspace/Lister.lean`)
and whose filter is fzf, both run at the workspace's root, in the source's
job. Its candidates are paths relative to the root.

## What is searched

`searched`, pure, decides it from the editor state, config's workspace
settings and the call: the core's rule of what a search covers
(`Workspace.searchRoot`, `Editor/SearchRoot.lean`), and the lister
`Workspace.lister` chooses for the workspace it answers, or the fallback for
none.

- **A location as the command's argument**: the workspace the table has
  there, refused with `noSuchWorkspace` when it has none. A text after the
  location (`typedArguments`, `typedOf`) is typed into the input when the
  prompt opens, so its source's first job is asked with it and the list
  opens matched against it: what the escape from the finder through the
  project's workspaces (`Workspace/FindInProject.lean`) hands on. After the
  text, a placement's word (`placedArguments`, `openInOf`): where the
  chosen file opens, the window it was asked from (`here`, also for none),
  a new tab or a split (`Workspace/OpenIn.lean`), what `project-switch`
  hands on. The text is then always present, empty or not. A word that
  names no placement is said (`badPlacement`), and no prompt opens.
- **Otherwise the workspace of the buffer of the window it was called
  with.**
- **A workspace whose location cannot both read files and run commands** is
  refused with `cannotList`, which names it; no prompt opens and no process
  is started.
- **Otherwise its root** is searched, its label names it, and its lister is
  `Workspace.lister`'s.
- **A buffer with no workspace** is searched in the directory a command
  run for it would use, which the state decides for `:!` too: its file's
  directory, or the editor's working directory for a buffer with no file.
  The directory is its label, and the fallback lists it.
- **Other arguments**, such as a count and a register a Vim key hands a
  command, are ignored.

`typedOf`, `noSuchWorkspace` and `cannotList` are the core's
(`Workspace.typedOf`, `.noSuchWorkspace`, `.cannotList`,
`Editor/Workspace.lean`), the refusals naming this command by default.

## The command

- **Asking.** It opens the prompt `Find file in <label>: ` over the
  category `workspace-file`, the source `workspace-files` by default, with
  the root as the place its sources read names under and the lister as
  their context (`prompt`'s `place` and `context`, `Completion.Query`).
  Which lister answered is so recorded with the prompt
  (`Candidates.context`, decoded by `Lister.ofArguments?`). A refused
  prompt is said in the echo area. The command returns once the prompt is
  open: it runs no process.
- **Accepting.** It is its own continuation, with `true` and the root
  after the answer, and, for a placement other than `here`, its word and
  the label, the name a new tab is given (`continuationArguments`). The
  answer, under the root, or as it is when it is absolute, is opened by
  running `open-file` by name (`runCommand`), so a command config registers
  under that name opens it in place of the compiled one. The file opens in
  the window the prompt was asked from, or, with a placement, in the tab or
  window `OpenIn.place` makes from it then (`placed`): the place is made
  only once a file is accepted, so nothing is made when the finder opens,
  and a cancelled finder, which runs no continuation, leaves the tabs and
  windows as they were. A blank answer makes no place either: it runs as
  with no placement. A refused place is said, `find-file-in-workspace:
  <refusal>`, and nothing opens. A command config registers under this
  name in the compiled one's place receives the placement's words after
  the root, and may ignore them.

## The source and its job

`source` is a filtering source (`Completion.Filtering.source`) of the
category `workspace-file`, answered by the job `workspace-files`
(`answer`): it decodes the lister from the query's context and the root
from its place, runs the lister at the root and fzf over its output with
the typed text (`found`), and delivers the first matches, each made
relative (`Lister.relative`), as one batch. A lister's exit in its
`partialListing`, `find`'s 1 past a directory it cannot read, still
answers what it listed. A failure throws, naming the
program and the lister's origin, and the echo area says
`workspace-files: <message>`. The lister and fzf are started with the
child's layered environment, so fzf on no directory of that `PATH` is said
as not found. A new text cancels the job, which kills its
child. So no key waits on the lister or the filter: they run only in the
job, on the pool.

## Where an addition goes

| Addition | Where |
|---|---|
| A key that runs it | A binding in the default config, under the leader (`config/default/Config/Leader.lean`, pinned by `ConfigTest.defaultConfigChecks`); the scheme binds none, as for `execute-command` |
| A text typed into the input on open | The text after the location (`typedArguments`), read by `searched` into `Searched.typed` |
| Another value carried to the accept | After the placement's word and the label in the continuation (`continuationArguments`), read by `placed` |
| A lister for a remote location | A step of `Workspace.lister`, and `searched` no longer refusing it |

Pinned by `WorkspaceTest.findFileChecks`, on the loop's driver over the
models, which also hold its source to the sources' contract
(`sourceContract`, which `ModelTest.sourceContractChecks` runs over the
core's), and over the registry the package makes alone by
`WorkspaceTest.workspacePackageChecks`.
-/

namespace Editor.Workspace.FindFile

/-- The name the command is registered under. -/
def name : String :=
  "find-file-in-workspace"

/-- The name the source is registered under. -/
def sourceName : String :=
  "workspace-files"

/-- The name the source's job is registered under. -/
def job : String :=
  "workspace-files"

/-- The category of the prompt and of the source, so config can pick its
display and its style as for any category. -/
def category : String :=
  "workspace-file"

/-- The typed text `typed` as the arguments that follow a location: none for
an empty text, otherwise the one text. -/
def typedArguments (typed : String) : List Argument :=
  if typed.isEmpty then [] else [.str typed]

/-- The typed text `typed` and the placement `openIn` as the arguments that
follow a location: `typedArguments` for `here`, today's form; otherwise the
typed text, empty or not, then the placement's word. -/
def placedArguments (typed : String) (openIn : OpenIn) : List Argument :=
  if openIn == .here then typedArguments typed else .str typed :: openIn.arguments

/-- The typed text the arguments after a location carry (`typedArguments`):
the core's (`Workspace.typedOf`). -/
def typedOf (arguments : List Argument) : String :=
  Editor.Workspace.typedOf arguments

/-- What is searched: the root the lister runs at, the label naming it, and
the lister. -/
structure Searched where
  /-- The root: an absolute path on this machine. -/
  root : System.FilePath
  /-- What names it in the prompt's label: the workspace's label, or the
  directory searched. -/
  label : String
  /-- The command that lists its files. -/
  lister : Lister
  /-- The text typed into the input when the prompt opens: the one after a
  location given as the command's argument, or none. -/
  typed : String := ""
  deriving DecidableEq, Repr

/-- What the command `command`, this one by default, says when no workspace
is known at `location`: the core's (`Workspace.noSuchWorkspace`). -/
def noSuchWorkspace (location : Location) (command : String := name) : String :=
  Editor.Workspace.noSuchWorkspace location command

/-- What the command `command`, this one by default, says of `workspace`,
whose location cannot read files and run commands: the core's
(`Workspace.cannotList`). -/
def cannotList (workspace : Workspace) (command : String := name) : String :=
  Editor.Workspace.cannotList workspace command

/-- What the source's job says when its query carries no lister or no
root. -/
def noWorkspaceAsked : String :=
  s!"{sourceName}: asked with no workspace to list"

/-- What `call` searches in `state`, with config's workspace `settings`
("What is searched", in the module docs), or what the command says
instead: the core's rule (`Workspace.searchRoot`) and the lister
`Workspace.lister` chooses for the workspace it answers. The refusals name
`command`, this one by default. -/
def searched (state : EditorState) (settings : Settings) (call : Call) (command : String := name) :
    Except String Searched :=
  (Editor.Workspace.searchRoot state call command).map fun root =>
    { root := root.root, label := root.label, typed := root.typed
      lister := lister settings root.workspace }

/-- The prompt's label for a search labelled `label`. -/
def promptLabel (label : String) : String :=
  s!"Find file in {label}: "

/-- The filtering of `lister` at `root`: the lister's command there, its
partial-listing statuses, and `filter`, fzf at the root reading the
lister's records by default. -/
def filtering (lister : Lister) (root : System.FilePath)
    (filter : Process.Command :=
      Completion.Filtering.fzf root (if lister.nul then .nul else .newline)) :
    Completion.Filtering :=
  { lister := lister.command root, filter, separator := if lister.nul then .nul else .newline
    partialListing := lister.partialListing }

/-- The matches `filtering` answers for `text`, each made relative to the
root by `lister` (`Lister.relative`); or why not, naming the lister's
origin. -/
def found (filtering : Completion.Filtering) (lister : Lister) (text : String) :
    JobM (Except String (Array String)) := do
  match ← filtering.found text with
  | .error message =>
    return .error s!"{message}, listing with the {lister.origin.name} lister"
  | .ok records =>
    return .ok (records.map lister.relative)

/-- The source's job's answer ("The source and its job", in the module
docs): the lister from the query's context, the root from its place, and
one batch of the matches for its text. Throws `noWorkspaceAsked` for a
query with no lister or no root, and why the lister or the filter failed. -/
def answer (query : Completion.Query) (deliver : Array Completion.Candidate → JobM Unit) :
    JobM Unit := do
  let some lister := Lister.ofArguments? query.context | throw noWorkspaceAsked
  let some root := query.place.directory | throw noWorkspaceAsked
  match ← found (filtering lister root) lister query.text with
  | .error message =>
    throw message
  | .ok records =>
    deliver (records.map Completion.Candidate.ofText)

/-- The source: filtered, of the category `workspace-file`, answered later by
the job `workspace-files`. -/
def source : Completion.Source :=
  Completion.Filtering.source sourceName category job

/-- The placement the arguments after a location carry, after the typed
text (`placedArguments`): `here` for none, and none for a word that names
no placement. -/
def openInOf : List Argument → Option OpenIn
  | _ :: rest => OpenIn.ofArguments? rest
  | [] => some .here

/-- The placement `call` carries: the one after the typed text when a
location is its argument (`openInOf`), else `here`. -/
def openInOfCall (call : Call) : Option OpenIn :=
  match Location.of? call.arguments with
  | some (_, rest) => openInOf rest
  | none => some .here

/-- What the command says of the arguments after the typed text when they
name no placement (`OpenIn.badPlacement`). -/
def badPlacement (arguments : List Argument) : String :=
  OpenIn.badPlacement name arguments

/-- The continuation's arguments after the answer, for a search of `root`
labelled `label` whose file opens as `openIn` says: `true` and the root,
then, for a placement other than `here`, its word and the label, the name a
new tab is given. -/
def continuationArguments (root : System.FilePath) (label : String) (openIn : OpenIn) :
    List Argument :=
  [.bool true, .str root.toString] ++
    if openIn == .here then [] else openIn.arguments ++ [.str label]

/-- The target the accepted file opens in, from `target`, for the arguments
after the root in the continuation (`continuationArguments`), the answer
`answer`: `target` itself for no placement or a blank answer, otherwise the
window `OpenIn.place` makes; or what is said instead. -/
def placed (target : Target) (answer : String) : List Argument → EditorM (Except String Target)
  | .str word :: .str label :: rest =>
    if answer.trimAscii.toString.isEmpty then return .ok target
    else
      match OpenIn.ofWord? word with
      | none => return .error (badPlacement (.str word :: .str label :: rest))
      | some openIn => do
        match ← openIn.place target.window.id label with
        | .error refusal =>
          return .error s!"{name}: {refusal.describe}"
        | .ok view =>
          match ← view.target with
          | .error refusal =>
            return .error s!"{name}: {refusal.describe}"
          | .ok made =>
            return .ok made
  | _ => return .ok target

/-- `find-file-in-workspace` ("The command", in the module docs): with an
answer, `true` and a root, it opens the answer under the root through
`open-file`, in the window its placement makes, if any; otherwise it opens
the prompt over what `searched` answers, or says why not. -/
def command (call : Call) : EditorM Unit := do
  match call.arguments with
  | .str answer :: .bool true :: .str root :: rest =>
    let answered : System.FilePath := answer
    -- One separator between the root and the answer, the root `/` too.
    let path := if answered.isAbsolute then answered else Process.inDirectory root answer
    match ← placed call.target answer rest with
    | .error said =>
      message said
    | .ok target =>
      unless ← runCommand FilesApi.openFileName { target, arguments := [.str path.toString] } do
        message s!"{FilesApi.openFileName}: no such command"
  | _ =>
    let some openIn := openInOfCall call
      | message (badPlacement ((Location.of? call.arguments).map (·.2.drop 1) |>.getD []))
    let (settings, _) ← RegistryRequest.ask .workspaceSettings
    let state ← editorState
    match searched state settings call with
    | .error said =>
      message said
    | .ok searched =>
      let opened ←
        prompt (promptLabel searched.label)
            { command := name
              arguments := continuationArguments searched.root searched.label openIn }
            searched.typed [.category category [source]] (place :=
            some { directory := some searched.root, home := state.home }) (context :=
            searched.lister.toArguments)
      if let .error refusal := opened then
        message s!"{name}: {refusal.describe}"

end Editor.Workspace.FindFile
