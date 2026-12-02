import Editor.Scene
import VcApi
import VcApiTest.Contract
import VersionControl.Hunk
import VersionControl.StatusTree
import VersionControlTest.Check
import VersionControlTest.Support.VersionControl

/-!
# Model tests: `VersionControl/StatusTree.lean`

The model tests of `VersionControl/StatusTree.lean`: `statusTreeChecks`.
The test driver's root, `VersionControlTest/Model.lean`, runs them; its
module doc says what each shows.
-/

namespace VersionControlTest

open Editor
open Editor.VersionControl
open Editor.VersionControl.StatusTree

/-- The input of the status of `status` for the workspace labelled
`label`, with `folds` and `diffs`. -/
def treeInputOf (label : String) (status : Status) (folds : Folds := #[]) (diffs : Diffs := #[]) :
    Input :=
  { label, head := status.head, files := status.files, folds, diffs }

/-- The file of the tree checks with two unstaged hunks. -/
def treeFile : FileStatus :=
  { path := "src/a.lean", state := .changed none (some .modified) }

/-- The untracked file of the tree checks. -/
def treeUntracked : FileStatus :=
  { path := "notes.txt", state := .untracked }

/-- The staged file of the tree checks. -/
def treeStaged : FileStatus :=
  { path := "s.txt", state := .changed (some .modified) none }

/-- The hunks of `treeFile`: `VersionControlContract.twoChanged` against
`VersionControlContract.tenLines`, two hunks. -/
def treeHunks : Array LineHunk :=
  VersionControlContract.lineHunks .stage VersionControlContract.tenLines
    VersionControlContract.twoChanged

/-- The first hunk of `treeHunks`. -/
def firstTreeHunk : LineHunk :=
  LineHunk.make 0 0 "1\n" "2\n" "two\n" "3\n4\n5\n"

/-- The second hunk of `treeHunks`. -/
def secondTreeHunk : LineHunk :=
  LineHunk.make 5 5 "6\n7\n8\n" "9\n" "nine\n" "10\n"

/-- Twelve commits of a log, newest first: the commit `c<n>`, for `n` from 12
down to 1, its subject `subject <n>`, each over the next. -/
def recentEntries : Array LogEntry :=
  (Array.range 12).map fun index =>
    let number := 12 - index
    { id := s!"c{number}0000000000",
      parents := if number == 1 then #[] else #[s!"c{number - 1}0000000000"]
      authored := { author := "a", time := 1767225600, subject := s!"subject {number}" } }

/-- The checks of the Recent commits section of the tree
(`VersionControl/StatusTree.lean`, "The tree"). -/
def recentTreeChecks : List Check :=
  let input : Input :=
    { treeInputOf "r@main" { head := .branch "main", files := #[treeStaged] } with
      recent := recentEntries }
  let rendered := render input
  let commitRows := (Array.range 12).map fun index => (index + 4)
  [{  name :=
        "the Recent commits section is drawn after the file sections, its heading and one row of each commit given, its short id and its subject, the heading in the section face"
      run :=
        pure <|
          let rows :=
            String.join
              (recentEntries.toList.map fun entry =>
                s!"  {(entry.id.take 8).toString} {entry.authored.subject}\n")
          rendered.text ==
              "r@main: on main\n" ++ "Staged changes (1)\n" ++ "  modified: s.txt\n" ++
                "Recent commits\n" ++
                rows &&
            rows.startsWith
              "  c1200000 subject 12\n  c1100000 subject 11\n  c1000000 subject 10\n  c9000000 subject 9\n" &&
            rendered.nodes[3]? == some (.commits .recent 12) &&
            (commitRows.zipIdx.all fun (row, index) =>
              rendered.nodes[row]? == (recentEntries[index]?.map (.commit .recent index ·))) &&
            rendered.spans.any fun span =>
              span.face == sectionFace &&
                span.start ==
                  ("r@main: on main\nStaged changes (1)\n  modified: s.txt\n").utf8ByteSize &&
                span.stop == span.start + "Recent commits".utf8ByteSize },
    { name := "with no recent commits, no Recent commits heading is drawn"
      run :=
        pure <|
          let bare := render { input with recent := #[] }
          bare.text == "r@main: on main\nStaged changes (1)\n  modified: s.txt\n" &&
            !bare.nodes.any (· matches .commits ..) },
    { name :=
        "the motions stop on the Recent heading and its commit rows, and a commit row's parent is the heading"
      run :=
        pure <|
          nextStop rendered.nodes 2 == some 3 && nextStop rendered.nodes 3 == some 4 &&
            previousStop rendered.nodes 4 == some 3 &&
            previousStop rendered.nodes 3 == some 2 &&
            parentRow rendered.nodes 5 == some 3 &&
            parentRow rendered.nodes 3 == none },
    { name :=
        "a commit row and the Recent heading have no place and no key, and toggling them changes nothing"
      run :=
        pure <|
          placeOf rendered.nodes 5 == #[] && placeOf rendered.nodes 3 == #[] &&
            rendered.nodes[5]?.bind (·.key?) == none &&
            toggle input 5 == { folds := input.folds } &&
            toggle input 3 == { folds := input.folds } },
    { name :=
        "a gone section's place resolves to the head row, not to the Recent heading, when no file section is left, and the head's children are the file sections alone"
      run :=
        pure <|
          let place := placeOf rendered.nodes 1
          let after := render { input with files := #[] }
          childRows rendered.nodes none == #[1] && after.nodes[2]? == some (.commits .recent 12) &&
            resolve after.nodes place == some 0 }]

/-- The two stashes of the tree checks, newest first. -/
def treeStashes : Array Stash :=
  #[{ id := "s2", message := "On main: two" },
    { id := "s1", message := "WIP on main: c12 subject 12" }]

/-- The checks of the Stashes section of the tree
(`VersionControl/StatusTree.lean`, "The tree"). -/
def stashTreeChecks : List Check :=
  let input : Input :=
    { treeInputOf "r@main"
        { head := .branch "main",
          files :=
            #[treeStaged] } with
      upstream :=
        some
          { name := "origin/main", remote := some "origin", branch := "main"
            divergence := some { ahead := 1, behind := 0 } }
      stashes := treeStashes, unpushed := recentEntries.extract 0 1
      recent := recentEntries.extract 0 2 }
  let rendered := render input
  let before :=
    "r@main: on main\nUpstream: origin/main, ahead 1, behind 0\nStaged changes (1)\n  modified: s.txt\n"
  [{  name :=
        "criterion 2 on the tree: the Stashes section is drawn after the file sections and before Unpushed and Recent commits, its heading with its count in the section face, then a row stash@{i} and its message for each stash, newest first"
      run :=
        pure <|
          rendered.text ==
              before ++ "Stashes (2)\n" ++ "  stash@{0} On main: two\n" ++
                "  stash@{1} WIP on main: c12 subject 12\n" ++
                "Unpushed to origin/main (1)\n  c1200000 subject 12\n" ++
                "Recent commits\n  c1200000 subject 12\n  c1100000 subject 11\n" &&
            rendered.nodes[4]? == some (.stashes 2) &&
            rendered.nodes[5]? == (treeStashes[0]?.map (.stash 0 ·)) &&
            rendered.nodes[6]? == (treeStashes[1]?.map (.stash 1 ·)) &&
            rendered.spans.any fun span =>
              span.face == sectionFace && span.start == before.utf8ByteSize &&
                span.stop == span.start + "Stashes (2)".utf8ByteSize },
    { name := "with no stash, no Stashes heading is drawn"
      run :=
        pure <|
          let bare := render { input with stashes := #[] }
          !bare.text.contains "Stashes" && !bare.nodes.any (· matches .stashes _ | .stash ..) },
    { name :=
        "the motions stop on the Stashes heading and its rows, a stash row's parent is the heading and the heading has none; neither has a key or a place, and toggling them changes nothing"
      run :=
        pure <|
          nextStop rendered.nodes 3 == some 4 && nextStop rendered.nodes 4 == some 5 &&
            nextStop rendered.nodes 6 == some 7 &&
            previousStop rendered.nodes 5 == some 4 &&
            parentRow rendered.nodes 6 == some 4 &&
            parentRow rendered.nodes 4 == none &&
            rendered.nodes[4]?.bind (·.key?) == none &&
            rendered.nodes[5]?.bind (·.key?) == none &&
            placeOf rendered.nodes 5 == #[] &&
            toggle input 4 == { folds := input.folds } &&
            toggle input 5 == { folds := input.folds } },
    { name :=
        "a gone section's place resolves to the head row, never onto the Stashes heading, when no file section is left"
      run :=
        pure <|
          let place := placeOf rendered.nodes 2
          let after := render { input with files := #[] }
          after.nodes[3]? == some (.stashes 2) && childRows after.nodes none == #[] &&
            resolve after.nodes place == some 0 }]

/-- The checks of the upstream's head row and the Unpulled and Unpushed
sections of the tree (`VersionControl/StatusTree.lean`, "The tree"). -/
def upstreamTreeChecks : List Check :=
  let unpulled := (recentEntries.extract 0 2)
  let unpushed := (recentEntries.extract 2 3)
  let recent := recentEntries.extract 3 5
  let input : Input :=
    { treeInputOf "r@main"
        { head := .branch "main",
          files :=
            #[treeStaged] } with
      upstream :=
        some
          { name := "origin/main", remote := some "origin", branch := "main"
            divergence := some ⟨1, 2⟩ }
      unpulled, unpushed, recent }
  let rendered := render input
  let row (entry : LogEntry) :=
    s!"  {(entry.id.take 8).toString} {entry.authored.subject}
"
  [{  name :=
        "criterion 10: with an upstream the head lines are the branch, then the upstream with the ahead and behind counts, both the head's rows; with an upstream not found it says so; with none there is no second row"
      run :=
        pure <|
          let notFound :=
            render
              { input with
                upstream :=
                  some { name := "origin/main", remote := some "origin", branch := "main" } }
          let none_ := render { input with upstream := none }
          rendered.text.startsWith
              "r@main: on main
Upstream: origin/main, ahead 1, behind 2
" &&
            rendered.nodes[0]? == some .head &&
            rendered.nodes[1]? == some .head &&
            notFound.text.startsWith
              "r@main: on main
Upstream: origin/main, not found
Staged" &&
            none_.text.startsWith
              "r@main: on main
Staged changes (1)
" },
    { name := "with an upstream and no file, the upstream's row comes before no changes"
      run :=
        pure <|
          (render
                { input with
                  files := #[], unpulled := #[], unpushed := #[], recent := #[] }).text ==
            "r@main: on main
Upstream: origin/main, ahead 1, behind 2
no changes
" },
    { name :=
        "criterion 2: the Unpulled section, then the Unpushed, are drawn after the file sections and before Recent commits, each heading naming the upstream and the rows drawn, each commit its short id and subject, the headings in the section face"
      run :=
        pure <|
          let before :=
            "r@main: on main
Upstream: origin/main, ahead 1, behind 2
Staged changes (1)
  modified: s.txt
"
          rendered.text ==
              before ++
                "Unpulled from origin/main (2)
" ++
                String.join (unpulled.toList.map row) ++
                "Unpushed to origin/main (1)
" ++
                String.join (unpushed.toList.map row) ++
                "Recent commits
" ++
                String.join (recent.toList.map row) &&
            rendered.nodes[4]? == some (.commits .unpulled 2) &&
            rendered.nodes[5]? == (unpulled[0]?.map (.commit .unpulled 0 ·)) &&
            rendered.nodes[6]? == (unpulled[1]?.map (.commit .unpulled 1 ·)) &&
            rendered.nodes[7]? == some (.commits .unpushed 1) &&
            rendered.nodes[8]? == (unpushed[0]?.map (.commit .unpushed 0 ·)) &&
            rendered.nodes[9]? == some (.commits .recent 2) &&
            rendered.spans.any fun span =>
              span.face == sectionFace && span.start == before.utf8ByteSize &&
                span.stop == span.start + "Unpulled from origin/main (2)".utf8ByteSize },
    { name :=
        "an empty Unpulled or Unpushed section is not drawn, and neither is drawn without an upstream"
      run :=
        pure <|
          let noPull := render { input with unpulled := #[] }
          let bare := render { input with upstream := none }
          (noPull.text.splitOn "Unpulled").length == 1 &&
            (noPull.text.splitOn
                  "Unpushed to origin/main (1)
").length ==
              2 &&
            !bare.nodes.any
                (fun node => node matches .commits .unpulled _ | .commits .unpushed _) &&
            (bare.text.splitOn "Unpu").length == 1 },
    { name :=
        "the motions stop on the Unpulled and Unpushed headings and their commits, a commit's parent is its heading, and the head's children are still the file sections alone"
      run :=
        pure <|
          nextStop rendered.nodes 3 == some 4 && nextStop rendered.nodes 6 == some 7 &&
            parentRow rendered.nodes 6 == some 4 &&
            parentRow rendered.nodes 8 == some 7 &&
            parentRow rendered.nodes 7 == none &&
            childRows rendered.nodes none == #[2] &&
            placeOf rendered.nodes 5 == #[] &&
            toggle input 5 == { folds := input.folds } }]

/-- The status of the tree checks: an untracked file, a staged file and
`treeFile`. -/
def treeStatus : Status :=
  { head := .branch "main", files := #[treeUntracked, treeStaged, treeFile] }

/-- The input of the tree checks: `treeStatus` with `treeFile` open and its
hunks read, and `extra` folds after that. -/
def treeInput (extra : Folds := #[]) : Input :=
  treeInputOf "r@main" treeStatus (#[(.file .unstaged "src/a.lean", true)] ++ extra)
    #[((.unstaged, "src/a.lean"), readOf treeHunks)]

/-- What `treeInput` draws. -/
def treeText : String :=
  "r@main: on main\n" ++ "Untracked files (1)\n" ++ "  notes.txt\n" ++ "Unstaged changes (1)\n" ++
    "  modified: src/a.lean\n" ++
    "@@ -1,5 +1,5 @@\n" ++
    " 1\n" ++
    "-2\n" ++
    "+two\n" ++
    " 3\n" ++
    " 4\n" ++
    " 5\n" ++
    "@@ -6,5 +6,5 @@\n" ++
    " 6\n" ++
    " 7\n" ++
    " 8\n" ++
    "-9\n" ++
    "+nine\n" ++
    " 10\n" ++
    "Staged changes (1)\n" ++
    "  modified: s.txt\n"

/-- What `treeStatus` draws with every file closed. -/
def treeClosedText : String :=
  "r@main: on main\n" ++ "Untracked files (1)\n" ++ "  notes.txt\n" ++ "Unstaged changes (1)\n" ++
    "  modified: src/a.lean\n" ++
    "Staged changes (1)\n" ++
    "  modified: s.txt\n"

/-- The span of the row `row` of `text` in `face`: its bytes, not its line
feed. -/
def rowSpan (text : String) (row : Nat) (face : FaceName) : Decoration :=
  let lines := text.splitOn "\n"
  let start := (lines.take row).foldl (fun offset line => offset + line.utf8ByteSize + 1) 0
  { start, stop := start + ((lines[row]?.map (·.utf8ByteSize)).getD 0), face }

/-- The span in `face` of `piece` on the row `row` of `text`, where the row
starts with `before` then `piece`: its bytes, counted from the text's start. -/
def pieceSpan (text : String) (row : Nat) (before piece : String) (face : FaceName) : Decoration :=
  let start := (rowSpan text row face).start + before.utf8ByteSize
  { start, stop := start + piece.utf8ByteSize, face }

/-- The spans of `rendered` that start on its row `row`, in order. -/
def spansOfRow (rendered : Rendered) (row : Nat) : Array Decoration :=
  let whole := rowSpan rendered.text row sectionFace
  rendered.spans.filter fun span => whole.start ≤ span.start && span.start ≤ whole.stop

/-- The checks of the spans inside the tree's rows
(`VersionControl/StatusTree.lean`, "Faces"): the branch, the upstream's
name, a commit's short id, a stash's name, and a file row's change kind and
path. -/
def faceTreeChecks : List Check :=
  let headInput : Input := treeInputOf "r@main" { head := .branch "main", files := #[treeStaged] }
  let upstream (remote : Option String) : Upstream :=
    { name := if remote.isSome then "origin/main" else "trunk", remote
      branch := if remote.isSome then "main" else "trunk", divergence := some ⟨1, 2⟩ }
  let files : Array FileStatus :=
    #[treeUntracked, treeFile, { path := "é.txt", state := .changed none (some .modified) },
      { path := "n.txt", state := .renamed "o.txt" none },
      { path := "x", state := .conflicted .bothModified }]
  let filed := render (treeInputOf "r" { head := .branch "main", files })
  [{  name :=
        "criterion 1: the head row draws its branch in vc-status.branch, over the branch's bytes alone (11..15 of r@main: on main), and nothing else on that row"
      run :=
        pure <|
          let rendered := render headInput
          spansOfRow rendered 0 == #[{ start := 11, stop := 15, face := branchFace }] &&
            spansOfRow rendered 0 == #[pieceSpan rendered.text 0 "r@main: on " "main" branchFace] },
    { name :=
        "criterion 1: the upstream's row draws a remote's branch in vc-status.remote and a local upstream in vc-status.branch, over its name alone; a found or not-found upstream alike"
      run :=
        pure <|
          let remote := render { headInput with upstream := some (upstream (some "origin")) }
          let local_ := render { headInput with upstream := some (upstream none) }
          let notFound :=
            render
              { headInput with
                upstream := some { upstream (some "origin") with divergence := none } }
          (remote.text.splitOn "\n")[1]? == some "Upstream: origin/main, ahead 1, behind 2" &&
            spansOfRow remote 1 ==
              #[pieceSpan remote.text 1 "Upstream: " "origin/main" remoteFace] &&
            (local_.text.splitOn "\n")[1]? == some "Upstream: trunk, ahead 1, behind 2" &&
            spansOfRow local_ 1 == #[pieceSpan local_.text 1 "Upstream: " "trunk" branchFace] &&
            spansOfRow notFound 1 ==
              #[pieceSpan notFound.text 1 "Upstream: " "origin/main" remoteFace] },
    { name := "a detached head row and the no changes row carry no span"
      run :=
        pure <|
          let rendered := render (treeInputOf "r@main" { head := .detached, files := #[] })
          rendered.text == "r@main: detached\nno changes\n" && rendered.spans == #[] },
    { name :=
        "criterion 2: a Recent commits row draws its short id in vc-status.hash and its subject in none, and so does an Unpushed row"
      run :=
        pure <|
          let recent := render { headInput with recent := recentEntries.extract 0 2 }
          let unpushed :=
            render
              { headInput with
                upstream := some (upstream (some "origin"))
                unpushed := recentEntries.extract 0 1 }
          (recent.text.splitOn "\n")[5]? == some "  c1100000 subject 11" &&
            spansOfRow recent 4 == #[pieceSpan recent.text 4 "  " "c1200000" hashFace] &&
            spansOfRow recent 5 == #[pieceSpan recent.text 5 "  " "c1100000" hashFace] &&
            (unpushed.text.splitOn "\n")[5]? == some "  c1200000 subject 12" &&
            spansOfRow unpushed 5 == #[pieceSpan unpushed.text 5 "  " "c1200000" hashFace] },
    { name :=
        "criterion 3: a file row draws its change kind in vc-status.change and its path in vc-status.file, the colon between them in none; an untracked row only its path; a rename its kind, its path and its origin; a conflict its two-word kind"
      run :=
        pure <|
          let span := pieceSpan filed.text
          filed.text ==
              "r: on main\nUntracked files (1)\n  notes.txt\nUnstaged changes (2)\n" ++
                "  modified: src/a.lean\n  modified: é.txt\nStaged changes (1)\n" ++
                "  renamed: n.txt (from o.txt)\nUnmerged (1)\n" ++
                "  both modified: x\n" &&
            spansOfRow filed 2 == #[span 2 "  " "notes.txt" fileFace] &&
            spansOfRow filed 4 ==
              #[span 4 "  " "modified" changeFace, span 4 "  modified: " "src/a.lean" fileFace] &&
            spansOfRow filed 7 ==
              #[span 7 "  " "renamed" changeFace, span 7 "  renamed: " "n.txt" fileFace,
                span 7 "  renamed: n.txt (from " "o.txt" fileFace] &&
            spansOfRow filed 9 ==
              #[span 9 "  " "both modified" changeFace, span 9 "  both modified: " "x" fileFace] },
    { name :=
        "criterion 3: a file row's spans are in bytes, not characters: modified: é.txt draws the change over 89..97 and the path over 99..105"
      run :=
        pure <|
          spansOfRow filed 5 ==
            #[{ start := 89, stop := 97, face := changeFace },
              { start := 99, stop := 105, face := fileFace }] },
    { name :=
        "criterion 4: a stash row draws its stash@{n} in vc-status.hash and its message in none"
      run :=
        pure <|
          let rendered := render { headInput with stashes := treeStashes }
          (rendered.text.splitOn "\n")[4]? == some "  stash@{0} On main: two" &&
            spansOfRow rendered 4 == #[pieceSpan rendered.text 4 "  " "stash@{0}" hashFace] &&
            spansOfRow rendered 5 == #[pieceSpan rendered.text 5 "  " "stash@{1}" hashFace] }]

/-- The input of the place checks: on `main`, the unstaged files `paths`,
each open, with its hunks `hunks` read when they are some, and `s.txt`
staged; `folds` after the files' own. -/
def placeInput (paths : Array String) (hunks : Option (Array LineHunk) := none)
    (folds : Folds := #[]) (staged : Bool := true) (unmerged : Bool := false) : Input :=
  let unstaged :=
    paths.map fun path => ({ path, state := .changed none (some .modified) } : FileStatus)
  let files :=
    unstaged ++ (if staged then #[treeStaged] else #[]) ++
      if unmerged then #[{ path := "z.txt", state := .conflicted .bothModified }] else #[]
  treeInputOf "r" { head := .branch "main", files }
    (paths.map (fun path => (.file .unstaged path, true)) ++ folds)
    (match hunks with
    | some hunks => paths.map fun path => ((.unstaged, path), readOf hunks)
    | none => #[])

/-- The row `resolve` gives in `after` of the place of the row `row` of
`before`. -/
def followed (before after : Input) (row : Nat) : Option Nat :=
  resolve (render after).nodes (placeOf (render before).nodes row)

/-- The checks of where the cursor goes after an action
(`VersionControl/StatusTree.lean`, "Where the cursor goes after an action"):
the place of a row and the row it resolves to in the tree drawn after. -/
def placeChecks : List Check :=
  [{  name :=
        "criterion 12: a node still drawn after an action is followed to its new row when rows above it changed"
      run :=
        let before := placeInput #["b.txt"]
        let after := placeInput #["a.txt", "b.txt"]
        pure <|
          (render before).nodes[2]? ==
              some (.file .unstaged { path := "b.txt", state := .changed none (some .modified) }) &&
            followed before after 2 == some 3 &&
            followed before after 4 == some 5 },
    { name :=
        "criterion 13: a gone file is replaced by the sibling now at its index in its section, and a gone last file by the sibling before it"
      run :=
        let before := placeInput #["b.txt", "c.txt", "d.txt"]
        pure <|
          followed before (placeInput #["b.txt", "d.txt"]) 3 == some 3 &&
            followed before (placeInput #["b.txt", "c.txt"]) 4 == some 3 &&
            followed before (placeInput #["c.txt", "d.txt"]) 2 == some 2 },
    { name :=
        "criterion 13: a gone hunk is replaced by the hunk now at its index in its file, and a gone only hunk by its file, also while its file's diff is not read"
      run :=
        let before := placeInput #["a.txt"] (some treeHunks)
        let remaining := placeInput #["a.txt"] (some #[secondTreeHunk])
        pure <|
          (render before).nodes[3]?.bind (·.key?) == some (.hunk .unstaged "a.txt" 1) &&
            followed before remaining 3 == some 3 &&
            followed before remaining 10 == some 3 &&
            followed before (placeInput #["a.txt"] (some #[])) 3 == some 2 &&
            followed before (placeInput #["a.txt"]) 10 == some 2 },
    { name :=
        "criterion 13: a gone file whose section is drawn with no file under it, closed, goes to the section's heading"
      run :=
        let before := placeInput #["b.txt"]
        pure <|
          followed before (placeInput #["b.txt"] (folds := #[(.section .unstaged, false)])) 2 ==
            some 1 },
    { name :=
        "a gone section goes to the section now at its index, else the one before it; with no section left, to the head"
      run :=
        let before := placeInput #["b.txt"] (unmerged := true)
        pure <|
          (render before).nodes[3]? == some (.section .staged 1) &&
            followed before (placeInput #["b.txt"] (staged := false) (unmerged := true)) 4 ==
              some 3 &&
            followed before (placeInput #["b.txt"] (staged := false)) 4 == some 1 &&
            followed before (placeInput #[] (staged := false)) 4 == some 0 },
    { name := "a line's place is its hunk's, and the head row has no place, so it resolves to none"
      run :=
        let nodes := (render (treeInput)).nodes
        pure <|
          placeOf nodes 8 == placeOf nodes 5 && placeOf nodes 5 != #[] &&
            placeOf nodes 5 ==
              #[(.section .unstaged, 1), (.file .unstaged "src/a.lean", 0),
                (.hunk .unstaged "src/a.lean" 1, 0)] &&
            placeOf nodes 0 == #[] &&
            resolve nodes #[] == none }]

/-- The checks of the status buffer's tree
(`VersionControl/StatusTree.lean`), on values. -/
def statusTreeChecks : List Check :=
  let make := LineHunk.make
  let criterion := treeInputOf "r@main" VersionControlContract.criterionStatus
  let line (index row : Nat) := Node.line .unstaged treeFile index row
  [{            name :=
                  "criterion 1: a status with untracked, unstaged, staged and conflicted files renders a heading with a count for each section, then its files"
                run :=
                  let text := (render criterion).text
                  saw (text == criterionText) text },
              { name :=
                  "criterion 1: a status with only an unstaged file renders no Untracked, Staged or Unmerged heading; a status with no files says no changes on a head row"
                run :=
                  let only : Status :=
                    { head := .branch "main"
                      files := #[{ path := "u.txt", state := .changed none (some .modified) }] }
                  let none := render (treeInputOf "r@x" { head := .detached })
                  pure <|
                    (render (treeInputOf "r@main" only)).text ==
                        "r@main: on main\nUnstaged changes (1)\n  modified: u.txt\n" &&
                      none.text == "r@x: detached\nno changes\n" &&
                      none.nodes == #[.head, .head] },
              { name :=
                  "a change staged and unstaged is in both sections, a rename changed since is in Staged as a rename and in Unstaged as its change, and a file with no change is in none"
                run :=
                  let both : FileStatus :=
                    { path := "m.txt", state := .changed (some .added) (some .modified) }
                  let moved : FileStatus :=
                    { path := "n.txt", state := .renamed "o.txt" (some .deleted) }
                  let neither : FileStatus := { path := "z.txt", state := .changed none none }
                  let text :=
                    (render
                        (treeInputOf "r"
                          { head := .detached, files := #[both, moved, neither] })).text
                  pure <|
                    sectionsOf #[both, moved, neither] ==
                        #[(.unstaged, #[both, moved]), (.staged, #[both, moved])] &&
                      text ==
                        "r: detached\nUnstaged changes (2)\n  modified: m.txt\n  deleted: n.txt\nStaged changes (2)\n  added: m.txt\n  renamed: n.txt (from o.txt)\n" },
              { name :=
                  "a hunk's header counts context and removed lines on the old side and context and added lines on the new, each start its row plus one, or the row on an empty side"
                run :=
                  pure <|
                    hunkHeader (make 0 0 "" "" "a\nb\n" "") == "@@ -0,0 +1,2 @@" &&
                      hunkHeader (make 5 5 "6\n7\n8\n" "9\n" "nine\n" "10\n") ==
                        "@@ -6,5 +6,5 @@" &&
                      hunkHeader (make 2 2 "a\n" "b\n" "" "") == "@@ -3,2 +3,1 @@" &&
                      hunkHeader (make 0 0 "" "x\n" "" "") == "@@ -1,1 +0,0 @@" &&
                      hunkHeader (make 4 2 "" "x\n" "y\n" "") == "@@ -5,1 +3,1 @@" },
              { name :=
                  "a hunk whose context reaches back over an earlier hunk's change starts where git puts it: the index's row on the index side, and on the other side that row moved only by the earlier hunks wholly before its context, in Unstaged and in Staged"
                run :=
                  let lineHunks := VersionControlContract.lineHunks
                  let index := "x\ny\nz\na\nb\nc\nd\ne\n"
                  let other := "a\nB\nc\nD\ne\n"
                  let unstaged := hunkHeaders .unstaged (lineHunks .stage index other)
                  let staged := hunkHeaders .staged (lineHunks .unstage other index)
                  let shown : FileStatus := { path := "x", state := .changed none (some .modified) }
                  let text :=
                    (render
                        (treeInputOf "r" { head := .branch "main", files := #[shown] }
                          #[(.file .unstaged "x", true)]
                          #[((.unstaged, "x"), readOf (lineHunks .stage index other))])).text
                  saw
                    (unstaged == #["@@ -1,6 +1,3 @@", "@@ -2,7 +2,7 @@", "@@ -4,5 +1,5 @@"] &&
                      staged == #["@@ -1,3 +1,6 @@", "@@ -2,7 +2,7 @@", "@@ -1,5 +4,5 @@"] &&
                      text ==
                        "r: on main\nUnstaged changes (1)\n  modified: x\n@@ -1,6 +1,3 @@\n-x\n-y\n-z\n a\n b\n c\n@@ -2,7 +2,7 @@\n y\n z\n a\n-b\n+B\n c\n d\n e\n@@ -4,5 +1,5 @@\n a\n b\n c\n-d\n+D\n e\n")
                    s!"{repr unstaged} {repr staged} {repr text}" },
              { name :=
                  "a hunk whose context reaches back over no earlier change keeps git's start, its index row moved by every earlier hunk's net lines"
                run :=
                  let lineHunks := VersionControlContract.lineHunks
                  let lettered := "a\nb\nc\nd\ne\nf\ng\nh\n"
                  let grown := "X\nY\na\nb\nc\nd\ne\nf\ng\nH\n"
                  pure <|
                    hunkHeaders .unstaged (lineHunks .stage lettered grown) ==
                        #["@@ -1,3 +1,5 @@", "@@ -5,4 +7,4 @@"] &&
                      hunkHeaders .staged (lineHunks .unstage lettered grown) ==
                        #["@@ -1,3 +1,5 @@", "@@ -5,4 +7,4 @@"] &&
                      hunkHeaders .unstaged treeHunks == #["@@ -1,5 +1,5 @@", "@@ -6,5 +6,5 @@"] &&
                      hunkHeaders .untracked (lineHunks .stage "" "a\nb\n") ==
                        #["@@ -0,0 +1,2 @@"] &&
                      hunkHeaders .unstaged (lineHunks .stage "a\nb\n" "") ==
                        #["@@ -1,2 +0,0 @@"] &&
                      hunkHeaders .unstaged
                          (lineHunks .stage "a\nb\nc\nd\ne\nf\n" "A\nb\nC\nd\ne\nf\n") ==
                        #["@@ -1,4 +1,4 @@", "@@ -1,6 +1,6 @@"] },
              { name :=
                  "a hunk's anchor is its change's row in HEAD in Staged, and in the working file in Unstaged and Untracked, not its first context line's; hunks near the top, or whose context reaches back over an earlier hunk, each keep a row of their own"
                run :=
                  let lineHunks := VersionControlContract.lineHunks
                  let lettered := "a\nb\nc\nd\ne\nf\ng\nh\n"
                  let grown := "X\nY\na\nb\nc\nd\ne\nf\ng\nH\n"
                  let index := "x\ny\nz\na\nb\nc\nd\ne\n"
                  let other := "a\nB\nc\nD\ne\n"
                  pure <|
                    hunkAnchors .unstaged treeHunks == #[1, 8] &&
                      hunkAnchors .unstaged (lineHunks .stage lettered grown) == #[0, 9] &&
                      hunkAnchors .staged (lineHunks .unstage lettered grown) == #[0, 7] &&
                      hunkAnchors .untracked (lineHunks .stage "" "a\nb\n") == #[0] &&
                      hunkAnchors .unstaged
                          (lineHunks .stage "a\nb\nc\nd\ne\nf\n" "A\nb\nC\nd\ne\nf\n") ==
                        #[0, 2] &&
                      hunkAnchors .unstaged (lineHunks .stage index other) == #[0, 1, 3] &&
                      hunkAnchors .staged (lineHunks .unstage other index) == #[0, 1, 3] },
              { name :=
                  "criterion 8: every row of a status with an open file and its two hunks maps to the head, section, file, hunk or line node it renders"
                run :=
                  let rendered := render (treeInput)
                  pure <|
                    treeHunks == #[firstTreeHunk, secondTreeHunk] && rendered.text == treeText &&
                      rendered.nodes.size == (rendered.text.splitOn "\n").length - 1 &&
                      rendered.nodes ==
                        #[.head, .section .untracked 1, .file .untracked treeUntracked,
                          .section .unstaged 1, .file .unstaged treeFile,
                          .hunk .unstaged treeFile 0 1 firstTreeHunk, line 0 0, line 0 1, line 0 2,
                          line 0 3, line 0 4, line 0 5, .hunk .unstaged treeFile 1 8 secondTreeHunk,
                          line 1 0, line 1 1, line 1 2, line 1 3, line 1 4, line 1 5,
                          .section .staged 1, .file .staged treeStaged] },
              { name :=
                  "the spans, sorted and none over another, are the head's branch in vc-status.branch, the headings in vc-status.section, each file row's change kind in vc-status.change and path in vc-status.file, the hunk headers in diff.hunk-header, and the removed and added lines in diff.removed and diff.added, each over its row's bytes"
                run :=
                  let span := rowSpan treeText
                  let piece := pieceSpan treeText
                  pure <|
                    (render (treeInput)).spans ==
                      #[piece 0 "r@main: on " "main" branchFace, span 1 sectionFace,
                        piece 2 "  " "notes.txt" fileFace, span 3 sectionFace,
                        piece 4 "  " "modified" changeFace,
                        piece 4 "  modified: " "src/a.lean" fileFace, span 5 hunkHeaderFace,
                        span 7 removedFace, span 8 addedFace, span 12 hunkHeaderFace,
                        span 16 removedFace, span 17 addedFace, span 19 sectionFace,
                        piece 20 "  " "modified" changeFace,
                        piece 20 "  modified: " "s.txt" fileFace] },
              { name :=
                  "criterion 2: toggle on a closed unstaged file's row opens it and asks for its diff; with its diff read its hunks' rows show under it, and toggle on it again closes it, back to the closed text"
                run :=
                  let closed := treeInputOf "r@main" treeStatus
                  let opened := toggle closed 4
                  let shown :=
                    { closed with
                      folds := opened.folds, diffs := (treeInput).diffs }
                  let again := toggle shown 4
                  pure <|
                    (render closed).text == treeClosedText &&
                      opened.folds == #[(.file .unstaged "src/a.lean", true)] &&
                      opened.fetch == some (.unstaged, treeFile) &&
                      opened.refusal == none &&
                      (render shown).text == treeText &&
                      again.folds == #[] &&
                      again.fetch == none &&
                      (render { shown with folds := again.folds }).text == treeClosedText },
              { name := "toggle on a file whose diff is read opens it without asking for it again"
                run :=
                  let closed := { (treeInput) with folds := #[] }
                  let opened := toggle closed 4
                  pure
                    (opened.fetch == none &&
                      (render { closed with folds := opened.folds }).text == treeText) },
              { name :=
                  "criterion 4: toggle on an unmerged file's row keeps the folds, asks for no diff, and says the file is unmerged"
                run :=
                  let toggled := toggle criterion 9
                  pure <|
                    toggled.folds == criterion.folds && toggled.fetch == none &&
                      toggled.refusal ==
                        some
                          "vc-status-toggle: conflict.txt is unmerged; resolve its conflicts in the file" },
              { name :=
                  "criterion 5: toggle on the Staged changes heading hides its two files and keeps the heading; toggle on it again shows them"
                run :=
                  let hidden := toggle criterion 5
                  let shown := toggle { criterion with folds := hidden.folds } 5
                  pure <|
                    (render { criterion with folds := hidden.folds }).text ==
                        "r@main: on main\nUntracked files (1)\n  untracked.txt\nUnstaged changes (1)\n  modified: unstaged.txt\nStaged changes (2)\nUnmerged (1)\n  both modified: conflict.txt\n" &&
                      (render { criterion with folds := shown.folds }).text == criterionText },
              { name :=
                  "toggle on a hunk's header closes its lines; toggle on a line closes its hunk and puts the cursor on its header; toggle on the head row changes nothing"
                run :=
                  let header := toggle (treeInput) 12
                  let onLine := toggle (treeInput) 8
                  let head := toggle (treeInput) 0
                  let closedFirst := (treeInput).folds.push (.hunk .unstaged "src/a.lean" 1, false)
                  pure <|
                    header.folds ==
                        (treeInput).folds.push (.hunk .unstaged "src/a.lean" 8, false) &&
                      onLine.folds == closedFirst &&
                      onLine.cursor == some 5 &&
                      (render { (treeInput) with folds := closedFirst }).text ==
                        "r@main: on main\nUntracked files (1)\n  notes.txt\nUnstaged changes (1)\n  modified: src/a.lean\n@@ -1,5 +1,5 @@\n@@ -6,5 +6,5 @@\n 6\n 7\n 8\n-9\n+nine\n 10\nStaged changes (1)\n  modified: s.txt\n" &&
                      head == { folds := (treeInput).folds } },
              { name :=
                  "two hunks whose changes start within the first three rows are two nodes: toggle on the second's header closes it and leaves the first open"
                run :=
                  let shown : FileStatus := { path := "x", state := .changed none (some .modified) }
                  let hunks :=
                    VersionControlContract.lineHunks .stage "a\nb\nc\nd\ne\nf\n"
                      "A\nb\nC\nd\ne\nf\n"
                  let input :=
                    treeInputOf "r" { head := .branch "main", files := #[shown] }
                      #[(.file .unstaged "x", true)] #[((.unstaged, "x"), readOf hunks)]
                  let toggled := toggle input 9
                  let text := (render { input with folds := toggled.folds }).text
                  saw
                    ((render input).text ==
                        "r: on main\nUnstaged changes (1)\n  modified: x\n@@ -1,4 +1,4 @@\n-a\n+A\n b\n c\n d\n@@ -1,6 +1,6 @@\n a\n b\n-c\n+C\n d\n e\n f\n" &&
                      toggled.folds ==
                        #[(.file .unstaged "x", true), (.hunk .unstaged "x" 2, false)] &&
                      text ==
                        "r: on main\nUnstaged changes (1)\n  modified: x\n@@ -1,4 +1,4 @@\n-a\n+A\n b\n c\n d\n@@ -1,6 +1,6 @@\n")
                    s!"{repr toggled.folds} {repr text}" },
              { name :=
                  "a hunk is keyed by its change's row on the side staging does not move, even where its context reaches back over an earlier hunk's lines: toggle on the third of three hunks leaves the second open, in Unstaged and in Staged"
                run :=
                  let index := "x\ny\nz\na\nb\nc\nd\ne\n"
                  let other := "a\nB\nc\nD\ne\n"
                  let closesOnlyThird (kind : SectionKind) (state : FileState)
                    (hunks : Array LineHunk) :=
                    let input :=
                      treeInputOf "r" { head := .branch "main", files := #[{ path := "x", state }] }
                        #[(.file kind "x", true)] #[((kind, "x"), readOf hunks)]
                    let toggled := toggle input 19
                    let nodes := (render { input with folds := toggled.folds }).nodes
                    (render input).nodes.size == 26 && nodes.size == 20 &&
                      toggled.folds == #[(.file kind "x", true), (.hunk kind "x" 3, false)]
                  pure <|
                    closesOnlyThird .unstaged (.changed none (some .modified))
                        (VersionControlContract.lineHunks .stage index other) &&
                      closesOnlyThird .staged (.changed (some .modified) none)
                        (VersionControlContract.lineHunks .unstage other index) },
              { name :=
                  "criterion 9: next from each row is the next heading, file or hunk row below, line rows skipping to the next hunk or section; none from the last; a closed hunk's header is a stop"
                run :=
                  let nodes := (render (treeInput)).nodes
                  let closed :=
                    (render (treeInput #[(.hunk .unstaged "src/a.lean" 1, false)])).nodes
                  pure <|
                    (List.range nodes.size).map (nextStop nodes) ==
                        [some 1, some 2, some 3, some 4, some 5, some 12, some 12, some 12, some 12,
                          some 12, some 12, some 12, some 19, some 19, some 19, some 19, some 19,
                          some 19, some 19, some 20, none] &&
                      nextStop closed 5 == some 6 &&
                      nextStop closed 6 == some 13 },
              { name :=
                  "criterion 10: previous from each row is the nearest heading, file or hunk row above; none from the head and the first heading"
                run :=
                  let nodes := (render (treeInput)).nodes
                  pure <|
                    (List.range nodes.size).map (previousStop nodes) ==
                      [none, none, some 1, some 2, some 3, some 4, some 5, some 5, some 5, some 5,
                        some 5, some 5, some 5, some 12, some 12, some 12, some 12, some 12,
                        some 12, some 12, some 19] },
              { name :=
                  "criterion 11: the parent of a line is its hunk's row, of a hunk its file's row, of a file its section's heading; a section and the head have none"
                run :=
                  let nodes := (render (treeInput)).nodes
                  pure <|
                    (List.range nodes.size).map (parentRow nodes) ==
                      [none, none, some 1, none, some 3, some 4, some 5, some 5, some 5, some 5,
                        some 5, some 5, some 4, some 12, some 12, some 12, some 12, some 12,
                        some 12, none, some 19] },
              { name :=
                  "pruning the folds for a new status keeps the sections, files and hunks still in it and drops the rest; pruning a file's hunks drops those whose anchor was not read"
                run :=
                  let folds : Folds :=
                    #[(.section .untracked, false), (.file .unstaged "src/a.lean", true),
                      (.hunk .unstaged "src/a.lean" 0, false), (.file .staged "gone.txt", true),
                      (.hunk .staged "gone.txt" 0, false), (.section .unmerged, false)]
                  let hunks : Folds :=
                    #[(.hunk .unstaged "src/a.lean" 0, false),
                      (.hunk .unstaged "src/a.lean" 5, false),
                      (.hunk .staged "src/a.lean" 0, false), (.file .unstaged "src/a.lean", true)]
                  pure <|
                    folds.prune treeStatus.files == folds.extract 0 3 &&
                      hunks.pruneHunks .unstaged "src/a.lean" #[5] == hunks.extract 1 4 },
              { name :=
                  "a fold set to its default keeps no override: a section open, a file closed, a hunk open"
                run :=
                  let folds : Folds := #[(.section .staged, false)]
                  pure <|
                    folds.set (.section .staged) true == #[] &&
                      folds.set (.file .staged "a") false == folds &&
                      folds.set (.hunk .staged "a" 1) true == folds &&
                      folds.isOpen (.section .staged) == false &&
                      folds.isOpen (.section .unstaged) &&
                      !folds.isOpen (.file .unstaged "a") }] ++
            placeChecks ++ recentTreeChecks ++ upstreamTreeChecks ++ stashTreeChecks ++
    faceTreeChecks

end VersionControlTest
