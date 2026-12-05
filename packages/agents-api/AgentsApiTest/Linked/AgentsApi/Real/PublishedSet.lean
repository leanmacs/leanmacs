import AgentsApiTest.Check
import Editor.PackageSet.Fingerprint
import Editor.RealHost
import Editor.Test.Linked.Services
import Editor.Test.Linked.Trees
import Editor.Test.Linked.UserSet

/-!
# Linked tests: a user's set whose package requires agents-api by git

A package outside this repository that starts agent sessions requires
`agents-api` as it requires the core: a git require of this repository at a
nightly's tag, with `subDir = "packages/agents-api"`
(docs/packages/writing-a-package.md, "Requiring agents-api"). These checks
build such a set with the toolchain's `lake` the linked test is handed,
through the real process port, in a temporary directory of their own, with
no `cargo` on the child's `PATH` (docs/design/packages.md, "A config
directory requires the core and the set"):

1. Each checks no `cargo` is on that `PATH` first: on a machine where one
   is, it fails saying it cannot show the property, rather than passing.
2. It publishes a repository standing for this one at `<tmp>/published`
   (`Editor.Test.Linked.publishRepository`): `agents-api`'s source (the
   working directory, `.lake` left out) at `packages/agents-api`, committed
   and tagged `Editor.Test.Linked.publishedTag`. It holds no `lean/`, so a
   resolve that ever reached for the package's git `editor-core` would fail
   rather than build a second core.
3. It writes a package `dispatcher` at `<tmp>/dispatcher`, in code, since
   its requires name the temporary repository: `agents-api` and then
   `editor-core`, each by git from `file://<tmp>/published` at the tag,
   with the `lake-manifest.json` a published package carries, both pinned
   to the tag's commit (`dispatcherManifest`), and a library `Dispatcher`
   whose one value has a type of `AgentsApi`'s, with an entry module of no
   packages.
4. It writes `<tmp>/config/lakefile.toml` as `install` and
   `:package-install` leave a config
   (`Editor.Test.Linked.installedConfigLakefile`, through the edit both
   make, `PackageSet.installEdit`, which places a package ahead of the
   first require its own manifest shares), installing the packages each
   check names in its order, or, for the losing order, each after the last
   as a hand-edited lakefile has them, the checkout's default set and core
   standing in for the bundle's, and asserts the order of its requires on
   the written text.

Then:

- **A package's git require resolves and builds against the user's core**
  (`publishedRequireCheck`): the config requires `default-set`,
  `dispatcher`, `editor-core`. After `lake update --keep-toolchain` the
  manifest pins `agents-api` to the tag's commit of the published
  repository, at its `subDir`, and `editor-core` to the user's own
  directory; `lake build Dispatcher` then exits 0, `agents-api` built from
  the clone against the user's core.
- **The user's own `agents-api` wins** (`userRequireWinsCheck`): the config
  requires `default-set`, `dispatcher`, `agents-api` (the repository's
  `packages/agents-api`), `editor-core`, the user's `agents-api` after the
  package's. Lake resolves a root's requires last first, a package's
  manifest entries with it, and the first resolution of a name wins
  (docs/design/packages.md, "A config directory
  requires the core and the set"), so after `lake update` the manifest's
  `agents-api` is the user's path, nothing is cloned under
  `<config>/.lake/packages/agents-api`, and `lake build -v :editor` exits
  0, registering each job once (`Editor.Test.Linked.lakeBuildsOnce`).
  Before the build, the package-set build's require check passes the set
  (`refusalOf`, over `Editor.Test.Linked.requireRefusalOf`).
- **The user's own `agents-api`, before the package, loses and is
  refused** (`userRequireLosesCheck`): the config requires `default-set`,
  `agents-api`, `dispatcher`, `editor-core`, the order of a lakefile
  edited by hand or written by an older editor (the kit's hand-ordered
  edit; `:package-install` no longer writes it). After `lake update`
  the manifest's `agents-api` is the package's clone, at the tag's commit,
  and the require check refuses the set with the message naming
  `agents-api`, what it resolved to, `dispatcher`, the user's own require
  and `<config>/lakefile.toml`. The check reads the lakefile with the
  editor's TOML adapter inside the core's linked kit
  (`Editor.Test.Linked.requireRefusalOf`), so this module imports no
  `Editor.Config` module.
- **Installed in the usual order, the user's own `agents-api` wins**
  (`installAheadCheck`): `agents-api` is installed first and then
  `dispatcher`, as `mise run install` and then `:package-install` of the
  package do. The edit reads `dispatcher`'s manifest, which pins
  `agents-api`, and places it ahead: the config requires `default-set`,
  `dispatcher`, `agents-api`, `editor-core`. After `lake update` the
  manifest's `agents-api` and `editor-core` are the user's, nothing is
  cloned under `<config>/.lake/packages/agents-api`, the require check
  passes the set, and `lake build -v :editor` exits 0, registering each
  job once.

**The child's environment** is the build job's shape, over the fixture
set's build record, with `PATH=/usr/bin:/bin` and a `HOME` of the check's
own (`Editor.Test.Linked.userSetEnvironment`, which removes `GIT_DIR`,
`GIT_WORK_TREE` and `GIT_INDEX_FILE`, so lake's clone works on the
repository it names); the kit's own git runs have
`Editor.Test.Linked.gitEnvironment`, with no system or global config. The
URL is a local `file://` one, and nothing reaches the network. **What it
writes outside its directory** is only what the core's, the default set's
and `agents-api`'s own builds would write in place, which `mise run lean`
built just before. Its directory is removed only once a flush of the
process service has completed (`Editor.Test.Linked.withFlushedBase`), so
nothing still runs in it. Each run's completion is waited for on the run
itself (`Editor.Test.Linked.runToEnd`), the bound a hang guard
(`Editor.Test.Linked.userSetBuildGuard`), past which the run is cancelled;
a failure names the run and says what it wrote.

The linked test runs in the package's directory (`tools/package-set.sh`),
so `agents-api`'s source is `.` and the repository `../..`.
-/

/-- This module is of the wiring set (`Editor/RealHost.lean`). -/
def wiringSet.AgentsApiTest.Linked.AgentsApi.Real.PublishedSet : Editor.WiringSet :=
  .wiring
    "the toolchain's lake, and git, run through the real process port on a user's set whose package requires agents-api by git from a local repository at a nightly tag, in a temporary directory of its own"
    "only a real lake resolve shows which require of a name wins and what is cloned; no fake resolves a set"

namespace AgentsApiTest.Linked

open Editor Editor.Test.Linked

/-- The `lakefile.toml` of the package `dispatcher`: `agents-api` and then
`editor-core` required by git from `url` at `publishedTag`, the core last as
docs/packages/writing-a-package.md tells an author, and its library. -/
def dispatcherLakefile (url : String) : String :=
  let require (name subDir : String) : String :=
    s!"[[require]]\nname = \"{name}\"\ngit = \"{url}\"\nsubDir = \"{subDir}\"\nrev = \"{publishedTag}\"\n\n"
  "name = \"dispatcher\"\n\n" ++ require "agents-api" "packages/agents-api" ++
    require "editor-core" "lean" ++
    "[[lean_lib]]\nname = \"Dispatcher\"\nglobs = [\"Dispatcher.*\"]\n"

/-- The source of `Dispatcher`: one value of a type `AgentsApi` declares,
so the library builds only against a resolved `agents-api`. -/
def dispatcherSource : String :=
  "import AgentsApi\n\n/-- A refusal, of `AgentsApi`'s type. -/\ndef Dispatcher.refusal : AgentsApi.Refusal :=\n  .service (.noSuchService \"agents\")\n"

/-- The entry module of `dispatcher`: no packages, so a set's generated
root compiles `Dispatcher` and registers nothing of it. -/
def dispatcherEntry : String :=
  "import Dispatcher\nimport Editor.Package\n\nnamespace Dispatcher.EditorPackage\n\n/-- None. -/\ndef packages : Array Editor.Package :=\n  #[]\n\nend Dispatcher.EditorPackage\n"

/-- The `lake-manifest.json` of `dispatcher`, as `lake update` in its
directory would write it and as a published package carries it: both
requires pinned to `commit` (each name in Lean's `«»` quotes, as Lake
reads a manifest's names), the commit `publishedTag` names in the
repository at `url`. Written here, since `lake update` there would clone
the published core, which the repository leaves out. It is what makes the
place of the user's own require matter: Lake takes a package's manifest
entries with it, so the package's pin of `agents-api` wins over a root
require resolved after it (docs/design/packages.md, "A config directory
requires the core and the set"); with no manifest, the root's requires
win wherever they stand. -/
def dispatcherManifest (url commit : String) : String :=
  let entry (name subDir configFile : String) : String :=
    s!"\{\"url\": \"{url}\", \"type\": \"git\", \"subDir\": \"{subDir}\", \"scope\": \"\", \"rev\": \"{commit}\", \"name\": \"«{name}»\", \"manifestFile\": \"lake-manifest.json\", \"inputRev\": \"{publishedTag}\", \"inherited\": false, \"configFile\": \"{configFile}\"}"
  s!"\{\"version\": \"1.3.0\", \"packagesDir\": \".lake/packages\", \"packages\": [{entry "agents-api" "packages/agents-api" "lakefile.toml"}, {entry "editor-core" "lean" "lakefile.lean"}], \"name\": \"dispatcher\", \"lakeDir\": \".lake\", \"fixedToolchain\": false}\n"

/-- Writes the package `dispatcher` at `directory`, its requires naming the
repository at `url` and pinned to its commit `commit`, with the toolchain
pin `toolchain`. -/
def writeDispatcher (directory : System.FilePath) (url commit toolchain : String) : IO Unit := do
  IO.FS.createDirAll (directory / "Dispatcher")
  IO.FS.writeFile (directory / "lakefile.toml") (dispatcherLakefile url)
  IO.FS.writeFile (directory / "lake-manifest.json") (dispatcherManifest url commit)
  IO.FS.writeFile (directory / "lean-toolchain") toolchain
  IO.FS.writeFile (directory / "Dispatcher.lean") dispatcherSource
  IO.FS.writeFile (directory / "Dispatcher" / "EditorPackage.lean") dispatcherEntry

/-- What a check of a published set is handed once it is set up: the
repository, the published repository's URL and the tag's commit, the
config directory with its lakefile written, and the build environment.
Each check finds `lake` from the sysroot itself. -/
structure PublishedSet where
  /-- The repository the linked test runs in, two above its directory. -/
  repo : System.FilePath
  /-- The published repository's URL, `file://<tmp>/published`. -/
  url : String
  /-- The commit `publishedTag` names there. -/
  commit : String
  /-- The config directory. -/
  config : System.FilePath
  /-- The build environment (`userSetEnvironment`). -/
  environment : Process.Environment

/-- Sets a published set up in `tmp` (steps 1 to 4 of the module docs),
with the config requiring `added`, handed the repository and the directory
of `dispatcher`, in its order, as `:package-install` adds each (or,
with `placed` false, each after the last require, as a lakefile edited by
hand has them), and checks its requires are `expected`: the set up, or what
went wrong. -/
def setUp (services : Services) (tmp : System.FilePath)
    (added : System.FilePath → System.FilePath → List (String × System.FilePath))
    (expected : List String) (placed : Bool := true) : IO (Except String PublishedSet) := do
  if let some reason← cargoOnUserPath? then
    return .error reason
  let repo ← IO.FS.realPath (".." / "..")
  let home := tmp / "home"
  IO.FS.createDirAll home
  let published := tmp / "published"
  let commit ←
    match ← publishRepository services home published [("packages/agents-api", ".")] with
    | .ok commit =>
      pure commit
    | .error how =>
      return .error s!"the repository could not be published: {how}"
  let url := s!"file://{published}"
  let dispatcher := tmp / "dispatcher"
  writeDispatcher dispatcher url commit (← IO.FS.readFile (repo / "lean" / "lean-toolchain"))
  let config := tmp / "config"
  IO.FS.createDirAll config
  let text ←
    match
      ←
        installedConfigLakefile config (repo / "packages") (repo / "lean") (added repo dispatcher)
            placed with
    | .ok text =>
      pure text
    | .error how =>
      return .error s!"the config's lakefile could not be made: {how}"
  unless requireNames text == expected do
    return .error s!"the config's lakefile requires {requireNames text}, not {expected}:\n{text}"
  IO.FS.writeFile (config / "lakefile.toml") text
  let record ←
    IO.FS.readFile (repo / "tests" / "packages" / ".lake" / "build" / "bin" / "editor.build")
  return .ok { repo, url, commit, config, environment := userSetEnvironment record home }

/-- What the package-set build's require check says of `set` once it is
resolved (`Editor.Test.Linked.requireRefusalOf`, which reads its lakefile
with the editor's TOML adapter, so this module imports no config module). -/
def refusalOf (set : PublishedSet) : IO (Option String) :=
  requireRefusalOf set.config (set.repo / "lean")

/-- The manifest of `config`, as `lake update` wrote it. -/
def manifestOf (config : System.FilePath) : IO String :=
  IO.FS.readFile (config / "lake-manifest.json")

/-- The check of criterion 1: a package's git require of `agents-api` at a
nightly tag resolves to the tag's commit and builds against the user's
core, with the toolchain's `lake` under `sysroot`. -/
def publishedRequireCheck (sysroot : String) (services : Services) : Check :=
  let lake := (System.FilePath.mk sysroot / "bin" / "lake").toString
  { name :=
      "a package's git require of agents-api at a nightly tag resolves to the tag's commit at its subDir, and the package builds against the user's own core"
    run :=
      withFlushedBase services.jobs fun tmp => do
        let set ←
          match
            ←
              setUp services tmp (fun _ dispatcher => [("dispatcher", dispatcher)])
                  ["default-set", "dispatcher", "editor-core"] with
          | .ok set =>
            pure set
          | .error how =>
            return ← saw false how
        if let .error how←
            lakeSucceeds services lake set.environment set.config
              #["update", "--keep-toolchain"] then
          return ← saw false how
        let manifest ← manifestOf set.config
        let agents := PackageSet.Fingerprint.entry? "agents-api" manifest
        unless agents == some (.git set.url set.commit (some "packages/agents-api")) do
          return ←
              saw false
                  s!"the manifest pins agents-api as {repr agents}, not {set.url} at {set.commit} in packages/agents-api"
        let core := PackageSet.Fingerprint.coreEntry? manifest
        unless
          core.any fun
            | .path directory =>
              PackageSet.namesCore set.config.toString (set.repo / "lean").toString directory
            | .git .. => false do
          return ← saw false s!"the manifest resolves editor-core as {repr core}, not the user's"
        if let .error how←
            lakeSucceeds services lake set.environment set.config #["build", "Dispatcher"] then
          return ← saw false how
        return true }

/-- The check of criterion 2: the user's own `agents-api`, required after
the package that requires it by git, wins, nothing is cloned, and the set
builds. -/
def userRequireWinsCheck (sysroot : String) (services : Services) : Check :=
  let lake := (System.FilePath.mk sysroot / "bin" / "lake").toString
  { name :=
      "in a user's set the user's own agents-api, required after the package that requires it by git, wins: nothing is cloned, and the set builds"
    run :=
      withFlushedBase services.jobs fun tmp => do
        let set ←
          match
            ←
              setUp services tmp
                  (fun repo dispatcher =>
                    [("dispatcher", dispatcher), ("agents-api", repo / "packages" / "agents-api")])
                  ["default-set", "dispatcher", "agents-api", "editor-core"] with
          | .ok set =>
            pure set
          | .error how =>
            return ← saw false how
        if let .error how←
            lakeSucceeds services lake set.environment set.config
              #["update", "--keep-toolchain"] then
          return ← saw false how
        let manifest ← manifestOf set.config
        let own := (set.repo / "packages" / "agents-api").toString
        let agents := PackageSet.Fingerprint.entry? "agents-api" manifest
        unless
          agents.any fun
            | .path directory => PackageSet.namesCore set.config.toString own directory
            | .git .. => false do
          return ←
              saw false s!"the manifest resolves agents-api as {repr agents}, not the user's {own}"
        let core := PackageSet.Fingerprint.coreEntry? manifest
        unless
          core.any fun
            | .path directory =>
              PackageSet.namesCore set.config.toString (set.repo / "lean").toString directory
            | .git .. => false do
          return ← saw false s!"the manifest resolves editor-core as {repr core}, not the user's"
        let clone := set.config / ".lake" / "packages" / "agents-api"
        if ← clone.pathExists then
          return ← saw false s!"{clone} exists: the package's git require was cloned"
        if let some refusal← refusalOf set then
          return ← saw false s!"the build's require check refuses the winning order: {refusal}"
        if let .error how←
            lakeBuildsOnce services lake set.environment set.config #["build", "-v", ":editor"] then
          return ← saw false how
        return true }

/-- The check of the refusal: the user's own `agents-api`, required before
the package that requires it by git, as a lakefile edited by hand or
written by an older editor has them (`:package-install` now places the
package ahead, `installAheadCheck`), loses to the package's clone, and the
package-set build's require check refuses the set, naming `agents-api`,
`dispatcher` and the config's lakefile. -/
def userRequireLosesCheck (sysroot : String) (services : Services) : Check :=
  let lake := (System.FilePath.mk sysroot / "bin" / "lake").toString
  { name :=
      "in a user's set the user's own agents-api, required before the package that requires it by git, loses to the package's clone, and the package-set build refuses the set, naming the name, the package and the table to move"
    run :=
      withFlushedBase services.jobs fun tmp => do
        let set ←
          match
            ←
              setUp services tmp
                  (fun repo dispatcher =>
                    [("agents-api", repo / "packages" / "agents-api"), ("dispatcher", dispatcher)])
                  ["default-set", "agents-api", "dispatcher", "editor-core"] (placed := false) with
          | .ok set =>
            pure set
          | .error how =>
            return ← saw false how
        if let .error how←
            lakeSucceeds services lake set.environment set.config
              #["update", "--keep-toolchain"] then
          return ← saw false how
        let manifest ← manifestOf set.config
        let agents := PackageSet.Fingerprint.entry? "agents-api" manifest
        unless agents == some (.git set.url set.commit (some "packages/agents-api")) do
          return ←
              saw false
                  s!"the manifest resolves agents-api as {repr agents}, not the package's clone of {set.url} at {set.commit}"
        let own := PackageSet.normalise "/" (set.repo / "packages" / "agents-api").toString
        let expected :=
          s!"the package set resolves agents-api to git {set.url} at {set.commit}, which dispatcher requires, not your own require of it (path {own}); move the [[require]] table of agents-api in {set.config}/lakefile.toml below dispatcher's, keeping editor-core's last, then :reload"
        let refusal ← refusalOf set
        unless refusal == some expected do
          return ← saw false s!"the build's require check says {repr refusal}, not {expected}"
        return true }

/-- The check of phase 2's placement: with the agents package installed
first, `:package-install` of a package requiring `agents-api` by git places
it ahead of the user's `agents-api`, read from the package's own manifest
(`Editor.Test.Linked.installedConfigLakefile`, through
`PackageSet.installEdit`), so the user's own wins, nothing is cloned, the
build's require check passes the set, and it builds. -/
def installAheadCheck (sysroot : String) (services : Services) : Check :=
  let lake := (System.FilePath.mk sysroot / "bin" / "lake").toString
  { name :=
      "with agents-api installed first, :package-install of a package requiring it by git places the package ahead of the user's agents-api, which wins: nothing is cloned, the require check passes, and the set builds"
    run :=
      withFlushedBase services.jobs fun tmp => do
        let set ←
          match
            ←
              setUp services tmp
                  (fun repo dispatcher =>
                    [("agents-api", repo / "packages" / "agents-api"), ("dispatcher", dispatcher)])
                  ["default-set", "dispatcher", "agents-api", "editor-core"] with
          | .ok set =>
            pure set
          | .error how =>
            return ← saw false how
        if let .error how←
            lakeSucceeds services lake set.environment set.config
              #["update", "--keep-toolchain"] then
          return ← saw false how
        let manifest ← manifestOf set.config
        let own := (set.repo / "packages" / "agents-api").toString
        let agents := PackageSet.Fingerprint.entry? "agents-api" manifest
        unless
          agents.any fun
            | .path directory => PackageSet.namesCore set.config.toString own directory
            | .git .. => false do
          return ←
              saw false s!"the manifest resolves agents-api as {repr agents}, not the user's {own}"
        let core := PackageSet.Fingerprint.coreEntry? manifest
        unless
          core.any fun
            | .path directory =>
              PackageSet.namesCore set.config.toString (set.repo / "lean").toString directory
            | .git .. => false do
          return ← saw false s!"the manifest resolves editor-core as {repr core}, not the user's"
        let clone := set.config / ".lake" / "packages" / "agents-api"
        if ← clone.pathExists then
          return ← saw false s!"{clone} exists: the package's git require was cloned"
        if let some refusal← refusalOf set then
          return ← saw false s!"the build's require check refuses the placed order: {refusal}"
        if let .error how←
            lakeBuildsOnce services lake set.environment set.config #["build", "-v", ":editor"] then
          return ← saw false how
        return true }

/-- The checks of a user's set whose package requires `agents-api` by git,
with the toolchain's `lake` under `sysroot` through `services`' real
process port. -/
def publishedSetChecks (sysroot : String) (services : Services) : List Check :=
  [publishedRequireCheck sysroot services, userRequireWinsCheck sysroot services,
    userRequireLosesCheck sysroot services, installAheadCheck sysroot services]

end AgentsApiTest.Linked
