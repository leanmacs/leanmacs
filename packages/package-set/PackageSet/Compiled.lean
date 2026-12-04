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
  `<config>/.lake/package-install` for git) and then, on the editor, makes
  the edit from the lakefile as the last reload read it and starts the
  edit job; a manifest that cannot be fetched is said, `package-install:
  <why>`, and nothing is written. A Reservoir package's edit is made at
  once, after the last require. What is refused whatever the package
  requires (a name already required, the core, an editor with no core
  directory) is said at once, before anything is fetched. The job runs
  under its own key, `package-install`: a second install while one fetches
  cancels the first, which writes nothing and says nothing, and the
  second's removal of the scratch directory before its fetch takes away
  what the first left. An edit job is not cancelled by an install, nor an
  install by an edit.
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
def writeEdit (command text edited done : String) : EditorM Unit := do
  let config := (← editorState).packageSet.config
  let path := config ++ "/" ++ Config.LakePackage.lakefileName
  if let .error refusal←
      startJob editJob [.str command, .str path, .str text, .str edited, .str done] (key :=
        some editJob) then
    message s!"{command}: {refusal.describe}"

/-- Answers an edit: the new text written, or the refusal said. -/
def edit (command : String) (answer : Except String String) (text done : String) : EditorM Unit :=
  do
  match answer with
  | .ok edited =>
    writeEdit command text edited done
  | .error why =>
    message s!"{command}: {why}"

/-- The install job's arguments for the config directory `config` and the
require `require`: its name, its kind and its fields, none written as an
empty text. -/
def installArguments (config : String) (require : Require) : List Argument :=
  let fields :=
    match require.source with
    | .path directory => ["path", directory]
    | .git url rev subDir => ["git", url, rev.getD "", subDir.getD ""]
    | .reservoir scope version => ["reservoir", scope, version.getD ""]
  (config :: require.name :: fields).map .str

/-- The config directory and the require of the install job's arguments
(`installArguments`); none for any other arguments. -/
def ofInstallArguments? (arguments : List Argument) : Option (String × Require) :=
  let given (value : String) : Option String := if value.isEmpty then none else some value
  match arguments with
  | [.str config, .str name, .str "path", .str directory] =>
    some (config, { name, source := .path directory })
  | [.str config, .str name, .str "git", .str url, .str rev, .str subDir] =>
    some (config, { name, source := .git url (given rev) (given subDir) })
  | [.str config, .str name, .str "reservoir", .str scope, .str version] =>
    some (config, { name, source := .reservoir scope (given version) })
  | _ => none

/-- The install of `require`, whose own manifest's text is `manifest`, made
from the lakefile as the last reload read it (`installEdit`) and written by
the edit job. -/
def installed (require : Require) (manifest : Option String) : EditorM Unit := do
  let some (text, required) ← editable installName | return
  let packageSet := (← editorState).packageSet
  edit installName
      (installEdit packageSet.config packageSet.coreDirectory text required require manifest) text
      s!"{installName}: added {require.name}"

/-- `:package-install` ("The `package-set` package", in the module docs). -/
def installCommand (call : Call) : EditorM Unit := do
  let state ← editorState
  match requireOf (state.home.map (·.toString)) (wordsOf call) with
  | .error why =>
    message s!"{installName}: {why}"
  | .ok require =>
    let some (text, required) ← editable installName | return
    let packageSet := state.packageSet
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
          some installJob) then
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
  let .str command :: .str path :: .str text :: .str edited :: .str done :: _ := arguments
    | throw s!"{editJob}: its arguments are not an edit"
  let current ← readText path
  unless current == some text do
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
