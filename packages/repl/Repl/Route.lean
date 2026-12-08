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
  buffer's name, the text, the send's ticket and the rows, written as the
  job `repl-route`'s arguments with repl-api's codec and read back whole.
- **Where a send came to** (`Delivery`): a backend and its context, no REPL
  serving the buffer, or a search whose job was refused, with the
  refusal's words.
- **Send order** (`Order`): each send whose route is planned is given a
  ticket in the order the commands ran (`Order.take`), and what it came to
  is handed back under its ticket (`Order.settle`), at once for a chosen
  backend and when its search's job finishes for a search. Only the run of
  settled tickets at the front is released, oldest first: so sends are
  delivered in the order they were sent, though the jobs that search for
  them finish in any order (docs/design/concurrency.md: jobs run in
  parallel). A ticket settled twice, or one never taken, releases nothing.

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
source buffer's name, the text, the send's ticket and the rows to
search. -/
structure Job where
  /-- The command that sent the text. -/
  sender : String
  /-- The number of the view it was sent from. -/
  view : Nat
  /-- The source buffer's name. -/
  buffer : String
  /-- The text to send. -/
  text : String
  /-- The send's ticket, its place in the order sends are delivered in
  (`Order`). -/
  ticket : Nat := 0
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
  [.str job.sender, .nat job.view, .str job.buffer, .str job.text, .nat job.ticket] ++
    array Search.toArguments job.rows

/-- A job off the front of `arguments`, and the rest. -/
def Job.take? : List Argument → Option (Job × List Argument)
  | .str sender :: .nat view :: .str buffer :: .str text :: .nat ticket :: rest => do
    let (rows, rest) ← array? Search.take? rest
    return ({ sender, view, buffer, text, ticket, rows }, rest)
  | _ => none

/-- The job `arguments` are, wholly. -/
def Job.ofArguments? (arguments : List Argument) : Option Job :=
  whole Job.take? arguments

/-- Where a send came to (the module docs). -/
inductive Delivery where
  /-- To the backend `name`, in `context`. -/
  | to (name : String) (context : Context)
  /-- To none: no REPL serves the buffer. -/
  | unserved
  /-- To none: the search's job was refused, for `words`. -/
  | refused (words : String)
  deriving DecidableEq, Repr, Inhabited

/-- Where a send came to, as arguments: its word, then a backend's name and
context, or a refusal's words. -/
def Delivery.toArguments : Delivery → List Argument
  | .to name context => .str "to" :: .str name :: context.toArguments
  | .unserved => [.str "unserved"]
  | .refused words => [.str "refused", .str words]

/-- Where a send came to, off the front of `arguments`, and the rest. -/
def Delivery.take? : List Argument → Option (Delivery × List Argument)
  | .str "to" :: .str name :: rest => do
    let (context, rest) ← Context.take? rest
    return (.to name context, rest)
  | .str "unserved" :: rest => some (.unserved, rest)
  | .str "refused" :: .str words :: rest => some (.refused words, rest)
  | _ => none

/-- The sends waiting to be delivered, in the order they were sent (the
module docs): the next ticket, and each ticket not yet released, oldest
first, with what it came to once that is known. -/
structure Order (α : Type) where
  /-- The ticket the next send is given. -/
  next : Nat := 0
  /-- The tickets not yet released, oldest first, each with what it came to,
  or none while that is not known. -/
  waiting : Array (Nat × Option α) := #[]
  deriving DecidableEq, Repr, Inhabited

/-- A ticket for the next send, and the order holding it, not yet settled. -/
def Order.take {α : Type} (order : Order α) : Nat × Order α :=
  (order.next,
    { order with
      next := order.next + 1, waiting := order.waiting.push (order.next, none) })

/-- Settles `ticket` with `value`: what is released, the run of settled
tickets at the front, oldest first, and the order without them. A ticket
not waiting, or settled already, changes nothing and releases nothing. -/
def Order.settle {α : Type} (order : Order α) (ticket : Nat) (value : α) : Array α × Order α :=
  if !order.waiting.any fun (held, found) => held == ticket && found.isNone then (#[], order)
  else
    let waiting :=
      order.waiting.map fun (held, found) =>
        if held == ticket then (held, some value) else (held, found)
    let released := (waiting.toList.takeWhile (·.2.isSome)).filterMap (·.2)
    (released.toArray, { order with waiting := waiting.extract released.length waiting.size })

/-- An order as arguments: the next ticket, then each waiting ticket and
whether it is settled, a settled one's value written by `write`. -/
def Order.toArguments {α : Type} (write : α → List Argument) (order : Order α) : List Argument :=
  .nat order.next ::
    array
      (fun (ticket, found) =>
        match found with
        | some value => .nat ticket :: .bool true :: write value
        | none => [.nat ticket, .bool false])
      order.waiting

/-- An order off the front of `arguments`, each settled value read by
`read?`, and the rest. -/
def Order.take? {α : Type} (read? : List Argument → Option (α × List Argument)) :
    List Argument → Option (Order α × List Argument)
  | .nat next :: rest => do
    let (waiting, rest) ←
      array?
          (fun
            | .nat ticket :: .bool true :: rest => do
              let (value, rest) ← read? rest
              return ((ticket, some value), rest)
            | .nat ticket :: .bool false :: rest => some ((ticket, none), rest)
            | _ => none)
          rest
    return ({ next, waiting }, rest)
  | _ => none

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
