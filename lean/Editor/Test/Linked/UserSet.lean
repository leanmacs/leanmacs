import Editor.Config.LakePackage
import Editor.Config.Lakefile.Toml
import Editor.PackageSet.Build
import Editor.PackageSet.Edit
import Editor.PackageSet.Running
import Editor.Process
import Editor.Test.Linked.Services

/-!
# The linked test kit: UserSet

What a package's linked check needs to build a user's set, a set outside
the repository, with the toolchain's `lake` through the real process
port, in a temporary directory of its own, with no `cargo` on the child's
`PATH` (docs/design/packages.md, "A package's library, staged and loaded,
as built"): the `PATH` it builds with (`userSetPath`) and the check that
no `cargo` is on it (`cargoOnUserPath?`); a copy of a package's source
(`copyPackage`), its requires pointed at absolute directories
(`repointRequires`); a set's `lakefile.toml` (`userSetLakefile`); the
build job's environment over the fixture set's build record
(`userSetEnvironment`); and a run to its end on the real process port,
waited for on its completion under a hang guard (`runToEnd`,
`lakeSucceeds`), with the lines it wrote (`ranLines`, `ranTail`); and a
set's verbose build held to registering each job once and printing no wait
from a sync task (`lakeBuildsOnce`, over `registeredTwice` and
`syncTaskWaits`). A run
whose output is past its limit, refused, or not done within its guard
fails naming its command; past the limit with how it ended and the first
and last bytes of each stream (`saidKept`, `saidBytes`), and past the
guard once it is cancelled. And a
config's lakefile as `install` leaves one that had none
(`installedConfigLakefile`), made by the editor's own generator and
`:package-install`'s edit, which places a package ahead of the requires it
shares and the core last, or, hand-ordered, each package after the last, with the names of its requires
(`requireNames`, `lastRequireName?`), so no package module imports the
config session. And a repository standing for this one, published at a
nightly's tag (`publishRepository`, at `publishedTag`), for a set whose
package requires a package of this repository by git, through git runs
with no system or global config (`gitEnvironment`, `gitSucceeds`). And
the build's require check run on a real set's files (`requireRefusalOf`),
its lakefile read with the editor's own TOML adapter, so no package module
imports the config session for it either.

Moved from echo's user-set check (`EchoTest/Linked/Echo/Real/UserSet.lean`)
in phase 5 of `package-native-libraries`, so acp's installed-set check is
written on the same helpers and no package's test imports another
package's.

Published for a package's linked test: it is a module of the core's linked
test kit, in the namespace `Editor.Test.Linked`, which the root of a
package's linked test and the modules under it may import, and no other
module of a package may (`docs/design/packages.md`, "What a package may
import"). It holds no checks of its own, and starts no service: each
helper that runs a process is handed the services a wiring module's check
started. Its helpers are pinned over the process service's fake by
`ContractTest/Editor/Test/Linked/UserSet.lean` (`userSetChecks`), and their
real runs by the wiring checks that use them.
-/

namespace Editor.Test.Linked

open Editor

/-- The `PATH` the builds run with: the system's directories alone, which
hold no `cargo` on a developer's Mac or on the CI runner. -/
def userSetPath : String :=
  "/usr/bin:/bin"

/-- The directories a `PATH` names, in order. -/
def pathEntries (path : String) : List String :=
  (path.splitOn ":").filter (!·.isEmpty)

/-- How long a build of a user's set may take before the check fails as a
hang, never a result: the set's root and the copy of echo are compiled and
the editor linked, about 8 s on a developer's Mac (2026-11-27, Apple M5
Max) with the default set and the core built, and a cold build of the copy
under the stress loop's load several times that; ten minutes. -/
def userSetBuildGuard : HangGuard :=
  .on "lake's build of a user's set" 600000

/-- The most bytes of a stream of a run's output kept whole. -/
def userSetOutputLimit : Nat :=
  16777216

/-- How many bytes of each end of a stream past `userSetOutputLimit` a run
keeps for its failure's message (`runToEnd`): enough of lake's first and
last lines to say which step it was in and how it failed, 4 KiB. -/
def userSetOutputEnds : Nat :=
  4096

/-- A command as a failure's message names it: its program and arguments,
and its directory. -/
def saidCommand (command : Process.Command) : String :=
  s!"`{" ".intercalate (command.program :: command.arguments.toList)}` in {command.directory}"

/-- Where a stream's kept bytes were cut, which decides where a character
may have been cut in two. -/
inductive Cut where
  /-- Not cut: a whole stream. -/
  | whole
  /-- A head: cut at its end. -/
  | head
  /-- A tail: cut at its start. -/
  | tail

/-- `bytes` as text for a failure's message, never a panic: as UTF-8 with
up to three bytes of a character cut in two dropped where `cut` says it was
cut, the head's end or the tail's start; bytes that still are not UTF-8 are
said by their count. -/
def saidBytes (bytes : ByteArray) (cut : Cut := .whole) : String :=
  let tries : List ByteArray :=
    match cut with
    | .whole => [bytes]
    | .head => (List.range 4).map fun drop => bytes.extract 0 (bytes.size - drop)
    | .tail => (List.range 4).map fun drop => bytes.extract drop bytes.size
  match tries.findSome? String.fromUTF8? with
  | some text => text
  | none => s!"({bytes.size} bytes that are not UTF-8)"

/-- How a child ended, as a failure's message says it. -/
def saidExit : Process.Exit → String
  | .code n => s!"exited with the status {n}"
  | .signal n => s!"was ended by the signal {n}"

/-- What a run that keeps its ends kept of the stream `name`, as a failure's
message says it: all of it, or how many bytes it wrote and its first and
last bytes. -/
def saidKept (name : String) : Process.Kept → String
  | .whole bytes => s!"{name}, whole:\n{saidBytes bytes}"
  | .ends head tail written =>
    s!"{name}, {written} bytes; its first {head.size}:\n{saidBytes head .head}\n… its last {tail.size}:\n{saidBytes tail .tail}"

/-- Copies the directory `source` into `copy`, each file's bytes, links
followed, leaving out Lake's and the formatter's own directories. -/
partial def copyPackage (source copy : System.FilePath) : IO Unit := do
  IO.FS.createDirAll copy
  for entry in ← source.readDir do
    if entry.fileName == ".lake" || entry.fileName == ".lean-fmt-cache" then
      continue
    if ← entry.path.isDir then
      copyPackage entry.path (copy / entry.fileName)
    else
      IO.FS.writeBinFile (copy / entry.fileName) (← IO.FS.readBinFile entry.path)

/-- A require of a copied package, pointed elsewhere (`repointRequires`):
its line in the copy's `lakefile.lean`, the directory its path entry names
in the copy's `lake-manifest.json`, as written there, and the absolute
directory it is to name instead. -/
structure Repoint where
  /-- The require's line in the lakefile, whole, as
  `require «editor-core» from ".." / ".." / "lean"`. -/
  line : String
  /-- The directory its manifest entry names, as `../../lean`. -/
  relative : String
  /-- The directory it is to name. -/
  directory : System.FilePath

/-- `text` with `part` replaced by `replacement`, when `part` occurs in it
exactly once; none otherwise. -/
def replaceOnce? (text part replacement : String) : Option String :=
  if (text.splitOn part).length == 2 then some (text.replace part replacement) else none

/-- Points each require of `repoints` of the copied package at `copy` at
its absolute directory: its line in `lakefile.lean` becomes
`<line up to " from "> from "<directory>"`, and its entry's directory in
`lake-manifest.json` the same directory. Each line and each entry must
occur exactly once, or it throws, naming it, so a copy whose lakefile
changed fails its check rather than build against the repository's
relative paths. -/
def repointRequires (copy : System.FilePath) (repoints : List Repoint) : IO Unit := do
  let mut lakefile ← IO.FS.readFile (copy / "lakefile.lean")
  let mut manifest ← IO.FS.readFile (copy / "lake-manifest.json")
  for repoint in repoints do
    let head := (repoint.line.splitOn " from ").headD repoint.line
    let some edited := replaceOnce? lakefile repoint.line s!"{head} from \"{repoint.directory}\""
      |
      throw
          (IO.userError
            s!"{copy}/lakefile.lean holds the line {repoint.line} not exactly once, to point at {repoint.directory}")
    lakefile := edited
    let some entry := replaceOnce? manifest s!"\"{repoint.relative}\"" s!"\"{repoint.directory}\""
      |
      throw
          (IO.userError
            s!"{copy}/lake-manifest.json names the directory {repoint.relative} not exactly once, to point at {repoint.directory}")
    manifest := entry
  IO.FS.writeFile (copy / "lakefile.lean") lakefile
  IO.FS.writeFile (copy / "lake-manifest.json") manifest

/-- The `lakefile.toml` of a user's set named `name` requiring `required`,
each a name and a directory, in order. -/
def userSetLakefile (name : String) (required : List (String × System.FilePath)) : String :=
  required.foldl
    (fun text (package, directory) =>
      text ++ s!"\n[[require]]\nname = \"{package}\"\npath = \"{directory}\"\n")
    s!"name = \"{name}\"\n"

/-- The variables `userSetEnvironment` and `gitEnvironment` remove so that a
git run, the kit's own or the one lake makes to clone a require, works on
the repository its directory names and no other: a hook's exported
`GIT_DIR`, `GIT_WORK_TREE` or `GIT_INDEX_FILE` would point it at the
project's own repository. -/
def gitLocationVariables : Array String :=
  #["GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE"]

/-- The environment the builds run with, over the test's own: the build
job's shape (`PackageSet.Order.environmentOf`), with the fixture set's
build record `record`, the system's `PATH` and the home `home`, and
`gitLocationVariables` removed too, since lake runs `git` to clone a
set's git require. -/
def userSetEnvironment (record : String) (home : System.FilePath) : Process.Environment :=
  { unset := PackageSet.clearedVariables ++ gitLocationVariables
    set := PackageSet.buildIn record ++ #[("PATH", userSetPath), ("HOME", home.toString)] }

/-- Runs `command` through `services`' process port to its end, waited for
on its completion within `guard`, a hang guard: what it wrote and how it
ended, or a failure that names the command and says what it saw.

It asks for a run that keeps its ends (`ProcessRequest.runEnds`), so a
stream past `limit` bytes does not throw its output away: the child runs to
its end, and the failure says how it ended, the limit, and each stream
whole or by its count and its first and last `ends` bytes (`saidKept`). A
refusal is named with the command. Such a run is not ended by its limit, so
past the guard the run is cancelled, which kills its group, and its wait
withdrawn, before the hang is said: no child of it outlives the check or
holds the flush its directory waits on (`withFlushedBase`). -/
def runToEnd (services : Services) (command : Process.Command) (limit : Nat := userSetOutputLimit)
    (ends : Nat := userSetOutputEnds) (guard : HangGuard := userSetBuildGuard) :
    IO (Except String Process.Ran) := do
  let request := ProcessRequest.runEnds command limit ends
  let (id, wait) ← services.completions.register
  services.jobs.processes.start id request
  -- Waited for on the run's own completion; the bound is a hang guard.
  let ended ← Job.awaitWithin guard wait.result?
  unless ended == some (some .completed) do
    services.jobs.processes.cancel id
    services.completions.finish id .cancelled
    return .error
        s!"the run of {saidCommand command} did not complete ({repr ended}), so it was cancelled: {guard.hang}"
  match ← services.jobs.processes.take id request with
  | .ok (.whole ran) =>
    return .ok ran
  | .ok (.over exit stdout stderr) =>
    return .error
        s!"the run of {saidCommand command} wrote past its limit of {limit} bytes and {saidExit exit}\n{saidKept "its standard output" stdout}\n{saidKept "its standard error" stderr}"
  | .error error =>
    return .error s!"the run of {saidCommand command} was refused: {error.describe}"

/-- The lines a run wrote, standard output's then standard error's. -/
def ranLines (ran : Process.Ran) : List String :=
  ((String.fromUTF8! ran.stdout).splitOn "\n") ++ (String.fromUTF8! ran.stderr).splitOn "\n"

/-- The last `count` lines a run wrote, for a failure's message. -/
def ranTail (ran : Process.Ran) (count : Nat := 30) : String :=
  let lines := (ranLines ran).filter (!·.isEmpty)
  "\n".intercalate (lines.drop (lines.length - count))

/-- The verbs Lake's progress lines name a job's action with
(`Lake.JobAction.verb`, done or failed, and `Canceled`). -/
def lakeVerbs : List String :=
  ["Ran", "Reused", "Replayed", "Unpacked", "Fetched", "Built", "Running", "Reusing", "Replaying",
    "Unpacking", "Fetching", "Building", "Canceled"]

/-- Whether `word` is a job's build time as a progress line ends with it:
`(90ms)`, `(1.2s)` or `(12s)`. -/
def isBuildTime (word : String) : Bool :=
  match word.toList with
  | '(' :: rest =>
    match rest.reverse with
    | ')' :: 's' :: 'm' :: number => isNumber number
    | ')' :: 's' :: number => isNumber number
    | _ => false
  | _ => false
where isNumber (chars : List Char) : Bool :=
    !chars.isEmpty && chars.all fun c => c.isDigit || c == '.'

/-- Whether `word` is a progress line's counter, `[<i>/<n>]`. -/
def isJobCounter (word : String) : Bool :=
  match word.toList with
  | '[' :: rest =>
    match rest.reverse with
    | ']' :: inner =>
      match (String.ofList inner.reverse).splitOn "/" with
      | [index, total] => index.isNat && total.isNat
      | _ => false
    | _ => false
  | _ => false

/-- The job's caption a line of Lake's progress says, as `lake build -v`
prints one for each job it registered: `<mark> [<i>/<n>] <verb> <caption>`,
with `(Optional)` before the verb for an optional job and ` (<time>)` after
the caption for one that took time. None for any other line. -/
def progressCaption? (line : String) : Option String :=
  match line.splitOn " " with
  | mark :: counter :: rest =>
    if mark.length != 1 || !isJobCounter counter then none
    else
      let rest := if rest.head? == some "(Optional)" then rest.drop 1 else rest
      match rest with
      | verb :: caption@(_ :: _) =>
        if !lakeVerbs.contains verb then none
        else
          let caption :=
            if caption.length > 1 && caption.getLast?.any isBuildTime then caption.dropLast
            else caption
          some (" ".intercalate caption)
      | _ => none
  | _ => none

/-- The captions of the jobs a run of `lake build -v` said more than once,
each once, in the order each is first said again. Lake registers a build key's job
once when the key is fetched once, so a caption said twice is a key fetched
twice at once, and two jobs for it (`docs/design/packages.md`, "The build,
as a job"). -/
def registeredTwice (ran : Process.Ran) : List String :=
  let captions := (ranLines ran).filterMap progressCaption?
  let (_, repeated) :=
    captions.foldl
      (fun (seen, repeated) caption =>
        if seen.contains caption then
          (seen, if repeated.contains caption then repeated else repeated.push caption)
        else (seen.insert caption, repeated))
      ((∅ : Std.HashSet String), (#[] : Array String))
  repeated.toList

/-- How many times a run said Lean's panic at a wait inside a
`(sync := true)` task, "`Task.get` called from a `(sync := true)` task",
which Lake 4.35.0's `Module.computeExportInfo` raises when the job it
awaits is not yet done, and which Lake's logs copy into every module that
imports that one. -/
def syncTaskWaits (ran : Process.Ran) : Nat :=
  ((ranLines ran).filter fun line =>
      (line.splitOn "called from a `(sync := true)` task").length > 1).length

/-- Runs `lake` at `lake` with `arguments` in `directory`, with
`environment`, a build with `-v` among its arguments, and passes when it
exits 0 having registered each job once (`registeredTwice`) and said no wait
from a sync task (`syncTaskWaits`). A job registered twice is a build key
fetched inside a job's continuation, at once with Lake's own fetch of it,
which is what lets `computeExportInfo` await a job not yet done and print
its panic, once per module that imports it; the failure names the first 20
captions. -/
def lakeBuildsOnce (services : Services) (lake : String) (environment : Process.Environment)
    (directory : System.FilePath) (arguments : Array String) : IO (Except String Unit) := do
  let said := s!"lake {" ".intercalate arguments.toList} in {directory}"
  match ← runToEnd services { program := lake, arguments, environment, directory } with
  | .error how =>
    return .error how
  | .ok ran =>
    unless ran.exit == .code 0 do
      return .error s!"{said} ended {repr ran.exit}:\n{ranTail ran}"
    let repeated := registeredTwice ran
    unless repeated.isEmpty do
      return .error
          s!"{said} registered jobs more than once ({repeated.length} captions; the first 20: {", ".intercalate (repeated.take 20)}): a module's jobs were fetched twice, so a lakefile facet fetches a build key inside a job's continuation"
    let waits := syncTaskWaits ran
    unless waits == 0 do
      return .error
          s!"{said} printed Lean's panic at a wait from a `(sync := true)` task ({waits} lines; Lake's `computeExportInfo` awaited a job not yet done):\n{ranTail ran}"
    return .ok ()

/-- Runs `lake` at `lake` with `arguments` in `directory`, with
`environment`, and passes when it exits 0. -/
def lakeSucceeds (services : Services) (lake : String) (environment : Process.Environment)
    (directory : System.FilePath) (arguments : Array String) : IO (Except String Unit) := do
  match ← runToEnd services { program := lake, arguments, environment, directory } with
  | .error how =>
    return .error how
  | .ok { exit := .code 0, .. } =>
    return .ok ()
  | .ok ran =>
    return .error
        s!"lake {" ".intercalate arguments.toList} in {directory} ended {repr ran.exit}:\n{ranTail ran}"

/-- The tag a repository standing for this one is published at
(`publishRepository`): a fixed stand-in for a nightly's own,
`nightly-<build id>` (docs/packages/writing-a-package.md, "Publishing"). -/
def publishedTag : String :=
  "nightly-20000101000000"

/-- The environment of the kit's git runs (`gitSucceeds`), over the test's
own: `gitLocationVariables` removed; no system config, `/dev/null` as the
global one and `home` as its home, so neither the developer's config nor
the system's is read; `GIT_EDITOR=false`; a fixed author and committer and
their dates; and the system's `PATH` (`userSetPath`). -/
def gitEnvironment (home : System.FilePath) : Process.Environment :=
  { unset := gitLocationVariables
    set :=
      #[("PATH", userSetPath), ("HOME", home.toString), ("XDG_CONFIG_HOME", home.toString),
        ("GIT_CONFIG_NOSYSTEM", "1"), ("GIT_CONFIG_GLOBAL", "/dev/null"), ("GIT_EDITOR", "false"),
        ("GIT_AUTHOR_NAME", "a"), ("GIT_AUTHOR_EMAIL", "a@example.com"),
        ("GIT_COMMITTER_NAME", "a"), ("GIT_COMMITTER_EMAIL", "a@example.com"),
        ("GIT_AUTHOR_DATE", "2000-01-01T00:00:00Z"),
        ("GIT_COMMITTER_DATE", "2000-01-01T00:00:00Z")] }

/-- `git <arguments>` in `directory`, with `gitEnvironment home`. -/
def gitCommand (home directory : System.FilePath) (arguments : Array String) : Process.Command :=
  { program := "git", arguments, environment := gitEnvironment home, directory }

/-- Runs `gitCommand home directory arguments` through `services` to its
end (`runToEnd`): what it wrote on standard output, trimmed, when it exits
0; otherwise a failure naming the command, how it ended and what it wrote
on both streams. -/
def gitSucceeds (services : Services) (home directory : System.FilePath)
    (arguments : Array String) : IO (Except String String) := do
  let command := gitCommand home directory arguments
  match ← runToEnd services command with
  | .error how =>
    return .error how
  | .ok ran =>
    if ran.exit == .code 0 then
      return .ok (saidBytes ran.stdout).trimAscii.toString
    else
      return .error
          s!"{saidCommand command} {saidExit ran.exit}:\n{saidBytes ran.stdout}\n{saidBytes ran.stderr}"

/-- Publishes a repository standing for this one at `repository`, as the
release does at a nightly's commit: `git init`, each package of `packages`,
a directory under the repository (`subDir`) and its source, copied there
(`copyPackage`), all of it committed and tagged `publishedTag`. Answers the
tag's commit, or the first git run's failure (`gitSucceeds`); a run after a
failed one is not started. Its URL, as a require names it, is
`file://<repository>`. -/
def publishRepository (services : Services) (home repository : System.FilePath)
    (packages : List (String × System.FilePath)) : IO (Except String String) := do
  let parent := repository.parent.getD "/"
  if let .error how← gitSucceeds services home parent #["init", "-q", repository.toString] then
    return .error how
  for (subDir, source) in packages do
    copyPackage source (repository / subDir)
  let steps : List (Array String) :=
    [#["add", "-A"], #["commit", "-q", "-m", "published"], #["tag", publishedTag]]
  for arguments in steps do
    if let .error how← gitSucceeds services home repository arguments then
      return .error how
  gitSucceeds services home repository #["rev-parse", publishedTag ++ "^{commit}"]

/-- Why this machine cannot show the property: a `cargo` in a directory of
`userSetPath`; none when there is none. -/
def cargoOnUserPath? : IO (Option String) := do
  for directory in pathEntries userSetPath do
    let cargo : System.FilePath := directory / "cargo"
    if ← cargo.pathExists then
      return some
          s!"{cargo} is on the PATH the check builds with ({userSetPath}), so this machine cannot show a build with no Cargo"
  return none

/-- The text of the file at `path`, or none when there is none. -/
def textIfAny (path : System.FilePath) : IO (Option String) := do
  if ← path.pathExists then
    return some (← IO.FS.readFile path)
  return none

/-- The lakefile of the config directory `config` as `install`
leaves one that had none: the editor's generated lakefile for the set at
`set` and the core at `core` (`Config.LakePackage.lakefile`), then each
package of `added`, a name and a directory, required by path through the
edit `:package-install` makes and the install script's `require-package`
mode makes (`PackageSet.installEdit`), each package's own
`<directory>/lake-manifest.json` read if it has one: it is placed just
ahead of the first require whose name it itself requires, else after the
last, and the core's table is put back last. With `placed` false, each is
added after the last require whatever it requires (`PackageSet.install`
through `PackageSet.withCoreEdit`, with no manifest), as a lakefile edited
by hand or written by an older editor has them. The requires handed to
each edit are the lakefile's, in its order, as Lake's loader reads them
(`Config.Lakefile.Toml.requireEntries`). The edit's refusal, if any, in its
words. -/
def installedConfigLakefile (config set core : System.FilePath)
    (added : List (String × System.FilePath)) (placed : Bool := true) : IO (Except String String) :=
  do
  let mut text :=
    Config.LakePackage.lakefile
      { name := "default-set", directory := set.toString, core := core.toString }
  let mut required : Array PackageSet.Require :=
    #[{ name := "default-set", source := .path set.toString },
      { name := "editor-core", source := .path core.toString }]
  for (name, directory) in added do
    let require : PackageSet.Require := { name, source := .path directory.toString }
    -- Read where `:package-install` reads it (`Require.ownManifestPath?`).
    let manifest ←
      match placed, require.ownManifestPath? config.toString with
      | true, some path =>
        textIfAny path
      | _, _ =>
        pure none
    match
      PackageSet.installEdit config.toString (some core.toString) text required require
        manifest with
    | .error how =>
      return .error how
    | .ok edited =>
      text := edited
      match ← Config.Lakefile.Toml.requireEntries edited with
      | .ok read =>
        required := read
      | .error how =>
        return .error s!"the edited lakefile cannot be read: {how}"
  return .ok text

/-- The `name` of each `[[require]]` table of a lakefile's text, in order:
the first `name = "<n>"` line after each `[[require]]` line. -/
def requireNames (text : String) : List String :=
  let step (state : Bool × Array String) (line : String) : Bool × Array String :=
    let (inTable, names) := state
    let trimmed := line.trimAscii.toString
    if trimmed == "[[require]]" then (true, names)
    else
      if trimmed.startsWith "[" then (false, names)
      else
        if inTable && trimmed.startsWith "name" then
          match trimmed.splitOn "\"" with
          | _ :: name :: _ => (false, names.push name)
          | _ => (inTable, names)
        else (inTable, names)
  ((text.splitOn "\n").foldl step (false, #[])).2.toList

/-- The `name` of the last `[[require]]` table of a lakefile's text. -/
def lastRequireName? (text : String) : Option String :=
  (requireNames text).getLast?

/-- What the package-set build says of the set in the config directory
`config` for the running core at `core`, once a resolve has written its
manifest: the build's own step 2b (`PackageSet.readRequireRefusal`) over the
require lines the build's order carries (`PackageSet.Fingerprint.ofFacts`
of its `lakefile.toml`, read with the editor's TOML adapter,
`Config.Lakefile.Toml.requireEntries`), its `lake-manifest.json`, and the
real filesystem for the root requires' own manifests. Throws when the
lakefile cannot be read. -/
def requireRefusalOf (config core : System.FilePath) : IO (Option String) := do
  let directory := config.toString
  let text ← IO.FS.readFile (config / "lakefile.toml")
  let required ←
    match ← Config.Lakefile.Toml.requireEntries text with
    | .ok required =>
      pure required
    | .error how =>
      throw (IO.userError s!"{config / "lakefile.toml"} could not be read: {how}")
  let some fingerprint :=
    PackageSet.Fingerprint.ofFacts directory { lakefile := .toml text required } none
      (some core.toString)
    | throw (IO.userError s!"{config / "lakefile.toml"} gave no fingerprint")
  PackageSet.readRequireRefusal directory core.toString fingerprint.required
      (← textIfAny (config / "lake-manifest.json")) fun path => textIfAny path

end Editor.Test.Linked
