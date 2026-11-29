import Editor.Api
import VersionControl.Git
import VersionControl.Remote
import VersionControl.Status

/-!
# The stash job: `vc-stash-run`

The job a stash save, apply, pop and drop run as, started by the stash
transient's commands (`VersionControl/StashTransient.lean`). Written over
the editor API (`Editor/Api.lean`), the job port and the version-control
interface's stash request (`VcApi.lean`), through its git implementation
(`VersionControl/Git.lean`), as the branch job is
(`VersionControl/Branch.lean`).

## The job

- **`vc-stash-run`** (`stashJob`), registered reported, as `vc-branch-run`
  is: a pop running when the process ends is said stopped by the next
  start's restore. It is unkeyed, so a second write never cancels a pop in
  flight. It is started (`startStash`) with a `StashOrder`: the
  workspace's read, less its `shows`; the request
  (`Request.stashArguments`, its operation as job arguments); the name that
  speaks (`vc-stash-both`, `vc-stash-pop`, …); and what success says
  (`stashed the index`, `popped stash@{0}`, …).
- **What it comes to** (`stashDone`, through the remote job's `writeDone`,
  with the one answer of its own below): success says `<name>: <done>`. A
  stash that is no longer the entry it was read as (`Error.staleStash`) is
  said, `<name>: stash@{<n>} is not <id>`, and the kept status buffer is
  read again (`rereadKept`), since the list the command acted on is out of
  date. A refusal of git's (`failed`: a pop over a local change, an
  untracked file already on disk) writes everything git printed into the
  read-only `*vc-stash-output: <label>*`, made once and its text replaced
  after, shown for the opener `vc-stash` without taking the focus
  (`showJobOutput`, `VersionControl/Commit.lean`), and the echo area says
  `<name>: <Error.describe> (output in *vc-stash-output: <label>*)`
  (`outputSaid`). Any other refusal (git could not run, or a request
  refused before anything ran) is said in the echo area only.
- **The read after it**: whenever git ran (`ranGit`), the read of the
  workspace's kept status buffer starts, if it has one, without showing it
  (`rereadKept`), so its sections and its Stashes section show the
  repository as git left it. A run that could not start, or a request
  refused before anything ran, reads nothing.

## The record

Each workspace keeps a `StashRecord` in its store (`stashStore`,
`vc-stash`, version 1): the number of its output buffer, found by it and
never by its name. It holds a buffer number, so it is not kept across a
restart.

Pinned by `VersionControlTest.stashJobChecks` on the loop's driver over the
editor's models and the job model; what git does of each request is the
version-control contract's over real git
(`VersionControlTest.Linked.versionControlContractChecks`).
-/

namespace Editor.VersionControl

/-- The name the job that saves, applies, pops and drops a stash is
registered under. -/
def stashJob : String :=
  "vc-stash-run"

/-- The opener the output buffer of a refused stash write is shown for,
which the display rules name. -/
def stashOpener : String :=
  "vc-stash"

/-- The name of the output buffer of a refused stash write in the workspace
labelled `label`. -/
def stashOutputName (label : String) : String :=
  s!"*vc-stash-output: {label}*"

/-- What a workspace keeps of its stash job ("The record", in the module
docs). -/
structure StashRecord where
  /-- The number of its output buffer. -/
  output : Option Nat := none
  deriving DecidableEq, Repr

/-- A workspace's record of its stash job. -/
def stashStore : Store StashRecord :=
  { name := "vc-stash", version := 1, initial := {}
    encode := fun record => .record [("output", encodeNumber record.output)]
    decode := fun
      | .record [("output", output)] => (fun output => { output }) <$> decodeNumber? output
      | _ => none }

/-! ## The order -/

/-- A save's scope as a word of the job arguments. -/
def StashScope.word : StashScope → String
  | .both => "both"
  | .index => "index"
  | .worktree => "worktree"

/-- The scope a word of the job arguments is (`StashScope.word`), if it is
one. -/
def StashScope.ofWord? : String → Option StashScope
  | "both" => some .both
  | "index" => some .index
  | "worktree" => some .worktree
  | _ => none

/-- A stash write as the arguments a job is started with: its operation, then
its data; none for any other request. -/
def Request.stashArguments : Request → Option (List Argument)
  | .stash (.save spec) =>
    some [.str "save", .str spec.scope.word, .bool spec.includeUntracked, .str spec.message]
  | .stash (.apply ref) => some [.str "apply", .nat ref.index, .str ref.id]
  | .stash (.pop ref) => some [.str "pop", .nat ref.index, .str ref.id]
  | .stash (.drop ref) => some [.str "drop", .nat ref.index, .str ref.id]
  | _ => none

/-- The stash write `arguments` are (`Request.stashArguments`), if they are
one. -/
def Request.stashSplit? : List Argument → Option Request
  | [.str "save", .str scope, .bool includeUntracked, .str message] =>
    (StashScope.ofWord? scope).map fun scope => .stash (.save { scope, includeUntracked, message })
  | [.str "apply", .nat index, .str id] => some (.stash (.apply { index, id }))
  | [.str "pop", .nat index, .str id] => some (.stash (.pop { index, id }))
  | [.str "drop", .nat index, .str id] => some (.stash (.drop { index, id }))
  | _ => none

/-- What the stash job is started with ("The job", in the module docs). -/
structure StashOrder where
  /-- The workspace's read, whose `shows` is off. -/
  read : ReadOrder
  /-- The stash write. -/
  request : Request
  /-- What speaks: `vc-stash-both`, `vc-stash-pop`, … -/
  name : String
  /-- What success says after the name. -/
  done : String
  deriving DecidableEq, Repr

/-- The order as the arguments a job is started with: the read's first four,
the name, what success says, then the request's. -/
def StashOrder.arguments (order : StashOrder) : List Argument :=
  order.read.arguments.take 4 ++ [.str order.name, .str order.done] ++
    (order.request.stashArguments.getD [])

/-- The order `arguments` are, if they are one (`StashOrder.arguments`). -/
def StashOrder.ofArguments? : List Argument → Option StashOrder
  | .str root :: .str git :: .str label :: .nat view :: .str name :: .str done :: rest => do
    let request ← Request.stashSplit? rest
    return { read := { root, git, label, view := ⟨view⟩, shows := false }, request, name, done }
  | _ => none

/-! ## The job -/

/-- Starts the stash job of `order`, unkeyed; a start that is refused is said
as `name`'s. -/
def startStash (name : String) (order : StashOrder) : EditorM Unit := do
  if let .error refusal← startJob stashJob order.arguments then
    message s!"{name}: {refusal.describe}"

/-- The command a finished stash write hands the loop ("The job", in the
module docs). -/
def stashDone (order : StashOrder) (reply : Except Error Unit) : EditorM Unit :=
  let answer : Error → Option (EditorM Unit)
    | error@(.staleStash ..) =>
      some do
        message s!"{order.name}: {error.describe}"
        rereadKept order.read
    | _ => none
  writeDone stashStore (·.output) (fun record index => { record with output := some index })
    (stashOutputName order.read.label) stashOpener order.read order.name order.done reply answer

/-- The stash job: runs its order's request through git, and finishes with
what it comes to (`stashDone`). It fails only for arguments that are not a
stash order. -/
def stashWork (arguments : List Argument) : Work := fun _ => do
  let some order :=
    StashOrder.ofArguments? arguments | throw s!"{stashJob}: its arguments are not a stash order"
  let reply : Except Error Unit ←
    match order.request with
    | .stash op =>
      Program.runM (Git.handler order.read.git order.read.root) (VersionControl.stash op)
    | _ =>
      pure (.error (.invalid "not a stash write"))
  return stashDone order reply

end Editor.VersionControl
