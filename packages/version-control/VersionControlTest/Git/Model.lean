import Editor.Job.Model
import VcApiTest.Fake
import VersionControl.Git
import VersionControl.StatusTree

/-!
# The git implementation's half of the repository model

What the git implementation prints and runs, as the pure model of a
repository (`VcApiTest/Fake.lean`, the interface library `vc-api`'s fake)
would make git print it: `Repository.porcelain` prints the status as git
prints it with the git implementation's flags, so the real parser reads the
model's status (`VersionControl/Porcelain.lean`),
`Repository.worktreePorcelain` the worktree list, `Repository.logPrinted`
`HEAD`'s log as the log's format prints it, `Repository.logRangePrinted` a
log range, `branchesPrinted` the local branches' refs, and
`remotesPrinted`, `remoteRefsPrinted`, `headRefPrinted`,
`upstreamPrinted` and `upstreamConfigPrinted` what the remotes', the
upstream's and the configured upstreams' reads print, and `stashesPrinted`
what the stash list's read prints;
`blobId` names a blob as
the job model does; and `Repository.jobModel` is the job model (`JobModel`,
`Editor/Job/Model.lean`) whose process scripts answer the git
implementation's command lines in a repository, so the git implementation
runs on the models too. It is version control's, not the interface's: a jj
backend would have a half of its own, and the port's model knows nothing of
git. It keeps the model's namespace, `Editor.VersionControl.Model`, so
`repository.jobModel …` reads as it did.

Its module is named as a test double (`Editor.*.Model`), and the core's
root imports it: the version-control tests are written on it.

Pinned by `VersionControlTest.gitModelChecks`; the git implementation on it by
`VersionControlTest.versionControlGitChecks`.
-/

namespace Editor.VersionControl.Model

namespace Repository

/-- An object name of none of git's objects, which the printer prints in
every place git prints one. -/
def zeros : String :=
  "0000000000000000000000000000000000000000"

/-- The letter git prints for a change, `.` for none. -/
def letter : Option Change → Char
  | none => '.'
  | some .added => 'A'
  | some .modified => 'M'
  | some .deleted => 'D'

/-- The `XY` git prints for a conflict. -/
def conflictCode : Conflict → String
  | .bothModified => "UU"
  | .bothAdded => "AA"
  | .bothDeleted => "DD"
  | .addedByUs => "AU"
  | .addedByThem => "UA"
  | .deletedByUs => "DU"
  | .deletedByThem => "UD"

/-- The record git prints for `file`, its NUL included, with placeholder
modes and object names. -/
def record (file : FileStatus) : String :=
  match file.state with
  | .changed staged unstaged =>
    s!"1 {letter staged}{letter unstaged} N... 100644 100644 100644 {zeros} {zeros} {file.path}\x00"
  | .renamed origin unstaged =>
    s!"2 R{letter unstaged} N... 100644 100644 100644 {zeros} {zeros} R100 {file.path}\x00{origin}\x00"
  | .conflicted how =>
    s!"u {conflictCode how} N... 100644 100644 100644 100644 {zeros} {zeros} {zeros} {file.path}\x00"
  | .untracked => s!"? {file.path}\x00"

/-- Where git lists a file: changes and renames, then conflicts, then
untracked files. -/
def listing : FileState → Nat
  | .changed .. | .renamed .. => 0
  | .conflicted _ => 1
  | .untracked => 2

/-- What the git implementation's status read (`Git.statusArguments`)
prints of `repository`: the `branch.oid` and `branch.head` headers, the
`branch.upstream` header and, when the divergence is there, `branch.ab`,
then a record for each file in git's order. -/
def porcelain (repository : Repository) : ByteArray :=
  let status := repository.status
  let oid := if repository.committed.isEmpty then "(initial)" else zeros
  let head :=
    match status.head with
    | .branch name => name
    | .detached => "(detached)"
  let listed :=
    (List.range 3).toArray.flatMap fun place => status.files.filter (listing ·.state == place)
  let upstream :=
    match status.upstream with
    | some upstream =>
      s!"# branch.upstream {upstream.name}\x00" ++
        match upstream.divergence with
        | some counts => s!"# branch.ab +{counts.ahead} -{counts.behind}\x00"
        | none => ""
    | none => ""
  (s!"# branch.oid {oid}\x00# branch.head {head}\x00" ++ upstream ++
      String.join (listed.map record).toList).toUTF8

/-- A run of `git` that exits 0 having written `stdout`. -/
def ran (stdout : ByteArray) : Except ProcessError Process.Ran :=
  .ok { exit := .code 0, stdout, stderr := .empty }

/-- What the git implementation's worktree list read
(`Git.worktreeListArguments`) prints of `repository`, as git prints it with
`-z`: a record for each worktree, its path, `HEAD` and its branch or
`detached`. -/
def worktreePorcelain (repository : Repository) : ByteArray :=
  String.join
      (repository.worktreesOf.toList.map fun worktree =>
        let head :=
          match worktree.head with
          | .branch name => s!"branch refs/heads/{name}"
          | .detached => "detached"
        s!"worktree {worktree.path}\x00HEAD {zeros}\x00{head}\x00\x00") |>.toUTF8

/-- What git prints of `entries` with `Git.logFormat`: a record a line, its
id, its parents separated by spaces, its author, its author time and its
subject, separated by NULs. -/
def printedLog (entries : Array LogEntry) : ByteArray :=
  String.join
      (entries.toList.map fun entry =>
        s!"{entry.id}\x00{" ".intercalate entry.parents.toList}\x00{entry.authored.author}\x00" ++
          s!"{entry.authored.time}\x00{entry.authored.subject}\n") |>.toUTF8

/-- What the git implementation's log read (`Git.logArguments`) prints of
`HEAD`'s log in `repository`, at most `limit` commits, as git prints it with
`Git.logFormat`: a record a line, its id, its parents separated by spaces,
its author, its author time and its subject, separated by NULs; nothing for
an unborn `HEAD`. -/
def logPrinted (repository : Repository) (limit : Nat) : ByteArray :=
  printedLog ((repository.logOf "HEAD" limit).toOption.getD #[])

/-- What the git implementation's log range read (`Git.logRangeArguments`)
prints of `base..tip` in `repository`, at most `limit` commits, as
`logPrinted` prints a log; nothing when a name is not a commit. -/
def logRangePrinted (repository : Repository) (base tip : String) (limit : Nat) : ByteArray :=
  printedLog ((repository.logRangeOf base tip limit).toOption.getD #[])

/-- What the branch list read (`Git.branchArguments`) prints of
`repository`: each local branch's full ref a line, in byte order; none for
an unborn checked-out branch. -/
def branchesPrinted (repository : Repository) : ByteArray :=
  String.join (repository.branchNames.toList.map (s!"refs/heads/{·}\n")) |>.toUTF8

/-- What `git remote` prints of `repository`: each remote's name a line, in
byte order. -/
def remotesPrinted (repository : Repository) : ByteArray :=
  String.join (repository.remotesOf.toList.map (·.name ++ "\n")) |>.toUTF8

/-- What `git for-each-ref --format=%(refname) refs/remotes/`
(`Git.remoteRefsArguments`) prints of `repository`: each remote-tracking
branch's full ref a line, in byte order. -/
def remoteRefsPrinted (repository : Repository) : ByteArray :=
  String.join
      (((repository.tracking.map (·.1)).qsort fun a b => decide (a < b)).toList.map
        (s!"refs/remotes/{·}\n")) |>.toUTF8

/-- What `git symbolic-ref --quiet HEAD` (`Git.headRefArguments`) prints of
`repository`: the checked-out branch's full ref, born or not; none when
detached, where it exits 1. -/
def headRefPrinted (repository : Repository) : Option ByteArray :=
  repository.checkedOut.map (s!"refs/heads/{·}\n".toUTF8)

/-- What the upstream's read of `branch` (`Git.upstreamArguments`) prints of
`repository`: nothing for a branch with no commit, a NUL for one with no
upstream, else the remote, a NUL and the merged ref. -/
def upstreamPrinted (repository : Repository) (branch : String) : ByteArray :=
  if (repository.branchTip branch).isNone then .empty
  else
    match repository.upstreams.find? (·.1 == branch) with
    | some (_, remote, merge) => s!"{remote}\x00refs/heads/{merge}\n".toUTF8
    | none => "\x00\n".toUTF8

/-- What the read of every branch's configured upstream
(`Git.upstreamConfigArguments`) prints of `repository`: for each entry of
`upstreams`, its `branch.<b>.remote` and `branch.<b>.merge` entries, each
its key, a line feed and its value, ended by a NUL; none, where git exits
1, when there is no entry. -/
def upstreamConfigPrinted (repository : Repository) : Option ByteArray :=
  if repository.upstreams.isEmpty then none
  else
    some
      (String.join
          (repository.upstreams.toList.map fun (branch, remote, merge) =>
            s!"branch.{branch}.remote\n{remote}\x00branch.{branch}.merge\nrefs/heads/{merge}\x00") |>.toUTF8)

/-- What the stash list's read (`Git.stashListArguments`) prints of
`repository`: each stash, newest first, its id, a NUL, its message and a
NUL. -/
def stashesPrinted (repository : Repository) : ByteArray :=
  String.join
      (repository.stashes.toList.map fun stash => s!"{stash.id}\x00{stash.message}\x00") |>.toUTF8

end Repository

/-- The id the job model gives the blob of `content`: made of its content
alone, so equal contents share it, as git's do. -/
def blobId (content : String) : String :=
  s!"blob{hash content}"

namespace Repository

/-- The job model in which the git implementation, running `git` in `root`,
meets `repository`: its status read prints `porcelain`; each of `writes`
exits 0; `fileAt`'s two runs answer each file of `HEAD`, of the index (the
empty revision) and of each named revision, its id and then its bytes; its first run exits 1 for each
revision and path of `missing`; and `watched` prints the git and the common
directories; its worktree list read prints `worktreePorcelain`, and the
read in each worktree of what a rebase or a bisect leaves there
(`Git.busyArguments`) three paths under its `.git` that the job model has
no file at, so no worktree is busy; and the
resolve of `HEAD` (`Git.resolveArguments`) prints `headId`, or exits 1 on
an unborn branch, as `git rev-parse --verify --quiet` does, and the log of
`headId` the status buffer's recent read asks for (`StatusTree.recentLimit`
commits) prints `logPrinted`, so the job model answers every read the status
buffer's git runs; the remotes' two reads print `remotesPrinted` and
`remoteRefsPrinted`; the head ref's read prints the checked-out branch's ref,
or exits 1 detached, and the upstream's read of that branch prints
`upstreamPrinted`; the read of the configured upstreams prints
`upstreamConfigPrinted`, or exits 1 with none; the stash ref's read
(`Git.stashRefArguments`) prints the newest stash's id, or exits 1 with
none, and the stash list's read prints `stashesPrinted`, so a status
buffer's recent read finds a repository's stashes, and none in a fixture
whose setup has none; the resolve of `@{upstream}` prints the upstream's
commit, or exits 1, and the two ranges the status buffer's recent read asks
(`StatusTree.upstreamLimit` commits each way) print `logRangePrinted`; the
branch list read prints `branchesPrinted`, and the existence read of each
local branch (`Git.branchExistsArguments`) its commit; and
a fetch, a pull or a push of `writes` runs as `Git.networkCommand` with the
arguments the repository's upstream and branch give, exiting 0; a branch
write of `writes` exits 0 on its command line: a checkout and a create that
checks out as `Git.worktreeCommand`, the others as `Git.command`; a stash
write of `writes` exits 0 on its command line, a drop as `Git.command`
and the others as `Git.worktreeCommand`. A hunk's apply or discard of `writes` exits 0 whatever it is fed, a
discard of files or of untracked files for exactly its paths, and so does
its commit, but in a repository with a `hook`, where it exits 1 with
the hook's output on its standard error. A command no script names is refused as `notFound`, as a
program that is not there is. -/
def jobModel (repository : Repository) (git : String) (root : System.FilePath)
    (writes : Array Request := #[]) (missing : Array (String × String) := #[]) : JobModel :=
  let script (arguments : Array String) (stdout : ByteArray) : Process.Script :=
    { command := Git.command git root arguments, reply := ran stdout }
  let network (arguments : Array String) : Process.Script :=
    { command := Git.networkCommand git root arguments, reply := ran .empty }
  let switch (arguments : Array String) : Process.Script :=
    { command := Git.worktreeCommand git root arguments, reply := ran .empty }
  let exits (arguments : Array String) : Process.Script :=
    { command := Git.command git root arguments
      reply := .ok { exit := .code 1, stdout := .empty, stderr := .empty } }
  let upstreamReads : Array Process.Script :=
    #[match repository.headRefPrinted with
        | some printed => script Git.headRefArguments printed
        | none => exits Git.headRefArguments] ++
      (repository.checkedOut.toArray.map fun branch =>
        script (Git.upstreamArguments branch) (repository.upstreamPrinted branch))
  let busyReads : Array Process.Script :=
    repository.worktreesOf.map fun worktree =>
      let gitDir := worktree.path / ".git"
      let paths :=
        #[gitDir / "rebase-merge" / "head-name", gitDir / "rebase-apply" / "head-name",
          gitDir / "BISECT_START"]
      { command := Git.command git worktree.path Git.busyArguments
        reply := ran (String.join (paths.toList.map (s!"{·}\n"))).toUTF8 }
  let ranges : Array Process.Script :=
    match repository.upstreamTip, repository.committed.isEmpty with
    | some tip, false =>
      #[script (Git.resolveArguments "@{upstream}") s!"{tip}\n".toUTF8,
        script (Git.logRangeArguments tip repository.headId StatusTree.upstreamLimit)
          (repository.logRangePrinted "HEAD" "@{upstream}" StatusTree.upstreamLimit),
        script (Git.logRangeArguments repository.headId tip StatusTree.upstreamLimit)
          (repository.logRangePrinted "@{upstream}" "HEAD" StatusTree.upstreamLimit)]
    | some tip, true => #[script (Git.resolveArguments "@{upstream}") s!"{tip}\n".toUTF8]
    | none, _ => #[exits (Git.resolveArguments "@{upstream}")]
  let files :=
    (("HEAD", repository.committed) ::
          ("", repository.indexFiles) :: repository.revisions.toList).toArray.flatMap
      fun (revision, files) => files.map fun (path, content) => (revision, path, content)
  {
    processes :=
      {
        scripts :=
          #[script Git.statusArguments repository.porcelain,
              script Git.worktreeListArguments repository.worktreePorcelain] ++
            writes.filterMap
              (fun write =>
                match write with
                | .stage paths => some (script (Git.stageArguments paths) .empty)
                | .unstage paths => some (script (Git.unstageArguments paths) .empty)
                | .stageHunk .. => some (script (Git.applyArguments false) .empty)
                | .unstageHunk .. => some (script (Git.applyArguments true) .empty)
                | .discard (.hunk ..) => some (script Git.discardApplyArguments .empty)
                | .discard (.files paths) => some (script (Git.restoreArguments paths) .empty)
                | .discard (.untracked paths) => some (script (Git.cleanArguments paths) .empty)
                | .commit spec =>
                  some
                    { command := Git.commitCommand git root spec
                      reply :=
                        match repository.hook with
                        | some printed =>
                          .ok {
                              exit := .code 1, stdout := .empty
                              stderr := File.encodeText printed }
                        | none => ran .empty }
                | .fetch spec => some (network (Git.fetchArguments spec))
                | .pull spec =>
                  (repository.upstreamOf).map fun (remote, merge) =>
                    network (Git.pullArguments spec remote s!"refs/heads/{merge}")
                | .push spec => do
                  let branch ← repository.checkedOut
                  let (remote, merge) ←
                    match spec.target with
                    | some target =>
                      some (target.remote, target.branch)
                    | none =>
                      repository.upstreamOf
                  return network (Git.pushArguments spec branch remote s!"refs/heads/{merge}")
                | .checkout target => some (switch (Git.checkoutArguments target))
                | .createBranch spec =>
                  some
                    (if spec.checkout then switch (Git.createArguments spec)
                    else script (Git.createArguments spec) .empty)
                | .renameBranch old new => some (script (Git.renameArguments old new) .empty)
                | .deleteBranch spec =>
                  some (script (Git.deleteBranchArguments spec.name spec.force) .empty)
                | .setUpstream branch upstream =>
                  some (script (Git.setUpstreamArguments branch upstream) .empty)
                | .stash op@(.drop _) => some (script (Git.stashArguments op) .empty)
                | .stash op => some (switch (Git.stashArguments op))
                | _ => none) ++
            files.flatMap
              (fun (revision, path, content) =>
                #[script (Git.revisionArguments revision path) s!"{blobId content}\n".toUTF8,
                  script (Git.blobArguments (blobId content)) (File.encodeText content)]) ++
            missing.map
              (fun (revision, path) =>
                { command := Git.command git root (Git.revisionArguments revision path)
                  reply := .ok { exit := .code 1, stdout := .empty, stderr := .empty } }) ++
            #[script Git.watchedArguments s!"{repository.gitDir}\n{repository.commonDir}\n".toUTF8,
              { command := Git.command git root (Git.resolveArguments "HEAD")
                reply :=
                  if repository.committed.isEmpty then
                    .ok { exit := .code 1, stdout := .empty, stderr := .empty }
                  else ran s!"{repository.headId}\n".toUTF8 },
              script (Git.logArguments repository.headId StatusTree.recentLimit)
                (repository.logPrinted StatusTree.recentLimit),
              script Git.remoteListArguments repository.remotesPrinted,
              script Git.remoteRefsArguments repository.remoteRefsPrinted,
              script Git.branchArguments repository.branchesPrinted] ++
            (repository.branchNames.filterMap fun branch =>
              (repository.branchTip branch).map fun id =>
                script (Git.branchExistsArguments branch) s!"{id}\n".toUTF8) ++
            upstreamReads ++
            busyReads ++
            #[match repository.upstreamConfigPrinted with
              | some printed => script Git.upstreamConfigArguments printed
              | none => exits Git.upstreamConfigArguments,
              match repository.stashes[0]? with
              | some newest => script Git.stashRefArguments s!"{newest.id}\n".toUTF8
              | none => exits Git.stashRefArguments,
              script Git.stashListArguments repository.stashesPrinted] ++
            ranges } }

/-- Every script of `repository`'s job model (`jobModel`, with `writes`)
answering only once `command` has been started (`Process.Script.after`): git
as it answers once that write has run, which a driver puts ahead of the
scripts of the repository before it. -/
def scriptsAfter (repository : Repository) (command : Process.Command) (git : String)
    (root : System.FilePath) (writes : Array Request := #[]) : Array Process.Script :=
  (repository.jobModel git root writes).processes.scripts.map fun script =>
    { script with after := some command }

end Repository

end Editor.VersionControl.Model
