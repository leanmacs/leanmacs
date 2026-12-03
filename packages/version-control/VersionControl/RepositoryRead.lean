import Editor.Api
import Editor.Command.Call
import Editor.Job
import TransientApi
import VcApi
import VersionControl.Git
import VersionControl.Status

/-!
# The repository read: `vc-repository-read`

What the fetch, pull, push and branch transients read when they open
(`docs/design/keymaps-and-modes.md`, "Transients (built)", "Computed when it
opens"): the repository's head and upstream, its local branches and its
remotes, into the workspace's status record (`VersionControl/Status.lean`,
"The record"), so a transient opened from any buffer of the repository,
whose status buffer was never opened, computes its rows from them and its
suffixes act on them. A provider's `refresh` starts it
(`startRepositoryRead`, `TransientApi.Provider`): a command may not wait, so
the transient opens at once on the record as it is, and redraws when the
read lands.

## The job

The job `vc-repository-read` (`repositoryReadJob`, `repositoryReadWork`),
keyed by the workspace (`repositoryKeyOf`), so a second opening's replaces
one in flight, with the read, the record's generation when it started and
the transient it was started for (`RepositoryOrder`). It runs one program
(`repositoryProgram`): `status`, which holds the head and the upstream, and
`branches`, which holds the local branches and the remotes, the requests
the status read and the recent read make, through an implementation that
is a parameter, git's by default (`connect`), as the recent read's is.

## What it comes to

`repositoryShown`:

- A record whose generation has moved since the read started drops it: a
  status read landed since, and the recent read it starts is at least as
  new.
- A refusal of either request is said, `<transient>: <Error.describe>`, and
  nothing is written; but one whose git could not run at all
  (`Error.couldNotRun`) is not said: the suffix pressed then says why, as
  it does without the read.
- Otherwise the branches and the remotes are written; the head and the
  upstream are written only while the workspace has no kept status buffer,
  so this read never changes what a status buffer draws, and while one is
  kept its own read stays the reference. The record is written as it is
  (`Workspace.set`), no generation moved, so no buffer is redrawn.
- In every case it then runs `TransientApi.recompute` of the transient, which
  redraws it when it is still open.

## Starting it

`startRepositoryRead`, the providers' refresh, gates as `vc-status` does,
silently (`readOrder?`): a buffer with no workspace, or a location that
cannot run commands, starts nothing and says nothing, since the transient's
suffixes say so when pressed.

Pinned by `VersionControlTest.repositoryReadChecks`.
-/

namespace Editor.VersionControl

/-- The name of the repository read's job. -/
def repositoryReadJob : String :=
  "vc-repository-read"

/-- The job key of the repository reads of the repository at `root`, so a
later opening's replaces one in flight. -/
def repositoryKeyOf (root : System.FilePath) : String :=
  s!"{repositoryReadJob} {(Location.local root).describe}"

/-- What the repository read is started with ("The job", in the module
docs): the read, less its `shows`, the record's generation when it started,
and the name of the transient it was started for. -/
structure RepositoryOrder where
  /-- The read, whose `shows` is off. -/
  read : ReadOrder
  /-- The status record's generation when it started. -/
  generation : Nat
  /-- The name of the transient it was started for. -/
  transient : String
  deriving DecidableEq, Repr

/-- The order as the arguments a job is started with: the read's first four,
then the generation and the transient's name. -/
def RepositoryOrder.arguments (order : RepositoryOrder) : List Argument :=
  order.read.arguments.take 4 ++ [.nat order.generation, .str order.transient]

/-- The order `arguments` are, if they are one (`RepositoryOrder.arguments`). -/
def RepositoryOrder.ofArguments? : List Argument → Option RepositoryOrder
  | [.str root, .str git, .str label, .nat view, .nat generation, .str transient] =>
    some { read := { root, git, label, view := ⟨view⟩, shows := false }, generation, transient }
  | _ => none

/-- What the repository read read: the status, with the head and the
upstream, and the branches, with the remotes. -/
structure RepositoryRead where
  /-- The status. -/
  status : Except Error Status
  /-- The local branches and the remotes. -/
  branches : Except Error Branches

/-- The program of the repository read: `status`, then `branches`. -/
def repositoryProgram : VersionControlM RepositoryRead := do
  let read ← status
  let found ← branches
  return { status := read, branches := found }

/-- Whether `error` is git not running at all. -/
def couldNotRun : Error → Bool
  | .couldNotRun _ => true
  | _ => false

/-- The command a finished repository read hands the loop ("What it comes
to", in the module docs). -/
def repositoryShown (order : RepositoryOrder) (read : RepositoryRead) : EditorM Unit := do
  let location := Location.local order.read.root
  let state ← editorState
  let old := state.workspaces.get statusStore location
  if old.generation == order.generation then
    match read.status, read.branches with
    | .ok status, .ok found =>
      let record :=
        if (kept state old).isNone then
          { old with
            head := status.head, upstream := status.upstream, branches := found.locals
            remotes := found.remotes }
        else
          { old with
            branches := found.locals, remotes := found.remotes }
      if record != old then
        discard <| Workspace.set statusStore location record
    | .error error, _ | _, .error error =>
      unless couldNotRun error do
        message s!"{order.transient}: {error.describe}"
  TransientApi.recompute order.transient

/-- The repository read job: asks the implementation `connect` makes of its
order's repository for the status and the branches (`repositoryProgram`), and
finishes with what that comes to (`repositoryShown`). Its implementation is
a parameter, git's by default. It fails only for arguments that are not a
repository order. -/
def repositoryReadWork (connect : String → System.FilePath → Handler := Git.handler)
    (arguments : List Argument) : Work := fun _ => do
  let some order :=
    RepositoryOrder.ofArguments?
      arguments | throw s!"{repositoryReadJob}: its arguments are not a repository order"
  return repositoryShown order
      (← Program.runM (connect order.read.git order.read.root) repositoryProgram)

/-- Starts the repository read for the transient `transient` of the
workspace of the buffer `call` is in ("Starting it", in the module docs):
nothing, and nothing said, for a buffer with no workspace or one whose
location cannot run commands; a start that is refused is said. -/
def startRepositoryRead (transient : String) (call : Call) : EditorM Unit := do
  let .ok read ← readOrder? call | return
  let record := (← editorState).workspaces.get statusStore (.local read.root)
  let order : RepositoryOrder :=
    { read := { read with shows := false }, generation := record.generation, transient }
  if let .error refusal←
      startJob repositoryReadJob order.arguments (key := some (repositoryKeyOf read.root)) then
    message s!"{transient}: {refusal.describe}"

end Editor.VersionControl
