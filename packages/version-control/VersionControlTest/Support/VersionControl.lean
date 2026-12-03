import BuffersApiTest.Fake
import Editor.Api
import Editor.Command
import Editor.Command.Call
import Editor.Config.Packages
import Editor.DisplayRules
import Editor.File
import Editor.File.Model
import Editor.Gutter.Track
import Editor.InputScheme
import Editor.InputScheme.Test
import Editor.Invocation
import Editor.Job
import Editor.Job.Model
import Editor.Keymap
import Editor.Loop.Driver
import Editor.Mode
import Editor.ModeLine
import Editor.Process
import Editor.Process.Model
import Editor.Program
import Editor.Scene
import Editor.State
import Editor.Test.Driver
import Editor.Test.Files
import Editor.Test.Hosted
import Editor.Test.Keys
import Editor.Test.Loop
import Editor.Test.Minibuffer
import Editor.Test.Shell
import Editor.Test.Workspace
import Editor.Text
import Editor.Workspace
import FilesApiTest.Fake
import ProjectApiTest.Fake
import TransientApiTest.Fake
import VcApi
import VcApiTest.Contract
import VcApiTest.Fake
import VersionControl.Blame
import VersionControl.Commit
import VersionControl.CommitTransient
import VersionControl.Compiled
import VersionControl.Log
import VersionControl.Review
import VersionControl.Show
import VersionControl.Stage
import VersionControl.Status
import VersionControlTest.Git.Model
import VersionControlTest.Support.Git

/-!
# Model tests: support: VersionControl

The loop's driver of the version-control checks: the jobs, bindings,
commands and keys of the status buffer checks and of the hunk and message
buffer checks, the drivers over a model repository in `/r` they are built
with, the repository of the hunk checks, the git commands a driver has
started there and how many snapshots it holds. Shared by several
test modules under `VersionControlTest/VersionControl/`; it holds no checks of its own.
-/

namespace VersionControlTest

open Editor
open Editor.Test

/-- The jobs of the status buffer checks: `files-api`'s fake's, and the
status buffer's read, apply, fetch and diff jobs. -/
def statusJobs (name : String) : Option (List Argument → Work) :=
  if name == VersionControl.readJob then some VersionControl.readWork
  else
    if name == VersionControl.applyJob then some VersionControl.applyWork
    else
      if name == VersionControl.statusFetchJob then some VersionControl.statusFetchWork
      else
        if name == VersionControl.statusDiffJob then some VersionControl.statusDiffWork
        else
          if name == VersionControl.showJob then some VersionControl.showWork
          else FilesApiTest.jobs name

/-- The bindings of the status buffer checks: the open driver checks'
(`openBindings`),
and `C-v s` (`vc-status`), `C-v t` (`vc-status-toggle`), `C-v v`
(`vc-status-visit`), `C-v r` (`vc-status-refresh`), `C-v a`
(`vc-status-stage`), `C-v u` (`vc-status-unstage`), `C-v j`, `C-v p` and
`C-v o` (`vc-status-next`, `vc-status-previous` and `vc-status-parent`),
`C-v k`, which gives the window's buffer a workspace registered as
reachable through `kube`, `C-v 0` to `C-v 9`, which put the window's
cursor at the start of that row, `C-v d` (`vc-status-discard`), `C-v y`,
which accepts the open prompt (`Minibuffer.acceptName`), and `C-w <a> <b>`
for each two digits, which select from the start of row `a` to the start of
row `b` (`select-rows`). -/
def statusBindings : List (String × Invocation) :=
  openBindings ++
    [("C-v s", invoke VersionControl.statusName), ("C-v t", invoke VersionControl.toggleName),
      ("C-v v", invoke VersionControl.visitName), ("C-v r", invoke VersionControl.refreshName),
      ("C-v a", invoke VersionControl.stageName), ("C-v u", invoke VersionControl.unstageName),
      ("C-v j", invoke VersionControl.nextName), ("C-v p", invoke VersionControl.previousName),
      ("C-v o", invoke VersionControl.parentName), ("C-v k", invoke "kube")] ++
    (List.range 10).map
      (fun row => (s!"C-v {row}", { command := "to-row", arguments := [.nat row] })) ++
    [("C-v w", { command := VersionControl.showName, arguments := [.str "v1 src/a.lean"] }),
      ("C-v h", invoke VersionControl.showName),
      ("C-v n", { command := VersionControl.showName, arguments := [.str "HEAD nope.txt"] }),
      ("C-v x", { command := VersionControl.showName, arguments := [.str "-x src/a.lean"] }),
      ("C-v d", invoke VersionControl.discardName), ("C-v y", invoke Minibuffer.acceptName)] ++
    (List.range 10).flatMap fun first =>
      (List.range 10).map fun last =>
        (s!"C-w {first} {last}", { command := "select-rows", arguments := [.nat first, .nat last] })

/-- The commands of the status buffer checks (`statusBindings`): the open
driver's, version control's, the kit's prompt commands
(`Editor.Test.Minibuffer`), and `to-row`, `select-rows` and `kube`. -/
def statusCommands : List (String × Dispatched) :=
  openCommandsWith FilesApiTest.openSaveCommands ++
    dispatchedOf VersionControl.package.registered.commands ++
    dispatchedOf Minibuffer.package.registered.commands ++
    [("to-row", fun call => do
        if let .nat row :: _ := call.arguments then
          let offset ← call.target.buffer.text.offsetOf ⟨row, 0⟩
          discard <| call.target.window.id.select { ranges := #[⟨offset, offset⟩] }
        return none),
      ("select-rows", fun call => do
        if let [.nat first, .nat last] := call.arguments then
          let text := call.target.buffer.text
          let anchor ← text.offsetOf ⟨first, 0⟩
          let head ← text.offsetOf ⟨last, 0⟩
          discard <| call.target.window.id.select { ranges := #[⟨anchor, head⟩] }
        return none),
      ("kube", fun call => do
        let location := Location.reachable "kube" "pod" "/app"
        discard <| Workspace.register location openOrigin
        Workspace.setBufferWorkspace call.target.window.buffer location
        return none)]

/-- The keys of the status buffer checks (`statusBindings`), with the status
buffer's mode registered, as a host's registry holds it, its keymaps made
for `scheme`, a scheme whose bindings are the test scheme's: the mode's
roles on their keys in a status buffer, and its name known to the loop
that sets it. -/
def statusKeysFor (scheme : InputScheme)
    (same : scheme.Binding = TestScheme.scheme.Binding := by rfl) : Loop.Keys TestScheme.scheme :=
  let keys := dispatchKeys statusBindings statusCommands
  let registry :=
    ({} : Config.Registry).replaceModes .compiled VersionControl.package.registered.modes
  { keys with
    maps := fun state view =>
      let active : List (Keymap TestScheme.scheme.Binding) :=
        same ▸ registry.activeMaps scheme state view
      active ++ keys.maps state view
    registered :=
      { keys.registered with
        entering := fun name =>
          (VersionControl.package.registered.modes.find? (·.name == name)).map ([·]) } }

/-- The keys of the status buffer checks (`statusKeysFor`), the mode's
keymaps made for the test scheme. -/
def statusKeys : Loop.Keys TestScheme.scheme :=
  statusKeysFor TestScheme.scheme

/-- A driver of the status buffer checks: the open driver's files
(`openDriver`), with
the status buffer's keys and jobs (or `keys` and `registered`), whose git in `/r` meets `repository`
(`Repository.jobModel`) and answers `writes`, and with each file of
`repository`'s working tree on disk under `/r`; `none` if making the state
was refused. The status buffer's read of its recent commits
(`vc-status-recent`), the transients' repository read
(`vc-repository-read`) and the commit transient's read of `HEAD`'s message
(`vc-commit-message-read`) run over `reads`, the version-control model of
`repository` by default (`Model.readHandler`), ahead of `registered`, as
`reviewJobs` runs the review's, the log's and the blame's reads, so no
driver's list of git commands changes. -/
def statusDriverOf (repository : VersionControl.Model.Repository)
    (writes : Array VersionControl.Request := #[]) (missing : Array (String × String) := #[])
    (registered : String → Option (List Argument → Work) := statusJobs)
    (keys : Loop.Keys TestScheme.scheme := statusKeys)
    (reads : String → System.FilePath → VersionControl.Handler := fun _ _ =>
      VersionControl.Model.readHandler repository) :
    Option TestDriver :=
  let registered (name : String) : Option (List Argument → Work) :=
    if name == VersionControl.recentJob then some (VersionControl.recentReadWork reads)
    else
      if name == VersionControl.repositoryReadJob then
        some (VersionControl.repositoryReadWork reads)
      else
        if name == VersionControl.commitMessageJob then
          some (VersionControl.commitMessageWork reads)
        else registered name
  (openDriver registered keys).map fun driver =>
    let scripts := (repository.jobModel "git" "/r" writes missing).processes.scripts
    { driver with
      -- A file's open attaches its workspace through the kit's stand-in at
      -- `FilesApi.Opened`, `files-api`'s fake is the files feature and
      -- `buffers-api`'s the buffer commands, and `project-api`'s, over the
      -- core kit's stand-in for the finder's answer (`openFound`), the
      -- workspace's reach.
      keys :=
        withExtensionsOf driver.keys
          #[openAttachPackage, FilesApiTest.fake, BuffersApiTest.fake,
            ProjectApiTest.fakeWith openFound]
      jobs :=
        { driver.jobs with
          files :=
            repository.worktree.foldl
              (fun (files : FileModel) (path, content) =>
                files.withFile (("/r" : System.FilePath) / path) content.toUTF8)
              driver.jobs.files
          processes :=
            { driver.jobs.processes with scripts := driver.jobs.processes.scripts ++ scripts } } }

/-- The name of the status buffer of `/r`. -/
def statusBufferName : String :=
  "*vc-status: r@main*"

/-- The git commands `driver`'s jobs have started in the root `/r`, oldest
first: the status buffer's, and none of the finder's, which runs in the
file's directory. -/
def gitStarted (driver : TestDriver) : Array Process.Command :=
  driver.jobs.processes.started.filter fun command =>
    command.program == "git" && command.directory == ("/r" : System.FilePath)

/-- The Recent commits section the status buffer draws last of a repository
whose one commit is the model's `HEAD`: its id and its subject are both
`head`. -/
def headRecent : String :=
  "Recent commits\n  head head\n"

/-- What the status buffer of `r@main` shows of the contract's first
repository (`VersionControlContract.criterionStatus`), every section open
and every file closed: the head line, then a heading with its count for
each section, then its files, as the tree draws it with no recent commits
read; the buffer draws `headRecent` after it. -/
def criterionText : String :=
  "r@main: on main\n" ++ "Untracked files (1)\n" ++ "  untracked.txt\n" ++
    "Unstaged changes (1)\n" ++
    "  modified: unstaged.txt\n" ++
    "Staged changes (2)\n" ++
    "  renamed: new.txt (from old.txt)\n" ++
    "  modified: staged.txt\n" ++
    "Unmerged (1)\n" ++
    "  both modified: conflict.txt\n"

/-- The repository of the hunk checks: `src/a.lean` is
`VersionControlContract.tenLines` in `HEAD` and the index, and
`VersionControlContract.twoChanged`, two hunks, in the working tree. -/
def stagingRepository : VersionControl.Model.Repository :=
  VersionControlContract.writing
    (VersionControlContract.clean #[("src/a.lean", VersionControlContract.tenLines)]) "src/a.lean"
    VersionControlContract.twoChanged

/-- `src/a.lean` as `stagingRepository` holds it, its working file
`VersionControlContract.twoByTwo`: one hunk of two removed and two added
lines. -/
def twoByTwoRepository : VersionControl.Model.Repository :=
  VersionControlContract.writing
    (VersionControlContract.clean #[("src/a.lean", VersionControlContract.tenLines)]) "src/a.lean"
    VersionControlContract.twoByTwo

/-- `hunks` as the status buffer reads them, each its own hunk to discard
too (`StatusTree.ReadHunk`): a Staged or an Untracked file's, or an Unstaged
file's whose context is the same on both sides. -/
def readOf (hunks : Array VersionControl.LineHunk) : Array VersionControl.StatusTree.ReadHunk :=
  hunks.map fun hunk => { hunk, onWorktree := hunk }

/-- How many snapshots `driver`'s text model holds that are not released. -/
def liveSnapshots (driver : TestDriver) : Nat :=
  (driver.model.texts.snapshots.filter (·.isSome)).size

/-- The message `C-v m` types in the hunk and message buffer checks. -/
def stagingMessage : String :=
  "Subject line\n\nThe body.\n"

/-- The name of the message buffer of `/r`. -/
def messageBufferName : String :=
  "*vc-commit: r@main*"

/-- The jobs of the hunk and message buffer checks: every job of the
version-control registrations (`VersionControl.package.registered.jobs`),
each made as a host makes it with `project-api`'s fake over the core kit's
stand-in for the finder's answer (`openFound`) registered, and `files-api`'s
fake's, the file
commands' among them. -/
def stagingJobs (name : String) : Option (List Argument → Work) :=
  ((VersionControl.package.registered.jobs.find? (·.name == name)).map
      (·.workWith (ProjectApiTest.workspacesValues #[ProjectApiTest.workspacesWith openFound]))) <|>
    FilesApiTest.jobs name

/-- The bindings of the hunk and message buffer checks: the open driver
checks', and `C-v s` (`vc-status`), `C-v t` (`vc-status-toggle`), `C-v g` (`vc-stage-hunk`), `C-v G`
(`vc-unstage-hunk`), `C-v c` (`vc-commit`), `C-v y` (`vc-commit-accept`),
`C-v q` (`vc-commit-abort`), `C-v H` (`vc-commit-help`), `C-v z`, which
puts `0\n` at the start of the window's text, `C-v i`, which puts `Subject
line` there, `C-v m`, `C-v n` and `C-v l`, which make the window's text the
messages `stagingMessage`, `edited\n` and one of `#` lines alone, `C-v d` and `C-v D`, which hand
the loop what a check of the window's file finds when another program has
changed it or removed it (`BufferId.markChanged`, as the files
feature's check records it), `C-v k`, which gives the window's buffer a
workspace registered as reachable through `kube` (`statusBindings`'), and
`C-r 0` to `C-r 9`, which put the window's cursor at the start of that
row, and `C-r t` of row 10. -/
def stagingBindings : List (String × Invocation) :=
  openBindings ++
    [("C-v s", invoke VersionControl.statusName), ("C-v t", invoke VersionControl.toggleName),
      ("C-v g", invoke VersionControl.stageHunkName),
      ("C-v G", invoke VersionControl.unstageHunkName), ("C-v c", invoke VersionControl.commitName),
      ("C-v y", invoke VersionControl.acceptName), ("C-v q", invoke VersionControl.abortName),
      ("C-v z", invoke "top-line"),
      ("C-v m", { command := "set-text", arguments := [.str stagingMessage] }),
      ("C-v n", { command := "set-text", arguments := [.str "edited\n"] }),
      ("C-v l", { command := "set-text", arguments := [.str "# a comment alone\n\n#\n"] }),
      ("C-v i", { command := "insert-text", arguments := [.str "Subject line"] }),
      ("C-v H", invoke VersionControl.helpName), ("C-v d", invoke "disk-changed"),
      ("C-v D", { command := "disk-changed", arguments := [.bool true] }),
      ("C-v k", invoke "kube")] ++
    (List.range 10).map
      (fun row => (s!"C-r {row}", { command := "to-row", arguments := [.nat row] })) ++
    [("C-r t", { command := "to-row", arguments := [.nat 10] })]

/-- The commands of the hunk and message buffer checks (`stagingBindings`):
the status buffer checks', and `top-line`, `insert-text`, `set-text` and
`disk-changed`. -/
def stagingCommands : List (String × Dispatched) :=
  statusCommands ++
    [("top-line", fun call => do
        call.target.buffer.text.insert 0 "0\n"
        return none),
      ("insert-text", fun call => do
        if let .str text :: _ := call.arguments then
          call.target.buffer.text.insert 0 text
        return none),
      ("set-text", fun call => do
        if let .str text :: _ := call.arguments then
          let target := call.target.buffer.text
          target.replaceRange 0 (← target.byteLength) text
        return none),
      ("disk-changed", fun call => do
        let buffer := call.target.window.buffer
        if let some shown := (← editorState).buffer? buffer then
          if let some stamp := shown.file.bind (·.stamp) then
            -- What the files feature's check records of a change on disk
            -- (`markChanged`), written over the core's API.
            let found :=
              if call.arguments == [.bool true] then none
              else some { stamp with size := stamp.size + 1 }
            discard <| buffer.markChanged stamp found shown.isModified
        return none)]

/-- The keys of the hunk and message buffer checks (`stagingBindings`), with
the version-control modes known to the loop that sets them. -/
def stagingKeys : Loop.Keys TestScheme.scheme :=
  let keys := dispatchKeys stagingBindings stagingCommands
  { keys with
    registered :=
      { keys.registered with
        entering := fun name =>
          (VersionControl.package.registered.modes.find? (·.name == name)).map ([·]) } }

/-- The writes the hunk and message buffer checks expect git to be asked for
in `/r`: an apply, its reverse and a commit. -/
def stagingWrites : Array VersionControl.Request :=
  let none := VersionControl.LineHunk.make 0 0 "" "" "" ""
  #[.stageHunk "" none, .unstageHunk "" none, .commit {}]

/-- The bindings of the transient checks (the commit transient's, the
remote transients' and the branch transient's): the hunk and message buffer
checks' (`stagingBindings`), `C-p y`, which accepts the open prompt
(`Minibuffer.acceptName`), and `C-p i`, which puts the prompt's selected
candidate in its text (`Minibuffer.insertName`). -/
def transientBindings : List (String × Invocation) :=
  stagingBindings ++
    [("C-p y", invoke Minibuffer.acceptName), ("C-p i", invoke Minibuffer.insertName)]

/-- The keys of the transient checks with `bindings` and `commands` added:
`transientBindings` over the hunk and message buffer checks' commands and
`transient-api`'s fake's, with the version-control modes registered as a
host's registry holds them, so the status buffer's localleader is `C-c`. -/
def transientKeysWith (bindings : List (String × Invocation) := [])
    (commands : List (String × Dispatched) := []) : Loop.Keys TestScheme.scheme :=
  let keys :=
    dispatchKeys (transientBindings ++ bindings)
      (stagingCommands ++ dispatchedOf TransientApiTest.fake.registered.commands ++ commands)
  let registry :=
    ({} : Config.Registry).replaceModes .compiled VersionControl.package.registered.modes
  { keys with
    maps := fun state view =>
      registry.activeMaps TestScheme.scheme state view ++ keys.maps state view
    registered :=
      { keys.registered with
        entering := fun name =>
          (VersionControl.package.registered.modes.find? (·.name == name)).map ([·]) } }

/-- The keys of the transient checks (`transientKeysWith`, nothing added). -/
def transientKeys : Loop.Keys TestScheme.scheme :=
  transientKeysWith

/-- A driver of the hunk and message buffer checks over `repository`
(`statusDriverOf`), whose git says each revision and path of `missing` is
not there, by default that the index has no `src/b.lean`, and whose files
may be saved in `/r/src`. -/
def stagingDriverOf (repository : VersionControl.Model.Repository)
    (missing : Array (String × String) := #[("", "src/b.lean")]) : Option TestDriver :=
  (statusDriverOf repository stagingWrites missing stagingJobs stagingKeys).map fun driver =>
    { driver with
      jobs :=
        { driver.jobs with
          files :=
            { driver.jobs.files with
              directories := driver.jobs.files.directories.push "/r/src" } } }

/-- The driver of the remote job and remote transient checks over `before`:
the status buffer's driver (`statusDriverOf`), its git answering `writes`
and its reads git's over the job model (`VersionControl.Git.handler`), so
the recent read's ranges and remotes are what git prints of `before`, with
every job of the version-control registrations (the remote job among
them), `transientKeys` and the extension points as version control's
package registers them, so the fetch, pull and push transients are the
transients of their names; `extra` scripts first, then, for `after`, a
command and a repository, every script of the repository's job model
answering once that command has started (`Repository.scriptsAfter`), the
world after a push, ahead of `before`'s; its keys `keys`, `transientKeys`
by default. -/
def remoteDriverOf (before : VersionControl.Model.Repository)
    (writes : Array VersionControl.Request := #[])
    (after : Option (Process.Command × VersionControl.Model.Repository) := none)
    (extra : Array Process.Script := #[]) (keys : Loop.Keys TestScheme.scheme := transientKeys) :
    Option TestDriver :=
  (statusDriverOf before writes #[] stagingJobs keys fun git root =>
        VersionControl.Git.handler git root).map
    fun driver =>
    let afterScripts :=
      match after with
      | some (command, repository) => repository.scriptsAfter command "git" "/r" writes
      | none => #[]
    { driver with
      keys :=
        withExtensionsOf driver.keys
          #[openAttachPackage, FilesApiTest.fake, BuffersApiTest.fake,
            ProjectApiTest.fakeWith openFound, VersionControl.package]
      jobs :=
        { driver.jobs with
          processes :=
            { driver.jobs.processes with
              scripts := extra ++ afterScripts ++ driver.jobs.processes.scripts } } }

/-- The repository of the remote job's and the remote transients' checks: `main`, holding `src/a.lean`, is
`l1`, one commit ahead of its upstream `main` of `origin`, whose
remote-tracking branch is `head`; the remotes `mirror` and `origin` are on
one served repository, whose `main` is `head`, and both are fetched. -/
def remoteRepository : VersionControl.Model.Repository :=
  { VersionControlContract.clean
      #[("src/a.lean",
          "one\n")] with
    commits := #[("head", { files := #[("src/a.lean", "zero\n")] })],
    parents := #["head"]
    headId := "l1", headAuthored := { VersionControl.Model.fixedAuthored with subject := "l1" }
    remotes := #[("mirror", "r"), ("origin", "r")], served := #[("r", #[("main", "head")])]
    tracking := #[("mirror/main", "head"), ("origin/main", "head")]
    upstreams := #[("main", "origin", "main")] }

/-- The command a push of `main` to `main` of `origin` runs in `/r`, with
`switches` before the remote. -/
def pushRun (switches : Array String := #[]) (destination : String := "main") : Process.Command :=
  gitNetworkRun (#["push"] ++ switches ++ #["origin", s!"refs/heads/main:refs/heads/{destination}"])

/-- The writes the remote checks expect git to be asked for, each its own
command line on the job model, exiting 0. -/
def remoteWrites : Array VersionControl.Request :=
  #[.push {}, .push { forceWithLease := true },
    .push { target := some ⟨"origin", "feature"⟩, setUpstream := true },
    .push { target := some ⟨"origin", "feature"⟩ }, .fetch { remote := some "origin" },
    .fetch { remote := some "mirror" }, .fetch {}, .pull {}, .pull { rebase := true }]

/-- `remoteRepository` once its push to the upstream has run, as the model
makes it. -/
def pushedRepository : VersionControl.Model.Repository :=
  (VersionControl.Model.handle (.push {}) remoteRepository).2

/-- The remote checks' driver over `repository`, `src/a.lean` opened and the
status shown, settled; git's answers after a push to the upstream are
`pushedRepository`'s. -/
def remoteStart (repository : VersionControl.Model.Repository := remoteRepository)
    (extra : Array Process.Script := #[]) : Option TestDriver :=
  (remoteDriverOf repository remoteWrites (some (pushRun, pushedRepository)) extra).map
    fun driver => settledAfter (settledAfter driver "C-o a") "C-v s"

/-- The git commands the repository read runs in `/r`
(`VersionControl/RepositoryRead.lean`), oldest first, for a branch with an
upstream: the status, with the upstream's configuration, then the branches,
with their upstreams' configuration and the remotes. -/
def repositoryReadRuns : Array Process.Command :=
  #[gitRun VersionControl.Git.statusArguments, gitRun VersionControl.Git.upstreamConfigArguments,
    gitRun VersionControl.Git.branchArguments, gitRun VersionControl.Git.upstreamConfigArguments,
    gitRun VersionControl.Git.remoteListArguments, gitRun VersionControl.Git.remoteRefsArguments]

/-- The keys of the checks of a transient opened from a file buffer: the
transient checks' (`transientKeysWith`), with `C-v P` bound to the push
transient and `C-v b` to the branch transient. -/
def fileTransientKeys : Loop.Keys TestScheme.scheme :=
  transientKeysWith
    [("C-v P", invoke VersionControl.pushTransientName),
      ("C-v b", invoke VersionControl.branchTransientName)]

/-- The remote driver over `repository` (`remoteDriverOf`, with
`remoteWrites`, the world after a push to the upstream, and `extra`), with
`fileTransientKeys`, once `src/a.lean` is opened, settled: a file buffer of
`/r` whose status buffer was never opened. -/
def fileStart (repository : VersionControl.Model.Repository := remoteRepository)
    (extra : Array Process.Script := #[]) : Option TestDriver :=
  (remoteDriverOf repository remoteWrites (some (pushRun, pushedRepository)) extra
        fileTransientKeys).map
    fun driver => settledAfter driver "C-o a"

/-- `driver`, its git in `/r` answering as `repository`'s job model from now
on, ahead of what it answered before: for a job started after, whose git
runs when it starts. -/
def answeringAs (driver : TestDriver) (repository : VersionControl.Model.Repository) : TestDriver :=
  let scripts := (repository.jobModel "git" "/r" #[] #[]).processes.scripts
  { driver with
    jobs :=
      { driver.jobs with
        processes :=
          { driver.jobs.processes with scripts := scripts ++ driver.jobs.processes.scripts } } }

/-- The repository of the branch job's and the branch transient's checks:
`remoteRepository`, `main` at `l1` over `head`, with `topic` at `head`,
merged, `side` at `s1`, a child of `head` adding `side.txt`, not merged, and
`feature` at `f1`, a child of `head` adding `feature.txt`, served by
`origin` and tracked as `origin/feature`, a branch only the remote has. -/
def branchRepository : VersionControl.Model.Repository :=
  { remoteRepository with
    commits :=
      remoteRepository.commits ++
        #[("s1",
            { parents := #["head"], files := #[("side.txt", "side\n"), ("src/a.lean", "zero\n")]
              authored := { VersionControl.Model.fixedAuthored with subject := "s1" } }),
          ("f1",
            { parents := #["head"]
              files := #[("feature.txt", "feature\n"), ("src/a.lean", "zero\n")]
              authored := { VersionControl.Model.fixedAuthored with subject := "f1" } })]
    branches := #[("topic", "head"), ("side", "s1")]
    served := #[("r", #[("main", "head"), ("feature", "f1")])]
    tracking := remoteRepository.tracking.push ("origin/feature", "f1") }

/-- The writes the branch checks expect git to be asked for, each its own
command line on the job model, exiting 0. -/
def branchWrites : Array VersionControl.Request :=
  #[.checkout (.branch "topic"), .checkout (.remote ⟨"origin", "feature"⟩),
    .createBranch { name := "new", start := "head", checkout := true },
    .createBranch { name := "new", start := "HEAD", checkout := true },
    .createBranch { name := "new", start := "head" }, .createBranch { name := "new" },
    .renameBranch "side" "side2", .deleteBranch { name := "topic" },
    .deleteBranch { name := "side", force := true }, .setUpstream "main" ⟨"origin", "feature"⟩,
    .setUpstream "main" ⟨".", "topic"⟩]

/-- The branch checks' driver over `repository` (`remoteDriverOf`, with
`branchWrites`, `after` and `extra`, and `keys`), `src/a.lean` opened and
the status shown, settled. -/
def branchStart (repository : VersionControl.Model.Repository := branchRepository)
    (extra : Array Process.Script := #[])
    (after : Option (Process.Command × VersionControl.Model.Repository) := none)
    (keys : Loop.Keys TestScheme.scheme := transientKeys) : Option TestDriver :=
  (remoteDriverOf repository branchWrites after extra keys).map fun driver =>
    settledAfter (settledAfter driver "C-o a") "C-v s"

/-- The repository of the Stashes section's and the stash transient's
checks: `remoteRepository`, its `HEAD`, `l1`, holding `b.txt` too, with two
stashes made through the model: `stash@{1}`, `On main: one`, of
`src/a.lean` changed to `stashed` in the working tree, and `stash@{0}`, `On
main: two`, of `s.txt` added and staged, a path `HEAD`'s commit does not
touch; then `a.txt` added and staged, `b.txt` changed to `B` in the working
tree and `n.txt` untracked. -/
def stashedRepository : VersionControl.Model.Repository :=
  let files := #[("b.txt", "b\n"), ("src/a.lean", "one\n")]
  let base :=
    { remoteRepository with
      committed := files, index := (VersionControlContract.clean files).index, worktree := files }
  let save (message : String) (repository : VersionControl.Model.Repository) :=
    (VersionControl.Model.handle (.stash (.save { message })) repository).2
  let stage := VersionControl.Model.Repository.stageOne
  let writing := VersionControlContract.writing
  let one := save "one" (writing base "src/a.lean" "stashed\n")
  let two := save "two" (stage (writing one "s.txt" "s\n") "s.txt")
  writing (writing (stage (writing two "a.txt" "a\n") "a.txt") "b.txt" "B\n") "n.txt" "n\n"

/-- The ids of `stashedRepository`'s stashes, `stash@{0}`'s then
`stash@{1}`'s. -/
def stashIds : String × String :=
  ((stashedRepository.stashes[0]?.map (·.id)).getD "",
    (stashedRepository.stashes[1]?.map (·.id)).getD "")

/-- The writes the stash checks expect git to be asked for, each its own
command line on the job model, exiting 0: each save the transient makes,
and an apply, a pop and a drop of each of `stashedRepository`'s stashes. -/
def stashWrites : Array VersionControl.Request :=
  let (id0, id1) := stashIds
  #[.stash (.save { message := "wip" }), .stash (.save {}), .stash (.save { scope := .index }),
      .stash (.save { scope := .worktree }), .stash (.save { includeUntracked := true })] ++
    #[(0, id0), (1, id1)].flatMap fun (index, id) =>
      #[.stash (.apply { index, id }), .stash (.pop { index, id }), .stash (.drop { index, id })]

/-- The command the stash write `op` runs in `/r`, as the git implementation
runs it: a drop plainly, the others as a checkout runs. -/
def stashRun (op : VersionControl.StashOp) : Process.Command :=
  match op with
  | .drop _ => VersionControl.Git.command "git" "/r" (VersionControl.Git.stashArguments op)
  | _ => VersionControl.Git.worktreeCommand "git" "/r" (VersionControl.Git.stashArguments op)

/-- The world after the stash write `op`, for a driver: the command it runs
and the model's repository after it, from `stashedRepository`. -/
def afterStash (op : VersionControl.StashOp) :
    Option (Process.Command × VersionControl.Model.Repository) :=
  some (stashRun op, (VersionControl.Model.handle (.stash op) stashedRepository).2)

/-- The stash checks' driver over `repository` (`remoteDriverOf`, with
`stashWrites`, `after` and `extra`, and `keys`), its reads git's on the job
model, `src/a.lean` opened and the status shown, settled. -/
def stashStart (repository : VersionControl.Model.Repository := stashedRepository)
    (extra : Array Process.Script := #[])
    (after : Option (Process.Command × VersionControl.Model.Repository) := none)
    (keys : Loop.Keys TestScheme.scheme := transientKeys) : Option TestDriver :=
  (remoteDriverOf repository stashWrites after extra keys).map fun driver =>
    settledAfter (settledAfter driver "C-o a") "C-v s"

/-- The row of the line `line` of `text`, from 0, if it has it. -/
def rowOf (text line : String) : Option Nat :=
  ((text.splitOn "\n").zipIdx.find? (·.1 == line)).map (·.2)

/-- The bindings of the review buffer checks: the hunk checks', and, under
`C-t`: `r`, `m`, `n` and `d`, `vc-review` against `base`, against `main`,
with no name, and against `-x`; `k`, `v` and `f`, `vc-review-keep`,
`vc-review-revert` and `vc-review-refresh`; `u`, which undoes one step of
the window's buffer; `i`, which inserts `X` at the window's cursors; `x`,
which gives the window's buffer a review record
with no hunk; `z`, which does nothing, so its step only publishes; `e`,
which puts `0\n` at the start of the buffer of `/r/lean/Pkg/B.lean`; and `0`
to `9`, which put the cursor at the start of that excerpt of the window's
text. Under `C-y`: `s`, `vc-review-since`; `c`, `z`, `h` and `0`, which
write the workspace at `/r` a review store of one round against `base`
whose head is `C`, `Z`, `head` or empty; `m` and `b`, which open the
review of the commit `C` or `B` (`startCommitReview`); and `e`, which puts
`0\n` at the start of the buffer of `/r/y.txt`. Under `C-l`: `l`,
`f` and `d`, `vc-log` of `HEAD`, of `feature` and of `-x`; `v` and `r`,
`vc-log-visit` and `vc-log-refresh`; `a` and `s`, which open `/r/a.txt`
and `/r/s.txt`; `e`, `k` and `x`, `vc-blame` at `HEAD`, at `B` and at `-x`;
and `o`, `vc-blame-visit`. And `C-v v`, `vc-status-visit`. -/
def reviewBindings : List (String × Invocation) :=
  stagingBindings ++
    [("C-t r", { command := VersionControl.reviewName, arguments := [.str "base"] }),
      ("C-t m", { command := VersionControl.reviewName, arguments := [.str "main"] }),
      ("C-t n", invoke VersionControl.reviewName),
      ("C-t d", { command := VersionControl.reviewName, arguments := [.str "-x"] }),
      ("C-t k", invoke VersionControl.reviewKeepName),
      ("C-t v", invoke VersionControl.reviewRevertName),
      ("C-t f", invoke VersionControl.reviewRefreshName), ("C-t u", invoke "undo-here"),
      ("C-t i", invoke "insert-x"), ("C-t x", invoke "no-hunks"), ("C-t z", invoke "noop"),
      ("C-t e", { command := "edit-file", arguments := [.str "/r/lean/Pkg/B.lean"] })] ++
    (List.range 10).map
      (fun index => (s!"C-t {index}", { command := "to-excerpt", arguments := [.nat index] })) ++
    [("C-y s", invoke VersionControl.reviewSinceName),
      ("C-y c", { command := "seed-round", arguments := [.str "C"] }),
      ("C-y z", { command := "seed-round", arguments := [.str "Z"] }),
      ("C-y h", { command := "seed-round", arguments := [.str "head"] }),
      ("C-y 0", { command := "seed-round", arguments := [.str ""] }),
      ("C-y m", { command := "review-commit", arguments := [.str "C"] }),
      ("C-y b", { command := "review-commit", arguments := [.str "B"] }),
      ("C-y e", { command := "edit-file", arguments := [.str "/r/y.txt"] }),
      ("C-l l", invoke VersionControl.logName),
      ("C-l f", { command := VersionControl.logName, arguments := [.str "feature"] }),
      ("C-l d", { command := VersionControl.logName, arguments := [.str "-x"] }),
      ("C-l v", invoke VersionControl.logVisitName),
      ("C-l r", invoke VersionControl.logRefreshName), ("C-l a", opens "/r/a.txt"),
      ("C-l s", opens "/r/s.txt"), ("C-l e", invoke VersionControl.blameName),
      ("C-l k", { command := VersionControl.blameName, arguments := [.str "B"] }),
      ("C-l x", { command := VersionControl.blameName, arguments := [.str "-x"] }),
      ("C-l o", invoke VersionControl.blameVisitName), ("C-v v", invoke VersionControl.visitName)]

/-- The mode line of the review buffer checks: the default order resolved over
the shipped segments and version control's, as a host's registry holds them
(`Headless.keys`), so `review` is drawn. -/
def reviewModeLine : ModeLine :=
  (ModeLine.resolve ModeLine.Order.standard fun name =>
      (ModeLine.shipped ++ VersionControl.package.registered.segments).find? (·.name == name)).1

/-- The keys of the review buffer checks (`reviewBindings`), with the
version-control modes known to the loop that sets them, and the mode line
`reviewModeLine`. -/
def reviewKeys : Loop.Keys TestScheme.scheme :=
  let keys :=
    dispatchKeys reviewBindings
      (stagingCommands ++
        [("undo-here", fun call => do
            discard <| call.target.window.buffer.undo
            return none),
          ("insert-x", fun call => do
            call.target.insertAtSelections "X"
            return none),
          ("no-hunks", fun call => do
            discard <|
                call.target.window.buffer.setValue VersionControl.ReviewRecord.localName
                  ({ root := "/r", against := "base", base := "B" } :
                      VersionControl.ReviewRecord).encode
            return none),
          ("noop", fun _ => pure none),
          ("edit-file", fun call => do
            if let .str path :: _ := call.arguments then
              if let some id := (← editorState).findFile path then
                discard <| id.insertAt 0 "0\n"
            return none),
          ("to-excerpt", fun call => do
            if let .nat index :: _ := call.arguments then
              if let some excerpt := (← call.target.buffer.text.excerpts)[index]? then
                discard <|
                    call.target.window.id.select { ranges := #[⟨excerpt.start, excerpt.start⟩] }
            return none),
          ("seed-round", fun call => do
            if let .str head :: _ := call.arguments then
              discard <|
                  Workspace.set VersionControl.reviewStore (.local "/r")
                    { rounds := #[{ against := "base", base := "B", head, hunks := #[] }] }
            return none),
          ("review-commit", fun call => do
            if let .str id :: _ := call.arguments then
              if let some read← VersionControl.readOrder "review-commit" call then
                VersionControl.startCommitReview read.root read.git read.label read.view id
            return none)])
  { keys with
    registered :=
      { keys.registered with
        entering := fun name =>
          (VersionControl.package.registered.modes.find? (·.name == name)).map ([·]) }
    modeLine := reviewModeLine }

/-- The jobs of the review buffer checks: the hunk checks', with the review's,
the log's and the blame's reads over the version-control model of
`repository` (`Model.readHandler`). -/
def reviewJobs (repository : VersionControl.Model.Repository) (name : String) :
    Option (List Argument → Work) :=
  let model : String → System.FilePath → VersionControl.Handler := fun _ _ =>
    VersionControl.Model.readHandler repository
  if name == VersionControl.reviewReadJob then some (VersionControl.reviewReadWork model)
  else
    if name == VersionControl.logReadJob then some (VersionControl.logReadWork model)
    else
      if name == VersionControl.blameReadJob then some (VersionControl.blameReadWork model)
      else stagingJobs name

/-- A driver of the review buffer checks over `repository`
(`statusDriverOf`), its frame resized so that its one window is `rows` rows
of text tall, with the working tree's files in the file model at `/r`, and
the jobs `registered`, `reviewJobs repository` by default. -/
def reviewDriverOf (repository : VersionControl.Model.Repository) (rows : Nat := 6)
    (registered : String → Option (List Argument → Work) := reviewJobs repository) :
    Option TestDriver :=
  (statusDriverOf repository stagingWrites #[] registered reviewKeys).map fun driver =>
    let cells := driver.model.display.cells
    let height := (rows + 2) * cells.lineHeight
    (driver.feed
        { event := .resize { width := 40 * cells.advance, height, scale := 1.0 }
          stamp := 0 }).1

/-- The version-control gutter's layer of `buffer`, if it has one: its layer
of `Gutter.versionControlOwner` (`Editor/Gutter/Track.lean`). -/
def gutterLayer (buffer : Buffer) : Option Buffer.Layer :=
  buffer.layers.find? (·.owner == Gutter.versionControlOwner)

end VersionControlTest
