import Editor.Test.PackageSet
import Editor.Test.Restore
import ModelTest.Check
import ModelTest.Editor.Restore.Restart
import ModelTest.Support.Restore

/-!
# Model tests: `Editor/PackageSet/Build.lean`

The model tests of the package-set build: `packageSetBuildChecks`. The
decision a reload asks (`decide`) is pinned as a pure function; the job
`package-build` and the two commands it posts to on the loop's driver over
the editor's models and the job model, registered by the kit's stand-in
for the build (`Test.PackageSet.buildPackage`, `Editor/Test/PackageSet.lean`),
each command of the build scripted on the process model, the restart of
the kit's stand-in for the `restore` package (`Test.Restore.package`)
registered beside them and the state directory `/state`. So the module
names nothing of the package `package-set`, whose `:package-…` commands
and edit job are checked in that package
(`PackageSetTest.packageSetCommandChecks`, `packages/package-set/`). The root module `ModelTest` runs them; its
module doc says what each shows.
-/

namespace ModelTest

open Editor
open Editor.Test
open Editor.PackageSet
open Editor.Test.PackageSet
open RestoreTest

namespace BuildTest

/-- The order a reload of `facts` starts, if it starts one. -/
def orderFor (facts : Facts) : Option Order :=
  match decide (runningWith facts) facts false with
  | .build order => some order
  | _ => none

/-- The command `program --version` the build runs for `order`. -/
def tool (order : Order) (program : String) : Process.Command :=
  toolCommand order program

/-- A streaming command writing `lines` to standard output, then exiting
with `code`. -/
def streaming (command : Process.Command) (lines : Array String) (code : Nat := 0) :
    Process.StreamScript :=
  { command, steps := lines.map fun line => .write .out (line ++ "\n").toUTF8, exit := .code code }

/-- The staging directory of the first build. -/
def staging : String :=
  "/d/editors/staging-1"

/-- The install of `order` into the first staging directory. -/
def install (order : Order) : Process.Command :=
  lakeCommand order #["build", ":editorInstall"] #[("EDITOR_INSTALL_DIR", staging)]

/-- A manifest that resolves `editor-core` to the running editor's own
core, as the root's require by path. -/
def ownManifest : String :=
  "{\"packages\": [{\"type\": \"path\", \"name\": \"«editor-core»\", \"dir\": \"/w/lean\", \"inherited\": false}]}"

/-- The read of the config's manifest, answering `manifest`: once, at the
core check. -/
def manifestRead (manifest : String := ownManifest) : Process.Script :=
  replied (rootCommand "/bin/cat" #["/c/lake-manifest.json"]) 0 manifest

/-- The scripts of a whole build of `order` that succeeds: the manifest's
read (answering `manifest`), the install, the record's read, the probe
(exiting `probeCode` with `probe` and `probeStderr`), the move and the
prune. -/
def succeeding (order : Order) (probe : String := "probe: ok\n") (manifest : String := ownManifest)
    (probeCode : Nat := 0) (probeStderr : String := "") :
    Array Process.Script × Array Process.StreamScript :=
  (#[manifestRead manifest, replied (rootCommand "/bin/cat" #[staging ++ "/editor.core"]) 0 "c0\n",
      replied (rootCommand (staging ++ "/editor") #["--probe"]) probeCode probe probeStderr,
      replied (rootCommand "/bin/mv" #[staging, "/d/editors/c0/1"]),
      replied (rootCommand "/bin/rm" #["-rf", staging]),
      RestartTest.passing "/d/editors/c0/1/editor"],
    #[streaming (install order) #["Building hello", "Linking editor"]])

/-- The checks' driver, restored, its editor knowing `running`, its
processes as `scripts` and `streams` say, and its config directory `/c`
there. -/
def buildDriver (running : Running) (scripts : Array Process.Script)
    (streams : Array Process.StreamScript := #[]) : Option RestoreDriver :=
  (driverWith (Test.Restore.package.registered.commands ++ buildPackage.registered.commands)
        Test.Restore.package.registered.modes
        (Test.Restore.package.registered.jobs ++ buildPackage.registered.jobs)).map
    fun driver =>
    let driver :=
      { driver with
        loop :=
          { driver.loop with
            state :=
              { driver.loop.state with
                stateDirectory := some stateDirectory, packageSet := running
                launch := RestartTest.launch } }
        jobs :=
          { driver.jobs with
            processes :=
              { driver.jobs.processes with
                scripts, streams }
            files := driver.jobs.files.withDirectory "/c" } }
    begun driver

/-- `driver` once the build of `order` was started and everything settled. -/
def built (driver : RestoreDriver) (order : Order) : RestoreDriver :=
  drained
    (driver.started #[{ name := buildJob, arguments := [.str order.encode], key := some buildJob }])

/-- The lines of the build's buffer. -/
def bufferLines (driver : RestoreDriver) : Array String :=
  ((textNamed driver bufferName).map fun text =>
        (text.splitOn "\n").toArray.filter (!·.isEmpty)).getD
    #[]

/-- The commands started, by their programs and arguments. -/
def startedRuns (driver : RestoreDriver) : Array (String × Array String) :=
  driver.jobs.processes.started.map fun command => (command.program, command.arguments)

/-- Whether `driver`'s last buffer line is a failure starting `how`. -/
def failedWith (driver : RestoreDriver) (how : String) : Bool :=
  ((bufferLines driver).back?.map (·.startsWith s!"Package build failed: {how}")).getD false

/-- A manifest's path entry of `name` at `directory`. -/
def pathEntry (name directory : String) (inherited : Bool := false) : String :=
  s!"\{\"type\": \"path\", \"name\": \"«{name}»\", \"dir\": \"{directory}\", \"inherited\": {inherited}}"

/-- A manifest's git entry of `name`, cloned from `url` at `rev`, asked for
at `inputRev`, with `subDir`. -/
def gitEntry (name url rev : String) (inputRev : Option String := none)
    (subDir : Option String := none) : String :=
  let optional (key : String) : Option String → String
    | some value => s!", \"{key}\": \"{value}\""
    | none => ""
  s!"\{\"type\": \"git\", \"name\": \"«{name}»\", \"url\": \"{url}\", \"rev\": \"{rev}\"{optional "inputRev" inputRev}{optional "subDir" subDir}, \"inherited\": true}"

/-- A manifest of `entries`. -/
def manifestOf (entries : List String) : String :=
  "{\"packages\": [" ++ ", ".intercalate entries ++ "]}"

/-- The user's own `agents-api`, by path, as `:package-install` writes the
interface package of the shipped set. -/
def ownAgents : Require :=
  { name := "agents-api", source := .path "/w/packages/agents-api" }

/-- A package outside the set that requires `agents-api` by git. -/
def dispatcher : Require :=
  { name := "dispatcher", source := .path "/x/dispatcher" }

/-- `agents-api` cloned from the package's published repository. -/
def clonedAgents : String :=
  gitEntry "agents-api" "file:///p" "abc" (some "nightly-1") (some "packages/agents-api")

/-- The root requires of a config that requires the set, then `agents-api`,
then `dispatcher`: the order `mise run install` and then `:package-install`
leave, the running core's require left out, as the order carries them. -/
def losingOrder : Array Require :=
  #[{ name := "default-set", source := .path "/w/packages" }, ownAgents, dispatcher]

/-- The manifest of `losingOrder` after the resolve: `dispatcher`'s clone of
`agents-api` won. -/
def losingManifest : String :=
  manifestOf
    [pathEntry "default-set" "/w/packages", clonedAgents, pathEntry "dispatcher" "/x/dispatcher",
      pathEntry "editor-core" "/w/lean"]

/-- `dispatcher`'s own manifest, which pins `agents-api` by git. -/
def dispatcherManifest : String :=
  manifestOf
    [clonedAgents, gitEntry "editor-core" "file:///p" "abc" (some "nightly-1") (some "lean")]

/-- The refusal of a set whose `agents-api` resolved to `what`, which
`winner` requires, over the user's own (`own`). -/
def lostTo (name what winner own : String) : String :=
  s!"the package set resolves {name} to {what}, which {winner} requires, not your own require of it ({own}); move the [[require]] table of {name} in /c/lakefile.toml below {winner}'s, keeping editor-core's last, then :reload"

end BuildTest

open BuildTest in
/-- The checks of the package-set build (`Editor/PackageSet/Build.lean`). -/
def packageSetBuildChecks : List Check :=
  [{  name :=
        "a reload whose fingerprint matches the running editor's starts no build: the generated lakefile, which requires the running core at its root, the one generated before it did, and one whose manifest differs only in its path entries; a root core naming another directory starts one"
      run :=
        let generatedFacts := lakefileWith
        let oldFacts := setOnlyLakefileWith
        let pathManifest :=
          { generatedFacts with
            manifest := some "{\"packages\": [{\"type\": \"path\", \"name\": \"«default-set»\"}]}" }
        let otherCore :=
          { generatedFacts with
            lakefile :=
              .toml ""
                (generated.extract 0 1 ++
                  #[{ name := "editor-core", source := .path "/elsewhere/lean" }]) }
        pure
          (decide (runningWith generatedFacts) generatedFacts false == .nothing &&
            decide (runningWith oldFacts) oldFacts false == .nothing &&
            decide (runningWith pathManifest) pathManifest false == .nothing &&
            (match decide (runningWith otherCore) otherCore false with
            | .build _ => true
            | _ => false)) },
    { name :=
        "an editor in a bundle, whose shipped fingerprint names its set in Contents/Resources/lean/set, starts no build for the lakefile generated for it; one naming another set directory starts one"
      run :=
        let appPath := "/A.app/Contents/MacOS/editor"
        let bundleSet := "/A.app/Contents/Resources/lean/set"
        let directory : Option String :=
          Id.run (ModuleLookup.setDirectory? appPath (fun _ => pure none) fun _ => pure true)
        let running : Running :=
          Id.run
            (PackageSet.at appPath "/c" (directory.map ("default-set", ·))
              (some "/A.app/Contents/Resources/lean/lean") (some "/t") (some "/d")
              (fun path => pure (if path == coreRecordPath appPath then some "c0\n" else none))
              fun _ => pure true)
        let generatedFor (directory : String) : Facts :=
          {
            lakefile :=
              .toml
                (Config.LakePackage.lakefile
                  { name := "default-set", directory
                    core := "/A.app/Contents/Resources/lean/lean" })
                #[{ name := "default-set", source := .path directory },
                  { name := "editor-core",
                    source := .path "/A.app/Contents/Resources/lean/lean" }] }
        let facts := generatedFor bundleSet
        let elsewhere := generatedFor setDirectory
        pure
          (directory == some bundleSet &&
            Fingerprint.ofFacts running.config facts running.setName running.coreDirectory ==
              running.fingerprint &&
            decide { running with facts } facts false == .nothing &&
            (match decide { running with facts := elsewhere } elsewhere false with
            | .build _ => true
            | _ => false)) },
    { name :=
        "a reload whose fingerprint differs starts one build with its order; none with a build in flight, with no data directory or no core, and with no lake it says so"
      run :=
        let facts := lakefileWith #[hello]
        let running := runningWith facts
        pure
          (orderFor facts ==
              some
                { config := "/c", lake := "/t/bin/lake", data := "/d", running := running.executable
                  environment := #[("LEAN_CC", "/usr/bin/cc")]
                  required := #["path default-set /w/packages", "path hello /h"]
                  set := some "default-set", fetched := #[],
                  resolve := #["default-set", "editor-core", "hello"], core := "/w/lean" } &&
            decide running facts true == .nothing &&
            decide (runningWith facts (data := none)) facts false == .nothing &&
            decide { running with core := none } facts false == .nothing &&
            decide { running with coreDirectory := none } facts false == .nothing &&
            decide (runningWith facts (lake := none)) facts false ==
              .say
                "packages: the package set changed, but this editor has no lake to build it (/t/bin/lake)") },
    { name := "a lakefile.lean starts a build, and an order is carried as text and read back whole"
      run :=
        let facts : Facts := { lakefile := .lean "import Lake" }
        match decide (runningWith facts) facts false, orderFor (lakefileWith #[gitPackage]) with
        | .build _, some order =>
          pure
            (Order.decode? order.encode == some order && order.fetched == #["g"] &&
              order.core == "/w/lean" &&
              (order.encode.splitOn "\ncore /w/lean\n").length == 2)
        | _, _ => pure false },
    { name :=
        "the requires resolved are those missing from the manifest and the git ones whose url or rev the manifest does not hold; a path require whose entry names its directory is not"
      run :=
        let manifest :=
          "{\"packages\": [{\"type\": \"git\", \"name\": \"g\", \"url\": \"https://example.invalid/g\", \"rev\": \"abc\", \"inputRev\": \"v0\"}, {\"type\": \"path\", \"name\": \"«editor-core»\", \"dir\": \"/w/lean\"}, {\"type\": \"path\", \"name\": \"«default-set»\", \"dir\": \"/w/packages\"}]}"
        pure
          (resolveNames (generated ++ #[gitPackage, hello]) (some manifest) == #["g", "hello"] &&
            resolveNames
                (generated ++
                  #[{ gitPackage with
                      source := .git "https://example.invalid/g" (some "v0") none }])
                (some manifest) ==
              #[]) },
    { name :=
        "a path require is resolved when its manifest entry is not a path entry naming the same directory: a git entry, an inherited one at another directory, or a path at another; not when the entry names it spelled another way"
      run :=
        let core : Require := { name := "editor-core", source := .path "/w/lean" }
        let manifestWith (entry : String) : String :=
          "{\"packages\": [" ++ entry ++
            ", {\"type\": \"path\", \"name\": \"«default-set»\", \"dir\": \"/w/packages\"}]}"
        let git :=
          manifestWith
            "{\"type\": \"git\", \"name\": \"«editor-core»\", \"url\": \"file:///r\", \"rev\": \"abc\", \"inputRev\": \"nightly-1\", \"subDir\": \"lean\", \"inherited\": true}"
        let inheritedElsewhere :=
          manifestWith
            "{\"type\": \"path\", \"name\": \"«editor-core»\", \"dir\": \"/elsewhere/lean\", \"inherited\": true}"
        let pathElsewhere :=
          manifestWith
            "{\"type\": \"path\", \"name\": \"«editor-core»\", \"dir\": \"/elsewhere/lean\", \"inherited\": false}"
        let same :=
          manifestWith
            "{\"type\": \"path\", \"name\": \"«editor-core»\", \"dir\": \"/w/packages/../lean\", \"inherited\": true}"
        let required := #[core, { name := "default-set", source := .path "/w/packages" }]
        pure
          (resolveNames required (some git) == #["editor-core"] &&
            resolveNames required (some inheritedElsewhere) == #["editor-core"] &&
            resolveNames required (some pathElsewhere) == #["editor-core"] &&
            resolveNames required (some same) == #[]) },
    { name :=
        "with a git dependency and no git, the build says git is required and how to get it, runs nothing more, and the buffer ends failed; a git that exits 1 is the same"
      run :=
        let facts := lakefileWith #[gitPackage]
        match orderFor facts with
        | none => pure false
        | some order =>
          let check (scripts : Array Process.Script) (how : String)
            (runs : Array (String × Array String)) : Bool :=
            match buildDriver (runningWith facts) scripts with
            | none => false
            | some driver =>
              let done := built driver order
              let echo := done.loop.state.echo
              echo.startsWith "packages: git is required to fetch g, and none works here (" &&
                (echo.splitOn how).length == 2 &&
                echo.endsWith
                  "): install it with `xcode-select --install` on macOS, or from https://git-scm.com, then :reload; this editor keeps running" &&
                startedRuns done == runs &&
                failedWith done "git is required" &&
                (bufferLines done)[0]? == some (header order)
          pure
            (check #[] "cannot start `git`" #[] &&
              check #[replied (tool order "git") 1] "exited with status 1"
                #[("git", #["--version"])]) },
    { name :=
        "a Reservoir dependency is fetched with git: with no git, the build says git is required to fetch it and starts no lake command"
      run :=
        let facts := lakefileWith #[{ name := "b", source := .reservoir "lc" none }]
        match orderFor facts with
        | none => pure false
        | some order =>
          match buildDriver (runningWith facts) #[] with
          | none => pure false
          | some driver =>
            let done := built driver order
            pure
              (order.fetched == #["b"] &&
                done.loop.state.echo.startsWith
                  "packages: git is required to fetch b, and none works here (" &&
                (done.loop.state.echo.splitOn "cannot start `git`").length == 2 &&
                startedRuns done == #[] &&
                !(startedRuns done).any (·.1 == order.lake) &&
                failedWith done "git is required") },
    { name :=
        "a set's build runs no lake query and no cargo: the commands it starts are git (when fetched), lake update (when resolving), cat, lake build, the probe, mv and rm"
      run :=
        let facts := lakefileWith #[gitPackage, hello]
        match orderFor facts with
        | none => pure false
        | some order =>
          let resolve :=
            streaming (lakeCommand order (#["update", "--keep-toolchain"] ++ order.resolve)) #[]
          let (scripts, streams) := succeeding order
          match
            buildDriver (runningWith facts)
              (#[replied (tool order "git") 0 "git version 2.50.0"] ++ scripts)
              (streams.push resolve) with
          | none => pure false
          | some driver =>
            let done := built driver order
            let started := startedRuns done
            let allowed (program : String) (arguments : Array String) : Bool :=
              program == "git" ||
                (program == order.lake &&
                  (arguments.take 1 == #["update"] ||
                    arguments.take 2 == #["build", ":editorInstall"])) ||
                ["/bin/cat", "/bin/mv", "/bin/rm"].contains program ||
                program.endsWith "/editor"
            pure
              (done.handOver.isSome &&
                started.all (fun (program, arguments) => allowed program arguments) &&
                !started.any
                    (fun (program, arguments) =>
                      program == "cargo" || arguments.contains "query") &&
                started.any (·.2.contains ":editorInstall")) },
    { name :=
        "the resolve runs lake update for the requires the manifest lacks, and a failing build is shown, removes its staging directory, publishes nothing and keeps the editor running"
      run :=
        let facts := lakefileWith #[hello]
        match orderFor facts with
        | none => pure false
        | some order =>
          let resolve :=
            streaming
              (lakeCommand order
                #["update", "--keep-toolchain", "default-set", "editor-core", "hello"])
              #["updated"]
          let failing :=
            streaming (install order) #["error: undefined symbol: leanmacs_no_such_symbol"] 1
          match buildDriver (runningWith facts) (succeeding order).1 #[resolve, failing] with
          | none => pure false
          | some driver =>
            let done := built driver order
            pure
              (done.loop.state.echo ==
                  "packages: lake build exited with status 1; this editor keeps running" &&
                (bufferLines done).contains "updated" &&
                (bufferLines done).contains "error: undefined symbol: leanmacs_no_such_symbol" &&
                failedWith done "lake build exited with status 1" &&
                (startedRuns done).contains ("/bin/rm", #["-rf", staging]) &&
                !(startedRuns done).any (·.1 == "/bin/mv") &&
                done.handOver.isNone) },
    { name :=
        "every command the build runs with the toolchain, git, lake update and lake build, has the user's Lean, Lake and compiler variables removed and then the build record set over them, LEAN_CC too when the record holds it"
      run :=
        let facts := lakefileWith #[gitPackage, hello]
        match orderFor facts with
        | none => pure false
        | some order =>
          let resolve :=
            streaming (lakeCommand order (#["update", "--keep-toolchain"] ++ order.resolve)) #[]
          let (scripts, streams) := succeeding order
          match
            buildDriver (runningWith facts)
              (#[replied (tool order "git") 0 "git version 2.50.0"] ++ scripts)
              (streams.push resolve) with
          | none => pure false
          | some driver =>
            let done := built driver order
            let tools := done.jobs.processes.started.filter (·.directory.toString == "/c")
            pure
              (tools.map (·.program) == #["git", "/t/bin/lake", "/t/bin/lake"] &&
                tools.all
                  (fun command =>
                    !command.environment.clear && command.environment.unset == clearedVariables &&
                      command.environment.set.take 1 == #[("LEAN_CC", "/usr/bin/cc")]) &&
                ["LEAN_CC", "LEAN_AR", "LEAN_SYSROOT", "LEAN", "LEAN_PATH", "LEAN_SRC_PATH",
                      "LAKE_HOME", "LAKE_OVERRIDE_LEAN", "ELAN_TOOLCHAIN", "CC", "AR"].all
                  clearedVariables.contains) },
    { name :=
        "a build that fails for want of a header of the system's C library says which tooling is missing and how to get it, in the buffer's failure line and the echo area; a framework or a library the link lacks too; any other line says nothing more"
      run :=
        let facts := lakefileWith #[hello]
        match orderFor facts with
        | none => pure false
        | some order =>
          let resolve :=
            streaming
              (lakeCommand order
                #["update", "--keep-toolchain", "default-set", "editor-core", "hello"])
              #[]
          let failing :=
            streaming (install order) #["c/glue.c:1:10: fatal error: 'stdio.h' file not found"] 1
          match buildDriver (runningWith facts) (succeeding order).1 #[resolve, failing] with
          | none => pure false
          | some driver =>
            let done := built driver order
            let says (text part : String) : Bool := (text.splitOn part).length > 1
            pure
              (failedWith done
                  "lake build exited with status 1: a package's C includes <stdio.h>, a header of the system's C library or SDK" &&
                says done.loop.state.echo "xcode-select --install" &&
                done.loop.state.echo.endsWith "; this editor keeps running" &&
                ((missingTooling? "ld64.lld: error: framework not found for -framework Metal").map
                    (says · "the system framework Metal")) ==
                  some true &&
                ((missingTooling? "ld64.lld: error: library not found for -lsqlite3").map
                    (says · "the system library sqlite3")) ==
                  some true &&
                missingTooling? "ld64.lld: error: undefined symbol: leanmacs_no_such_symbol" ==
                  none) },
    { name :=
        "a library target whose tool is missing fails the build with the sentence naming the package and the tool, its staging directory removed and nothing published"
      run :=
        let facts := lakefileWith #[hello]
        match orderFor facts with
        | none => pure false
        | some order =>
          let resolve :=
            streaming
              (lakeCommand order
                #["update", "--keep-toolchain", "default-set", "editor-core", "hello"])
              #[]
          -- The line Lake prints for the staging's failure, as a real
          -- `lake build :editorInstall` with no cargo on the PATH printed it
          -- (the core's `stageLibraries`, `libraryToolRequired`).
          let sentence :=
            "cargo is required to build echo's library, and none works here (could not execute external process 'cargo'): install it with rustup from https://rustup.rs, or use the package's prebuilt library, as its documentation says, then :reload"
          let failing :=
            streaming (install order)
              #["✖ [3/9] Running echo/editorLibrary",
                "error: external command 'cargo' exited with code 255", s!"error: {sentence}"]
              1
          match buildDriver (runningWith facts) (succeeding order).1 #[resolve, failing] with
          | none => pure false
          | some driver =>
            let done := built driver order
            pure
              (failedWith done s!"lake build exited with status 1: {sentence}" &&
                (startedRuns done).contains ("/bin/rm", #["-rf", staging]) &&
                !(startedRuns done).any (·.1 == "/bin/mv") &&
                missingTooling? "error: external command 'cargo' exited with code 255" == none) },
    { name :=
        "a package still declaring an editorRustCrate target fails the build with lake build's status and the sentence naming the package and pointing at package libraries, its staging directory removed and nothing published; an unrelated line is no such refusal"
      run :=
        let facts := lakefileWith #[hello]
        match orderFor facts with
        | none => pure false
        | some order =>
          let resolve :=
            streaming
              (lakeCommand order
                #["update", "--keep-toolchain", "default-set", "editor-core", "hello"])
              #[]
          -- The line Lake prints for the staging's refusal (the core's
          -- `setLibraries`, `rustCrateRefusal "acp"` in lean/lakefile.lean).
          let sentence :=
            "acp declares an `editorRustCrate` target, but the editor no longer compiles a package's Rust into its own archive: ship it as a package library of its own, declared with an `editorLibrary` target and written against `editor-package` (docs/packages/writing-a-package.md, 'A native library')"
          let failing :=
            streaming (install order) #["✖ [2/9] Running editorLibraries", s!"error: {sentence}"] 1
          match buildDriver (runningWith facts) (succeeding order).1 #[resolve, failing] with
          | none => pure false
          | some driver =>
            let done := built driver order
            pure
              (failedWith done s!"lake build exited with status 1: {sentence}" &&
                done.loop.state.echo ==
                  s!"packages: lake build exited with status 1: {sentence}; this editor keeps running" &&
                (startedRuns done).contains ("/bin/rm", #["-rf", staging]) &&
                !(startedRuns done).any (·.1 == "/bin/mv") &&
                rustCrateRefused? s!"error: {sentence}" == some sentence &&
                rustCrateRefused? "error: external command 'cargo' exited with code 255" == none &&
                rustCrateRefused? "✖ [2/9] Running editorLibraries" == none) },
    { name :=
        "a bundle's lake killed at its start, or refused, as macOS refuses a quarantined tool, ends the build saying macOS refused the bundled toolchain and how to remove the flag; a lake outside a bundle, or another failure, says what it said before"
      run :=
        let facts := lakefileWith #[hello]
        let bundled := "/Applications/Leanmacs.app/Contents/Resources/lean/toolchain/bin/lake"
        match decide (runningWith facts (lake := some bundled)) facts false with
        | .build order =>
          let resolve :=
            { command :=
                lakeCommand order
                  #["update", "--keep-toolchain", "default-set", "editor-core", "hello"]
              steps := #[], exit := .signal 9 : Process.StreamScript }
          match buildDriver (runningWith facts (lake := some bundled)) #[] #[resolve] with
          | none => pure false
          | some driver =>
            let done := built driver order
            pure
              (done.loop.state.echo ==
                  s!"packages: macOS refused to run the bundled toolchain ({bundled}); remove the quarantine flag: xattr -dr com.apple.quarantine /Applications/Leanmacs.app; this editor keeps running" &&
                refusedToolchain? bundled "could not start: Operation not permitted" ==
                  some
                    s!"macOS refused to run the bundled toolchain ({bundled}); remove the quarantine flag: xattr -dr com.apple.quarantine /Applications/Leanmacs.app" &&
                refusedToolchain? "/t/bin/lake" "was ended by the signal 9" == none &&
                refusedToolchain? bundled "exited with status 1" == none)
        | _ => pure false },
    { name :=
        "macOS refusing the bundle's lake at lake update or at lake build :editorInstall, killed, ends the build saying so and how to remove the flag, and nothing else"
      run :=
        let facts := lakefileWith #[hello]
        let bundled := "/Applications/Leanmacs.app/Contents/Resources/lean/toolchain/bin/lake"
        let running := runningWith facts (lake := some bundled)
        match decide running facts false with
        | .build order =>
          let refusal :=
            s!"macOS refused to run the bundled toolchain ({bundled}); remove the quarantine flag: xattr -dr com.apple.quarantine /Applications/Leanmacs.app"
          let resolveCommand :=
            lakeCommand order #["update", "--keep-toolchain", "default-set", "editor-core", "hello"]
          let resolve := streaming resolveCommand #[]
          let scripts := (succeeding order).1
          let refusedWith (scripts : Array Process.Script) (streams : Array Process.StreamScript) :
            Bool :=
            match buildDriver running scripts streams with
            | none => false
            | some driver =>
              let done := built driver order
              done.loop.state.echo == s!"packages: {refusal}; this editor keeps running" &&
                ((bufferLines done).back?.map
                    (·.startsWith s!"Package build failed: {refusal} after ")) ==
                  some true &&
                !(startedRuns done).any (·.1 == "/bin/mv")
          pure
            (refusedWith scripts
                (#[resolve,
                  { command := install order, steps := #[], exit := .signal 9 :
                    Process.StreamScript }]) &&
              refusedWith scripts
                #[{ command := resolveCommand, steps := #[], exit := .signal 9 :
                    Process.StreamScript }])
        | _ => pure false },
    { name :=
        "how a step running lake failed is decided once: macOS refusing a bundle's lake is said as it is at every step, and any other end after the step"
      run :=
        let bundled := "/Applications/Leanmacs.app/Contents/Resources/lean/toolchain/bin/lake"
        let killed := Ended.describe (.signal 9)
        let refusal := (refusedToolchain? bundled killed).getD ""
        pure
          (LakeFailure.of bundled killed == .refused refusal &&
            LakeFailure.of bundled "could not start: Operation not permitted" ==
              .refused ((refusedToolchain? bundled "Operation not permitted").getD "") &&
            LakeFailure.of "/t/bin/lake" killed == .ended killed &&
            LakeFailure.of bundled "exited with status 1" == .ended "exited with status 1" &&
            (LakeFailure.refused refusal).describe "lake build" == refusal &&
            (LakeFailure.refused refusal).describe "lake update" == refusal &&
            (LakeFailure.ended "exited with status 1").describe "lake build" ==
              "lake build exited with status 1") },
    { name :=
        "a manifest whose editor-core is git, a path at another directory, or missing ends the build after lake update, before lake build, makes no staging directory, and says why and how to fix it; the set's inherited entry for the running core, spelled <set>/../lean, passes"
      run :=
        let facts := lakefileWith #[hello]
        match orderFor facts with
        | none => pure false
        | some order =>
          let resolve :=
            streaming
              (lakeCommand order
                #["update", "--keep-toolchain", "default-set", "editor-core", "hello"])
              #[]
          let fix :=
            "not this editor's core /w/lean; require it at the root of /c/lakefile.toml with path = \"/w/lean\", as its last require, after every other (:package-install and :package-remove write it), then :reload"
          let refused (manifest : String) (what : String) : Bool :=
            match buildDriver (runningWith facts) #[manifestRead manifest] #[resolve] with
            | none => false
            | some driver =>
              let done := built driver order
              let how := s!"the package set resolves editor-core to {what}, {fix}"
              done.loop.state.echo == s!"packages: {how}; this editor keeps running" &&
                failedWith done how &&
                !(startedRuns done).any (·.2.contains ":editorInstall") &&
                (startedRuns done).any (·.2.contains "update") &&
                !done.jobs.files.directories.any (·.toString == "/d/editors")
          let git :=
            "{\"packages\": [{\"type\": \"git\", \"name\": \"«editor-core»\", \"url\": \"file:///r\", \"rev\": \"abc\", \"inputRev\": \"nightly-1\", \"subDir\": \"lean\", \"inherited\": true}]}"
          let elsewhere :=
            "{\"packages\": [{\"type\": \"path\", \"name\": \"«editor-core»\", \"dir\": \"/elsewhere/lean\", \"inherited\": false}]}"
          let inherited :=
            "{\"packages\": [{\"type\": \"path\", \"name\": \"«editor-core»\", \"dir\": \"/w/packages/../lean\", \"inherited\": true}]}"
          let (scripts, streams) := succeeding order (manifest := inherited)
          let passes :=
            match buildDriver (runningWith facts) scripts (streams.push resolve) with
            | none => false
            | some driver =>
              ((bufferLines (built driver order)).back?.map
                  (·.startsWith "Package build finished after")) ==
                some true
          pure
            (refused git "git file:///r at abc" &&
              refused elsewhere "the directory /elsewhere/lean" &&
              refused "{\"packages\": []}" "nothing" &&
              passes) },
    { name :=
        "a set whose agents-api a package's require won ends the build after lake update, before lake build, makes no staging directory, and says which package won and which table to move"
      run :=
        let facts := repairedLakefileWith #[ownAgents, dispatcher]
        match orderFor facts with
        | none => pure false
        | some order =>
          let resolve :=
            streaming (lakeCommand order (#["update", "--keep-toolchain"] ++ order.resolve)) #[]
          let scripts :=
            #[manifestRead losingManifest,
              replied (rootCommand "/bin/cat" #["/x/dispatcher/lake-manifest.json"]) 0
                dispatcherManifest]
          match buildDriver (runningWith facts) scripts #[resolve] with
          | none => pure false
          | some driver =>
            let done := built driver order
            let how :=
              lostTo "agents-api" "git file:///p at abc" "dispatcher" "path /w/packages/agents-api"
            pure
              (done.loop.state.echo == s!"packages: {how}; this editor keeps running" &&
                failedWith done how &&
                !(startedRuns done).any (·.2.contains ":editorInstall") &&
                (startedRuns done).any (·.2.contains "update") &&
                !done.jobs.files.directories.any (·.toString == "/d/editors")) },
    { name :=
        "a set whose every root require resolves to the user's own builds, and reads no package's own manifest"
      run :=
        let facts := repairedLakefileWith #[dispatcher, ownAgents]
        match orderFor facts with
        | none => pure false
        | some order =>
          let resolve :=
            streaming (lakeCommand order (#["update", "--keep-toolchain"] ++ order.resolve)) #[]
          let winning :=
            manifestOf
              [pathEntry "default-set" "/w/packages",
                pathEntry "agents-api" "/w/packages/agents-api",
                pathEntry "dispatcher" "/x/dispatcher", pathEntry "editor-core" "/w/lean"]
          let (scripts, streams) := succeeding order (manifest := winning)
          match buildDriver (runningWith facts) scripts (streams.push resolve) with
          | none => pure false
          | some driver =>
            let done := built driver order
            pure
              ((bufferLines done).back?.map (·.startsWith "Package build finished after") ==
                  some true &&
                !(startedRuns done).any fun (program, arguments) =>
                    program == "/bin/cat" &&
                      arguments.any fun path =>
                        path.endsWith "/lake-manifest.json" && path != "/c/lake-manifest.json") },
    { name :=
        "the core check resolves a relative editor-core entry against the config directory, as the fingerprint and the edits do: ../lean from /w/x is the running core at /w/lean and passes, lean is refused"
      run :=
        let entry (directory : String) : String :=
          s!"\{\"packages\": [\{\"type\": \"path\", \"name\": \"«editor-core»\", \"dir\": \"{directory}\", \"inherited\": false}]}"
        pure
          (coreRefusal? "/w/x" "/w/lean" (some (entry "../lean")) == none &&
            ((coreRefusal? "/w/x" "/w/lean" (some (entry "lean"))).map
                (·.startsWith
                  "the package set resolves editor-core to the directory /w/x/lean,")) ==
              some true &&
            requireRefusal? "/w/x" "/w/lean" #[] (some (entry "lean")) #[] ==
              coreRefusal? "/w/x" "/w/lean" (some (entry "lean")) &&
            requireRefusal? "/w/x" "/w/lean" #[] (some (entry "../lean")) #[] == none) },
    { name :=
        "a set where a package's require of a name won over the user's own is refused, naming the name, what it resolved to, the package that required it, the user's require and the table to move below that package's"
      run :=
        pure
          (requireRefusal? "/c" "/w/lean" losingOrder (some losingManifest)
                #[("dispatcher", dispatcherManifest)] ==
              some
                "the package set resolves agents-api to git file:///p at abc, which dispatcher requires, not your own require of it (path /w/packages/agents-api); move the [[require]] table of agents-api in /c/lakefile.toml below dispatcher's, keeping editor-core's last, then :reload" &&
            lostRequires "/c" losingOrder losingManifest == #[ownAgents]) },
    { name :=
        "the package named is the one Lake resolved first: of the root requires after the user's own, the last in the file whose own manifest holds the name; one before the user's require is never named"
      run :=
        let other : Require := { name := "other", source := .path "/x/other" }
        let earlier : Require := { name := "earlier", source := .path "/x/earlier" }
        let required := #[earlier, ownAgents, dispatcher, other]
        let manifests :=
          #[("earlier", dispatcherManifest), ("dispatcher", dispatcherManifest),
            ("other", dispatcherManifest)]
        pure
          (winner? "agents-api" required manifests == some "other" &&
            winner? "agents-api" required (manifests.extract 0 2) == some "dispatcher" &&
            winner? "agents-api" required (manifests.extract 0 1) == none &&
            requireRefusal? "/c" "/w/lean" required (some losingManifest) manifests ==
              some
                (lostTo "agents-api" "git file:///p at abc" "other"
                  "path /w/packages/agents-api")) },
    { name :=
        "a package that pulls the name in through a package of its own is still named: its manifest lists the name as an inherited entry"
      run :=
        let transitive :=
          manifestOf
            [gitEntry "middle" "file:///m" "def", clonedAgents,
              gitEntry "editor-core" "file:///p" "abc" none (some "lean")]
        pure
          (winner? "agents-api" losingOrder #[("dispatcher", transitive)] == some "dispatcher") },
    { name :=
        "a set where a name won and no later root require's manifest holds it says a package of the set required it and to move the user's table to just above editor-core's"
      run :=
        pure
          (requireRefusal? "/c" "/w/lean" losingOrder (some losingManifest) #[] ==
            some
              "the package set resolves agents-api to git file:///p at abc, which a package of the set requires, not your own require of it (path /w/packages/agents-api); move the [[require]] table of agents-api in /c/lakefile.toml to just above editor-core's, keeping editor-core's last, then :reload") },
    { name :=
        "a root require's own manifest is read in its directory for a path require, normalised against the config directory, and in its clone under <config>/.lake/packages, at its subDir, for a git or Reservoir one"
      run :=
        pure
          (({ name := "g", source := .git "https://h/g" (some "v1") (some "sub") } :
                    Require).manifestPath
                "/c" ==
              "/c/.lake/packages/g/sub/lake-manifest.json" &&
            ({ name := "g", source := .git "https://h/g" none none } : Require).manifestPath "/c" ==
              "/c/.lake/packages/g/lake-manifest.json" &&
            ({ name := "r", source := .reservoir "scope" none } : Require).manifestPath "/c" ==
              "/c/.lake/packages/r/lake-manifest.json" &&
            ({ name := "p", source := .path "../q/../p" } : Require).manifestPath "/w/x" ==
              "/w/p/lake-manifest.json" &&
            ({ name := "p", source := .path "/w/p" } : Require).manifestPath "/c" ==
              "/w/p/lake-manifest.json") },
    { name :=
        "a set whose agents-api a git-installed package's require won names that package: its own manifest is read in its clone at <config>/.lake/packages/<name>/<subDir>"
      run :=
        let gitDispatcher : Require :=
          { name := "dispatcher", source := .git "https://h/dispatcher" (some "v1") (some "pkg") }
        let facts := repairedLakefileWith #[ownAgents, gitDispatcher]
        match orderFor facts with
        | none => pure false
        | some order =>
          let resolve :=
            streaming (lakeCommand order (#["update", "--keep-toolchain"] ++ order.resolve)) #[]
          let manifest :=
            manifestOf
              [pathEntry "default-set" "/w/packages", clonedAgents,
                gitEntry "dispatcher" "https://h/dispatcher" "def" (some "v1") (some "pkg"),
                pathEntry "editor-core" "/w/lean"]
          let scripts :=
            #[replied (tool order "git") 0 "git version 2.50.0", manifestRead manifest,
              replied
                (rootCommand "/bin/cat" #["/c/.lake/packages/dispatcher/pkg/lake-manifest.json"]) 0
                dispatcherManifest]
          match buildDriver (runningWith facts) scripts #[resolve] with
          | none => pure false
          | some driver =>
            let done := built driver order
            let how :=
              lostTo "agents-api" "git file:///p at abc" "dispatcher" "path /w/packages/agents-api"
            pure (failedWith done how && !(startedRuns done).any (·.2.contains ":editorInstall")) },
    { name :=
        "a git require resolves to the user's own only with the same url, subDir and asked revision; a path require only to a path entry naming its directory, relative ones resolved against the config directory; a reservoir require to any git entry"
      run :=
        let gitRequire : Require :=
          { name := "g", source := .git "https://h/g" (some "v1") (some "sub") }
        let gitWith (url : String) (inputRev : String) (subDir : Option String) : String :=
          manifestOf [gitEntry "g" url "abc" (some inputRev) subDir]
        let pathRequire : Require := { name := "p", source := .path "/w/p" }
        let reservoir : Require := { name := "r", source := .reservoir "scope" none }
        pure
          (gitRequire.resolvedBy "/c" (gitWith "https://h/g" "v1" (some "sub")) &&
            !gitRequire.resolvedBy "/c" (gitWith "https://h/other" "v1" (some "sub")) &&
            !gitRequire.resolvedBy "/c" (gitWith "https://h/g" "v1" (some "other")) &&
            !gitRequire.resolvedBy "/c" (gitWith "https://h/g" "v1" none) &&
            !gitRequire.resolvedBy "/c" (gitWith "https://h/g" "v2" (some "sub")) &&
            ({ gitRequire with source := .git "https://h/g" none (some "sub") } :
                  Require).resolvedBy
              "/c" (gitWith "https://h/g" "v2" (some "sub")) &&
            pathRequire.resolvedBy "/c" (manifestOf [pathEntry "p" "/w/p"]) &&
            pathRequire.resolvedBy "/w/x"
              (manifestOf [pathEntry "p" "../q/../p" (inherited := true)]) &&
            !pathRequire.resolvedBy "/c" (manifestOf [pathEntry "p" "/elsewhere/p"]) &&
            !pathRequire.resolvedBy "/c" (manifestOf [gitEntry "p" "https://h/p" "abc"]) &&
            reservoir.resolvedBy "/c" (manifestOf [gitEntry "r" "https://reservoir/r" "abc"]) &&
            !reservoir.resolvedBy "/c" (manifestOf [pathEntry "r" "/w/r"]) &&
            ({ name := "r", source := .reservoir "scope" none } : Require).describe "/c" ==
              "reservoir scope" &&
            gitRequire.describe "/c" == "git https://h/g at v1" &&
            ({ name := "p", source := .path "p" } : Require).describe "/c" == "path /c/p") },
    { name :=
        "a set where every root require resolves to the user's own is not refused: agents-api after the package that requires it; nor is a require the manifest holds no entry of, which Lake reports itself"
      run :=
        let winning :=
          #[{ name := "default-set", source := .path "/w/packages" }, dispatcher, ownAgents]
        let manifest :=
          manifestOf
            [pathEntry "default-set" "/w/packages", pathEntry "agents-api" "/w/packages/agents-api",
              pathEntry "dispatcher" "/x/dispatcher", pathEntry "editor-core" "/w/lean"]
        pure
          (requireRefusal? "/c" "/w/lean" winning (some manifest)
                #[("dispatcher", dispatcherManifest)] ==
              none &&
            requireRefusal? "/c" "/w/lean" losingOrder (some ownManifest) #[] == none &&
            lostRequires "/c" winning manifest == #[]) },
    { name :=
        "the core is the rule's first case: a manifest that loses both editor-core and agents-api is refused with the core's message"
      run :=
        let both :=
          manifestOf
            [pathEntry "default-set" "/w/packages", clonedAgents,
              gitEntry "editor-core" "file:///p" "abc" (some "nightly-1") (some "lean")]
        pure
          (requireRefusal? "/c" "/w/lean" losingOrder (some both)
                #[("dispatcher", dispatcherManifest)] ==
              coreRefusal? "/c" "/w/lean" (some both) &&
            (coreRefusal? "/c" "/w/lean" (some both)).isSome &&
            requireRefusal? "/c" "/w/lean" losingOrder none #[] ==
              coreRefusal? "/c" "/w/lean" none) },
    { name := "a probe that fails removes the staging directory and publishes nothing"
      run :=
        let facts := lakefileWith #[hello]
        match orderFor facts with
        | none => pure false
        | some order =>
          let resolve :=
            streaming
              (lakeCommand order
                #["update", "--keep-toolchain", "default-set", "editor-core", "hello"])
              #[]
          let (scripts, streams) := succeeding order (probe := "dyld: no\n")
          match buildDriver (runningWith facts) scripts (streams.push resolve) with
          | none => pure false
          | some driver =>
            let done := built driver order
            pure
              (failedWith done "the new editor did not start" &&
                (startedRuns done).contains ("/bin/rm", #["-rf", staging]) &&
                !(startedRuns done).any (·.1 == "/bin/mv")) },
    { name :=
        "a probe whose package initialiser threw ends the build failed with probeFailed's text, which carries the error, removes the staging directory and publishes nothing"
      run :=
        let facts := lakefileWith #[hello]
        match orderFor facts with
        | none => pure false
        | some order =>
          let resolve :=
            streaming
              (lakeCommand order
                #["update", "--keep-toolchain", "default-set", "editor-core", "hello"])
              #[]
          -- Lean's generated `main` prints an initialiser's uncaught error
          -- and exits 1, before the editor's `main` prints anything. What a
          -- package's refused library throws is the core's sentence, each
          -- pinned through `probeFailed` (`ModelTest.packageLibraryChecks`).
          let thrown := "uncaught exception: a package's library was refused"
          let (scripts, streams) :=
            succeeding order (probe := "") (probeCode := 1) (probeStderr := thrown ++ "\n")
          let probe : Process.Ran :=
            { exit := .code 1, stdout := .empty, stderr := (thrown ++ "\n").toUTF8 }
          match buildDriver (runningWith facts) scripts (streams.push resolve) with
          | none => pure false
          | some driver =>
            let done := built driver order
            pure
              (probeFailed (.ok probe) ==
                  some s!"the new editor did not start: it exited with status 1; {thrown}" &&
                failedWith done s!"{(probeFailed (.ok probe)).getD ""} after" &&
                (startedRuns done).contains ("/bin/rm", #["-rf", staging]) &&
                !(startedRuns done).any (·.1 == "/bin/mv")) },
    { name :=
        "a build that succeeds writes the record, publishes version 1 of its core, ends the buffer finished and restarts into it"
      run :=
        let facts := lakefileWith #[hello]
        match orderFor facts with
        | none => pure false
        | some order =>
          let resolve :=
            streaming
              (lakeCommand order
                #["update", "--keep-toolchain", "default-set", "editor-core", "hello"])
              #[]
          let (scripts, streams) := succeeding order
          match buildDriver (runningWith facts) scripts (streams.push resolve) with
          | none => pure false
          | some driver =>
            let done := built driver order
            let record : Fingerprint :=
              { required := order.required, pins := #[], set := some "default-set" }
            pure
              ((bufferLines done).back?.map (·.startsWith "Package build finished after") ==
                  some true &&
                (bufferLines done).contains "Linking editor" &&
                (startedRuns done).contains ("/bin/mv", #[staging, "/d/editors/c0/1"]) &&
                bytesAt done (staging ++ "/editor.packages") == some record.text.toUTF8 &&
                (done.handOver.map (·.handover.candidates.toList.head?)) ==
                  some (some (System.FilePath.mk "/d/editors/c0/1/editor"))) },
    { name :=
        "a build that succeeds with no state directory ends the buffer finished, hands nothing over, and says the new editor starts at the next launch"
      run :=
        let facts := lakefileWith #[hello]
        match orderFor facts with
        | none => pure false
        | some order =>
          let resolve :=
            streaming
              (lakeCommand order
                #["update", "--keep-toolchain", "default-set", "editor-core", "hello"])
              #[]
          let (scripts, streams) := succeeding order
          match buildDriver (runningWith facts) scripts (streams.push resolve) with
          | none => pure false
          | some driver =>
            let stateless :=
              { driver with
                loop :=
                  { driver.loop with state := { driver.loop.state with stateDirectory := none } } }
            let done := built stateless order
            pure
              ((bufferLines done).back?.map (·.startsWith "Package build finished after") ==
                  some true &&
                done.loop.state.echo ==
                  "packages: built /d/editors/c0/1/editor; it starts at the next launch" &&
                done.handOver.isNone) },
    { name :=
        "pruning keeps the version before the new one and the running editor's core, and removes older versions, other cores and staging directories"
      run :=
        pure
          (pruned "/d" "c1" 3 #["1", "2", "3", "x"] #["c1", "c0", "cold", "staging-4"]
                "/d/editors/c0/5/editor" ==
              #["/d/editors/c1/1", "/d/editors/cold", "/d/editors/staging-4"] &&
            nextVersion #["1", "2", "10", "staging", "x"] == 11 &&
            nextStaging #["staging-1", "staging-x", "3"] == 2) },
    { name :=
        "pruning never removes the version the running editor is under: an older version of the build's own core, or the one before the new one"
      run :=
        pure
          (pruned "/d" "c1" 3 #["1", "2", "3"] #["c1"] "/d/editors/c1/1/editor" == #[] &&
            pruned "/d" "c1" 4 #["1", "2", "3", "4"] #["c1"] "/d/editors/c1/1/editor" ==
              #["/d/editors/c1/2"] &&
            pruned "/d" "c1" 4 #["1", "2", "3", "4"] #["c1"] "/d/editors/c1/3/editor" ==
              #["/d/editors/c1/1", "/d/editors/c1/2"] &&
            pruned "/d" "c1" 13 #["1", "11", "12", "13"] #["c1"] "/d/editors/c1/1/editor" ==
              #["/d/editors/c1/11"]) }]

end ModelTest
