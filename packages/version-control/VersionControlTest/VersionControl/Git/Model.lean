import VcApiTest.Contract
import VcApiTest.Fake
import VersionControl.HistoryRead
import VersionControl.Plumbing
import VersionControl.StatusTree
import VersionControlTest.Check
import VersionControlTest.Git.Model
import VersionControlTest.Support.Git

/-!
# Model tests: `VersionControlTest/Git/Model.lean`

The model tests of git's half of the repository model
(`VersionControlTest/Git/Model.lean`): `gitModelChecks`, that the real
parsers read what its printers print as the model's status and log, and
that its job model resolves `HEAD` as git does. The test
driver's root, `VersionControlTest/Model.lean`, runs them; its module doc
says what each shows.
-/

namespace VersionControlTest

open Editor
open VcApiTest

/-- The checks of git's half of the repository model: the real parsers
(`VersionControl/Porcelain.lean`, `VersionControl/Plumbing.lean`) read what
the printers print (`Repository.porcelain`,
`Repository.upstreamConfigPrinted`) as the model's status. -/
def gitModelChecks : List Check :=
  let pairs : VersionControl.Model.Repository :=
    { committed := #[("a.txt", "x"), ("b.txt", "x"), ("e.txt", "")]
      index := #[("c.txt", .file "x"), ("f.txt", .file ""), ("z.txt", .file "x")]
      worktree := #[("c.txt", "x"), ("f.txt", ""), ("z.txt", "x")] }
  let printed (repository : VersionControl.Model.Repository) : Bool :=
    (gitStatus (repository.jobModel "git" "/r")).1 == .finished (.ok repository.status)
  [{  name := "the real parser reads what the model prints as the model's status, in every state"
      run :=
        pure <|
          printed mixedRepository && printed pairs &&
            printed { mixedRepository with head := .detached } &&
            printed { index := #[("a.txt", .file "a")], worktree := #[("a.txt", "a")] } },
    { name :=
        "the real parser reads what the model prints as the model's status, for every repository of the contract"
      run :=
        pure (VersionControlContract.properties.all fun property => printed property.repository) },
    { name :=
        "the real log parser reads what the model prints of HEAD's log as the model's log, for every repository of the contract with a commit, at most the limit given"
      run :=
        pure <|
          let logged (repository : VersionControl.Model.Repository) (limit : Nat) : Bool :=
            (VersionControl.HistoryRead.parseLog (repository.logPrinted limit)).toOption ==
              (repository.logOf "HEAD" limit).toOption
          VersionControlContract.properties.all
              (fun property =>
                property.repository.committed.isEmpty || logged property.repository 10) &&
            logged VersionControlContract.historyRepository 2 &&
            (VersionControl.HistoryRead.parseLog
                    (VersionControlContract.historyRepository.logPrinted 2)).toOption.map
                (·.size) ==
              some 2 },
    { name :=
        "the job model resolves HEAD as git's rev-parse does: it prints HEAD's id on a born branch, and exits 1 on an unborn one, which the git implementation reads as not a commit"
      run :=
        pure <|
          let resolved (repository : VersionControl.Model.Repository) :=
            ((VersionControl.Git.resolveIn "git" "/r" "HEAD" :
                    JobM (Except VersionControl.Error String)).runModel
                (repository.jobModel "git" "/r")).1
          let born := VersionControlContract.clean #[("a.txt", "a\n")]
          resolved born == .finished (.ok born.headId) &&
            resolved { index := #[("a.txt", .file "a\n")] } ==
              .finished (.error (VersionControl.Error.notACommit "HEAD")) },
    { name :=
        "the git implementation's log of HEAD at the recent read's limit, on the job model, is the model's log, through the resolve and the log scripts"
      run :=
        pure <|
          let repository := VersionControlContract.historyRepository
          let limit := VersionControl.StatusTree.recentLimit
          let logged : Job.Outcome (Except VersionControl.Error (Array VersionControl.LogEntry)) :=
            ((VersionControl.Git.handler "git" "/r" (.log "HEAD" limit) :
                    JobM (Except VersionControl.Error (Array VersionControl.LogEntry))).runModel
                (repository.jobModel "git" "/r")).1
          logged == .finished (repository.logOf "HEAD" limit) },
    { name :=
        "the real parsers read what the model prints of a branch with an upstream as the model's status, its remote and branch as configured: behind, diverged, not fetched, a branch whose name holds / on a remote, a local upstream, an unborn branch's, and none"
      run :=
        pure <|
          let fetched (repository : VersionControl.Model.Repository) :=
            (VersionControl.Model.handle (.fetch { remote := some "origin" }) repository).2
          [fetched VersionControlContract.behindRepository,
                fetched VersionControlContract.divergedRepository,
                { VersionControlContract.behindRepository with tracking := #[] },
                VersionControlContract.aheadRepository,
                { VersionControlContract.aheadRepository with
                  remotes := #[("origin", "r"), ("origin/team", "r")]
                  tracking := #[("origin/team/main", "head")]
                  upstreams :=
                    #[("main", "origin", "team/main"), ("other", "origin/team", "main")] },
                { VersionControlContract.aheadRepository with
                  branches := #[("base", "head")], upstreams := #[("main", ".", "base")] },
                { VersionControlContract.behindRepository with
                  committed := #[], index := #[], worktree := #[] },
                VersionControlContract.clean #[("a.txt", "a\n")]].all
            printed },
    { name :=
        "the real readers read what the model prints of a log range, of the remotes and of a branch's upstream as the model's own"
      run :=
        pure <|
          let repository :=
            (VersionControl.Model.handle (.fetch {}) VersionControlContract.divergedRepository).2
          let local_ :=
            { repository with
              branches := #[("loc", "head")]
              upstreams := repository.upstreams.push ("loc", ".", "main") }
          let upstreamOf (repository : VersionControl.Model.Repository) (branch : String) :=
            (VersionControl.Plumbing.parseUpstream (repository.upstreamPrinted branch)).toOption
          (VersionControl.HistoryRead.parseLog
                  (repository.logRangePrinted "HEAD" "@{upstream}" 10)).toOption ==
              (repository.logRangeOf "HEAD" "@{upstream}" 10).toOption &&
            (VersionControl.HistoryRead.parseLog
                  (repository.logRangePrinted "@{upstream}" "HEAD" 10)).toOption ==
              (repository.logRangeOf "@{upstream}" "HEAD" 10).toOption &&
            (VersionControl.Plumbing.parseRemotes repository.remotesPrinted
                  repository.remoteRefsPrinted).toOption ==
              some repository.remotesOf &&
            upstreamOf local_ "main" == some (.at "origin" "refs/heads/main") &&
            upstreamOf local_ "loc" == some (.at "." "refs/heads/main") &&
            upstreamOf { local_ with upstreams := #[] } "main" == some .none &&
            upstreamOf local_ "gone" == some .unborn },
    { name :=
        "the git implementation's remotes, both log ranges the recent read asks, and a pull and a push to the upstream, on the job model, are the model's"
      run :=
        pure <|
          let repository :=
            (VersionControl.Model.handle (.fetch {}) VersionControlContract.divergedRepository).2
          let limit := VersionControl.StatusTree.upstreamLimit
          let model :=
            repository.jobModel "git" "/r"
              #[.pull { rebase := true }, .push { forceWithLease := true }]
          let on {α : Type} (job : JobM α) := (job.runModel model).1
          let git := VersionControl.Git.handler "git" "/r"
          let range (base tip : String) :
            Job.Outcome (Except VersionControl.Error (Array VersionControl.LogEntry)) :=
            on (git (.logRange base tip limit))
          let write (request : VersionControl.Request)
            (unit : request.Reply = Except VersionControl.Error Unit := by rfl) :=
            on (unit ▸ git request : JobM (Except VersionControl.Error Unit))
          let remotes : Job.Outcome (Except VersionControl.Error (Array VersionControl.Remote)) :=
            on (git .remotes)
          remotes == .finished (.ok repository.remotesOf) &&
            range "HEAD" "@{upstream}" ==
              .finished (repository.logRangeOf "HEAD" "@{upstream}" limit) &&
            range "@{upstream}" "HEAD" ==
              .finished (repository.logRangeOf "@{upstream}" "HEAD" limit) &&
            write (.pull { rebase := true }) == .finished (.ok ()) &&
            write (.push { forceWithLease := true }) == .finished (.ok ()) },
    { name :=
        "the model prints each local branch's full ref, none for an unborn branch; the git implementation's branches on the job model are the model's, and the job model answers each local branch's existence read with its commit, each worktree's busy read as no rebase or bisect in progress, and each branch write in its writes"
      run :=
        pure <|
          let repository :=
            { VersionControlContract.branchRepository with
              upstreams :=
                VersionControlContract.branchRepository.upstreams.push ("topic", ".", "main") }
          let writes : Array VersionControl.Request :=
            #[.checkout (.branch "topic"), .checkout (.remote ⟨"origin", "feature"⟩),
              .createBranch { name := "new" }, .createBranch { name := "new", checkout := true },
              .renameBranch "side" "side2", .deleteBranch { name := "side" },
              .deleteBranch { name := "side", force := true },
              .setUpstream "topic" ⟨"origin", "main"⟩]
          let model := repository.jobModel "git" "/r" writes
          let on {α : Type} (job : JobM α) := (job.runModel model).1
          let git := VersionControl.Git.handler "git" "/r"
          let write (request : VersionControl.Request)
            (unit : request.Reply = Except VersionControl.Error Unit := by rfl) :=
            on (unit ▸ git request : JobM (Except VersionControl.Error Unit))
          let branches : Job.Outcome (Except VersionControl.Error VersionControl.Branches) :=
            on (git .branches)
          let exists_ (branch : String) : Job.Outcome (Except VersionControl.Error String) :=
            on do
              return (←
                      VersionControl.Git.run "git" "/r"
                          (VersionControl.Git.branchExistsArguments branch)).map
                  fun ran => String.fromUTF8! ran.stdout
          let unborn : VersionControl.Model.Repository := { branches := #[("b", "C")] }
          String.fromUTF8! repository.branchesPrinted ==
              "refs/heads/main\nrefs/heads/side\nrefs/heads/topic\n" &&
            String.fromUTF8! unborn.branchesPrinted == "refs/heads/b\n" &&
            branches == .finished (.ok repository.branchesOf) &&
            exists_ "side" == .finished (.ok "s1\n") &&
            exists_ "main" == .finished (.ok "l1\n") &&
            on (VersionControl.Git.mayBeBusy "git" "/r") == .finished false &&
            writes.all fun request =>
              match request with
              | .checkout target => write (.checkout target) == .finished (.ok ())
              | .createBranch spec => write (.createBranch spec) == .finished (.ok ())
              | .renameBranch old new => write (.renameBranch old new) == .finished (.ok ())
              | .deleteBranch spec => write (.deleteBranch spec) == .finished (.ok ())
              | .setUpstream branch upstream =>
                write (.setUpstream branch upstream) == .finished (.ok ())
              | _ => false },
    { name :=
        "the stash list's read prints the model's stashes, newest first, which parseStashes reads back, and the git implementation's stashes on the job model are the model's; with none, the stash ref's read exits 1 and the reply is no stash"
      run :=
        pure <|
          let save (message : String) (repository : VersionControl.Model.Repository) :=
            (VersionControl.Model.handle (.stash (.save { message }))
                (VersionControlContract.writing repository "a.txt" s!"{message}\n")).2
          let repository :=
            save "two" (save "one" (VersionControlContract.clean #[("a.txt", "a\n")]))
          let none_ := VersionControlContract.clean #[("a.txt", "a\n")]
          let stashes (model : VersionControl.Model.Repository) :
            Job.Outcome (Except VersionControl.Error (Array VersionControl.Stash)) :=
            ((VersionControl.Git.handler "git" "/r" .stashes : JobM _).runModel
                (model.jobModel "git" "/r")).1
          let refRead : Job.Outcome (Except VersionControl.Error Process.Ran) :=
            ((VersionControl.Git.run "git" "/r" VersionControl.Git.stashRefArguments).runModel
                (none_.jobModel "git" "/r")).1
          repository.stashes.map (·.message) == #["On main: two", "On main: one"] &&
            (VersionControl.Plumbing.parseStashes repository.stashesPrinted).toOption ==
              some repository.stashes &&
            stashes repository == .finished (.ok repository.stashes) &&
            stashes none_ == .finished (.ok #[]) &&
            (refRead matches .finished (.error (.failed (.code 1) _))) }]

end VersionControlTest
