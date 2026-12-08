import Editor.Extension
import Editor.Job
import ReplApi.Session

/-!
# The backend point

A backend the REPL can start sessions of, registered at the extension
point `ReplApi.Backend` (`Extension.add`) from a package's `setup` or
config's, and chosen by its name (`Backend.named`): the latest registered
under that name, so config's backend of a package's name replaces the
package's (`docs/design/extension-points.md`, "A hook, or a choice").

- **The registration** (`Registration`, plain data): the backend's name,
  the language its input is written in, what its sessions are started in,
  the minor mode its buffers get, if any, the characters after which the
  REPL asks it for completions, the command its items' URLs run, if
  any, and the source buffers it serves (`serves`, a `Place`), if any,
  which the REPL's send commands route by, trying the places in
  `Place.precedence`'s order.
- **The operations**, each a `JobM` request keyed by the backend's number
  for the session, as a session of `agents-api` is: `start`, `next`, the
  long poll of the session's events, `order`, and `ask`, the query. The
  REPL runs a session as one long-lived job registered over the point
  (`Extension.workJob ReplApi.Backend …`): it starts the session and loops
  on `next`, and other jobs send it orders.
- **The listing** (`Backend.registered`, pure `Backend.list`): each name
  once, at the place of its first registration, with the latest value of
  that name, as `EnvironmentApi.DirectorySource.ordered` keeps a name, so
  config's replacement keeps the package's place in the REPL's prompt.
-/

namespace ReplApi

/-- Where the source buffers a backend serves are (docs/design/repl.md, "Send
to the REPL"). -/
inductive Place where
  /-- Under the editor's config directory (`EditorState.packageSet.config`). -/
  | configDirectory
  /-- In or below a directory that holds one of `markers`: looked for from the
  directory a session opened from the buffer starts in, up to `/`. -/
  | marked (markers : Array String)
  deriving DecidableEq, Repr, Inhabited

/-- The order the REPL tries places in, lowest first: the config directory
before any marker, since a config directory is itself a Lake package with a
generated lakefile (docs/design/lean-runtime.md, "A config directory is a
small Lake package"). Data the REPL reads, not a match it writes. -/
def Place.precedence : Place → Nat
  | .configDirectory => 0
  | .marked _ => 1

/-- The paths a marker of `markers` may be at from `start`, in the order
they are tried: for `start` and each directory above it up to `/`, nearest
first, each marker in order. A start that is not absolute has none, and
trailing separators are dropped. The one walk of a `marked` place: the
REPL's route searches these paths, and a backend's own search for its
markers (`lean-project`'s lakefile) tries the same. -/
def Place.markerPaths (start : String) (markers : Array String) : Array String :=
  if !start.startsWith "/" then #[]
  else
    let parts := (start.splitOn "/").filter (!·.isEmpty)
    ((List.range (parts.length + 1)).reverse.toArray.flatMap fun count =>
      markers.map fun marker => "/" ++ "/".intercalate (parts.take count ++ [marker]))

/-- What a backend says of itself: plain data, which the REPL lists. -/
structure Registration where
  /-- Its name, which a choice finds it by. -/
  name : String
  /-- The language its input is written in, which the REPL's input region
  takes its mode from. -/
  language : String
  /-- What its sessions are started in. -/
  startsIn : StartsIn
  /-- The minor mode its buffers get, for keys of its own; none for none. -/
  minorMode : Option String := none
  /-- The characters after which the REPL asks it for completions. -/
  completionTriggers : Array Char := #[]
  /-- The command each link of its items whose target is a URL runs, with the
  URL as its one argument, in place of opening it: a guard of its own on
  the URLs its sessions write; none opens them as any link. -/
  urlCommand : Option String := none
  /-- The source buffers it serves, which the REPL's send commands route to
  it: those whose language is `language` and which lie in the place; none
  serves no source buffer. -/
  serves : Option Place := none
  deriving DecidableEq, Repr, Inhabited

/-- A backend: its registration and its operations. The extension point, a
choice by name. -/
structure Backend extends Registration where
  /-- Starts a session: the session, or why there is none, a resume of an
  id it does not hold among the reasons (`Refusal.cannotResume`). -/
  start : Start → Editor.JobM (Except Refusal Started)
  /-- Waits for the session's next events: a batch of at least one, or why
  there is none, the session having ended among the reasons. A long poll. -/
  next : Nat → Editor.JobM (Except Refusal Batch)
  /-- Hands the session an order, from any job, and waits until it is
  taken. -/
  order : Nat → Order → Editor.JobM (Except Refusal Unit)
  /-- Answers a query about the session, sending no event and changing
  nothing of it. -/
  ask : Nat → (query : Query) → Editor.JobM (Except Refusal query.Reply)
  deriving TypeName

namespace Backend

/-- The latest of `backends` named `name`, as a choice reads the point: so
config's, registered after a package's, replaces it. -/
def choose (backends : Array Backend) (name : String) : Option Backend :=
  backends.findRev? (·.name == name)

/-- `backends` in registration order, each name once, at the place of its
first registration, with the latest value of that name: the listing's
rule. -/
def list (backends : Array Backend) : Array Backend :=
  backends.foldl
    (fun kept backend =>
      match kept.findIdx? (·.name == backend.name) with
      | some index => kept.set! index backend
      | none => kept.push backend)
    #[]

/-- The backend registered under `name`, the latest of that name. -/
def named (name : String) : Editor.EditorM (Option Backend) :=
  Editor.Extension.named Backend (·.name) name

/-- Every backend registered, as the listing's rule keeps them (`list`). -/
def registered : Editor.EditorM (Array Backend) := do
  return list (← Editor.Extension.values Backend)

end Backend

end ReplApi
