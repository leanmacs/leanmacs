import Editor.Extension
import Editor.Job.Model
import VcApi
import VcApiTest.Check
import VcApiTest.Contract
import VcApiTest.Fake

/-!
# Model tests: `VcApi.lean`

`vcApiChecks`: the interface library `vc-api`'s choice of a backend
(`VcApi.connect?`), its names, its fake's backend over the model, and its
registration check biting on packages that leave something out. The test
driver's root, `VcApiTest/Model.lean`, runs them; its module doc says what
each shows. The port's own contract over the model is
`versionControlContractFailures` (`VcApiTest/VcApiTest/Contract.lean`).
-/

namespace VcApiTest

open Editor

/-- A backend named `name` over the model of a repository on `branch`, its
handler the model's (`VcApiTest.backend`). -/
def namedBackend (name branch : String) : VcApi.Backend :=
  { VcApiTest.backend { head := .branch branch } with name }

/-- The branch the handler `connect` makes answers for `HEAD`'s status, run
on the model; `none` when there is no connection or the read fails. -/
def branchThrough (connect : Option (String → System.FilePath → VersionControl.Handler)) :
    Option String := do
  let connect ← connect
  match ((connect "git" "/r" .status : JobM _).runModel {}).1 with
  | .finished (.ok status) =>
    match status.head with
    | .branch name =>
      some name
    | .detached =>
      none
  | _ =>
    none

/-- A package named `name` that registers each of `backends` and, when
`jobs` is true, a job under each gutter job name, and the segment `review`
when `segment` is true. -/
def vcRegistering (name : String) (backends : List VcApi.Backend) (jobs : Bool := true)
    (segment : Bool := true) : Package :=
  { name
    setup := do
      for backend in backends do
        Extension.add backend
      if jobs then
        for job in VcApi.gutterJobs do
          workJob job fun _ _ => pure (pure ())
      if segment then
        defineSegment VcApi.reviewSegmentName fun _ => #[] }

/-- Whether every check of the registration contract over `packages` holds. -/
def vcKeeps (packages : Array Package) : Bool :=
  (VcApiTest.registrationChecks packages).all (·.2)

/-- `tenLines` with rows 1 (`2`) and 2 (`3`) changed to `two` and `three`:
one hunk of two removed and two added lines. -/
def twoByTwo : String :=
  VersionControlContract.lineSet
    (VersionControlContract.lineSet VersionControlContract.tenLines 1 "two\n") 2 "three\n"

/-- The one hunk of `twoByTwo` against `tenLines`, going `side`. -/
def twoByTwoHunk (side : VersionControl.HunkSide) : Option VersionControl.LineHunk :=
  (VersionControlContract.lineHunks side VersionControlContract.tenLines twoByTwo)[0]?

/-- The checks of `vc-api`'s hunk helpers (`VcApi.lean`, "Hunks"): a hunk
located to discard, and partial hunks staged, unstaged and discarded through
the model. -/
def hunkHelperChecks : List Check :=
  let lineSet := VersionControlContract.lineSet
  let tenLines := VersionControlContract.tenLines
  let modified :=
    VersionControlContract.writing (VersionControlContract.clean #[("a.txt", tenLines)]) "a.txt"
      twoByTwo
  [{  name :=
        "a partial hunk to stage, of removed[0] and added[1] of a hunk of two and two, staged on the model, leaves the index with removed[0] gone, removed[1] kept, added[1] present and added[0] absent"
      run :=
        pure <|
          match (twoByTwoHunk .stage).bind (·.partial .stage #[0] #[1]) with
          | none => false
          | some hunk =>
            let (reply, after) := VersionControl.Model.handle (.stageHunk "a.txt" hunk) modified
            let reply : Except VersionControl.Error Unit := reply
            reply == .ok () &&
              after.indexed? "a.txt" == some (lineSet (lineSet tenLines 1 "3\n") 2 "three\n") },
    { name :=
        "a partial hunk to unstage, unstaged on the model's index, and one to discard, discarded from its working file, each change exactly the selected lines: removed[0] back, added[1] gone, added[0] kept"
      run :=
        pure <|
          let expected := lineSet tenLines 2 "two\n"
          let unstaged :=
            match (twoByTwoHunk .unstage).bind (·.partial .unstage #[0] #[1]) with
            | none => false
            | some hunk =>
              let repository : VersionControl.Model.Repository :=
                { committed := #[("a.txt", tenLines)], index := #[("a.txt", .file twoByTwo)]
                  worktree := #[("a.txt", twoByTwo)] }
              let (reply, after) :=
                VersionControl.Model.handle (.unstageHunk "a.txt" hunk) repository
              let reply : Except VersionControl.Error Unit := reply
              reply == .ok () && after.indexed? "a.txt" == some expected
          let discarded :=
            match (twoByTwoHunk .discard).bind (·.partial .discard #[0] #[1]) with
            | none => false
            | some hunk =>
              let (reply, after) :=
                VersionControl.Model.handle (.discard (.hunk "a.txt" hunk)) modified
              let reply : Except VersionControl.Error Unit := reply
              reply == .ok () &&
                VersionControl.Model.lookup after.worktree "a.txt" == some expected &&
                after.indexed? "a.txt" == some tenLines
          unstaged && discarded },
    { name :=
        "a partial hunk is none when no removed or added line is selected, indices out of range ignored, and when a line without a line feed would come before another; selecting every changed line gives the hunk itself"
      run :=
        pure <|
          let hunk := (twoByTwoHunk .stage).getD (VersionControl.LineHunk.make 0 0 "" "" "" "")
          let ending := VersionControl.LineHunk.make 2 2 "b\n" "c" "C" ""
          hunk.removed.size == 2 && hunk.added.size == 2 && hunk.partial .stage #[] #[] == none &&
            hunk.partial .stage #[5] #[7] == none &&
            hunk.partial .discard #[] #[] == none &&
            ending.partial .stage #[] #[0] == none &&
            ending.partial .unstage #[0] #[] == none &&
            ending.partial .discard #[0] #[] == none &&
            ending.partial .stage #[0] #[0] == some ending &&
            hunk.partial .stage #[0, 1] #[0, 1] == some hunk &&
            hunk.partial .unstage #[0, 1] #[0, 1] == some hunk },
    { name :=
        "of two changes three lines apart, a hunk located to discard takes its context from the new text, the working file, and one located to stage from the old, the index"
      run :=
        pure <|
          let new := lineSet (lineSet tenLines 1 "two\n") 4 "five\n"
          let discarding := VersionControlContract.lineHunks .discard tenLines new
          let staging := VersionControlContract.lineHunks .stage tenLines new
          discarding.map (·.after) == #[#["3\n", "4\n", "five\n"], #["6\n", "7\n", "8\n"]] &&
            discarding.map (·.before) == #[#["1\n"], #["two\n", "3\n", "4\n"]] &&
            staging.map (·.after) == #[#["3\n", "4\n", "5\n"], #["6\n", "7\n", "8\n"]] &&
            staging.map (·.before) == #[#["1\n"], #["2\n", "3\n", "4\n"]] &&
            discarding.map (·.removed) == staging.map (·.removed) &&
            discarding.map (·.added) == staging.map (·.added) }]

/-- The checks of `vc-api` (`VcApi.lean`). -/
def vcApiChecks : List Check :=
  hunkHelperChecks ++
    [{  name :=
          "the backend point is a choice by the name git: a consumer connects through the latest backend named git, so config's git, registered after a package's, is the one used; a backend of another name, registered after it, is not; with no git backend, one of another name alone or none at all, it has no connection"
        run :=
          pure <|
            branchThrough
                  (VcApi.connect? #[namedBackend "git" "package", namedBackend "git" "config"]) ==
                some "config" &&
              branchThrough
                  (VcApi.connect? #[namedBackend "git" "package", namedBackend "jj" "config"]) ==
                some "package" &&
              branchThrough (VcApi.connect? #[namedBackend "git" "package"]) == some "package" &&
              (VcApi.connect? #[namedBackend "jj" "config"]).isNone &&
              (VcApi.connect? #[]).isNone },
      { name :=
          "the gutter's job names are the core's (`Gutter.headJob`, `.diffJob`, `.refsJob`), the review segment's name is the one the mode line's default order names, and the backend the implementation registers is called git"
        run :=
          pure <|
            VcApi.gutterJobs == #[Gutter.headJob, Gutter.diffJob, Gutter.refsJob] &&
              VcApi.reviewSegmentName == "review" &&
              ModeLine.Order.standard.left.contains VcApi.reviewSegmentName &&
              VcApi.gitBackendName == "git" },
      { name :=
          "the fake's backend answers every request from the model of its repository: its status is the model's"
        run :=
          pure <|
            let repository := VersionControlContract.clean #[("a.txt", "a\n")]
            match
              (((VcApiTest.backend repository).connect "git" "/r" .status : JobM _).runModel
                  {}).1 with
            | .finished (.ok status) => status == repository.status
            | _ => false },
      { name :=
          "the registration contract holds of a package that registers the backend git, the three gutter jobs and the review segment, split over two packages too"
        run :=
          pure <|
            vcKeeps #[vcRegistering "vc" [namedBackend "git" "main"]] &&
              vcKeeps
                #[vcRegistering "vc" [namedBackend "git" "main"] (jobs := false),
                  vcRegistering "vc-gutter" [] (segment := false)] },
      { name :=
          "the registration contract fails a package that registers no backend, one whose backend is not called git, one with no gutter jobs, and one with no review segment"
        run :=
          pure <|
            !vcKeeps #[vcRegistering "vc" []] &&
              !vcKeeps #[vcRegistering "vc" [namedBackend "jj" "main"]] &&
              !vcKeeps #[vcRegistering "vc" [namedBackend "git" "main"] (jobs := false)] &&
              !vcKeeps #[vcRegistering "vc" [namedBackend "git" "main"] (segment := false)] },
      { name :=
          "a commit is refused before anything runs for a fixup or squash target that starts with -, and for an author that is not Name <email>; a well-formed author and target pass; a full-message read of a dashed revision is refused"
        run :=
          pure <|
            let invalid (spec : VersionControl.CommitSpec) :=
              (VersionControl.Request.commit spec).invalid?
            invalid { kind := .fixup "-x" } == some "-x starts with -" &&
              invalid { kind := .squash "--all" } == some "--all starts with -" &&
              invalid { author := some "b" } == some "b is not Name <email>" &&
              invalid { author := some " <b@example.com>" } ==
                some " <b@example.com> is not Name <email>" &&
              invalid { author := some "b <b@example.com" } ==
                some "b <b@example.com is not Name <email>" &&
              invalid { author := some "b <b@example.com>", kind := .fixup "abc123" } == none &&
              invalid { message := "-m\n", kind := .amend } == none &&
              (VersionControl.Request.fullMessage "-x").invalid? == some "-x starts with -" &&
              (VersionControl.Request.fullMessage "HEAD").invalid? == none },
      { name :=
          "a fetch of a dashed remote, a push to a dashed remote or branch and a log range of a dashed name are refused before anything runs; a well-formed fetch, push and range, a fetch of every remote, a push to the upstream and a pull are not"
        run :=
          pure <|
            let invalid (request : VersionControl.Request) := request.invalid?
            invalid (.fetch { remote := some "-o" }) == some "-o starts with -" &&
              invalid (.push { target := some ⟨"-o", "main"⟩ }) == some "-o starts with -" &&
              invalid (.push { target := some ⟨"origin", "--all"⟩ }) ==
                some "--all starts with -" &&
              invalid (.logRange "-x" "HEAD" 10) == some "-x starts with -" &&
              invalid (.logRange "HEAD" "-y" 10) == some "-y starts with -" &&
              invalid (.fetch { remote := some "origin" }) == none &&
              invalid (.fetch {}) == none &&
              invalid (.push { target := some ⟨"origin", "feature"⟩, forceWithLease := true }) ==
                none &&
              invalid (.push {}) == none &&
              invalid (.pull { rebase := true }) == none &&
              invalid (.logRange "HEAD" "@{upstream}" 10) == none &&
              invalid .remotes == none },
      { name :=
          "a checkout, a create, a rename, a delete and a set upstream of a dashed name are refused before anything runs, each of their names; well-formed ones are not, nor the branches"
        run :=
          pure <|
            let invalid (request : VersionControl.Request) := request.invalid?
            invalid (.checkout (.branch "-b")) == some "-b starts with -" &&
              invalid (.checkout (.remote ⟨"-o", "main"⟩)) == some "-o starts with -" &&
              invalid (.checkout (.remote ⟨"origin", "-m"⟩)) == some "-m starts with -" &&
              invalid (.createBranch { name := "-n" }) == some "-n starts with -" &&
              invalid (.createBranch { name := "n", start := "-s" }) == some "-s starts with -" &&
              invalid (.renameBranch "-o" "n") == some "-o starts with -" &&
              invalid (.renameBranch "o" "-n") == some "-n starts with -" &&
              invalid (.deleteBranch { name := "-d", force := true }) == some "-d starts with -" &&
              invalid (.setUpstream "-b" ⟨"origin", "main"⟩) == some "-b starts with -" &&
              invalid (.setUpstream "b" ⟨"-o", "main"⟩) == some "-o starts with -" &&
              invalid (.setUpstream "b" ⟨"origin", "-m"⟩) == some "-m starts with -" &&
              invalid (.checkout (.branch "topic")) == none &&
              invalid (.checkout (.remote ⟨"origin", "feature"⟩)) == none &&
              invalid (.createBranch { name := "n", start := "HEAD", checkout := true }) == none &&
              invalid (.renameBranch "o" "n") == none &&
              invalid (.deleteBranch { name := "d" }) == none &&
              invalid (.setUpstream "b" ⟨".", "main"⟩) == none &&
              invalid .branches == none },
      { name := "a branch not fully merged is said as one"
        run :=
          pure <|
            (VersionControl.Error.notMerged "side"
                  "error: the branch 'side' is not fully merged").describe ==
              "side is not fully merged" },
      { name :=
          "an index-only stash with untracked files is refused before anything runs; a dashed message is not, nor any other save, an apply, a pop, a drop or the stashes"
        run :=
          pure <|
            let invalid (request : VersionControl.Request) := request.invalid?
            invalid (.stash (.save { scope := .index, includeUntracked := true })) ==
                some "an index-only stash takes no untracked files" &&
              invalid (.stash (.save { message := "-m" })) == none &&
              invalid (.stash (.save { scope := .index, message := "--all" })) == none &&
              invalid (.stash (.save { scope := .worktree, includeUntracked := true })) == none &&
              invalid (.stash (.save { includeUntracked := true })) == none &&
              invalid (.stash (.apply ⟨0, "-x"⟩)) == none &&
              invalid (.stash (.pop ⟨1, "abc"⟩)) == none &&
              invalid (.stash (.drop ⟨2, "abc"⟩)) == none &&
              invalid .stashes == none },
      { name := "a stash that is no longer the entry it was read as is said by its place and id"
        run :=
          pure <| (VersionControl.Error.staleStash 1 "abc").describe == "stash@{1} is not abc" }]

end VcApiTest
