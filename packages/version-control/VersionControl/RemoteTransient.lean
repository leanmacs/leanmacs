import Editor.Api
import Editor.Command.Call
import TransientApi
import VersionControl.Remote
import VersionControl.RepositoryRead
import VersionControl.Status

/-!
# The fetch, pull and push transients: `vc-fetch-transient`, `vc-pull-transient`, `vc-push-transient`

magit's fetch, pull and push transients (`magit-fetch` on `f`,
`magit-pull` on `F`, `magit-push` on `P`), the third to fifth users of the
interface package `transient-api` (`docs/design/keymaps-and-modes.md`,
"Transients (built)"): `fetchTransient`, `pullTransient` and
`pushTransient`, whose switches are the specs' fields of the interface
package `vc-api` (`PullSpec`, `PushSpec`) and whose suffixes start the remote
job (`VersionControl/Remote.lean`). The package defines them with
`TransientApi.define` (`VersionControl/Compiled.lean`), and the status
buffer's mode puts them on its leader suffixes `f`, `F` and `P`
(`VersionControl/Status.lean`, "The mode"), as `vc-dispatch`'s group Remote
does.

## The keys

magit's, each inside its transient:

| Transient | Group | Key | Infix or command | What it does |
|---|---|---|---|---|
| `vc-fetch-transient` (Fetch) | Fetch from | `u` | `vc-fetch-upstream` | Fetches the upstream's remote |
| | | `e` | `vc-fetch-elsewhere` | Fetches a remote picked |
| | | `a` | `vc-fetch-all` | Fetches every remote |
| `vc-pull-transient` (Pull) | Arguments | `- r` | `--rebase` | Replays the branch's commits onto the upstream, passed straight to git |
| | Pull from | `u` | `vc-pull-upstream` | Pulls from the upstream |
| `vc-push-transient` (Push) | Arguments | `- f` | `--force-with-lease` | Forces the push while the remote branch is what its remote-tracking branch holds |
| | | `- u` | `--set-upstream` | Makes the target the branch's upstream |
| | Push to | `u` | `vc-push-upstream` | Pushes to the upstream |
| | | `e` | `vc-push-elsewhere` | Pushes to a remote and branch picked |

Each suffix is handed the switches chosen as its arguments
(`TransientApi.Chosen.switchOn`).

## Computed when it opens

Each transient has a provider (`fetchProvider`, `pullProvider`,
`pushProvider`; `TransientApi.Provider`), which the package defines it with.
Its `compute` reads the workspace's status record through the silent gate
(`readOrder?`; a buffer with no workspace opens the transient as declared)
and describes `u` by the upstream: its remote (`Upstream.remote`, e.g.
`origin`) in Fetch (`fetchProvided`), its name (`origin/main`) in Pull and
Push (`pullProvided`, `pushProvided`), and keeps the declared `upstream`
while there is none. Its `refresh` starts the repository read
(`startRepositoryRead`, `VersionControl/RepositoryRead.lean`), so a
transient opened from a file buffer of a repository whose status buffer was
never opened reads the head, the upstream, the branches and the remotes,
and redraws when the read lands. A suffix pressed before then acts on the
record as it is. No row's key changes and no initial value is computed.

## The commands

Each is gated as `vc-status` is (`readOrder`): a buffer with no workspace,
or a workspace that cannot run commands, says so and starts nothing. Each
reads the workspace's status record: its upstream, with its remote and
branch as configured, and its head, as the last status read or repository
read read them, and its remotes, as the last recent read or repository read
read them.

- **`vc-fetch-upstream`**: with no upstream it says `vc-fetch-upstream:
  <label> has no upstream`, and with a local one `vc-fetch-upstream: <name>
  is not on a remote`; otherwise a fetch of the upstream's remote, the one
  its branch's configuration names (vc-api's `Upstream.remote`), never
  worked out of its name, which a remote's name holding `/` or beginning
  another's, or a local branch named like a remote's, would confuse.
- **`vc-fetch-elsewhere`**: with no remote it says so; otherwise the prompt
  `Fetch from: `, its candidates the remotes' names, its continuation
  `vc-fetch-pick`, which fetches the answer's first word, an empty answer
  said (`vc-fetch-elsewhere: nothing picked`) and nothing run.
- **`vc-fetch-all`**: a fetch of every remote.
- **`vc-pull-upstream`**: with no upstream it says so; otherwise a pull,
  with `--rebase` when it is chosen.
- **`vc-push-upstream`**: with no upstream it says `vc-push-upstream:
  <label> has no upstream; push elsewhere with --set-upstream`; otherwise a
  push to the upstream, with `--force-with-lease` and `--set-upstream` as
  chosen.
- **`vc-push-elsewhere`**: with no remote it says so; otherwise the prompt
  `Push to: `, its candidates each remote-tracking branch,
  `<remote>/<branch>`, and `<remote>/<current branch>` for each remote
  lacking it, its continuation `vc-push-pick` carrying the transient's
  arguments; an answer that names no remote (`splitTarget?`) is said,
  `vc-push-elsewhere: <answer> names no remote`; otherwise a push to that
  remote and branch, with the switches chosen.

Each request goes to the remote job, `vc-remote-run`, with what speaks and
what success says (`RemoteOrder`).

Pinned by `VersionControlTest.remoteTransientChecks` on the models, the
status buffer's driver with `transient-api`'s fake, a file buffer's too for
what the providers compute; what git does of each request is the
version-control contract's over real git.
-/

namespace Editor.VersionControl

open TransientApi

/-- The name of the command that fetches the upstream's remote. -/
def fetchUpstreamName : String :=
  "vc-fetch-upstream"

/-- The name of the command that fetches a remote picked. -/
def fetchElsewhereName : String :=
  "vc-fetch-elsewhere"

/-- The name of the command that fetches every remote. -/
def fetchAllName : String :=
  "vc-fetch-all"

/-- The name of the fetch prompt's continuation. -/
def fetchPickName : String :=
  "vc-fetch-pick"

/-- The name of the command that pulls from the upstream. -/
def pullUpstreamName : String :=
  "vc-pull-upstream"

/-- The name of the command that pushes to the upstream. -/
def pushUpstreamName : String :=
  "vc-push-upstream"

/-- The name of the command that pushes to a remote and branch picked. -/
def pushElsewhereName : String :=
  "vc-push-elsewhere"

/-- The name of the push prompt's continuation. -/
def pushPickName : String :=
  "vc-push-pick"

/-- The fetch transient ("The keys", in the module docs). -/
def fetchTransient : Transient :=
  { name := fetchTransientName, title := "Fetch"
    groups :=
      #[{ title := "Fetch from"
          suffixes :=
            #[{ key := "u", description := "upstream", command := fetchUpstreamName },
              { key := "e", description := "elsewhere", command := fetchElsewhereName },
              { key := "a", description := "all remotes", command := fetchAllName }] }] }

/-- The pull transient ("The keys", in the module docs). -/
def pullTransient : Transient :=
  { name := pullTransientName, title := "Pull"
    groups :=
      #[{ title := "Arguments"
          infixes :=
            #[{ key := "- r", description := "Rebase local commits", argument := "--rebase"
                kind := .switch }] },
        { title := "Pull from"
          suffixes := #[{ key := "u", description := "upstream", command := pullUpstreamName }] }] }

/-- The push transient ("The keys", in the module docs). -/
def pushTransient : Transient :=
  { name := pushTransientName, title := "Push"
    groups :=
      #[{ title := "Arguments"
          infixes :=
            #[{ key := "- f", description := "Force with lease", argument := "--force-with-lease"
                kind := .switch },
              { key := "- u", description := "Set upstream", argument := "--set-upstream"
                kind := .switch }] },
        { title := "Push to"
          suffixes :=
            #[{ key := "u", description := "upstream", command := pushUpstreamName },
              { key := "e", description := "elsewhere", command := pushElsewhereName }] }] }

/-! ## The pure helpers -/

/-- The longest of `remotes`' names that `name` starts with, then `/`, and
the rest after it; none when none is. -/
def splitRemote? (remotes : Array Remote) (name : String) : Option (String × String) :=
  let owner :=
    (remotes.filter fun remote => name.startsWith (remote.name ++ "/")).foldl
      (fun (best : Option String) remote =>
        match best with
        | some kept => if remote.name.length > kept.length then some remote.name else some kept
        | none => some remote.name)
      none
  owner.bind fun remote =>
    let rest := (name.drop (remote.length + 1)).toString
    if rest.isEmpty then none else some (remote, rest)

/-- The remote and branch an answer `<remote>/<branch>` names among
`remotes`, the longest remote name first; none when it names no remote. -/
def splitTarget? (remotes : Array Remote) (answer : String) : Option RemoteBranch :=
  (splitRemote? remotes answer).map fun (remote, branch) => { remote, branch }

/-- The candidates of the push prompt: each remote-tracking branch,
`<remote>/<branch>`, and `<remote>/<branch>` of the checked-out `branch` for
each remote lacking it. -/
def pushCandidates (remotes : Array Remote) (branch : Option String) : Array String :=
  remotes.flatMap fun remote =>
    let tracked := remote.branches.map (s!"{remote.name}/{·}")
    match branch with
    | some branch =>
      if remote.branches.contains branch then tracked else tracked.push s!"{remote.name}/{branch}"
    | none => tracked

/-- The first word of a prompt's answer. -/
def firstWord (answer : String) : String :=
  ((answer.trimAscii.toString.splitOn " ").headD "").trimAscii.toString

/-! ## The commands -/

/-- The workspace's read, less its `shows`, and its status record, as the
command `name` asks them of `call`; `none`, said, when the buffer has no
workspace or its location cannot run commands. -/
def remoteGate (name : String) (call : Call) : EditorM (Option (ReadOrder × StatusRecord)) := do
  let some order ← readOrder name call | return none
  let status := (← editorState).workspaces.get statusStore (.local order.root)
  return some ({ order with shows := false }, status)

/-- The checked-out branch's name of `record`, if it is on one. -/
def branchOf (record : StatusRecord) : Option String :=
  match record.head with
  | .branch name => some name
  | .detached => none

/-! ## The providers -/

/-- `t` with the suffix of the key `key` described as `description`. -/
def describedAs (t : Transient) (key description : String) : Transient :=
  { t with
    groups :=
      t.groups.map fun group =>
        { group with
          suffixes :=
            group.suffixes.map fun suffix =>
              if suffix.key == key then { suffix with description } else suffix } }

/-- The fetch transient `t` computed from `record` ("Computed when it opens",
in the module docs): `u` described as the upstream's remote, when it is on
one. -/
def fetchProvided (record : StatusRecord) (t : Transient := fetchTransient) : Transient :=
  match record.upstream.bind (·.remote) with
  | some remote => describedAs t "u" remote
  | none => t

/-- The pull transient `t` computed from `record`: `u` described as the
upstream's name, when there is one. -/
def pullProvided (record : StatusRecord) (t : Transient := pullTransient) : Transient :=
  match record.upstream with
  | some upstream => describedAs t "u" upstream.name
  | none => t

/-- The push transient `t` computed from `record`: `u` described as the
upstream's name, when there is one. -/
def pushProvided (record : StatusRecord) (t : Transient := pushTransient) : Transient :=
  match record.upstream with
  | some upstream => describedAs t "u" upstream.name
  | none => t

/-- The status record of the workspace of the buffer `call` is in, through
the silent gate (`readOrder?`); none for a buffer with no workspace, or one
whose location cannot run commands. -/
def recordFor? (call : Call) : EditorM (Option StatusRecord) := do
  let .ok order ← readOrder? call | return none
  return some ((← editorState).workspaces.get statusStore (.local order.root))

/-- The provider of the transient `name` whose computed transient is
`provided` of the status record and the declared transient: the declared
transient for a buffer with no workspace; its refresh starts the repository
read for `name`. -/
def recordProvider (name : String) (provided : StatusRecord → Transient → Transient) : Provider :=
  { name
    compute := fun call t => do
      match ← recordFor? call with
      | some record =>
        return { transient := provided record t }
      | none =>
        return { transient := t }
    refresh := startRepositoryRead name }

/-- The fetch transient's provider ("Computed when it opens", in the module
docs). -/
def fetchProvider : Provider :=
  recordProvider fetchTransientName fun record t => fetchProvided record t

/-- The pull transient's provider. -/
def pullProvider : Provider :=
  recordProvider pullTransientName fun record t => pullProvided record t

/-- The push transient's provider. -/
def pushProvider : Provider :=
  recordProvider pushTransientName fun record t => pushProvided record t

/-- `vc-fetch-upstream` ("The commands", in the module docs). -/
def fetchUpstreamCommand (call : Call) : EditorM Unit := do
  let some (order, status) ← remoteGate fetchUpstreamName call | return
  let some upstream :=
    status.upstream | message s!"{fetchUpstreamName}: {order.label} has no upstream"
  let some remote :=
    upstream.remote | message s!"{fetchUpstreamName}: {upstream.name} is not on a remote"
  startRemote fetchUpstreamName
      { read := order, request := .fetch { remote := some remote }, name := "vc-fetch"
        done := s!"fetched {remote}" }

/-- `vc-fetch-elsewhere` ("The commands", in the module docs). -/
def fetchElsewhereCommand (call : Call) : EditorM Unit := do
  let some (order, status) ← remoteGate fetchElsewhereName call | return
  if status.remotes.isEmpty then
    message s!"{fetchElsewhereName}: {order.label} has no remote"
    return
  if let .error refusal←
      prompt "Fetch from: " { command := fetchPickName, arguments := call.arguments } (sources :=
        [.given (.ofTexts fetchElsewhereName "remote" (status.remotes.map (·.name)))]) then
    message s!"{fetchElsewhereName}: {refusal.describe}"

/-- `vc-fetch-pick`, the fetch prompt's continuation: its answer first
("The commands", in the module docs). -/
def fetchPickCommand (call : Call) : EditorM Unit := do
  let .str answer :: _ := call.arguments | return
  let some (order, _) ← remoteGate fetchElsewhereName call | return
  let remote := firstWord answer
  if remote.isEmpty then
    message s!"{fetchElsewhereName}: nothing picked"
    return
  startRemote fetchElsewhereName
      { read := order, request := .fetch { remote := some remote }, name := "vc-fetch"
        done := s!"fetched {remote}" }

/-- `vc-fetch-all` ("The commands", in the module docs). -/
def fetchAllCommand (call : Call) : EditorM Unit := do
  let some (order, _) ← remoteGate fetchAllName call | return
  startRemote fetchAllName
      { read := order, request := .fetch {}, name := "vc-fetch", done := "fetched every remote" }

/-- `vc-pull-upstream` ("The commands", in the module docs). -/
def pullUpstreamCommand (call : Call) : EditorM Unit := do
  let some (order, status) ← remoteGate pullUpstreamName call | return
  let some upstream :=
    status.upstream | message s!"{pullUpstreamName}: {order.label} has no upstream"
  startRemote pullUpstreamName
      { read := order, request := .pull { rebase := Chosen.switchOn call "--rebase" }
        name := "vc-pull", done := s!"pulled {upstream.name}" }

/-- The push spec the switches `call` hands on ask, to `target`. -/
def pushSpecOf (call : Call) (target : Option RemoteBranch) : PushSpec :=
  { target, forceWithLease := Chosen.switchOn call "--force-with-lease"
    setUpstream := Chosen.switchOn call "--set-upstream" }

/-- `vc-push-upstream` ("The commands", in the module docs). -/
def pushUpstreamCommand (call : Call) : EditorM Unit := do
  let some (order, status) ← remoteGate pushUpstreamName call | return
  let some upstream := status.upstream |
    message
        s!"{pushUpstreamName}: {order.label} has no upstream; push elsewhere with --set-upstream"
  let branch := (branchOf status).getD "HEAD"
  startRemote pushUpstreamName
      { read := order, request := .push (pushSpecOf call none), name := "vc-push"
        done := s!"pushed {branch} to {upstream.name}" }

/-- `vc-push-elsewhere` ("The commands", in the module docs). -/
def pushElsewhereCommand (call : Call) : EditorM Unit := do
  let some (order, status) ← remoteGate pushElsewhereName call | return
  if status.remotes.isEmpty then
    message s!"{pushElsewhereName}: {order.label} has no remote"
    return
  if let .error refusal←
      prompt "Push to: " { command := pushPickName, arguments := call.arguments } (sources :=
        [.given
            (.ofTexts pushElsewhereName "branch"
              (pushCandidates status.remotes (branchOf status)))]) then
    message s!"{pushElsewhereName}: {refusal.describe}"

/-- `vc-push-pick`, the push prompt's continuation: its answer, then the
transient's arguments ("The commands", in the module docs). -/
def pushPickCommand (call : Call) : EditorM Unit := do
  let .str answer :: rest := call.arguments | return
  let some (order, status) ← remoteGate pushElsewhereName call | return
  let word := firstWord answer
  if word.isEmpty then
    message s!"{pushElsewhereName}: nothing picked"
    return
  let some target :=
    splitTarget? status.remotes word | message s!"{pushElsewhereName}: {word} names no remote"
  let branch := (branchOf status).getD "HEAD"
  startRemote pushElsewhereName
      { read := order, request := .push (pushSpecOf { call with arguments := rest } (some target))
        name := "vc-push", done := s!"pushed {branch} to {target.remote}/{target.branch}" }

end Editor.VersionControl
