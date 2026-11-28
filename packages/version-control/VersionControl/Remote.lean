import Editor.Api
import VersionControl.Commit
import VersionControl.Git
import VersionControl.Status

/-!
# The remote job: `vc-remote-run`

The job a fetch, a pull or a push runs as, started by the fetch, pull and
push transients' commands (`VersionControl/RemoteTransient.lean`). Written
over the editor API (`Editor/Api.lean`), the job port and the
version-control interface's `fetch`, `pull` and `push` (`VcApi.lean`),
through its git implementation, whose network runs never prompt and have
their standard input closed (`VersionControl/Git.lean`, "The command
lines").

## The job

- **`vc-remote-run`** (`remoteJob`), registered reported: a push or a pull
  running when the process ends is said stopped by the next start's
  restore, as a commit is. It is started (`startRemote`) with a
  `RemoteOrder`: the workspace's read, less its `shows`; the request, a
  fetch, a pull or a push (`Request.remoteArguments`, its spec as job
  arguments); the name that speaks (`vc-fetch`, `vc-pull`, `vc-push`); and
  what success says (`fetched origin`, `fetched every remote`, `pulled
  origin/main`, `pushed main to origin/main`).
- **Its key** is the job's name, the operation (`fetch`, `pull` or `push`)
  and the workspace's location (`RemoteOrder.key`): a second fetch of a
  workspace replaces the first in flight (the runner cancels it, killing
  git's process group), and a push does not cancel a fetch.
- **What it comes to** (`remoteDone`, through `writeDone`, which the branch
  job shares): success says `<name>: <done>`. A refusal of git's
  (`failed`: credentials refused, a rejected push, a pull that cannot
  fast-forward) writes everything git printed, its standard
  error then its standard output, into the read-only `*vc-remote-output:
  <label>*`, made once and its text replaced after, shown for the opener
  `vc-remote` without taking the focus, as a refused commit's output is
  (`showJobOutput`, `VersionControl/Commit.lean`); the echo area says
  `<name>: <Error.describe> (output in *vc-remote-output: <label>*)`
  (`outputSaid`). Any other refusal (git could not
  run, ran past its limit, or a request refused before anything ran) is said
  in the echo area only.
- **The read after it**: whenever git ran (`ranGit`: a success, a refusal
  of git's, or a run killed at its time or output limit), the read of the
  workspace's kept status buffer starts, if it has one, without showing it
  (`rereadKept`, `VersionControl/Status.lean`, which every write job shares),
  so its head lines and its Unpulled and Unpushed sections show the
  repository as git left it: a refused pull may have fetched first (a
  fast-forward over a changed file keeps its fetch), a refused `pull
  --rebase` may stop with a rebase in progress, and a `fetch --all` one of
  whose remotes fails has moved the others. A run that could not start, or
  a request refused before anything ran, changed nothing and reads nothing.

## The record

Each workspace keeps a `RemoteRecord` in its store (`remoteStore`, version
1): the number of its output buffer, found by it and never by its name. It
holds a buffer number, so it is not kept across a restart.

Pinned by `VersionControlTest.remoteJobChecks` on the loop's driver over the
editor's models and the job model; what git does of each request is the
version-control contract's over real git
(`VersionControlTest.Linked.versionControlContractChecks`).
-/

namespace Editor.VersionControl

/-- The name the job that fetches, pulls or pushes is registered under. -/
def remoteJob : String :=
  "vc-remote-run"

/-- The opener the output buffer of a refused fetch, pull or push is shown
for, which the display rules name. -/
def remoteOpener : String :=
  "vc-remote"

/-- The name of the output buffer of a refused fetch, pull or push in the
workspace labelled `label`. -/
def remoteOutputName (label : String) : String :=
  s!"*vc-remote-output: {label}*"

/-- What a workspace keeps of its remote job ("The record", in the module
docs). -/
structure RemoteRecord where
  /-- The number of its output buffer. -/
  output : Option Nat := none
  deriving DecidableEq, Repr

/-- A workspace's record of its remote job. -/
def remoteStore : Store RemoteRecord :=
  { name := "vc-remote", version := 1, initial := {}
    encode := fun record => .record [("output", encodeNumber record.output)]
    decode := fun
      | .record [("output", output)] => (fun output => { output }) <$> decodeNumber? output
      | _ => none }

/-! ## The order -/

/-- A fetch, a pull or a push as the arguments a job is started with: its
operation, then its spec's fields; none for any other request. -/
def Request.remoteArguments : Request → Option (List Argument)
  | .fetch spec => some [.str "fetch", .bool spec.remote.isSome, .str (spec.remote.getD "")]
  | .pull spec => some [.str "pull", .bool spec.rebase]
  | .push spec =>
    some
      [.str "push", .bool spec.target.isSome, .str ((spec.target.map (·.remote)).getD ""),
        .str ((spec.target.map (·.branch)).getD ""), .bool spec.forceWithLease,
        .bool spec.setUpstream]
  | _ => none

/-- The fetch, pull or push `arguments` are (`Request.remoteArguments`), if
they are one. -/
def Request.remoteSplit? : List Argument → Option Request
  | [.str "fetch", .bool named, .str remote] =>
    some (.fetch { remote := if named then some remote else none })
  | [.str "pull", .bool rebase] => some (.pull { rebase })
  | [.str "push", .bool targeted, .str remote, .str branch, .bool forceWithLease, .bool upstream] =>
    some
      (.push
        { target := if targeted then some { remote, branch } else none, forceWithLease,
          setUpstream := upstream })
  | _ => none

/-- The operation of a fetch, a pull or a push, which its job's key names. -/
def Request.operation : Request → String
  | .fetch _ => "fetch"
  | .pull _ => "pull"
  | .push _ => "push"
  | _ => "other"

/-- What the remote job is started with ("The job", in the module docs). -/
structure RemoteOrder where
  /-- The workspace's read, whose `shows` is off. -/
  read : ReadOrder
  /-- The fetch, the pull or the push. -/
  request : Request
  /-- What speaks: `vc-fetch`, `vc-pull` or `vc-push`. -/
  name : String
  /-- What success says after the name. -/
  done : String
  deriving DecidableEq, Repr

/-- The order as the arguments a job is started with: the read's first four,
the name, what success says, then the request's. -/
def RemoteOrder.arguments (order : RemoteOrder) : List Argument :=
  order.read.arguments.take 4 ++ [.str order.name, .str order.done] ++
    (order.request.remoteArguments.getD [])

/-- The order `arguments` are, if they are one (`RemoteOrder.arguments`). -/
def RemoteOrder.ofArguments? : List Argument → Option RemoteOrder
  | .str root :: .str git :: .str label :: .nat view :: .str name :: .str done :: rest => do
    let request ← Request.remoteSplit? rest
    return { read := { root, git, label, view := ⟨view⟩, shows := false }, request, name, done }
  | _ => none

/-- The order's job key ("The job", in the module docs): the job, the
operation and the workspace. -/
def RemoteOrder.key (order : RemoteOrder) : String :=
  s!"{remoteJob} {order.request.operation} {(Location.local order.read.root).describe}"

/-! ## The job -/

/-- Whether a write's `reply` comes from git having run, so the repository
may have changed: a success, a refusal of git's (a delete refused as not
fully merged among them), or a run killed at its time or output limit ("The
job", in the module docs). The branch job reads it too. -/
def ranGit : Except Error Unit → Bool
  | .ok () | .error (.failed ..) | .error (.notMerged ..) | .error (.couldNotRun (.timedOut _)) |
    .error (.couldNotRun (.outputTooLarge ..)) => true
  | .error _ => false

/-- What a finished write of the remote or the branch job comes to, as
`name`'s, for the workspace of `read` ("The job", in the module docs):
success says `<name>: <done>`; a refusal `answer` has an answer for runs
that answer; any other refusal of git's (`failed`) is shown in the output
buffer `outputName` of `store`'s record (`showJobOutput`, its record's
number read by `number` and written by `withNumber`, shown for `opener`)
and said (`outputSaid`); any other refusal is said. Whenever git ran
(`ranGit`), the kept status buffer is read again (`rereadKept`). -/
def writeDone {α : Type} (store : Store α) (number : α → Option Nat) (withNumber : α → Nat → α)
    (outputName opener : String) (read : ReadOrder) (name done : String) (reply : Except Error Unit)
    (answer : Error → Option (EditorM Unit) := fun _ => none) : EditorM Unit := do
  match reply with
  | .ok () =>
    message s!"{name}: {done}"
  | .error error =>
    match answer error, error with
    | some answered, _ =>
      answered
    | none, .failed exit output =>
      showJobOutput store number withNumber (.local read.root) outputName opener read.view output
      message (outputSaid name exit output outputName)
    | none, _ =>
      message s!"{name}: {error.describe}"
  if ranGit reply then
    rereadKept read

/-- The command a finished fetch, pull or push hands the loop ("The job", in
the module docs). -/
def remoteDone (order : RemoteOrder) (reply : Except Error Unit) : EditorM Unit :=
  writeDone remoteStore (·.output) (fun record index => { record with output := some index })
    (remoteOutputName order.read.label) remoteOpener order.read order.name order.done reply

/-- The remote job: runs its order's request through git, and finishes with
what it comes to (`remoteDone`). It fails only for arguments that are not a
remote order. -/
def remoteWork (arguments : List Argument) : Work := fun _ => do
  let some order :=
    RemoteOrder.ofArguments? arguments | throw s!"{remoteJob}: its arguments are not a remote order"
  let request := order.request
  let reply : Except Error Unit ←
    match request with
    | .fetch spec =>
      Program.runM (Git.handler order.read.git order.read.root) (VersionControl.fetch spec)
    | .pull spec =>
      Program.runM (Git.handler order.read.git order.read.root) (VersionControl.pull spec)
    | .push spec =>
      Program.runM (Git.handler order.read.git order.read.root) (VersionControl.push spec)
    | _ =>
      pure (.error (.invalid "not a fetch, a pull or a push"))
  return remoteDone order reply

/-- Starts the remote job of `order`, keyed by its operation and workspace
(`RemoteOrder.key`); a start that is refused is said as `name`'s. -/
def startRemote (name : String) (order : RemoteOrder) : EditorM Unit := do
  if let .error refusal← startJob remoteJob order.arguments (key := some order.key) then
    message s!"{name}: {refusal.describe}"

end Editor.VersionControl
