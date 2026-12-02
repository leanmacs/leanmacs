import Editor.Config.Packages
import Editor.Event
import Editor.InputScheme.Test
import Editor.Job.Model
import Editor.Loop.Driver
import Editor.Mode
import Editor.Process
import Editor.Process.Model
import Editor.Role
import Editor.State
import Editor.Test.Driver
import Editor.Test.Files
import Editor.Test.Keys
import Editor.Test.Shell
import Editor.Test.Workspace
import Editor.Workspace
import VcApi
import VcApiTest.Fake
import VersionControl.Commit
import VersionControl.Compiled
import VersionControl.Git
import VersionControlTest.Check
import VersionControlTest.Support.Git
import VersionControlTest.Support.VersionControl

/-!
# Model tests: `VersionControl/Commit.lean`

The model tests of `VersionControl/Commit.lean`: `commitBufferChecks`. The
test driver's root, `VersionControlTest/Model.lean`, runs them; its module
doc says what each shows.
-/

namespace VersionControlTest

open Editor
open Editor.Test

/-- The name of the output buffer of `/r`. -/
def outputBufferName : String :=
  "*vc-commit-output: r@main*"

/-- The repository of the message buffer checks: `src/a.lean` with a staged
change, and `hook` as its pre-commit hook. -/
def committingRepository (hook : Option String := none) : VersionControl.Model.Repository :=
  { committed := #[("src/a.lean", "one\n")], index := #[("src/a.lean", .file "two\n")]
    worktree := #[("src/a.lean", "two\n")], hook }

/-- `driver` with `src/a.lean` open, and its message buffer open over it,
settled. -/
def messageOpen (driver : TestDriver) : TestDriver :=
  settledAfter (settledAfter driver "C-o a") "C-v c"

/-- The checks of the message buffer (`VersionControl/Commit.lean`),
on the loop's driver over the editor's models, the job model and the model
of a repository in `/r`. -/
def commitBufferChecks : List Check :=
  let buffers (driver : TestDriver) (lead : String) : Nat :=
    ((driver.loop.state.buffers.filterMap id).filter (·.name.startsWith lead)).size
  -- `finish` (an accept or an abort) after vc-commit opened the message
  -- buffer in a new split, beside a.lean: the frame's tiles as before, the
  -- focus on a.lean's window.
  let split (finish : String) : Bool :=
    match stagingDriverOf committingRepository with
    | none => false
    | some driver =>
      let before := settledAfter driver "C-o a"
      let opened := settledAfter before "C-v c"
      let finished := settledAfter opened finish
      opened.loop.state.frame.windows.size == before.loop.state.frame.windows.size + 1 &&
        (finished.loop.state.findBuffer messageBufferName).isNone &&
        finished.loop.state.frame.windows == before.loop.state.frame.windows &&
        finished.loop.state.frame.focused == before.loop.state.frame.focused &&
        (showingFocused finished).map (·.buffer.name) == some "a.lean"
  -- `finish` after vc-commit, asked a second time while its message buffer
  -- was shown in the split the first opened: the second keeps the record's
  -- window as the first made it, and `finish` closes that split as `split`
  -- does.
  let again (finish : String) : Bool :=
    match stagingDriverOf committingRepository with
    | none => false
    | some driver =>
      let before := settledAfter driver "C-o a"
      let opened := settledAfter before "C-v c"
      let reopened := settledAfter opened "C-v c"
      let finished := settledAfter reopened finish
      let window (driver : TestDriver) :=
        (driver.loop.state.workspaces.get VersionControl.commitStore (.local "/r")).window
      (window opened).isSome && window reopened == window opened &&
        reopened.loop.state.frame.windows == opened.loop.state.frame.windows &&
        (finished.loop.state.findBuffer messageBufferName).isNone &&
        finished.loop.state.frame.windows == before.loop.state.frame.windows &&
        finished.loop.state.frame.focused == before.loop.state.frame.focused &&
        (showingFocused finished).map (·.buffer.name) == some "a.lean"
  -- `finish` after vc-commit, asked from the status buffer's window, showed
  -- the message buffer in a.lean's window (the main one) by a display rule:
  -- that window shows a.lean again, and the focus is back on the status
  -- buffer's.
  let reused (finish : String) : Bool :=
    match stagingDriverOf committingRepository with
    | none => false
    | some driver =>
      let ruled :=
        withDisplayRules driver #[{ opener := some VersionControl.commitName, target := .main }]
      let shown := settledAfter (settledAfter ruled "C-o a") "C-v s"
      let main := shown.loop.state.frame.windows[0]?.getD ⟨0⟩
      let opened := settledAfter shown "C-v c"
      let finished := settledAfter opened finish
      shown.loop.state.frame.focused != main &&
        (showing opened main).map (·.buffer.name) == some messageBufferName &&
        opened.loop.state.frame.windows == shown.loop.state.frame.windows &&
        (finished.loop.state.findBuffer messageBufferName).isNone &&
        finished.loop.state.frame.windows == shown.loop.state.frame.windows &&
        finished.loop.state.frame.focused == shown.loop.state.frame.focused &&
        (showing finished main).map (·.buffer.name) == some "a.lean"
  [{  name :=
        "a commit made whose message buffer opened in a new split closes that split: the frame's tiles are as they were before vc-commit, with the focus on the window it was started from"
      run := pure <| split "C-v m C-v y" },
    { name :=
        "a commit made whose message buffer reused a window gives that window back the buffer it showed before vc-commit, and focuses the window vc-commit was started from"
      run := pure <| reused "C-v m C-v y" },
    { name :=
        "vc-commit-abort restores the layout as a commit made does: a split made for the message is closed, a reused window shows its buffer again, and the window vc-commit was started from is focused"
      run := pure <| split "C-v q" && reused "C-v q" },
    { name :=
        "vc-commit asked again while its message buffer is shown keeps the window the first opened: a commit made or vc-commit-abort then closes the split, with the focus on the window the first was started from"
      run := pure <| again "C-v m C-v y" && again "C-v q" },
    { name :=
        "a commit git refuses keeps the message window open with its text, and the record keeps that window"
      run :=
        pure <|
          match stagingDriverOf (committingRepository (some "no\n")) with
          | none => false
          | some driver =>
            let opened := messageOpen driver
            let view := opened.loop.state.frame.focused
            let refused := settledAfter opened "C-v m C-v y"
            let record := refused.loop.state.workspaces.get VersionControl.commitStore (.local "/r")
            refused.loop.state.frame.windows.contains view &&
              (showing refused view).map (·.buffer.name) == some messageBufferName &&
              (showing refused view).bind (·.text) == some stagingMessage &&
              record.window.map (·.view) == some view.index },
    { name :=
        "vc-commit opens *vc-commit: r@main*: empty, editable, with no file, in the mode vc-commit, of the workspace /r, focused; asked again, it shows that buffer and makes no other"
      run :=
        pure <|
          match stagingDriverOf (committingRepository) with
          | none => false
          | some driver =>
            let opened := messageOpen driver
            let again := settledAfter (settledAfter opened "C-o a") "C-v c"
            let state := opened.loop.state
            match state.findBuffer messageBufferName with
            | none => false
            | some id =>
              (state.buffer? id).map (·.readOnly) == some false &&
                ((state.buffer? id).bind (·.file)).isNone &&
                (state.buffer? id).bind (·.major) == some VersionControl.commitModeName &&
                (state.workspaceOf? id).map (·.1.location) == some (.local "/r") &&
                (showingFocused opened).map (·.id) == some id &&
                namedText opened messageBufferName == some "" &&
                (showingFocused again).map (·.id) == some id &&
                buffers again "*vc-commit" == 1 },
    { name :=
        "criterion 2 on the models: vc-commit-accept feeds git commit --file=- exactly the buffer's text, closes the message buffer and says it committed, by the message's first line"
      run :=
        pure <|
          match stagingDriverOf (committingRepository) with
          | none => false
          | some driver =>
            let accepted := settledAfter (messageOpen driver) "C-v m C-v y"
            accepted.jobs.processes.fed == #[(gitCommitRun, stagingMessage.toUTF8)] &&
              (accepted.loop.state.findBuffer messageBufferName).isNone &&
              echoOf accepted == some "vc-commit: committed Subject line" &&
              (showingFocused accepted).map (·.buffer.name) == some "a.lean" },
    { name :=
        "criterion 3 on the models: a commit the hook refuses writes everything git printed into *vc-commit-output: r@main*, read-only, shown without the focus, and keeps the message buffer with its text"
      run :=
        pure <|
          match
            stagingDriverOf (committingRepository (some "no on its output\nno on its error\n")) with
          | none => false
          | some driver =>
            let refused := settledAfter (messageOpen driver) "C-v m C-v y"
            let state := refused.loop.state
            match state.findBuffer outputBufferName with
            | none => false
            | some output =>
              namedText refused outputBufferName == some "no on its output\nno on its error" &&
                (state.buffer? output).map (·.readOnly) == some true &&
                state.windows.any (·.buffer == output) &&
                (showingFocused refused).map (·.buffer.name) == some messageBufferName &&
                namedText refused messageBufferName == some stagingMessage &&
                echoOf refused ==
                  some
                    "vc-commit: exited with status 1: no on its output (output in *vc-commit-output: r@main*)" },
    { name := "a second refusal writes the same output buffer again, in place of its text"
      run :=
        pure <|
          match stagingDriverOf (committingRepository (some "no\n")) with
          | none => false
          | some driver =>
            let twice := settledAfter (settledAfter (messageOpen driver) "C-v m C-v y") "C-v y"
            buffers twice "*vc-commit-output" == 1 &&
              namedText twice outputBufferName == some "no" },
    { name :=
        "accepting while a commit runs says so and starts no second; a message edited while it ran is kept, and said so"
      run :=
        pure <|
          match stagingDriverOf (committingRepository) with
          | none => false
          | some driver =>
            let (asked, _) := fedTo (settledAfter (messageOpen driver) "C-v m") (presses "C-v y")
            let (again, _) := fedTo asked (presses "C-v y")
            let (edited, _) := fedTo again (presses "C-v n")
            let landed := finishNamed edited VersionControl.commitJob
            echoOf again == some "vc-commit-accept: a commit is running" &&
              (again.pending.filter (·.name == VersionControl.commitJob)).size == 1 &&
              namedText landed messageBufferName == some "edited\n" &&
              echoOf landed ==
                some
                  "vc-commit: committed Subject line; the message buffer was edited since, and is kept" },
    { name :=
        "with no buffers implementation registered, a commit made says it committed and keeps the message buffer open with its text; vc-commit-abort says vc-commit-abort: no buffers implementation, starts no job and keeps it"
      run :=
        pure <|
          match stagingDriverOf (committingRepository) with
          | none => false
          | some driver =>
            let typed := settledAfter (messageOpen driver) "C-v m"
            let bare := { typed with keys := withoutExtension BuffersApi.Buffers typed.keys }
            let accepted := settledAfter bare "C-v y"
            let aborted := settledAfter bare "C-v q"
            accepted.jobs.processes.fed == #[(gitCommitRun, stagingMessage.toUTF8)] &&
              echoOf accepted == some "vc-commit: committed Subject line" &&
              namedText accepted messageBufferName == some stagingMessage &&
              echoOf aborted == some "vc-commit-abort: no buffers implementation" &&
              aborted.next == bare.next &&
              namedText aborted messageBufferName == some stagingMessage },
    { name :=
        "vc-commit-abort while a commit runs says so and keeps the message buffer with its text; the commit then closes it"
      run :=
        pure <|
          match stagingDriverOf (committingRepository) with
          | none => false
          | some driver =>
            let (asked, _) := fedTo (settledAfter (messageOpen driver) "C-v m") (presses "C-v y")
            let (aborted, _) := fedTo asked (presses "C-v q")
            let landed := settledOn (finishNamed aborted VersionControl.commitJob) []
            echoOf aborted == some "vc-commit-abort: a commit is running" &&
              namedText aborted messageBufferName == some stagingMessage &&
              aborted.pending.map (·.name) == #[VersionControl.commitJob] &&
              (landed.loop.state.findBuffer messageBufferName).isNone &&
              echoOf landed == some "vc-commit: committed Subject line" },
    { name :=
        "a commit git could not run is said in the echo area alone: no output buffer is made, and the message buffer is kept with its text"
      run :=
        pure <|
          match stagingDriverOf (committingRepository) with
          | none => false
          | some driver =>
            let failing :=
              withScript driver { command := gitCommitRun, reply := .error (.notFound "git") }
            let refused := settledAfter (messageOpen failing) "C-v m C-v y"
            echoOf refused ==
                some
                  s!"vc-commit: {(VersionControl.Error.couldNotRun (.notFound "git")).describe}" &&
              buffers refused "*vc-commit-output" == 0 &&
              namedText refused messageBufferName == some stagingMessage },
    { name := "a commit made with the workspace's status buffer kept reads the status again into it"
      run :=
        pure <|
          match stagingDriverOf (committingRepository) with
          | none => false
          | some driver =>
            let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
            let committed := settledAfter (messageOpen shown) "C-v m C-v y"
            let statusRead := gitRun VersionControl.Git.statusArguments
            echoOf committed == some "vc-commit: committed Subject line" &&
              (gitStarted committed).back? == some statusRead &&
              ((gitStarted committed).filter (· == statusRead)).size == 2 },
    { name :=
        "vc-commit-abort closes the message buffer, and the next vc-commit makes a new one; accept and abort outside a message buffer say it is not one; vc-commit with no workspace says so"
      run :=
        pure <|
          match stagingDriverOf (committingRepository) with
          | none => false
          | some driver =>
            let opened := messageOpen driver
            let aborted := settledAfter opened "C-v q"
            let reopened := settledAfter (settledAfter aborted "C-o a") "C-v c"
            let outside := settledAfter (settledAfter driver "C-o a") "C-v y"
            let outsideAbort := settledAfter (settledAfter driver "C-o a") "C-v q"
            let bare := settledAfter driver "C-v c"
            (aborted.loop.state.findBuffer messageBufferName).isNone &&
              (showingFocused aborted).map (·.buffer.name) == some "a.lean" &&
              (reopened.loop.state.findBuffer messageBufferName).isSome &&
              echoOf outside == some "vc-commit-accept: a.lean is not a commit message buffer" &&
              echoOf outsideAbort ==
                some "vc-commit-abort: a.lean is not a commit message buffer" &&
              echoOf bare == some s!"vc-commit: {EditorState.scratchName} has no workspace" },
    { name :=
        "vc-commit in a workspace that cannot run commands says so, and opens no message buffer"
      run :=
        pure <|
          match stagingDriverOf committingRepository with
          | none => false
          | some driver =>
            let asked := settledAfter (settledAfter (settledAfter driver "C-o a") "C-v k") "C-v c"
            ((echoOf asked).map fun echo =>
                  echo.startsWith "vc-commit: " && echo.endsWith " cannot run commands") ==
                some true &&
              (asked.loop.state.findBuffer messageBufferName).isNone },
    { name :=
        "the vc-commit mode has no role and the leader suffixes c, accept, and k, abort, and is registered with the status buffer's mode, the worktree list's, the review buffer's, the log buffer's and the blame buffer's"
      run :=
        pure <|
          VersionControl.commitMode.name == "vc-commit" && VersionControl.commitMode.roles == [] &&
            VersionControl.commitMode.locals ==
              [("c", VersionControl.acceptName), ("k", VersionControl.abortName)] &&
            VersionControl.commitMode.problems == [] &&
            VersionControl.package.registered.modes.map (·.name) ==
              #["vc-status", "vc-commit", "vc-worktrees", "vc-review", "vc-log", "vc-blame"] },
    { name :=
        "a commit record with a pending spec of every switch and an author, and a message window opened for it or reused, is the record its tree decodes to, and the store's version is 3"
      run :=
        pure <|
          let record : VersionControl.CommitRecord :=
            { buffer := some 4, output := none, committing := true
              pending :=
                { kind := .reword, message := "unused"
                  flags := { all := true, allowEmpty := true, noVerify := true, signoff := true }
                  author := some "b <b@example.com>" }
              window := some { view := 5, origin := 2, previous := some 1 } }
          let opened := { record with window := some { view := 5, origin := 2, previous := none } }
          VersionControl.CommitRecord.decode? record.encode == some record &&
            VersionControl.CommitRecord.decode? opened.encode == some opened &&
            VersionControl.CommitRecord.decode? ({} : VersionControl.CommitRecord).encode ==
              some {} &&
            VersionControl.commitStore.version == 3 },
    { name :=
        "a commit order round-trips through its job arguments for every kind, with and without a message buffer and an author, and arguments with more after them are no order"
      run :=
        pure <|
          let kinds : List VersionControl.CommitKind :=
            [.new, .amend, .extend, .reword, .fixup "abc123", .squash "def456"]
          let order (kind : VersionControl.CommitKind) (buffer : Option BufferId)
            (author : Option String) : VersionControl.CommitOrder :=
            { root := "/r", git := "git", label := "r@main", view := ⟨2⟩, buffer, revision := 7
              spec := { kind, message := "m\n\nbody\n", flags.signoff := true, author } }
          kinds.all fun kind =>
            [(some ⟨3⟩, some "b <b@example.com>"), (none, none)].all fun (buffer, author) =>
              let made := order kind buffer author
              VersionControl.CommitOrder.ofArguments? made.arguments == some made &&
                VersionControl.CommitOrder.ofArguments? (made.arguments ++ [.str "x"]) == none }]

end VersionControlTest
