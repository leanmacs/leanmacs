import VcApi
import VcApiTest.Check
import VcApiTest.Contract
import VcApiTest.Fake
import VcApiTest.Repositories

/-!
# Model tests: `VcApiTest/Fake.lean`

The model tests of the fake of the interface library `vc-api`, the pure
model of a repository (`VcApiTest/Fake.lean`): `versionControlModelChecks`.
What git's half of the model prints is version control's
(`VersionControlTest.gitModelChecks`). The test driver's root,
`VcApiTest/Model.lean`, runs them; its module doc says what each shows.
-/

namespace VcApiTest

open Editor
open VcApiTest

/-- What the model's discard of `what` in `repository` comes to: its reply
and the repository after it. -/
def discarded (what : VersionControl.Discard) (repository : VersionControl.Model.Repository) :
    Except VersionControl.Error Unit × VersionControl.Model.Repository :=
  VersionControl.Model.handle (.discard what) repository

/-- The checks of the model's `discard` (`VcApiTest/Fake.lean`, "How it
answers"): where a discarded hunk is applied, and what discarding files and
untracked files does. -/
def discardModelChecks : List Check :=
  let worktreeOf (repository : VersionControl.Model.Repository) (path : String) :=
    VersionControl.Model.lookup repository.worktree path
  let twice :=
    VersionControlContract.writing (VersionControlContract.clean #[("a.txt", "c\nx\nc\nx\nc\n")])
      "a.txt" "c\nX\nc\nX\nc\n"
  [{  name :=
        "a discarded hunk whose lines are at neither its row is applied where git looks first: the row below before the row above"
      run :=
        pure <|
          let (reply, after) := discarded (.hunk "a.txt" (.make 0 1 "c\n" "x\n" "X\n" "c\n")) twice
          reply == .ok () && worktreeOf after "a.txt" == some "c\nX\nc\nx\nc\n" },
    { name :=
        "a discarded hunk whose context starts at row 0 matches only at the file's start, and one with no context after only at its end"
      run :=
        pure <|
          let shifted :=
            VersionControlContract.writing (VersionControlContract.clean #[("a.txt", "a\nb\nz\n")])
              "a.txt" "0\na\nB\nz\n"
          let (atStart, startAfter) :=
            discarded (.hunk "a.txt" (.make 0 0 "a\n" "b\n" "B\n" "z\n")) shifted
          let ended :=
            VersionControlContract.writing (VersionControlContract.clean #[("a.txt", "a\nb\n")])
              "a.txt" "a\nB\na\nB\n0\n"
          let (atEnd, endAfter) := discarded (.hunk "a.txt" (.make 0 1 "a\n" "b\n" "B\n" "")) ended
          let last :=
            VersionControlContract.writing (VersionControlContract.clean #[("a.txt", "a\nb\n")])
              "a.txt" "a\nB\na\nB\n"
          let (atLast, lastAfter) := discarded (.hunk "a.txt" (.make 0 1 "a\n" "b\n" "B\n" "")) last
          atStart matches .error (.failed (.code 1) _) && startAfter == shifted &&
            atEnd matches .error (.failed (.code 1) _) &&
            endAfter == ended &&
            atLast == .ok () &&
            worktreeOf lastAfter "a.txt" == some "a\nB\na\nb\n" },
    { name :=
        "a discarded hunk whose lines are nowhere in the working file, or whose file is not there, is refused with status 1, error: patch failed, and nothing changes"
      run :=
        pure <|
          let (nowhere, after) :=
            discarded (.hunk "a.txt" (.make 0 0 "" "nowhere\n" "else\n" "")) twice
          let (missing, gone) := discarded (.hunk "b.txt" (.make 0 1 "c\n" "x\n" "X\n" "c\n")) twice
          nowhere == .error (.failed (.code 1) "error: patch failed: a.txt") && after == twice &&
            missing matches .error (.failed (.code 1) _) &&
            gone == twice },
    { name :=
        "discarding files restores a modified and a deleted working file from the index, and the index is as it was"
      run :=
        pure <|
          let repository : VersionControl.Model.Repository :=
            { committed := #[("a.txt", "one\n"), ("b.txt", "b\n")]
              index := #[("a.txt", .file "two\n"), ("b.txt", .file "b\n")]
              worktree := #[("a.txt", "three\n")] }
          let (reply, after) := discarded (.files #["a.txt", "b.txt"]) repository
          reply == .ok () && worktreeOf after "a.txt" == some "two\n" &&
            worktreeOf after "b.txt" == some "b\n" &&
            after.index == repository.index },
    { name :=
        "discarding files with a path the index lacks or holds in conflict is refused with status 1 as git refuses it, and the paths it holds merged are restored all the same, as git restores them"
      run :=
        pure <|
          let repository : VersionControl.Model.Repository :=
            { committed := #[("a.txt", "a\n"), ("c.txt", "base\n")]
              index :=
                #[("a.txt", .file "a\n"),
                  ("c.txt", .conflict (some "base\n") (some "ours\n") (some "theirs\n"))]
              worktree := #[("a.txt", "x\n"), ("c.txt", "merged\n")] }
          let (lacking, restored) := discarded (.files #["nope.txt", "a.txt"]) repository
          let (conflicted, kept) := discarded (.files #["c.txt", "a.txt"]) repository
          lacking ==
              .error (.failed (.code 1) "git checkout-index: nope.txt is not in the cache") &&
            worktreeOf restored "a.txt" == some "a\n" &&
            conflicted == .error (.failed (.code 1) "git checkout-index: c.txt is unmerged") &&
            worktreeOf kept "c.txt" == some "merged\n" &&
            worktreeOf kept "a.txt" == some "a\n" },
    { name :=
        "discarding untracked paths deletes each the index does not hold, leaves a tracked path as it is, and passes over a path not on disk"
      run :=
        pure <|
          let repository :=
            VersionControlContract.writing
              (VersionControlContract.writing
                (VersionControlContract.writing (VersionControlContract.clean #[("a.txt", "a\n")])
                  "a.txt" "changed\n")
                "u.txt" "u\n")
              "d/u.txt" "d\n"
          let (reply, after) :=
            discarded (.untracked #["u.txt", "d/u.txt", "a.txt", "gone.txt"]) repository
          reply == .ok () && worktreeOf after "u.txt" == none &&
            worktreeOf after "d/u.txt" == none &&
            worktreeOf after "a.txt" == some "changed\n" &&
            after.index == repository.index }]

/-- The checks of the model of a repository (`VcApiTest/Fake.lean`): its
status of each state, how it pairs renames, and what its writes do. -/
def versionControlModelChecks : List Check :=
  let pairs : VersionControl.Model.Repository :=
    { committed := #[("a.txt", "x"), ("b.txt", "x"), ("e.txt", "")]
      index := #[("c.txt", .file "x"), ("f.txt", .file ""), ("z.txt", .file "x")]
      worktree := #[("c.txt", "x"), ("f.txt", ""), ("z.txt", "x")] }
  [{    name :=
          "the model's status of a repository in every state is each file with its state, sorted by path"
        run := pure (mixedRepository.status == mixedStatus) },
      { name :=
          "the model pairs renames as git does: the added paths in path order each take the first deleted path with their content, an empty file among them"
        run :=
          pure <|
            pairs.status.files ==
              #[{ path := "c.txt", state := .renamed "a.txt" none },
                { path := "f.txt", state := .renamed "e.txt" none },
                { path := "z.txt", state := .renamed "b.txt" none }] },
      { name := "a path deleted in the index and still on disk is a staged deletion and untracked"
        run :=
          pure <|
            ({ committed := #[("d.txt", "d")], worktree := #[("d.txt", "d")] } :
                  VersionControl.Model.Repository).status.files ==
              #[{ path := "d.txt", state := .changed (some .deleted) none },
                { path := "d.txt", state := .untracked }] },
      { name := "a path in a rename's origin and on disk is untracked beside the rename"
        run :=
          pure <|
            ({ committed := #[("o.txt", "m")], index := #[("n.txt", .file "m")],
               worktree := #[("n.txt", "m"), ("o.txt", "m")] } :
                  VersionControl.Model.Repository).status.files ==
              #[{ path := "n.txt", state := .renamed "o.txt" none },
                { path := "o.txt", state := .untracked }] },
      { name :=
          "staging a path in neither the index nor the working tree is refused with status 128, and nothing changes"
        run :=
          pure <|
            let repository :=
              VersionControlContract.writing (VersionControlContract.clean #[("a.txt", "one")])
                "a.txt" "two"
            let (reply, after) :=
              VersionControl.Model.handle (.stage #["a.txt", "nope.txt"]) repository
            reply matches .error (.failed (.code 128) _) && after == repository },
      { name :=
          "the model resolves HEAD and the checked-out branch to HEAD's commit while it is born, a branch to its commit, a tag and a commit's id to themselves, and nothing else"
        run :=
          pure <|
            let repository : VersionControl.Model.Repository :=
              { VersionControlContract.clean
                  #[("a", "a")] with
                commits := #[("C", { files := #[] })], branches := #[("b", "C")]
                revisions := #[("v1", #[])] }
            let unborn : VersionControl.Model.Repository := {}
            ["HEAD", "main", "b", "v1", "C", "nope"].map repository.resolve ==
                [some "head", some "head", some "C", some "v1", some "C", none] &&
              unborn.resolve "HEAD" == none &&
              unborn.resolve "main" == none },
      { name :=
          "the model's merge base is the first of one commit's ancestors, breadth-first, that is the other's, and none for two with no common ancestor"
        run :=
          pure <|
            let repository :=
              VersionControlContract.forked #[] #[]
                #[("F", { parents := #["B"], files := #[] }),
                  ("G", { parents := #["F"], files := #[] }), ("L", { files := #[] })]
                #[]
            repository.ancestors "G" == #["G", "F", "B"] &&
              repository.mergeBase "G" "head" == some "B" &&
              repository.mergeBase "head" "G" == some "B" &&
              repository.mergeBase "F" "G" == some "F" &&
              repository.mergeBase "L" "G" == none },
      { name :=
          "a commit in the model freezes HEAD's commit with its parents and who wrote it, and HEAD becomes a new commit whose parent it is, with the subject given; on an unborn branch nothing is frozen"
        run :=
          pure <|
            let repository :=
              VersionControlContract.writing (VersionControlContract.clean #[("a", "one")]) "a"
                "two"
            let after := (VersionControl.Model.Repository.stageOne repository "a").commit "next"
            let first := ({ index := #[("a", .file "a")] } : VersionControl.Model.Repository).commit
            after.commits ==
                #[("head",
                    { files := #[("a", "one")]
                      authored :=
                        { VersionControl.Model.fixedAuthored with subject := "head" } })] &&
              after.parents == #["head"] &&
              after.headId != "head" &&
              after.committed == #[("a", "two")] &&
              after.headAuthored.subject == "next" &&
              first.commits == #[] &&
              first.committed == #[("a", "a")] &&
              first.headAuthored.subject == "commit" },
      { name :=
          "a commit request keeps its message's subject as git's %s gives it: the first paragraph after any blank lines, each line's trailing white space dropped, its lines joined by a space"
        run :=
          pure <|
            let repository : VersionControl.Model.Repository :=
              { committed := #[("a", "one")], index := #[("a", .file "two")]
                worktree := #[("a", "two")] }
            let (reply, after) :=
              VersionControl.Model.handle (.commit "\n  Subject line  \nwraps here\t\n\nbody\n")
                repository
            let reply : Except VersionControl.Error Unit := reply
            let logged : Except VersionControl.Error (Array VersionControl.LogEntry) :=
              (VersionControl.Model.handle (.log "HEAD" 2) after).1
            reply == .ok () &&
              (logged.toOption.map fun entries => entries.map (·.authored.subject)) ==
                some #["  Subject line wraps here", "head"] }] ++
    discardModelChecks

end VcApiTest
