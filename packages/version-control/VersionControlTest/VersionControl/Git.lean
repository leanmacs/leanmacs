import Editor.File.Model
import Editor.FileWatch
import Editor.FileWatch.Model
import Editor.Invocation
import Editor.Job
import Editor.Job.Model
import Editor.Process
import Editor.Process.Environment
import Editor.Process.Model
import Editor.Text.Model
import VcApi
import VcApiTest.Contract
import VcApiTest.Fake
import VersionControl.Git
import VersionControlTest.Check
import VersionControlTest.Git.Model
import VersionControlTest.Support.Git

/-!
# Model tests: `VersionControl/Git.lean`

The model tests of `VersionControl/Git.lean`: `versionControlGitChecks`,
`versionControlWorktreeGitChecks` and `versionControlShowChecks`. The test
driver's root, `VersionControlTest/Model.lean`, runs them; its module doc
says what each shows.
-/

namespace VersionControlTest

open Editor
open VcApiTest

/-- The git implementation's staging of `paths` in `/r` on `model`. -/
def gitStage (paths : Array String) (model : JobModel) :
    Job.Outcome (Except VersionControl.Error Unit) × JobModel :=
  (VersionControl.Git.handler "git" "/r" (.stage paths) :
        JobM (Except VersionControl.Error Unit)).runModel
    model

/-- The git implementation's unstaging of `paths` in `/r` on `model`. -/
def gitUnstage (paths : Array String) (model : JobModel) :
    Job.Outcome (Except VersionControl.Error Unit) × JobModel :=
  (VersionControl.Git.handler "git" "/r" (.unstage paths) :
        JobM (Except VersionControl.Error Unit)).runModel
    model

/-- The git implementation's discard of `what` in `/r` on `model`. -/
def gitDiscard (what : VersionControl.Discard) (model : JobModel) :
    Job.Outcome (Except VersionControl.Error Unit) × JobModel :=
  (VersionControl.Git.handler "git" "/r" (.discard what) :
        JobM (Except VersionControl.Error Unit)).runModel
    model

/-- The job model in which `command` answers a refusal with status 1 and
`stderr` on its standard error. -/
def refusing (command : Process.Command) (stderr : String) : JobModel :=
  {
    processes :=
      {
        scripts :=
          #[{ command,
              reply := .ok { exit := .code 1, stdout := .empty, stderr := stderr.toUTF8 } }] } }

/-- The job model in which `git status` in `/r` answers `reply`, taking
`takes` milliseconds. -/
def statusAnswering (reply : Except ProcessError Process.Ran) (takes : Nat := 0) : JobModel :=
  {
    processes :=
      { scripts := #[{ command := gitRun VersionControl.Git.statusArguments, reply, takes }] } }

/-- The git implementation's commit of `spec` in `/r` on `model`. -/
def gitCommitOf (spec : VersionControl.CommitSpec) (model : JobModel) :
    Job.Outcome (Except VersionControl.Error Unit) × JobModel :=
  (VersionControl.Git.handler "git" "/r" (.commit spec) :
        JobM (Except VersionControl.Error Unit)).runModel
    model

/-- Whether the git implementation's commit of `spec` runs exactly `git
commit` and `arguments` in the root, under the commit's environment, fed
exactly `fed`, within the commit's time limit and past the read's: one run,
that git answers past `gitTime`, succeeds. -/
def commitsWith (spec : VersionControl.CommitSpec) (arguments : Array String) (fed : String) :
    Bool :=
  let command := gitCommitWith arguments
  let model : JobModel :=
    {
      processes :=
        {
          scripts :=
            #[{ command, reply := VersionControl.Model.Repository.ran .empty
                takes := VersionControl.Git.gitTime + 1 }] } }
  let (reply, after) := gitCommitOf spec model
  reply == .finished (.ok ()) && after.processes.started == #[command] &&
    after.processes.fed == #[(command, fed.toUTF8)]

/-- The checks of the git implementation's commit of each kind, switch and
author, and of its full-message read (`VersionControl/Git.lean`), on the job
model: the literal command lines. -/
def versionControlCommitGitChecks : List Check :=
  [{  name :=
        "every commit runs git -c core.commentChar=# commit; a new commit, an amend and a reword feed the message to it with --file=- --cleanup=strip, the amend with --amend first, the reword with --amend --only"
      run :=
        pure <|
          commitsWith { message := "m\n" } #["--file=-", "--cleanup=strip"] "m\n" &&
            commitsWith { kind := .amend, message := "a\n\nbody\n" }
              #["--amend", "--file=-", "--cleanup=strip"] "a\n\nbody\n" &&
            commitsWith { kind := .reword, message := "r\n" }
              #["--amend", "--only", "--file=-", "--cleanup=strip"] "r\n" },
    { name :=
        "an extend runs git commit --amend --no-edit --cleanup=verbatim, and a fixup and a squash --fixup=<target> or --squash=<target> --no-edit, each fed nothing, whatever message the spec holds"
      run :=
        pure <|
          commitsWith { kind := .extend, message := "ignored\n" }
              #["--amend", "--no-edit", "--cleanup=verbatim"] "" &&
            commitsWith { kind := .fixup "abc", message := "ignored\n" }
              #["--fixup=abc", "--no-edit"] "" &&
            commitsWith { kind := .squash "abc" } #["--squash=abc", "--no-edit"] "" },
    { name :=
        "the switches follow the kind's arguments as --all, --allow-empty, --no-verify and --signoff, in that order, then --author=<author> as one argument; a reword never passes --all"
      run :=
        pure <|
          let every : VersionControl.CommitFlags :=
            { all := true, allowEmpty := true, noVerify := true, signoff := true }
          commitsWith { message := "m\n", flags := every, author := some "b <b@example.com>" }
              #["--file=-", "--cleanup=strip", "--all", "--allow-empty", "--no-verify", "--signoff",
                "--author=b <b@example.com>"]
              "m\n" &&
            commitsWith { message := "m\n", flags.signoff := true }
              #["--file=-", "--cleanup=strip", "--signoff"] "m\n" &&
            commitsWith { kind := .reword, message := "r\n", flags := every }
              #["--amend", "--only", "--file=-", "--cleanup=strip", "--allow-empty", "--no-verify",
                "--signoff"]
              "r\n" &&
            commitsWith { kind := .fixup "abc", flags.all := true }
              #["--fixup=abc", "--no-edit", "--all"] "" },
    { name :=
        "a commit with an author that is not Name <email>, or a dashed fixup target, is refused before any process starts"
      run :=
        pure <|
          let refusedFirst : Job.Outcome (Except VersionControl.Error Unit) × JobModel → Bool
            | (.finished (.error (.invalid _)), after) => after.processes.started.isEmpty
            | _ => false
          refusedFirst (gitCommitOf { message := "m\n", author := some "b" } {}) &&
            refusedFirst (gitCommitOf { kind := .squash "-x" } {}) }]

/-- The git implementation's answer to the write `request` in `/r` on
`model`: a fetch, a pull or a push. -/
def gitWrite (request : VersionControl.Request) (model : JobModel)
    (unit : request.Reply = Except VersionControl.Error Unit := by rfl) :
    Job.Outcome (Except VersionControl.Error Unit) × JobModel :=
  (unit ▸ VersionControl.Git.handler "git" "/r" request :
        JobM (Except VersionControl.Error Unit)).runModel
    model

/-- The git implementation's remotes in `/r` on `model`. -/
def gitRemotes (model : JobModel) :
    Job.Outcome (Except VersionControl.Error (Array VersionControl.Remote)) × JobModel :=
  (VersionControl.Git.handler "git" "/r" .remotes :
        JobM (Except VersionControl.Error (Array VersionControl.Remote))).runModel
    model

/-- The git implementation's log range `base..tip` in `/r` on `model`. -/
def gitLogRange (base tip : String) (limit : Nat) (model : JobModel) :
    Job.Outcome (Except VersionControl.Error (Array VersionControl.LogEntry)) × JobModel :=
  (VersionControl.Git.handler "git" "/r" (.logRange base tip limit) :
        JobM (Except VersionControl.Error (Array VersionControl.LogEntry))).runModel
    model

/-- A script of `command` that exits `status`, printing `stdout` and
`stderr`. -/
def scriptOf (command : Process.Command) (stdout : String) (status : Nat := 0)
    (stderr : String := "") : Process.Script :=
  { command,
    reply := .ok { exit := .code status, stdout := stdout.toUTF8, stderr := stderr.toUTF8 } }

/-- The scripts of a checked-out `main` whose upstream is `main` of
`origin`, and of each network run in `network`, exiting 0. -/
def onMain (network : Array (Array String)) : JobModel :=
  {
    processes :=
      {
        scripts :=
          #[scriptOf (gitRun #["symbolic-ref", "--quiet", "HEAD"]) "refs/heads/main\n",
              scriptOf
                (gitRun
                  #["for-each-ref", "--format=%(upstream:remotename)%00%(upstream:remoteref)",
                    "refs/heads/main"])
                "origin\x00refs/heads/main\n"] ++
            network.map fun arguments => scriptOf (gitNetworkRun arguments) "" } }

/-- The reads a pull or a push to the upstream runs first: the checked-out
branch, then its upstream. -/
def upstreamReads : Array Process.Command :=
  #[gitRun #["symbolic-ref", "--quiet", "HEAD"],
    gitRun
      #["for-each-ref", "--format=%(upstream:remotename)%00%(upstream:remoteref)",
        "refs/heads/main"]]

/-- Whether the git implementation's `request` on `onMain`'s scripts
succeeds, having started exactly `started`, and with nothing fed and no
streaming child: every run is a plain one, whose input is closed. -/
def networkRuns (request : VersionControl.Request) (started : Array Process.Command)
    (unit : request.Reply = Except VersionControl.Error Unit := by rfl) : Bool :=
  let network :=
    (started.filter (·.environment == (gitNetworkRun #[]).environment)).map (·.arguments)
  let (reply, after) := gitWrite request (onMain network) unit
  reply == .finished (.ok ()) && after.processes.started == started &&
    after.processes.fed.isEmpty &&
    after.processes.children.isEmpty

/-- The checks of the git implementation's fetch, pull, push, remotes, log
range and the status's configured upstream (`VersionControl/Git.lean`) on
the job model: the literal command
lines, each network run plain, under the network environment, with terminal
prompts off, fed nothing, within the network time limit; the refusals that start no network run; and how a
refused network run reads. -/
def versionControlRemoteGitChecks : List Check :=
  let headRef := gitRun #["symbolic-ref", "--quiet", "HEAD"]
  [{  name :=
        "a fetch runs git fetch <remote>, or git fetch --all for every remote, as one plain run under the network environment, terminal prompts off and nothing fed"
      run :=
        pure <|
          networkRuns (.fetch { remote := some "origin" }) #[gitNetworkRun #["fetch", "origin"]] &&
            networkRuns (.fetch {}) #[gitNetworkRun #["fetch", "--all"]] },
    { name :=
        "a pull reads the checked-out branch and its upstream, then runs git pull --no-rebase --ff-only <remote> <ref>, or git pull --rebase <remote> <ref>"
      run :=
        pure <|
          networkRuns (.pull {})
              (upstreamReads.push
                (gitNetworkRun
                  #["pull", "--no-rebase", "--ff-only", "origin", "refs/heads/main"])) &&
            networkRuns (.pull { rebase := true })
              (upstreamReads.push
                (gitNetworkRun #["pull", "--rebase", "origin", "refs/heads/main"])) },
    { name :=
        "a push to the upstream reads the branch and its upstream, then runs git push with --force-with-lease and --set-upstream when asked, in that order, then the remote and an explicit refspec; one elsewhere reads the branch alone and pushes to refs/heads/<branch> of the target"
      run :=
        pure <|
          networkRuns (.push {})
              (upstreamReads.push
                (gitNetworkRun #["push", "origin", "refs/heads/main:refs/heads/main"])) &&
            networkRuns (.push { forceWithLease := true })
              (upstreamReads.push
                (gitNetworkRun
                  #["push", "--force-with-lease", "origin", "refs/heads/main:refs/heads/main"])) &&
            networkRuns
              (.push
                { target := some ⟨"mirror", "feature"⟩, forceWithLease := true,
                  setUpstream := true })
              #[headRef,
                gitNetworkRun
                  #["push", "--force-with-lease", "--set-upstream", "mirror",
                    "refs/heads/main:refs/heads/feature"]] &&
            networkRuns (.push { target := some ⟨"origin", "feature"⟩ })
              #[headRef, gitNetworkRun #["push", "origin", "refs/heads/main:refs/heads/feature"]] },
    { name :=
        "a pull or a push of a detached HEAD, an unborn branch or one with no upstream is refused with status 128 and starts no network run"
      run :=
        pure <|
          let detached : JobModel := { processes := { scripts := #[scriptOf headRef "" 1] } }
          let upstream (printed : String) : JobModel :=
            {
              processes :=
                {
                  scripts :=
                    #[scriptOf headRef "refs/heads/main\n"] ++
                      (upstreamReads.extract 1).map (scriptOf · printed) } }
          let refused (request : VersionControl.Request) (model : JobModel)
            (started : Array Process.Command)
            (unit : request.Reply = Except VersionControl.Error Unit := by rfl) : Bool :=
            match gitWrite request model unit with
            | (.finished (.error (.failed (.code 128) _)), after) =>
              after.processes.started == started
            | _ => false
          refused (.pull {}) detached #[headRef] && refused (.push {}) detached #[headRef] &&
            refused (.push { target := some ⟨"origin", "main"⟩ }) detached #[headRef] &&
            refused (.pull {}) (upstream "") upstreamReads &&
            refused (.push {}) (upstream "") upstreamReads &&
            refused (.pull { rebase := true }) (upstream "\x00\n") upstreamReads &&
            refused (.push {}) (upstream "\x00\n") upstreamReads &&
            (gitWrite (.pull {}) (upstream "")).1 ==
              .finished (.error (.failed (.code 128) "fatal: main has no commit yet")) &&
            (gitWrite (.push {}) (upstream "\x00\n")).1 ==
              .finished
                (.error
                  (.failed (.code 128) "fatal: The current branch main has no upstream branch.")) },
    { name :=
        "a refused network run is failed with git's standard error, then its standard output; a fetch of a dashed remote is refused before anything runs"
      run :=
        pure <|
          let model : JobModel :=
            {
              processes :=
                {
                  scripts :=
                    #[scriptOf (gitNetworkRun #["fetch", "origin"]) "printed\n" 1 "fatal: no\n"] } }
          let (reply, after) := gitWrite (.fetch { remote := some "origin" }) model
          let (dashed, untouched) := gitWrite (.fetch { remote := some "-x" }) {}
          reply == .finished (.error (.failed (.code 1) "fatal: no\nprinted")) &&
            after.processes.started == #[gitNetworkRun #["fetch", "origin"]] &&
            dashed matches .finished (.error (.invalid _)) &&
            untouched.processes.started.isEmpty },
    { name :=
        "a fetch, a pull and a push run within the network time limit and not the read's, and the reads before a pull keep the read's"
      run :=
        pure <|
          let reads := (onMain #[]).processes.scripts
          let slowing (scripts : Array Process.Script) (slow : Process.Command) (takes : Nat) :
            JobModel :=
            {
              processes :=
                {
                  scripts :=
                    scripts.map fun script =>
                      if script.command == slow then { script with takes } else script } }
          let within (request : VersionControl.Request) (arguments : Array String)
            (unit : request.Reply = Except VersionControl.Error Unit := by rfl) : Bool :=
            let run := gitNetworkRun arguments
            let scripts := reads.push (scriptOf run "")
            (gitWrite request (slowing scripts run (VersionControl.Git.gitTime + 1)) unit).1 ==
                .finished (.ok ()) &&
              (gitWrite request (slowing scripts run (VersionControl.Git.networkTime + 1))
                    unit).1 ==
                .finished (.error (.couldNotRun (.timedOut VersionControl.Git.networkTime)))
          let pull := #["pull", "--no-rebase", "--ff-only", "origin", "refs/heads/main"]
          let slowRead :=
            slowing (reads.push (scriptOf (gitNetworkRun pull) "")) (upstreamReads.getD 1 headRef)
              (VersionControl.Git.gitTime + 1)
          decide (VersionControl.Git.gitTime < VersionControl.Git.networkTime) &&
            within (.fetch { remote := some "origin" }) #["fetch", "origin"] &&
            within (.pull {}) pull &&
            within (.push {}) #["push", "origin", "refs/heads/main:refs/heads/main"] &&
            (gitWrite (.pull {}) slowRead).1 ==
              .finished (.error (.couldNotRun (.timedOut VersionControl.Git.gitTime))) },
    { name :=
        "a status naming an upstream then runs git config -z --get-regexp for the branch's configured remote and merged ref, carried by the status's upstream; with none set (an exit of 1) it is unparsable, and a refused read is that refusal"
      run :=
        pure <|
          let statusRun := gitRun VersionControl.Git.statusArguments
          let configRun := gitRun VersionControl.Git.upstreamConfigArguments
          let reading (config : Process.Script) : JobModel :=
            { processes := { scripts := #[scriptOf statusRun porcelainTracking, config] } }
          let (read, after) :=
            gitStatus
              (reading
                (scriptOf configRun
                  "branch.main.remote\norigin\x00branch.main.merge\nrefs/heads/main\x00"))
          read ==
              .finished
                (.ok
                  { head := .branch "main"
                    upstream :=
                      some
                        { name := "origin/main", remote := some "origin", branch := "main"
                          divergence := some ⟨1, 2⟩ } }) &&
            after.processes.started == #[statusRun, configRun] &&
            (gitStatus (reading (scriptOf configRun "" 1))).1 matches
              .finished (.error (.unparsable _)) &&
            (gitStatus (reading (scriptOf configRun "" 3 "error: bad config\n"))).1 matches
              .finished (.error (.failed (.code 3) _)) },
    { name :=
        "the remotes run git remote, then git for-each-ref --format=%(refname) refs/remotes/, and read both"
      run :=
        pure <|
          let model : JobModel :=
            {
              processes :=
                {
                  scripts :=
                    #[scriptOf (gitRun #["remote"]) "origin\n",
                      scriptOf (gitRun #["for-each-ref", "--format=%(refname)", "refs/remotes/"])
                        "refs/remotes/origin/HEAD\nrefs/remotes/origin/main\n"] } }
          let (reply, after) := gitRemotes model
          reply == .finished (.ok #[{ name := "origin", branches := #["main"] }]) &&
            after.processes.started ==
              #[gitRun #["remote"],
                gitRun #["for-each-ref", "--format=%(refname)", "refs/remotes/"]] },
    { name :=
        "a log range resolves its base, then its tip, then runs git rev-list --first-parent with the log's format on the tip, ^ the base and --; a name that is not a commit is refused with status 1 and nothing more runs"
      run :=
        pure <|
          let resolve (name : String) :=
            gitRun #["rev-parse", "--verify", "--quiet", s!"{name}^\{commit}"]
          let range :=
            gitRun
              #["rev-list", "--first-parent", "--max-count=5", "--no-commit-header",
                "--encoding=UTF-8", "--format=%H%x00%P%x00%an%x00%at%x00%s", "T", "^B", "--"]
          let model : JobModel :=
            {
              processes :=
                {
                  scripts :=
                    #[scriptOf (resolve "HEAD") "B\n", scriptOf (resolve "@{upstream}") "T\n",
                      scriptOf range "T\x00B\x00a\x007\x00s\n"] } }
          let (reply, after) := gitLogRange "HEAD" "@{upstream}" 5 model
          let (missing, stopped) :=
            gitLogRange "HEAD" "@{upstream}" 5
              {
                processes :=
                  {
                    scripts :=
                      #[scriptOf (resolve "HEAD") "B\n", scriptOf (resolve "@{upstream}") "" 1] } }
          reply ==
              .finished
                (.ok
                  #[{ id := "T", parents := #["B"],
                      authored := { author := "a", time := 7, subject := "s" } }]) &&
            after.processes.started == #[resolve "HEAD", resolve "@{upstream}", range] &&
            missing == .finished (.error (VersionControl.Error.notACommit "@{upstream}")) &&
            stopped.processes.started == #[resolve "HEAD", resolve "@{upstream}"] }]

/-- The git implementation's branches in `/r` on `model`. -/
def gitBranches (model : JobModel) :
    Job.Outcome (Except VersionControl.Error VersionControl.Branches) × JobModel :=
  (VersionControl.Git.handler "git" "/r" .branches :
        JobM (Except VersionControl.Error VersionControl.Branches)).runModel
    model

/-- The command that makes or removes a worktree from `/r` with `arguments`:
under the environment of a commit, which git hands its hooks. -/
def gitWorktreeRun (arguments : Array String) : Process.Command :=
  { gitRun arguments with environment := gitCommitRun.environment }

/-- The checks of the git implementation's stashes and stash writes
(`VersionControl/Git.lean`) on the job model: the literal command lines,
their environments and limits, the list read before an apply, a pop or a
drop, and a stale entry refused with no write. -/
def versionControlStashGitChecks : List Check :=
  let refRun := gitRun #["rev-parse", "--verify", "--quiet", "refs/stash"]
  let listRun :=
    gitRun
      #["log", "--walk-reflogs", "--no-show-signature", "--no-color", "-z", "--format=%H%x00%gs",
        "refs/stash", "--"]
  let listed := "s0\x00On main: two\x00s1\x00On main: one\x00"
  let reads : Array Process.Script := #[scriptOf refRun "s0\n", scriptOf listRun listed]
  let saves (spec : VersionControl.StashSpec) (arguments : Array String) : Bool :=
    let command := gitWorktreeRun (#["stash", "push", "--quiet"] ++ arguments)
    let slowed (takes : Nat) : JobModel :=
      { processes := { scripts := #[{ scriptOf command "" with takes }] } }
    let (reply, after) := gitWrite (.stash (.save spec)) (slowed 0)
    reply == .finished (.ok ()) && after.processes.started == #[command] &&
      after.processes.fed.isEmpty &&
      (gitWrite (.stash (.save spec)) (slowed (VersionControl.Git.gitTime + 1))).1 ==
        .finished (.ok ()) &&
      (gitWrite (.stash (.save spec)) (slowed (VersionControl.Git.worktreeTime + 1))).1 ==
        .finished (.error (.couldNotRun (.timedOut VersionControl.Git.worktreeTime)))
  let uses (op : VersionControl.StashOp) (command : Process.Command) : Bool :=
    let (reply, after) :=
      gitWrite (.stash op) { processes := { scripts := reads.push (scriptOf command "") } }
    reply == .finished (.ok ()) && after.processes.started == #[refRun, listRun, command]
  [{  name :=
        "a stash save runs git stash push --quiet, then --staged or --keep-index by scope, --include-untracked when asked and --message=<m> when there is one, under the environment of a commit within the worktree time limit and past the read's"
      run :=
        pure <|
          saves {} #[] && saves { message := "wip" } #["--message=wip"] &&
            saves { message := "-a\nb" } #["--message=-a\nb"] &&
            saves { scope := .index } #["--staged"] &&
            saves { scope := .worktree } #["--keep-index"] &&
            saves { includeUntracked := true } #["--include-untracked"] &&
            saves { scope := .worktree, includeUntracked := true, message := "m" }
              #["--keep-index", "--include-untracked", "--message=m"] },
    { name :=
        "an apply, a pop and a drop read the stash ref and the list, then run git stash apply --index, pop --index or drop of refs/stash@{n}, an apply and a pop under the environment of a commit, a drop under the read's"
      run :=
        pure <|
          uses (.apply ⟨1, "s1"⟩)
              (gitWorktreeRun #["stash", "apply", "--index", "--quiet", "refs/stash@{1}"]) &&
            uses (.pop ⟨0, "s0"⟩)
              (gitWorktreeRun #["stash", "pop", "--index", "--quiet", "refs/stash@{0}"]) &&
            uses (.drop ⟨1, "s1"⟩) (gitRun #["stash", "drop", "--quiet", "refs/stash@{1}"]) },
    { name :=
        "an apply, a pop or a drop whose entry has another id, or is past the list, runs the two reads and no write, and is refused as stale; with no stash it runs the ref's read alone"
      run :=
        pure <|
          let stale (op : VersionControl.StashOp) (index : Nat) (id : String) : Bool :=
            let (reply, after) := gitWrite (.stash op) { processes := { scripts := reads } }
            reply == .finished (.error (.staleStash index id)) &&
              after.processes.started == #[refRun, listRun]
          let (none_, noneAfter) :=
            gitWrite (.stash (.drop ⟨0, "s0"⟩))
              { processes := { scripts := #[scriptOf refRun "" 1] } }
          stale (.apply ⟨0, "s1"⟩) 0 "s1" && stale (.pop ⟨1, "s0"⟩) 1 "s0" &&
            stale (.drop ⟨2, "s1"⟩) 2 "s1" &&
            none_ == .finished (.error (.staleStash 0 "s0")) &&
            noneAfter.processes.started == #[refRun] },
    { name :=
        "a stash ref read that fails other than with an exit of 1 (an exit of 128, or past the read's time limit) is the stashes' error and an apply's, a pop's or a drop's, not no stash nor stale, and nothing more runs"
      run :=
        pure <|
          let failing : Array (Process.Script × VersionControl.Error) :=
            #[(scriptOf refRun "" 128 "fatal: bad\n", .failed (.code 128) "fatal: bad"),
              ({ scriptOf refRun "s0\n" with takes := VersionControl.Git.gitTime + 1 },
                .couldNotRun (.timedOut VersionControl.Git.gitTime))]
          let stashes (model : JobModel) :
            Job.Outcome (Except VersionControl.Error (Array VersionControl.Stash)) × JobModel :=
            (VersionControl.Git.handler "git" "/r" .stashes :
                  JobM (Except VersionControl.Error (Array VersionControl.Stash))).runModel
              model
          failing.all fun (script, error) =>
            let model : JobModel := { processes := { scripts := #[script] } }
            let (read, readAfter) := stashes model
            let writes (op : VersionControl.StashOp) : Bool :=
              let (reply, after) := gitWrite (.stash op) model
              reply == .finished (.error error) && after.processes.started == #[refRun]
            read == .finished (.error error) && readAfter.processes.started == #[refRun] &&
              writes (.apply ⟨0, "s0"⟩) &&
              writes (.pop ⟨0, "s0"⟩) &&
              writes (.drop ⟨0, "s0"⟩) },
    { name :=
        "the stashes run the ref's read and the list's and read each stash, newest first; with no stash (an exit of 1) only the ref's read runs and there is none; an index-only save with untracked files runs nothing"
      run :=
        pure <|
          let stashes (model : JobModel) :
            Job.Outcome (Except VersionControl.Error (Array VersionControl.Stash)) × JobModel :=
            (VersionControl.Git.handler "git" "/r" .stashes :
                  JobM (Except VersionControl.Error (Array VersionControl.Stash))).runModel
              model
          let (read, after) := stashes { processes := { scripts := reads } }
          let (empty, emptyAfter) := stashes { processes := { scripts := #[scriptOf refRun "" 1] } }
          let (invalid, invalidAfter) :=
            gitWrite (.stash (.save { scope := .index, includeUntracked := true })) {}
          read ==
              .finished
                (.ok
                  #[{ id := "s0", message := "On main: two" },
                    { id := "s1", message := "On main: one" }]) &&
            after.processes.started == #[refRun, listRun] &&
            empty == .finished (.ok #[]) &&
            emptyAfter.processes.started == #[refRun] &&
            (invalid matches .finished (.error (.invalid _))) &&
            invalidAfter.processes.started.isEmpty }]

/-- The checks of the git implementation's branches and branch writes
(`VersionControl/Git.lean`) on the job model: the literal command lines,
their environments and limits, the branches' four reads, and how a delete
refused without force is read. -/
def versionControlBranchGitChecks : List Check :=
  let slowed (command : Process.Command) (takes : Nat) : JobModel :=
    { processes := { scripts := #[{ scriptOf command "" with takes }] } }
  let runsWithin (request : VersionControl.Request) (command : Process.Command) (limit : Nat)
    (unit : request.Reply = Except VersionControl.Error Unit := by rfl) : Bool :=
    let (reply, after) := gitWrite request (slowed command 0) unit
    reply == .finished (.ok ()) && after.processes.started == #[command] &&
      after.processes.fed.isEmpty &&
      (limit == VersionControl.Git.gitTime ||
        (gitWrite request (slowed command (VersionControl.Git.gitTime + 1)) unit).1 ==
          .finished (.ok ())) &&
      (gitWrite request (slowed command (limit + 1)) unit).1 ==
        .finished (.error (.couldNotRun (.timedOut limit)))
  let refsRun := gitRun #["for-each-ref", "--format=%(refname)", "refs/heads/"]
  let configRun := gitRun VersionControl.Git.upstreamConfigArguments
  let remoteRun := gitRun #["remote"]
  let remoteRefsRun := gitRun #["for-each-ref", "--format=%(refname)", "refs/remotes/"]
  let deleteRun := gitRun #["branch", "-d", "side"]
  let existsRun := gitRun #["rev-parse", "--verify", "--quiet", "refs/heads/side"]
  let listRun := gitRun #["worktree", "list", "--porcelain", "-z"]
  let mainOnly := "worktree /r\x00HEAD 0\x00branch refs/heads/main\x00\x00"
  let refused := "error: the branch 'side' is not fully merged\n"
  let busyRun (worktree : String) : Process.Command :=
    {
      gitRun
        #["rev-parse", "--path-format=absolute", "--git-path", "rebase-merge/head-name",
          "--git-path", "rebase-apply/head-name", "--git-path", "BISECT_START"] with
      directory := System.FilePath.mk worktree }
  let gitDirOf (worktree : String) : String :=
    if worktree == "/r" then "/r/.git" else s!"/r/.git/worktrees{worktree}"
  let busyScript (worktree : String) : Process.Script :=
    scriptOf (busyRun worktree)
      s!"{gitDirOf worktree}/rebase-merge/head-name\n{gitDirOf worktree}/rebase-apply/head-name\n{gitDirOf worktree}/BISECT_START\n"
  let deleting (exists_ : Nat) (list : String) (worktrees : Array String := #["/r"])
    (present : Array String := #[]) : JobModel :=
    { processes :=
        {
          scripts :=
            #[scriptOf deleteRun "" 1 refused, scriptOf existsRun "S\n" exists_,
                scriptOf listRun list] ++
              worktrees.map busyScript }
      files :=
        {
          files :=
            present.map fun path =>
              { path := System.FilePath.mk path, bytes := "side\n".toUTF8,
                stamp := { seconds := 0, nanoseconds := 0, size := 5 } } } }
  let detachedW := mainOnly ++ "worktree /w\x00HEAD 0\x00detached\x00\x00"
  [{  name :=
        "a checkout of a local branch runs git switch --no-guess <b>, and of a remote-tracking branch git switch --track -c <b> refs/remotes/<r>/<b>, each under the environment of a commit, which git hands its post-checkout hook, within the worktree time limit and past the read's"
      run :=
        pure <|
          decide (VersionControl.Git.gitTime < VersionControl.Git.worktreeTime) &&
            runsWithin (.checkout (.branch "topic"))
              (gitWorktreeRun #["switch", "--no-guess", "topic"]) VersionControl.Git.worktreeTime &&
            runsWithin (.checkout (.remote ⟨"origin", "feature"⟩))
              (gitWorktreeRun
                #["switch", "--track", "-c", "feature", "refs/remotes/origin/feature"])
              VersionControl.Git.worktreeTime },
    { name :=
        "a create runs git branch --no-track <name> <start> under the read's environment and limit, and checked out git switch --no-track -c <name> <start> under a commit's environment within the worktree time limit"
      run :=
        pure <|
          runsWithin (.createBranch { name := "new", start := "s1" })
              (gitRun #["branch", "--no-track", "new", "s1"]) VersionControl.Git.gitTime &&
            runsWithin (.createBranch { name := "new", start := "HEAD", checkout := true })
              (gitWorktreeRun #["switch", "--no-track", "-c", "new", "HEAD"])
              VersionControl.Git.worktreeTime },
    { name :=
        "a rename runs git branch -m <old> <new>, a set upstream git branch --set-upstream-to=<full ref> <b>, refs/remotes/<r>/<x> or refs/heads/<x> for ., and a forced delete git branch -D <b>, each under the read's environment and limit"
      run :=
        pure <|
          runsWithin (.renameBranch "side" "side2") (gitRun #["branch", "-m", "side", "side2"])
              VersionControl.Git.gitTime &&
            runsWithin (.setUpstream "topic" ⟨"origin", "main"⟩)
              (gitRun #["branch", "--set-upstream-to=refs/remotes/origin/main", "topic"])
              VersionControl.Git.gitTime &&
            runsWithin (.setUpstream "topic" ⟨".", "main"⟩)
              (gitRun #["branch", "--set-upstream-to=refs/heads/main", "topic"])
              VersionControl.Git.gitTime &&
            runsWithin (.deleteBranch { name := "side", force := true })
              (gitRun #["branch", "-D", "side"]) VersionControl.Git.gitTime &&
            runsWithin (.deleteBranch { name := "side" }) deleteRun VersionControl.Git.gitTime },
    { name :=
        "the branches run the branch list, the configured upstreams and the remotes' two reads, and read each local branch with its upstream, refs/heads/ dropped, a local one ., and the remotes; with no upstream configured (an exit of 1) none has one"
      run :=
        pure <|
          let model (config : Process.Script) : JobModel :=
            {
              processes :=
                {
                  scripts :=
                    #[scriptOf refsRun "refs/heads/main\nrefs/heads/a/b\nrefs/heads/topic\n",
                      config, scriptOf remoteRun "origin\n",
                      scriptOf remoteRefsRun
                        "refs/remotes/origin/HEAD\nrefs/remotes/origin/main\n"] } }
          let (reply, after) :=
            gitBranches
              (model
                (scriptOf configRun
                  ("branch.main.remote\norigin\x00branch.main.merge\nrefs/heads/main\x00" ++
                    "branch.topic.remote\n.\x00branch.topic.merge\nrefs/heads/main\x00" ++
                    "branch.gone.remote\norigin\x00branch.gone.merge\nrefs/heads/gone\x00")))
          let (none_, _) := gitBranches (model (scriptOf configRun "" 1))
          reply ==
              .finished
                (.ok
                  { locals :=
                      #[{ name := "a/b" }, { name := "main", upstream := some ⟨"origin", "main"⟩ },
                        { name := "topic", upstream := some ⟨".", "main"⟩ }]
                    remotes := #[{ name := "origin", branches := #["main"] }] }) &&
            after.processes.started == #[refsRun, configRun, remoteRun, remoteRefsRun] &&
            none_ ==
              .finished
                (.ok
                  { locals := #[{ name := "a/b" }, { name := "main" }, { name := "topic" }]
                    remotes := #[{ name := "origin", branches := #["main"] }] }) },
    { name :=
        "a delete without force git refuses with status 1 is not fully merged when the branch exists, no worktree has it checked out and no worktree is rebasing or bisecting, each worktree asked once, with git's output; with the branch gone, checked out in a linked worktree, a rebase of either backend or a bisect in progress in any worktree, or a worktree that cannot be asked, it is git's refusal; a forced refusal reads nothing more"
      run :=
        pure <|
          let (notMerged, after) :=
            gitWrite (.deleteBranch { name := "side" }) (deleting 0 mainOnly)
          let (gone, _) := gitWrite (.deleteBranch { name := "side" }) (deleting 1 mainOnly)
          let (used, _) :=
            gitWrite (.deleteBranch { name := "side" })
              (deleting 0 (mainOnly ++ "worktree /w\x00HEAD 0\x00branch refs/heads/side\x00\x00"))
          let forcedRun := gitRun #["branch", "-D", "side"]
          let (forced, forcedAfter) :=
            gitWrite (.deleteBranch { name := "side", force := true })
              { processes := { scripts := #[scriptOf forcedRun "" 1 "error: no\n"] } }
          let (otherIdle, otherAfter) :=
            gitWrite (.deleteBranch { name := "side" }) (deleting 0 detachedW #["/r", "/w"])
          let rebasing (backend : String) :=
            (gitWrite (.deleteBranch { name := "side" })
                (deleting 0 detachedW #["/r", "/w"]
                  #[s!"/r/.git/worktrees/w/{backend}/head-name"])).1
          let (bisecting, _) :=
            gitWrite (.deleteBranch { name := "side" })
              (deleting 0 detachedW #["/r", "/w"] #["/r/.git/worktrees/w/BISECT_START"])
          let (rootRebasing, _) :=
            gitWrite (.deleteBranch { name := "side" })
              (deleting 0 mainOnly #["/r"] #["/r/.git/rebase-merge/head-name"])
          let (untold, _) :=
            gitWrite (.deleteBranch { name := "side" }) (deleting 0 detachedW #["/r"])
          let gitRefused : Job.Outcome (Except VersionControl.Error Unit) :=
            .finished (.error (.failed (.code 1) "error: the branch 'side' is not fully merged"))
          notMerged ==
              .finished
                (.error (.notMerged "side" "error: the branch 'side' is not fully merged")) &&
            after.processes.started == #[deleteRun, existsRun, listRun, busyRun "/r"] &&
            otherIdle ==
              .finished
                (.error (.notMerged "side" "error: the branch 'side' is not fully merged")) &&
            otherAfter.processes.started ==
              #[deleteRun, existsRun, listRun, busyRun "/r", busyRun "/w"] &&
            rebasing "rebase-merge" == gitRefused &&
            rebasing "rebase-apply" == gitRefused &&
            bisecting == gitRefused &&
            rootRebasing == gitRefused &&
            untold == gitRefused &&
            gone ==
              .finished
                (.error (.failed (.code 1) "error: the branch 'side' is not fully merged")) &&
            used ==
              .finished
                (.error (.failed (.code 1) "error: the branch 'side' is not fully merged")) &&
            forced == .finished (.error (.failed (.code 1) "error: no")) &&
            forcedAfter.processes.started == #[forcedRun] },
    { name :=
        "a checkout, a create, a rename, a delete and a set upstream of a dashed name are refused before anything runs"
      run :=
        pure <|
          let refusedFirst : Job.Outcome (Except VersionControl.Error Unit) × JobModel → Bool
            | (.finished (.error (.invalid _)), after) => after.processes.started.isEmpty
            | _ => false
          refusedFirst (gitWrite (.checkout (.branch "-b")) {}) &&
            refusedFirst
              (gitWrite (.createBranch { name := "n", start := "-s", checkout := true }) {}) &&
            refusedFirst (gitWrite (.renameBranch "o" "-n") {}) &&
            refusedFirst (gitWrite (.deleteBranch { name := "-d" }) {}) &&
            refusedFirst (gitWrite (.setUpstream "b" ⟨"origin", "-m"⟩) {}) }]

/-- The checks of the git implementation (`VersionControl/Git.lean`)
on the job model: the command lines it runs and how it reads what they
answer. -/
def versionControlGitChecks : List Check :=
  let status := gitStatus
  let statusArguments :=
    #["-c", "status.renames=true", "-c", "diff.renames=true", "status", "--porcelain=v2", "-z",
      "--branch", "--untracked-files=all", "--find-renames"]
  -- The version-control contract's repositories, each read by the git
  -- implementation's status on the job model that prints it
  -- (`Repository.jobModel`): the third way the contract runs.
  (VersionControlContract.properties.map fun property =>
              { name :=
                  s!"the git implementation's status on the job model reads the repository of the version-control contract's property {property.name} as the model's"
                run :=
                  pure
                    ((gitStatus (property.repository.jobModel "git" "/r")).1 ==
                      .finished (.ok property.repository.status)) }) ++
            [{  name :=
                  "a status read runs git -c status.renames=true -c diff.renames=true status --porcelain=v2 -z --branch --untracked-files=all --find-renames in the root, once, with GIT_DIR, GIT_WORK_TREE and GIT_INDEX_FILE removed, GIT_OPTIONAL_LOCKS=0 and GIT_LITERAL_PATHSPECS=1"
                run :=
                  pure <|
                    let (read, after) := status (mixedRepository.jobModel "git" "/r")
                    read == .finished (.ok mixedStatus) &&
                      after.processes.started == #[gitRun statusArguments] },
              { name :=
                  "staging runs git add --all -- and the paths, in the root, a path with a space whole"
                run :=
                  pure <|
                    let (reply, after) :=
                      gitStage #["with space.txt", "b.txt"]
                        (mixedRepository.jobModel "git" "/r" #[.stage #["with space.txt", "b.txt"]])
                    reply == .finished (.ok ()) &&
                      after.processes.started ==
                        #[gitRun #["add", "--all", "--", "with space.txt", "b.txt"]] },
              { name := "unstaging runs git reset -q -- and the paths, in the root"
                run :=
                  pure <|
                    let (reply, after) :=
                      gitUnstage #["new.txt", "old.txt"]
                        (mixedRepository.jobModel "git" "/r" #[.unstage #["new.txt", "old.txt"]])
                    reply == .finished (.ok ()) &&
                      after.processes.started ==
                        #[gitRun #["reset", "-q", "--", "new.txt", "old.txt"]] },
              { name :=
                  "discarding a hunk runs git -c core.autocrlf=false -c apply.whitespace=nowarn -c apply.ignoreWhitespace=false apply --reverse - in the root, under the read environment, fed the hunk's discard patch, whose two starts are the hunk's row in the working file"
                run :=
                  pure <|
                    let hunk := VersionControl.LineHunk.make 2 5 "a\n" "b\n" "B\n" "c\n"
                    let (reply, after) :=
                      gitDiscard (.hunk "with space.txt" hunk)
                        (mixedRepository.jobModel "git" "/r" #[.discard (.hunk "" hunk)])
                    reply == .finished (.ok ()) && after.processes.started == #[gitDiscardRun] &&
                      after.processes.fed ==
                        #[(gitDiscardRun,
                            ("diff --git \"a/with space.txt\" \"b/with space.txt\"\n--- \"a/with space.txt\"\n+++ \"b/with space.txt\"\n" ++
                                "@@ -6,3 +6,3 @@\n a\n-b\n+B\n c\n").toUTF8)] &&
                      VersionControl.Git.discardPatch "with space.txt" hunk ==
                        VersionControl.Git.patch "with space.txt" { hunk with oldLine := 5 } true },
              { name :=
                  "discarding files runs git checkout-index --force -- and the paths in the root, and discarding untracked files git clean --force --quiet -- and the paths"
                run :=
                  pure <|
                    let (restored, restoredAfter) :=
                      gitDiscard (.files #["a.txt", "with space.txt"])
                        (mixedRepository.jobModel "git" "/r"
                          #[.discard (.files #["a.txt", "with space.txt"])])
                    let (cleaned, cleanedAfter) :=
                      gitDiscard (.untracked #["u.txt", "d/u.txt"])
                        (mixedRepository.jobModel "git" "/r"
                          #[.discard (.untracked #["u.txt", "d/u.txt"])])
                    restored == .finished (.ok ()) &&
                      restoredAfter.processes.started ==
                        #[gitRun #["checkout-index", "--force", "--", "a.txt", "with space.txt"]] &&
                      cleaned == .finished (.ok ()) &&
                      cleanedAfter.processes.started ==
                        #[gitRun #["clean", "--force", "--quiet", "--", "u.txt", "d/u.txt"]] },
              { name :=
                  "discarding no files or no untracked paths runs nothing, so a git clean of no path never deletes every untracked file"
                run :=
                  pure <|
                    let (restored, restoredAfter) := gitDiscard (.files #[]) {}
                    let (cleaned, cleanedAfter) := gitDiscard (.untracked #[]) {}
                    restored == .finished (.ok ()) && restoredAfter.processes.started == #[] &&
                      cleaned == .finished (.ok ()) &&
                      cleanedAfter.processes.started == #[] },
              { name :=
                  "a discard git refuses, of a hunk, of files or of untracked files, failed, with what git said"
                run :=
                  pure <|
                    let hunk := VersionControl.LineHunk.make 0 0 "" "x\n" "y\n" ""
                    (gitDiscard (.hunk "a.txt" hunk)
                            (refusing gitDiscardRun "error: patch failed: a.txt:1\n")).1 ==
                        .finished (.error (.failed (.code 1) "error: patch failed: a.txt:1")) &&
                      (gitDiscard (.files #["nope.txt"])
                            (refusing (gitRun #["checkout-index", "--force", "--", "nope.txt"])
                              "git checkout-index: nope.txt is not in the cache\n")).1 ==
                        .finished
                          (.error
                            (.failed (.code 1)
                              "git checkout-index: nope.txt is not in the cache")) &&
                      (gitDiscard (.untracked #["u.txt"])
                            (refusing (gitRun #["clean", "--force", "--quiet", "--", "u.txt"])
                              "fatal: no\n")).1 ==
                        .finished (.error (.failed (.code 1) "fatal: no")) },
              { name := "with no git to run, a status read could not run, as notFound"
                run :=
                  pure (status {} matches (.finished (.error (.couldNotRun (.notFound _))), _)) },
              { name :=
                  "a status read git refuses with status 128 failed, with what git said on its standard error"
                run :=
                  pure <|
                    (status
                          (statusAnswering
                            (.ok
                              { exit := .code 128, stdout := .empty
                                stderr := "fatal: not a git repository\n".toUTF8 }))).1 ==
                      .finished (.error (.failed (.code 128) "fatal: not a git repository")) },
              { name := "a write git refuses with status 128 failed, and is not read as a success"
                run :=
                  pure <|
                    let model : JobModel :=
                      {
                        processes :=
                          {
                            scripts :=
                              #[{ command := gitRun #["add", "--all", "--", "nope.txt"]
                                  reply :=
                                    .ok {
                                        exit := .code 128, stdout := .empty
                                        stderr :=
                                          "fatal: pathspec 'nope.txt' did not match any files\n".toUTF8 } }] } }
                    (gitStage #["nope.txt"] model).1 ==
                      .finished
                        (.error
                          (.failed (.code 128)
                            "fatal: pathspec 'nope.txt' did not match any files")) },
              { name :=
                  "a status read past the output limit could not run, and is never read cut short"
                run :=
                  pure <|
                    (status
                          (statusAnswering
                            (.error (.outputTooLarge .out VersionControl.Git.statusOutput)))).1 ==
                      .finished
                        (.error
                          (.couldNotRun (.outputTooLarge .out VersionControl.Git.statusOutput))) },
              { name := "a status read past its time limit could not run, as timedOut"
                run :=
                  pure <|
                    (status
                          (statusAnswering
                            (VersionControl.Model.Repository.ran porcelainClean.toUTF8)
                            (VersionControl.Git.gitTime + 1))).1 ==
                      .finished (.error (.couldNotRun (.timedOut VersionControl.Git.gitTime))) },
              { name := "a status read git answers with what cannot be read is unparsable"
                run :=
                  pure <|
                    (status
                          (statusAnswering
                            (VersionControl.Model.Repository.ran "x what\x00".toUTF8))).1 matches
                      .finished (.error (.unparsable _)) }] ++
          versionControlCommitGitChecks ++
        versionControlRemoteGitChecks ++
      versionControlBranchGitChecks ++
    versionControlStashGitChecks

/-- The git implementation's worktree list in `/r` on `model`. -/
def gitWorktrees (model : JobModel) :
    Job.Outcome (Except VersionControl.Error (Array VersionControl.Worktree)) × JobModel :=
  (VersionControl.Git.handler "git" "/r" .worktrees :
        JobM (Except VersionControl.Error (Array VersionControl.Worktree))).runModel
    model

/-- The git implementation's change of `revision` against `against` in `/r`
on `model`. -/
def gitChanges (revision against : String) (model : JobModel) :
    Job.Outcome (Except VersionControl.Error VersionControl.Changes) × JobModel :=
  (VersionControl.Git.handler "git" "/r" (.changes revision against) :
        JobM (Except VersionControl.Error VersionControl.Changes)).runModel
    model

/-- The git implementation's making of a worktree in `/r` on `model`. -/
def gitAddWorktree (path : System.FilePath) (branch : String) (start : Option String)
    (model : JobModel) : Job.Outcome (Except VersionControl.Error Unit) × JobModel :=
  (VersionControl.Git.handler "git" "/r" (.addWorktree path branch start) :
        JobM (Except VersionControl.Error Unit)).runModel
    model

/-- The git implementation's removal of a worktree in `/r` on `model`. -/
def gitRemoveWorktree (path : System.FilePath) (model : JobModel) :
    Job.Outcome (Except VersionControl.Error Unit) × JobModel :=
  (VersionControl.Git.handler "git" "/r" (.removeWorktree path) :
        JobM (Except VersionControl.Error Unit)).runModel
    model

/-- A script of `command` that exits `status` having printed `stdout`, taking
`takes` milliseconds. -/
def printing (command : Process.Command) (stdout : String) (status : Nat := 0) (takes : Nat := 0) :
    Process.Script :=
  { command, takes,
    reply := .ok { exit := .code status, stdout := stdout.toUTF8, stderr := .empty } }

/-- The scripts of a change of `feature` against `main` in `/r`: each name
resolved, their merge base `B`, a raw diff of `a` modified, `c` added, `d`
deleted and a submodule `sub` added, and the batch of the four blobs. -/
def changesScripts : Array Process.Script :=
  #[printing (gitRun #["rev-parse", "--verify", "--quiet", "feature^{commit}"]) "F\n",
    printing (gitRun #["rev-parse", "--verify", "--quiet", "main^{commit}"]) "M\n",
    printing (gitRun #["merge-base", "F", "M"]) "B\n",
    printing (gitRun #["diff-tree", "-r", "-z", "--no-renames", "B", "F"])
      (":100644 100644 a1 a2 M\x00a\x00:000000 100644 0 c1 A\x00c\x00" ++
        ":100644 000000 d1 0 D\x00d\x00:000000 160000 0 s1 A\x00sub\x00"),
    printing (gitRun #["cat-file", "--batch"])
      "a1 blob 2\n1\n\na2 blob 2\n2\n\nc1 blob 4\nnew\n\nd1 blob 2\nd\n\n"]

/-- The checks of the git implementation's worktrees, branches and changes
(`VersionControl/Git.lean`) on the job model: the command lines, their
environments and limits, and how what they answer is read. -/
def versionControlWorktreeGitChecks : List Check :=
  let listRun := gitRun #["worktree", "list", "--porcelain", "-z"]
  let linked : VersionControl.Model.Repository :=
    { VersionControlContract.clean
        #[("a", "a")] with
      branches := #[("b", "head")]
      linked := #[{ path := "/w", branch := some "b" }, { path := "/d", branch := none }] }
  let changesModel : JobModel := { processes := { scripts := changesScripts } }
  let resolveRun (name : String) :=
    gitRun #["rev-parse", "--verify", "--quiet", s!"{name}^\{commit}"]
  let addRun := gitWorktreeRun #["worktree", "add", "--quiet", "-b", "f", "/f", "HEAD"]
  let existsRun (branch : String) :=
    gitRun #["rev-parse", "--verify", "--quiet", s!"refs/heads/{branch}"]
  let deleteRun := gitRun #["branch", "-D", "f"]
  let addModel (takes : Nat) : JobModel :=
    {
      processes :=
        {
          scripts :=
            #[printing (existsRun "f") "" 1, printing addRun "" (takes := takes),
              printing deleteRun ""] } }
  [{  name :=
        "a worktree list runs git worktree list --porcelain -z in the root, once, under the environment of every read, and reads the main worktree first and the linked ones in path order"
      run :=
        pure <|
          let (reply, after) := gitWorktrees (linked.jobModel "git" "/r")
          reply ==
              .finished
                (.ok
                  #[{ path := "/r", head := .branch "main" }, { path := "/d", head := .detached },
                    { path := "/w", head := .branch "b" }]) &&
            after.processes.started == #[listRun] },
    { name := "a worktree list git answers with what cannot be read is unparsable"
      run :=
        pure <|
          (gitWorktrees
                { processes := { scripts := #[printing listRun "HEAD 0\x00\x00"] } }).1 matches
            .finished (.error (.unparsable _)) },
    { name :=
        "a change resolves both names to commits, reads their merge base, the raw diff of the revision against it, and every blob in one cat-file --batch fed their ids a line each; a submodule's side is its commit as git prints it"
      run :=
        pure <|
          let (reply, after) := gitChanges "feature" "main" changesModel
          reply ==
              .finished
                (.ok
                  { base := "B", tip := "F"
                    files :=
                      #[{ path := "a", old := some "1\n", new := some "2\n" },
                        { path := "c", old := none, new := some "new\n" },
                        { path := "d", old := some "d\n", new := none },
                        { path := "sub", old := none, new := some "Subproject commit s1\n" }] }) &&
            after.processes.started == changesScripts.map (·.command) &&
            after.processes.fed ==
              #[(gitRun #["cat-file", "--batch"], "a1\na2\nc1\nd1\n".toUTF8)] },
    { name :=
        "a name rev-parse refuses with status 1 is not a commit, refused with status 1, and nothing more runs"
      run :=
        pure <|
          let model : JobModel :=
            { processes := { scripts := #[printing (resolveRun "nope") "" 1] } }
          let (reply, after) := gitChanges "nope" "main" model
          reply == .finished (.error (.failed (.code 1) "nope is not a commit")) &&
            after.processes.started == #[resolveRun "nope"] },
    { name :=
        "two commits merge-base answers with status 1 and nothing printed have no merge base, refused with status 1, and nothing more runs"
      run :=
        pure <|
          let model : JobModel :=
            {
              processes :=
                {
                  scripts :=
                    (changesScripts.extract 0 2) ++
                      #[printing (gitRun #["merge-base", "F", "M"]) "" 1] } }
          let (reply, after) := gitChanges "feature" "main" model
          reply == .finished (.error (.failed (.code 1) "feature and main have no merge base")) &&
            after.processes.started == (changesScripts.extract 0 3).map (·.command) },
    { name := "a batch that does not name an id asked for is unparsable"
      run :=
        pure <|
          let model : JobModel :=
            {
              processes :=
                {
                  scripts :=
                    (changesScripts.extract 0 4) ++
                      #[printing (gitRun #["cat-file", "--batch"]) "a1 blob 2\n1\n\n"] } }
          (gitChanges "feature" "main" model).1 matches .finished (.error (.unparsable _)) },
    { name :=
        "a name that starts with -, and a worktree path that is not absolute, are refused as invalid before any process starts"
      run :=
        pure <|
          let invalid {α : Type} : Job.Outcome (Except VersionControl.Error α) × JobModel → Bool
            | (.finished (.error (.invalid _)), after) => after.processes.started.isEmpty
            | _ => false
          invalid (gitChanges "-x" "main" {}) && invalid (gitChanges "main" "-x" {}) &&
            invalid (gitAddWorktree "f" "f" (some "HEAD") {}) &&
            invalid (gitAddWorktree "/f" "-f" (some "HEAD") {}) &&
            invalid (gitAddWorktree "/f" "f" (some "--orphan") {}) &&
            invalid (gitRemoveWorktree "w" {}) },
    { name :=
        "creating a worktree for a new branch checks there is no local branch of that name, then runs git worktree add --quiet -b and the branch, the path and the start, under a commit's environment, within the worktree time limit and not the read's; one that could not run deletes nothing"
      run :=
        pure <|
          let (reply, after) :=
            gitAddWorktree "/f" "f" (some "HEAD") (addModel (VersionControl.Git.gitTime + 1))
          let (late, lateAfter) :=
            gitAddWorktree "/f" "f" (some "HEAD") (addModel (VersionControl.Git.worktreeTime + 1))
          reply == .finished (.ok ()) && after.processes.started == #[existsRun "f", addRun] &&
            late == .finished (.error (.couldNotRun (.timedOut VersionControl.Git.worktreeTime))) &&
            lateAfter.processes.started == #[existsRun "f", addRun] },
    { name :=
        "creating a worktree for a new branch whose name a local branch has is refused with status 128 before git worktree add runs"
      run :=
        pure <|
          let (reply, after) :=
            gitAddWorktree "/f" "f" (some "HEAD")
              { processes := { scripts := #[printing (existsRun "f") "0\n", printing addRun ""] } }
          reply ==
              .finished (.error (.failed (.code 128) "fatal: a branch named 'f' already exists")) &&
            after.processes.started == #[existsRun "f"] },
    { name :=
        "a worktree for a new branch that git worktree add refuses is refused with git's status and message, and the branch git made first is deleted with git branch -D, so a refusal leaves the branches as they were"
      run :=
        pure <|
          let refusing : Process.Script :=
            { command := addRun,
              reply :=
                .ok {
                    exit := .code 128, stdout := .empty
                    stderr := "fatal: '/f' already exists\n".toUTF8 } }
          let (reply, after) :=
            gitAddWorktree "/f" "f" (some "HEAD")
              {
                processes :=
                  {
                    scripts :=
                      #[printing (existsRun "f") "" 1, refusing, printing deleteRun "" 1] } }
          reply == .finished (.error (.failed (.code 128) "fatal: '/f' already exists")) &&
            after.processes.started == #[existsRun "f", addRun, deleteRun] },
    { name :=
        "creating a worktree on an existing branch checks the branch is a local one, then runs git worktree add --quiet and the path and the branch; a branch that is not there is refused with status 128 before git worktree add runs"
      run :=
        pure <|
          let add := gitWorktreeRun #["worktree", "add", "--quiet", "/f", "b"]
          let (reply, after) :=
            gitAddWorktree "/f" "b" none
              { processes := { scripts := #[printing (existsRun "b") "0\n", printing add ""] } }
          let (missing, refused) :=
            gitAddWorktree "/f" "b" none
              { processes := { scripts := #[printing (existsRun "b") "" 1, printing add ""] } }
          reply == .finished (.ok ()) && after.processes.started == #[existsRun "b", add] &&
            missing == .finished (.error (.failed (.code 128) "fatal: invalid reference: b")) &&
            refused.processes.started == #[existsRun "b"] },
    { name :=
        "removing a worktree runs git -c status.showUntrackedFiles=normal worktree remove and the path, under a commit's environment, and a refusal is git's"
      run :=
        pure <|
          let remove :=
            gitWorktreeRun #["-c", "status.showUntrackedFiles=normal", "worktree", "remove", "/w"]
          let (reply, after) :=
            gitRemoveWorktree "/w" { processes := { scripts := #[printing remove ""] } }
          let (refused, _) :=
            gitRemoveWorktree "/w"
              {
                processes :=
                  {
                    scripts :=
                      #[{ command := remove
                          reply :=
                            .ok {
                                exit := .code 128, stdout := .empty
                                stderr := "fatal: '/w' is a main working tree\n".toUTF8 } }] } }
          reply == .finished (.ok ()) && after.processes.started == #[remove] &&
            refused ==
              .finished (.error (.failed (.code 128) "fatal: '/w' is a main working tree")) }]

/-- The git implementation's read of `path` at `revision` in `/r` on
`model`. -/
def gitShow (revision path : String) (model : JobModel) :
    Job.Outcome (Except VersionControl.Error (Option String)) × JobModel :=
  (VersionControl.Git.handler "git" "/r" (.fileAt revision path) :
        JobM (Except VersionControl.Error (Option String))).runModel
    model

/-- The git implementation's question of what to watch in `/r` on
`model`. -/
def gitWatched (model : JobModel) :
    Job.Outcome (Except VersionControl.Error VersionControl.Watched) × JobModel :=
  (VersionControl.Git.handler "git" "/r" .watched :
        JobM (Except VersionControl.Error VersionControl.Watched)).runModel
    model

/-- The job model in which `git rev-parse --git-dir --git-common-dir` in `/r`
prints `stdout`. -/
def watchedAnswering (stdout : String) : JobModel :=
  {
    processes :=
      {
        scripts :=
          #[{ command := gitRun #["rev-parse", "--git-dir", "--git-common-dir"]
              reply := VersionControl.Model.Repository.ran stdout.toUTF8 }] } }

/-- The checks of the git implementation's `show` and `watched` on the job
model: the command lines they run, and how they read what those answer. -/
def versionControlShowChecks : List Check :=
  let repository : VersionControl.Model.Repository :=
    { VersionControlContract.clean #[("src/a.txt", "one\n")] with
      revisions := #[("v1", #[("src/a.txt", "then\n")])] }
  let blob := VersionControl.Model.blobId
  [{  name :=
        "fileAt runs git rev-parse --verify --quiet <revision>:<path> in the root, then git cat-file blob with the id it printed, and answers the blob's content"
      run :=
        pure <|
          let (head, after) := gitShow "HEAD" "src/a.txt" (repository.jobModel "git" "/r")
          let (named, _) := gitShow "v1" "src/a.txt" (repository.jobModel "git" "/r")
          head == .finished (.ok (some "one\n")) && named == .finished (.ok (some "then\n")) &&
            after.processes.started ==
              #[gitRun #["rev-parse", "--verify", "--quiet", "HEAD:src/a.txt"],
                gitRun #["cat-file", "blob", blob "one\n"]] },
    { name := "fileAt of a path the revision lacks is none: rev-parse exits 1 and no cat-file runs"
      run :=
        pure <|
          let model := repository.jobModel "git" "/r" (missing := #[("HEAD", "n.txt")])
          let (missing, after) := gitShow "HEAD" "n.txt" model
          missing == .finished (.ok none) &&
            after.processes.started ==
              #[gitRun #["rev-parse", "--verify", "--quiet", "HEAD:n.txt"]] },
    { name := "fileAt whose rev-parse fails otherwise failed, with what git said"
      run :=
        pure <|
          let model : JobModel :=
            {
              processes :=
                {
                  scripts :=
                    #[{ command := gitRun #["rev-parse", "--verify", "--quiet", "HEAD:a.txt"]
                        reply :=
                          .ok {
                              exit := .code 128, stdout := .empty
                              stderr := "fatal: not a git repository\n".toUTF8 } }] } }
          (gitShow "HEAD" "a.txt" model).1 ==
            .finished (.error (.failed (.code 128) "fatal: not a git repository")) },
    { name :=
        "watched runs git rev-parse --git-dir --git-common-dir in the root, resolves what is relative against it, and names HEAD and the index of the git directory, the common directory's packed-refs, and its refs as a tree"
      run :=
        pure <|
          let (main, after) := gitWatched (watchedAnswering ".git\n.git\n")
          let (linked, _) := gitWatched (watchedAnswering "/m/.git/worktrees/w\n/m/.git\n")
          main ==
              .finished
                (.ok
                  { directory := "/r/.git",
                    paths := #["/r/.git/HEAD", "/r/.git/index", "/r/.git/packed-refs"]
                    trees := #["/r/.git/refs"] }) &&
            linked ==
              .finished
                (.ok
                  { directory := "/m/.git"
                    paths :=
                      #["/m/.git/worktrees/w/HEAD", "/m/.git/worktrees/w/index",
                        "/m/.git/packed-refs"]
                    trees := #["/m/.git/refs"] }) &&
            after.processes.started == #[gitRun #["rev-parse", "--git-dir", "--git-common-dir"]] },
    { name := "watched whose output is not two lines is unparsable"
      run :=
        pure <|
          (gitWatched (watchedAnswering ".git\n")).1 matches .finished (.error (.unparsable _)) },
    { name :=
        "a change matters at HEAD, the index, packed-refs or under refs, and when changes were missed; not at a lock file, an object or a log"
      run :=
        pure <|
          let watched : VersionControl.Watched :=
            { directory := "/r/.git",
              paths := #["/r/.git/HEAD", "/r/.git/index", "/r/.git/packed-refs"]
              trees := #["/r/.git/refs"] }
          let at_ (path : System.FilePath) (kinds : FileWatch.Kinds := { written := true }) :=
            watched.matters { path, kinds }
          at_ "/r/.git/HEAD" && at_ "/r/.git/index" && at_ "/r/.git/packed-refs" &&
            at_ "/r/.git/refs/heads/main" &&
            at_ "/r/.git" { missed := true } &&
            !at_ "/r/.git/index.lock" &&
            !at_ "/r/.git/refs/heads/main.lock" &&
            !at_ "/r/.git/objects/ab/cdef" &&
            !at_ "/r/.git/logs/HEAD" &&
            !at_ "/r/.git/refsx" },
    { name :=
        "the model answers fileAt from HEAD's files, a named revision's, and the index for the empty revision, and none otherwise; and watched from its git and common directories"
      run :=
        pure <|
          let fileAt (repository : VersionControl.Model.Repository) (revision : String) :
            Except VersionControl.Error (Option String) :=
            (VersionControl.Model.handle (.fileAt revision "src/a.txt") repository).1
          let watched : Except VersionControl.Error VersionControl.Watched :=
            (VersionControl.Model.handle .watched repository).1
          let staged := { repository with index := #[("src/a.txt", .file "staged\n")] }
          fileAt repository "HEAD" == .ok (some "one\n") &&
            fileAt repository "v1" == .ok (some "then\n") &&
            fileAt staged "" == .ok (some "staged\n") &&
            fileAt repository "v2" == .ok none &&
            watched ==
              .ok {
                  directory := "/r/.git",
                  paths := #["/r/.git/HEAD", "/r/.git/index", "/r/.git/packed-refs"]
                  trees := #["/r/.git/refs"] } }]

end VersionControlTest

namespace VersionControlTest

open Editor

/-- The git implementation's log of `revision` in `/r` on `model`. -/
def gitLog (revision : String) (limit : Nat) (model : JobModel) :
    Job.Outcome (Except VersionControl.Error (Array VersionControl.LogEntry)) × JobModel :=
  (VersionControl.Git.handler "git" "/r" (.log revision limit) :
        JobM (Except VersionControl.Error (Array VersionControl.LogEntry))).runModel
    model

/-- The git implementation's blame of `path` at `revision` in `/r` on
`model`. -/
def gitBlame (revision path : String) (model : JobModel) :
    Job.Outcome (Except VersionControl.Error (Option VersionControl.Blame)) × JobModel :=
  (VersionControl.Git.handler "git" "/r" (.blame revision path) :
        JobM (Except VersionControl.Error (Option VersionControl.Blame))).runModel
    model

/-- The git implementation's range-diff in `/r` on `model`. -/
def gitRangeDiff (base old new : String) (model : JobModel) :
    Job.Outcome (Except VersionControl.Error VersionControl.RangeDiff) × JobModel :=
  (VersionControl.Git.handler "git" "/r" (.rangeDiff base old new) :
        JobM (Except VersionControl.Error VersionControl.RangeDiff)).runModel
    model

/-- The command that resolves `name` to a commit in `/r`. -/
def resolveRun (name : String) : Process.Command :=
  gitRun #["rev-parse", "--verify", "--quiet", s!"{name}^\{commit}"]

/-- The command a log of the commit `id` runs in `/r`, at most `limit`. -/
def logRun (id : String) (limit : Nat) : Process.Command :=
  gitRun
    #["rev-list", "--first-parent", s!"--max-count={limit}", "--no-commit-header",
      "--encoding=UTF-8", "--format=%H%x00%P%x00%an%x00%at%x00%s", id, "--"]

/-- The command a blame of `path` at the commit `id` runs in `/r`. -/
def blameRun (id path : String) : Process.Command :=
  gitRun #["blame", "--porcelain", "--ignore-revs-file=", id, "--", path]

/-- The git implementation's full-message read of `revision` in `/r` on
`model`. -/
def gitFullMessage (revision : String) (model : JobModel) :
    Job.Outcome (Except VersionControl.Error String) × JobModel :=
  (VersionControl.Git.handler "git" "/r" (.fullMessage revision) :
        JobM (Except VersionControl.Error String)).runModel
    model

/-- The checks of the git implementation's history reads
(`VersionControl/Git.lean`) on the job model: the command lines of
a log, a blame, a range-diff and a change against no base, and how what
they answer is read. -/
def versionControlHistoryGitChecks : List Check :=
  let authored : VersionControl.Authored := { author := "Bé", time := 7, subject := "s" }
  let blamed :=
    "H 1 1 1\nauthor Bé\nauthor-mail <a@example.com>\nauthor-time 7\nsummary s\nfilename a\n\tone\n"
  let rangeRun :=
    gitRun #["range-diff", "--no-color", "--no-notes", "--creation-factor=60", "B", "O", "N"]
  [{  name :=
        "a log resolves its revision to a commit, then runs git rev-list --first-parent --max-count=<limit> --no-commit-header --encoding=UTF-8 with the format of five NUL-separated fields, on the id and --, and reads each commit"
      run :=
        pure <|
          let model : JobModel :=
            {
              processes :=
                {
                  scripts :=
                    #[printing (resolveRun "main") "H\n",
                      printing (logRun "H" 3) "H\x00P\x00Bé\x007\x00s\nP\x00\x00a\x001\x00p\n"] } }
          let (reply, after) := gitLog "main" 3 model
          reply ==
              .finished
                (.ok
                  #[{ id := "H", parents := #["P"], authored },
                    { id := "P", authored := { author := "a", time := 1, subject := "p" } }]) &&
            after.processes.started == #[resolveRun "main", logRun "H" 3] },
    { name :=
        "a log of a name rev-parse refuses is not a commit, refused with status 1, and nothing more runs"
      run :=
        pure <|
          let model : JobModel :=
            { processes := { scripts := #[printing (resolveRun "nope") "" 1] } }
          let (reply, after) := gitLog "nope" 3 model
          reply == .finished (.error (.failed (.code 1) "nope is not a commit")) &&
            after.processes.started == #[resolveRun "nope"] },
    { name := "a log git prints what cannot be read of is unparsable"
      run :=
        pure <|
          let model : JobModel :=
            {
              processes :=
                {
                  scripts :=
                    #[printing (resolveRun "main") "H\n", printing (logRun "H" 3) "H\x00\n"] } }
          (gitLog "main" 3 model).1 matches .finished (.error (.unparsable _)) },
    { name :=
        "a blame resolves its revision, checks the path is there with git rev-parse --verify --quiet <id>:<path>, then runs git blame --porcelain --ignore-revs-file= <id> -- <path> and reads each line's commit and author"
      run :=
        pure <|
          let model : JobModel :=
            {
              processes :=
                {
                  scripts :=
                    #[printing (resolveRun "HEAD") "H\n",
                      printing (gitRun #["rev-parse", "--verify", "--quiet", "H:a"]) "X\n",
                      printing (blameRun "H" "a") blamed] } }
          let (reply, after) := gitBlame "HEAD" "a" model
          reply ==
              .finished
                (.ok
                  (some
                    { commits := #[("H", authored)], lines := #[{ id := "H", text := "one" }] })) &&
            after.processes.started ==
              #[resolveRun "HEAD", gitRun #["rev-parse", "--verify", "--quiet", "H:a"],
                blameRun "H" "a"] },
    { name := "a blame of a path rev-parse says the revision lacks is none, and no blame runs"
      run :=
        pure <|
          let model : JobModel :=
            {
              processes :=
                {
                  scripts :=
                    #[printing (resolveRun "HEAD") "H\n",
                      printing (gitRun #["rev-parse", "--verify", "--quiet", "H:nope"]) "" 1] } }
          let (reply, after) := gitBlame "HEAD" "nope" model
          reply == .finished (.ok none) &&
            after.processes.started ==
              #[resolveRun "HEAD", gitRun #["rev-parse", "--verify", "--quiet", "H:nope"]] },
    { name :=
        "a range-diff resolves its three names, then runs git range-diff --no-color --no-notes --creation-factor=60 on the ids, and reads its pairs and keeps its text"
      run :=
        pure <|
          let printed := "1:  1111111 = 1:  2222222 p\n-:  ------- > 2:  3333333 q\n"
          let model : JobModel :=
            {
              processes :=
                {
                  scripts :=
                    #[printing (resolveRun "base") "B\n", printing (resolveRun "old") "O\n",
                      printing (resolveRun "HEAD") "N\n", printing rangeRun printed] } }
          let (reply, after) := gitRangeDiff "base" "old" "HEAD" model
          reply ==
              .finished
                (.ok
                  { pairs :=
                      #[{ old := some 1, new := some 1, relation := .same },
                        { old := none, new := some 2, relation := .added }]
                    text := printed }) &&
            after.processes.started ==
              #[resolveRun "base", resolveRun "old", resolveRun "HEAD", rangeRun] },
    { name :=
        "a change against no base resolves its revision, hashes the empty tree with git hash-object -t tree --stdin fed nothing, and diffs the revision against it: every file added, the base empty and the tip the revision's id"
      run :=
        pure <|
          let hashRun := gitRun #["hash-object", "-t", "tree", "--stdin"]
          let model : JobModel :=
            {
              processes :=
                {
                  scripts :=
                    #[printing (resolveRun "R") "R\n", printing hashRun "E\n",
                      printing (gitRun #["diff-tree", "-r", "-z", "--no-renames", "E", "R"])
                        ":000000 100644 0 a1 A\x00a\x00",
                      printing (gitRun #["cat-file", "--batch"]) "a1 blob 2\n1\n\n"] } }
          let (reply, after) := gitChanges "R" "" model
          reply ==
              .finished
                (.ok
                  { base := "", tip := "R"
                    files := #[{ path := "a", old := none, new := some "1\n" }] }) &&
            after.processes.started.map (·.arguments) ==
              #[(resolveRun "R").arguments, hashRun.arguments,
                #["diff-tree", "-r", "-z", "--no-renames", "E", "R"], #["cat-file", "--batch"]] &&
            after.processes.fed.find? (·.1 == hashRun) == some (hashRun, .empty) },
    { name :=
        "a log, a blame or a range-diff of a name that starts with - is refused before any process starts"
      run :=
        pure <|
          let refusedFirst {α : Type} :
            Job.Outcome (Except VersionControl.Error α) × JobModel → Bool
            | (.finished (.error (.invalid _)), after) => after.processes.started.isEmpty
            | _ => false
          refusedFirst (gitLog "-x" 1 {}) && refusedFirst (gitBlame "-x" "a" {}) &&
            refusedFirst (gitRangeDiff "b" "o" "--n" {}) &&
            refusedFirst (gitFullMessage "-x" {}) },
    { name :=
        "a full-message read resolves its revision to a commit, then runs git cat-file commit on the id, and reads the message after the headers, subject and body"
      run :=
        pure <|
          let objectRun := gitRun #["cat-file", "commit", "H"]
          let model : JobModel :=
            {
              processes :=
                {
                  scripts :=
                    #[printing (resolveRun "HEAD") "H\n",
                      printing objectRun "tree t\nparent p\n\nSubject\n\nBody.\n"] } }
          let (reply, after) := gitFullMessage "HEAD" model
          reply == .finished (.ok "Subject\n\nBody.\n") &&
            after.processes.started == #[resolveRun "HEAD", objectRun] },
    { name :=
        "a full-message read of a name rev-parse refuses is not a commit, refused with status 1, and nothing more runs; a commit object that cannot be read is unparsable"
      run :=
        pure <|
          let refusing : JobModel :=
            { processes := { scripts := #[printing (resolveRun "nope") "" 1] } }
          let (reply, after) := gitFullMessage "nope" refusing
          let garbled : JobModel :=
            {
              processes :=
                {
                  scripts :=
                    #[printing (resolveRun "HEAD") "H\n",
                      printing (gitRun #["cat-file", "commit", "H"]) "tree t\n"] } }
          reply == .finished (.error (VersionControl.Error.notACommit "nope")) &&
            after.processes.started == #[resolveRun "nope"] &&
            (gitFullMessage "HEAD" garbled).1 matches .finished (.error (.unparsable _)) }]

end VersionControlTest
