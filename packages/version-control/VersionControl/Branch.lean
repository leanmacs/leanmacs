import Editor.Api
import Editor.Command.Call
import VersionControl.Commit
import VersionControl.Git
import VersionControl.Remote
import VersionControl.Status
import VersionControl.StatusAction

/-!
# The branch job: `vc-branch-run`

The job a checkout, a create, a rename, a delete and a set upstream run as,
started by the branch transient's commands
(`VersionControl/BranchTransient.lean`). Written over the editor API
(`Editor/Api.lean`), the job port and the version-control interface's
branch writes (`VcApi.lean`), through its git implementation
(`VersionControl/Git.lean`), as the remote job is
(`VersionControl/Remote.lean`).

## The job

- **`vc-branch-run`** (`branchJob`), registered reported, as
  `vc-status-apply` is: a checkout running when the process ends is said
  stopped by the next start's restore. It is unkeyed, so a second write
  never cancels a checkout in flight. It is started (`startBranch`) with a
  `BranchOrder`: the workspace's read, less its `shows`; the request
  (`Request.branchArguments`, its data as job arguments); the name that
  speaks (`vc-branch-checkout`, `vc-branch-create`, …); and what success
  says (`checked out topic`, `deleted side`, …).
- **What it comes to** (`branchDone`): success says `<name>: <done>`. A
  delete without force refused as not fully merged (`Error.notMerged`)
  asks `<b> is not fully merged; delete it anyway? (y or n) `, its
  continuation `vc-branch-delete-force` (`deleteForceName`,
  `deleteForceCommand`) carrying the order: a yes (`StatusAction.confirms`)
  starts the same order with `force`, and anything else says
  `vc-branch-delete: nothing deleted`. A refusal of git's (`failed`: a
  checkout that would overwrite local changes, a taken name) writes
  everything git printed into the read-only `*vc-branch-output: <label>*`,
  made once and its text replaced after, shown for the opener `vc-branch`
  without taking the focus (`showJobOutput`, `VersionControl/Commit.lean`),
  and the echo area says `<name>: <Error.describe> (output in
  *vc-branch-output: <label>*)` (`outputSaid`). Any other refusal (git
  could not run, or a request refused before anything ran) is said in the
  echo area only.
- **The read after it**: whenever git ran (`ranGit`, a refusal as not
  fully merged among it), the read of the workspace's kept status buffer
  starts, if it has one, without showing it, so its head line and sections
  show the branch checked out, and the recent read the branches as git
  left them. A run that could not start, or a request refused before
  anything ran, reads nothing.

## The record

Each workspace keeps a `BranchRecord` in its store (`branchStore`,
`vc-branch`, version 1): the number of its output buffer, found by it and
never by its name. It holds a buffer number, so it is not kept across a
restart.

Pinned by `VersionControlTest.branchJobChecks` on the loop's driver over the
editor's models and the job model; what git does of each request is the
version-control contract's over real git
(`VersionControlTest.Linked.versionControlContractChecks`).
-/

namespace Editor.VersionControl

/-- The name the job that checks out, makes, renames and deletes a branch
and sets its upstream is registered under. -/
def branchJob : String :=
  "vc-branch-run"

/-- The opener the output buffer of a refused branch write is shown for,
which the display rules name. -/
def branchOpener : String :=
  "vc-branch"

/-- The name of the output buffer of a refused branch write in the
workspace labelled `label`. -/
def branchOutputName (label : String) : String :=
  s!"*vc-branch-output: {label}*"

/-- The name of the continuation of the question a delete refused as not
fully merged asks. -/
def deleteForceName : String :=
  "vc-branch-delete-force"

/-- The name that speaks for a delete. -/
def deleteName : String :=
  "vc-branch-delete"

/-- What a workspace keeps of its branch job ("The record", in the module
docs). -/
structure BranchRecord where
  /-- The number of its output buffer. -/
  output : Option Nat := none
  deriving DecidableEq, Repr

/-- A workspace's record of its branch job. -/
def branchStore : Store BranchRecord :=
  { name := "vc-branch", version := 1, initial := {}
    encode := fun record => .record [("output", encodeNumber record.output)]
    decode := fun
      | .record [("output", output)] => (fun output => { output }) <$> decodeNumber? output
      | _ => none }

/-! ## The order -/

/-- A branch write as the arguments a job is started with: its operation,
then its data; none for any other request. -/
def Request.branchArguments : Request → Option (List Argument)
  | .checkout (.branch name) => some [.str "checkout", .str name]
  | .checkout (.remote target) =>
    some [.str "checkout-remote", .str target.remote, .str target.branch]
  | .createBranch spec => some [.str "create", .str spec.name, .str spec.start, .bool spec.checkout]
  | .renameBranch old new => some [.str "rename", .str old, .str new]
  | .deleteBranch spec => some [.str "delete", .str spec.name, .bool spec.force]
  | .setUpstream branch upstream =>
    some [.str "upstream", .str branch, .str upstream.remote, .str upstream.branch]
  | _ => none

/-- The branch write `arguments` are (`Request.branchArguments`), if they are
one. -/
def Request.branchSplit? : List Argument → Option Request
  | [.str "checkout", .str name] => some (.checkout (.branch name))
  | [.str "checkout-remote", .str remote, .str branch] =>
    some (.checkout (.remote { remote, branch }))
  | [.str "create", .str name, .str start, .bool checks] =>
    some (.createBranch { name, start, checkout := checks })
  | [.str "rename", .str old, .str new] => some (.renameBranch old new)
  | [.str "delete", .str name, .bool force] => some (.deleteBranch { name, force })
  | [.str "upstream", .str branch, .str remote, .str upstream] =>
    some (.setUpstream branch { remote, branch := upstream })
  | _ => none

/-- What the branch job is started with ("The job", in the module docs). -/
structure BranchOrder where
  /-- The workspace's read, whose `shows` is off. -/
  read : ReadOrder
  /-- The branch write. -/
  request : Request
  /-- What speaks: `vc-branch-checkout`, `vc-branch-create`, … -/
  name : String
  /-- What success says after the name. -/
  done : String
  deriving DecidableEq, Repr

/-- The order as the arguments a job is started with: the read's first four,
the name, what success says, then the request's. -/
def BranchOrder.arguments (order : BranchOrder) : List Argument :=
  order.read.arguments.take 4 ++ [.str order.name, .str order.done] ++
    (order.request.branchArguments.getD [])

/-- The order `arguments` are, if they are one (`BranchOrder.arguments`). -/
def BranchOrder.ofArguments? : List Argument → Option BranchOrder
  | .str root :: .str git :: .str label :: .nat view :: .str name :: .str done :: rest => do
    let request ← Request.branchSplit? rest
    return { read := { root, git, label, view := ⟨view⟩, shows := false }, request, name, done }
  | _ => none

/-! ## The job -/

/-- Starts the branch job of `order`, unkeyed; a start that is refused is said
as `name`'s. -/
def startBranch (name : String) (order : BranchOrder) : EditorM Unit := do
  if let .error refusal← startJob branchJob order.arguments then
    message s!"{name}: {refusal.describe}"

/-- The question a delete refused as not fully merged asks of `branch`. -/
def deleteForceQuestion (branch : String) : String :=
  s!"{branch} is not fully merged; delete it anyway? (y or n) "

/-- The command a finished branch write hands the loop ("The job", in the
module docs). -/
def branchDone (order : BranchOrder) (reply : Except Error Unit) : EditorM Unit := do
  match reply, order.request with
  | .ok (), _ =>
    message s!"{order.name}: {order.done}"
  | .error (.notMerged branch _), .deleteBranch { force := false, .. } =>
    if let .error refusal←
        prompt (deleteForceQuestion branch)
          { command := deleteForceName, arguments := order.arguments } then
      message s!"{order.name}: {refusal.describe}"
  | .error (.failed exit output), _ =>
    showJobOutput branchStore (·.output) (fun record index => { record with output := some index })
        (.local order.read.root) (branchOutputName order.read.label) branchOpener order.read.view
        output
    message (outputSaid order.name exit output (branchOutputName order.read.label))
  | .error error, _ =>
    message s!"{order.name}: {error.describe}"
  if ranGit reply then
    let location := Location.local order.read.root
    let state ← editorState
    if (kept state (state.workspaces.get statusStore location)).isSome then
      startRead order.read

/-- The branch job: runs its order's request through git, and finishes with
what it comes to (`branchDone`). It fails only for arguments that are not a
branch order. -/
def branchWork (arguments : List Argument) : Work := fun _ => do
  let some order :=
    BranchOrder.ofArguments? arguments | throw s!"{branchJob}: its arguments are not a branch order"
  let git := Git.handler order.read.git order.read.root
  let reply : Except Error Unit ←
    match order.request with
    | .checkout target =>
      Program.runM git (VersionControl.checkout target)
    | .createBranch spec =>
      Program.runM git (createBranch spec)
    | .renameBranch old new =>
      Program.runM git (renameBranch old new)
    | .deleteBranch spec =>
      Program.runM git (deleteBranch spec)
    | .setUpstream branch upstream =>
      Program.runM git (VersionControl.setUpstream branch upstream)
    | _ =>
      pure (.error (.invalid "not a branch write"))
  return branchDone order reply

/-- `vc-branch-delete-force`, the continuation of the question a delete refused
as not fully merged asks: its answer, then the order. A yes starts the same
delete with force; anything else deletes nothing, and says so. -/
def deleteForceCommand (call : Call) : EditorM Unit := do
  let .str answer :: rest := call.arguments | return
  let some order := BranchOrder.ofArguments? rest | return
  let .deleteBranch spec := order.request | return
  if StatusAction.confirms answer then
    startBranch order.name { order with request := .deleteBranch { spec with force := true } }
  else
    message s!"{deleteName}: nothing deleted"

end Editor.VersionControl
