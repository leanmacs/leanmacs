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

/-- The repository of the stash model checks: `a.txt` and `b.txt` in `HEAD`,
`a.txt` staged as `A`, `b.txt` changed to `B` in the working tree, and
`n.txt` untracked. -/
def stashFixture : VersionControl.Model.Repository :=
  let staged :=
    VersionControlContract.writing
      (VersionControlContract.clean #[("a.txt", "a\n"), ("b.txt", "b\n")]) "a.txt" "A\n"
  VersionControlContract.writing
    (VersionControlContract.writing (VersionControl.Model.Repository.stageOne staged "a.txt")
      "b.txt" "B\n")
    "n.txt" "n\n"

/-- What the model's stash write `op` in `repository` comes to: its reply and
the repository after it. -/
def stashed (op : VersionControl.StashOp) (repository : VersionControl.Model.Repository) :
    Except VersionControl.Error Unit × VersionControl.Model.Repository :=
  VersionControl.Model.handle (.stash op) repository

/-- Whether a reply is a refusal with status `status` whose message starts
with `start`. -/
def refusedSaying (status : Nat) (start : String) : Except VersionControl.Error Unit → Bool
  | .error (.failed (.code code) message) => code == status && message.startsWith start
  | _ => false

/-- The checks of the model's stashes (`VcApiTest/Fake.lean`, "The
stashes"). -/
def stashModelChecks : List Check :=
  let lookup := @VersionControl.Model.lookup
  let ref (repository : VersionControl.Model.Repository) (index : Nat) : VersionControl.StashRef :=
    { index, id := (repository.stashes[index]?.map (·.id)).getD "" }
  [{  name :=
        "a save of both makes the index commit over HEAD's commit and the stash commit over HEAD's commit and it, of the saved index and working tree, lists it first as WIP on main with HEAD's id and subject, and leaves the index and the tracked working files at HEAD, the untracked file kept and HEAD not moved"
      run :=
        pure <|
          let (reply, after) := stashed (.save {}) stashFixture
          let id := (after.stashes[0]?.map (·.id)).getD ""
          reply == .ok () && id == "stash0" &&
            after.stashes == #[{ id := "stash0", message := "WIP on main: head head" }] &&
            lookup after.commits "stash0-index" ==
              some
                { parents := #["head"], files := #[("a.txt", "A\n"), ("b.txt", "b\n")]
                  authored :=
                    { VersionControl.Model.fixedAuthored with
                      subject := "index on main: head head" } } &&
            (lookup after.commits "stash0").map (fun commit => (commit.parents, commit.files)) ==
              some (#["head", "stash0-index"], #[("a.txt", "A\n"), ("b.txt", "B\n")]) &&
            (lookup after.commits "stash0-untracked").isNone &&
            after.status.files == #[{ path := "n.txt", state := .untracked }] &&
            after.headId == "head" &&
            after.parents == stashFixture.parents &&
            after.committed == stashFixture.committed },
    { name :=
        "a save with a message lists it as On main with each run of white space one space; detached, the branch is (no branch); a later save is listed first, under a fresh id"
      run :=
        pure <|
          let (_, once) := stashed (.save { message := "  two\n\tlines  " }) stashFixture
          let again := VersionControlContract.writing once "b.txt" "C\n"
          let (_, twice) := stashed (.save {}) again
          let (_, detached) := stashed (.save {}) { stashFixture with head := .detached }
          once.stashes.map (·.message) == #["On main: two lines"] &&
            twice.stashes.map (·.message) == #["WIP on main: head head", "On main: two lines"] &&
            (twice.stashes[0]?.map (·.id)) != (twice.stashes[1]?.map (·.id)) &&
            detached.stashes.map (·.message) == #["WIP on (no branch): head head"] },
    { name :=
        "an index-only save takes the staged path back to HEAD in the index and the working tree and keeps the unstaged one; its working tree is its index; a worktree-only save keeps the index and puts the working tree back to it"
      run :=
        pure <|
          let (indexReply, index) := stashed (.save { scope := .index }) stashFixture
          let (worktreeReply, worktree) := stashed (.save { scope := .worktree }) stashFixture
          indexReply == .ok () &&
            index.status.files ==
              #[{ path := "b.txt", state := .changed none (some .modified) },
                { path := "n.txt", state := .untracked }] &&
            lookup index.worktree "a.txt" == some "a\n" &&
            (lookup index.commits "stash0").map (·.files) ==
              some #[("a.txt", "A\n"), ("b.txt", "b\n")] &&
            worktreeReply == .ok () &&
            worktree.status.files ==
              #[{ path := "a.txt", state := .changed (some .modified) none },
                { path := "n.txt", state := .untracked }] &&
            (lookup worktree.commits "stash0").map (·.files) ==
              some #[("a.txt", "A\n"), ("b.txt", "B\n")] },
    { name :=
        "with untracked files a save makes a parentless commit of them alone, the stash's third parent, and drops them from the working tree; a staged addition is removed from disk and a staged deletion restored by an index-only save"
      run :=
        pure <|
          let (reply, after) := stashed (.save { includeUntracked := true }) stashFixture
          let added :=
            VersionControl.Model.Repository.stageOne
              (VersionControlContract.removing
                (VersionControlContract.writing (VersionControlContract.clean #[("a.txt", "a\n")])
                  "new.txt" "new\n")
                "a.txt")
              "new.txt"
          let both := VersionControl.Model.Repository.stageOne added "a.txt"
          let (indexReply, index) := stashed (.save { scope := .index }) both
          reply == .ok () &&
            (lookup after.commits "stash0").map (·.parents) ==
              some #["head", "stash0-index", "stash0-untracked"] &&
            (lookup after.commits "stash0-untracked").map
                (fun commit => (commit.parents, commit.files)) ==
              some (#[], #[("n.txt", "n\n")]) &&
            after.status.files == #[] &&
            indexReply == .ok () &&
            index.worktree.qsort (fun a b => decide (a.1 < b.1)) == #[("a.txt", "a\n")] &&
            index.status.files == #[] },
    { name :=
        "a save is refused in git's order: invalid index-only with untracked files; unborn with 128 even when clean; a conflict with 128; nothing to save, untracked files alone not asked for among it, succeeds and changes nothing; index-only with nothing staged with 128; index-only with a path both staged and unstaged with 128, nothing saved"
      run :=
        pure <|
          let clean := VersionControlContract.clean #[("a.txt", "a\n")]
          let unborn : VersionControl.Model.Repository := {}
          let conflicted :=
            { clean with index := #[("a.txt", .conflict (some "a\n") (some "o\n") (some "t\n"))] }
          let untrackedOnly := VersionControlContract.writing clean "n.txt" "n\n"
          let unstagedOnly := VersionControlContract.writing clean "a.txt" "A\n"
          let mixed :=
            VersionControlContract.writing
              (VersionControl.Model.Repository.stageOne unstagedOnly "a.txt") "a.txt" "AA\n"
          let invalidReply :=
            (stashed (.save { scope := .index, includeUntracked := true }) stashFixture).1
          (match invalidReply with
            | .error (.invalid _) => true
            | _ => false) &&
            refusedSaying 128 "You do not have the initial commit yet"
              (stashed (.save {}) unborn).1 &&
            refusedSaying 128 "a.txt: needs merge" (stashed (.save {}) conflicted).1 &&
            stashed (.save {}) clean == (.ok (), clean) &&
            stashed (.save {}) untrackedOnly == (.ok (), untrackedOnly) &&
            stashed (.save { scope := .index }) clean == (.ok (), clean) &&
            refusedSaying 128 "No staged changes"
              (stashed (.save { scope := .index }) unstagedOnly).1 &&
            (stashed (.save { scope := .index }) unstagedOnly).2 == unstagedOnly &&
            refusedSaying 128 "error: a.txt" (stashed (.save { scope := .index }) mixed).1 &&
            (stashed (.save { scope := .index }) mixed).2 == mixed },
    { name :=
        "stashAt names the entry at its place only while it has the id read; another id or a place past the list is staleStash"
      run :=
        pure <|
          let (_, after) := stashed (.save {}) stashFixture
          let at_ (ref : VersionControl.StashRef) :
            Option VersionControl.Stash × Option VersionControl.Error :=
            match after.stashAt ref with
            | .ok stash => (some stash, none)
            | .error error => (none, some error)
          at_ ⟨0, "stash0"⟩ ==
              (some { id := "stash0", message := "WIP on main: head head" }, none) &&
            at_ ⟨0, "other"⟩ == (none, some (.staleStash 0 "other")) &&
            at_ ⟨1, "stash0"⟩ == (none, some (.staleStash 1 "stash0")) },
    { name :=
        "a pop gives back the index and the working tree as they were and drops the entry; an apply keeps it; a drop keeps the stash's commits; a stale ref is refused and nothing changes"
      run :=
        pure <|
          let (_, saved) := stashed (.save { includeUntracked := true }) stashFixture
          let (popReply, popped) := stashed (.pop (ref saved 0)) saved
          let (applyReply, applied) := stashed (.apply (ref saved 0)) saved
          let (dropReply, dropped) := stashed (.drop (ref saved 0)) saved
          let (staleReply, stale) := stashed (.drop ⟨0, "nope"⟩) saved
          popReply == .ok () && popped.status == stashFixture.status && popped.stashes == #[] &&
            applyReply == .ok () &&
            applied.status == stashFixture.status &&
            applied.stashes == saved.stashes &&
            dropReply == .ok () &&
            dropped.stashes == #[] &&
            dropped.commits == saved.commits &&
            staleReply == .error (.staleStash 0 "nope") &&
            stale == saved },
    { name :=
        "an apply is refused in git's order: a conflict with 128; onto another commit with 1; staged changes over a changed index with 128; a local change to a path it changes with 128; an untracked file of it on disk with 128; each keeping the entry"
      run :=
        pure <|
          let (_, saved) := stashed (.save { includeUntracked := true }) stashFixture
          let pop (repository : VersionControl.Model.Repository) :=
            (stashed (.pop (ref saved 0)) repository)
          let conflicted :=
            { saved with
              index :=
                saved.index.map fun (path, entry) =>
                  if path == "a.txt" then (path, .conflict (some "a\n") (some "o\n") (some "t\n"))
                  else (path, entry) }
          let moved := saved.commit "moved"
          let stagedElsewhere :=
            VersionControl.Model.Repository.stageOne
              (VersionControlContract.writing saved "c.txt" "c\n") "c.txt"
          let local_ := VersionControlContract.writing saved "b.txt" "local\n"
          let onDisk := VersionControlContract.writing saved "n.txt" "there\n"
          refusedSaying 128 "error: a.txt: needs merge" (pop conflicted).1 &&
            refusedSaying 1 "error: the model applies" (pop moved).1 &&
            refusedSaying 128 "error: Conflicts in index" (pop stagedElsewhere).1 &&
            refusedSaying 128 "error: Your local changes" (pop local_).1 &&
            (pop local_).2 == local_ &&
            refusedSaying 128 "n.txt already exists" (pop onDisk).1 &&
            (pop onDisk).2.stashes == saved.stashes },
    { name :=
        "the log and the changes of a stash's id read its base, HEAD's commit, and its files, before and after a commit freezes HEAD"
      run :=
        pure <|
          let (_, saved) := stashed (.save {}) stashFixture
          let logged : Except VersionControl.Error (Array VersionControl.LogEntry) :=
            (VersionControl.Model.handle (.log "stash0" 1) saved).1
          let changed : Except VersionControl.Error VersionControl.Changes :=
            (VersionControl.Model.handle (.changes "stash0" "head") saved).1
          let later := saved.commit "later"
          let laterChanged : Except VersionControl.Error VersionControl.Changes :=
            (VersionControl.Model.handle (.changes "stash0" "head") later).1
          let files : Array VersionControl.FileChange :=
            #[{ path := "a.txt", old := some "a\n", new := some "A\n" },
              { path := "b.txt", old := some "b\n", new := some "B\n" }]
          (logged.toOption.map fun entries => entries.map (·.parents)) ==
              some #[#["head", "stash0-index"]] &&
            (changed.toOption.map fun change => (change.base, change.files)) ==
              some ("head", files) &&
            (laterChanged.toOption.map fun change => (change.base, change.files)) ==
              some ("head", files) }]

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

/-- What the model's commit of `spec` in `repository` comes to: its reply and
the repository after it. -/
def committedBy (spec : VersionControl.CommitSpec) (repository : VersionControl.Model.Repository) :
    Except VersionControl.Error Unit × VersionControl.Model.Repository :=
  VersionControl.Model.handle (.commit spec) repository

/-- A repository whose `HEAD`, over the commit `B`, was written by `b` a day
after the fixed time with a message that has a body, `a.txt` staged as
`two`, and the untracked `u.txt`. -/
def amendable : VersionControl.Model.Repository :=
  { committed := #[("a.txt", "one\n")], index := #[("a.txt", .file "two\n")]
    worktree := #[("a.txt", "two\n"), ("u.txt", "u\n")]
    commits := #[("B", { files := #[("a.txt", "zero\n")] })], parents := #["B"]
    headAuthored := { author := "b", time := 1767312000, subject := "head" }
    headMessage := "Head subject\n\nIts body.\n" }

/-- The checks of the model's commit kinds, switches and author, and of a
commit's full message (`VcApiTest/Fake.lean`, "How it answers"). -/
def commitModelChecks : List Check :=
  let messageOf (repository : VersionControl.Model.Repository) :=
    repository.messageOf repository.headId
  [{  name :=
        "the model cleans a message as git's --cleanup=strip does: each line that starts with # dropped, each line's trailing white space dropped, runs of empty lines made one, leading and trailing empty lines dropped, a final line feed; a blank message, or one of # lines alone, is empty"
      run :=
        pure <|
          VersionControl.Model.cleanedOf "\n\n  subject  \n\n\n\nbody\t\r\n\n\n" ==
              "  subject\n\nbody\n" &&
            VersionControl.Model.cleanedOf "\nsubject\n# dropped\n\n#\n\n # kept\nbody # kept\n" ==
              "subject\n\n # kept\nbody # kept\n" &&
            VersionControl.Model.cleanedOf "# one\n\n#two\n" == "" &&
            VersionControl.Model.cleanedOf "one" == "one\n" &&
            VersionControl.Model.cleanedOf " \n\t\n\n" == "" &&
            VersionControl.Model.cleanedOf "" == "" },
    { name :=
        "a new commit is the index over HEAD, its message cleaned, its author the committer's name; HEAD is frozen with its message"
      run :=
        pure <|
          let (reply, after) := committedBy { message := "New\n\n\nbody  \n" } amendable
          reply == .ok () && after.parents == #[amendable.headId] &&
            after.committed == #[("a.txt", "two\n")] &&
            after.index == amendable.index &&
            messageOf after == "New\n\nbody\n" &&
            (after.authoredOf after.headId).author == "a" &&
            (after.authoredOf after.headId).subject == "New" &&
            after.messageOf amendable.headId == amendable.headMessage &&
            (after.authoredOf amendable.headId).author == "b" },
    { name :=
        "an amend replaces HEAD with a commit of the index over HEAD's parents, the message given, HEAD's author and author time"
      run :=
        pure <|
          let (reply, after) := committedBy { kind := .amend, message := "Amended\n" } amendable
          reply == .ok () && after.parents == #["B"] && after.headId != amendable.headId &&
            after.committed == #[("a.txt", "two\n")] &&
            messageOf after == "Amended\n" &&
            after.authoredOf after.headId ==
              { author := "b", time := 1767312000, subject := "Amended" } },
    { name :=
        "an extend replaces HEAD with a commit of the index over HEAD's parents, with HEAD's message"
      run :=
        pure <|
          let (reply, after) := committedBy { kind := .extend, message := "ignored\n" } amendable
          reply == .ok () && after.parents == #["B"] && after.committed == #[("a.txt", "two\n")] &&
            messageOf after == "Head subject\n\nIts body.\n" &&
            (after.authoredOf after.headId).author == "b" },
    { name :=
        "a reword replaces HEAD with a commit of HEAD's tree and the message given, and leaves the index as it was, its switch --all ignored"
      run :=
        pure <|
          let (reply, after) :=
            committedBy { kind := .reword, message := "Reworded\n", flags.all := true }
              { amendable with worktree := #[("a.txt", "three\n")] }
          reply == .ok () && after.parents == #["B"] && after.committed == #[("a.txt", "one\n")] &&
            after.index == amendable.index &&
            messageOf after == "Reworded\n" },
    { name :=
        "a fixup and a squash commit the index over HEAD with fixup! or squash! and the target's subject, and need no message"
      run :=
        pure <|
          let (fixed, fixedAfter) := committedBy { kind := .fixup "B" } amendable
          let (squashed, squashedAfter) := committedBy { kind := .squash "HEAD" } amendable
          fixed == .ok () && fixedAfter.parents == #[amendable.headId] &&
            messageOf fixedAfter == "fixup! B\n" &&
            fixedAfter.committed == #[("a.txt", "two\n")] &&
            squashed == .ok () &&
            messageOf squashedAfter == "squash! Head subject\n" },
    { name :=
        "signing off appends a blank line and Signed-off-by: with the committer, to a message given or made"
      run :=
        pure <|
          let (_, signed) := committedBy { message := "signed\n", flags.signoff := true } amendable
          let (_, fixed) :=
            committedBy { kind := .fixup "B", flags.signoff := true }
              { amendable with committer := "c <c@example.com>" }
          messageOf signed == "signed\n\nSigned-off-by: a <a@example.com>\n" &&
            messageOf fixed == "fixup! B\n\nSigned-off-by: c <c@example.com>\n" },
    { name :=
        "an author given names a new commit's author, and replaces an amended one's name but keeps HEAD's author time"
      run :=
        pure <|
          let (_, made) :=
            committedBy { message := "m\n", author := some "c <c@example.com>" } amendable
          let (_, amended) :=
            committedBy { kind := .amend, message := "m\n", author := some "c <c@example.com>" }
              amendable
          (made.authoredOf made.headId).author == "c" &&
            amended.authoredOf amended.headId ==
              { author := "c", time := 1767312000, subject := "m" } },
    { name :=
        "--all first stages each tracked path as the working tree has it, a conflicted one resolved and one gone removed, and leaves an untracked one out"
      run :=
        pure <|
          let repository : VersionControl.Model.Repository :=
            { committed := #[("a.txt", "a\n"), ("c.txt", "base\n"), ("g.txt", "g\n")]
              index :=
                #[("a.txt", .file "a\n"),
                  ("c.txt", .conflict (some "base\n") (some "ours\n") (some "theirs\n")),
                  ("g.txt", .file "g\n")]
              worktree := #[("a.txt", "changed\n"), ("c.txt", "merged\n"), ("u.txt", "u\n")] }
          let (reply, after) := committedBy { message := "all\n", flags.all := true } repository
          reply == .ok () &&
            after.committed.qsort (fun a b => decide (a.1 < b.1)) ==
              #[("a.txt", "changed\n"), ("c.txt", "merged\n")] &&
            VersionControl.Model.lookup after.index "u.txt" == none },
    { name :=
        "amend, extend and reword on an unborn branch are refused with status 128, and nothing changes"
      run :=
        pure <|
          let unborn : VersionControl.Model.Repository :=
            { index := #[("a.txt", .file "a\n")], worktree := #[("a.txt", "a\n")] }
          [VersionControl.CommitKind.amend, .extend, .reword].all fun kind =>
            committedBy { kind, message := "m\n" } unborn ==
              (.error (.failed (.code 128) "fatal: You have nothing to amend."), unborn) },
    { name :=
        "a fixup of a name that is not a commit is refused with status 128, but after a hook that refuses, which refuses it first, as git runs the hook before it looks the target up"
      run :=
        pure <|
          committedBy { kind := .fixup "nope" } amendable ==
              (.error (.failed (.code 128) "fatal: could not lookup commit 'nope'"), amendable) &&
            (committedBy { kind := .fixup "nope" } { amendable with hook := some "no\n" }).1 ==
              .error (.failed (.code 1) "no") },
    { name :=
        "a hook that refuses is passed with --no-verify, and a conflict is refused with status 128 before the hook"
      run :=
        pure <|
          let hooked := { amendable with hook := some "no\n" }
          let conflicted :=
            { hooked with
              index := #[("a.txt", .conflict (some "one\n") (some "two\n") (some "three\n"))] }
          (committedBy { message := "m\n" } hooked).1 == .error (.failed (.code 1) "no") &&
            (committedBy { message := "m\n", flags.noVerify := true } hooked).1 == .ok () &&
            (committedBy { message := "m\n", flags.noVerify := true } conflicted).1 matches
              .error (.failed (.code 128) _) },
    { name :=
        "a tree equal to its base is refused with status 1 before an empty message is, as git refuses it: nothing to commit over HEAD, and an amend that would make the commit empty over HEAD's parent; --allow-empty lifts both"
      run :=
        pure <|
          let clean := { amendable with index := #[("a.txt", .file "one\n")] }
          let emptied := { amendable with index := #[("a.txt", .file "zero\n")] }
          (committedBy { message := "  \n\n" } clean).1 ==
              .error (.failed (.code 1) "nothing to commit") &&
            (committedBy { kind := .extend } emptied).1 matches .error (.failed (.code 1) _) &&
            (committedBy { kind := .extend } emptied).1 !=
              .error (.failed (.code 1) "nothing to commit") &&
            (committedBy { message := "m\n", flags.allowEmpty := true } clean).1 == .ok () &&
            (committedBy { kind := .extend, flags.allowEmpty := true } emptied).1 == .ok () },
    { name :=
        "a message blank after cleanup, white space or # lines alone, is refused with status 1 for a new commit, an amend and a reword, and nothing changes"
      run :=
        pure <|
          [VersionControl.CommitKind.new, .amend, .reword].all fun kind =>
            ["\n  \n", "# help\n\n#\n"].all fun message =>
              committedBy { kind, message } amendable ==
                (.error (.failed (.code 1) "Aborting commit due to empty commit message."),
                  amendable) },
    { name :=
        "a commit's message is its own when it has one, else its subject and a line feed; HEAD's likewise, and a tag's its name"
      run :=
        pure <|
          let repository : VersionControl.Model.Repository :=
            { VersionControlContract.clean
                #[("a",
                    "a")] with
              commits :=
                #[("C", { files := #[], message := "C subject\n\nbody\n" }),
                  ("D",
                    { files := #[],
                      authored := { VersionControl.Model.fixedAuthored with subject := "dee" } }),
                  ("E", { files := #[] })]
              revisions := #[("v1", #[])] }
          repository.messageOf "C" == "C subject\n\nbody\n" &&
            (repository.authoredOf "C").subject == "C subject" &&
            repository.messageOf "D" == "dee\n" &&
            repository.messageOf "E" == "E\n" &&
            repository.messageOf "head" == "head\n" &&
            repository.messageOf "v1" == "v1\n" &&
            amendable.messageOf "head" == "Head subject\n\nIts body.\n" &&
            (amendable.authoredOf "head").subject == "Head subject" },
    { name :=
        "a full-message read answers the message of the commit its revision names, refuses a name that is not a commit with status 1, and a dashed one before anything"
      run :=
        pure <|
          let read (revision : String) (repository : VersionControl.Model.Repository) :
            Except VersionControl.Error String :=
            (VersionControl.Model.handle (.fullMessage revision) repository).1
          read "HEAD" amendable == .ok "Head subject\n\nIts body.\n" &&
            read "B" amendable == .ok "B\n" &&
            read "nope" amendable == .error (VersionControl.Error.notACommit "nope") &&
            read "HEAD" {} == .error (VersionControl.Error.notACommit "HEAD") &&
            read "-x" amendable matches .error (.invalid _) },
    { name :=
        "a commit request with an invalid author or a dashed target is refused before anything, and nothing changes"
      run :=
        pure <|
          committedBy { message := "m\n", author := some "b" } amendable ==
              (.error (.invalid "b is not Name <email>"), amendable) &&
            (committedBy { kind := .fixup "-x" } amendable).1 matches .error (.invalid _) }]

/-- What the model's answer to `request` in `repository` comes to: its reply
to a write and the repository after it. -/
def wrote (request : VersionControl.Request) (repository : VersionControl.Model.Repository)
    (unit : request.Reply = Except VersionControl.Error Unit := by rfl) :
    Except VersionControl.Error Unit × VersionControl.Model.Repository :=
  let (reply, after) := VersionControl.Model.handle request repository
  (unit ▸ reply, after)

/-- The checks of the model's remotes (`VcApiTest/Fake.lean`, "How it
answers"): the status's upstream, its remote and branch, and divergence, a remote-tracking name and
`@{upstream}` resolved, the remotes, a log range, and what a fetch, a pull
and a push do in each case of their order. -/
def remoteModelChecks : List Check :=
  let behind := VersionControlContract.behindRepository
  let diverged := VersionControlContract.divergedRepository
  let ahead := VersionControlContract.aheadRepository
  let upstreamOf (repository : VersionControl.Model.Repository) := repository.status.upstream
  let fetched (repository : VersionControl.Model.Repository) :=
    (wrote (.fetch { remote := some "origin" }) repository).2
  [{  name :=
        "the model's status names the upstream, its remote and its branch there, ahead and behind as counts of all commits, none of them when its branch is not fetched or HEAD is unborn, no upstream when detached, and a local upstream by its branch's name with no remote"
      run :=
        pure <|
          let origin (divergence : Option VersionControl.Divergence) : VersionControl.Upstream :=
            { name := "origin/main", remote := some "origin", branch := "main", divergence }
          upstreamOf (fetched behind) == some (origin (some ⟨0, 1⟩)) &&
            upstreamOf ahead == some (origin (some ⟨1, 0⟩)) &&
            upstreamOf (fetched diverged) == some (origin (some ⟨1, 1⟩)) &&
            upstreamOf { behind with tracking := #[] } == some (origin none) &&
            upstreamOf
                { behind with
                  committed := #[], index := #[], worktree := #[] } ==
              some (origin none) &&
            upstreamOf { behind with head := .detached } == none &&
            upstreamOf
                { ahead with
                  branches := #[("base", "head")], upstreams := #[("main", ".", "base")] } ==
              some
                { name := "base", remote := none, branch := "base", divergence := some ⟨1, 0⟩ } &&
            upstreamOf
                { ahead with
                  remotes := #[("origin", "r"), ("origin/team", "r")]
                  tracking := #[("origin/team/main", "head")]
                  upstreams := #[("main", "origin", "team/main")] } ==
              some
                { name := "origin/team/main", remote := some "origin", branch := "team/main"
                  divergence := some ⟨1, 0⟩ } &&
            upstreamOf (VersionControlContract.clean #[("a", "a")]) == none },
    { name :=
        "the model resolves a remote-tracking name to its commit and @{upstream} to the upstream's, none with no upstream"
      run :=
        pure <|
          behind.resolve "origin/main" == some "head" &&
            (fetched behind).resolve "@{upstream}" == some "r1" &&
            behind.resolve "mirror/main" == none &&
            (VersionControlContract.clean #[("a", "a")]).resolve "@{upstream}" == none },
    { name :=
        "the model's remotes are in byte order, each with the remote-tracking branches no longer remote name takes, sorted, HEAD left out, and a remote with none"
      run :=
        pure <|
          let repository : VersionControl.Model.Repository :=
            { remotes := #[("origin", "a"), ("origin/x", "b"), ("empty", "c")]
              tracking :=
                #[("origin/main", "head"), ("origin/HEAD", "head"), ("origin/x/dev", "head"),
                  ("origin/b", "head")] }
          repository.remotesOf ==
            #[{ name := "empty" }, { name := "origin", branches := #["b", "main"] },
              { name := "origin/x", branches := #["dev"] }] },
    { name :=
        "the model's log range is the tip's first parents that are not ancestors of the base, newest first, at most the limit, refused as the log refuses a name"
      run :=
        pure <|
          let repository := fetched diverged
          let subjects (base tip : String) (limit : Nat) :=
            (repository.logRangeOf base tip limit).toOption.map (·.map (·.authored.subject))
          subjects "HEAD" "@{upstream}" 10 == some #["r1"] &&
            subjects "@{upstream}" "HEAD" 10 == some #["l1"] &&
            subjects "r1" "HEAD" 0 == some #[] &&
            subjects "l1" "HEAD" 10 == some #[] &&
            repository.logRangeOf "nope" "HEAD" 10 ==
              .error (VersionControl.Error.notACommit "nope") },
    { name :=
        "a fetch in the model makes each branch of the remote's repository its remote-tracking branch; one of a remote that is not there is refused with status 128 and changes nothing; a fetch of every remote fetches each"
      run :=
        pure <|
          let (reply, after) := wrote (.fetch { remote := some "origin" }) behind
          let (nope, unchanged) := wrote (.fetch { remote := some "nope" }) behind
          let (all, everything) := wrote (.fetch {}) behind
          reply == .ok () &&
            VersionControl.Model.lookup after.tracking "origin/main" == some "r1" &&
            VersionControl.Model.lookup after.tracking "mirror/main" == none &&
            nope matches .error (.failed (.code 128) _) &&
            unchanged == behind &&
            all == .ok () &&
            VersionControl.Model.lookup everything.tracking "mirror/main" == some "r1" },
    { name :=
        "a pull in the model is refused detached, unborn and with no upstream with status 128, and with --rebase over a changed tracked file with status 128, each before anything is fetched"
      run :=
        pure <|
          let refused (repository : VersionControl.Model.Repository)
            (spec : VersionControl.PullSpec) :=
            let (reply, after) := wrote (.pull spec) repository
            reply matches .error (.failed (.code 128) _) && after == repository
          refused { behind with head := .detached } {} &&
            refused
              { behind with
                committed := #[], index := #[], worktree := #[] }
              {} &&
            refused { behind with upstreams := #[] } {} &&
            refused (VersionControlContract.writing behind "a.txt" "dirty") { rebase := true } &&
            refused { behind with index := #[("a.txt", .file "staged")] } { rebase := true } },
    { name :=
        "a pull in the model fast-forwards a branch behind its upstream: HEAD the upstream's commit with its parents, files, author and message, each path it changes in the index and working tree, an unrelated dirty file kept, and the fetched remote-tracking branch"
      run :=
        pure <|
          let dirty := VersionControlContract.writing behind "own.txt" "untracked"
          let (reply, after) := wrote (.pull {}) dirty
          reply == .ok () && after.headId == "r1" && after.parents == #["head"] &&
            after.committed == #[("a.txt", "a\n"), ("remote.txt", "remote\n")] &&
            after.indexed? "remote.txt" == some "remote\n" &&
            VersionControl.Model.lookup after.worktree "remote.txt" == some "remote\n" &&
            VersionControl.Model.lookup after.worktree "own.txt" == some "untracked" &&
            VersionControl.Model.lookup after.tracking "origin/main" == some "r1" &&
            (VersionControl.Model.lookup after.commits "head").isSome &&
            (VersionControl.Model.lookup after.commits "r1").isNone &&
            (after.logOf "HEAD" 2).toOption.map (·.map (·.authored.subject)) ==
              some #["r1", "head"] },
    { name :=
        "a pull in the model of a branch level with or ahead of its upstream changes nothing but the fetched branch"
      run :=
        pure <|
          let (reply, after) := wrote (.pull {}) ahead
          reply == .ok () && after == ahead },
    { name :=
        "a pull in the model whose fast-forward changes a path changed in the working tree, staged, or untracked on disk is refused with status 1, the fetched branch kept"
      run :=
        pure <|
          let theirs : VersionControl.Model.Repository :=
            { behind with
              commits :=
                #[("r1",
                    { parents := #["head"]
                      files := #[("a.txt", "theirs\n"), ("remote.txt", "remote\n")] })] }
          let refused (repository : VersionControl.Model.Repository) :=
            let (reply, after) := wrote (.pull {}) repository
            reply matches .error (.failed (.code 1) _) && after.headId == "head" &&
              VersionControl.Model.lookup after.tracking "origin/main" == some "r1"
          refused (VersionControlContract.writing theirs "a.txt" "dirty") &&
            refused { theirs with index := #[("a.txt", .file "staged")] } &&
            refused (VersionControlContract.writing theirs "remote.txt" "mine") },
    { name :=
        "a pull in the model of a diverged branch is refused with status 128 without --rebase, the fetched branch kept; with it HEAD's commits are replayed onto the upstream's under fresh ids, each keeping its author and message"
      run :=
        pure <|
          let (merged, kept) := wrote (.pull {}) diverged
          let (reply, after) := wrote (.pull { rebase := true }) diverged
          merged matches .error (.failed (.code 128) _) && kept.headId == "l1" &&
            VersionControl.Model.lookup kept.tracking "origin/main" == some "r1" &&
            reply == .ok () &&
            after.headId == "l1-rebased" &&
            after.parents == #["r1"] &&
            VersionControl.Model.Repository.sortedFiles after.committed ==
              #[("a.txt", "a\n"), ("local.txt", "local\n"), ("remote.txt", "remote\n")] &&
            (after.authoredOf "l1-rebased").subject == "l1" &&
            after.indexed? "remote.txt" == some "remote\n" },
    { name :=
        "a rebasing pull in the model of a commit changing a path the upstream changed too is refused with status 1"
      run :=
        pure <|
          let both : VersionControl.Model.Repository :=
            { diverged with
              committed := #[("a.txt", "ours\n")], index := #[("a.txt", .file "ours\n")]
              worktree := #[("a.txt", "ours\n")]
              commits :=
                diverged.commits.map fun (id, commit) =>
                  if id == "r1" then (id, { commit with files := #[("a.txt", "theirs\n")] })
                  else (id, commit) }
          (wrote (.pull { rebase := true }) both).1 matches .error (.failed (.code 1) _) },
    { name :=
        "a push in the model to the upstream moves the remote's branch and its remote-tracking branch to HEAD's commit; one already there changes nothing more"
      run :=
        pure <|
          let (reply, after) := wrote (.push {}) ahead
          let (again, same) := wrote (.push {}) after
          reply == .ok () && after.served == #[("r", #[("main", "l1")])] &&
            VersionControl.Model.lookup after.tracking "origin/main" == some "l1" &&
            again == .ok () &&
            same == after },
    { name :=
        "a push in the model with set-upstream makes the target the branch's upstream; without it the upstream stays as it was"
      run :=
        pure <|
          let feature :=
            { ahead with
              head := .branch "feature", upstreams := #[] }
          let (reply, after) :=
            wrote (.push { target := some ⟨"origin", "feature"⟩, setUpstream := true }) feature
          let (plain, without) := wrote (.push { target := some ⟨"origin", "feature"⟩ }) feature
          reply == .ok () && after.upstreams == #[("feature", "origin", "feature")] &&
            VersionControl.Model.lookup after.tracking "origin/feature" == some "l1" &&
            plain == .ok () &&
            without.upstreams == #[] },
    { name :=
        "a push in the model of a branch the remote's has moved past is refused with status 1 unless with --force-with-lease, which forces it only when the remote branch is what its remote-tracking branch holds"
      run :=
        pure <|
          let (plain, plainAfter) := wrote (.push {}) (fetched diverged)
          let (stale, staleAfter) := wrote (.push { forceWithLease := true }) diverged
          let (forced, forcedAfter) := wrote (.push { forceWithLease := true }) (fetched diverged)
          let absent := { ahead with served := #[("r", #[])] }
          let (gone, _) := wrote (.push { forceWithLease := true }) absent
          let (made, _) := wrote (.push { forceWithLease := true }) { absent with tracking := #[] }
          plain matches .error (.failed (.code 1) _) && plainAfter == fetched diverged &&
            stale matches .error (.failed (.code 1) _) &&
            staleAfter == diverged &&
            forced == .ok () &&
            forcedAfter.served == #[("r", #[("main", "l1")])] &&
            gone matches .error (.failed (.code 1) _) &&
            made == .ok () },
    { name :=
        "a push in the model is refused detached with status 128, unborn with 128 to the upstream and 1 elsewhere, with no upstream with 128 and to a remote that is not there with 128, each changing nothing"
      run :=
        pure <|
          let unborn :=
            { behind with
              committed := #[], index := #[], worktree := #[] }
          let refused (status : Nat) (spec : VersionControl.PushSpec)
            (repository : VersionControl.Model.Repository) :=
            let (reply, after) := wrote (.push spec) repository
            reply matches .error (.failed (.code _) _) &&
              (match reply with
              | .error (.failed (.code code) _) => code == status
              | _ => false) &&
              after == repository
          refused 128 {} { behind with head := .detached } &&
            refused 128 { target := some ⟨"origin", "main"⟩ } { behind with head := .detached } &&
            refused 128 {} unborn &&
            refused 1 { target := some ⟨"origin", "main"⟩ } unborn &&
            refused 128 {} { behind with upstreams := #[] } &&
            refused 128 { target := some ⟨"nope", "main"⟩ } behind },
    { name :=
        "a push and a pull in the model to a local upstream move the local branch, and pull it"
      run :=
        pure <|
          let local_ :=
            { ahead with
              branches := #[("base", "head")], upstreams := #[("main", ".", "base")] }
          let (pushed, after) := wrote (.push {}) local_
          let behindLocal :=
            { behind with
              branches := #[("base", "r1")], upstreams := #[("main", ".", "base")] }
          let (pulled, pulledAfter) := wrote (.pull {}) behindLocal
          pushed == .ok () && VersionControl.Model.lookup after.branches "base" == some "l1" &&
            pulled == .ok () &&
            pulledAfter.headId == "r1" }]

/-- The checks of the model's branches (`VcApiTest/Fake.lean`, "The
branches"): the branches' reply, and what each branch write does, its
refusals in git's order. -/
def branchModelChecks : List Check :=
  let base := VersionControlContract.branchRepository
  let failedWith (status : Nat) : Except VersionControl.Error Unit → Bool
    | .error (.failed (.code code) _) => code == status
    | _ => false
  let said (text : String) : Except VersionControl.Error Unit → Bool
    | .error (.failed _ message) => (message.splitOn text).length > 1
    | _ => false
  let tip (repository : VersionControl.Model.Repository) (branch : String) :=
    repository.branchTip branch
  [{  name :=
        "the model's branches are its local branches in byte order, each with its upstream, a local one named ., and its remotes"
      run :=
        pure <|
          ({ base with upstreams := base.upstreams.push ("topic", ".", "main") }).branchesOf ==
            { locals :=
                #[{ name := "main", upstream := some ⟨"origin", "main"⟩ }, { name := "side" },
                  { name := "topic", upstream := some ⟨".", "main"⟩ }]
              remotes :=
                #[{ name := "mirror" }, { name := "origin", branches := #["feature", "main"] }] } },
    { name :=
        "a checkout in the model of a local branch moves HEAD to its commit, takes it out of the other branches and keeps the branch left at its commit; the status's head names it; the checked-out branch changes nothing"
      run :=
        pure <|
          let (reply, after) := wrote (.checkout (.branch "topic")) base
          let (again, same) := wrote (.checkout (.branch "main")) base
          reply == .ok () && after.status.head == .branch "topic" && after.headId == "head" &&
            VersionControl.Model.lookup after.branches "main" == some "l1" &&
            (VersionControl.Model.lookup after.branches "topic").isNone &&
            VersionControl.Model.lookup after.worktree "local.txt" == none &&
            again == .ok () &&
            same == base },
    { name :=
        "a checkout in the model of a name only a remote has, or of a branch checked out in a linked worktree, is refused with status 128 and changes nothing"
      run :=
        pure <|
          let linked := { base with linked := #[{ path := "/w", branch := some "topic" }] }
          let (remoteOnly, after) := wrote (.checkout (.branch "feature")) base
          let (used, usedAfter) := wrote (.checkout (.branch "topic")) linked
          remoteOnly == .error (.failed (.code 128) "fatal: invalid reference: feature") &&
            after == base &&
            used ==
              .error (.failed (.code 128) "fatal: 'topic' is already used by worktree at '/w'") &&
            usedAfter == linked },
    { name :=
        "a checkout in the model of a remote-tracking branch makes a local branch of its name at its commit, tracking it, and checks it out; one not tracked, or whose name a local branch has, is refused with status 128"
      run :=
        pure <|
          let (reply, after) := wrote (.checkout (.remote ⟨"origin", "feature"⟩)) base
          let (gone, goneAfter) := wrote (.checkout (.remote ⟨"origin", "nope"⟩)) base
          let (taken, takenAfter) := wrote (.checkout (.remote ⟨"origin", "main"⟩)) base
          reply == .ok () && after.status.head == .branch "feature" && after.headId == "f1" &&
            after.upstreams.contains ("feature", "origin", "feature") &&
            (after.status.upstream.map (·.name)) == some "origin/feature" &&
            gone ==
              .error (.failed (.code 128) "fatal: invalid reference: refs/remotes/origin/nope") &&
            goneAfter == base &&
            failedWith 128 taken &&
            takenAfter == base },
    { name :=
        "a checkout in the model over a changed file the target changes is refused with status 1, git's local changes message; over an untracked file it would write, git's untracked message; a staged change to a path equal in both commits is carried"
      run :=
        pure <|
          let moved :=
            { base with
              commits :=
                base.commits.push ("t1", { parents := #["head"], files := #[("a.txt", "topic\n")] })
              branches := #[("topic", "t1"), ("side", "s1")] }
          let dirty := VersionControlContract.writing moved "a.txt" "dirty\n"
          let (local_, localAfter) := wrote (.checkout (.branch "topic")) dirty
          let untracked := VersionControlContract.writing base "side.txt" "mine\n"
          let (onDisk, diskAfter) := wrote (.checkout (.branch "side")) untracked
          let staged :=
            { base with
              index := VersionControl.Model.setting base.index "a.txt" (.file "staged\n") }
          let (carried, carriedAfter) := wrote (.checkout (.branch "topic")) staged
          local_ ==
              .error
                (.failed (.code 1)
                  "error: Your local changes to the following files would be overwritten by checkout:\n\ta.txt\nPlease commit your changes or stash them before you switch branches.\nAborting") &&
            localAfter == dirty &&
            said "untracked working tree files would be overwritten by checkout:\n\tside.txt"
              onDisk &&
            diskAfter == untracked &&
            carried == .ok () &&
            carriedAfter.indexed? "a.txt" == some "staged\n" &&
            carriedAfter.status.head == .branch "topic" },
    { name :=
        "a create in the model makes the branch at its start with no upstream; checked out, HEAD moves to it; without checkout a taken name is refused before an unknown start, with it the start first, each with status 128 and no branch made"
      run :=
        pure <|
          let (made, madeAfter) := wrote (.createBranch { name := "new", start := "s1" }) base
          let (switched, switchedAfter) :=
            wrote (.createBranch { name := "new", start := "head", checkout := true }) base
          let (taken, _) := wrote (.createBranch { name := "side", start := "nope" }) base
          let (start, startAfter) :=
            wrote (.createBranch { name := "side", start := "nope", checkout := true }) base
          made == .ok () && tip madeAfter "new" == some "s1" && madeAfter.head == .branch "main" &&
            madeAfter.branchesOf.locals.contains { name := "new" } &&
            switched == .ok () &&
            switchedAfter.head == .branch "new" &&
            switchedAfter.headId == "head" &&
            taken == .error (.failed (.code 128) "fatal: a branch named 'side' already exists") &&
            start == .error (.failed (.code 128) "fatal: invalid reference: nope") &&
            startAfter == base },
    { name :=
        "a rename in the model renames the branch, its upstream carried, the checked-out one in HEAD, and one checked out in a linked worktree there; the same name changes nothing; a missing branch or a taken name is refused with status 128"
      run :=
        pure <|
          let linked :=
            { base with
              linked := #[{ path := "/w", branch := some "side" }]
              upstreams := base.upstreams.push ("side", "origin", "main") }
          let (side, sideAfter) := wrote (.renameBranch "side" "side2") linked
          let (main, mainAfter) := wrote (.renameBranch "main" "trunk") base
          let (same, sameAfter) := wrote (.renameBranch "topic" "topic") base
          let (missing, _) := wrote (.renameBranch "nope" "x") base
          let (taken, _) := wrote (.renameBranch "side" "topic") base
          let unborn : VersionControl.Model.Repository := { head := .branch "main" }
          let (unbornReply, unbornAfter) := wrote (.renameBranch "main" "trunk") unborn
          side == .ok () && tip sideAfter "side2" == some "s1" && (tip sideAfter "side").isNone &&
            sideAfter.upstreams.contains ("side2", "origin", "main") &&
            sideAfter.linked.map (·.branch) == #[some "side2"] &&
            main == .ok () &&
            mainAfter.status.head == .branch "trunk" &&
            (mainAfter.status.upstream.map (·.name)) == some "origin/main" &&
            same == .ok () &&
            sameAfter == base &&
            missing == .error (.failed (.code 128) "fatal: no branch named 'nope'") &&
            taken == .error (.failed (.code 128) "fatal: a branch named 'topic' already exists") &&
            unbornReply == .ok () &&
            unbornAfter.head == .branch "trunk" },
    { name :=
        "criterion 7 on the model: a forced delete removes an unmerged branch and its upstream entry, where the delete without force is refused as not fully merged and keeps both"
      run :=
        pure <|
          let withUpstream := { base with upstreams := base.upstreams.push ("side", ".", "topic") }
          let (refused, kept) := wrote (.deleteBranch { name := "side" }) withUpstream
          let (forced, gone) := wrote (.deleteBranch { name := "side", force := true }) withUpstream
          refused == .error (.notMerged "side" "error: the branch 'side' is not fully merged") &&
            kept == withUpstream &&
            forced == .ok () &&
            !gone.branchNames.contains "side" &&
            !gone.upstreams.any (·.1 == "side") },
    { name :=
        "a delete in the model of a branch merged into HEAD, or merged to its upstream and not HEAD, needs no force; a branch checked out at the root or in a linked worktree is refused with status 1 before a missing one, forced or not; with an unborn HEAD nothing is merged"
      run :=
        pure <|
          let tracked :=
            { base with
              tracking := base.tracking.push ("origin/side", "s1")
              upstreams := base.upstreams.push ("side", "origin", "side") }
          let linked := { base with linked := #[{ path := "/w", branch := some "topic" }] }
          let (topic, _) := wrote (.deleteBranch { name := "topic" }) base
          let (side, _) := wrote (.deleteBranch { name := "side" }) tracked
          let (current, _) := wrote (.deleteBranch { name := "main", force := true }) base
          let (used, _) := wrote (.deleteBranch { name := "topic", force := true }) linked
          let (missing, _) := wrote (.deleteBranch { name := "nope" }) base
          let unborn : VersionControl.Model.Repository :=
            { commits := #[("C", { files := #[] })], branches := #[("b", "C")] }
          let (unbornReply, _) := wrote (.deleteBranch { name := "b" }) unborn
          topic == .ok () && side == .ok () &&
            current ==
              .error
                (.failed (.code 1) "error: cannot delete branch 'main' used by worktree at '/r'") &&
            used ==
              .error
                (.failed (.code 1)
                  "error: cannot delete branch 'topic' used by worktree at '/w'") &&
            missing == .error (.failed (.code 1) "error: branch 'nope' not found") &&
            unbornReply matches .error (.notMerged "b" _) },
    { name :=
        "set upstream in the model sets a remote-tracking or a local upstream; a branch that is not born or an upstream that is not there is refused with status 128; a branch as its own upstream changes nothing"
      run :=
        pure <|
          let (remote, remoteAfter) := wrote (.setUpstream "topic" ⟨"origin", "feature"⟩) base
          let (local_, localAfter) := wrote (.setUpstream "side" ⟨".", "topic"⟩) base
          let (gone, _) := wrote (.setUpstream "topic" ⟨"origin", "nope"⟩) base
          let (goneLocal, _) := wrote (.setUpstream "topic" ⟨".", "nope"⟩) base
          let (missing, _) := wrote (.setUpstream "nope" ⟨"origin", "main"⟩) base
          let (own, ownAfter) := wrote (.setUpstream "topic" ⟨".", "topic"⟩) base
          remote == .ok () && remoteAfter.upstreams.contains ("topic", "origin", "feature") &&
            local_ == .ok () &&
            localAfter.upstreams.contains ("side", ".", "topic") &&
            gone ==
              .error
                (.failed (.code 128)
                  "fatal: the requested upstream branch 'refs/remotes/origin/nope' does not exist") &&
            goneLocal ==
              .error
                (.failed (.code 128)
                  "fatal: the requested upstream branch 'refs/heads/nope' does not exist") &&
            missing == .error (.failed (.code 128) "fatal: branch 'nope' does not exist") &&
            own == .ok () &&
            ownAfter == base },
    { name := "each branch write in the model refuses a dashed name before anything runs"
      run :=
        pure <|
          let (reply, after) := wrote (.renameBranch "side" "-x") base
          reply == .error (.invalid "-x starts with -") && after == base }]

/-- The checks of the model of a repository (`VcApiTest/Fake.lean`): its
status of each state, how it pairs renames, and what its writes do. -/
def versionControlModelChecks : List Check :=
  let pairs : VersionControl.Model.Repository :=
    { committed := #[("a.txt", "x"), ("b.txt", "x"), ("e.txt", "")]
      index := #[("c.txt", .file "x"), ("f.txt", .file ""), ("z.txt", .file "x")]
      worktree := #[("c.txt", "x"), ("f.txt", ""), ("z.txt", "x")] }
  [{            name :=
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
              { name :=
                  "a path deleted in the index and still on disk is a staged deletion and untracked"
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
                      VersionControlContract.writing
                        (VersionControlContract.clean #[("a.txt", "one")]) "a.txt" "two"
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
                      VersionControlContract.writing (VersionControlContract.clean #[("a", "one")])
                        "a" "two"
                    let after :=
                      (VersionControl.Model.Repository.stageOne repository "a").commit "next"
                    let first :=
                      ({ index := #[("a", .file "a")] } : VersionControl.Model.Repository).commit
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
                      VersionControl.Model.handle
                        (.commit { message := "\n  Subject line  \nwraps here\t\n\nbody\n" })
                        repository
                    let reply : Except VersionControl.Error Unit := reply
                    let logged : Except VersionControl.Error (Array VersionControl.LogEntry) :=
                      (VersionControl.Model.handle (.log "HEAD" 2) after).1
                    reply == .ok () &&
                      (logged.toOption.map fun entries => entries.map (·.authored.subject)) ==
                        some #["  Subject line wraps here", "head"] }] ++
            discardModelChecks ++ commitModelChecks ++ remoteModelChecks ++ branchModelChecks ++
    stashModelChecks

end VcApiTest
