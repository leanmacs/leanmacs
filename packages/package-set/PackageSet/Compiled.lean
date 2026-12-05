import Editor.Api
import Editor.Package
import Editor.PackageSet.Build
import Editor.PackageSet.Edit
import Editor.PackageSet.Fetch

/-!
# The `package-set` package: a user's package set, from the editor

The default package that edits a user's package set and builds it
(`docs/design/packages.md`, "User package sets"), a module of the Lake
package `package-set` (`packages/package-set/`) since the
features-as-packages roadmap's phase 8; its declarations keep their names
(`Editor.PackageSet.…`). It registers the job `package-build` and the two
commands its posts run, which are the core's (`buildWork`,
`startedCommand`, `outputCommand`, `lean/Editor/PackageSet/Build.lean`),
three commands with ex names that edit the config's `lakefile.toml`
(`lean/Editor/PackageSet/Edit.lean`), and the two jobs they start: the
edit job `package-edit` and the install job `package-install`. The reload asks for a build and the
hosts start that job by the name the core declares (`buildJob`), so an
editor without this package builds no changed lakefile.

- **`:package-install <name> <source> [<rev>]`** (`installName`) adds a
  require: a path (starting with `/`, `~` or `.`), a git repository (a url
  with `://`, or `git@…`) with an optional rev, or `<scope>/<name>
  [<version>]` for Reservoir. It places the package just ahead of the
  first require whose name the package itself requires, else after the
  last (`installEdit`, `lean/Editor/PackageSet/Edit.lean`, "The edits"),
  reading what it requires from its own `lake-manifest.json`. So a path or
  git package's install runs the job `package-install` (`installWork`)
  first, which reads that manifest (`installedManifest`,
  `lean/Editor/PackageSet/Fetch.lean`: in place for a path, fetched into
  `<config>/.lake/package-install/<name>` for git) and then, on the
  editor, makes the edit and starts the edit job; a manifest that cannot be fetched is said, `package-install:
  <why>`, and nothing is written. A Reservoir package's edit is made at
  once, after the last require. What is refused whatever the package
  requires (a name already required, the core, an editor with no core
  directory) is said at once, before anything is fetched. Each install's
  job runs under a key of its package's name (`installKey`), with a scratch
  directory of its own: installs of different packages run side by side
  and each takes effect, and a second install of the same name replaces
  the first, whose leftover scratch directory the second's removal before
  its fetch takes away. An install's edit is made against the lakefile as
  the last reload read it, or, when installs since have written it and no
  reload has read the package set since the first of them
  (`PackageSet.Running.reads`, a count of the reloads, for the text alone
  cannot tell a lakefile put back as it was and read again from one never
  read), against the last text they wrote, with the requires that text has
  (`installBase`, over `pendingStore`, an unscoped value;
  `installedRequires`). Any reload ends the chain, so a package the user
  took out again is never brought back by the next install. So its text
  holds every install of that chain, and its edit job accepts the file holding the reload's text or
  any text the chain wrote; it cancels a chained edit not yet written,
  whose package it holds, and its line names every package of the chain:
  `package-install: added <a>, <b>; reloading`. An edit job is not
  cancelled by an install, nor an install by an edit; a `:package-remove`
  or `:package-update` written between leaves the chain's next edit
  refused as a lakefile changed since the reload.
- **`:package-remove <name>`** (`removeName`) drops a require, or a
  package of the shipped set the lakefile requires.
- **`:package-update [<name> [<rev>]]`** (`updateName`): with a rev it
  sets the require's rev; otherwise it starts the build in update mode,
  `lake update` for the named package or for every git and Reservoir one,
  with no edit of the lakefile: the manifest pins which revision. A
  lakefile without the core's require at its root, last (one an older
  editor generated, which requires the set alone), is repaired first
  instead (`repair`, `lean/Editor/PackageSet/Edit.lean`), through the edit job,
  and nothing is updated: `lake update` would resolve the git core a
  package names, cloning it, before the build's core check refused it.
  The edit's line says to run it again.

Every edit writes the core's require at the lakefile's root, as its last
require, by the running editor's core directory (`withCoreEdit`,
`lean/Editor/PackageSet/Edit.lean`, "The core's require"), so each repairs a
lakefile without it; an editor that knows no core directory refuses
them: `<command>: this editor knows no directory of its core, so it
cannot write the lakefile's editor-core require`.

An edit is computed from the lakefile as the last reload read it
(`EditorState.packageSet.facts`) and written by the job `package-edit`
(`editWork`), which reads the file again first and refuses one that has
changed since: `<command>: the lakefile changed since the last reload;
:reload and try again`. The job's command then asks for a reload
(`reloadConfig`), and the reload compares the fingerprints and starts the
build. A `lakefile.lean` is refused: the commands edit `lakefile.toml`
only.

Pinned by `PackageSetTest.packageSetCommandChecks`, on the kit's hosted
driver over the models; the build itself by the core's
`ModelTest.packageSetBuildChecks`.
-/

namespace Editor.PackageSet

/-- The command and ex name that adds a require. -/
def installName : String :=
  "package-install"

/-- The command and ex name that drops a require. -/
def removeName : String :=
  "package-remove"

/-- The command and ex name that updates a package. -/
def updateName : String :=
  "package-update"

/-- The job that writes an edited lakefile. -/
def editJob : String :=
  "package-edit"

/-- The job that reads a package's own manifest before `:package-install`
places it, and the key it runs under. -/
def installJob : String :=
  "package-install"

/-- The words of a command's text argument. -/
def wordsOf (call : Call) : List String :=
  match call.arguments with
  | .str text :: _ => (text.splitOn " ").filter (!·.isEmpty)
  | _ => []

/-- What `:package-install` takes. -/
def installUsage : String :=
  "give <name> <path>, <name> <git url> [<rev>], or <scope>/<name> [<version>]"

/-- The Reservoir require `qualified`, `<scope>/<name>`, names, at
`version`; none when it is not of that form. -/
def reservoirOf? (qualified : String) (version : Option String) : Option Require :=
  match qualified.splitOn "/" with
  | [scope, name] =>
    if scope.isEmpty || name.isEmpty || qualified.startsWith "." || qualified.startsWith "~" then
      none
    else some { name, source := .reservoir scope version }
  | _ => none

/-- The require `name` from `source`, with `rev`, where `home` is what `~`
names: a path, or a git repository. -/
def sourced (home : Option String) (name source : String) (rev : Option String) :
    Except String Require :=
  if source.startsWith "~/" then
    match home with
    | some home => .ok { name, source := .path (home ++ (source.drop 1).toString) }
    | none => .error "~ names no home directory here"
  else
    if source.startsWith "/" || source.startsWith "." then
      if rev.isSome then .error "a path dependency takes no rev"
      else .ok { name, source := .path source }
    else
      if (source.splitOn "://").length > 1 || source.startsWith "git@" then
        .ok { name, source := .git source rev none }
      else .error installUsage

/-- The require `:package-install`'s words name, or why they name none
(the module docs give the forms). -/
def requireOf (home : Option String) : List String → Except String Require
  | [first] =>
    match reservoirOf? first none with
    | some require => .ok require
    | none => .error installUsage
  | [first, second] =>
    match reservoirOf? first (some second) with
    | some require => .ok require
    | none => sourced home first second none
  | [name, source, rev] => sourced home name source (some rev)
  | _ => .error installUsage

/-- The lakefile's text and requires as the last reload read them, or why
the command `command` cannot edit it. -/
def editable (command : String) : EditorM (Option (String × Array Require)) := do
  match (← editorState).packageSet.facts.lakefile with
  | .toml text required =>
    return some (text, required)
  | .lean _ =>
    message
        s!"{command}: this config's lakefile is a lakefile.lean, and the package commands edit lakefile.toml only"
    return none
  | .absent =>
    message s!"{command}: the config directory has no lakefile.toml"
    return none
  | .unreadable why =>
    message s!"{command}: the lakefile cannot be read: {why}"
    return none

/-- Starts the job that writes `edited` over the lakefile, whose text was
`text`, for `command`, saying `done` once written. -/
def writeEdit (command text edited done : String) (also : Array String := #[]) : EditorM Unit := do
  let config := (← editorState).packageSet.config
  let path := config ++ "/" ++ Config.LakePackage.lakefileName
  if let .error refusal←
      startJob editJob
        ([.str command, .str path, .str text, .str edited, .str done] ++ also.toList.map .str)
        (key := some editJob) then
    message s!"{command}: {refusal.describe}"

/-- Answers an edit: the new text written, or the refusal said. -/
def edit (command : String) (answer : Except String String) (text done : String) : EditorM Unit :=
  do
  match answer with
  | .ok edited =>
    writeEdit command text edited done
  | .error why =>
    message s!"{command}: {why}"

/-- The fields of `require` as plain texts: its name, its kind and its
fields, none written as an empty text. -/
def requireFields (require : Require) : List String :=
  require.name ::
    match require.source with
    | .path directory => ["path", directory]
    | .git url rev subDir => ["git", url, rev.getD "", subDir.getD ""]
    | .reservoir scope version => ["reservoir", scope, version.getD ""]

/-- The require whose fields are `fields` (`requireFields`); none for any
other texts. -/
def ofRequireFields? (fields : List String) : Option Require :=
  let given (value : String) : Option String := if value.isEmpty then none else some value
  match fields with
  | [name, "path", directory] => some { name, source := .path directory }
  | [name, "git", url, rev, subDir] => some { name, source := .git url (given rev) (given subDir) }
  | [name, "reservoir", scope, version] => some { name, source := .reservoir scope (given version) }
  | _ => none

/-- The install job's arguments for the config directory `config` and the
require `require` (`requireFields`). -/
def installArguments (config : String) (require : Require) : List Argument :=
  (config :: requireFields require).map .str

/-- The config directory and the require of the install job's arguments
(`installArguments`); none for any other arguments. -/
def ofInstallArguments? (arguments : List Argument) : Option (String × Require) := do
  let texts ←
    arguments.mapM fun
        | .str text => some text
        | _ => none
  let config :: fields := texts | none
  return (config, ← ofRequireFields? fields)

/-- The key the install of the package `name` runs under: one for each
name, so a second install of another package never cancels the first, and
a second install of the same name replaces its own. -/
def installKey (name : String) : String :=
  s!"{installJob} {name}"

/-- The installs made since the reload last read the lakefile ("The
`package-set` package", in the module docs): the text the reload had read
when the first was made (`base`) and how many reloads had read the package
set then (`reads`), each text the installs wrote, in order, the requires of
the last, and the packages they added. -/
structure Pending where
  /-- The lakefile's text as the reload read it before the first. -/
  base : String
  /-- How many reloads had read the package set when the first was made
  (`PackageSet.Running.reads`): the chain is live only while no reload has
  read since, for the text alone cannot tell a reload that read the
  chain's text and then the lakefile put back as it was from one that read
  nothing. -/
  reads : Nat
  /-- Each text the installs wrote, in order. -/
  written : Array String
  /-- The requires of the last text written, as Lake's loader reads them
  (`installedRequires`). -/
  required : Array Require
  /-- The names of the packages they added, in order. -/
  added : Array String
  deriving BEq, Repr

/-- A require as a value: its fields (`requireFields`). -/
def requireValue (require : Require) : Value :=
  .list ((requireFields require).map .str)

/-- The require a value holds (`requireValue`). -/
def ofRequireValue? : Value → Option Require
  | .list items =>
    (items.mapM (m := Option) fun
          | Value.str text => some text
          | _ => none).bind
      ofRequireFields?
  | _ => none

/-- The texts of a value that is a list of texts. -/
def textsOf? : Value → Option (Array String)
  | .list items =>
    (items.mapM (m := Option) fun
          | Value.str text => some text
          | _ => none).map
      List.toArray
  | _ => none

/-- Where the installs not yet read by a reload are kept: an unscoped
value, which no restart keeps (a restart reloads). -/
def pendingStore : Store (Option Pending) :=
  { name := "package-set.pending-installs", version := 1, initial := none
    encode := fun
      | none => .null
      | some pending =>
        .record
          [("base", .str pending.base), ("reads", .nat pending.reads),
            ("written", .list (pending.written.toList.map .str)),
            ("required", .list (pending.required.toList.map requireValue)),
            ("added", .list (pending.added.toList.map .str))]
    decode := fun
      | .null => some none
      |
      .record
          [("base", .str base), ("reads", .nat reads), ("written", written),
            ("required", .list required), ("added", added)] =>
        do
        let written ← textsOf? written
        let added ← textsOf? added
        let required ← required.toArray.mapM ofRequireValue?
        return some { base, reads, written, required, added }
      | _ => none }

/-- What the next install is made against, given the lakefile `text` and
requires `required` the last reload read: the last text the pending installs
wrote and its requires, while no reload has read the package set since the
first was made (`Pending.reads`); else the reload's, the chain over. With them, the texts an edit made
against them accepts in the file (the reload's and each written since, all
of whose installs the new text holds), and the packages added so far. -/
def installBase (text : String) (required : Array Require) :
    EditorM (String × Array Require × Array String × Array String) := do
  match (← editorState).workspaces.getUnscoped pendingStore with
  | some pending =>
    match pending.written.back? with
    | some last =>
      if pending.reads == (← editorState).packageSet.reads && pending.base == text then
        return (last, pending.required, #[pending.base] ++ pending.written, pending.added)
      else
        return (text, required, #[text], #[])
    | none =>
      return (text, required, #[text], #[])
  | none =>
    return (text, required, #[text], #[])

/-- The install of `require`, whose own manifest's text is `manifest`, made
against the lakefile as the last reload read it, or as the installs since
wrote it (`installBase`), and written by the edit job, which accepts the
file holding any text of the chain: the new text holds each of their
packages. -/
def installed (require : Require) (manifest : Option String) : EditorM Unit := do
  let some (read, readRequired) ← editable installName | return
  let packageSet := (← editorState).packageSet
  let (text, required, accepted, added) ← installBase read readRequired
  match installEdit packageSet.config packageSet.coreDirectory text required require manifest,
    packageSet.coreDirectory with
  | .ok edited, some core =>
    let added := added.push require.name
    Workspace.setUnscoped pendingStore
        (some
          { base := accepted[0]!, reads := packageSet.reads,
            written := accepted.extract 1 accepted.size |>.push edited
            required := installedRequires core required require manifest, added })
    writeEdit installName accepted[0]! edited
        s!"{installName}: added {", ".intercalate added.toList}" (accepted.extract 1 accepted.size)
  | .error why, _ =>
    message s!"{installName}: {why}"
  | .ok _, none =>
    message s!"{installName}: {noCoreDirectory}"

/-- `:package-install` ("The `package-set` package", in the module docs). -/
def installCommand (call : Call) : EditorM Unit := do
  let state ← editorState
  match requireOf (state.home.map (·.toString)) (wordsOf call) with
  | .error why =>
    message s!"{installName}: {why}"
  | .ok require =>
    let some (read, readRequired) ← editable installName | return
    let packageSet := state.packageSet
    let (text, required, _, _) ← installBase read readRequired
    -- What is refused whatever the package requires is said at once, before
    -- anything is fetched.
    if let .error why :=
        installEdit packageSet.config packageSet.coreDirectory text required require none then
      message s!"{installName}: {why}"
      return
    if let .reservoir .. := require.source then
      installed require none
      return
    if let .error refusal←
        startJob installJob (installArguments packageSet.config require) (key :=
          some (installKey require.name)) then
      message s!"{installName}: {refusal.describe}"

/-- `:package-remove` ("The `package-set` package", in the module docs). -/
def removeCommand (call : Call) : EditorM Unit := do
  let [name] := wordsOf call | message s!"{removeName}: give the name of the package to remove"
  let some (text, required) ← editable removeName | return
  let packageSet := (← editorState).packageSet
  edit removeName
      (withCoreEdit packageSet.config packageSet.coreDirectory text required
        (remove · · name packageSet.config packageSet.setName packageSet.facts.setRequires))
      text s!"{removeName}: removed {name}"

/-- `:package-update` ("The `package-set` package", in the module docs). -/
def updateCommand (call : Call) : EditorM Unit := do
  match wordsOf call with
  | [name, rev] =>
    let some (text, required) ← editable updateName | return
    let packageSet := (← editorState).packageSet
    edit updateName
        (withCoreEdit packageSet.config packageSet.coreDirectory text required
          (setRev · · name rev))
        text s!"{updateName}: {name} at {rev}"
  | names =>
    let packageSet := (← editorState).packageSet
    let required :=
      match packageSet.facts.lakefile with
      | .toml _ required => required
      | _ => #[]
    let unknown := names.filter fun name => !required.any (·.name == name)
    unless unknown.isEmpty do
      message s!"{updateName}: the lakefile does not require {", ".intercalate unknown}"
      return
    -- A lakefile without the core's require at its root, last, is repaired
    -- first, so `lake update` never resolves a git core a package names.
    if let .toml text required := packageSet.facts.lakefile then
      if let .ok repaired := repair packageSet.config packageSet.coreDirectory text required then
        unless repaired == text do
          writeEdit updateName text repaired
              s!"{updateName}: wrote the core's require at the root of the lakefile; :{updateName} again to update"
          return
    let resolve :=
      if names.isEmpty then (required.filter (·.source.fetched)).map (·.name) else names.toArray
    match orderOf packageSet packageSet.facts (resolve := some resolve) with
    | .error "" =>
      message s!"{updateName}: this editor cannot build its package set"
    | .error why =>
      message s!"{updateName}: {why}"
    | .ok order =>
      match ← startJob buildJob [.str order.encode] (key := some buildJob) with
      | .error refusal =>
        message s!"{updateName}: {refusal.describe}"
      | .ok () =>
        message startedLine

/-- The job `package-edit`: the lakefile read again, and refused when it is
not the text the edit was made from; else the edited text written beside
it and moved over it. Its command says what was done and asks for a
reload. -/
def editWork (arguments : List Argument) : Work := fun _ => do
  let .str command :: .str path :: .str text :: .str edited :: .str done :: also := arguments
    | throw s!"{editJob}: its arguments are not an edit"
  -- The texts an install made against the installs since the last reload
  -- also accepts (`installed`).
  let accepted :=
    text ::
      also.filterMap fun
        | .str text => some text
        | _ => none
  let current ← readText path
  unless current.any accepted.contains do
    return message s!"{command}: the lakefile changed since the last reload; :reload and try again"
  let temporary := path ++ ".leanmacs-edit"
  discard <| File.remove temporary
  if let .error error← File.append temporary edited.toUTF8 then
    return message s!"{command}: the lakefile could not be written: {error.describe}"
  match ← runOf (rootCommand "/bin/mv" #[temporary, path]) checkPatience with
  | .ok { exit := .code 0, .. } =>
    return do
      message s!"{done}; reloading"
      reloadConfig
  | _ =>
    discard <| File.remove temporary
    return message s!"{command}: the lakefile could not be written"

/-- The job `package-install`: the package's own manifest read
(`installedManifest`, `lean/Editor/PackageSet/Fetch.lean`), then, on the
editor, the install made from the lakefile as it is then and written by the
edit job (`installed`); or why it could not be read said, and nothing
written. -/
def installWork (arguments : List Argument) : Work := fun _ => do
  let some (config, require) := ofInstallArguments? arguments
    | throw s!"{installJob}: its arguments are not a require"
  match ← installedManifest config require with
  | .error why =>
    return message s!"{installName}: {why}"
  | .ok manifest =>
    return installed require manifest

/-- The package `package-set` ("The `package-set` package", in the module
docs). -/
def package : Package :=
  { name := "package-set"
    setup := do
      commandWith installName installCommand
      commandWith removeName removeCommand
      commandWith updateName updateCommand
      commandWith startedName startedCommand
      commandWith outputName outputCommand
      workJob buildJob buildWork (reported := true)
      workJob editJob editWork
      workJob installJob installWork
      exCommand installName installName (takes := .text)
      exCommand removeName removeName (takes := .text)
      exCommand updateName updateName (takes := .text) }

end Editor.PackageSet
