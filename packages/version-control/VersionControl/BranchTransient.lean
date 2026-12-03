import Editor.Api
import Editor.Command.Call
import TransientApi
import VersionControl.Branch
import VersionControl.RemoteTransient
import VersionControl.Status
import VersionControl.StatusAction

/-!
# The branch transient: `vc-branch-transient`

magit's branch transient (`magit-branch` on `b`), the sixth user of the
interface package `transient-api` (`docs/design/keymaps-and-modes.md`,
"Transients (built)"): `branchTransient`, whose suffixes start the branch
job (`VersionControl/Branch.lean`) with the interface package `vc-api`'s
branch writes. The package defines it with `TransientApi.define`
(`VersionControl/Compiled.lean`), and the status buffer's mode puts it on
its leader suffix `b` (`VersionControl/Status.lean`, "The mode").

## The keys

magit's, inside the transient; it has no infixes:

| Group | Key | Command | What it does |
|---|---|---|---|
| Checkout | `b` | `vc-branch-checkout` | Asks `Checkout: `, then checks out the branch picked |
| | `c` | `vc-branch-create-checkout` | Creates and checks out a branch at the cursor's commit or `HEAD` |
| Create | `n` | `vc-branch-create` | Creates a branch at the cursor's commit or `HEAD`, without checking it out |
| Do | `m` | `vc-branch-rename` | Asks `Rename branch: `, then `Rename <old> to: ` |
| | `k` | `vc-branch-delete` | Asks `Delete branch: `, then confirms |
| Configure | `u` | `vc-branch-set-upstream` | Sets the checked-out branch's upstream |

## Computed when it opens

Its provider (`branchProvider`) works as the remote transients' do
(`VersionControl/RemoteTransient.lean`, "Computed when it opens"): it reads
the status record through the silent gate, titles the group Configure
`Configure <branch>` on a branch and `Configure` when detached, as magit
heads it (`branchProvided`), and its refresh starts the repository read. So
opened from a file buffer whose status buffer was never opened, once the
read lands its prompts offer the repository's branches. No row's key
changes.

## The commands

Each is gated as the fetch, pull and push transients' are (`remoteGate`): a
buffer with no workspace, or a workspace that cannot run commands, says so
and starts nothing. Each reads the workspace's status record: its head, as
the last status read or repository read read it, and its local branches and
remotes, as the last recent read or repository read read them. Every prompt and the first delete question
continue with one command, `vc-branch-pick` (`branchPickName`), whose
arguments after the answer name the step (`BranchStep`); an empty answer
says `<command>: nothing picked` and starts nothing.

- **`vc-branch-checkout`**: the prompt `Checkout: `, its candidates
  (`checkoutCandidates`) the local branches but the checked-out one, then
  `<remote>/<branch>` for each remote-tracking branch whose branch names no
  local branch. An answer naming a local branch checks it out; one naming a
  listed remote-tracking branch (`splitTarget?`) checks out a new local
  branch of its name tracking it (`checkoutTarget?`); any other is said,
  `vc-branch-checkout: no branch <word>`. Done: `checked out <b>`, or
  `checked out <b>, tracking <r>/<b>`.
- **`vc-branch-create-checkout`** and **`vc-branch-create`**: the start is
  the commit of the cursor's row when the command is asked in the kept
  status buffer and that row is a commit of any commit section, and
  otherwise `HEAD`; an unborn record with no such row says `<command>:
  <label> has no commit yet`. The prompt is `Create and checkout branch at
  <id8|HEAD>: ` or `Create branch at <id8|HEAD>: `. Done: `created and
  checked out <n> at <id8|HEAD>` or `created <n> at <id8|HEAD>`.
- **`vc-branch-rename`**: the prompt `Rename branch: `, the local branches
  its candidates, then `Rename <old> to: `. Done: `renamed <old> to
  <new>`.
- **`vc-branch-delete`**: the prompt `Delete branch: `, the local branches
  but the checked-out one its candidates, then the question `Delete branch
  <b>? (y or n) `: a yes (`StatusAction.confirms`) starts the delete,
  without force; anything else says `vc-branch-delete: nothing deleted`.
  Done: `deleted <b>`. A refusal as not fully merged asks a second
  question, the branch job's (`vc-branch-delete-force`), which forces it.
- **`vc-branch-set-upstream`**: a detached record says
  `vc-branch-set-upstream: <label> is detached`; otherwise the prompt
  `Set upstream of <b> to: `, its candidates (`upstreamCandidates`) every
  remote-tracking branch, then the other local branches. An answer naming
  a listed remote-tracking branch or a local branch (`upstreamTarget?`,
  `.` for a local one) sets it; any other is said, `… <word> names no
  branch`. Done: `<b> tracks <answer>`.

Pinned by `VersionControlTest.branchTransientChecks` on the models, the
status buffer's driver with `transient-api`'s fake; what git does of each
request is the version-control contract's over real git.
-/

namespace Editor.VersionControl

open TransientApi

/-- The name of the command that checks out a branch picked. -/
def branchCheckoutName : String :=
  "vc-branch-checkout"

/-- The name of the command that creates and checks out a branch. -/
def branchCreateCheckoutName : String :=
  "vc-branch-create-checkout"

/-- The name of the command that creates a branch. -/
def branchCreateName : String :=
  "vc-branch-create"

/-- The name of the command that renames a branch. -/
def branchRenameName : String :=
  "vc-branch-rename"

/-- The name of the command that sets the checked-out branch's upstream. -/
def branchSetUpstreamName : String :=
  "vc-branch-set-upstream"

/-- The name of the continuation of every prompt and of the first delete
question of the branch transient. -/
def branchPickName : String :=
  "vc-branch-pick"

/-- The branch transient ("The keys", in the module docs). -/
def branchTransient : Transient :=
  { name := branchTransientName, title := "Branch"
    groups :=
      #[{ title := "Checkout"
          suffixes :=
            #[{ key := "b", description := "branch", command := branchCheckoutName },
              { key := "c", description := "new branch", command := branchCreateCheckoutName }] },
        { title := "Create"
          suffixes := #[{ key := "n", description := "new branch", command := branchCreateName }] },
        { title := "Do"
          suffixes :=
            #[{ key := "m", description := "rename", command := branchRenameName },
              { key := "k", description := "delete", command := deleteName }] },
        { title := "Configure"
          suffixes :=
            #[{ key := "u", description := "upstream", command := branchSetUpstreamName }] }] }

/-- The branch transient `t` computed from `record` ("Computed when it
opens", in the module docs): its group Configure titled `Configure <branch>`
on a branch, and `Configure` when detached. -/
def branchProvided (record : StatusRecord) (t : Transient := branchTransient) : Transient :=
  match branchOf record with
  | some branch =>
    { t with
      groups :=
        t.groups.map fun group =>
          if group.title == "Configure" then { group with title := s!"Configure {branch}" }
          else group }
  | none => t

/-- The branch transient's provider ("Computed when it opens", in the module
docs). -/
def branchProvider : Provider :=
  recordProvider branchTransientName fun record t => branchProvided record t

/-! ## The pure helpers -/

/-- The local branches' names of `record`. -/
def localNames (record : StatusRecord) : Array String :=
  record.branches.map (·.name)

/-- The candidates of the checkout prompt: the local branches but the
checked-out one, then `<remote>/<branch>` for each remote-tracking branch
whose branch names no local branch. -/
def checkoutCandidates (record : StatusRecord) : Array String :=
  let locals := localNames record
  (locals.filter (some · != branchOf record)) ++
    record.remotes.flatMap fun remote =>
      (remote.branches.filter (!locals.contains ·)).map (s!"{remote.name}/{·}")

/-- Whether `target` is one of `remotes`' remote-tracking branches. -/
def tracked (remotes : Array Remote) (target : RemoteBranch) : Bool :=
  (remotes.find? (·.name == target.remote)).any (·.branches.contains target.branch)

/-- What the checkout answer `word` checks out: a local branch of that name,
else a listed remote-tracking branch it names; none otherwise. -/
def checkoutTarget? (record : StatusRecord) (word : String) : Option CheckoutTarget :=
  if (localNames record).contains word then some (.branch word)
  else
    (splitTarget? record.remotes word).bind fun target =>
      if tracked record.remotes target then some (.remote target) else none

/-- The candidates of the set upstream prompt: every remote-tracking branch,
`<remote>/<branch>`, then the local branches but the checked-out one. -/
def upstreamCandidates (record : StatusRecord) : Array String :=
  record.remotes.flatMap (fun remote => remote.branches.map (s!"{remote.name}/{·}")) ++
    (localNames record).filter (some · != branchOf record)

/-- The upstream the set upstream answer `word` names: a listed
remote-tracking branch, else a local branch, `.` its remote; none
otherwise. -/
def upstreamTarget? (record : StatusRecord) (word : String) : Option RemoteBranch :=
  match (splitTarget? record.remotes word).filter (tracked record.remotes) with
  | some target => some target
  | none => if (localNames record).contains word then some ⟨".", word⟩ else none

/-- Where an answer of the branch transient's prompts goes on ("The
commands", in the module docs). -/
inductive BranchStep where
  /-- The checkout prompt's. -/
  | checkout
  /-- The create prompt's, at `start`, checked out when `checkout`. -/
  | create (start : String) (checkout : Bool)
  /-- The rename prompt's first, the branch to rename. -/
  | renameFrom
  /-- The rename prompt's second, the new name of `old`. -/
  | renameTo (old : String)
  /-- The delete prompt's. -/
  | delete
  /-- The delete question's, of the branch `name`. -/
  | deleteConfirm (name : String)
  /-- The set upstream prompt's, of the branch `branch`. -/
  | upstream (branch : String)
  deriving DecidableEq, Repr

/-- The step as the arguments the continuation is handed after the
answer. -/
def BranchStep.arguments : BranchStep → List Argument
  | .checkout => [.str "checkout"]
  | .create start checks => [.str "create", .str start, .bool checks]
  | .renameFrom => [.str "rename-from"]
  | .renameTo old => [.str "rename-to", .str old]
  | .delete => [.str "delete"]
  | .deleteConfirm name => [.str "delete-confirm", .str name]
  | .upstream branch => [.str "upstream", .str branch]

/-- The step `arguments` are (`BranchStep.arguments`), if they are one. -/
def BranchStep.ofArguments? : List Argument → Option BranchStep
  | [.str "checkout"] => some .checkout
  | [.str "create", .str start, .bool checks] => some (.create start checks)
  | [.str "rename-from"] => some .renameFrom
  | [.str "rename-to", .str old] => some (.renameTo old)
  | [.str "delete"] => some .delete
  | [.str "delete-confirm", .str name] => some (.deleteConfirm name)
  | [.str "upstream", .str branch] => some (.upstream branch)
  | _ => none

/-- The command a step belongs to, which speaks for it. -/
def BranchStep.commandName : BranchStep → String
  | .checkout => branchCheckoutName
  | .create _ true => branchCreateCheckoutName
  | .create _ false => branchCreateName
  | .renameFrom | .renameTo _ => branchRenameName
  | .delete | .deleteConfirm _ => deleteName
  | .upstream _ => branchSetUpstreamName

/-- How a start is said: `HEAD`, or a commit's short id. -/
def startLabel (start : String) : String :=
  if start == "HEAD" then start else shortId start

/-! ## The commands -/

/-- Opens the prompt `label` for the command `name`, its candidates
`candidates` of `kind`, continuing with `vc-branch-pick` at `step`; a prompt
that cannot open is said. -/
def branchPrompt (name label kind : String) (candidates : Array String) (step : BranchStep) :
    EditorM Unit := do
  let sources := if candidates.isEmpty then [] else [.given (.ofTexts name kind candidates)]
  if let .error refusal←
      prompt label { command := branchPickName, arguments := step.arguments } (sources :=
        sources) then
    message s!"{name}: {refusal.describe}"

/-- `vc-branch-checkout` ("The commands", in the module docs). -/
def branchCheckoutCommand (call : Call) : EditorM Unit := do
  let some (_, record) ← remoteGate branchCheckoutName call | return
  branchPrompt branchCheckoutName "Checkout: " "branch" (checkoutCandidates record) .checkout

/-- `vc-branch-create-checkout` or `vc-branch-create`, by `checkout` ("The
commands", in the module docs). -/
def branchCreateWith (checkout : Bool) (call : Call) : EditorM Unit := do
  let name := if checkout then branchCreateCheckoutName else branchCreateName
  let some (order, record) ← remoteGate name call | return
  let onRow ←
    if kept (← editorState) record == some call.target.window.buffer then
      match ← cursorNode call order record with
      | some (.commit _ _ entry) =>
        pure (some entry.id)
      | _ =>
        pure none
    else
      pure none
  if onRow.isNone && record.unborn then
    message s!"{name}: {order.label} has no commit yet"
    return
  let start := onRow.getD "HEAD"
  let label :=
    if checkout then s!"Create and checkout branch at {startLabel start}: "
    else s!"Create branch at {startLabel start}: "
  branchPrompt name label "branch" #[] (.create start checkout)

/-- `vc-branch-create-checkout` ("The commands", in the module docs). -/
def branchCreateCheckoutCommand (call : Call) : EditorM Unit :=
  branchCreateWith true call

/-- `vc-branch-create` ("The commands", in the module docs). -/
def branchCreateCommand (call : Call) : EditorM Unit :=
  branchCreateWith false call

/-- `vc-branch-rename` ("The commands", in the module docs). -/
def branchRenameCommand (call : Call) : EditorM Unit := do
  let some (_, record) ← remoteGate branchRenameName call | return
  branchPrompt branchRenameName "Rename branch: " "branch" (localNames record) .renameFrom

/-- `vc-branch-delete` ("The commands", in the module docs). -/
def branchDeleteCommand (call : Call) : EditorM Unit := do
  let some (_, record) ← remoteGate deleteName call | return
  branchPrompt deleteName "Delete branch: " "branch"
      ((localNames record).filter (some · != branchOf record)) .delete

/-- `vc-branch-set-upstream` ("The commands", in the module docs). -/
def branchSetUpstreamCommand (call : Call) : EditorM Unit := do
  let some (order, record) ← remoteGate branchSetUpstreamName call | return
  let some branch :=
    branchOf record | message s!"{branchSetUpstreamName}: {order.label} is detached"
  branchPrompt branchSetUpstreamName s!"Set upstream of {branch} to: " "branch"
      (upstreamCandidates record) (.upstream branch)

/-- `vc-branch-pick`, the continuation of every prompt and of the first
delete question: its answer, then the step ("The commands", in the module
docs). -/
def branchPickCommand (call : Call) : EditorM Unit := do
  let .str answer :: rest := call.arguments | return
  let some step := BranchStep.ofArguments? rest | return
  let name := step.commandName
  let some (order, record) ← remoteGate name call | return
  let start (request : Request) (done : String) : EditorM Unit :=
    startBranch name { read := order, request, name, done }
  if let .deleteConfirm branch := step then
    if StatusAction.confirms answer then
      start (.deleteBranch { name := branch }) s!"deleted {branch}"
    else
      message s!"{deleteName}: nothing deleted"
    return
  let word := firstWord answer
  if word.isEmpty then
    message s!"{name}: nothing picked"
    return
  match step with
  | .checkout =>
    match checkoutTarget? record word with
    | some (.branch branch) =>
      start (.checkout (.branch branch)) s!"checked out {branch}"
    | some (.remote target) =>
      start (.checkout (.remote target))
          s!"checked out {target.branch}, tracking {target.remote}/{target.branch}"
    | none =>
      message s!"{name}: no branch {word}"
  | .create start_ checks =>
    let done :=
      if checks then s!"created and checked out {word} at {startLabel start_}"
      else s!"created {word} at {startLabel start_}"
    start (.createBranch { name := word, start := start_, checkout := checks }) done
  | .renameFrom =>
    branchPrompt name s!"Rename {word} to: " "branch" #[] (.renameTo word)
  | .renameTo old =>
    start (.renameBranch old word) s!"renamed {old} to {word}"
  | .delete =>
    if let .error refusal←
        prompt s!"Delete branch {word}? (y or n) "
          { command := branchPickName, arguments := (BranchStep.deleteConfirm word).arguments } then
      message s!"{name}: {refusal.describe}"
  | .deleteConfirm _ =>
    pure ()
  | .upstream branch =>
    match upstreamTarget? record word with
    | some upstream =>
      start (.setUpstream branch upstream) s!"{branch} tracks {word}"
    | none =>
      message s!"{name}: {word} names no branch"

end Editor.VersionControl
