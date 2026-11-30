import ContractTest.Check
import Editor.Job.Fake
import Editor.Job.Real
import Editor.Job.Runner
import Editor.Process
import Editor.Process.Model
import Editor.Test.Linked.Services
import Editor.Test.Linked.UserSet

/-!
# Contract tests: `Editor/Test/Linked/UserSet.lean`

What a run of `Linked.runToEnd` fails with, over the process service's fake
(`Job.FakeProcesses`), which answers from the process model at once, in a
`Linked.Services` of a fresh table of waits, and how its message says a
stream's kept bytes (`Linked.saidBytes`), which is pure: `userSetChecks`. No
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

/-- The checks of `Linked.runToEnd`, then those of `Linked.saidBytes`, which
its failure's message says each stream's kept bytes with. -/
def userSetChecks : List Check :=
  runToEndChecks ++ saidBytesChecks

end ContractTest
