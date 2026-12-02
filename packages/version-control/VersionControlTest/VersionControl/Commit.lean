import BuffersApiTest.Fake
import Editor.BeforeScene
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
import Editor.Test.Hosted
import Editor.Test.Keys
import Editor.Test.Shell
import Editor.Test.Workspace
import Editor.Workspace
import FilesApiTest.Fake
import ProjectApiTest.Fake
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

/-- The repository of the help block's file list: `src/n.lean` staged as
added, `src/a.lean` as modified and `src/d.lean` as deleted, `src/u.lean`
changed in the working tree alone, and `src/x.lean` untracked. -/
def helpRepository : VersionControl.Model.Repository :=
  { committed := #[("src/a.lean", "one\n"), ("src/d.lean", "d\n"), ("src/u.lean", "u\n")]
    index :=
      #[("src/a.lean", .file "two\n"), ("src/n.lean", .file "n\n"), ("src/u.lean", .file "u\n")]
    worktree :=
      #[("src/a.lean", "two\n"), ("src/n.lean", "n\n"), ("src/u.lean", "changed\n"),
        ("src/x.lean", "x\n")] }

/-- The lines of the text of `driver`'s buffer `name`; none without one. -/
def namedLines (driver : TestDriver) (name : String) : List String :=
  ((namedText driver name).map (·.splitOn "\n")).getD []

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
        "stripComments drops each line that starts with #, and keeps a # after a space or inside a line"
      run :=
        pure <|
          VersionControl.stripComments "Subject\n# dropped\n\n #kept\nbody # kept\n#\n" ==
              "Subject\n\n #kept\nbody # kept\n" &&
            VersionControl.stripComments "# one\n#\n" == "" &&
            VersionControl.stripComments "" == "" },
    { name :=
        "the help block names the keys of accept and abort, says # lines are dropped, the branch, and each staged file in git status's words, a rename as origin -> path; an unstaged change, an untracked file and a conflict are not listed"
      run :=
        pure <|
          let files : Array VersionControl.FileStatus :=
            #[{ path := "a", state := .changed (some .added) none },
              { path := "b", state := .changed (some .modified) (some .modified) },
              { path := "c", state := .changed (some .deleted) none },
              { path := "d", state := .renamed "e" none },
              { path := "f", state := .changed none (some .modified) },
              { path := "g", state := .untracked },
              { path := "h", state := .conflicted .bothModified }]
          VersionControl.helpBlock
              { accept := #["C-c c", "C-v y"], abort := #["C-c k"]
                status := some { head := .branch "main", files } } ==
            "# Press C-c c or C-v y to commit (vc-commit-accept).\n" ++
              "# Press C-c k to abort (vc-commit-abort).\n" ++
              "# Lines starting with '#' are dropped from the message.\n" ++
              "#\n# On branch main\n#\n# Changes to be committed:\n" ++
              "#\tnew file:   a\n#\tmodified:   b\n#\tdeleted:    c\n#\trenamed:    e -> d\n" },
    { name :=
        "with --all the help block lists a tracked file's unstaged change too; a reword lists no files and says the index is not committed; no keys names the commands; a detached HEAD, nothing staged and no status are said so"
      run :=
        pure <|
          let keys :=
            "# Run vc-commit-accept to commit.\n# Run vc-commit-abort to abort.\n" ++
              "# Lines starting with '#' are dropped from the message.\n"
          let files : Array VersionControl.FileStatus :=
            #[{ path := "a", state := .changed (some .added) none },
              { path := "f", state := .changed none (some .deleted) },
              { path := "g", state := .untracked }]
          VersionControl.helpBlock
                { all := true, status := some { head := .branch "main", files } } ==
              keys ++ "#\n# On branch main\n#\n# Changes to be committed:\n" ++
                "#\tnew file:   a\n#\tdeleted:    f\n" &&
            VersionControl.helpBlock
                { kind := .reword, status := some { head := .detached, files } } ==
              keys ++ "#\n# HEAD detached\n#\n" ++
                "# Rewording HEAD: its tree is kept, the index is not committed.\n" &&
            VersionControl.helpBlock { status := some { head := .branch "main" } } ==
              keys ++ "#\n# On branch main\n#\n# No changes staged.\n" &&
            VersionControl.helpBlock {} == keys },
    { name :=
        "helpSplit splits a text around its last run of # lines, the empty line before it going with the block; a text with no # line is all before"
      run :=
        pure <|
          VersionControl.helpSplit "\n#a\n#b\n" == ("", "") &&
            VersionControl.helpSplit "Subject\n\n#a\n" == ("Subject\n", "") &&
            VersionControl.helpSplit "Subject\n#a\n" == ("Subject\n", "") &&
            VersionControl.helpSplit "# mine\nbody\n\n#a\n#b\ntyped" ==
              ("# mine\nbody\n", "typed") &&
            VersionControl.helpSplit "Subject" == ("Subject", "") },
    { name :=
        "the comment spans of a text are its lines that start with #, line feeds left out, each in the comment face"
      run :=
        pure <|
          VersionControl.commentSpans "Subject\n# one\n\n#two" ==
              #[{ start := 8, stop := 13, face := VersionControl.commentFace },
                { start := 15, stop := 19, face := VersionControl.commentFace }] &&
            VersionControl.commentFace.name == "syntax.comment" &&
            VersionControl.commentSpans "no comment\n #x\n" == #[] },
    { name :=
        "criterion: a new message buffer holds a # line naming the keys the active scheme binds to vc-commit-accept and one naming those bound to vc-commit-abort, looked up, not written in"
      run :=
        pure <|
          match stagingDriverOf committingRepository with
          | none => false
          | some driver =>
            let lines := namedLines (messageOpen driver) messageBufferName
            lines.contains "# Press C-v y to commit (vc-commit-accept)." &&
              lines.contains "# Press C-v q to abort (vc-commit-abort)." },
    { name :=
        "criterion: a new message buffer lists each staged file in a # line, as git status words it, under the branch; a change in the working tree alone and an untracked file are not listed"
      run :=
        pure <|
          match stagingDriverOf helpRepository with
          | none => false
          | some driver =>
            let lines := namedLines (messageOpen driver) messageBufferName
            lines.contains "# On branch main" && lines.contains "# Changes to be committed:" &&
              lines.contains "#\tmodified:   src/a.lean" &&
              lines.contains "#\tdeleted:    src/d.lean" &&
              lines.contains "#\tnew file:   src/n.lean" &&
              !lines.any (fun line => line.endsWith "src/u.lean" || line.endsWith "src/x.lean") },
    { name :=
        "a new message buffer is an empty line, then the help block, with the cursor at its start; vc-commit asked again while it is shown adds no second block"
      run :=
        pure <|
          match stagingDriverOf committingRepository with
          | none => false
          | some driver =>
            let opened := messageOpen driver
            let again := settledAfter opened "C-v c"
            let text := (namedText opened messageBufferName).getD ""
            text.startsWith "\n# Press " && text.endsWith "\n" &&
              (text.splitOn "\n").all (fun line => line.isEmpty || line.startsWith "#") &&
              (showingFocused opened).bind (·.cursors) == some #[⟨0, 0⟩] &&
              namedText again messageBufferName == some text },
    { name :=
        "criterion: a message empty once its # lines are dropped is refused before any job starts: the echo area says so, nothing is committing, and the buffer and its window are kept"
      run :=
        pure <|
          match stagingDriverOf committingRepository with
          | none => false
          | some driver =>
            let opened := messageOpen driver
            let refusedOf (keys : String) :=
              let refused := settledAfter opened keys
              let record :=
                refused.loop.state.workspaces.get VersionControl.commitStore (.local "/r")
              echoOf refused == some "vc-commit-accept: the message is empty" &&
                refused.next == opened.next &&
                !refused.pending.any (·.name == VersionControl.commitJob) &&
                refused.jobs.processes.fed == #[] &&
                !record.committing &&
                (showingFocused refused).map (·.buffer.name) == some messageBufferName
            refusedOf "C-v y" && refusedOf "C-v l C-v y" },
    { name :=
        "criterion on the models: a subject typed above the help block is committed alone: git -c core.commentChar=# commit --file=- --cleanup=strip is fed the text with its # lines dropped"
      run :=
        pure <|
          match stagingDriverOf committingRepository with
          | none => false
          | some driver =>
            let accepted := settledAfter (messageOpen driver) "C-v i C-v y"
            accepted.jobs.processes.fed == #[(gitCommitRun, "Subject line\n".toUTF8)] &&
              echoOf accepted == some "vc-commit: committed Subject line" },
    { name :=
        "criterion: the # lines of the message buffer are drawn in the comment face, and still are once text is typed above them"
      run :=
        pure <|
          match stagingDriverOf committingRepository with
          | none => false
          | some driver =>
            let faced :=
              { driver with
                keys :=
                  withExtensionsOf driver.keys
                    #[openAttachPackage, FilesApiTest.fake, BuffersApiTest.fake,
                      ProjectApiTest.fakeWith openFound, VersionControl.package] }
            let spansHold (driver : TestDriver) : Bool :=
              match driver.loop.state.findBuffer messageBufferName,
                namedText driver messageBufferName with
              | some id, some text =>
                let spans := ((driver.loop.state.buffer? id).map (·.spans)).getD #[]
                let comments := (text.splitOn "\n").filter (·.startsWith "#")
                spans.size == comments.length && spans.all (·.face == VersionControl.commentFace) &&
                  spans.toList.map (fun span => (text.toUTF8.extract span.start span.stop)) ==
                    comments.map (·.toUTF8)
              | _, _ => false
            let opened := messageOpen faced
            let typed := settledAfter opened "C-v i"
            spansHold opened && spansHold typed &&
              (namedText typed messageBufferName).map (·.startsWith "Subject line\n#") ==
                some true },
    { name := "a help read that ends after an abort, or while a commit is in flight, edits nothing"
      run :=
        pure <|
          match stagingDriverOf committingRepository with
          | none => false
          | some driver =>
            let (asked, _) := fedTo (settledAfter driver "C-o a") (presses "C-v c")
            let opening := settledBut asked VersionControl.helpJob
            let (aborted, _) := fedTo opening (presses "C-v q")
            let afterAbort := finishNamed aborted VersionControl.helpJob
            let (committing, _) := fedTo opening (presses "C-v i C-v y")
            let helped := finishNamed committing VersionControl.helpJob
            opening.pending.any (·.name == VersionControl.helpJob) &&
              namedText opening messageBufferName == some "" &&
              (afterAbort.loop.state.findBuffer messageBufferName).isNone &&
              buffers afterAbort "*vc-commit" == 0 &&
              committing.pending.any (·.name == VersionControl.commitJob) &&
              !helped.pending.any (·.name == VersionControl.helpJob) &&
              namedText helped messageBufferName == some "Subject line" },
    { name :=
        "version control's setup registers its value before the scene, vc-commit-comments, and the command vc-commit-help and the job vc-commit-help-read"
      run :=
        pure <|
          let registry := hostedRegistry #[VersionControl.package]
          (BeforeScene.registered registry.extensionsAt).map (·.name) == #["vc-commit-comments"] &&
            (registry.entries.map (·.registration.name)).contains VersionControl.helpName &&
            VersionControl.package.registered.jobs.any (·.name == VersionControl.helpJob) },
    { name := "vc-commit-help outside a message buffer says it is not one and edits nothing"
      run :=
        pure <|
          match stagingDriverOf committingRepository with
          | none => false
          | some driver =>
            let opened := settledAfter driver "C-o a"
            let asked := settledAfter opened "C-v H"
            echoOf asked == some "vc-commit-help: a.lean is not a commit message buffer" &&
              namedText asked "a.lean" == namedText opened "a.lean" &&
              asked.next == opened.next },
    { name :=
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
        "vc-commit opens *vc-commit: r@main*: an empty line and the help block, editable, with no file, in the mode vc-commit, of the workspace /r, focused; asked again, it shows that buffer and makes no other"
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
                (namedText opened messageBufferName).map (·.startsWith "\n# Press ") == some true &&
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
            let opened := messageOpen shown
            let committed := settledAfter opened "C-v m C-v y"
            let statusRead := gitRun VersionControl.Git.statusArguments
            let reads (driver : TestDriver) := ((gitStarted driver).filter (· == statusRead)).size
            echoOf committed == some "vc-commit: committed Subject line" &&
              (gitStarted committed).back? == some statusRead &&
              reads committed == reads opened + 1 },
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
