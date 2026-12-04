import ContractTest.Check
import Editor.Job.Fake
import Editor.Job.Real
import Editor.Job.Runner
import Editor.PackageSet.Build
import Editor.Process
import Editor.Process.Model
import Editor.Test.Linked.Services
import Editor.Test.Linked.UserSet

/-!
# Contract tests: `Editor/Test/Linked/UserSet.lean`

What a run of `Linked.runToEnd` fails with, over the process service's fake
(`Job.FakeProcesses`), which answers from the process model at once, in a
`Linked.Services` of a fresh table of waits, and how its message says a
stream's kept bytes (`Linked.saidBytes`), which is pure, and the kit's git
runs (`Linked.gitEnvironment`, `Linked.gitSucceeds`), the repository it
publishes (`Linked.publishRepository`, its git runs over the fake, with no
package, so no file is copied) and the variables a user's set's build has
removed (`Linked.userSetEnvironment`): `userSetChecks`. No
real service runs, and no process is started: the real request beneath it is
pinned by `JobContract.processProperties`, on the model and on the real
service, and by the library's `RUN_ENDS`. The root module `ContractTest`
runs them, beside the bracket's checks (`linkedServicesChecks`), since
`runToEnd` is of the linked test kit.
-/

namespace ContractTest

open Editor

/-- The command the checks run: lake's build of the editor, as acp's
installed set runs it. -/
def userSetCommand : Process.Command :=
  { program := "/usr/bin/lake", arguments := #["build", ":editor"], directory := "/set" }

/-- What the command is scripted to answer: the status 1, ten bytes on
standard output and one on standard error. -/
def userSetRan : Process.Ran :=
  { exit := .code 1, stdout := "0123456789".toUTF8, stderr := "e".toUTF8 }

/-- `Linked.Services` over a fresh table of waits whose process service is
the fake over `model`, and the fake: no other service is asked for. -/
def userSetServices (model : ProcessModel) : IO (Test.Linked.Services × Job.FakeProcesses) := do
  let completions ← Job.Completions.new
  let fake ← Job.FakeProcesses.new completions model
  let clock ← Job.FakeClock.new completions
  let services : Test.Linked.Services :=
    { completions, published := ← Snapshots.new, held := ← Job.HeldSnapshots.new
      jobs := { completions, timers := clock.timers, processes := fake.processes }, pump := none }
  return (services, fake)

/-- Whether `part` occurs in `text`. -/
def says (text part : String) : Bool :=
  (text.splitOn part).length > 1

/-- `"a𝄞b"`'s bytes: its second character is four bytes long (`F0 9D 84 9E`),
so a head or a tail of them can cut it in two after any of its first three
bytes. -/
def userSetFourByte : ByteArray :=
  "a𝄞b".toUTF8

/-- `count` bytes, as a check's name says it. -/
def userSetBytes (count : Nat) : String :=
  if count == 1 then "1 byte" else s!"{count} bytes"

/-- Each place a stream's kept bytes may be cut, with how a check's name
says it. -/
def userSetCuts : List (Test.Linked.Cut × String) :=
  [(.whole, "as a whole stream"), (.head, "as a head"), (.tail, "as a tail")]

/-- A check that `Linked.saidBytes` says `bytes` cut at `cut` as `expected`,
named `name`. -/
def saidBytesCheck (name : String) (bytes : ByteArray) (cut : Test.Linked.Cut) (expected : String) :
    Check :=
  { name
    run := do
      let said := Test.Linked.saidBytes bytes cut
      unless said == expected do
        throw (IO.userError s!"saw {repr said}")
      return true }

/-- The checks of `Linked.saidBytes`, which is pure: a head or a tail that
cuts a character in two is said without the character's bytes it kept, and
no more; whole text is said whole at any cut; and bytes that are not UTF-8,
or a character cut in two where nothing was cut, are said by their count. -/
def saidBytesChecks : List Check :=
  (List.range 3).map
      (fun kept =>
        saidBytesCheck
          s!"a head that keeps {userSetBytes (kept + 1)} of a four-byte character is said without them"
          (userSetFourByte.extract 0 (2 + kept)) .head "a") ++
    (List.range 3).map
      (fun kept =>
        saidBytesCheck
          s!"a tail that keeps {userSetBytes (kept + 1)} of a four-byte character is said without them"
          (userSetFourByte.extract (4 - kept) userSetFourByte.size) .tail "b") ++
    [saidBytesCheck "a head whose last character is whole is said whole" "ab€".toUTF8 .head "ab€",
      saidBytesCheck "a tail whose first character is whole is said whole" "€ab".toUTF8 .tail
        "€ab"] ++
    userSetCuts.map
      (fun (cut, place) =>
        saidBytesCheck s!"whole ASCII {place} is said whole" "0123456789".toUTF8 cut
          "0123456789") ++
    userSetCuts.map
      (fun (cut, place) =>
        saidBytesCheck s!"bytes that are not UTF-8 {place} are said by their count"
          (ByteArray.mk #[0x61, 0xFF, 0xFE, 0xFF, 0x62]) cut "(5 bytes that are not UTF-8)") ++
    [saidBytesCheck "a character cut in two where nothing was cut is said by the count of the bytes"
        (userSetFourByte.extract 0 4) .whole "(4 bytes that are not UTF-8)",
      saidBytesCheck "a head that starts partway through a character is said by its count"
        (userSetFourByte.extract 2 userSetFourByte.size) .head "(4 bytes that are not UTF-8)",
      saidBytesCheck "a tail that ends partway through a character is said by its count"
        (userSetFourByte.extract 0 4) .tail "(4 bytes that are not UTF-8)"]

/-- What the command is scripted to answer with text of two-byte characters
on standard output, eight bytes, so a head or a tail of three cuts one in
two: `αβ` then `γδ`. -/
def userSetGreekRan : Process.Ran :=
  { exit := .code 1, stdout := "αβγδ".toUTF8, stderr := "e".toUTF8 }

/-- The checks of `Linked.runToEnd`. -/
def runToEndChecks : List Check :=
  [{  name :=
        "a run past its output limit fails naming its command, the limit, how it ended and the first and last bytes of each stream"
      run := do
        let (services, _) ←
          userSetServices { scripts := #[{ command := userSetCommand, reply := .ok userSetRan }] }
        match ← Test.Linked.runToEnd services userSetCommand (limit := 4) (ends := 2) with
        | .ok _ =>
          return false
        | .error said =>
          let afterHead := "01".intercalate ((said.splitOn "01").drop 1)
          unless
            says said "`/usr/bin/lake build :editor` in /set" && says said "limit of 4 bytes" &&
              says said "exited with the status 1" &&
              says said "10 bytes" &&
              says afterHead "89" &&
              says said "its standard error, whole:\ne" do
            throw (IO.userError s!"saw {said}")
          return true },
    { name :=
        "a run past its output limit whose ends cut a character in two says each end without the character's kept bytes"
      run := do
        let (services, _) ←
          userSetServices
              { scripts := #[{ command := userSetCommand, reply := .ok userSetGreekRan }] }
        match ← Test.Linked.runToEnd services userSetCommand (limit := 3) (ends := 3) with
        | .ok _ =>
          return false
        | .error said =>
          unless says said "its standard output, 8 bytes; its first 3:\nα\n… its last 3:\nδ\n" do
            throw (IO.userError s!"saw {said}")
          return true },
    { name := "a run past its output limit that a signal ended says the signal"
      run := do
        let (services, _) ←
          userSetServices
              {
                scripts :=
                  #[{ command := userSetCommand,
                      reply := .ok { userSetRan with exit := .signal 9 } }] }
        match ← Test.Linked.runToEnd services userSetCommand (limit := 4) (ends := 2) with
        | .ok _ =>
          return false
        | .error said =>
          unless
            says said "`/usr/bin/lake build :editor` in /set" &&
              says said "limit of 4 bytes and was ended by the signal 9" do
            throw (IO.userError s!"saw {said}")
          return true },
    { name := "a refused run fails naming its command and why it was refused"
      run := do
        let (services, _) ←
          userSetServices
              {
                scripts :=
                  #[{ command := userSetCommand, reply := .error (.denied "Permission denied") }] }
        match ← Test.Linked.runToEnd services userSetCommand with
        | .ok _ =>
          return false
        | .error said =>
          unless
            says said
              "the run of `/usr/bin/lake build :editor` in /set was refused: the system does not allow it: Permission denied" do
            throw (IO.userError s!"saw {said}")
          return true },
    { name := "a run within its limit is its output whole"
      run := do
        let (services, _) ←
          userSetServices { scripts := #[{ command := userSetCommand, reply := .ok userSetRan }] }
        match ← Test.Linked.runToEnd services userSetCommand (limit := 10) (ends := 2) with
        | .ok ran =>
          return ran == userSetRan
        | .error _ =>
          return false },
    { name :=
        "a run whose completion never comes is cancelled at its guard, its wait withdrawn, and named"
      run := do
        let (services, fake) ←
          userSetServices { scripts := #[{ command := userSetCommand, reply := .ok userSetRan }] }
        fake.holdCompletions
        let said ←
          Test.Linked.runToEnd services userSetCommand (guard :=
              .held "the fake's completion, held for good" 50)
        let started := (← fake.started).map (·.1)
        let withdrawn ← fake.withdrawn
        match said with
        | .error said =>
          unless
            says said "`/usr/bin/lake build :editor` in /set" && started.size == 1 &&
              withdrawn == started do
            throw (IO.userError s!"saw {said}, started {started}, withdrawn {withdrawn}")
          return true
        | .ok _ =>
          return false }]

/-- A run of lake's that exited 0 having written `lines` on standard output
and nothing on standard error. -/
def lakeRan (lines : List String) : Process.Ran :=
  { exit := .code 0, stdout := ("\n".intercalate lines ++ "\n").toUTF8, stderr := .empty }

/-- A check that `Linked.registeredTwice` says `expected` of a run that
wrote `lines`, named `name`. -/
def registeredTwiceCheck (name : String) (lines : List String) (expected : List String) : Check :=
  { name
    run := do
      let said := Test.Linked.registeredTwice (lakeRan lines)
      unless said == expected do
        throw (IO.userError s!"saw {said}")
      return true }

/-- The checks of `Linked.registeredTwice`, which is pure, over canned lines
of Lake's `-v` progress (`<mark> [<i>/<n>] <verb> <caption>`, with an
optional ` (<time>)`): a caption once each is no repeat; one at two
indices is, once; a job's caption with its build time and without it is
the same caption; captions that share a prefix, or differ only in a
facet's note such as ` (with exports)`, are not repeats; and lines that
are not progress, a log's `info:` or `trace:` entry, are none. -/
def registeredTwiceChecks : List Check :=
  [registeredTwiceCheck "a build whose captions each appear once registered no job twice"
      ["✔ [1/3] Replayed Editor", "✔ [2/3] Built Editor.Core (90ms)", "✔ [3/3] Ran «set»:editor"]
      [],
    registeredTwiceCheck "a caption at two indices was registered twice, and is said once"
      ["ℹ [271/731] Replayed Editor", "ℹ [272/731] Replayed Editor", "✔ [273/731] Replayed Other"]
      ["Editor"],
    registeredTwiceCheck "a caption with its build time and without it is the same caption"
      ["✔ [1/2] Built X (90ms)", "✔ [2/2] Replayed X"] ["X"],
    registeredTwiceCheck "a caption with a build time in seconds is the same caption"
      ["✔ [1/2] Built X (1.2s)", "⚠ [2/2] Built X (12s)"] ["X"],
    registeredTwiceCheck "an optional job's caption is its caption"
      ["✔ [1/2] (Optional) Fetched X", "✔ [2/2] Fetched X"] ["X"],
    registeredTwiceCheck "captions that share a prefix are not repeats"
      ["✔ [1/2] Replayed Editor", "✔ [2/2] Replayed Editor.Core"] [],
    registeredTwiceCheck "a facet's note is part of its caption, not a build time"
      ["✔ [1/2] Replayed Editor:c.o", "✔ [2/2] Replayed Editor:c.o (with exports)"] [],
    registeredTwiceCheck "lines that are not progress are not captions"
      ["✔ [1/1] Replayed Editor", "info: [1/1] Replayed Editor", "trace: .> lean Editor.lean",
        "trace: .> lean Editor.lean"]
      [],
    registeredTwiceCheck "repeats are said in the order each caption is first said again"
      ["✔ [1/4] Replayed B", "✔ [2/4] Replayed A", "✔ [3/4] Replayed A", "✔ [4/4] Replayed B"]
      ["A", "B"]]

/-- The checks of `Linked.syncTaskWaits`, which is pure: Lean's panic at a
wait inside a `(sync := true)` task, as Lake's log replays it, is counted
once per time it was said, and a build that said none counts none. -/
def syncTaskWaitsChecks : List Check :=
  [{  name := "a build that said no wait from a sync task counts none"
      run := do
        let said := Test.Linked.syncTaskWaits (lakeRan ["✔ [1/1] Replayed Editor"])
        unless said == 0 do
          throw (IO.userError s!"saw {said}")
        return true },
    { name := "each wait from a sync task a build said is counted"
      run := do
        let said :=
          Test.Linked.syncTaskWaits
            (lakeRan
              ["ℹ [234/969] Replayed Editor.Language.Grammar", "info: stdout/stderr:",
                "`Task.get` called from a `(sync := true)` task", "backtrace:",
                "ℹ [243/969] Replayed Editor.Setup", "info: stdout/stderr:",
                "`Task.get` called from a `(sync := true)` task"])
        unless said == 2 do
          throw (IO.userError s!"saw {said}")
        return true }]

/-- The command `Linked.lakeBuildsOnce`'s checks run: lake's verbose build
of the editor. -/
def lakeVerboseCommand : Process.Command :=
  { userSetCommand with arguments := #["build", "-v", ":editor"] }

/-- Runs `Linked.lakeBuildsOnce` over the fake scripted to answer
`lakeVerboseCommand` with `ran`. -/
def lakeBuildsOnceOf (ran : Process.Ran) : IO (Except String Unit) := do
  let (services, _) ←
    userSetServices { scripts := #[{ command := lakeVerboseCommand, reply := .ok ran }] }
  Test.Linked.lakeBuildsOnce services lakeVerboseCommand.program lakeVerboseCommand.environment
      lakeVerboseCommand.directory lakeVerboseCommand.arguments

/-- The checks of `Linked.lakeBuildsOnce`, over the process service's fake: a
build that exits 0 having registered each job once and said no wait from a
sync task passes; one that exits non-zero fails with its status and its
last lines; one that registered a job twice fails naming the caption and
saying a key was fetched twice inside a job's continuation; and one that
said a wait from a sync task fails saying how many times. -/
def lakeBuildsOnceChecks : List Check :=
  [{  name := "a build that exits 0, each job registered once, passes"
      run := do
        return (←
              lakeBuildsOnceOf
                  (lakeRan ["✔ [1/2] Replayed Editor", "✔ [2/2] Ran «set»:editor"])) matches
            .ok () },
    { name := "a build that exits non-zero fails with its status and its last lines"
      run := do
        match
          ←
            lakeBuildsOnceOf
                { lakeRan ["✖ [1/1] Running «set»:editor", "error: build failed"] with
                  exit := .code 1 } with
        | .ok () =>
          return false
        | .error said =>
          unless says said "lake build -v :editor in /set" && says said "error: build failed" do
            throw (IO.userError s!"saw {said}")
          return true },
    { name :=
        "a build that registered a job twice fails naming its caption and a key fetched in a job's continuation"
      run := do
        match
          ←
            lakeBuildsOnceOf
                (lakeRan
                  ["ℹ [271/731] Replayed Editor", "ℹ [272/731] Replayed Editor",
                    "✔ [273/731] Ran «set»:editor"]) with
        | .ok () =>
          return false
        | .error said =>
          unless
            says said "lake build -v :editor in /set" &&
              says said "registered jobs more than once (1 captions; the first 20: Editor)" &&
              says said "inside a job's continuation" do
            throw (IO.userError s!"saw {said}")
          return true },
    { name := "a build that said a wait from a sync task fails saying how many times"
      run := do
        match
          ←
            lakeBuildsOnceOf
                (lakeRan
                  ["ℹ [1/1] Replayed Editor", "info: stdout/stderr:",
                    "`Task.get` called from a `(sync := true)` task"]) with
        | .ok () =>
          return false
        | .error said =>
          unless
            says said "lake build -v :editor in /set" &&
              says said "printed Lean's panic at a wait from a `(sync := true)` task (1 lines" do
            throw (IO.userError s!"saw {said}")
          return true }]

/-- The home the git checks name. -/
def gitHome : System.FilePath :=
  "/home/test"

/-- The repository `publishRepository`'s checks publish. -/
def publishedRepository : System.FilePath :=
  "/tmp/published"

/-- The git runs `publishRepository` makes of a repository with no
packages, in order: its init, in the repository's parent, then its add,
commit, tag and the read of the tag's commit, in the repository. -/
def publishCommands : List Process.Command :=
  [Test.Linked.gitCommand gitHome "/tmp" #["init", "-q", publishedRepository.toString],
    Test.Linked.gitCommand gitHome publishedRepository #["add", "-A"],
    Test.Linked.gitCommand gitHome publishedRepository #["commit", "-q", "-m", "published"],
    Test.Linked.gitCommand gitHome publishedRepository #["tag", Test.Linked.publishedTag],
    Test.Linked.gitCommand gitHome publishedRepository
      #["rev-parse", Test.Linked.publishedTag ++ "^{commit}"]]

/-- A run that exited 0 having written `stdout` and nothing else. -/
def gitRan (stdout : String := "") : Process.Ran :=
  { exit := .code 0, stdout := stdout.toUTF8, stderr := .empty }

/-- The fake's script for each of `publishCommands`: each exits 0, the
read of the tag's commit writing `abc123` and a newline, but the one at
`failing`, if any, which exits 128 writing git's complaint. -/
def publishScripts (failing : Option Nat := none) : Array Process.Script :=
  (publishCommands.zipIdx.map fun (command, index) =>
      let ran :=
        if failing == some index then
          { exit := .code 128, stdout := "out".toUTF8, stderr := "fatal: no identity".toUTF8 }
        else if index == publishCommands.length - 1 then gitRan "abc123\n" else gitRan
      ({ command, reply := .ok ran } : Process.Script)).toArray

/-- The checks of the kit's git runs and the repository it publishes: the
environment each git run and each build has (`gitEnvironment`,
`userSetEnvironment`), a git run's answer and failure (`gitSucceeds`), and
`publishRepository`'s runs over the process service's fake. -/
def gitChecks : List Check :=
  [{  name :=
        "a kit's git run has GIT_DIR, GIT_WORK_TREE and GIT_INDEX_FILE removed, no system or global config, its own home, the system's PATH and a fixed author and committer"
      run := do
        let environment := Test.Linked.gitEnvironment gitHome
        let has (name value : String) := environment.set.contains (name, value)
        unless
          ["GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE"].all environment.unset.contains &&
            has "GIT_CONFIG_NOSYSTEM" "1" &&
            has "GIT_CONFIG_GLOBAL" "/dev/null" &&
            has "HOME" "/home/test" &&
            has "PATH" Test.Linked.userSetPath &&
            ["GIT_AUTHOR_NAME", "GIT_AUTHOR_EMAIL", "GIT_AUTHOR_DATE", "GIT_COMMITTER_NAME",
                  "GIT_COMMITTER_EMAIL", "GIT_COMMITTER_DATE"].all
              (fun name => environment.set.any (·.1 == name)) &&
            !environment.clear do
          throw (IO.userError s!"saw {repr environment}")
        return true },
    { name :=
        "a user's set's build has GIT_DIR, GIT_WORK_TREE and GIT_INDEX_FILE removed beside the build's own, so lake's clone works on the repository it names"
      run := do
        let environment := Test.Linked.userSetEnvironment "" gitHome
        unless
          ["GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE"].all environment.unset.contains &&
            PackageSet.clearedVariables.all environment.unset.contains do
          throw (IO.userError s!"saw {repr environment.unset}")
        return true },
    { name := "a git run that exits 0 answers what it wrote on standard output, trimmed"
      run := do
        let command := Test.Linked.gitCommand gitHome "/r" #["rev-parse", "HEAD"]
        let (services, _) ←
          userSetServices { scripts := #[{ command, reply := .ok (gitRan "abc123\n") }] }
        return (← Test.Linked.gitSucceeds services gitHome "/r" #["rev-parse", "HEAD"]) matches
            .ok "abc123" },
    { name :=
        "a git run that exits non-zero fails naming its command and its status, with what it wrote on both streams"
      run := do
        let command := Test.Linked.gitCommand gitHome "/r" #["tag", "t"]
        let (services, _) ←
          userSetServices
              {
                scripts :=
                  #[{ command,
                      reply :=
                        .ok {
                            exit := .code 128, stdout := "out".toUTF8
                            stderr := "fatal: no identity".toUTF8 } }] }
        match ← Test.Linked.gitSucceeds services gitHome "/r" #["tag", "t"] with
        | .ok _ =>
          return false
        | .error said =>
          unless
            says said "`git tag t` in /r" && says said "exited with the status 128" &&
              says said "out" &&
              says said "fatal: no identity" do
            throw (IO.userError s!"saw {said}")
          return true },
    { name :=
        "a published repository is initialised, added, committed and tagged at the nightly stand-in, and answers the tag's commit"
      run := do
        let (services, fake) ← userSetServices { scripts := publishScripts }
        let said ← Test.Linked.publishRepository services gitHome publishedRepository []
        let started := (← fake.model).started
        unless (said matches .ok "abc123") && started.toList == publishCommands do
          throw (IO.userError s!"saw {repr started}")
        return true },
    { name := "a published repository whose commit fails fails with git's output, and is not tagged"
      run := do
        let (services, fake) ← userSetServices { scripts := publishScripts (failing := some 2) }
        let said ← Test.Linked.publishRepository services gitHome publishedRepository []
        let started := (← fake.model).started
        match said with
        | .ok _ =>
          return false
        | .error said =>
          unless
            says said "`git commit -q -m published` in /tmp/published" &&
              says said "fatal: no identity" &&
              started.toList == publishCommands.take 3 do
            throw (IO.userError s!"saw {said}, ran {repr started}")
          return true }]

/-- The checks of `Linked.runToEnd`, then those of `Linked.saidBytes`, which
its failure's message says each stream's kept bytes with, then those of
what a set's build's checks read of lake's output (`Linked.registeredTwice`
and `Linked.syncTaskWaits`), then those of `Linked.lakeBuildsOnce`, which
holds a set's build to them, then those of the kit's git runs and the
repository it publishes (`gitChecks`). -/
def userSetChecks : List Check :=
  runToEndChecks ++ saidBytesChecks ++ registeredTwiceChecks ++ syncTaskWaitsChecks ++
    lakeBuildsOnceChecks ++
    gitChecks

end ContractTest
