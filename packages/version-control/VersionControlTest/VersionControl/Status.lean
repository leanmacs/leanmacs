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
import EvilApi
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
`statusBufferChecks`, `statusSectionChecks` and `statusVimKeyChecks`. The test driver's root,
`VersionControlTest/Model.lean`, runs them; its module doc says what each
shows.
-/

namespace VersionControlTest

open Editor
open Editor.Test

/-- The checks of the status buffer's pure view
(`VersionControl/Status.lean`, `StatusView`), on values the model
gives. -/
def statusViewChecks : List Check :=
  let files := VersionControlContract.criterionStatus.files
  let file (path : String) (state : VersionControl.FileState) : VersionControl.FileStatus :=
    { path, state }
  [{  name :=
        "a record with a head, folds, the hunks of two files as read to show and to discard, one of them a line with no line feed at its end, a follow, a generation, an upstream, the unpulled and unpushed commits, the remotes, the local branches with their upstreams and the stashes is the record its tree decodes to, at version 7; a local upstream not found too"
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
            follow :=
              some
                { view := 2
                  place :=
                    #[(.section .unstaged, 1), (.file .unstaged "src/a.lean", 0),
                      (.hunk .unstaged "src/a.lean" 1, 0)] }
            generation := 7
            recent :=
              #[{ id := "c2", parents := #["c1", "m"]
                  authored :=
                    { author := "Bé", time := 1767225600, subject := "two: \"quoted\"" } },
                { id := "c1", authored := { author := "a", time := 0, subject := "" } }]
            unborn := true
            upstream :=
              some
                { name := "origin/team/main", remote := some "origin", branch := "team/main"
                  divergence := some ⟨1, 2⟩ }
            unpulled :=
              #[{ id := "u1", parents := #["c2"],
                  authored := { author := "b", time := 1, subject := "up" } }]
            unpushed :=
              #[{ id := "c2", authored := { author := "a", time := 0, subject := "two" } }]
            remotes :=
              #[{ name := "origin", branches := #["feature/x", "main"] }, { name := "empty" }]
            branches :=
              #[{ name := "main", upstream := some ⟨"origin", "team/main"⟩ }, { name := "side" },
                { name := "topic", upstream := some ⟨".", "main"⟩ }]
            stashes :=
              #[{ id := "s2", message := "On main: two \"quoted\"" },
                { id := "s1", message := "WIP on (no branch): c1 é" }] }
        let local_ : VersionControl.Upstream := { name := "base", remote := none, branch := "base" }
        pure <|
          VersionControl.StatusRecord.decode? record.encode == some record &&
            VersionControl.StatusRecord.decode? { record with upstream := some local_ }.encode ==
              some { record with upstream := some local_ } &&
            VersionControl.statusStore.version == 7 &&
            VersionControl.StatusRecord.decode? ({} : VersionControl.StatusRecord).encode ==
              some {} },
    { name :=
        "a write order round-trips through its job arguments with every kind of write, a partial hunk whose last line has no line feed, and a place"
      run :=
        let hunk := VersionControl.LineHunk.make 1 2 "a\n" "b\nc\n" "B\n" "d\n"
        let ending := VersionControl.LineHunk.make 2 2 "b\n" "c" "C" ""
        let order : VersionControl.ApplyOrder :=
          { read := { root := "/r", git := "git", label := "r@main", view := ⟨1⟩, shows := false }
            requests :=
              #[.stage #["a.txt", "with space.txt"], .unstage #["n.txt", "o.txt"],
                .stageHunk "a.txt" hunk, .unstageHunk "b.txt" ending,
                .discard (.hunk "c.txt" ((ending.partial .discard #[0] #[0]).getD hunk)),
                .discard (.files #["d.txt"]), .discard (.untracked #[]), .status]
            place :=
              #[(.section .staged, 2), (.file .staged "a.txt", 1), (.hunk .staged "a.txt" 7, 3)] }
        pure <|
          VersionControl.ApplyOrder.ofArguments? order.arguments == some order &&
            VersionControl.ApplyOrder.ofArguments? (order.arguments ++ [.str "x"]) == none &&
            VersionControl.ApplyOrder.ofArguments?
                (VersionControl.ApplyOrder.arguments
                  { order with
                    requests := #[], place := #[] }) ==
              some
                { order with
                  requests := #[], place := #[] } },
    { name :=
        "a record is settled once every open file of a section that expands has its hunks read, and while one has not it is not; a closed file and an unmerged one never hold it back"
      run :=
        let open_ : VersionControl.StatusRecord :=
          { files := files,
            folds :=
              #[(.file .unstaged "unstaged.txt", true), (.file .unmerged "conflict.txt", true)] }
        pure <|
          !open_.settled && { open_ with diffs := #[((.unstaged, "unstaged.txt"), #[])] }.settled &&
            { open_ with folds := #[(.file .unmerged "conflict.txt", true)] }.settled &&
            ({ files := files } : VersionControl.StatusRecord).settled },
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
            !deleted #[] (file "d" (.conflicted .deletedByUs)) }]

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

/-- What the status buffer of the contract's first repository shows, every
section open and every file closed: the tree's text (`criterionText`), then
the Recent commits section of its one commit. -/
def criterionShown : String :=
  criterionText ++ headRecent

/-- What the status buffer of `stagingRepository` shows with `src/a.lean`
closed. -/
def stagingClosedText : String :=
  "r@main: on main\nUnstaged changes (1)\n  modified: src/a.lean\n" ++ headRecent

/-- The rows of `src/a.lean`'s two hunks in `stagingRepository`. -/
def stagingHunkRows : String :=
  "@@ -1,5 +1,5 @@\n 1\n-2\n+two\n 3\n 4\n 5\n@@ -6,5 +6,5 @@\n 6\n 7\n 8\n-9\n+nine\n 10\n"

/-- What the status buffer of `stagingRepository` shows with `src/a.lean`
open. -/
def stagingOpenText : String :=
  "r@main: on main\nUnstaged changes (1)\n  modified: src/a.lean\n" ++ stagingHunkRows ++ headRecent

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
    "  both modified: conflict.txt\n" ++
    headRecent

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
                  namedText shown statusBufferName == some criterionShown &&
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
              namedText toggled statusBufferName == some criterionShown &&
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
        "stage and unstage say so when the row's file has nothing to stage or nothing staged, and on the head row that there is no file there"
      run :=
        pure <|
          match statusDriver with
          | none => false
          | some driver =>
            let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
            let heading := settledAfter shown "C-v 0 C-v a"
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
                  ("r@main: on main\nUntracked files (1)\n  kept.txt\nUnstaged changes (1)\n  deleted: gone.txt\nStaged changes (1)\n  deleted: kept.txt\n" ++
                    headRecent) &&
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
              namedText refreshed statusBufferName == some criterionShown &&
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
              namedText toggled statusBufferName == some criterionShown },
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
              namedText refreshed statusBufferName == some criterionShown &&
              refreshed.loop.state.findBuffer statusBufferName ==
                shown.loop.state.findBuffer statusBufferName },
    { name :=
        "the mode vc-status fills refresh, activate and toggle with the status buffer's commands, has s, u, x, c, f, F, P, b, z, w, n, p, ^ and ? as its leader suffixes, and tunes evil-collection-magit's fourteen bare keys for the Vim scheme, none of which is, begins with or begins j, k, g g, g r, TAB, RET, n, p, ^, v or V, nor begins with SPC, with nothing wrong"
      run :=
        let kept := ["j", "k", "g g", "g r", "TAB", "RET", "n", "p", "^", "v", "V"].map keys
        let tunedKeys := (VersionControl.mode.tuned.flatMap (·.keys)).map fun (text, _) => keys text
        pure <|
          VersionControl.mode.tuned ==
              [{  scheme := EvilApi.schemeName
                  keys :=
                    [("s", VersionControl.stageName), ("u", VersionControl.unstageName),
                      ("x", VersionControl.discardName), ("c", VersionControl.commitTransientName),
                      ("f", VersionControl.fetchTransientName),
                      ("F", VersionControl.pullTransientName),
                      ("P", VersionControl.pushTransientName),
                      ("b", VersionControl.branchTransientName),
                      ("Z", VersionControl.stashTransientName), ("%", VersionControl.worktreesName),
                      ("?", VersionControl.dispatchName), ("C-j", VersionControl.nextName),
                      ("C-k", VersionControl.previousName),
                      ("g h", VersionControl.parentName)] }] &&
            tunedKeys.length == 14 &&
            tunedKeys.all
              (fun tuned =>
                !tuned.isEmpty && !(keys "SPC").isPrefixOf tuned &&
                  kept.all fun key => !tuned.isPrefixOf key && !key.isPrefixOf tuned) &&
            VersionControl.mode.name == "vc-status" &&
            VersionControl.mode.roles ==
              [(Role.refresh, VersionControl.refreshName),
                (Role.activate, VersionControl.visitName),
                (Role.toggle, VersionControl.toggleName)] &&
            VersionControl.mode.locals ==
              [("s", VersionControl.stageName), ("u", VersionControl.unstageName),
                ("x", VersionControl.discardName), ("c", VersionControl.commitTransientName),
                ("f", VersionControl.fetchTransientName), ("F", VersionControl.pullTransientName),
                ("P", VersionControl.pushTransientName), ("b", VersionControl.branchTransientName),
                ("z", VersionControl.stashTransientName), ("w", VersionControl.worktreesName),
                ("n", VersionControl.nextName), ("p", VersionControl.previousName),
                ("^", VersionControl.parentName), ("?", VersionControl.dispatchName)] &&
            VersionControl.mode.problems == [] },
    { name :=
        "the status buffer's spans, once a staged file is expanded, are the tree's spans of the record it shows, 20 of them: 8 whole rows (5 headings, a hunk header, a removed and an added line), the branch, 4 change kinds (unstaged, renamed, staged, unmerged), 6 paths (untracked, unstaged, the rename's path and origin, staged, unmerged) and the Recent commit's hash"
      run :=
        pure <|
          match statusDriver with
          | none => false
          | some driver =>
            let opened :=
              settledAfter (settledAfter (settledAfter driver "C-o a") "C-v s") "C-v 7 C-v t"
            let record := statusRecordOf opened
            let spans := (VersionControl.StatusTree.render (record.input "r@main")).spans
            let count (face : String) := (spans.filter (·.face == ⟨face⟩)).size
            namedText opened statusBufferName == some criterionStagedText &&
              spansOf opened statusBufferName == some spans &&
              spans.size == 20 &&
              count "vc-status.section" + count "diff.hunk-header" + count "diff.removed" +
                  count "diff.added" ==
                8 &&
              count "vc-status.branch" == 1 &&
              count "vc-status.change" == 4 &&
              count "vc-status.file" == 6 &&
              count "vc-status.hash" == 1 },
    { name :=
        "criterion 1 on the driver: stage on the Unstaged changes heading runs git add --all -- with each file of the section"
      run :=
        pure <|
          match statusDriverOf refreshRepository #[.stage #["b.txt", "src/a.lean"]] with
          | none => false
          | some driver =>
            let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
            let staged := settledAfter shown "C-v 3 C-v a"
            namedText shown statusBufferName ==
                some
                  ("r@main: on main\nUntracked files (1)\n  u.txt\nUnstaged changes (2)\n  modified: b.txt\n  modified: src/a.lean\n" ++
                    headRecent) &&
              gitStarted staged ==
                #[statusRead, gitRun #["add", "--all", "--", "b.txt", "src/a.lean"], statusRead] },
    { name :=
        "criterion 2 on the driver: stage on an open hunk's header feeds git apply --cached - the patch of exactly that hunk"
      run :=
        pure <|
          match statusDriverOf stagingRepository stagingWrites with
          | none => false
          | some driver =>
            let opened :=
              settledAfter (settledAfter (settledAfter driver "C-o a") "C-v s") "C-v 2 C-v t"
            let staged := settledAfter opened "C-v 3 C-v a"
            let first :=
              (VersionControlContract.lineHunks .stage VersionControlContract.tenLines
                  VersionControlContract.twoChanged)[0]?
            first.map
                (fun hunk =>
                  #[(gitApplyRun false,
                      (VersionControl.Git.patch "src/a.lean" hunk false).toUTF8)]) ==
              some staged.jobs.processes.fed },
    { name :=
        "criterion 3 on the driver: a selected run of rows over one removed and one added line feeds git apply --cached - the patch of that partial hunk"
      run :=
        pure <|
          match statusDriverOf twoByTwoRepository stagingWrites with
          | none => false
          | some driver =>
            let opened :=
              settledAfter (settledAfter (settledAfter driver "C-o a") "C-v s") "C-v 2 C-v t"
            let staged := settledAfter opened "C-w 6 7 C-v a"
            let part :=
              ((VersionControlContract.lineHunks .stage VersionControlContract.tenLines
                      VersionControlContract.twoByTwo)[0]?).bind
                (·.partial .stage #[1] #[0])
            namedText opened statusBufferName ==
                some
                  ("r@main: on main\nUnstaged changes (1)\n  modified: src/a.lean\n@@ -1,6 +1,6 @@\n 1\n-2\n-3\n+two\n+three\n 4\n 5\n 6\n" ++
                    headRecent) &&
              part.map
                  (fun hunk =>
                    #[(gitApplyRun false,
                        (VersionControl.Git.patch "src/a.lean" hunk false).toUTF8)]) ==
                some staged.jobs.processes.fed },
    { name :=
        "criterion 5 on the driver: discard on an unstaged hunk asks whether to discard it and starts no write; answered n it says nothing is discarded and runs only the reads; answered y it runs git apply --reverse fed that hunk's discard patch"
      run :=
        pure <|
          match statusDriverOf stagingRepository #[.discard (.hunk "" (.make 0 0 "" "" "" ""))] with
          | none => false
          | some driver =>
            let opened :=
              settledAfter (settledAfter (settledAfter driver "C-o a") "C-v s") "C-v 2 C-v t"
            let asked := settledAfter opened "C-v 3 C-v d"
            let declined := settledOn asked ([.commit "n"] ++ presses "C-v y")
            let accepted := settledOn asked ([.commit "y"] ++ presses "C-v y")
            let first :=
              (VersionControlContract.lineHunks .discard VersionControlContract.tenLines
                  VersionControlContract.twoChanged)[0]?
            asked.loop.state.prompt.map (·.label) ==
                some "Discard the hunk of src/a.lean? (y or n) " &&
              gitStarted asked == gitStarted opened &&
              echoOf declined == some "vc-status-discard: nothing discarded" &&
              gitStarted declined == gitStarted opened &&
              declined.jobs.processes.fed == #[] &&
              first.map
                  (fun hunk =>
                    #[(gitDiscardRun,
                        (VersionControl.Git.discardPatch "src/a.lean" hunk).toUTF8)]) ==
                some accepted.jobs.processes.fed &&
              ((gitStarted accepted).filter (· == statusRead)).size ==
                ((gitStarted opened).filter (· == statusRead)).size + 1 },
    { name :=
        "criterion 6 on the driver: a confirmed discard on the Unstaged changes heading runs git checkout-index --force -- with every file of the section, after the question"
      run :=
        pure <|
          match statusDriverOf refreshRepository #[.discard (.files #["b.txt", "src/a.lean"])] with
          | none => false
          | some driver =>
            let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
            let asked := settledAfter shown "C-v 3 C-v d"
            let accepted := settledOn asked ([.commit "yes"] ++ presses "C-v y")
            asked.loop.state.prompt.map (·.label) ==
                some "Discard the 2 files of Unstaged changes? (y or n) " &&
              gitStarted asked == #[statusRead] &&
              gitStarted accepted ==
                #[statusRead, gitRun #["checkout-index", "--force", "--", "b.txt", "src/a.lean"],
                  statusRead] },
    { name :=
        "a confirmed discard on a staged hunk whose unstage git does and whose discard git refuses says the refusal, takes the follow, reads the status again after both writes, and shows the change unstaged"
      run :=
        let staged : VersionControl.Model.Repository :=
          { committed := #[("src/a.lean", VersionControlContract.tenLines)]
            index := #[("src/a.lean", .file VersionControlContract.secondChanged)]
            worktree := #[("src/a.lean", VersionControlContract.secondChanged)] }
        let unstaged : VersionControl.Model.Repository :=
          { staged with index := #[("src/a.lean", .file VersionControlContract.tenLines)] }
        match statusDriverOf staged #[.unstageHunk "" (.make 0 0 "" "" "" "")] with
        | none => pure false
        | some driver =>
          let opened :=
            settledAfter (settledAfter (settledAfter driver "C-o a") "C-v s") "C-v 2 C-v t"
          let refusing :=
            withScript
              (withScript opened
                { command := statusRead,
                  reply := VersionControl.Model.Repository.ran unstaged.porcelain })
              { command := gitDiscardRun
                reply :=
                  .ok {
                      exit := .code 1, stdout := .empty
                      stderr :=
                        "error: patch failed: src/a.lean:1\nerror: src/a.lean: patch does not apply\n".toUTF8 } }
          let asked := settledAfter refusing "C-v 3 C-v d"
          let written :=
            finishNamed (fedTo asked ([.commit "y"] ++ presses "C-v y")).1 VersionControl.applyJob
          let accepted := settledOn written []
          let started := gitStarted accepted
          saw
            (namedText opened statusBufferName ==
                some
                  ("r@main: on main\nStaged changes (1)\n  modified: src/a.lean\n@@ -1,5 +1,5 @@\n 1\n-2\n+two\n 3\n 4\n 5\n" ++
                    headRecent) &&
              asked.loop.state.prompt.map (·.label) ==
                some "Discard the hunk of src/a.lean? (y or n) " &&
              written.pending.map (·.name) == #[VersionControl.readJob] &&
              (statusRecordOf written).follow.isSome &&
              echoOf accepted ==
                some "vc-status: exited with status 1: error: patch failed: src/a.lean:1" &&
              started.extract (started.size - 3) started.size ==
                #[gitApplyRun true, gitDiscardRun, statusRead] &&
              namedText accepted statusBufferName ==
                some
                  ("r@main: on main\nUnstaged changes (1)\n  modified: src/a.lean\n" ++ headRecent))
            s!"{repr (namedText accepted statusBufferName)} {echoOf accepted} {repr started}" },
    { name :=
        "a status buffer redrawn by a fold toggle and again after a stage reports itself unmodified: a redraw is not an edit the user made"
      run :=
        match statusDriverOf stagingRepository stagingWrites with
        | none => pure false
        | some driver =>
          let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
          let opened := settledAfter shown "C-v 2 C-v t"
          let staged := settledAfter opened "C-v 3 C-v a"
          let modified (d : TestDriver) : Option Bool :=
            (d.loop.state.findBuffer statusBufferName).bind fun id =>
              (d.loop.state.buffer? id).map (·.isModified)
          saw
            (namedText shown statusBufferName == some stagingClosedText &&
              namedText opened statusBufferName == some stagingOpenText &&
              (gitStarted staged).contains (gitApplyRun false) &&
              modified shown == some false &&
              modified opened == some false &&
              modified staged == some false)
            s!"{modified shown} {modified opened} {modified staged} {repr (gitStarted staged)}" }]

/-- The file sections of `stagedFirstSettledText`, before its Recent commits
section. -/
def stagedFirstSettledFiles : String :=
  "r@main: on main\nUnstaged changes (1)\n  modified: src/a.lean\n@@ -6,5 +6,5 @@\n 6\n 7\n 8\n-9\n+nine\n 10\nStaged changes (1)\n  modified: src/a.lean\n"

/-- What the status buffer of `stagingRepository` shows once the first of
`src/a.lean`'s two hunks is staged and the status read again, before the
diff of the file's remaining hunk is read. -/
def stagedFirstText : String :=
  ("r@main: on main\nUnstaged changes (1)\n  modified: src/a.lean\nStaged changes (1)\n  modified: src/a.lean\n" ++
    headRecent)

/-- What the status buffer of `stagingRepository` shows once the first of
`src/a.lean`'s two hunks is staged and the record is settled: the remaining
hunk under the file. -/
def stagedFirstSettledText : String :=
  stagedFirstSettledFiles ++ headRecent

/-- The status buffer of `stagingRepository` with `src/a.lean` open, once
`C-v 3 C-v a` has staged the first of its two hunks and the write and the
status read after it have finished, the record holding the follow and the
fetch of the file's diff that read started still in flight: git's status
read, the index's revision of the file and its blob answer as the index
does with that hunk staged. -/
def stagedFirstHunk : Option TestDriver := do
  let driver ← statusDriverOf stagingRepository stagingWrites
  let opened := settledAfter (settledAfter (settledAfter driver "C-o a") "C-v s") "C-v 2 C-v t"
  let after : VersionControl.Model.Repository :=
    { stagingRepository with
      index := #[("src/a.lean", .file VersionControlContract.secondChanged)] }
  let id := VersionControl.Model.blobId VersionControlContract.secondChanged
  let rescripted :=
    withScript
      (withScript
        (withScript opened
          { command := gitRun VersionControl.Git.statusArguments,
            reply := VersionControl.Model.Repository.ran after.porcelain })
        { command := gitRun (VersionControl.Git.revisionArguments "" "src/a.lean")
          reply := VersionControl.Model.Repository.ran s!"{id}\n".toUTF8 })
      { command := gitRun (VersionControl.Git.blobArguments id)
        reply := VersionControl.Model.Repository.ran VersionControlContract.secondChanged.toUTF8 }
  let (asked, _) := fedTo rescripted (presses "C-v 3 C-v a")
  return finishNamed (finishNamed asked VersionControl.applyJob) VersionControl.readJob

/-- The jobs of the status buffer checks (`statusJobs`), but a diff the
diff service refuses: the diff job finishes with `statusDiffed` handed the
refusal, its snapshots released by it. -/
def refusingDiffJobs (name : String) : Option (List Argument → Work) :=
  if name == VersionControl.statusDiffJob then
    some fun arguments _ => do
      let some order :=
        VersionControl.SnapshotsOrder.ofArguments? arguments | throw "not a diff order"
      return VersionControl.statusDiffed order (.error (.failed "refused"))
  else statusJobs name

/-- The id of the commit `number` of `recentRepository`: `commit` and its
number in two digits. -/
def recentId (number : Nat) : String :=
  if number < 10 then s!"commit0{number}" else s!"commit{number}"

/-- A linear repository of twelve commits: `commit01` to `commit11`, each
holding `a.txt` as its number, then `HEAD`, holding it as `12`. -/
def recentRepository : VersionControl.Model.Repository :=
  { VersionControlContract.clean
      #[("a.txt", "12\n")] with
    commits :=
      (Array.range 11).map fun index =>
        let number := index + 1
        (recentId number,
          { parents := if number == 1 then #[] else #[recentId (number - 1)]
            files := #[("a.txt", s!"{number}\n")] })
    parents := #[recentId 11] }

/-- An unborn repository with `a.txt` staged. -/
def unbornRepository : VersionControl.Model.Repository :=
  { index := #[("a.txt", .file "a\n")], worktree := #[("a.txt", "a\n")] }

/-- A commit of the upstream checks' repositories over `parent`, holding
`files`, its subject `subject`. -/
def upstreamCommit (parent subject : String) (files : Array (String × String)) :
    VersionControl.Model.Commit :=
  { parents := #[parent], files, authored := { VersionControl.Model.fixedAuthored with subject } }

/-- A repository whose `main` has the upstream `main` of `origin`, fetched,
two commits behind it: `HEAD` is `head`, holding `a.txt`, changed in the
working tree; `origin`'s `main` is `two0000000` (`two`) over `one0000000`
(`one`) over `head`. -/
def behindTwoRepository : VersionControl.Model.Repository :=
  {
    VersionControlContract.writing (VersionControlContract.clean #[("a.txt", "a\n")]) "a.txt"
      "changed\n" with
    commits :=
      #[("one0000000", upstreamCommit "head" "one" #[("a.txt", "a\n"), ("one.txt", "1\n")]),
        ("two0000000",
          upstreamCommit "one0000000" "two"
            #[("a.txt", "a\n"), ("one.txt", "1\n"), ("two.txt", "2\n")])]
    remotes := #[("origin", "r")], served := #[("r", #[("main", "two0000000")])]
    tracking := #[("origin/main", "two0000000")], upstreams := #[("main", "origin", "main")] }

/-- The checks of the Recent commits section (`VersionControl/Status.lean`,
"The recent read"), on the loop's driver over the editor's models, the job
model and the model of a repository in `/r`. -/
def recentSectionChecks : List Check :=
  [{  name :=
        "criterion: the Recent commits section lists the last 10 commits of HEAD, newest first, and the two oldest of twelve appear nowhere"
      run :=
        match reviewDriverOf recentRepository with
        | none => pure false
        | some driver =>
          let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
          let rows :=
            String.join
              ((#["head"] ++ (Array.range 9).map fun index => recentId (11 - index)).toList.map
                fun id => s!"  {id} {id}\n")
          let text := (namedText shown statusBufferName).getD ""
          saw
            (text == "r@main: on main\nno changes\nRecent commits\n" ++ rows &&
              (text.splitOn (recentId 2)).length == 1 &&
              (text.splitOn (recentId 1)).length == 1 &&
              (statusRecordOf shown).recent.size == 10 &&
              !(statusRecordOf shown).unborn)
            s!"{repr text}" },
    { name :=
        "criterion: activating a commit row of the Recent commits section opens that commit's change in a review buffer, not HEAD's"
      run :=
        match reviewDriverOf recentRepository with
        | none => pure false
        | some driver =>
          let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
          let visited := settledAfter shown "C-r 4 C-v v"
          let focused := showingFocused visited
          let scope :=
            focused.bind fun shown =>
              (VersionControl.reviewRecordOf visited.loop.state shown.id).map (·.scope)
          saw
            (focused.map (·.buffer.name) == some s!"*vc-review: r@main {recentId 11}*" &&
              scope == some (.commit (recentId 11)))
            s!"{repr (focused.map (·.buffer.name))} {echoOf visited}" },
    { name :=
        "criterion: the status buffer of an unborn branch draws no Recent commits section and says nothing, and its record says unborn"
      run :=
        match statusDriverOf unbornRepository with
        | none => pure false
        | some driver =>
          let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
          saw
            (namedText shown statusBufferName ==
                some "r@main: on main\nStaged changes (1)\n  added: a.txt\n" &&
              (echoOf shown).all (·.isEmpty) &&
              (statusRecordOf shown).unborn &&
              (statusRecordOf shown).recent.isEmpty)
            s!"{repr (namedText shown statusBufferName)} {echoOf shown}" },
    { name :=
        "a recent read refused otherwise than as an unborn HEAD is said, draws no Recent commits section, and the record does not say unborn"
      run :=
        let reads : String → System.FilePath → VersionControl.Handler := fun _ _ => fun
          | .log .. => pure (.error (.couldNotRun (.notFound "git")))
          | request => VersionControl.Model.readHandler recentRepository request
        match statusDriverOf recentRepository (reads := reads) with
        | none => pure false
        | some driver =>
          let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
          saw
            (echoOf shown ==
                some
                  s!"vc-status: {(VersionControl.Error.couldNotRun (.notFound "git")).describe}" &&
              namedText shown statusBufferName == some "r@main: on main\nno changes\n" &&
              !(statusRecordOf shown).unborn)
            s!"{repr (namedText shown statusBufferName)} {echoOf shown}" },
    { name :=
        "the recent read keeps the local branches and the remotes from one branches read: a remotes read that would be refused is never asked"
      run :=
        let repository :=
          { behindTwoRepository with
            branches := #[("topic", "head")],
            upstreams := behindTwoRepository.upstreams.push ("topic", ".", "main") }
        let reads : String → System.FilePath → VersionControl.Handler := fun _ _ => fun
          | .remotes => pure (.error (.couldNotRun (.notFound "git")))
          | request => VersionControl.Model.readHandler repository request
        match statusDriverOf repository (reads := reads) with
        | none => pure false
        | some driver =>
          let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
          let record := statusRecordOf shown
          saw
            (record.branches ==
                #[{ name := "main", upstream := some ⟨"origin", "main"⟩ },
                  { name := "topic", upstream := some ⟨".", "main"⟩ }] &&
              record.remotes == #[{ name := "origin", branches := #["main"] }] &&
              (echoOf shown).all (·.isEmpty))
            s!"{repr record.branches} {repr record.remotes} {echoOf shown}" },
    { name := "a branches read refused is said, and keeps no branches and no remotes"
      run :=
        let reads : String → System.FilePath → VersionControl.Handler := fun _ _ => fun
          | .branches => pure (.error (.couldNotRun (.notFound "git")))
          | request => VersionControl.Model.readHandler behindTwoRepository request
        match statusDriverOf behindTwoRepository (reads := reads) with
        | none => pure false
        | some driver =>
          let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
          let record := statusRecordOf shown
          saw
            (echoOf shown ==
                some
                  s!"vc-status: {(VersionControl.Error.couldNotRun (.notFound "git")).describe}" &&
              record.branches.isEmpty &&
              record.remotes.isEmpty)
            s!"{repr record.branches} {echoOf shown}" }]

/-- `behindTwoRepository` with a commit of its own, so one ahead of its
upstream and two behind: `HEAD` is `local0000` (`local`) over `head`. -/
def divergedTwoRepository : VersionControl.Model.Repository :=
  { behindTwoRepository with
    commits := #[("head", { files := #[("a.txt", "a\n")] })] ++ behindTwoRepository.commits
    parents := #["head"], headId := "local0000"
    headAuthored := { VersionControl.Model.fixedAuthored with subject := "local" } }

/-- The checks of the upstream's head row and the Unpulled and Unpushed
sections (`VersionControl/Status.lean`, "The recent read"), on the loop's
driver over the editor's models, the job model, whose git prints the
upstream's headers, and the model of a repository in `/r`, whose reads give
the ranges and the remotes. -/
def upstreamSectionChecks : List Check :=
  let shownOf (repository : VersionControl.Model.Repository) :=
    (statusDriverOf repository).map fun driver => settledAfter (settledAfter driver "C-o a") "C-v s"
  [{  name :=
        "criterion 2: a branch two commits behind its fetched upstream shows those commits in an Unpulled section, newest first, after the file sections and before Recent commits, HEAD's own commit not among them and no Unpushed section; the remotes are read"
      run :=
        match shownOf behindTwoRepository with
        | none => pure false
        | some shown =>
          let text := (namedText shown statusBufferName).getD ""
          saw
            (text ==
                "r@main: on main\nUpstream: origin/main, ahead 0, behind 2\n" ++
                  "Unstaged changes (1)\n  modified: a.txt\n" ++
                  "Unpulled from origin/main (2)\n  two00000 two\n  one00000 one\n" ++
                  headRecent &&
              (statusRecordOf shown).remotes == #[{ name := "origin", branches := #["main"] }] &&
              (statusRecordOf shown).unpushed.isEmpty)
            s!"{repr text}" },
    { name := "with no upstream there is no upstream row and no Unpulled section"
      run :=
        match shownOf { behindTwoRepository with upstreams := #[] } with
        | none => pure false
        | some shown =>
          let text := (namedText shown statusBufferName).getD ""
          saw (text == "r@main: on main\nUnstaged changes (1)\n  modified: a.txt\n" ++ headRecent)
            s!"{repr text}" },
    { name :=
        "criterion 10: the head lines show the branch, then its upstream with the ahead and behind counts; a commit of its own is in an Unpushed section"
      run :=
        match shownOf divergedTwoRepository with
        | none => pure false
        | some shown =>
          let text := (namedText shown statusBufferName).getD ""
          saw
            (text.startsWith "r@main: on main\nUpstream: origin/main, ahead 1, behind 2\n" &&
              (text.splitOn
                    "Unpushed to origin/main (1)\n  local000 local\nRecent commits\n").length ==
                2 &&
              (text.splitOn "Unpulled from origin/main (2)\n").length == 2)
            s!"{repr text}" },
    { name := "an upstream whose branch is not fetched shows as not found, and no range is drawn"
      run :=
        match shownOf { divergedTwoRepository with tracking := #[] } with
        | none => pure false
        | some shown =>
          let text := (namedText shown statusBufferName).getD ""
          saw
            (text.startsWith "r@main: on main\nUpstream: origin/main, not found\nUnstaged" &&
              (text.splitOn "Unpu").length == 1 &&
              (statusRecordOf shown).unpulled.isEmpty)
            s!"{repr text}" },
    { name :=
        "a range the recent read is refused is said and leaves its section empty, the other drawn"
      run :=
        let reads : String → System.FilePath → VersionControl.Handler := fun _ _ => fun
          | .logRange "HEAD" .. => pure (.error (.couldNotRun (.notFound "git")))
          | request => VersionControl.Model.readHandler divergedTwoRepository request
        match statusDriverOf divergedTwoRepository (reads := reads) with
        | none => pure false
        | some driver =>
          let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
          let text := (namedText shown statusBufferName).getD ""
          saw
            (echoOf shown ==
                some
                  s!"vc-status: {(VersionControl.Error.couldNotRun (.notFound "git")).describe}" &&
              (text.splitOn "Unpulled").length == 1 &&
              (text.splitOn "Unpushed to origin/main (1)").length == 2)
            s!"{repr text} {echoOf shown}" }]

/-- The checks of the status buffer's sections, folds, diffs and motions
(`VersionControl/Status.lean`, over `VersionControl/StatusTree.lean`), on
the loop's driver over the editor's models, the job model, the model of
files and the model of a repository in `/r`, whose diffs are the
model's. -/
def statusSectionChecks : List Check :=
  let statusRead := gitRun VersionControl.Git.statusArguments
  [{      name :=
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
                  namedText closed statusBufferName == some criterionShown &&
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
              let revision (path : String) :=
                gitRun (VersionControl.Git.revisionArguments "HEAD" path)
              saw
                ((statusRecordOf opened).diffs.find? .staged "new.txt" == some #[] &&
                  (statusRecordOf opened).folds == #[(.file .staged "new.txt", true)] &&
                  namedText opened statusBufferName == some criterionShown &&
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
                    some
                      ("r@main: on main\nUnstaged changes (1)\n  deleted: gone.txt\n" ++
                        headRecent) &&
                  namedText opened statusBufferName ==
                    some
                      ("r@main: on main\nUnstaged changes (1)\n  deleted: gone.txt\n@@ -1,2 +0,0 @@\n-a\n-b\n" ++
                        headRecent) &&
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
                namedText toggled statusBufferName == some criterionShown &&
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
                      ("r@main: on main\nUntracked files (1)\n  untracked.txt\nUnstaged changes (1)\n  modified: unstaged.txt\nStaged changes (2)\nUnmerged (1)\n  both modified: conflict.txt\n" ++
                        headRecent) &&
                  namedText again statusBufferName == some criterionShown },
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
                    #[("b.txt", .file "b2\n"),
                      ("src/a.lean", .file VersionControlContract.tenLines)] }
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
                        "Staged changes (1)\n  modified: b.txt\n" ++
                        headRecent) &&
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
                (((statusRecordOf opened).diffs.find? .unstaged "src/a.lean").map
                      (·.map (·.hunk)) ==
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
                        "Unmerged (1)\n  both modified: conflict.txt\n" ++
                        headRecent) &&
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
                    some
                      ("r@main: on main\nUnstaged changes (1)\n  modified: bin.txt\n" ++
                        headRecent) &&
                  (statusRecordOf toggled).folds == #[] &&
                  liveSnapshots toggled == liveSnapshots shown)
                s!"{echoOf toggled} {repr (namedText toggled statusBufferName)}" },
        { name :=
            "criterion 12 on the driver: after a stage whose read still lists the cursor's file, with an untracked file added above it, the cursor is on that file's new row, and the record keeps no follow"
          run :=
            match statusDriverOf refreshRepository #[.stage #["src/a.lean"]] with
            | none => pure false
            | some driver =>
              let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
              let grown := VersionControlContract.writing refreshRepository "a-new.txt" "n\n"
              let rescripted :=
                withScript shown
                  { command := statusRead,
                    reply := VersionControl.Model.Repository.ran grown.porcelain }
              let staged := settledAfter rescripted "C-v 5 C-v a"
              let text :=
                ("r@main: on main\nUntracked files (2)\n  a-new.txt\n  u.txt\nUnstaged changes (2)\n  modified: b.txt\n  modified: src/a.lean\n" ++
                  headRecent)
              saw
                (namedText staged statusBufferName == some text &&
                  (gitStarted staged).contains (gitRun #["add", "--all", "--", "src/a.lean"]) &&
                  cursorHeads staged == some #[rowOffset text 6] &&
                  (statusRecordOf staged).follow == none)
                s!"{repr (namedText staged statusBufferName)} {repr (cursorHeads staged)} {echoOf staged}" },
        { name :=
            "a diff of the read before a stage that finishes after the write and before the status read again is dropped: the follow waits for that read, and the cursor ends on the staged file's new row"
          run :=
            match statusDriverOf refreshRepository #[.stage #["src/a.lean"]] with
            | none => pure false
            | some driver =>
              let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
              let grown := VersionControlContract.writing refreshRepository "a-new.txt" "n\n"
              let rescripted :=
                withScript shown
                  { command := statusRead,
                    reply := VersionControl.Model.Repository.ran grown.porcelain }
              let (opening, _) := fedTo rescripted (presses "C-v 4 C-v t")
              let fetched := finishNamed opening VersionControl.statusFetchJob
              let (asked, _) := fedTo fetched (presses "C-v 5 C-v a")
              let written := finishNamed asked VersionControl.applyJob
              let stale := finishNamed written VersionControl.statusDiffJob
              let reread := finishNamed stale VersionControl.readJob
              let settled := settledOn reread []
              let text :=
                ("r@main: on main\nUntracked files (2)\n  a-new.txt\n  u.txt\nUnstaged changes (2)\n  modified: b.txt\n@@ -1,1 +1,1 @@\n-b\n+b2\n  modified: src/a.lean\n" ++
                  headRecent)
              saw
                (fetched.pending.map (·.name) == #[VersionControl.statusDiffJob] &&
                  written.pending.map (·.name) ==
                    #[VersionControl.statusDiffJob, VersionControl.readJob] &&
                  (statusRecordOf stale).follow.isSome &&
                  (statusRecordOf stale).diffs.find? .unstaged "b.txt" == none &&
                  liveSnapshots stale == liveSnapshots shown &&
                  namedText settled statusBufferName == some text &&
                  cursorHeads settled == some #[rowOffset text 9] &&
                  (statusRecordOf settled).follow == none)
                s!"{repr (namedText settled statusBufferName)} {repr (cursorHeads settled)} {repr (statusRecordOf stale).follow} {written.pending.map (·.name)}" },
        { name :=
            "criterion 13 on the driver: after staging the first of two open hunks, the cursor rests on the file while its diff is read again, and once that is settled on the remaining hunk's header, not the file's row and not row 0"
          run :=
            match stagedFirstHunk with
            | none => pure false
            | some reread =>
              let settled := settledOn reread []
              let text := stagedFirstSettledText
              saw
                (namedText reread statusBufferName == some stagedFirstText &&
                  cursorHeads reread == some #[rowOffset stagedFirstText 2] &&
                  (statusRecordOf reread).follow.isSome &&
                  namedText settled statusBufferName == some text &&
                  cursorHeads settled == some #[rowOffset text 3] &&
                  (statusRecordOf settled).follow == none)
                s!"{repr (namedText settled statusBufferName)} {repr (cursorHeads reread)} {repr (cursorHeads settled)} {echoOf settled}" },
        { name :=
            "a motion while the diff after a stage is still read clears the follow: parent from the file puts the cursor on its heading, and the late diff leaves it there, not on the remaining hunk"
          run :=
            match stagedFirstHunk with
            | none => pure false
            | some reread =>
              let (moved, _) := fedTo reread (presses "C-v o")
              let settled := settledOn moved []
              saw
                (cursorHeads moved == some #[rowOffset stagedFirstText 1] &&
                  (statusRecordOf moved).follow == none &&
                  namedText settled statusBufferName == some stagedFirstSettledText &&
                  cursorHeads settled == some #[rowOffset stagedFirstSettledText 1] &&
                  (statusRecordOf settled).follow == none)
                s!"{repr (cursorHeads moved)} {repr (cursorHeads settled)} {repr (statusRecordOf moved).follow}" },
        { name :=
            "a toggle while the diff after a stage is still read clears the follow: opening the staged file keeps the cursor's row, and the late diffs do not pull it to the remaining hunk"
          run :=
            match stagedFirstHunk with
            | none => pure false
            | some reread =>
              let (toggled, _) := fedTo reread (presses "C-v 4 C-v t")
              let settled := settledOn toggled []
              saw
                ((statusRecordOf toggled).follow == none &&
                  (namedText settled statusBufferName).map (·.startsWith stagedFirstSettledFiles) ==
                    some true &&
                  cursorHeads settled == some #[rowOffset stagedFirstSettledText 4] &&
                  (statusRecordOf settled).follow == none)
                s!"{repr (namedText settled statusBufferName)} {repr (cursorHeads settled)} {repr (statusRecordOf toggled).follow}" },
        { name :=
            "a diff the service refuses after a stage is said, clears the follow and holds no snapshot"
          run :=
            match stagedFirstHunk with
            | none => pure false
            | some reread =>
              let settled := settledOn { reread with registered := refusingDiffJobs } []
              saw
                (echoOf settled ==
                    some s!"vc-status: src/a.lean: {(DiffError.failed "refused").describe}" &&
                  (statusRecordOf settled).follow == none &&
                  liveSnapshots settled == liveSnapshots reread)
                s!"{echoOf settled} {repr (statusRecordOf settled).follow} {liveSnapshots settled} {liveSnapshots reread}" },
        { name :=
            "a status read git refuses after a stage is said, clears the follow, and leaves the buffer's text as it was"
          run :=
            match statusDriver with
            | none => pure false
            | some driver =>
              let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
              let refusing :=
                withScript shown
                  { command := statusRead
                    reply :=
                      .ok {
                          exit := .code 128, stdout := .empty
                          stderr := "fatal: not a git repository\n".toUTF8 } }
              let staged := settledAfter refusing "C-v 4 C-v a"
              saw
                (echoOf staged ==
                    some "vc-status: exited with status 128: fatal: not a git repository" &&
                  (gitStarted staged).contains (gitRun #["add", "--all", "--", "unstaged.txt"]) &&
                  (statusRecordOf staged).follow == none &&
                  namedText staged statusBufferName == some criterionShown)
                s!"{echoOf staged} {repr (statusRecordOf staged).follow} {repr (gitStarted staged)}" }] ++
      recentSectionChecks ++ upstreamSectionChecks

/-- The Stashes section as `stashedRepository` draws it: its heading and its
two stashes, newest first. -/
def stashesBlock : String :=
  "Stashes (2)\n  stash@{0} On main: two\n  stash@{1} On main: one\n"

/-- The checks of the Stashes section (`VersionControl/Status.lean`, "The
recent read"; `VersionControl/StatusTree.lean`, "The tree"), on the loop's
driver over the editor's models, the job model and the model of a
repository in `/r`. -/
def stashSectionChecks : List Check :=
  [{  name :=
        "criterion 2: the status buffer shows a Stashes section listing each stash, newest first, after the last file section and before the commit sections, and the record keeps both, in that order"
      run :=
        match statusDriverOf stashedRepository with
        | none => pure false
        | some driver =>
          let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
          let text := (namedText shown statusBufferName).getD ""
          match text.splitOn stashesBlock with
          | [above, below] =>
            saw
              (above.endsWith "Staged changes (1)\n  added: a.txt\n" &&
                below.startsWith "Unpushed to origin/main (1)\n" &&
                below.contains "Recent commits\n" &&
                (statusRecordOf shown).stashes == stashedRepository.stashes &&
                stashedRepository.stashes.map (·.message) == #["On main: two", "On main: one"])
              s!"{repr text}"
          | _ => saw false s!"{repr text}" },
    { name := "a repository with no stash draws no Stashes heading, and its record keeps none"
      run :=
        match statusDriverOf remoteRepository with
        | none => pure false
        | some driver =>
          let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
          let text := (namedText shown statusBufferName).getD ""
          saw (!text.contains "Stashes" && (statusRecordOf shown).stashes.isEmpty)
            s!"{repr text}" },
    { name := "a stashes read refused is said, draws no Stashes section, and keeps the other reads"
      run :=
        let reads : String → System.FilePath → VersionControl.Handler := fun _ _ => fun
          | .stashes => pure (.error (.couldNotRun (.notFound "git")))
          | request => VersionControl.Model.readHandler stashedRepository request
        match statusDriverOf stashedRepository (reads := reads) with
        | none => pure false
        | some driver =>
          let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
          let text := (namedText shown statusBufferName).getD ""
          saw
            (echoOf shown ==
                some
                  s!"vc-status: {(VersionControl.Error.couldNotRun (.notFound "git")).describe}" &&
              !text.contains "Stashes" &&
              text.contains "Recent commits\n" &&
              (statusRecordOf shown).stashes.isEmpty)
            s!"{repr text} {echoOf shown}" },
    { name :=
        "criterion 8: activating a stash row opens its change in a review buffer: the stash's commit against the commit it was made on, s.txt alone, not HEAD's commit's src/a.lean"
      run :=
        match reviewDriverOf stashedRepository with
        | none => pure false
        | some driver =>
          let shown := settledAfter (settledAfter driver "C-o a") "C-v s"
          let text := (namedText shown statusBufferName).getD ""
          let id0 := (stashedRepository.stashes[0]?.map (·.id)).getD ""
          match rowOf text "  stash@{0} On main: two" with
          | none => saw false s!"{repr text}"
          | some row =>
            let visited := settledAfter shown s!"C-r {row} C-v v"
            let focused := showingFocused visited
            let record :=
              focused.bind fun shown => VersionControl.reviewRecordOf visited.loop.state shown.id
            let paths := (record.map fun record => record.hunks.map (·.path)).getD #[]
            saw
              (focused.map (·.buffer.name) ==
                  some s!"*vc-review: r@main {VersionControl.shortId id0}*" &&
                record.map (·.scope) == some (.commit id0) &&
                !paths.isEmpty &&
                paths.all (· == "s.txt") &&
                !paths.contains "src/a.lean")
              s!"{repr (focused.map (·.buffer.name))} {repr paths} {echoOf visited}" }]

/-- The test scheme under the Vim scheme's name (`EvilApi.schemeName`): the
stand-in the status buffer's Vim key checks run under, so the mode's
keymaps bind the keys it tunes for Vim, as keys of the test scheme. Its
`refresh` role is on `g r`, where the Vim scheme puts it, so the role's key
shares its prefix `g` with the tuned `g h` as it does under Vim; its other
roles are the test scheme's. How the real Vim scheme treats a mode's tuned
key is evil's checks'. -/
def vimNamed : InputScheme :=
  { TestScheme.scheme with
    name := EvilApi.schemeName
    roles :=
      TestScheme.roles.map fun (role, held) =>
        (role, if role == Role.refresh then Editor.Test.keys "g r" else held) }

/-- The keys of the status buffer checks with the mode's keymaps made for
`vimNamed` (`statusKeysFor`). -/
def statusVimKeys : Loop.Keys TestScheme.scheme :=
  statusKeysFor vimNamed

/-- The stand-in for the Vim scheme's own keys that `vc-status` keeps
(`VersionControl/Status.lean`, "The mode": `j`, `k`, `n`, `p`, `^`, `g g`,
`v` and `V` stay Vim's), which the test scheme has none of: `j` and `k`
move the cursor to the start of the next and the previous row (`row-down`,
`row-up`), `g g` to the first row (`to-row` 0), and `n`, `p`, `^`, `v` and
`V` each yield an invocation of their own (`vim-own <key>`), which no
command runs. It sits behind the mode's keymaps in the same walk, as the
Vim scheme's own keymaps sit behind a mode's, so a tuned key bound to the
same keys takes them from it; a tuned key that begins with one of them, or
one that one of them begins, is the mode's record check's to refuse. -/
def vimOwnBindings : List (String × Invocation) :=
  [("j", invoke "row-down"), ("k", invoke "row-up"),
      ("g g", { command := "to-row", arguments := [.nat 0] })] ++
    ["n", "p", "^", "v", "V"].map fun key => (key, invoke s!"vim-own {key}")

/-- The stand-in commands `row-down` (`down`) and `row-up`: the cursor of
the window to the start of the row after, or before, its row; on the first
row `row-up` leaves it there. -/
def rowStep (down : Bool) : Dispatched := fun call => do
  let selection ← call.target.selection
  let text := call.target.buffer.text
  let head := ((selection.ranges[selection.primary]?).map (·.head)).getD 0
  let row := (← text.pointOf head).row
  let offset ← text.offsetOf ⟨if down then row + 1 else row - 1, 0⟩
  discard <| call.target.window.id.select { ranges := #[⟨offset, offset⟩] }
  return none

/-- `statusVimKeys` with the stand-in for the Vim scheme's own keys
(`vimOwnBindings`) behind every other keymap, and its commands. -/
def statusVimOwnKeys : Loop.Keys TestScheme.scheme :=
  { statusVimKeys with
    maps := fun state view =>
      let own : Keymap TestScheme.scheme.Binding :=
        Keymap.ofList (vimOwnBindings.map fun (text, invocation) => (keys text, invocation))
      statusVimKeys.maps state view ++ [own]
    command? := fun name =>
      if name == "row-down" then some (rowStep true)
      else if name == "row-up" then some (rowStep false) else statusVimKeys.command? name }

/-- The status buffer's keys the mode tunes for the Vim scheme, each with
the command it runs. -/
def statusVimTable : List (String × String) :=
  [("s", VersionControl.stageName), ("u", VersionControl.unstageName),
    ("x", VersionControl.discardName), ("c", VersionControl.commitTransientName),
    ("f", VersionControl.fetchTransientName), ("F", VersionControl.pullTransientName),
    ("P", VersionControl.pushTransientName), ("b", VersionControl.branchTransientName),
    ("Z", VersionControl.stashTransientName), ("%", VersionControl.worktreesName),
    ("?", VersionControl.dispatchName), ("C-j", VersionControl.nextName),
    ("C-k", VersionControl.previousName), ("g h", VersionControl.parentName)]

/-- What the keys `text` yield, and the keys left pending, when typed from
rest for the focused view of `driver` with `keys`'s active keymaps. -/
def yieldedIn (driver : TestDriver) (keys : Loop.Keys TestScheme.scheme) (text : String) :
    List (Option Invocation) × List Key :=
  let state := driver.loop.state
  let (after, yields) :=
    TestScheme.scheme.feed (keys.maps state) state.frame.focused TestScheme.scheme.init
      (Editor.Test.keys text)
  (yields, TestScheme.scheme.pending after)

/-- The checks of the status buffer's bare keys under the Vim scheme's name
(`VersionControl.mode`'s `tuned`), on the loop's driver over the editor's
models, the job model and the model of a repository in `/r`, under
`vimNamed`. -/
def statusVimKeyChecks : List Check :=
  let statusRead := gitRun VersionControl.Git.statusArguments
  let shownUnder (keys : Loop.Keys TestScheme.scheme) : Option TestDriver :=
    (statusDriverOf VersionControlContract.criterionRepository statusWrites (keys := keys)).map
      fun driver => settledAfter (settledAfter driver "C-o a") "C-v s"
  [{  name :=
        "under the Vim scheme's name, a bare s on an unstaged file's row stages it: git add --all -- and that path, then the status read again"
      run :=
        match shownUnder statusVimKeys with
        | none => pure false
        | some shown =>
          let staged := settledAfter shown "C-v 4 s"
          saw
            (gitStarted staged ==
                #[statusRead, gitRun #["add", "--all", "--", "unstaged.txt"], statusRead] &&
              namedText staged statusBufferName == some criterionShown)
            s!"{repr (gitStarted staged)}" },
    { name :=
        "under the Vim scheme's name, a bare u on a staged file's row unstages it: git reset -q -- and that path, then the status read again"
      run :=
        match shownUnder statusVimKeys with
        | none => pure false
        | some shown =>
          let unstaged := settledAfter shown "C-v 7 u"
          saw
            (gitStarted unstaged ==
              #[statusRead, gitRun #["reset", "-q", "--", "staged.txt"], statusRead])
            s!"{repr (gitStarted unstaged)}" },
    { name :=
        "under the Vim scheme's name, each of the fourteen keys the mode tunes, typed in the status buffer, yields an invocation of its command and leaves nothing pending"
      run :=
        match shownUnder statusVimKeys with
        | none => pure false
        | some shown =>
          let yielded :=
            statusVimTable.map fun (text, command) => (command, yieldedIn shown statusVimKeys text)
          saw
            (statusVimTable.length == 14 &&
              yielded.all fun (command, yields, pending) =>
                yields.getLast? == some (some (invoke command)) && yields.dropLast.all (·.isNone) &&
                  pending.isEmpty)
            s!"{repr yielded}" },
    { name :=
        "under the plain test scheme, by its own name, none of the fourteen keys the mode tunes for Vim runs its command in the status buffer"
      run :=
        match shownUnder statusKeys with
        | none => pure false
        | some shown =>
          let yielded :=
            statusVimTable.map fun (text, command) => (command, (yieldedIn shown statusKeys text).1)
          saw
            (yielded.all fun (command, yields) =>
              yields.all fun yield => (yield.map (·.command)) != some command)
            s!"{repr yielded}" },
    { name :=
        "under the Vim scheme's name, the localleader suffix s still stages the row's file, the role keys TAB, RET and g r still run vc-status-toggle, vc-status-visit and vc-status-refresh, and g r reads the status again"
      run :=
        match shownUnder statusVimKeys with
        | none => pure false
        | some shown =>
          let localLeader := vimNamed.leaders.localLeader
          let suffixed :=
            settledOn (settledAfter shown "C-v 4") ((localLeader ++ keys "s").map press)
          let role (role : Role) : Option (Option Invocation) :=
            (yieldedIn shown statusVimKeys
                (Key.notations ((vimNamed.roleKey role).getD []))).1.getLast?
          saw
            (gitStarted suffixed ==
                #[statusRead, gitRun #["add", "--all", "--", "unstaged.txt"], statusRead] &&
              [Role.toggle, Role.activate, Role.refresh].map vimNamed.roleKey ==
                [some (keys "TAB"), some (keys "RET"), some (keys "g r")] &&
              role Role.toggle == some (some (invoke VersionControl.toggleName)) &&
              role Role.activate == some (some (invoke VersionControl.visitName)) &&
              role Role.refresh == some (some (invoke VersionControl.refreshName)) &&
              gitStarted (settledAfter shown "g r") == #[statusRead, statusRead])
            s!"{repr (gitStarted suffixed)}" },
    { name :=
        "under the Vim scheme's name, beside the mode's tuned keys, the Vim scheme's own j and k (a stand-in) still move the cursor a row down and up, and its g g still goes to the first row past the tuned g h and the role's g r"
      run :=
        match shownUnder statusVimOwnKeys with
        | none => pure false
        | some shown =>
          let row := rowOffset criterionShown
          saw
            (cursorHeads (settledAfter shown "C-v 4 j") == some #[row 5] &&
              cursorHeads (settledAfter shown "C-v 4 j j") == some #[row 6] &&
              cursorHeads (settledAfter shown "C-v 4 k") == some #[row 3] &&
              cursorHeads (settledAfter shown "C-v 9 g g") == some #[row 0] &&
              yieldedIn shown statusVimOwnKeys "g g" ==
                ([none, some { command := "to-row", arguments := [.nat 0] }], []))
            s!"{repr (cursorHeads (settledAfter shown "C-v 4 j"))} {repr (cursorHeads (settledAfter shown "C-v 9 g g"))}" },
    { name :=
        "under the Vim scheme's name, a bare n, p, ^, v or V reaches the Vim scheme's own key (a stand-in) and nothing of the mode's, and the localleader suffixes n, p and ^ still move as vc-status-next, vc-status-previous and vc-status-parent: next from the head row to the first heading, previous from a line to its hunk's header, parent from a hunk to its file and from a file to its heading"
      run :=
        match shownUnder statusVimOwnKeys with
        | none => pure false
        | some shown =>
          let opened := settledAfter shown "C-v 7 C-v t"
          let row := rowOffset criterionStagedText
          let localLeader := vimNamed.leaders.localLeader
          let moved (driver : TestDriver) (from_ : Nat) (suffix : String) : Option (Array Nat) :=
            cursorHeads
              (settledOn (settledAfter driver s!"C-v {from_}")
                ((localLeader ++ keys suffix).map press))
          let own :=
            ["n", "p", "^", "v", "V"].map fun key => (key, yieldedIn shown statusVimOwnKeys key)
          saw
            (own.all (fun (key, yielded) => yielded == ([some (invoke s!"vim-own {key}")], [])) &&
              moved shown 0 "n" == some #[row 1] &&
              moved opened 9 "p" == some #[row 8] &&
              moved opened 8 "^" == some #[row 7] &&
              moved opened 7 "^" == some #[row 5])
            s!"{repr own} {repr (moved shown 0 "n")} {repr (moved opened 9 "p")}" },
    { name :=
        "under the Vim scheme's name, a selection of a hunk's lines staged by the bare s feeds git apply --cached - the same partial hunk the localleader suffix s feeds, and a selection over several file rows is refused by both alike, starting no write"
      run :=
        let localLeader := vimNamed.leaders.localLeader
        let bySuffix (driver : TestDriver) (selection : String) : TestDriver :=
          settledOn (settledAfter driver selection) ((localLeader ++ keys "s").map press)
        match (statusDriverOf twoByTwoRepository stagingWrites (keys := statusVimKeys)),
          shownUnder statusVimKeys with
        | some driver, some shown =>
          let opened :=
            settledAfter (settledAfter (settledAfter driver "C-o a") "C-v s") "C-v 2 C-v t"
          let bare := settledAfter opened "C-w 6 7 s"
          let suffixed := bySuffix opened "C-w 6 7"
          let part :=
            ((VersionControlContract.lineHunks .stage VersionControlContract.tenLines
                    VersionControlContract.twoByTwo)[0]?).bind
              (·.partial .stage #[1] #[0])
          let refusedBare := settledAfter shown "C-w 2 4 s"
          let refusedSuffixed := bySuffix shown "C-w 2 4"
          let refusal := some "vc-status-stage: the selection is not inside one hunk"
          saw
            (part.map
                  (fun hunk =>
                    #[(gitApplyRun false,
                        (VersionControl.Git.patch "src/a.lean" hunk false).toUTF8)]) ==
                some bare.jobs.processes.fed &&
              suffixed.jobs.processes.fed == bare.jobs.processes.fed &&
              echoOf refusedBare == refusal &&
              echoOf refusedSuffixed == refusal &&
              gitStarted refusedBare == #[statusRead] &&
              gitStarted refusedSuffixed == #[statusRead])
            s!"{repr bare.jobs.processes.fed} {echoOf refusedBare} {repr (gitStarted refusedBare)}"
        | _, _ => pure false }]

end VersionControlTest
