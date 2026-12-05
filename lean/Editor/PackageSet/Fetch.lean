import Editor.PackageSet.Build
import Editor.PackageSet.Edit

/-!
# A package's own manifest, read before it is installed

`:package-install` places a new package just ahead of the first root
require whose name the package itself requires (`installEdit`,
`Editor/PackageSet/Edit.lean`, "The edits"), which it reads from the
package's own `lake-manifest.json`. This is the job step that reads it
(`installedManifest`), run by the job `package-install` of the package
`package-set` (`packages/package-set/`) before the edit is made. It runs
over the job port's process requests alone, so it is pinned on the job and
process models (`ModelTest.packageSetFetchChecks`), its exact commands
among them.

- **A path package**: its manifest is read in its directory
  (`Require.ownManifestPath?`) with `cat` (`readText`); none when it has
  none.
- **A git package**: `git --version` first, refused as the build refuses
  it (`gitRequired`). Then one revision of the repository is fetched into
  a scratch directory of its own, `<config>/.lake/package-install/<name>`
  (`scratchDirectory`), and the manifest read from it at the require's
  `subDir` (`gitManifestCommands`): `git init -q <scratch>`, `git -C
  <scratch> fetch -q --depth 1 <url> <rev, or HEAD>`, `git -C <scratch>
  show FETCH_HEAD:<subDir/>lake-manifest.json`. The scratch directory is
  removed with `/bin/rm -rf` before the init and after the read, failure
  included; a job cancelled while it fetches (a second install of the same
  name replaces it) leaves it, and the next install of that name removes
  it before its init. A failed init or
  fetch says `<name> could not be fetched to read its requires: git
  <step> <how it ended>[: <git's first line>]`; a revision with no
  manifest is none. Each git run is in the config directory with the
  editor's own environment, less the variables that would choose another
  toolchain (`clearedVariables`), as the build's git step is.
- **A Reservoir package**: none, with no run. Its URL is Reservoir's to
  choose and only Lake resolves it.
-/

namespace Editor.PackageSet

/-- The directory the git package `name`'s repository is fetched into to
read its manifest, under the config directory `config`'s `.lake`, which
Lake already keeps out of the user's sight: one for each package, so two
installs that fetch at once never share one. -/
def scratchDirectory (config name : String) : String :=
  s!"{config}/.lake/package-install/{name}"

/-- How long a fetch of one revision may take. -/
def fetchPatience : Nat :=
  300000

/-- `git <arguments>` in the config directory `config`, with the editor's
own environment less `clearedVariables`. -/
def gitCommand (config : String) (arguments : Array String) : Process.Command :=
  { program := "git", arguments, environment := { unset := clearedVariables }
    directory := config }

/-- The commands that read the git package `require`'s own manifest for the
config directory `config` (the module docs): the init of the scratch
directory, the fetch of the one revision, and the show of the manifest at
its `subDir`. None for a package that is not a git one. -/
def gitManifestCommands (config : String) (require : Require) : Option (Array Process.Command) :=
  match require.source with
  | .git url rev subDir =>
    let scratch := scratchDirectory config require.name
    let path := ((subDir.map (· ++ "/")).getD "") ++ "lake-manifest.json"
    some
      #[gitCommand config #["init", "-q", scratch],
        gitCommand config #["-C", scratch, "fetch", "-q", "--depth", "1", url, rev.getD "HEAD"],
        gitCommand config #["-C", scratch, "show", s!"FETCH_HEAD:{path}"]]
  | _ => none

/-- How a run that did not exit 0 ended, with the first line it wrote to
standard error, if any. -/
def ranFailure (ran : Process.Ran) : String :=
  let first :=
    ((String.fromUTF8? ran.stderr).getD "").splitOn "\n" |>.map (·.trimAscii.toString) |>.find?
      (!·.isEmpty)
  Ended.describe ran.exit ++ ((first.map (": " ++ ·)).getD "")

/-- The text of the own `lake-manifest.json` of the package to install,
`require`, for the config directory `config` (the module docs): none when
it has none, or for a Reservoir package; or why it could not be read. -/
def installedManifest (config : String) (require : Require) :
    JobM (Except String (Option String)) := do
  if let some path := require.ownManifestPath? config then
    return .ok (← readText path)
  let some #[init, fetch, reading] := gitManifestCommands config require | return .ok none
  let name := require.name
  match ← runOf (gitCommand config #["--version"]) checkPatience with
  | .ok { exit := .code 0, .. } =>
    pure ()
  | .ok ran =>
    return .error (gitRequired #[name] (Ended.describe ran.exit))
  | .error how =>
    return .error (gitRequired #[name] how)
  let removeScratch : JobM Unit :=
    discard <|
      runOf (rootCommand "/bin/rm" #["-rf", scratchDirectory config require.name]) checkPatience
  -- A cancelled install's scratch directory is taken away here.
  removeScratch
  for (step, verb) in #[(init, "init"), (fetch, "fetch")] do
    let failed (how : String) : JobM (Except String (Option String)) := do
      removeScratch
      return .error s!"{name} could not be fetched to read its requires: git {verb} {how}"
    match ← runOf step fetchPatience with
    | .ok { exit := .code 0, .. } =>
      pure ()
    | .ok ran =>
      return ← failed (ranFailure ran)
    | .error how =>
      return ← failed how
  let shown ← runOf reading checkPatience
  removeScratch
  match shown with
  | .ok { exit := .code 0, stdout, .. } =>
    return .ok (String.fromUTF8? stdout)
  | _ =>
    return .ok none

end Editor.PackageSet
