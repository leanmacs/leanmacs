import Editor.Diff.Model
import VcApi
import VcApiTest.Contract
import VcApiTest.Fake
import VersionControl.StatusAction
import VersionControl.StatusTree
import VersionControlTest.Check
import VersionControlTest.Support.VersionControl

/-!
# Model tests: `VersionControl/StatusAction.lean`

The model tests of `VersionControl/StatusAction.lean`: `statusActionChecks`.
The test driver's root, `VersionControlTest/Model.lean`, runs them; its
module doc says what each shows. Each plans on a row of the tree a model
repository draws, every file open with its hunks read as the status buffer
reads them (`inputOf`), and runs what it plans over the model
(`runPlanned`), the program the editor's job runs over git.
-/

namespace VersionControlTest

open Editor
open Editor.VersionControl
open Editor.VersionControl.StatusAction

/-- The sentence `reply` refuses with; empty for a request. -/
def requestRefusal (reply : Except String Request) : String :=
  match reply with
  | .error sentence => sentence
  | .ok _ => ""

/-- The tree the status buffer of `repository` draws with every file of an
expandable section open and its hunks read as the status buffer reads them
(`Status.lean`, "The diff pipeline"): Unstaged as the index against the
working file, located to stage and to discard; Staged as `HEAD`, at a
rename's origin, against the index; Untracked as nothing against the
file. -/
def inputOf (repository : Model.Repository) : StatusTree.Input :=
  let status := repository.status
  let opened :=
    ((StatusTree.sectionsOf status.files).filter (·.1.expandable)).flatMap fun (kind, files) =>
      files.map fun file => (kind, file)
  let sides (kind : StatusTree.SectionKind) (file : FileStatus) : String × String :=
    let working := (Model.lookup repository.worktree file.path).getD ""
    let indexed := (repository.indexed? file.path).getD ""
    match kind, file.state with
    | .unstaged, _ => (indexed, working)
    | .staged, .renamed origin _ => ((Model.lookup repository.committed origin).getD "", indexed)
    | .staged, _ => ((Model.lookup repository.committed file.path).getD "", indexed)
    | _, _ => ("", working)
  { label := "r@main", head := status.head, files := status.files
    folds := opened.map fun (kind, file) => (.file kind file.path, true)
    diffs :=
      opened.map fun (kind, file) =>
        let (old, new) := sides kind file
        let side : HunkSide := if kind == .staged then .unstage else .stage
        ((kind, file.path),
          (DiffModel.hunks old new 100000).map fun hunk =>
            let shown := LineHunk.ofTexts side old new hunk
            { hunk := shown
              onWorktree :=
                if kind == .unstaged then LineHunk.ofTexts .discard old new hunk else shown }) }

/-- What running `planned`'s requests over the model of `repository` comes
to, and the repository after them. -/
def runPlanned (planned : Planned) (repository : Model.Repository) :
    WriteOutcome × Model.Repository :=
  (writeAll planned.requests).run Model.handle repository

/-- The first row of the tree `input` draws whose node holds `holds`; the
head row when none does. -/
def rowWhere (input : StatusTree.Input) (holds : StatusTree.Node → Bool) : Nat :=
  let nodes := (StatusTree.render input).nodes
  ((List.range nodes.size).find? fun row => nodes[row]?.any holds).getD 0

/-- The row of the heading of the section `kind`. -/
def headingRow (input : StatusTree.Input) (kind : StatusTree.SectionKind) : Nat :=
  rowWhere input fun
    | .section shown _ => shown == kind
    | _ => false

/-- The row of the file `path` of the section `kind`. -/
def fileRowOf (input : StatusTree.Input) (kind : StatusTree.SectionKind) (path : String) : Nat :=
  rowWhere input fun
    | .file shown file => shown == kind && file.path == path
    | _ => false

/-- The row of the header of the hunk `index` of the file `path` of the
section `kind`. -/
def hunkRow (input : StatusTree.Input) (kind : StatusTree.SectionKind) (path : String)
    (index : Nat) : Nat :=
  rowWhere input fun
    | .hunk shown file at_ _ _ => shown == kind && file.path == path && at_ == index
    | _ => false

/-- The row of the line `row` of the hunk `index` of the file `path` of the
section `kind`. -/
def lineRowOf (input : StatusTree.Input) (kind : StatusTree.SectionKind) (path : String)
    (index row : Nat) : Nat :=
  rowWhere input fun
    | .line shown file at_ line => shown == kind && file.path == path && at_ == index && line == row
    | _ => false

/-- What `action` on `rows` of the tree `repository` draws plans
(`inputOf`). -/
def planOn (repository : Model.Repository) (action : Action) (rows : Rows) :
    Except String Planned :=
  plan (inputOf repository) action rows

/-- The sentence a plan refuses with; empty for a plan. -/
def planRefusal (planned : Except String Planned) : String :=
  match planned with
  | .error sentence => sentence
  | .ok _ => ""

/-- The question a plan asks, if it plans. -/
def questionOf (planned : Except String Planned) : Option String :=
  planned.toOption.bind (·.confirm)

/-- The repository of the heading checks: `a.txt` and `b.txt` changed in
the working tree, `u.txt` untracked and `s.txt` staged. -/
def headingRepository : Model.Repository :=
  { committed := #[("a.txt", "a\n"), ("b.txt", "b\n"), ("s.txt", "s\n")]
    index := #[("a.txt", .file "a\n"), ("b.txt", .file "b\n"), ("s.txt", .file "s2\n")]
    worktree := #[("a.txt", "a2\n"), ("b.txt", "b2\n"), ("s.txt", "s2\n"), ("u.txt", "u\n")] }

/-- The repository of the unstage checks: `a.txt` with two staged hunks, the
lines `2` and `9` changed, and `b.txt` staged. -/
def unstageRepository : Model.Repository :=
  { committed := #[("a.txt", VersionControlContract.tenLines), ("b.txt", "b\n")]
    index := #[("a.txt", .file VersionControlContract.twoChanged), ("b.txt", .file "b2\n")]
    worktree := #[("a.txt", VersionControlContract.twoChanged), ("b.txt", "b2\n")] }

/-- The repository of the staged heading's discard: a staged deletion gone
from disk (`d.txt`) and one still on disk (`k.txt`), a staged modification
(`m.txt`), a staged addition (`n.txt`) and a staged rename (`z.txt` from
`o.txt`). -/
def stagedRepository : Model.Repository :=
  { committed := #[("d.txt", "d\n"), ("k.txt", "k\n"), ("m.txt", "m\n"), ("o.txt", "moved\n")]
    index := #[("m.txt", .file "m2\n"), ("n.txt", .file "new\n"), ("z.txt", .file "moved\n")]
    worktree := #[("k.txt", "k\n"), ("m.txt", "m2\n"), ("n.txt", "new\n"), ("z.txt", "moved\n")] }

/-- The checks of the status buffer's scope (`VersionControl/StatusAction.lean`),
each planned on a row of the tree a model repository draws and run over the
model. -/
def statusActionChecks : List Check :=
  let tenLines := VersionControlContract.tenLines
  let lineSet := VersionControlContract.lineSet
  let file (path : String) (state : FileState) : FileStatus := { path, state }
  let staging := inputOf stagingRepository
  [{  name :=
        "staging explicitly refuses a file with nothing to stage, and unstaging one with nothing staged, each with a sentence"
      run :=
        pure <|
          requestRefusal (StatusView.stageRequest (file "s" (.changed (some .modified) none))) ==
              "vc-status-stage: s has nothing to stage" &&
            requestRefusal (StatusView.unstageRequest (file "u" .untracked)) ==
              "vc-status-unstage: u has nothing staged" &&
            requestRefusal (StatusView.unstageRequest (file "c" (.conflicted .bothModified))) ==
              "vc-status-unstage: c has nothing staged" &&
            (StatusView.stageRequest
                  (file "m" (.changed (some .modified) (some .modified)))).toOption ==
              some (.stage #["m"]) &&
            (StatusView.unstageRequest
                  (file "m" (.changed (some .modified) (some .modified)))).toOption ==
              some (.unstage #["m"]) &&
            (StatusView.unstageRequest (file "n" (.renamed "o" (some .modified)))).toOption ==
              some (.unstage #["n", "o"]) },
    { name :=
        "criterion 1: stage on the Unstaged changes heading stages every file of that section, and the untracked and staged files are as they were"
      run :=
        let planned :=
          planOn headingRepository .stage
            (.cursor (headingRow (inputOf headingRepository) .unstaged))
        match planned with
        | .error why => saw false why
        | .ok planned =>
          let (outcome, after) := runPlanned planned headingRepository
          saw
            (planned.requests == #[.stage #["a.txt", "b.txt"]] && planned.confirm == none &&
              outcome == { done := 1 } &&
              after.status.files ==
                #[file "a.txt" (.changed (some .modified) none),
                  file "b.txt" (.changed (some .modified) none),
                  file "s.txt" (.changed (some .modified) none), file "u.txt" .untracked])
            s!"{repr planned.requests} {repr after.status.files}" },
    { name :=
        "criterion 2: stage on a hunk's row stages that hunk, the one shown, and the index holds the file with exactly that hunk applied"
      run :=
        match
          planOn stagingRepository .stage (.cursor (hunkRow staging .unstaged "src/a.lean" 0)) with
        | .error why => saw false why
        | .ok planned =>
          let (outcome, after) := runPlanned planned stagingRepository
          let first :=
            (VersionControlContract.lineHunks .stage tenLines VersionControlContract.twoChanged)[0]?
          saw
            (first.map (fun hunk => #[Request.stageHunk "src/a.lean" hunk]) ==
                some planned.requests &&
              outcome == { done := 1 } &&
              after.indexed? "src/a.lean" == some VersionControlContract.secondChanged)
            (repr planned.requests).pretty },
    { name :=
        "criterion 3 on the model: staging a selection over one removed and one added line of a hunk of two and two leaves the index changed by those lines only"
      run :=
        let input := inputOf twoByTwoRepository
        let rows :=
          Rows.selection (lineRowOf input .unstaged "src/a.lean" 0 2)
            (lineRowOf input .unstaged "src/a.lean" 0 3)
        match plan input .stage rows with
        | .error why => saw false why
        | .ok planned =>
          let (outcome, after) := runPlanned planned twoByTwoRepository
          saw
            (outcome == { done := 1 } &&
              after.indexed? "src/a.lean" == some (lineSet tenLines 2 "two\n"))
            s!"{repr planned.requests} {repr (after.indexed? "src/a.lean")}" },
    { name :=
        "criterion 4: unstage on the Staged changes heading, a staged file, a staged hunk and a selection within a staged hunk each take exactly that change out of the index"
      run :=
        let input := inputOf unstageRepository
        let after (rows : Rows) : Option (Option String × Option String) :=
          (planOn unstageRepository .unstage rows).toOption.map fun planned =>
            let (_, after) := runPlanned planned unstageRepository
            (after.indexed? "a.txt", after.indexed? "b.txt")
        let withoutTwo :=
          String.join
            ((VersionControl.linesOf VersionControlContract.twoChanged).eraseIdx! 1).toList
        saw
          (after (.cursor (headingRow input .staged)) == some (some tenLines, some "b\n") &&
            after (.cursor (fileRowOf input .staged "b.txt")) ==
              some (some VersionControlContract.twoChanged, some "b\n") &&
            after (.cursor (hunkRow input .staged "a.txt" 0)) ==
              some (some (lineSet tenLines 8 "nine\n"), some "b2\n") &&
            after
                (.selection (lineRowOf input .staged "a.txt" 0 2)
                  (lineRowOf input .staged "a.txt" 0 2)) ==
              some (some withoutTwo, some "b2\n"))
          s!"{repr (after (.selection (lineRowOf input .staged "a.txt" 0 2) (lineRowOf input .staged "a.txt" 0 2)))}" },
    { name :=
        "criterion 5 on the model: discard on an unstaged hunk asks whether to discard the hunk, and its request, once confirmed, reverts that hunk in the working file and leaves the index as it was"
      run :=
        match
          planOn stagingRepository .discard
            (.cursor (hunkRow staging .unstaged "src/a.lean" 0)) with
        | .error why => saw false why
        | .ok planned =>
          let (outcome, after) := runPlanned planned stagingRepository
          let first :=
            (VersionControlContract.lineHunks .discard tenLines
                VersionControlContract.twoChanged)[0]?
          saw
            (planned.confirm == some "Discard the hunk of src/a.lean? (y or n) " &&
              first.map (fun hunk => #[Request.discard (.hunk "src/a.lean" hunk)]) ==
                some planned.requests &&
              outcome == { done := 1 } &&
              Model.lookup after.worktree "src/a.lean" == some (lineSet tenLines 8 "nine\n") &&
              after.indexed? "src/a.lean" == some tenLines)
            (repr planned.requests).pretty },
    { name :=
        "criterion 6: a confirmed discard on the Unstaged changes heading reverts every file of that section to its index content"
      run :=
        match
          planOn headingRepository .discard
            (.cursor (headingRow (inputOf headingRepository) .unstaged)) with
        | .error why => saw false why
        | .ok planned =>
          let (outcome, after) := runPlanned planned headingRepository
          saw
            (planned.requests == #[.discard (.files #["a.txt", "b.txt"])] &&
              planned.confirm == some "Discard the 2 files of Unstaged changes? (y or n) " &&
              outcome == { done := 1 } &&
              Model.lookup after.worktree "a.txt" == some "a\n" &&
              Model.lookup after.worktree "b.txt" == some "b\n" &&
              !(StatusTree.sectionsOf after.status.files).any (·.1 == .unstaged))
            (repr planned.requests).pretty },
    { name :=
        "criterion 7: a confirmed discard on an unstaged tracked file restores the working file from the index, a modified one and a deleted one"
      run :=
        let repository :=
          VersionControlContract.removing
            (VersionControlContract.writing
              (VersionControlContract.clean #[("a.txt", "a\n"), ("b.txt", "b\n")]) "a.txt" "a2\n")
            "b.txt"
        let input := inputOf repository
        let discarded (path : String) : Option (Array Request × Option String × Option String) :=
          (planOn repository .discard (.cursor (fileRowOf input .unstaged path))).toOption.map
            fun planned =>
            (planned.requests, planned.confirm,
              Model.lookup (runPlanned planned repository).2.worktree path)
        pure <|
          discarded "a.txt" ==
              some
                (#[.discard (.files #["a.txt"])], some "Discard the changes to a.txt? (y or n) ",
                  some "a\n") &&
            discarded "b.txt" ==
              some
                (#[.discard (.files #["b.txt"])], some "Discard the changes to b.txt? (y or n) ",
                  some "b\n") },
    { name :=
        "criterion 8: a confirmed discard of a selection within an unstaged hunk reverts exactly the selected lines in the working file"
      run :=
        let input := inputOf twoByTwoRepository
        let rows :=
          Rows.selection (lineRowOf input .unstaged "src/a.lean" 0 3)
            (lineRowOf input .unstaged "src/a.lean" 0 2)
        match plan input .discard rows with
        | .error why => saw false why
        | .ok planned =>
          let (outcome, after) := runPlanned planned twoByTwoRepository
          saw
            (planned.confirm == some "Discard the selected lines of src/a.lean? (y or n) " &&
              outcome == { done := 1 } &&
              Model.lookup after.worktree "src/a.lean" ==
                some (lineSet (lineSet tenLines 1 "3\n") 2 "three\n") &&
              after.indexed? "src/a.lean" == some tenLines)
            (repr planned.requests).pretty },
    { name :=
        "criterion 9: a confirmed discard on a staged hunk unstages it and then discards it, removing the change from the index and the working file, also from one with an unstaged line above it"
      run :=
        let nine := lineSet tenLines 8 "nine\n"
        let plain : Model.Repository :=
          { committed := #[("a.txt", tenLines)], index := #[("a.txt", .file nine)],
            worktree := #[("a.txt", nine)] }
        let above := { plain with worktree := #[("a.txt", "0\n" ++ nine)] }
        let discarded (repository : Model.Repository) :=
          (planOn repository .discard
                (.cursor (hunkRow (inputOf repository) .staged "a.txt" 0))).toOption.map
            fun planned =>
              let (outcome, after) := runPlanned planned repository
              (planned.requests.size, planned.confirm, outcome, after.indexed? "a.txt",
              Model.lookup after.worktree "a.txt")
        let staged := (VersionControlContract.lineHunks .unstage tenLines nine)[0]?
        pure <|
          (planOn plain .discard (.cursor (hunkRow (inputOf plain) .staged "a.txt" 0))).toOption.map
                (·.requests) ==
              staged.map
                (fun hunk => #[.unstageHunk "a.txt" hunk, .discard (.hunk "a.txt" hunk)]) &&
            discarded plain ==
              some
                (2, some "Discard the hunk of a.txt? (y or n) ", { done := 2 }, some tenLines,
                  some tenLines) &&
            discarded above ==
              some
                (2, some "Discard the hunk of a.txt? (y or n) ", { done := 2 }, some tenLines,
                  some ("0\n" ++ tenLines)) },
    { name :=
        "a confirmed discard on the Staged changes heading unstages every path, restores each modification, deletion gone from disk and rename's origin, deletes each addition and rename's new path, and leaves a deletion still on disk unstaged alone"
      run :=
        match
          planOn stagedRepository .discard
            (.cursor (headingRow (inputOf stagedRepository) .staged)) with
        | .error why => saw false why
        | .ok planned =>
          let (outcome, after) := runPlanned planned stagedRepository
          saw
            (planned.requests ==
                #[.unstage #["d.txt", "k.txt", "m.txt", "n.txt", "z.txt", "o.txt"],
                  .discard (.files #["d.txt", "m.txt", "o.txt"]),
                  .discard (.untracked #["n.txt", "z.txt"])] &&
              planned.confirm == some "Discard the 5 files of Staged changes? (y or n) " &&
              outcome == { done := 3 } &&
              after.status.files == #[])
            s!"{repr planned.requests} {repr after.status.files}" },
    { name :=
        "a heading refuses what it has nothing for: stage on Staged changes, unstage on any other heading, and discard on Unmerged"
      run :=
        let input := inputOf headingRepository
        let unmerged : StatusTree.Input :=
          { label := "r", head := .branch "main",
            files := #[file "c.txt" (.conflicted .bothModified)] }
        pure <|
          planRefusal (plan input .stage (.cursor (headingRow input .staged))) ==
              "vc-status-stage: Staged changes has nothing to stage" &&
            planRefusal (plan input .unstage (.cursor (headingRow input .unstaged))) ==
              "vc-status-unstage: Unstaged changes has nothing staged" &&
            planRefusal (plan input .unstage (.cursor (headingRow input .untracked))) ==
              "vc-status-unstage: Untracked files has nothing staged" &&
            planRefusal (plan unmerged .discard (.cursor 1)) ==
              "vc-status-discard: Unmerged cannot be discarded; resolve each file's conflicts in the file" &&
            planRefusal (plan unmerged .discard (.cursor 2)) ==
              "vc-status-discard: c.txt is unmerged; resolve its conflicts in the file" &&
            planRefusal (plan input .stage (.cursor 0)) == "vc-status: no file on this line" &&
            planRefusal (plan input .discard (.selection 0 0)) ==
              "vc-status: no file on this line" },
    { name := "a stage, an unstage and a discard on the Stashes heading or a stash row have no file"
      run :=
        pure <|
          let input : StatusTree.Input :=
            { label := "r", head := .branch "main", files := #[]
              stashes := #[{ id := "s1", message := "On main: one" }] }
          (StatusTree.render input).nodes[2]? == some (.stashes 1) &&
            (StatusTree.render input).nodes[3]? ==
              some (.stash 0 { id := "s1", message := "On main: one" }) &&
            [StatusAction.Action.stage, .unstage, .discard].all fun action =>
              [2, 3].all fun row =>
                planRefusal (plan input action (.cursor row)) ==
                  "vc-status: no file on this line" },
    { name :=
        "discard refuses an Unstaged file only intended to be added, and a Staged discard of a file with unstaged changes too, each by name"
      run :=
        let intended : StatusTree.Input :=
          { label := "r", head := .branch "main",
            files := #[file "i.txt" (.changed none (some .added))] }
        let both : StatusTree.Input :=
          { label := "r", head := .branch "main"
            files :=
              #[file "a.txt" (.changed (some .modified) none),
                file "m.txt" (.changed (some .modified) (some .modified))] }
        pure <|
          planRefusal (plan intended .discard (.cursor 1)) ==
              "vc-status-discard: i.txt is intended to be added; unstage it first" &&
            planRefusal (plan both .discard (.cursor (headingRow both .staged))) ==
              "vc-status-discard: m.txt has unstaged changes too; discard or stage them first" &&
            planRefusal (plan both .discard (.cursor (fileRowOf both .staged "m.txt"))) ==
              "vc-status-discard: m.txt has unstaged changes too; discard or stage them first" &&
            (plan both .discard (.cursor (fileRowOf both .unstaged "m.txt"))).toOption.map
                (·.requests) ==
              some #[.discard (.files #["m.txt"])] },
    { name :=
        "staging a Staged hunk says the change is staged, and unstaging an Unstaged or an Untracked hunk that it is not staged"
      run :=
        let repository := VersionControlContract.writing unstageRepository "n.txt" "n\n"
        let input := inputOf repository
        let mixed :=
          inputOf
            { stagingRepository with worktree := stagingRepository.worktree.push ("n.txt", "n\n") }
        pure <|
          planRefusal (plan input .stage (.cursor (hunkRow input .staged "a.txt" 0))) ==
              "vc-status-stage: a.txt: this change is staged" &&
            planRefusal (plan mixed .unstage (.cursor (hunkRow mixed .unstaged "src/a.lean" 1))) ==
              "vc-status-unstage: src/a.lean: this change is not staged" &&
            planRefusal (plan input .unstage (.cursor (hunkRow input .untracked "n.txt" 0))) ==
              "vc-status-unstage: n.txt: this change is not staged" &&
            planRefusal
                (plan mixed .unstage
                  (.selection (lineRowOf mixed .unstaged "src/a.lean" 0 1)
                    (lineRowOf mixed .unstaged "src/a.lean" 0 2))) ==
              "vc-status-unstage: src/a.lean: this change is not staged" },
    { name :=
        "a hunk of an untracked file, or of a file added or deleted in its section, is the whole file: stage stages the file, unstage unstages it, discard discards it, and a selection in it is refused"
      run :=
        let repository : Model.Repository :=
          { committed := #[("d.txt", "d\n"), ("g.txt", "g\n")]
            index := #[("g.txt", .file "g\n"), ("n.txt", .file "n\n")]
            worktree := #[("n.txt", "n\n"), ("u.txt", "u\n")] }
        let input := inputOf repository
        let requestsOf (action : Action) (rows : Rows) :=
          (plan input action rows).toOption.map (·.requests)
        saw
          (requestsOf .stage (.cursor (hunkRow input .untracked "u.txt" 0)) ==
              some #[.stage #["u.txt"]] &&
            requestsOf .stage (.cursor (hunkRow input .unstaged "g.txt" 0)) ==
              some #[.stage #["g.txt"]] &&
            requestsOf .unstage (.cursor (hunkRow input .staged "d.txt" 0)) ==
              some #[.unstage #["d.txt"]] &&
            requestsOf .discard (.cursor (hunkRow input .staged "n.txt" 0)) ==
              some #[.unstage #["n.txt"], .discard (.untracked #["n.txt"])] &&
            questionOf (plan input .discard (.cursor (hunkRow input .staged "n.txt" 0))) ==
              some "Discard the changes to n.txt? (y or n) " &&
            questionOf (plan input .discard (.cursor (lineRowOf input .untracked "u.txt" 0 0))) ==
              some "Delete untracked u.txt? (y or n) " &&
            planRefusal
                (plan input .stage
                  (.selection (lineRowOf input .untracked "u.txt" 0 0)
                    (lineRowOf input .untracked "u.txt" 0 0))) ==
              "vc-status-stage: u.txt is untracked whole; act on the whole file" &&
            planRefusal
                (plan input .discard
                  (.selection (lineRowOf input .unstaged "g.txt" 0 0)
                    (lineRowOf input .unstaged "g.txt" 0 0))) ==
              "vc-status-discard: g.txt is deleted whole; act on the whole file" &&
            planRefusal
                (plan input .unstage
                  (.selection (lineRowOf input .staged "n.txt" 0 0)
                    (lineRowOf input .staged "n.txt" 0 0))) ==
              "vc-status-unstage: n.txt is added whole; act on the whole file")
          s!"{repr (StatusTree.render input).text}" },
    { name :=
        "a selection not inside one hunk, one of context lines alone, and one that splits the end of the file are each refused with a sentence; a selection of one row that is not a line is the cursor on it"
      run :=
        let ending :=
          VersionControlContract.writing (VersionControlContract.clean #[("c.txt", "a\nb\nc")])
            "c.txt" "a\nb\nC"
        let endInput := inputOf ending
        pure <|
          planRefusal
                (plan staging .stage
                  (.selection (lineRowOf staging .unstaged "src/a.lean" 0 5)
                    (lineRowOf staging .unstaged "src/a.lean" 1 0))) ==
              "vc-status-stage: the selection is not inside one hunk" &&
            planRefusal
                (plan staging .stage
                  (.selection (fileRowOf staging .unstaged "src/a.lean")
                    (lineRowOf staging .unstaged "src/a.lean" 0 1))) ==
              "vc-status-stage: the selection is not inside one hunk" &&
            planRefusal
                (plan staging .discard
                  (.selection (lineRowOf staging .unstaged "src/a.lean" 0 3)
                    (lineRowOf staging .unstaged "src/a.lean" 0 5))) ==
              "vc-status-discard: the selection holds no change" &&
            planRefusal
                (plan endInput .stage
                  (.selection (lineRowOf endInput .unstaged "c.txt" 0 3)
                    (lineRowOf endInput .unstaged "c.txt" 0 3))) ==
              "vc-status-stage: c.txt: the selection splits the end of the file" &&
            (plan staging .stage
                  (.selection (hunkRow staging .unstaged "src/a.lean" 1)
                    (hunkRow staging .unstaged "src/a.lean" 1))).toOption ==
              (plan staging .stage (.cursor (hunkRow staging .unstaged "src/a.lean" 1))).toOption &&
            (plan staging .stage
                    (.selection (hunkRow staging .unstaged "src/a.lean" 0)
                      (lineRowOf staging .unstaged "src/a.lean" 0 5))).toOption.map
                (·.requests) ==
              (plan staging .stage
                    (.cursor (hunkRow staging .unstaged "src/a.lean" 0))).toOption.map
                (·.requests) },
    { name :=
        "a discard asks each question by what it drops: a hunk, selected lines, a file's changes, an untracked file, a heading's files or its untracked files; a heading of one file asks as that file"
      run :=
        let many := VersionControlContract.writing headingRepository "v.txt" "v\n"
        let manyInput := inputOf many
        let input := inputOf headingRepository
        pure <|
          questionOf (plan staging .discard (.cursor (hunkRow staging .unstaged "src/a.lean" 1))) ==
              some "Discard the hunk of src/a.lean? (y or n) " &&
            questionOf
                (plan staging .discard
                  (.selection (lineRowOf staging .unstaged "src/a.lean" 0 1)
                    (lineRowOf staging .unstaged "src/a.lean" 0 2))) ==
              some "Discard the selected lines of src/a.lean? (y or n) " &&
            questionOf (plan input .discard (.cursor (fileRowOf input .unstaged "a.txt"))) ==
              some "Discard the changes to a.txt? (y or n) " &&
            questionOf (plan input .discard (.cursor (fileRowOf input .untracked "u.txt"))) ==
              some "Delete untracked u.txt? (y or n) " &&
            questionOf (plan input .discard (.cursor (headingRow input .untracked))) ==
              some "Delete untracked u.txt? (y or n) " &&
            questionOf (plan manyInput .discard (.cursor (headingRow manyInput .untracked))) ==
              some "Delete the 2 untracked files? (y or n) " &&
            questionOf (plan input .discard (.cursor (headingRow input .unstaged))) ==
              some "Discard the 2 files of Unstaged changes? (y or n) " &&
            questionOf (plan input .discard (.cursor (headingRow input .staged))) ==
              some "Discard the changes to s.txt? (y or n) " &&
            questionOf (plan input .stage (.cursor (headingRow input .unstaged))) == none },
    { name := "an answer confirms when it is y or yes, trimmed, in any case, and nothing else does"
      run :=
        pure <|
          ["y", "yes", " Y ", "YES\n", "Yes"].all confirms &&
            !["n", "no", "", "yess", "y y"].any confirms },
    { name :=
        "running the requests stops at the first refusal and says how many were done before it, which stay done"
      run :=
        let (outcome, after) :=
          (writeAll #[.stage #["a.txt"], .stage #["nope.txt"], .unstage #["a.txt"]]).run
            Model.handle headingRepository
        pure <|
          outcome.done == 1 && outcome.refusal.isSome && after.indexed? "a.txt" == some "a2\n" }]

end VersionControlTest
