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
        "the model cleans a message as git's --cleanup=whitespace does: each line's trailing white space dropped, runs of empty lines made one, leading and trailing empty lines dropped, a final line feed; a blank message is empty"
      run :=
        pure <|
          VersionControl.Model.cleanedOf "\n\n  subject  \n\n\n\nbody\t\r\n\n\n" ==
              "  subject\n\nbody\n" &&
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
        "a message blank after cleanup is refused with status 1 for a new commit, an amend and a reword, and nothing changes"
      run :=
        pure <|
          [VersionControl.CommitKind.new, .amend, .reword].all fun kind =>
            committedBy { kind, message := "\n  \n" } amendable ==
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

/-- The checks of the model of a repository (`VcApiTest/Fake.lean`): its
status of each state, how it pairs renames, and what its writes do. -/
def versionControlModelChecks : List Check :=
  let pairs : VersionControl.Model.Repository :=
    { committed := #[("a.txt", "x"), ("b.txt", "x"), ("e.txt", "")]
      index := #[("c.txt", .file "x"), ("f.txt", .file ""), ("z.txt", .file "x")]
      worktree := #[("c.txt", "x"), ("f.txt", ""), ("z.txt", "x")] }
  [{        name :=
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
                    (.commit { message := "\n  Subject line  \nwraps here\t\n\nbody\n" }) repository
                let reply : Except VersionControl.Error Unit := reply
                let logged : Except VersionControl.Error (Array VersionControl.LogEntry) :=
                  (VersionControl.Model.handle (.log "HEAD" 2) after).1
                reply == .ok () &&
                  (logged.toOption.map fun entries => entries.map (·.authored.subject)) ==
                    some #["  Subject line wraps here", "head"] }] ++
        discardModelChecks ++ commitModelChecks ++ remoteModelChecks

end VcApiTest
