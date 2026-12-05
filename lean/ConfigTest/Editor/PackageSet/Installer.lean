import ConfigTest.Check
import Editor.Config.Lakefile.Toml
import Editor.PackageSet.Installer

/-!
# Config tests: `Editor/PackageSet/Installer.lean`

The tests of the install script's edit of a config's lakefile
(`requirePackage`) on real files, in a temporary directory each check owns,
the lakefile read back with Lake's own TOML loader:
`packageSetInstallerChecks`. The root module `ConfigTest` runs them; its
module doc says what each shows.
-/

namespace ConfigTest

open Editor
open Editor.PackageSet

namespace InstallerTest

/-- A package's `lake-manifest.json` with an entry of each of `names`, as
Lake writes them, quoted. -/
def manifestOf (names : List String) : String :=
  let entry (name : String) : String :=
    s!"\{\"type\": \"path\", \"scope\": \"\", \"name\": \"«{name}»\", \"manifestFile\": \"lake-manifest.json\", \"inherited\": false, \"dir\": \"../{name}\", \"configFile\": \"lakefile.toml\"}"
  s!"\{\"version\": \"1.3.0\", \"packagesDir\": \".lake/packages\", \"packages\": [{", ".intercalate (names.map entry)}], \"name\": \"x\", \"lakeDir\": \".lake\"}\n"

/-- Makes the package directory `directory`, with a manifest pinning
`names` when there are any. -/
def package (directory : System.FilePath) (names : List String) : IO Unit := do
  IO.FS.createDirAll directory
  unless names.isEmpty do
    IO.FS.writeFile (directory / "lake-manifest.json") (manifestOf ("editor-core" :: names))

/-- The names of the requires of `config`'s lakefile, as Lake reads them. -/
def requiredNames (config : System.FilePath) : IO (Option (List String)) := do
  let text ← IO.FS.readFile (config / "lakefile.toml")
  return (← Config.Lakefile.Toml.requireEntries text).toOption.map fun required =>
      required.toList.map (·.name)

/-- What `requirePackage` said it did; none when it refused. -/
def said? : Except String String → Option String
  | .ok line => some line
  | .error _ => none

end InstallerTest

open InstallerTest in
/-- The checks of the install script's edit of a config's lakefile
(`Editor/PackageSet/Installer.lean`). -/
def packageSetInstallerChecks (_ : Unit) : List Check :=
  [{  name :=
        "requirePackage adds the agents and language-session packages to a lakefile holding a package that requires agents-api after that package, each ahead of the API it requires, the core last; run again, it says each is already required and changes nothing"
      run :=
        IO.FS.withTempDir fun tmp => do
          let config := tmp / "config"
          let core := tmp / "lean"
          IO.FS.createDirAll config
          IO.FS.createDirAll core
          package (tmp / "dispatcher") ["agents-api"]
          package (tmp / "agents-api") []
          package (tmp / "acp") ["agents-api"]
          package (tmp / "lsp-api") []
          package (tmp / "lsp") ["lsp-api"]
          IO.FS.writeFile (config / "lakefile.toml")
              s!"name = \"config\"\n\n[[require]]\nname = \"default-set\"\npath = \"{tmp}/set\"\n\n[[require]]\nname = \"dispatcher\"\npath = \"{tmp}/dispatcher\"\n\n[[require]]\nname = \"editor-core\"\npath = \"{core}\"\n\n[[lean_lib]]\nname = \"Config\"\nglobs = [\"Config.+\"]\n"
          let names := ["agents-api", "acp", "lsp-api", "lsp"]
          let mut said := #[]
          for name in names do
            said :=
              said.push (← requirePackage config.toString core.toString name (tmp / name).toString)
          let placed ← requiredNames config
          let text ← IO.FS.readFile (config / "lakefile.toml")
          let mut again := #[]
          for name in names do
            again :=
              again.push (← requirePackage config.toString core.toString name (tmp / name).toString)
          let lakefile := (config / "lakefile.toml").toString
          let after ← IO.FS.readFile (config / "lakefile.toml")
          return placed ==
                some
                  ["default-set", "dispatcher", "acp", "agents-api", "lsp", "lsp-api",
                    "editor-core"] &&
              said.toList.map said? ==
                names.map
                  (fun (name : String) =>
                    some s!"{lakefile} now requires {name} from {tmp / name}") &&
              again.toList.map said? ==
                names.map (fun name => some s!"{lakefile} already requires {name}") &&
              after == text },
    { name :=
        "requirePackage reads a package given by a relative directory's own manifest against the config directory, as Lake resolves the path it writes, not against the working directory"
      run :=
        IO.FS.withTempDir fun tmp => do
          let config := tmp / "config"
          let core := tmp / "lean"
          IO.FS.createDirAll config
          IO.FS.createDirAll core
          package (tmp / "agents-api") []
          package (tmp / "acp") ["agents-api"]
          IO.FS.writeFile (config / "lakefile.toml")
              s!"name = \"config\"\n\n[[require]]\nname = \"agents-api\"\npath = \"{tmp}/agents-api\"\n\n[[require]]\nname = \"editor-core\"\npath = \"{core}\"\n"
          let answer ← requirePackage config.toString core.toString "acp" "../acp"
          return said? answer == some s!"{config / "lakefile.toml"} now requires acp from ../acp" &&
              (← requiredNames config) == some ["acp", "agents-api", "editor-core"] },
    { name :=
        "requirePackage refuses a lakefile that is not TOML, in one line, and leaves it as it is"
      run :=
        IO.FS.withTempDir fun tmp => do
          IO.FS.writeFile (tmp / "lakefile.toml") "name = \"config\n[[require\n"
          let answer ← requirePackage tmp.toString "/w/lean" "acp" "/r/acp"
          let after ← IO.FS.readFile (tmp / "lakefile.toml")
          return (match answer with
              | .error why => !why.contains '\n'
              | .ok _ => false) &&
              after == "name = \"config\n[[require\n" }]

end ConfigTest
