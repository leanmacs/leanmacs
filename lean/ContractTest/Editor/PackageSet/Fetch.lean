import ContractTest.Check
import Editor.PackageSet.Fetch
import Editor.Test.Linked.Jobs
import Editor.Test.Linked.Services
import Editor.Test.Linked.UserSet

/-!
# Contract tests: `Editor/PackageSet/Fetch.lean`, on real git

The model checks (`ModelTest.packageSetFetchChecks`) pin the commands
`installedManifest` runs against scripted replies. These run the same job on
the runner over the library's process service, with the system's `git`, so
what the scripts stand for is shown to hold of git itself: `fetchChecks`. The
repository is made in a temporary directory of the check's own
(`Editor.Test.Linked.withFiles`, removed once the process service has ended
every child it ran there), with the kit's git runs, which read no global or
system config (`Editor.Test.Linked.gitSucceeds`), and fetched from a local
`file://` URL: nothing reaches the network. The root module `ContractTest`
runs them; its module doc says what each shows.
-/

namespace ContractTest

open Editor
open Editor.PackageSet

namespace FetchContract

/-- A package's manifest, pinning `name`. -/
def manifestPinning (name : String) : String :=
  s!"\{\"version\": \"1.3.0\", \"packages\": [\{\"type\": \"path\", \"name\": \"«{name}»\", \"dir\": \"../{name}\"}], \"name\": \"p\"}\n"

/-- Whether a read answered `expected`. -/
def answered (read : Except String (Option String)) (expected : String) : Bool :=
  match read with
  | .ok (some text) => text == expected
  | _ => false

end FetchContract

open FetchContract in
/-- The checks of `installedManifest` on the system's git, through the runner
over the library's process service (`Editor/PackageSet/Fetch.lean`). -/
def fetchChecks (services : Editor.Test.Linked.Services) : List Check :=
  [{  name :=
        "a git package's manifest is fetched with the system's git at an annotated tag, at its subDir, and at HEAD with no rev, into a config directory with no .lake yet, and the scratch directory is gone after"
      run :=
        Editor.Test.Linked.withFiles services.jobs (targets := [.processes]) fun tmp => do
          let home := tmp / "home"
          let repository := tmp / "repository"
          IO.FS.createDirAll home
          IO.FS.createDirAll (repository / "pkg")
          IO.FS.writeFile (repository / "lake-manifest.json") (manifestPinning "root-api")
          IO.FS.writeFile (repository / "pkg" / "lake-manifest.json") (manifestPinning "agents-api")
          let steps : List (Array String) :=
            [#["init", "-q"], #["add", "-A"], #["commit", "-q", "-m", "published"],
              #["tag", "-a", "v1", "-m", "v1"]]
          for arguments in steps do
            if let .error how←
                Editor.Test.Linked.gitSucceeds services home repository arguments then
              throw (IO.userError how)
          let config := tmp / "config"
          IO.FS.createDirAll config
          let url := s!"file://{repository}"
          let tagged : Require := { name := "d", source := .git url (some "v1") (some "pkg") }
          let head : Require := { name := "e", source := .git url none none }
          let outcome ←
            Editor.Test.Linked.runOnTimers services.jobs do
                let atTag ← installedManifest config.toString tagged
                let atHead ← installedManifest config.toString head
                return answered atTag (manifestPinning "agents-api") &&
                    answered atHead (manifestPinning "root-api")
          let left ← (System.FilePath.mk (scratchDirectory config.toString "d")).pathExists
          return outcome == .finished true && !left }]

end ContractTest
