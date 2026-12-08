import Editor.Workspace
import ReplApi.Arguments
import ReplApi.Backend

/-!
# Where a send goes

The rule that picks the REPL backend a source buffer's text is sent to
(docs/design/repl.md, "Send to the REPL"), pure. It is a rule of the
backends' data, never a match on a language: a registration says which
buffers it serves (`Registration.serves`, a `ReplApi.Place`) and in which
language (`Registration.language`).

- **The source** (`Source`): the buffer's language, its file's directory
  (absolute) and the editor's config directory (none when the host has
  none), and, for each candidate, the context a session of it opened from
  the buffer starts in, or why there is none, as the sending command found
  it with `Repl.contextFor` before routing.
- **The candidates** (`candidates`): the registered backends whose `serves`
  is some place and whose `language` is the buffer's, sorted stably by
  `Place.precedence`, so the config directory comes first and registration
  order holds within one precedence. A buffer of no language has none.
- **The plan** (`plan`): a buffer that visits no file is served by none,
  since a place is a place of files; otherwise, walking the candidates in
  order:
  - a candidate whose context `contextFor` refused is skipped: no session
    of it can be opened from the buffer, so it serves it not;
  - a `configDirectory` candidate is decided at once: it is chosen
    (`Plan.chosen`, with its context) when the file's directory is under
    the config directory (`Workspace.holds`), and no marker is searched;
    this is the precedence rule, which sends a buffer of a config
    directory, a Lake package with a generated lakefile, to the editor's
    backend and never to a project's;
  - every `marked` candidate left becomes a row of `Plan.search`: its name,
    its context and the paths a marker may be at, from the context's
    directory (the file's directory for a session started in the editor)
    up to `/`, nearest first, each marker in order (`markerPaths`), the
    order the backend's own search tries them in;
  - with nothing chosen and no row, `Plan.unserved`: no REPL serves the
    buffer.
- **The search's job** (`Job`): the sending command's name, its view, the
  buffer's name, the text and the rows, written as the job `repl-route`'s
  arguments with repl-api's codec and read back whole.

The plan matches on `Place` exhaustively, since it must act on every
variant: a new place needs its own test here.

Pinned by `ReplTest.routeChecks`.
-/

namespace Repl.Route

open ReplApi
open ReplApi.Arguments
open Editor (Argument)

/-- A source buffer, as the rule reads it (the module docs). -/
structure Source where
  /-- The buffer's language, if it has one. -/
  language : Option String
  /-- Its file's directory, absolute, if it visits a file. -/
  directory : Option String
  /-- The editor's config directory, if the host has one. -/
  config : Option String
  /-- Each candidate's context, by the backend's name: the context a session
  of it opened from the buffer starts in, or why there is none. A candidate
  with no entry is refused. -/
  contexts : Array (String × Except String Context) := #[]
  deriving Repr, Inhabited

/-- A row of a search: a backend, the context its session starts in, and
the paths a marker of it may be at, in the order they are tried. -/
structure Search where
  /-- The backend's name. -/
  name : String
  /-- The context a session of it starts in. -/
  context : Context
  /-- The paths a marker may be at, in order. -/
  paths : Array String
  deriving DecidableEq, Repr, Inhabited

/-- Where a send goes (the module docs). -/
inductive Plan where
  /-- To the backend `name`, in `context`, decided at once. -/
  | chosen (name : String) (context : Context)
  /-- To the first of `rows` one of whose paths holds a file, searched in a
  job; to none when none does. -/
  | search (rows : Array Search)
  /-- To no backend: none serves the buffer. -/
  | unserved
  deriving DecidableEq, Repr, Inhabited

/-- What the job `repl-route` is handed: the sending command, its view, the
source buffer's name, the text and the rows to search. -/
structure Job where
  /-- The command that sent the text. -/
  sender : String
  /-- The number of the view it was sent from. -/
  view : Nat
  /-- The source buffer's name. -/
  buffer : String
  /-- The text to send. -/
  text : String
  /-- The rows to search, in order. -/
  rows : Array Search
  deriving DecidableEq, Repr, Inhabited

/-- A row as arguments: its name, its context and its paths. -/
def Search.toArguments (row : Search) : List Argument :=
  .str row.name :: row.context.toArguments ++ array (fun path => [.str path]) row.paths

/-- A path off the front of `arguments`, and the rest. -/
private def pathTake? : List Argument → Option (String × List Argument)
  | .str path :: rest => some (path, rest)
  | _ => none

/-- A row off the front of `arguments`, and the rest. -/
def Search.take? : List Argument → Option (Search × List Argument)
  | .str name :: rest => do
    let (context, rest) ← Context.take? rest
    let (paths, rest) ← array? pathTake? rest
    return ({ name, context, paths }, rest)
  | _ => none

/-- A job as its arguments. -/
def Job.toArguments (job : Job) : List Argument :=
  [.str job.sender, .nat job.view, .str job.buffer, .str job.text] ++
    array Search.toArguments job.rows

/-- The job `arguments` are, wholly. -/
def Job.ofArguments? (arguments : List Argument) : Option Job :=
  whole
    (fun
      | .str sender :: .nat view :: .str buffer :: .str text :: rest => do
        let (rows, rest) ← array? Search.take? rest
        return ({ sender, view, buffer, text, rows }, rest)
      | _ => none)
    arguments

/-- `items` sorted by `key`, keeping the order of items of the same key. -/
def stableSortBy {α : Type} (key : α → Nat) (items : Array α) : Array α :=
  (items.zipIdx.qsort fun (a, i) (b, j) => key a < key b || (key a == key b && i < j)).map (·.1)

/-- The registrations of `backends` that serve `source`'s language, sorted
stably by their place's precedence (the module docs). -/
def candidates (backends : Array Registration) (source : Source) : Array Registration :=
  let serving :=
    backends.filter fun backend => backend.serves.isSome && source.language == some backend.language
  stableSortBy (fun backend => (backend.serves.map Place.precedence).getD 0) serving

/-- `directory` and each directory above it up to `/`, nearest first; none
for a directory that is not absolute. -/
def directories (directory : String) : Array String :=
  if !directory.startsWith "/" then #[]
  else
    let parts := (directory.splitOn "/").filter (!·.isEmpty)
    ((List.range (parts.length + 1)).reverse.map fun count =>
        "/" ++ "/".intercalate (parts.take count)).toArray

/-- The paths a marker of `markers` may be at from `directory` (the module
docs): for each directory from it up to `/`, nearest first, each marker in
order. -/
def markerPaths (directory : String) (markers : Array String) : Array String :=
  (directories directory).flatMap fun held =>
    markers.map fun marker => if held == "/" then "/" ++ marker else held ++ "/" ++ marker

/-- The directory a search from `context` starts in: the context's own, or
`file`'s for a session started in the editor. -/
def searchedFrom (context : Context) (file : Option String) : Option String :=
  match context with
  | .editor => file
  | .directory path | .workspace path => some path

/-- The context `source` holds for the backend `name`, if `contextFor` found
one. -/
def contextOf (source : Source) (name : String) : Option Context :=
  match source.contexts.find? (·.1 == name) with
  | some (_, .ok context) => some context
  | _ => none

/-- Whether `source`'s file is under its config directory. -/
def inConfig (source : Source) : Bool :=
  match source.config, source.directory with
  | some config, some directory => !config.isEmpty && Editor.Workspace.holds ⟨config⟩ ⟨directory⟩
  | _, _ => false

/-- Where a send from `source` goes, over the registered `backends` (the
module docs). -/
def plan (backends : Array Registration) (source : Source) : Plan :=
  Id.run do
    if source.directory.isNone then
      return .unserved
    let mut rows : Array Search := #[]
    for backend in candidates backends source do
      let some context := contextOf source backend.name | continue
      match backend.serves with
      | some .configDirectory =>
        if inConfig source then
          return .chosen backend.name context
      | some (.marked markers) =>
        if let some directory := searchedFrom context source.directory then
          rows :=
            rows.push { name := backend.name, context, paths := markerPaths directory markers }
      | none =>
        pure ()
    return if rows.isEmpty then .unserved else .search rows

end Repl.Route
