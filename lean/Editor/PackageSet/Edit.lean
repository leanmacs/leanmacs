import Editor.Config.LakePackage
import Editor.PackageSet.Fingerprint

/-!
# Edits of a config's `lakefile.toml`

The text edits behind `:package-install`, `:package-remove` and
`:package-update <name> <rev>` (the package `package-set`, `packages/package-set/`;
`docs/design/packages.md`, "User package sets"). Each takes the
lakefile's text and its `[[require]]` tables as the last reload read them
with Lake's loader (`PackageSet.Facts`), and answers the new text or why
the edit is refused. Pure: `model-test` pins the exact texts
(`ModelTest.packageSetEditChecks`), and `config-test` reads each edited
text back with Lake's loader (`ConfigTest.packageSetEditChecks`).

## Where a table is

A table is found by its header line, `[[require]]`, the n-th header
holding the n-th require Lake read (`tables`). It runs to the last line
before the next header that is neither blank nor a comment: a comment
just before the next header is that table's. A lakefile whose requires are
not each a `[[require]]` table (an inline array) is refused: "edit it by
hand".

## The edits

- **Install** (`install`) adds a table: `name` and then `path`; `git` with
  an optional `rev`; or `scope` with an optional `version` for Reservoir.
  It goes just ahead of the first table, in the lakefile's order, whose
  name the package itself requires, so the package's own require of that
  name never wins over the user's: Lake resolves a root's requires last
  first, and a package's manifest entries come with it
  (`docs/design/packages.md`, "A config directory requires the core and
  the set"). It is inserted after the table before that one, so the
  comments just above that table stay with it, or, ahead of the first
  table, above that table's comments. With no such table it goes after the
  last require, or at the end with none. What the package requires is read
  from its own `lake-manifest.json`, the names it holds an entry of
  (`sharedNames`), inherited entries included: those are exactly the names
  whose resolution a package can win, and a manifest is JSON, read purely,
  where a lakefile may be a program. `editor-core` is never one, and a
  package with no manifest that can be read keeps the last place: it can
  win nothing. `installEdit` is the whole install, `install` through
  `withCoreEdit`, that `:package-install` and the executable's
  `require-package` mode make. A path package's manifest is read in its
  directory (`Require.ownManifestPath?`), a git one's fetched first
  (`Editor/PackageSet/Fetch.lean`); a Reservoir package's URL is
  Reservoir's to choose and only Lake resolves it, so it keeps the last
  place, and the build's require check still refuses a set it would make
  lose. A name already required is refused, and so is `editor-core` ("the
  core cannot be installed; the root requires it"): every edit takes the
  core's tables out first, so its name is never already required there,
  and the root's own is written after.
- **Remove** (`remove`) takes a require's table out, with one blank line
  after it. `editor-core` is refused ("the core cannot be removed"). A name
  the lakefile does not require is refused, unless the lakefile requires
  the shipped set by path and the name is one of that set's own requires:
  then the set's table is **expanded**, replaced by a table for each of the
  set's requires but that one and the core, a path made absolute against the set's
  directory (`docs/design/packages.md`, "A config directory requires the
  set").
- **Set a rev** (`setRev`) writes `rev = "<rev>"` into a git require's
  table, in place of the one there or after its `git` line. A require that
  is not a git dependency is refused, and so is `editor-core` ("the core
  cannot be given a rev; the root requires it by path").

## The core's require

Every edit writes the core's require at the lakefile's root
(`withCoreEdit`, the one composition the commands make each edit
through): `editor-core` by the directory of the
running editor's own core (`Running.coreDirectory`), as the **last**
require. Lake (4.35) resolves a root's requires last first, and the first
resolution of a name wins, a dependency's manifest entries with it; so
only a core required after every package takes precedence over a git core
a package names, and nothing is cloned (`docs/design/packages.md`, "A
config directory requires the core and the set"). Any `editor-core`
table is taken out before the edit, whatever its source, and the core's
added after the last `[[require]]` table once the edit is made, so an
installed package comes before it; when the edit changes nothing and the
lakefile's last require is already that directory, by a path relative to
the config directory or absolute (`isCoreAt`), with no other
`editor-core`, the text is left as it is by `withCoreEdit`, so a repaired
lakefile is a fixed point. So an edit repairs a lakefile an older
editor generated, which requires the set alone, or one edited by hand. A
remove's expansion of the shipped set leaves the core out: the root holds
it. `:package-update` with no rev edits nothing else, but writes the
lakefile `repair` answers first when it differs, so a set-only lakefile
is repaired before `lake update` resolves a git core a package names. An
editor that knows no directory of its core refuses every edit
(`noCoreDirectory`). A reload never rewrites a lakefile.
-/

namespace Editor.PackageSet

/-- The name of the core's Lake package, which no set can drop. -/
def coreName : String :=
  "editor-core"

/-- `text`'s lines, split at each line feed: a text ending in one has an
empty last line. -/
def linesOf (text : String) : Array String :=
  (text.splitOn "\n").toArray

/-- Whether `line` is a table header: it starts with `[` after its
indentation. -/
def isHeader (line : String) : Bool :=
  line.trimAscii.toString.startsWith "["

/-- Whether `line` is blank or a comment. -/
def isFiller (line : String) : Bool :=
  let trimmed := line.trimAscii.toString
  trimmed.isEmpty || trimmed.startsWith "#"

/-- The line range of each `[[require]]` table of `lines`, in order: its
header's index and the index after its last line ("Where a table is", in
the module docs). -/
def tables (lines : Array String) : Array (Nat × Nat) :=
  Id.run do
    let mut found := #[]
    for index in [0:lines.size] do
      if lines[index]!.trimAscii.toString == "[[require]]" then
        let mut stop := index + 1
        let mut next := index + 1
        while next < lines.size && !isHeader lines[next]! do
          if !isFiller lines[next]! then
            stop := next + 1
          next := next + 1
        found := found.push (index, stop)
    return found

/-- The lines of the table of `require`, with its path written as it is. -/
def Require.table (require : Require) : Array String :=
  let quoted := Config.LakePackage.quoted
  let field (key : String) (value : Option String) : Array String :=
    (value.map fun value => s!"{key} = {quoted value}").toArray
  #["[[require]]", s!"name = {quoted require.name}"] ++
    match require.source with
    | .path directory => #[s!"path = {quoted directory}"]
    | .git url rev subDir => #[s!"git = {quoted url}"] ++ field "rev" rev ++ field "subDir" subDir
    | .reservoir scope version =>
      field "scope" (if scope.isEmpty then none else some scope) ++ field "version" version

/-- The tables of `required` in `text`, paired with them, or why the
lakefile cannot be edited: its headers do not match the requires Lake
read. -/
def located (text : String) (required : Array Require) :
    Except String (Array String × Array (Require × Nat × Nat)) := do
  let lines := linesOf text
  let ranges := tables lines
  unless ranges.size == required.size do
    throw "its requires are not each a [[require]] table, so edit it by hand"
  return (lines, required.zip ranges)

/-- `lines` joined with line feeds. -/
def joined (lines : Array String) : String :=
  "\n".intercalate lines.toList

/-- The index of the first line of the comments just above the line
`index` of `lines`: `index` itself when the line above is no comment. -/
def commentsAbove (lines : Array String) (index : Nat) : Nat :=
  Id.run do
    let mut start := index
    while start > 0 && lines[start - 1]!.trimAscii.toString.startsWith "#" do
      start := start - 1
    return start

/-- The text with `require` added ("The edits", in the module docs): ahead
of the first table that requires a name of `ahead`, or after the last
require when none does. -/
def install (text : String) (required : Array Require) (require : Require)
    (ahead : Array String := #[]) : Except String String := do
  if require.name == coreName then
    throw "the core cannot be installed; the root requires it"
  if required.any (·.name == require.name) then
    throw s!"the lakefile already requires {require.name}"
  let (lines, tabled) ← located text required
  if let some index := tabled.findIdx? (ahead.contains ·.1.name) then
    -- Just after the table before it, so the comments just above the
    -- shared table, which are that table's, stay with it; above the first
    -- table's comments when it is the first.
    if index > 0 then
      let stop := tabled[index - 1]!.2.2
      return joined
          (lines.extract 0 stop ++ #[""] ++ require.table ++ lines.extract stop lines.size)
    let start := commentsAbove lines tabled[index]!.2.1
    return joined
        (lines.extract 0 start ++ require.table ++ #[""] ++ lines.extract start lines.size)
  match tabled.back? with
  | some (_, _, stop) =>
    return joined (lines.extract 0 stop ++ #[""] ++ require.table ++ lines.extract stop lines.size)
  | none =>
    let body := if text.isEmpty || text.endsWith "\n" then text else text ++ "\n"
    return body ++ "\n" ++ joined require.table ++ "\n"

/-- `lines` with the range `start` to `stop` replaced by `inserted`, and the
blank line after the range dropped when nothing is inserted. -/
def replaced (lines : Array String) (start stop : Nat) (inserted : Array String) : Array String :=
  let after :=
    if
        inserted.isEmpty && stop < lines.size && lines[stop]!.trimAscii.isEmpty &&
          stop + 1 < lines.size then
      stop + 1
    else stop
  lines.extract 0 start ++ inserted ++ lines.extract after lines.size

/-- The shipped set's `require` of `required`, when it is one by path: its
name is `set`. -/
def setRequire? (required : Array Require) (set : Option String) : Option (Require × String) := do
  let name ← set
  let require ← required.find? (·.name == name)
  let .path directory := require.source | none
  pure (require, directory)

/-- The text with the require `name` taken out, or the shipped set expanded
without it ("The edits", in the module docs). `config` is the config
directory, `set` the shipped set's name and `setRequired` that set's own
requires, as the reload read them. -/
def remove (text : String) (required : Array Require) (name : String) (config : String)
    (set : Option String) (setRequired : Array Require) : Except String String := do
  if name == coreName then
    throw "the core cannot be removed"
  let (lines, tabled) ← located text required
  if let some (_, start, stop) := tabled.find? (·.1.name == name) then
    return joined (replaced lines start stop #[])
  match setRequire? required set with
  | some (setRequire, directory) =>
    unless setRequired.any (·.name == name) do
      throw s!"the lakefile does not require {name}, and neither does {setRequire.name}"
    let setDirectory := normalise config directory
    -- The core is not expanded: the root already requires it (`withCoreEdit`).
    let kept :=
      (setRequired.filter fun (require : Require) =>
            require.name != name && require.name != coreName).map
        fun (require : Require) =>
        match require.source with
        | .path path => { require with source := .path (normalise setDirectory path) }
        | _ => require
    let some (_, start, stop) := tabled.find? (·.1.name == setRequire.name)
      | throw s!"the lakefile does not require {name}"
    let tables :=
      kept.foldl
        (fun (out : Array String) require =>
          (if out.isEmpty then out else out.push "") ++ require.table)
        #[]
    return joined (replaced lines start stop tables)
  | none =>
    throw s!"the lakefile does not require {name}"

/-- The text with the git require `name`'s `rev` set to `rev` ("The edits",
in the module docs). -/
def setRev (text : String) (required : Array Require) (name rev : String) : Except String String :=
  do
  if name == coreName then
    throw "the core cannot be given a rev; the root requires it by path"
  let (lines, tabled) ← located text required
  let some (require, start, stop) := tabled.find? (·.1.name == name)
    | throw s!"the lakefile does not require {name}"
  let .git .. := require.source | throw s!"{name} is not a git dependency, so it has no rev"
  let line := s!"rev = {Config.LakePackage.quoted rev}"
  let keyed (key : String) (index : Nat) : Bool :=
    let trimmed := lines[index]!.trimAscii.toString
    trimmed.startsWith key && (trimmed.drop key.length).trimAscii.startsWith "="
  match (List.range (stop - start)).map (· + start) |>.find? (keyed "rev") with
  | some index =>
    return joined (lines.set! index line)
  | none =>
    let at_ := ((List.range (stop - start)).map (· + start) |>.find? (keyed "git")).map (· + 1)
    let index := at_.getD stop
    return joined (lines.extract 0 index ++ #[line] ++ lines.extract index lines.size)

/-- The require of the running editor's core, by its directory `core`: what
every edit writes at the root of the lakefile ("The core's require", in the
module docs). -/
def coreRequire (core : String) : Require :=
  { name := coreName, source := .path core }

/-- Whether `require`, of the lakefile in the config directory `config`, is
the core's require by the directory `core`: `editor-core` by a path that
names it, relative to `config` or absolute (`namesCore`, as the
fingerprint and the build's core check decide). -/
def isCoreAt (config : String) (core : String) (require : Require) : Bool :=
  match require.name, require.source with
  | "editor-core", .path directory => namesCore config core directory
  | _, _ => false

/-- The text with every `editor-core` table taken out, whatever its
source, and the requires left, in order. -/
def withoutCore (text : String) (required : Array Require) :
    Except String (String × Array Require) := do
  let (lines, tabled) ← located text required
  let kept :=
    tabled.foldr
      (fun (require, start, stop) lines =>
        if require.name == coreName then replaced lines start stop #[] else lines)
      lines
  return (joined kept, required.filter (·.name != coreName))

/-- The text with the core's require by the directory `core` added after
its last `[[require]]` table, or at its end with none, as `install` adds
one. -/
def appendCore (text : String) (core : String) : String :=
  let lines := linesOf text
  let own := (coreRequire core).table
  match (tables lines).back? with
  | some (_, stop) => joined (lines.extract 0 stop ++ #[""] ++ own ++ lines.extract stop lines.size)
  | none =>
    let body := if text.isEmpty || text.endsWith "\n" then text else text ++ "\n"
    body ++ "\n" ++ joined own ++ "\n"

/-- Whether the lakefile of the config directory `config`, whose requires
are `required`, already holds the core's require by the directory `core`
as its last require, and no other `editor-core` (`isCoreAt`). -/
def coreInPlace (config core : String) (required : Array Require) : Bool :=
  (required.back?.map (isCoreAt config core)) == some true &&
    (required.filter (·.name == coreName)).size == 1

/-- Why an edit is refused by an editor that knows no directory of its
core. -/
def noCoreDirectory : String :=
  "this editor knows no directory of its core, so it cannot write the lakefile's editor-core require"

/-- The edit `edit` of the lakefile `text` of the config directory `config`,
whose requires are `required`, with the core's require at its root by the
running editor's core directory `core`, as its last require ("The core's
require", in the module docs): the edit made on the text with every
`editor-core` table taken out, whatever its source (`withoutCore`), and
the core's require added after its last `[[require]]` table once it is
made (`appendCore`), so a table the edit adds comes before it. When the
edit changes nothing and the lakefile already ends with the core's require
(`coreInPlace`), the text is answered as it is: a repaired lakefile is a
fixed point. Refused when the editor knows no core directory
(`noCoreDirectory`). Every package command's edit is made through it. -/
def withCoreEdit (config : String) (core : Option String) (text : String) (required : Array Require)
    (edit : String → Array Require → Except String String) : Except String String := do
  let some core := core | throw noCoreDirectory
  let (bare, others) ← withoutCore text required
  let edited ← edit bare others
  if edited == bare && coreInPlace config core required then
    return text
  return appendCore edited core

/-- The lakefile `text` of the config directory `config`, whose requires
are `required`, with the core's require at its root, last, by the running
editor's core directory `core`, and nothing else changed: `withCoreEdit`
with an edit that changes nothing, so a repaired lakefile is answered as
it is. What `:package-update` with no rev writes first when the lakefile
lacks it (the package `package-set`). -/
def repair (config : String) (core : Option String) (text : String) (required : Array Require) :
    Except String String :=
  withCoreEdit config core text required fun text _ => .ok text

/-- The names of `required` that a package whose own `lake-manifest.json`
is `manifest` requires itself: those its manifest holds an entry of
(`Fingerprint.entry?`, its names unquoted), its inherited entries among
them, `editor-core` never ("Install", in the module docs). None for a text
that is no manifest. -/
def sharedNames (required : Array Require) (manifest : String) : Array String :=
  (required.filter fun require =>
        require.name != coreName && (Fingerprint.entry? require.name manifest).isSome).map
    (·.name)

/-- `:package-install`'s edit of the lakefile `text` of the config
directory `config`, whose requires are `required`, for `require`, whose own
manifest's text is `manifest` when it could be read ("Install", in the
module docs): `install` through `withCoreEdit`, ahead of the first require
whose name the package itself requires (`sharedNames`), else after the
last, the core's require last. The one edit `:package-install` and the
executable's `require-package` mode both make. -/
def installEdit (config : String) (core : Option String) (text : String) (required : Array Require)
    (require : Require) (manifest : Option String) : Except String String :=
  withCoreEdit config core text required fun text others =>
    install text others require ((manifest.map (sharedNames others ·)).getD #[])

/-- The requires of the text `installEdit` writes when it installs `require`,
whose own manifest's text is `manifest`, in a lakefile whose requires are
`required`, for the running core at `core`, as Lake's loader reads them:
every `editor-core` taken out, `require` just ahead of the first require it
shares (`sharedNames`), else after the last, and the core's require
(`coreRequire`) last. What `:package-install` installs the next package
against when the reload has not yet read the text it wrote. -/
def installedRequires (core : String) (required : Array Require) (require : Require)
    (manifest : Option String) : Array Require :=
  let others := required.filter (·.name != coreName)
  let ahead := (manifest.map (sharedNames others ·)).getD #[]
  let at_ := (others.findIdx? (ahead.contains ·.name)).getD others.size
  (others.extract 0 at_ ++ #[require] ++ others.extract at_ others.size).push (coreRequire core)

/-- Where a package to install, `require`, has its own `lake-manifest.json`
to read in place, for the lakefile of the config directory `config`: in
its directory, made absolute against `config`, for a path require. None for
a git one, whose manifest is fetched first, and a Reservoir one, whose
place is Reservoir's to choose ("Install", in the module docs). -/
def Require.ownManifestPath? (config : String) (require : Require) : Option String :=
  match require.source with
  | .path directory => some s!"{normalise config directory}/lake-manifest.json"
  | _ => none

end Editor.PackageSet
