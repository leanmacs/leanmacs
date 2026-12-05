import Editor.PackageSet.Fetch
import Editor.Test.Jobs
import Editor.Test.PackageSet
import ModelTest.Check

/-!
# Model tests: `Editor/PackageSet/Fetch.lean`

The model tests of how a package's own manifest is read before
`:package-install` places it: `packageSetFetchChecks`. The git commands
are pinned as pure values, and `installedManifest` runs on the job model,
each command scripted on the process model, the runs read back from it.
The root module `ModelTest` runs them; its module doc says what each shows.
-/

namespace ModelTest

open Editor
open Editor.PackageSet
open Editor.Test
open Editor.Test.PackageSet

namespace FetchTest

/-- A git package at `v1`, in the subdirectory `pkg`. -/
def fetched : Require :=
  { name := "d", source := .git "https://h/d" (some "v1") (some "pkg") }

/-- The git command `git <arguments>` the fetch runs, in the config
directory `/c`. -/
def git (arguments : Array String) : Process.Command :=
  gitCommand "/c" arguments

/-- The removal of the scratch directory. -/
def removal : Process.Command :=
  rootCommand "/bin/rm" #["-rf", "/c/.lake/package-install/d"]

/-- The init of the scratch directory. -/
def initStep : Process.Command :=
  git #["init", "-q", "/c/.lake/package-install/d"]

/-- The fetch of `fetched`'s one revision. -/
def fetchStep : Process.Command :=
  git #["-C", "/c/.lake/package-install/d", "fetch", "-q", "--depth", "1", "https://h/d", "v1"]

/-- The read of `fetched`'s manifest at its subdirectory. -/
def showStep : Process.Command :=
  git #["-C", "/c/.lake/package-install/d", "show", "FETCH_HEAD:pkg/lake-manifest.json"]

/-- A manifest that pins `agents-api`. -/
def manifest : String :=
  "{\"packages\": [{\"type\": \"git\", \"name\": \"«agents-api»\", \"url\": \"https://h/r\", \"rev\": \"abc\"}]}"

/-- How `installedManifest "/c" require` ends on the process model with
`scripts`, and the commands it ran, in order. -/
def read (require : Require) (scripts : Array Process.Script) :
    Job.Outcome (Except String (Option String)) × Array Process.Command :=
  let (outcome, model) := (installedManifest "/c" require).runModel { processes := { scripts } }
  (outcome, model.processes.started)

/-- Two answers of a read are equal when both are the same text, none, or
the same reason. -/
instance : BEq (Except String (Option String)) where
  beq
    | .ok one, .ok other => one == other
    | .error one, .error other => one == other
    | _, _ => false

/-- Two outcomes of a read are equal when both finished with equal answers
(`BEq` above), or both failed the same way, or both were cancelled. -/
instance : BEq (Job.Outcome (Except String (Option String))) where
  beq
    | .finished one, .finished other => one == other
    | .failed one, .failed other => one == other
    | .cancelled, .cancelled => true
    | _, _ => false

end FetchTest

open FetchTest in
/-- The checks of how a package's own manifest is read before it is
installed (`Editor/PackageSet/Fetch.lean`). -/
def packageSetFetchChecks : List Check :=
  [{  name :=
        "a git package's manifest is fetched into the config's scratch directory: init, a fetch of one revision (HEAD with none), and a show of the manifest at its subDir, each git run in the config directory with the build's toolchain variables removed"
      run :=
        let bare : Require := { name := "b", source := .git "https://h/b" none none }
        let environment : Process.Environment := { unset := clearedVariables }
        pure
          (gitManifestCommands "/c" fetched == some #[initStep, fetchStep, showStep] &&
            gitManifestCommands "/c" bare ==
              some
                #[git #["init", "-q", "/c/.lake/package-install/b"],
                  git
                    #["-C", "/c/.lake/package-install/b", "fetch", "-q", "--depth", "1",
                      "https://h/b", "HEAD"],
                  git
                    #["-C", "/c/.lake/package-install/b", "show",
                      "FETCH_HEAD:lake-manifest.json"]] &&
            gitManifestCommands "/c" hello == none &&
            gitManifestCommands "/c" { name := "r", source := .reservoir "lc" none } == none &&
            #[initStep, fetchStep, showStep].all fun command =>
              command.program == "git" && command.directory.toString == "/c" &&
                command.environment == environment) },
    { name :=
        "a path package's manifest is read in its directory, and none answers a package with none there"
      run :=
        let cat := replied (rootCommand "/bin/cat" #["/h/lake-manifest.json"]) 0 manifest
        pure
          (read hello #[cat] == (.finished (.ok (some manifest)), #[cat.command]) &&
            (read hello #[]).1 == .finished (.ok none)) },
    { name :=
        "a git package's manifest is fetched after git is found, the scratch directory removed before and after, and none answers a revision with no manifest"
      run :=
        let scripts (shown : Process.Script) : Array Process.Script :=
          #[replied (git #["--version"]) 0 "git version 2\n", replied removal, replied initStep,
            replied fetchStep, shown]
        let runs := #[git #["--version"], removal, initStep, fetchStep, showStep, removal]
        pure
          (read fetched (scripts (replied showStep 0 manifest)) ==
              (.finished (.ok (some manifest)), runs) &&
            read fetched (scripts (replied showStep 128 "" "fatal: path not in FETCH_HEAD\n")) ==
              (.finished (.ok none), runs)) },
    { name :=
        "with no git that works, the read says git is required, as the build does, and runs nothing else"
      run :=
        pure
          (read fetched #[] ==
              (.finished
                  (.error
                    (gitRequired #["d"]
                      (ProcessError.notFound
                          "cannot start `git` in /c: the model has no script for it").describe)),
                #[]) &&
            (read fetched #[replied (git #["--version"]) 1]).1 ==
              .finished (.error (gitRequired #["d"] "exited with status 1"))) },
    { name :=
        "a fetch that fails says the package could not be fetched to read its requires, with git's first line, and removes the scratch directory"
      run :=
        let scripts : Array Process.Script :=
          #[replied (git #["--version"]) 0, replied removal, replied initStep,
            replied fetchStep 128 "" "fatal: couldn't find remote ref v1\n"]
        pure
          (read fetched scripts ==
            (.finished
                (.error
                  "d could not be fetched to read its requires: git fetch exited with status 128: fatal: couldn't find remote ref v1"),
              #[git #["--version"], removal, initStep, fetchStep, removal])) },
    { name := "a Reservoir package's manifest is not read: none, with no run"
      run :=
        pure
          (read { name := "r", source := .reservoir "lc" none } #[] ==
            (.finished (.ok none), #[])) }]

end ModelTest
