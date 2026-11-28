import Editor.Test.Driver
import Editor.Test.Shell
import Editor.Test.Workspace
import VcApi
import VersionControl.Git
import VersionControl.RemoteTransient
import VersionControl.Stash
import VersionControlTest.Check
import VersionControlTest.Support.Git
import VersionControlTest.Support.VersionControl
import VersionControlTest.VersionControl.Remote
import VersionControlTest.VersionControl.RemoteTransient
import VersionControlTest.VersionControl.Status

/-!
# Model tests: `VersionControl/Stash.lean`

The model tests of the stash job: `stashJobChecks`. The test driver's root,
`VersionControlTest/Model.lean`, runs them; its module doc says what each
shows. The job is started by a command of the checks' own, `start-stash`,
from the status buffer, on the support's driver (`stashStart`), with git's
refusals scripted ahead of its successes; the stash transient's checks
start it through its commands
(`VersionControlTest/VersionControl/StashTransient.lean`).
-/

namespace VersionControlTest

open Editor
open Editor.Test

/-- The name of the output buffer of a refused stash write in `/r`. -/
def stashOutputBuffer : String :=
  "*vc-stash-output: r@main*"

/-- The binding `key` that starts the stash job with `request`, spoken for by
`name`, success saying `done` (`start-stash`). -/
def startingStash (key name done : String) (request : VersionControl.Request) :
    String × Invocation :=
  (key,
    { command := "start-stash"
      arguments := [.str name, .str done] ++ (request.stashArguments.getD []) })

/-- The keys of the stash job's checks: the transient checks' keys, with
`C-b s` starting a save of both with the message `wip`, `C-b p` a pop of
`stash@{0}` and `C-b d` a drop of `stash@{1}` named by an id that is not
its, each through `start-stash`, which starts the stash job from the status
buffer's workspace with its arguments' name, success and request. -/
def stashJobKeys : Loop.Keys TestScheme.scheme :=
  transientKeysWith
    [startingStash "C-b s" "vc-stash-both" "stashed the index and the working tree"
        (.stash (.save { message := "wip" })),
      startingStash "C-b p" "vc-stash-pop" "popped stash@{0}" (.stash (.pop ⟨0, stashIds.1⟩)),
      startingStash "C-b d" "vc-stash-drop" "dropped stash@{1}" (.stash (.drop ⟨1, "nope"⟩))]
    [("start-stash", fun call => do
        if let .str name :: .str done :: rest := call.arguments then
          if let some request := VersionControl.Request.stashSplit? rest then
            if let some (read, _)← VersionControl.remoteGate name call then
              VersionControl.startStash name { read, request, name, done }
        return none)]

/-- What git says of a pop of `stash@{0}` over a local change to `s.txt`. -/
def popOverwrittenSaid : String :=
  "error: Your local changes to the following files would be overwritten by merge:\n" ++
    "\ts.txt\nPlease commit your changes or stash them before you merge.\nAborting\n" ++
    "The stash entry is kept in case you need it again.\n"

/-- The checks of the stash job (`VersionControl/Stash.lean`): its order's
arguments, what a success and each refusal come to, its output buffer, and
the read after it. -/
def stashJobChecks : List Check :=
  let buffers (driver : TestDriver) (lead : String) : Nat :=
    ((driver.loop.state.buffers.filterMap id).filter (·.name.startsWith lead)).size
  let (id0, _) := stashIds
  let popRun := stashRun (.pop ⟨0, id0⟩)
  let isStashRun (command : Process.Command) : Bool := command.arguments[0]? == some "stash"
  [{  name :=
        "a stash order round-trips through its job arguments for every operation: a save of each scope, with and without untracked files and a message, an apply, a pop and a drop; another request has no stash arguments"
      run :=
        pure <|
          let read : VersionControl.ReadOrder :=
            { root := "/r", git := "git", label := "r@main", view := ⟨2⟩, shows := false }
          let requests : List VersionControl.Request :=
            [.stash (.save {}), .stash (.save { scope := .index, message := "a\nb" }),
              .stash (.save { scope := .worktree, includeUntracked := true, message := "-m" }),
              .stash (.apply ⟨1, "abc"⟩), .stash (.pop ⟨0, "def"⟩), .stash (.drop ⟨2, "ghi"⟩)]
          requests.all
                (fun request =>
                  let order : VersionControl.StashOrder :=
                    { read, request, name := "vc-stash-pop", done := "popped stash@{0}" }
                  VersionControl.StashOrder.ofArguments? order.arguments == some order) &&
              VersionControl.Request.status.stashArguments == none &&
            VersionControl.Request.stashSplit? [.str "save", .str "all", .bool false, .str ""] ==
              none },
    { name :=
        "a save that succeeds says its done, and the status buffer is read again: the Stashes section lists the new entry first"
      run :=
        match
          stashStart (after := afterStash (.save { message := "wip" })) (keys := stashJobKeys) with
        | none => pure false
        | some start =>
          let done := settledAfter start "C-b s"
          let since := startedSince start done
          let text := (namedText done statusBufferName).getD ""
          let record := statusRecordOf done
          saw
            (since[0]? == some (stashRun (.save { message := "wip" })) &&
              (since.extract 1).contains (gitRun VersionControl.Git.statusArguments) &&
              text.contains "Stashes (3)\n  stash@{0} On main: wip\n" &&
              record.stashes.size == 3 &&
              echoOf done == some "vc-stash-both: stashed the index and the working tree" &&
              buffers done "*vc-stash-output" == 0)
            s!"{repr since} {repr text} {echoOf done}" },
    { name :=
        "a pop git refuses with status 128 writes git's whole message into *vc-stash-output: r@main*, read-only, shown in a window without the focus; the echo area says the refusal's first line and where its output is, and the status is read again"
      run :=
        match
          stashStart (extra := #[refusedRun popRun 128 "" popOverwrittenSaid]) (keys :=
            stashJobKeys) with
        | none => pure false
        | some start =>
          let done := settledAfter start "C-b p"
          let state := done.loop.state
          match state.findBuffer stashOutputBuffer with
          | none => saw false s!"{echoOf done}"
          | some output =>
            saw
              ((startedSince start done)[2]? == some popRun &&
                namedText done stashOutputBuffer == some popOverwrittenSaid.trimAsciiEnd.toString &&
                (state.buffer? output).map (·.readOnly) == some true &&
                state.windows.any (·.buffer == output) &&
                (showingFocused done).map (·.buffer.name) == some statusBufferName &&
                echoOf done ==
                  some
                    "vc-stash-pop: exited with status 128: error: Your local changes to the following files would be overwritten by merge: (output in *vc-stash-output: r@main*)" &&
                (startedSince start done).contains (gitRun VersionControl.Git.statusArguments))
              s!"{namedText done stashOutputBuffer} {echoOf done}" },
    { name :=
        "a drop whose entry is no longer the stash it was read as says stash@{1} is not its id, starts no git stash and makes no output buffer, and reads the status again"
      run :=
        match stashStart (keys := stashJobKeys) with
        | none => pure false
        | some start =>
          let done := settledAfter start "C-b d"
          let since := startedSince start done
          saw
            (echoOf done == some "vc-stash-drop: stash@{1} is not nope" && !since.any isStashRun &&
              since.take 2 ==
                #[gitRun VersionControl.Git.stashRefArguments,
                  gitRun VersionControl.Git.stashListArguments] &&
              since.contains (gitRun VersionControl.Git.statusArguments) &&
              buffers done "*vc-stash-output" == 0)
            s!"{repr since} {echoOf done}" }]

end VersionControlTest
