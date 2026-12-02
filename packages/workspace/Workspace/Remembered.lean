import Editor.Api
import Editor.Json
import Editor.Workspace

/-!
# Remembered projects: the pure core

The editor-wide record of the projects whose workspaces the finder has
placed a buffer in, across runs, as Projectile's known projects are: what
the switcher of project-switching phase 3 lists. Written as plain values
over the workspace data (`Editor/Workspace.lean`); reading and writing its
file is `Workspace/RememberedDisk.lean`'s, and `project-forget` is
`Workspace/Forget.lean`'s.

## The document

One file under the editor's state directory, `<state>/remembered-projects.json`
(`storeFile`), beside `workspaces/` and `session/`. It is JSON
(`Document.render`, over `Json.render`), versioned as the working sets' file
is:

```json
{"version":1,"projects":[{"identity":{"remote":"github.com/o/r"},"name":"r",
  "workspaces":[{"root":"/r","used":7},{"root":"/w","used":5}]}]}
```

- **One record per project identity** (`Record`), never per path: its
  identity, one of `{"remote":s}`, `{"commonDir":path}`, `{"root":path}` or
  `{"declared":name}` (`identityJson`); its name; and each root of its
  workspaces that has been found (`Root`), each once.
- **`used` is a use order, not a clock time.** The job port has no wall
  clock, so a use sets the root's `used` to one more than the highest in
  the document, which carries across runs because it is read from the
  file. A record's `used` is its highest root's (`Record.used`).
- **A use** (`Document.use`) adds a record for a new identity, a root to the
  record of a known one, and otherwise marks the root most recently used;
  the `Bool` it answers says whether the document changed, which it does not
  when the root is already the most recently used of the whole document, so
  opening many files in one workspace changes it once.
- **A forget** (`Document.forget`) drops the record of an identity.
- A document that does not parse, or whose version is above `version`, is
  refused with why (`version 2 is newer than this editor's 1`).

## What the editor keeps while it runs

`Kept`, in the unscoped store `remembered-projects` (`store`): what is known
of the file (`Disk`: not read, being read, read, unreadable for a reason, or
kept in memory only), the document, the uses made while it is being read
(`pending`), the commands waiting for the read to finish (`waiting`), and
whether the memory-only sentence was said. The store has no restart codec:
the file is its persistence, so after a restart it is read again.

## The listing

`listed` is what a switcher lists: the document's projects, most recently
used first, each with its roots, most recently used first; then each root
config declares (`ConfigRoot`) that is not already there, under the
identity its config gives it (`.declared name`, or `.root path` with no
name): added to the record of that identity when there is one, and
otherwise an entry of its own with no use. Config's roots are never written
to the document, since config is read live. A root whose directory is gone
stays listed.

## Telling projects apart

A prompt over remembered projects, `project-switch`'s or `project-forget`'s,
shows each by its name, or, when two it lists share the name, as
`name (<identity>)` (`candidateText`), and resolves an answer to the
candidate of exactly that text, and otherwise to the first its category's
style matches (`resolveNamed`). Each command chooses only its category and
its order.

Pinned by `WorkspaceTest.rememberedChecks`.
-/

namespace Editor.Workspace.Remembered

/-- The version of the document this editor writes, and the newest it
reads. -/
def version : Nat :=
  1

/-- A root of a workspace of a remembered project, and when it was last used,
as a use order. -/
structure Root where
  /-- The workspace's root. -/
  root : System.FilePath
  /-- When it was last used: higher is more recent. -/
  used : Nat
  deriving DecidableEq, Repr, Inhabited

/-- A remembered project: its identity, its name and the roots of its
workspaces that have been found. -/
structure Record where
  /-- What identifies it. -/
  identity : Project.Identity
  /-- Its name. -/
  name : String
  /-- The roots of its workspaces that have been found, each once. -/
  workspaces : Array Root := #[]
  deriving DecidableEq, Repr

instance : Inhabited Record :=
  ⟨{ identity := .root "/", name := "" }⟩

/-- The remembered projects, as their file holds them. -/
structure Document where
  /-- The version it was written in. -/
  version : Nat := Remembered.version
  /-- The records, one per identity. -/
  projects : Array Record := #[]
  deriving DecidableEq, Repr

instance : Inhabited Document :=
  ⟨{}⟩

/-- When the record was last used: its most recently used root's. -/
def Record.used (record : Record) : Nat :=
  record.workspaces.foldl (fun highest root => max highest root.used) 0

/-- The record's roots, most recently used first. -/
def Record.recent (record : Record) : Array Root :=
  record.workspaces.qsort (·.used > ·.used)

/-- The record's most recently used root, if it has one. -/
def Record.latest? (record : Record) : Option System.FilePath :=
  record.recent[0]?.map (·.root)

/-- The highest `used` of the document: none used is 0. -/
def Document.highest (document : Document) : Nat :=
  document.projects.foldl (fun highest record => max highest record.used) 0

/-- The document's records, most recently used first. -/
def Document.recent (document : Document) : Array Record :=
  document.projects.qsort (·.used > ·.used)

/-- `document` once the workspace at `root` of `project` is used ("The
document", in the module docs), and whether that changed it. -/
def Document.use (document : Document) (project : Project) (root : System.FilePath) :
    Document × Bool :=
  let next := document.highest + 1
  match document.projects.find? (·.identity == project.identity) with
  | none =>
    ({ document with
        projects :=
          document.projects.push
            { identity := project.identity, name := project.name
              workspaces := #[{ root, used := next }] } },
      true)
  | some record =>
    let current := record.workspaces.find? (·.root == root)
    if current.map (·.used) == some document.highest && record.name == project.name then
      (document, false)
    else
      let workspaces :=
        if current.isSome then
          record.workspaces.map fun kept =>
            if kept.root == root then { root, used := next } else kept
        else record.workspaces.push { root, used := next }
      ({ document with
          projects :=
            document.projects.map fun kept =>
              if kept.identity == project.identity then
                { kept with
                  name := project.name, workspaces }
              else kept },
        true)

/-- `document` with the record of `identity` dropped. -/
def Document.forget (document : Document) (identity : Project.Identity) : Document :=
  { document with projects := document.projects.filter (·.identity != identity) }

/-! ## The document as JSON -/

/-- An identity as JSON: an object of one member, named by its kind. -/
def identityJson : Project.Identity → Json.Value
  | .remote normalised => .object #[("remote", .string normalised)]
  | .commonDir path => .object #[("commonDir", .string path.toString)]
  | .root path => .object #[("root", .string path.toString)]
  | .declared name => .object #[("declared", .string name)]

/-- The identity a JSON value is, or why it is none. -/
def identityOfJson? : Json.Value → Except String Project.Identity
  | .object #[("remote", .string normalised)] => .ok (.remote normalised)
  | .object #[("commonDir", .string path)] => .ok (.commonDir path)
  | .object #[("root", .string path)] => .ok (.root path)
  | .object #[("declared", .string name)] => .ok (.declared name)
  | _ => .error "identity is not one"

/-- A root as JSON. -/
def Root.toJson (root : Root) : Json.Value :=
  .object #[("root", .string root.root.toString), ("used", .number (toString root.used))]

/-- A record as JSON. -/
def Record.toJson (record : Record) : Json.Value :=
  .object
    #[("identity", identityJson record.identity), ("name", .string record.name),
      ("workspaces", .array (record.workspaces.map (·.toJson)))]

/-- The document as JSON. -/
def Document.toJson (document : Document) : Json.Value :=
  .object
    #[("version", .number (toString document.version)),
      ("projects", .array (document.projects.map (·.toJson)))]

/-- The document as the text of its file. -/
def Document.render (document : Document) : String :=
  Json.render document.toJson

/-- The string member `name` of `value`, or why there is none. -/
def stringOf (value : Json.Value) (name : String) : Except String String :=
  match value.field? name with
  | some (.string text) => .ok text
  | _ => .error s!"{name} is not a string"

/-- The natural number member `name` of `value`, or why there is none. -/
def natOf (value : Json.Value) (name : String) : Except String Nat :=
  match value.field? name with
  | some (.number text) =>
    match text.toNat? with
    | some number => .ok number
    | none => .error s!"{name} is not a natural number"
  | _ => .error s!"{name} is not a number"

/-- The array member `name` of `value`, or why there is none. -/
def arrayOf (value : Json.Value) (name : String) : Except String (Array Json.Value) :=
  match value.field? name with
  | some (.array items) => .ok items
  | _ => .error s!"{name} is not an array"

/-- A root from JSON, or why it is not one. -/
def Root.ofJson? (value : Json.Value) : Except String Root := do
  return { root := ← stringOf value "root", used := ← natOf value "used" }

/-- A record from JSON, or why it is not one. -/
def Record.ofJson? (value : Json.Value) : Except String Record := do
  let some identity := value.field? "identity" | throw "identity is missing"
  return {
      identity := ← identityOfJson? identity, name := ← stringOf value "name"
      workspaces := ← (← arrayOf value "workspaces").mapM Root.ofJson? }

/-- A document from JSON, or why it is not one: a version above `version`
is refused first. -/
def Document.ofJson? (value : Json.Value) : Except String Document := do
  let found ← natOf value "version"
  if found > Remembered.version then
    throw s!"version {found} is newer than this editor's {Remembered.version}"
  return { version := found, projects := ← (← arrayOf value "projects").mapM Record.ofJson? }

/-- The document the bytes of its file hold, or why they hold none. -/
def Document.read (bytes : ByteArray) : Except String Document := do
  Document.ofJson? (← Json.parse bytes)

/-! ## What the editor keeps while it runs -/

/-- What is known of the file on disk. -/
inductive Disk where
  /-- Not read yet in this run. -/
  | notRead
  /-- Its load is under way. -/
  | reading
  /-- Read: what is kept is what is on disk, and is written back. -/
  | read
  /-- The file could not be read, for `reason`: it is never written over. -/
  | unreadable (reason : String)
  /-- There is no state directory: the projects live in memory only. -/
  | memoryOnly
  deriving DecidableEq, Repr, Inhabited

/-- What the editor keeps of the remembered projects while it runs. -/
structure Kept where
  /-- What is known of the file on disk. -/
  disk : Disk := .notRead
  /-- The remembered projects. -/
  document : Document := {}
  /-- The uses made while the file is not read yet, in order. -/
  pending : Array (Project × System.FilePath) := #[]
  /-- The commands to run again once the file is read, in order. -/
  waiting : Array Invocation := #[]
  /-- Whether the memory-only sentence was said. -/
  said : Bool := false
  deriving DecidableEq, Repr, Inhabited

/-- The value of the field `name` of `fields`. -/
def fieldOf (fields : List (String × Value)) (name : String) : Option Value :=
  (fields.find? (·.1 == name)).map (·.2)

/-- What is known of the file, as a tree. -/
def Disk.encode : Disk → Value
  | .notRead => .str "notRead"
  | .reading => .str "reading"
  | .read => .str "read"
  | .unreadable reason => .list [.str "unreadable", .str reason]
  | .memoryOnly => .str "memoryOnly"

/-- What is known of the file, from a tree. -/
def Disk.decode? : Value → Option Disk
  | .str "notRead" => some .notRead
  | .str "reading" => some .reading
  | .str "read" => some .read
  | .list [.str "unreadable", .str reason] => some (.unreadable reason)
  | .str "memoryOnly" => some .memoryOnly
  | _ => none

/-- A command's argument as a tree. -/
def argumentEncode : Argument → Value
  | .nat value => .nat value
  | .int value => .int value
  | .str value => .str value
  | .bool value => .bool value

/-- A command's argument from a tree. -/
def argumentDecode? : Value → Option Argument
  | .nat value => some (.nat value)
  | .int value => some (.int value)
  | .str value => some (.str value)
  | .bool value => some (.bool value)
  | _ => none

/-- An invocation as a tree. -/
def invocationEncode (invocation : Invocation) : Value :=
  .record
    [("command", .str invocation.command),
      ("arguments", .list (invocation.arguments.map argumentEncode))]

/-- An invocation from a tree. -/
def invocationDecode? : Value → Option Invocation
  | .record [("command", .str command), ("arguments", .list arguments)] => do
    return { command, arguments := ← arguments.mapM argumentDecode? }
  | _ => none

/-- An optional path as a tree. -/
def pathEncode : Option System.FilePath → Value
  | some path => .str path.toString
  | none => .null

/-- An optional path from a tree. -/
def pathDecode? : Value → Option (Option System.FilePath)
  | .str path => some (some path)
  | .null => some none
  | _ => none

/-- A use waiting for the read, as a tree: the project's identity (as its
JSON's text), name, remote and common git directory, and the root. -/
def useEncode : Project × System.FilePath → Value
  | (project, root) =>
    .record
      [("identity", .str (Json.render (identityJson project.identity))),
        ("name", .str project.name), ("remote", (project.remote.map Value.str).getD .null),
        ("commonDir", pathEncode project.commonDir), ("root", .str root.toString)]

/-- A use waiting for the read, from a tree. -/
def useDecode? : Value → Option (Project × System.FilePath)
  |
  .record
      [("identity", .str identity), ("name", .str name), ("remote", remote),
        ("commonDir", commonDir), ("root", .str root)] =>
    do
    let identity ← ((Json.parse identity.toUTF8).bind identityOfJson?).toOption
    let remote ←
      match remote with
      | .str text =>
        some (some text)
      | .null =>
        some none
      | _ =>
        none
    return ({ identity, name, remote, commonDir := ← pathDecode? commonDir }, root)
  | _ => none

/-- What the editor keeps, as a tree: the document as its file's text. -/
def Kept.encode (kept : Kept) : Value :=
  .record
    [("disk", kept.disk.encode), ("document", .str kept.document.render),
      ("pending", .list (kept.pending.toList.map useEncode)),
      ("waiting", .list (kept.waiting.toList.map invocationEncode)), ("said", .bool kept.said)]

/-- What the editor keeps, from a tree. -/
def Kept.decode? : Value → Option Kept
  |
  .record
      [("disk", disk), ("document", .str document), ("pending", .list pending),
        ("waiting", .list waiting), ("said", .bool said)] =>
    do
    return {
        disk := ← Disk.decode? disk, document := ← (Document.read document.toUTF8).toOption
        pending := ← pending.toArray.mapM useDecode?
        waiting := ← waiting.toArray.mapM invocationDecode?, said }
  | _ => none

/-- The remembered projects, as the unscoped store keeps them while the
editor runs: no restart codec, since the file is their persistence. -/
def store : Store Kept :=
  { name := "remembered-projects", version := 1, initial := {}, encode := Kept.encode
    decode := Kept.decode? }

/-- What `state` keeps of the remembered projects. -/
def keptOf (state : EditorState) : Kept :=
  state.workspaces.getUnscoped store

/-- Has the editor keep `kept` of the remembered projects. -/
def setKept (kept : Kept) : EditorM Unit :=
  Workspace.setUnscoped store kept

/-! ## The listing -/

/-- A project a switcher lists: its identity, its name, its roots, most
recently used first, and when it was last used, none for a root config
declares that was never used. -/
structure Entry where
  /-- What identifies it. -/
  identity : Project.Identity
  /-- Its name. -/
  name : String
  /-- Its roots, most recently used first. -/
  roots : Array System.FilePath
  /-- When it was last used; none when never. -/
  used : Option Nat
  deriving DecidableEq, Repr

/-- What a switcher lists ("The listing", in the module docs): the kept
projects, most recently used first, then config's `roots` not among them,
each added to the entry of its identity or an entry of its own. -/
def listed (kept : Kept) (roots : Array ConfigRoot) : Array Entry :=
  let entries : Array Entry :=
    kept.document.recent.map fun record =>
      { identity := record.identity, name := record.name
        roots := record.recent.map (·.root), used := some record.used }
  roots.foldl
    (fun (entries : Array Entry) declared =>
      let root := Process.trimmed declared.root
      let project := Project.of root none none declared.project
      if entries.any (·.identity == project.identity) then
        entries.map fun entry =>
          if entry.identity == project.identity && !entry.roots.contains root then
            { entry with roots := entry.roots.push root }
          else entry
      else
        entries.push
          { identity := project.identity, name := project.name, roots := #[root], used := none })
    entries

/-! ## Telling projects apart -/

/-- How a prompt over remembered projects shows the project called `name`
of `identity` among projects called `names`: by its name, or, when two of
`names` are `name`, as `name (<identity>)`. `project-switch` and
`project-forget` show their candidates by it. -/
def candidateText (names : Array String) (name : String) (identity : Project.Identity) : String :=
  if (names.filter (· == name)).size > 1 then s!"{name} ({identity.describe})" else name

/-- What `text` names among the candidates `all` of a prompt of `category`,
each with what it shows: the candidate of exactly that text, and otherwise
the first, in `all`'s order, the category's style matches it with; `none`
when none matches. `project-switch` and `project-forget` resolve an answer
by it. -/
def resolveNamed (category : String) (all : Array (α × Completion.Candidate)) (text : String) :
    EditorM (Option α) := do
  if let some (value, _) := all.find? (·.2.text == text) then
    return some value
  let hits ← matchByCategory category text (all.map (·.2.text))
  return (hits[0]?.bind (all[·.index]?)).map (·.1)

/-! ## Where it is kept, and what is said -/

/-- The file the remembered projects are kept in under the state directory
`state`. -/
def storeFile (state : System.FilePath) : System.FilePath :=
  state / "remembered-projects.json"

/-- What is said when the file at `path` cannot be read, for `reason`. -/
def unreadableSentence (path : System.FilePath) (reason : String) : String :=
  s!"remembered projects: {path} cannot be read: {reason}; it is left as it is"

/-- What is said when a save of the file was refused, for `reason`. -/
def notSavedSentence (reason : String) : String :=
  s!"remembered projects not saved: {reason}"

/-- What is said once a run when there is no state directory. -/
def memoryOnlySentence : String :=
  "remembered projects are kept for this run only: no state directory"

end Editor.Workspace.Remembered
