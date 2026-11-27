import Editor.InputScheme.Test
import Editor.Loop.Driver
import Editor.Mode
import Editor.Process
import Editor.Process.Model
import Editor.Role
import Editor.State
import Editor.Test.Driver
import Editor.Test.Keys
import Editor.Test.Shell
import Editor.Test.Workspace
import Editor.Text
import Editor.Workspace
import VcApi
import VcApiTest.Contract
import VcApiTest.Fake
import VersionControl.Git
import VersionControl.Status
import VersionControl.StatusTree
import VersionControlTest.Check
import VersionControlTest.Git.Model
import VersionControlTest.Support.Git
import VersionControlTest.Support.VersionControl

/-!
# Model tests: `VersionControl/Status.lean`

The model tests of `VersionControl/Status.lean`: `statusViewChecks`,
`statusBufferChecks` and `statusSectionChecks`. The test driver's root,
`VersionControlTest/Model.lean`, runs them; its module doc says what each
shows.
-/

namespace VersionControlTest

open Editor
open Editor.Test

/-- The sentence `reply` refuses with; empty for a request. -/
def requestRefusal (reply : Except String VersionControl.Request) : String :=
  match reply with
  | .error sentence => sentence
  | .ok _ => ""

/-- The checks of the status buffer's pure view
(`VersionControl/Status.lean`, `StatusView`), on values the model
gives. -/
def statusViewChecks : List Check :=
  let files := VersionControlContract.criterionStatus.files
  let file (path : String) (state : VersionControl.FileState) : VersionControl.FileStatus :=
    { path, state }
  [{  name :=
        "a record with a head, folds, the hunks of two files, one of them a line with no line feed at its end, and a generation is the record its tree decodes to"
      run :=
        let record : VersionControl.StatusRecord :=
          { buffer := some 3, head := .branch "main", files
            folds :=
              #[(.section .untracked, false), (.file .unstaged "src/a.lean", true),
                (.hunk .staged "staged.txt" 4, false)]
            diffs :=
              #[((.unstaged, "src/a.lean"),
                  #[{ hunk := VersionControl.LineHunk.make 0 0 "1\n" "2\n" "two\n" "3\n"
                      onWorktree :=
                        VersionControl.LineHunk.make 0 0 "1\n" "2\n" "two\n" "3\n4\n" }]),
                ((.staged, "new.txt"),
                  readOf #[VersionControl.LineHunk.make 2 2 "a\n" "b\n" "c" ""])]
            generation := 7 }
        pure <|
          VersionControl.StatusRecord.decode? record.encode == some record &&
            VersionControl.StatusRecord.decode? ({} : VersionControl.StatusRecord).encode ==
              some {} },
    { name :=
        "a file is deleted when it is gone from the working tree: an unstaged deletion, a change deleted since, a rename deleted since and a staged deletion its status does not also list untracked; not a staged deletion still on disk, a modification, an untracked file or a conflict, whose file the status cannot say is gone"
      run :=
        pure <|
          let deleted := VersionControl.StatusView.deleted
          let removed := file "r" (.changed (some .deleted) none)
          let kept := file "k" (.changed (some .deleted) none)
          let onDisk := #[kept, file "k" .untracked]
          deleted #[] (file "g" (.changed none (some .deleted))) &&
            deleted #[] (file "m" (.changed (some .modified) (some .deleted))) &&
            deleted #[] (file "n" (.renamed "o" (some .deleted))) &&
            deleted #[removed, file "k" .untracked] removed &&
            !deleted onDisk kept &&
            !deleted #[] (file "s" (.changed (some .modified) none)) &&
            !deleted #[] (file "u" (.changed none (some .modified))) &&
            !deleted #[] (file "t" .untracked) &&
            !deleted #[] (file "c" (.conflicted .bothDeleted)) &&
            !deleted #[] (file "d" (.conflicted .deletedByUs)) },
    { name :=
        "staging explicitly refuses a file with nothing to stage, and unstaging one with nothing staged, each with a sentence"
      run :=
        pure <|
          requestRefusal
                (VersionControl.StatusView.stageRequest
                  (file "s" (.changed (some .modified) none))) ==
              "vc-status-stage: s has nothing to stage" &&
            requestRefusal (VersionControl.StatusView.unstageRequest (file "u" .untracked)) ==
              "vc-status-unstage: u has nothing staged" &&
            requestRefusal
                (VersionControl.StatusView.unstageRequest (file "c" (.conflicted .bothModified))) ==
              "vc-status-unstage: c has nothing staged" &&
            (VersionControl.StatusView.stageRequest
                  (file "m" (.changed (some .modified) (some .modified)))).toOption ==
              some (.stage #["m"]) &&
            (VersionControl.StatusView.unstageRequest
                  (file "m" (.changed (some .modified) (some .modified)))).toOption ==
              some (.unstage #["m"]) &&
            (VersionControl.StatusView.unstageRequest
                  (file "n" (.renamed "o" (some .modified)))).toOption ==
              some (.unstage #["n", "o"]) }]

/-- The writes the status buffer checks expect git to be asked for in `/r`. -/
def statusWrites : Array VersionControl.Request :=
  #[.stage #["unstaged.txt"], .unstage #["staged.txt"], .unstage #["new.txt", "old.txt"]]

/-- The driver of the status buffer checks over the contract's first
repository, answering `statusWrites` (`statusDriverOf`). -/
def statusDriver : Option TestDriver :=
  statusDriverOf VersionControlContract.criterionRepository statusWrites

/-- The byte offset where the row `row` of `text` starts. -/
def rowOffset (text : String) (row : Nat) : Nat :=
  ((text.splitOn "\n").take row).foldl (fun offset line => offset + line.utf8ByteSize + 1) 0

/-- The record of the workspace `/r` in `driver`. -/
def statusRecordOf (driver : TestDriver) : VersionControl.StatusRecord :=
  driver.loop.state.workspaces.get VersionControl.statusStore (.local "/r")

/-- The spans of the buffer called `name` in `driver`. -/
def spansOf (driver : TestDriver) (name : String) : Option (Array Decoration) := do
  let id ← driver.loop.state.findBuffer name
  return (← driver.loop.state.buffer? id).spans

/-- Where the cursors of the focused view of `driver` are. -/
def cursorHeads (driver : TestDriver) : Option (Array Nat) :=
  ((showingFocused driver).bind (·.cursors)).map (·.map (·.head))

/-- What the status buffer of `stagingRepository` shows with `src/a.lean`
closed. -/
def stagingClosedText : String :=
  "r@main: on main\nUnstaged changes (1)\n  modified: src/a.lean\n"

/-- The rows of `src/a.lean`'s two hunks in `stagingRepository`. -/
def stagingHunkRows : String :=
  "@@ -1,5 +1,5 @@\n 1\n-2\n+two\n 3\n 4\n 5\n@@ -6,5 +6,5 @@\n 6\n 7\n 8\n-9\n+nine\n 10\n"

/-- What the status buffer of `stagingRepository` shows with `src/a.lean`
open. -/
def stagingOpenText : String :=
  stagingClosedText ++ stagingHunkRows

/-- What the status buffer of the contract's first repository shows with
`staged.txt` open: its one hunk of `HEAD` against the index. -/
def criterionStagedText : String :=
  "r@main: on main\n" ++ "Untracked files (1)\n" ++ "  untracked.txt\n" ++
    "Unstaged changes (1)\n" ++
    "  modified: unstaged.txt\n" ++
    "Staged changes (2)\n" ++
    "  renamed: new.txt (from old.txt)\n" ++
    "  modified: staged.txt\n" ++
    "@@ -1,1 +1,1 @@\n" ++
    "-one\n" ++
    "+two\n" ++
    "Unmerged (1)\n" ++
    "  both modified: conflict.txt\n"

/-- The repository of criterion 6: `src/a.lean` with two unstaged hunks,
`b.txt` changed and `u.txt` untracked. -/
def refreshRepository : VersionControl.Model.Repository :=
  { committed := #[("b.txt", "b\n"), ("src/a.lean", VersionControlContract.tenLines)]
    index := #[("b.txt", .file "b\n"), ("src/a.lean", .file VersionControlContract.tenLines)]
    worktree :=
      #[("b.txt", "b2\n"), ("src/a.lean", VersionControlContract.twoChanged), ("u.txt", "u\n")] }

/-- The checks of the status buffer (`VersionControl/Status.lean`), on
the loop's driver over the editor's models, the job model and the model of a
repository in `/r`. -/
def statusBufferChecks : List Check :=
  let statusRead := gitRun VersionControl.Git.statusArguments
  [{  name :=
        "vc-status in a buffer with no workspace says so, and makes no buffer and starts no job"
      run :=
        pure <|
          match statusDriver with
          | none => false
          | some driver =>
            let asked := settledAfter driver "C-v s"
            echoOf asked == some s!"vc-status: {EditorState.scratchName} has no workspace" &&
              (asked.loop.state.buffers.filterMap id).all (!·.name.startsWith "*vc-status") &&
              gitStarted asked == #[] },
    { name := "vc-status in a workspace that cannot run commands says so, and starts no job"
      run :=
        pure <|
          match statusDriver with
          | none => false
          | some driver =>
            let asked := settledAfter (settledAfter (settledAfter driver "C-o a") "C-v k") "C-v s"
            ((echoOf asked).map fun echo =>
                  echo.startsWith "vc-status: " && echo.endsWith " cannot run commands") ==
                some true &&
              (gitStarted asked).all (· != statusRead) },
    { name :=
        "criterion 1 on the driver: vc-status starts vc-status-read under its workspace's key; once it is settled the buffer *vc-status: r@main* is read-only, in the mode vc-status, of the workspace /r, focused, and shows a heading with a count for each section, then its files"
      run :=
        pure <|
          match statusDriver with
          | none => false
          | some driver =>
            let opened := settledAfter driver "C-o a"
            let asking := (fedTo opened (presses "C-v s")).1
            let shown := settledAfter opened "C-v s"
            let state := shown.loop.state
            asking.pending.map (fun job => (job.name, job.key)) ==
                #[(VersionControl.readJob, some "vc-status local /r")] &&
              match state.findBuffer statusBufferName with
              | none => false
              | some id =>
                (state.buffer? id).map (·.readOnly) == some true &&
                  (state.buffer? id).bind (·.major) == some VersionControl.modeName &&
                  (state.workspaceOf? id).map (·.1.location) == some (.local "/r") &&
                  (showingFocused shown).map (·.id) == some id &&
                  namedText shown statusBufferName == some criterionText &&
                  gitStarted shown == #[statusRead] },
    { name :=
        "staging on an unstaged file's row runs git add --all -- and that path in the root, then reads the status again into the same buffer, the cursor kept on its row"
      run :=
        pure <|
          match statusDriver with
          | none => false
          | some driver =>
            let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
            let toggled := settledAfter shown "C-v 4 C-v a"
            gitStarted toggled ==
                #[statusRead, gitRun #["add", "--all", "--", "unstaged.txt"], statusRead] &&
              namedText toggled statusBufferName == some criterionText &&
              ((showingFocused toggled).bind (·.cursors)).map (·.map (·.head)) ==
                some #[rowOffset criterionText 4] &&
              ((toggled.loop.state.buffers.filterMap id).filter
                    (·.name.startsWith "*vc-status")).size ==
                1 },
    { name :=
        "unstaging on a staged file's row runs git reset -q -- and that path in the root, and on a staged rename's row both its paths"
      run :=
        pure <|
          match statusDriver with
          | none => false
          | some driver =>
            let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
            let staged := settledAfter shown "C-v 7 C-v u"
            let renamed := settledAfter shown "C-v 6 C-v u"
            gitStarted staged ==
                #[statusRead, gitRun #["reset", "-q", "--", "staged.txt"], statusRead] &&
              gitStarted renamed ==
                #[statusRead, gitRun #["reset", "-q", "--", "new.txt", "old.txt"], statusRead] },
    { name :=
        "stage and unstage say so when the row's file has nothing to stage or nothing staged, and on a heading that there is no file there"
      run :=
        pure <|
          match statusDriver with
          | none => false
          | some driver =>
            let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
            let heading := settledAfter shown "C-v 3 C-v a"
            let nothingStaged := settledAfter shown "C-v 2 C-v u"
            let nothingToStage := settledAfter shown "C-v 7 C-v a"
            echoOf heading == some "vc-status: no file on this line" &&
              gitStarted heading == #[statusRead] &&
              echoOf nothingStaged == some "vc-status-unstage: untracked.txt has nothing staged" &&
              gitStarted nothingStaged == #[statusRead] &&
              echoOf nothingToStage == some "vc-status-stage: staged.txt has nothing to stage" &&
              gitStarted nothingToStage == #[statusRead] },
    { name :=
        "visiting on a file's row opens the file under the root; on the head row it says there is no file there"
      run :=
        pure <|
          match statusDriver with
          | none => false
          | some driver =>
            let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
            let visited := settledAfter shown "C-v 4 C-v v"
            let head := settledAfter shown "C-v 0 C-v v"
            ((showingFocused visited).bind (·.buffer.file)).map (·.path) ==
                some ("/r/unstaged.txt" : System.FilePath) &&
              echoOf head == some "vc-status: no file on this line" },
    { name :=
        "visiting on a row whose file is gone from the working tree says it is deleted and opens no buffer; on a staged deletion still on disk it opens the file"
      run :=
        pure <|
          match
            statusDriverOf
              { committed := #[("gone.txt", "g\n"), ("kept.txt", "k\n")]
                index := #[("gone.txt", .file "g\n")]
                worktree := #[("kept.txt", "k\n")] } with
          | none => false
          | some driver =>
            let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
            let gone := settledAfter shown "C-v 4 C-v v"
            let kept := settledAfter shown "C-v 6 C-v v"
            let buffers (driver : TestDriver) := (driver.loop.state.buffers.filterMap id).size
            namedText shown statusBufferName ==
                some
                  "r@main: on main\nUntracked files (1)\n  kept.txt\nUnstaged changes (1)\n  deleted: gone.txt\nStaged changes (1)\n  deleted: kept.txt\n" &&
              echoOf gone == some "vc-status-visit: gone.txt is deleted" &&
              buffers gone == buffers shown &&
              (showingFocused gone).map (·.buffer.name) == some statusBufferName &&
              ((showingFocused kept).bind (·.buffer.file)).map (·.path) ==
                some ("/r/kept.txt" : System.FilePath) },
    { name :=
        "with no files implementation registered, visiting on a file's row says vc-status-visit: no files implementation, starts no job and opens nothing, the status buffer still shown"
      run :=
        pure <|
          match statusDriver with
          | none => false
          | some driver =>
            let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
            let bare := { shown with keys := withoutExtension FilesApi.Files shown.keys }
            let visited := settledAfter bare "C-v 4 C-v v"
            let buffers (driver : TestDriver) := (driver.loop.state.buffers.filterMap id).size
            echoOf visited == some "vc-status-visit: no files implementation" &&
              visited.next == bare.next &&
              buffers visited == buffers bare &&
              (showingFocused visited).map (·.buffer.name) == some statusBufferName },
    { name :=
        "refreshing reads the status again into the buffer without opening another window; outside a status buffer it says the buffer is not one"
      run :=
        pure <|
          match statusDriver with
          | none => false
          | some driver =>
            let opened := settledAfter driver "C-o a"
            let shown := settledAfter opened "C-v s"
            let refreshed := settledAfter shown "C-v r"
            let elsewhere := settledAfter opened "C-v r"
            gitStarted refreshed == #[statusRead, statusRead] &&
              refreshed.loop.state.windows.size == shown.loop.state.windows.size &&
              namedText refreshed statusBufferName == some criterionText &&
              echoOf elsewhere == some "vc-status-refresh: a.lean is not a status buffer" },
    { name := "a status read git refuses says so in the echo area and makes no buffer"
      run :=
        pure <|
          match statusDriver with
          | none => false
          | some driver =>
            let refusing :=
              withScript driver
                { command := statusRead
                  reply :=
                    .ok {
                        exit := .code 128, stdout := .empty
                        stderr := "fatal: not a git repository\n".toUTF8 } }
            let asked := settledAfter (settledAfter refusing "C-o a") "C-v s"
            echoOf asked == some "vc-status: exited with status 128: fatal: not a git repository" &&
              asked.loop.state.findBuffer statusBufferName == none },
    { name :=
        "a stage git refuses says so in the echo area, starts no second status read, and leaves the buffer's text as it was"
      run :=
        pure <|
          match statusDriver with
          | none => false
          | some driver =>
            let add := gitRun #["add", "--all", "--", "unstaged.txt"]
            let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
            let refusing :=
              withScript shown
                { command := add
                  reply :=
                    .ok {
                        exit := .code 128, stdout := .empty
                        stderr :=
                          "fatal: Unable to create '/r/.git/index.lock': File exists.\n".toUTF8 } }
            let toggled := settledAfter refusing "C-v 4 C-v a"
            echoOf toggled ==
                some
                  "vc-status: exited with status 128: fatal: Unable to create '/r/.git/index.lock': File exists." &&
              gitStarted toggled == #[statusRead, add] &&
              toggled.pending.isEmpty &&
              namedText toggled statusBufferName == some criterionText },
    { name :=
        "a refresh git refuses once the buffer is shown says so in the echo area, and the buffer keeps its text"
      run :=
        pure <|
          match statusDriver with
          | none => false
          | some driver =>
            let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
            let refusing :=
              withScript shown
                { command := statusRead
                  reply :=
                    .ok {
                        exit := .code 128, stdout := .empty
                        stderr := "fatal: not a git repository\n".toUTF8 } }
            let refreshed := settledAfter refusing "C-v r"
            echoOf refreshed ==
                some "vc-status: exited with status 128: fatal: not a git repository" &&
              gitStarted refreshed == #[statusRead, statusRead] &&
              namedText refreshed statusBufferName == some criterionText &&
              refreshed.loop.state.findBuffer statusBufferName ==
                shown.loop.state.findBuffer statusBufferName },
    { name :=
        "the mode vc-status fills refresh, activate and toggle with the status buffer's commands, and has s, u, c, w, n, p and ^ as its leader suffixes, with nothing wrong"
      run :=
        pure <|
          VersionControl.mode.name == "vc-status" &&
            VersionControl.mode.roles ==
              [(Role.refresh, VersionControl.refreshName),
                (Role.activate, VersionControl.visitName),
                (Role.toggle, VersionControl.toggleName)] &&
            VersionControl.mode.locals ==
              [("s", VersionControl.stageName), ("u", VersionControl.unstageName),
                ("c", VersionControl.commitName), ("w", VersionControl.worktreesName),
                ("n", VersionControl.nextName), ("p", VersionControl.previousName),
                ("^", VersionControl.parentName)] &&
            VersionControl.mode.problems == [] },
    { name :=
        "the status buffer's spans, once a staged file is expanded, are the tree's spans of the record it shows"
      run :=
        pure <|
          match statusDriver with
          | none => false
          | some driver =>
            let opened :=
              settledAfter (settledAfter (settledAfter driver "C-o a") "C-v s") "C-v 7 C-v t"
            let record := statusRecordOf opened
            let spans := (VersionControl.StatusTree.render (record.input "r@main")).spans
            namedText opened statusBufferName == some criterionStagedText &&
              spansOf opened statusBufferName == some spans &&
              spans.size == 7 }]

/-- The checks of the status buffer's sections, folds, diffs and motions
(`VersionControl/Status.lean`, over `VersionControl/StatusTree.lean`), on
the loop's driver over the editor's models, the job model, the model of
files and the model of a repository in `/r`, whose diffs are the
model's. -/
def statusSectionChecks : List Check :=
  let statusRead := gitRun VersionControl.Git.statusArguments
  [{  name :=
        "criterion 2 on the driver: toggle on a closed unstaged file's row shows its two hunks under it, and toggle on it again hides them, holding no snapshot"
      run :=
        match statusDriverOf stagingRepository with
        | none => pure false
        | some driver =>
          let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
          let opened := settledAfter shown "C-v 2 C-v t"
          let closed := settledAfter opened "C-v t"
          saw
            (namedText shown statusBufferName == some stagingClosedText &&
              namedText opened statusBufferName == some stagingOpenText &&
              namedText closed statusBufferName == some stagingClosedText &&
              liveSnapshots opened == liveSnapshots shown &&
              liveSnapshots closed == liveSnapshots shown)
            s!"{repr (namedText opened statusBufferName)} {echoOf opened}" },
    { name :=
        "criterion 2 on the driver: toggle on a closed staged file's row shows its hunk of HEAD against the index, and toggle on it again hides it, holding no snapshot"
      run :=
        match statusDriver with
        | none => pure false
        | some driver =>
          let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
          let opened := settledAfter shown "C-v 7 C-v t"
          let closed := settledAfter opened "C-v t"
          saw
            (namedText opened statusBufferName == some criterionStagedText &&
              namedText closed statusBufferName == some criterionText &&
              liveSnapshots opened == liveSnapshots shown)
            s!"{repr (namedText opened statusBufferName)} {echoOf opened}" },
    { name :=
        "criterion 3: toggle on an untracked file's row shows one hunk adding the whole working file"
      run :=
        match
          statusDriverOf
            { committed := #[], index := #[], worktree := #[("notes.txt", "a\nb\n")] } with
        | none => pure false
        | some driver =>
          let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
          let opened := settledAfter shown "C-v 2 C-v t"
          saw
            (namedText opened statusBufferName ==
                some
                  "r@main: on main\nUntracked files (1)\n  notes.txt\n@@ -0,0 +1,2 @@\n+a\n+b\n" &&
              (statusRecordOf opened).diffs.find? .untracked "notes.txt" ==
                some (readOf #[VersionControl.LineHunk.make 0 0 "" "" "a\nb\n" ""]) &&
              liveSnapshots opened == liveSnapshots shown)
            s!"{repr (namedText opened statusBufferName)} {echoOf opened}" },
    { name :=
        "toggle on a staged rename's row diffs the index against HEAD at the rename's origin: a file moved whole reads no hunks, and HEAD is read at the origin, not the new path"
      run :=
        match statusDriver with
        | none => pure false
        | some driver =>
          let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
          let opened := settledAfter shown "C-v 6 C-v t"
          let revision (path : String) := gitRun (VersionControl.Git.revisionArguments "HEAD" path)
          saw
            ((statusRecordOf opened).diffs.find? .staged "new.txt" == some #[] &&
              (statusRecordOf opened).folds == #[(.file .staged "new.txt", true)] &&
              namedText opened statusBufferName == some criterionText &&
              (gitStarted opened).contains (revision "old.txt") &&
              !(gitStarted opened).contains (revision "new.txt") &&
              liveSnapshots opened == liveSnapshots shown)
            s!"{repr (statusRecordOf opened).diffs} {repr (namedText opened statusBufferName)} {echoOf opened}" },
    { name :=
        "toggle on an unstaged deletion's row reads its missing working file as empty: one hunk removing every line, holding no snapshot"
      run :=
        match
          statusDriverOf
            { committed := #[("gone.txt", "a\nb\n")], index := #[("gone.txt", .file "a\nb\n")]
              worktree := #[] } with
        | none => pure false
        | some driver =>
          let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
          let opened := settledAfter shown "C-v 2 C-v t"
          saw
            (namedText shown statusBufferName ==
                some "r@main: on main\nUnstaged changes (1)\n  deleted: gone.txt\n" &&
              namedText opened statusBufferName ==
                some
                  "r@main: on main\nUnstaged changes (1)\n  deleted: gone.txt\n@@ -1,2 +0,0 @@\n-a\n-b\n" &&
              (statusRecordOf opened).diffs.find? .unstaged "gone.txt" ==
                some (readOf #[VersionControl.LineHunk.make 0 0 "" "a\nb\n" "" ""]) &&
              echoOf opened == echoOf shown &&
              liveSnapshots opened == liveSnapshots shown)
            s!"{repr (namedText opened statusBufferName)} {echoOf opened}" },
    { name :=
        "criterion 4 on the driver: toggle on an unmerged file's row leaves it closed, says it is unmerged, and reads nothing"
      run :=
        pure <|
          match statusDriver with
          | none => false
          | some driver =>
            let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
            let (toggled, _) := fedTo shown (presses "C-v 9 C-v t")
            namedText toggled statusBufferName == some criterionText &&
              echoOf toggled ==
                some
                  "vc-status-toggle: conflict.txt is unmerged; resolve its conflicts in the file" &&
              gitStarted toggled == #[statusRead] &&
              toggled.pending.isEmpty },
    { name :=
        "criterion 5 on the driver: toggle on the Staged changes heading hides its files, and toggle on it again shows them"
      run :=
        pure <|
          match statusDriver with
          | none => false
          | some driver =>
            let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
            let hidden := settledAfter shown "C-v 5 C-v t"
            let again := settledAfter hidden "C-v t"
            namedText hidden statusBufferName ==
                some
                  "r@main: on main\nUntracked files (1)\n  untracked.txt\nUnstaged changes (1)\n  modified: unstaged.txt\nStaged changes (2)\nUnmerged (1)\n  both modified: conflict.txt\n" &&
              namedText again statusBufferName == some criterionText },
    { name :=
        "criterion 6: a refresh after a stage keeps an open file, its closed hunk and a closed section as they were, and shows the staged file closed under Staged changes"
      run :=
        match statusDriverOf refreshRepository #[.stage #["b.txt"]] with
        | none => pure false
        | some driver =>
          let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
          let opened := settledAfter shown "C-v 5 C-v t"
          let folded := settledAfter (settledAfter opened "C-v 6 C-v j C-v t") "C-v 1 C-v t"
          let staged : VersionControl.Model.Repository :=
            { refreshRepository with
              index :=
                #[("b.txt", .file "b2\n"), ("src/a.lean", .file VersionControlContract.tenLines)] }
          let restaged :=
            withScript folded
              { command := statusRead,
                reply := VersionControl.Model.Repository.ran staged.porcelain }
          let after := settledAfter restaged "C-v 3 C-v a"
          let folds : VersionControl.StatusTree.Folds :=
            #[(.file .unstaged "src/a.lean", true), (.hunk .unstaged "src/a.lean" 8, false),
              (.section .untracked, false)]
          saw
            (namedText after statusBufferName ==
                some
                  ("r@main: on main\nUntracked files (1)\nUnstaged changes (1)\n  modified: src/a.lean\n" ++
                    "@@ -1,5 +1,5 @@\n 1\n-2\n+two\n 3\n 4\n 5\n@@ -6,5 +6,5 @@\n" ++
                    "Staged changes (1)\n  modified: b.txt\n") &&
              (statusRecordOf folded).folds == folds &&
              (statusRecordOf after).folds == folds &&
              (gitStarted after).contains (gitRun #["add", "--all", "--", "b.txt"]))
            s!"{repr (namedText after statusBufferName)} {repr (statusRecordOf after).folds} {echoOf after}" },
    { name :=
        "criterion 7: the hunks the status buffer shows for an unstaged file are the hunks vc-stage-hunk computes, and stages, for the same file and index"
      run :=
        match stagingDriverOf stagingRepository with
        | none => pure false
        | some driver =>
          let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
          let opened := settledAfter shown "C-r 2 C-v t"
          let hunks :=
            VersionControlContract.lineHunks .stage VersionControlContract.tenLines
              VersionControlContract.twoChanged
          let visited := settledAfter opened "C-o a"
          let first := settledAfter visited "C-r 1 C-v g"
          let second := settledAfter visited "C-r 8 C-v g"
          let fed (index : Nat) :=
            (hunks[index]?).map fun hunk =>
              #[(gitApplyRun false, (VersionControl.Git.patch "src/a.lean" hunk false).toUTF8)]
          saw
            (((statusRecordOf opened).diffs.find? .unstaged "src/a.lean").map (·.map (·.hunk)) ==
                some hunks &&
              ((statusRecordOf opened).diffs.find? .unstaged "src/a.lean").map
                  (·.map (·.onWorktree)) ==
                some
                  (VersionControlContract.lineHunks .discard VersionControlContract.tenLines
                    VersionControlContract.twoChanged) &&
              hunks.size == 2 &&
              fed 0 == some first.jobs.processes.fed &&
              fed 1 == some second.jobs.processes.fed)
            s!"{repr ((statusRecordOf opened).diffs)} {echoOf first}" },
    { name :=
        "criteria 9, 10 and 11 on the driver: next from the head row goes to the first heading; previous from a line goes to its hunk's header; parent from a hunk goes to its file, and from a file to its heading"
      run :=
        pure <|
          match statusDriver with
          | none => false
          | some driver =>
            let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
            let opened := settledAfter shown "C-v 7 C-v t"
            let row := rowOffset criterionStagedText
            cursorHeads (settledAfter shown "C-v 0 C-v j") == some #[row 1] &&
              cursorHeads (settledAfter opened "C-v 9 C-v p") == some #[row 8] &&
              cursorHeads (settledAfter opened "C-v 8 C-v o") == some #[row 7] &&
              cursorHeads (settledAfter opened "C-v 7 C-v o") == some #[row 5] &&
              cursorHeads (settledAfter opened "C-v 5 C-v o") == some #[row 5] },
    { name := "toggle on a hunk's line closes its hunk and puts the cursor on its header"
      run :=
        pure <|
          match statusDriver with
          | none => false
          | some driver =>
            let opened :=
              settledAfter (settledAfter (settledAfter driver "C-o a") "C-v s") "C-v 7 C-v t"
            let closed := settledAfter opened "C-v 9 C-v t"
            namedText closed statusBufferName ==
                some
                  ("r@main: on main\nUntracked files (1)\n  untracked.txt\nUnstaged changes (1)\n  modified: unstaged.txt\n" ++
                    "Staged changes (2)\n  renamed: new.txt (from old.txt)\n  modified: staged.txt\n@@ -1,1 +1,1 @@\n" ++
                    "Unmerged (1)\n  both modified: conflict.txt\n") &&
              cursorHeads closed == some #[rowOffset criterionStagedText 8] },
    { name :=
        "a diff that finishes after a newer read is dropped and holds no snapshot, and the newer read's diff is shown"
      run :=
        match statusDriverOf stagingRepository with
        | none => pure false
        | some driver =>
          let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
          let (asked, _) := fedTo shown (presses "C-v 2 C-v t")
          let fetched := finishNamed asked VersionControl.statusFetchJob
          let reread := finishNamed (fedTo fetched (presses "C-v r")).1 VersionControl.readJob
          let stale := finishNamed reread VersionControl.statusDiffJob
          let settled := settledOn stale []
          saw
            (fetched.pending.map (·.name) == #[VersionControl.statusDiffJob] &&
              (statusRecordOf stale).diffs.find? .unstaged "src/a.lean" == none &&
              namedText stale statusBufferName == some stagingClosedText &&
              liveSnapshots stale == liveSnapshots shown &&
              namedText settled statusBufferName == some stagingOpenText &&
              liveSnapshots settled == liveSnapshots shown)
            s!"{fetched.pending.map (·.name)} {stale.pending.map (·.name)} {repr (namedText stale statusBufferName)} {liveSnapshots stale} {liveSnapshots shown}" },
    { name :=
        "a working file the file model refuses to load, a binary one, is said in the echo area and its row stays closed"
      run :=
        match
          statusDriverOf
            { committed := #[("bin.txt", "a\n")], index := #[("bin.txt", .file "a\n")]
              worktree := #[("bin.txt", "a\u0000b\n")] } with
        | none => pure false
        | some driver =>
          let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
          let toggled := settledAfter shown "C-v 2 C-v t"
          saw
            (echoOf toggled == some s!"vc-status: bin.txt: {(FileError.binary 1).describe}" &&
              namedText toggled statusBufferName ==
                some "r@main: on main\nUnstaged changes (1)\n  modified: bin.txt\n" &&
              (statusRecordOf toggled).folds == #[] &&
              liveSnapshots toggled == liveSnapshots shown)
            s!"{echoOf toggled} {repr (namedText toggled statusBufferName)}" }]

end VersionControlTest
