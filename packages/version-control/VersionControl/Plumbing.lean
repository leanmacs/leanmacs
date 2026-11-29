import VcApi
import VersionControl.Porcelain

/-!
# Reading git's plumbing

The pure readers of what the git implementation's worktree, branch,
change, remote and upstream runs print (`VersionControl/Git.lean`), beside the reader of
its status (`VersionControl/Porcelain.lean`). Each is tested on
output git printed, checked in as fixtures with the commands that made it
(`VersionControlTest.versionControlParserChecks`).

## The worktree list

`parseWorktrees` reads `git worktree list --porcelain -z`: records of
attributes, each attribute ended by a NUL and each record by one more.
With `-z` git never quotes a path.

| Attribute | Read as |
|---|---|
| `worktree <path>` | Its path, the rest of the attribute, so a space survives; first in every record |
| `branch refs/heads/<name>` | `.branch name` |
| `detached` | `.detached` |
| `bare` | A bare main repository, which is no worktree and is dropped |
| `HEAD <id>`, `locked`, `prunable` and any other | Ignored, as a later git may add some |

- The first record is the main worktree, kept first; the linked ones after
  it are sorted by path. When the main repository is bare, every record
  left is a linked worktree, sorted by path.
- A record with no `worktree` attribute first, or with neither a branch nor
  `detached` nor `bare`, and output that is not UTF-8, are refused.

## The branches

`parseBranches` reads `git for-each-ref --format=%(refname) refs/heads/`:
one full ref name a line, each `refs/heads/` stripped, sorted in byte
order. The full name is read, never `%(refname:short)`, which git
shortens differently when a tag shares the branch's name. A line outside
`refs/heads/` is refused.

## The raw diff

`parseRawDiff` reads `git diff-tree -r -z --no-renames <old> <new>`:
each change a record `:<old mode> <new mode> <old id> <new id> <status>`
and then its path, each ended by a NUL. Renames are off, so every status
is `A`, `M`, `D` or `T` (a type change) with one path. A change whose two
ids are equal changed its mode alone, kept its content, and is dropped.
A record with too few fields, a status that names two paths, a missing
path and output that is not UTF-8 are refused.

## The remotes

`parseRemotes` reads two runs: `git remote`, a remote's name a line, and
`git for-each-ref --format=%(refname) refs/remotes/`, a remote-tracking
ref's full name a line. Each ref is given to the longest remote name it
starts with, then `/`, so a remote whose name holds a `/` takes its own;
the rest is the branch's name, which may hold a `/` too. `refs/remotes/<r>/HEAD`,
which git makes on a fetch, is left out, and a ref of no remote is passed
over. The remotes are sorted in byte order, as git prints them, and each
one's branches too. A line outside `refs/remotes/` and output that is not
UTF-8 are refused.

## The upstream

`parseUpstream` reads `git for-each-ref
--format=%(upstream:remotename)%00%(upstream:remoteref) refs/heads/<b>`:
nothing for a branch with no ref, which is an unborn one (`unborn`); a NUL
alone for a branch with no upstream (`none`); otherwise the remote, `.` for
a local branch, a NUL and the merged ref (`at`). Two lines, a line with one
half or with no NUL, and output that is not UTF-8 are refused.

## The branch's configured upstream

`parseBranchConfig` reads `git config -z --get-regexp
^branch\..*\.(remote|merge)$` for one branch: each entry its key, a line
feed and its value, ended by a NUL. Only the keys `branch.<b>.remote` and
`branch.<b>.merge` of that branch, compared whole, count, so another
branch's keys, one whose name the pattern would also match among them,
are ignored. The remote is the last value, as git reads a single-valued
key, and the merged ref the first, as git takes a branch's upstream; with
either missing there is none. Output that is not UTF-8 is refused.

## The branches with their upstreams

`branchesOf` puts together what `branches`' runs read: the local branches'
names (`parseBranches`), each with its upstream read from the configured
upstreams by `parseBranchConfig` for that branch, `refs/heads/` dropped
from its merged ref, and the remotes (`parseRemotes`). The status's
upstream is read from the same configuration, so the two never disagree. A
configured branch with no ref is no local branch and is passed over.

## The stashes

`parseStashes` reads `git log --walk-reflogs -z --format=%H%x00%gs
refs/stash --`: each stash, newest first, its id, a NUL, its reflog
subject, the message the list shows, and a NUL. The last NUL leaves an
empty field, which is dropped. Text is decoded by the store's escape rule
(`File.decodeBytes`), so a byte that is not UTF-8 is kept as its escape.
An odd count of fields and an empty id are refused.

## The batch

`parseBatch` reads `git cat-file --batch`: for each id fed, `<id> <type>
<size>`, a line feed, exactly `size` bytes and a line feed. The content is
read by its size, so a blob holding a line feed or a NUL is whole. An id
git answers `missing`, an object that is not a blob, a header that cannot
be read and content cut short are refused.
-/

namespace Editor.VersionControl.Plumbing

/-- Reads one worktree record `record`, a list of attributes: its worktree,
`none` for a record that is skipped (a bare main repository), or why it
cannot be read (empty, no `worktree` path first, no branch or
`detached`). -/
def readWorktree (record : List String) : Except String (Option Worktree) := do
  let first :: rest := record | throw "an empty worktree record"
  unless first.startsWith "worktree " do
    throw s!"a worktree record that does not start with its path: {first.quote}"
  let path : System.FilePath := (first.drop "worktree ".length).toString
  if rest.contains "bare" then
    return none
  let branch :=
    rest.findSome? fun field =>
      if field.startsWith "branch " then
        let name := (field.drop "branch ".length).toString
        some
          (if name.startsWith "refs/heads/" then (name.drop "refs/heads/".length).toString
          else name)
      else none
  match branch with
  | some name =>
    return some { path, head := .branch name }
  | none =>
    if rest.contains "detached" then
      return some { path, head := .detached }
    else
      throw s!"a worktree record with no branch: {first.quote}"

/-- The records of `attributes`, split where an empty attribute ends one. -/
def splitRecords (attributes : List String) : List (List String) :=
  let (done, current) :=
    attributes.foldl
      (fun (done, current) field =>
        if field.isEmpty then if current.isEmpty then (done, current) else (done ++ [current], [])
        else (done, current ++ [field]))
      (([] : List (List String)), ([] : List String))
  if current.isEmpty then done else done ++ [current]

/-- `worktrees` sorted by path. -/
def byPath (worktrees : Array Worktree) : Array Worktree :=
  worktrees.qsort fun a b => decide (a.path.toString < b.path.toString)

/-- What `git worktree list --porcelain -z` printed, read ("The worktree
list", in the module docs), or why it cannot be read. -/
def parseWorktrees (bytes : ByteArray) : Except String (Array Worktree) := do
  let some attributes := Porcelain.records bytes | throw "an attribute is not UTF-8"
  match splitRecords attributes with
  | [] =>
    throw "there is no worktree"
  | first :: rest =>
    let linked := byPath ((← rest.mapM readWorktree).filterMap id).toArray
    match ← readWorktree first with
    | some main =>
      return #[main] ++ linked
    | none =>
      return linked

/-- The ref name every branch's full name starts with. -/
def headsPrefix : String :=
  "refs/heads/"

/-- What `git for-each-ref --format=%(refname) refs/heads/` printed, read
("The branches", in the module docs), or why it cannot be read. -/
def parseBranches (bytes : ByteArray) : Except String (Array String) := do
  let some text := String.fromUTF8? bytes | throw "a ref name is not UTF-8"
  let names ←
    ((text.splitOn "\n").filter (!·.isEmpty)).toArray.mapM fun line =>
        if line.startsWith headsPrefix then pure (line.drop headsPrefix.length).toString
        else throw s!"a ref outside {headsPrefix}: {line.quote}"
  return names.qsort fun a b => decide (a < b)

/-- One change `git diff-tree --raw` printed: each side's mode and id, its
status letter and its path. -/
structure RawChange where
  /-- The old side's mode, `000000` where it lacks the path. -/
  oldMode : String
  /-- The new side's mode, `000000` where it lacks the path. -/
  newMode : String
  /-- The old side's object id. -/
  oldId : String
  /-- The new side's object id. -/
  newId : String
  /-- The status letter: `A`, `M`, `D` or `T`. -/
  status : String
  /-- The path, relative to the repository's root. -/
  path : String
  deriving DecidableEq, Repr

/-- The mode of a side that lacks the path. -/
def absentMode : String :=
  "000000"

/-- The mode of a submodule's commit, a gitlink. -/
def gitlinkMode : String :=
  "160000"

/-- Reads the records `records`, a change's fields then its path, into
`changes`, through at most `fuel` records. -/
def readChanges : Nat → List String → Array RawChange → Except String (Array RawChange)
  | 0, _, changes => .ok changes
  | _, [], changes => .ok changes
  | _, [""], changes => .ok changes
  | fuel + 1, record :: rest, changes =>
    match (record.drop 1).toString.splitOn " ", rest with
    | [oldMode, newMode, oldId, newId, status], path :: rest =>
      if !record.startsWith ":" then
        .error s!"a change that does not start with ':': {record.quote}"
      else
        if !["A", "M", "D", "T"].contains status then
          .error s!"a change of status {status.quote}: {record.quote}"
        else
          if path.isEmpty then .error s!"a change with no path: {record.quote}"
          else
            let change := { oldMode, newMode, oldId, newId, status, path }
            readChanges fuel rest (if oldId == newId then changes else changes.push change)
    | _, _ => .error s!"a change that cannot be read: {record.quote}"

/-- What `git diff-tree -r -z --no-renames <old> <new>` printed, read ("The
raw diff", in the module docs), or why it cannot be read. -/
def parseRawDiff (bytes : ByteArray) : Except String (Array RawChange) := do
  let some records := Porcelain.records bytes | throw "a record is not UTF-8"
  readChanges (records.length + 1) records #[]

/-- The offset of the first line feed in `bytes` at or after `start`. -/
def lineEnd (bytes : ByteArray) (start : Nat) : Option Nat :=
  ((List.range (bytes.size - start)).find? fun offset => bytes.get! (start + offset) == 10).map
    (start + ·)

/-- Reads the objects of `bytes` from `start`, through at most `fuel`
objects. -/
def readObjects :
    Nat → ByteArray → Nat → Array (String × ByteArray) → Except String (Array (String × ByteArray))
  | 0, _, _, objects => .ok objects
  | fuel + 1, bytes, start, objects =>
    if start ≥ bytes.size then .ok objects
    else
      match lineEnd bytes start with
      | none => .error "a header with no line feed"
      | some stop =>
        match String.fromUTF8? (bytes.extract start stop) with
        | none => .error "a header that is not UTF-8"
        | some header =>
          match header.splitOn " " with
          | [id, "missing"] => .error s!"{id} is missing"
          | [id, kind, size] =>
            if kind != "blob" then .error s!"{id} is a {kind}, not a blob"
            else
              match size.toNat? with
              | none => .error s!"a header whose size cannot be read: {header.quote}"
              | some size =>
                let begin := stop + 1
                if begin + size + 1 > bytes.size || bytes.get! (begin + size) != 10 then
                  .error s!"{id}'s content is cut short"
                else
                  readObjects fuel bytes (begin + size + 1)
                    (objects.push (id, bytes.extract begin (begin + size)))
          | _ => .error s!"a header that cannot be read: {header.quote}"

/-- What `git cat-file --batch` printed, read as each object's id and its
bytes ("The batch", in the module docs), or why it cannot be read. -/
def parseBatch (bytes : ByteArray) : Except String (Array (String × ByteArray)) :=
  readObjects (bytes.size + 1) bytes 0 #[]

/-- The ref name every remote-tracking branch's full name starts with. -/
def remotesPrefix : String :=
  "refs/remotes/"

/-- What `git remote` and `git for-each-ref --format=%(refname)
refs/remotes/` printed, read ("The remotes", in the module docs), or why it
cannot be read. -/
def parseRemotes (names refs : ByteArray) : Except String (Array Remote) := do
  let some names := String.fromUTF8? names | throw "a remote's name is not UTF-8"
  let some refs := String.fromUTF8? refs | throw "a ref name is not UTF-8"
  let names := ((names.splitOn "\n").filter (!·.isEmpty)).toArray.qsort fun a b => decide (a < b)
  let tracked ←
    ((refs.splitOn "\n").filter (!·.isEmpty)).toArray.mapM fun line =>
        if line.startsWith remotesPrefix then pure (line.drop remotesPrefix.length).toString
        else throw s!"a ref outside {remotesPrefix}: {line.quote}"
  let ownerOf (ref : String) : Option String :=
    (names.filter fun name => ref.startsWith (name ++ "/")).foldl
      (fun (best : Option String) name =>
        match best with
        | some kept => if name.length > kept.length then some name else some kept
        | none => some name)
      none
  return names.map fun name =>
      { name
        branches :=
          (tracked.filterMap fun ref =>
                if ownerOf ref == some name then
                  let branch := (ref.drop (name.length + 1)).toString
                  if branch == "HEAD" then none else some branch
                else none).qsort
            fun a b => decide (a < b) }

/-- A branch's upstream, as `git for-each-ref
--format=%(upstream:remotename)%00%(upstream:remoteref) refs/heads/<b>`
prints it. -/
inductive BranchUpstream where
  /-- The branch has no commit: git printed nothing, for it has no ref. -/
  | unborn
  /-- The branch has no upstream. -/
  | none
  /-- The upstream is the ref `ref` of the remote `remote`, `.` for a local
  branch. -/
  | at (remote ref : String)
  deriving DecidableEq, Repr

/-- What `git for-each-ref
--format=%(upstream:remotename)%00%(upstream:remoteref) refs/heads/<b>`
printed, read ("The upstream", in the module docs), or why it cannot be
read. -/
def parseUpstream (bytes : ByteArray) : Except String BranchUpstream := do
  let some text := String.fromUTF8? bytes | throw "an upstream is not UTF-8"
  match (text.splitOn "\n").filter (!·.isEmpty) with
  | [] =>
    return .unborn
  | [line] =>
    match line.splitOn "\x00" with
    | ["", ""] =>
      return .none
    | [remote, ref] =>
      if remote.isEmpty || ref.isEmpty then
        throw s!"an upstream with one half: {line.quote}"
      else
        return .at remote ref
    | _ =>
      throw s!"an upstream that is not two NUL-separated fields: {line.quote}"
  | _ =>
    throw s!"an upstream of more than one line: {text.quote}"

/-- What `git config -z --get-regexp ^branch\..*\.(remote|merge)$` printed,
read for the local branch `branch` ("The branch's configured upstream", in
the module docs): its remote and merged ref, when both keys are set, or why
it cannot be read. -/
def parseBranchConfig (branch : String) (bytes : ByteArray) :
    Except String (Option (String × String)) := do
  let some text := String.fromUTF8? bytes | throw "a branch's configuration is not UTF-8"
  let entries :=
    ((text.splitOn "\x00").filter (!·.isEmpty)).filterMap fun entry =>
      match entry.splitOn "\n" with
      | key :: value => some (key, "\n".intercalate value)
      | [] => none
  let remote := (entries.filter (·.1 == s!"branch.{branch}.remote")).getLast?.map (·.2)
  let merge := (entries.find? (·.1 == s!"branch.{branch}.merge")).map (·.2)
  return do
    let remote ← remote
    let merge ← merge
    pure (remote, merge)

/-- The branches ("The branches with their upstreams", in the module docs):
each of `names` with its upstream as `config`, what `git config -z
--get-regexp ^branch\..*\.(remote|merge)$` printed, holds it, and
`remotes`; or why the configuration cannot be read. -/
def branchesOf (names : Array String) (config : ByteArray) (remotes : Array Remote) :
    Except String Branches := do
  let locals ←
    names.mapM fun name => do
        let upstream :=
          (← parseBranchConfig name config).map fun (remote, merge) =>
            { remote
              branch :=
                if merge.startsWith headsPrefix then (merge.drop headsPrefix.length).toString
                else merge }
        return ({ name, upstream } : LocalBranch)
  return { locals, remotes }

/-- What `git log --walk-reflogs -z --format=%H%x00%gs refs/stash --`
printed, read ("The stashes", in the module docs), or why it cannot be
read. -/
def parseStashes (bytes : ByteArray) : Except String (Array Stash) := do
  let fields := (File.decodeBytes bytes).splitOn "\x00"
  let fields := if fields.getLast? == some "" then fields.dropLast else fields
  let rec pairs : List String → Except String (List Stash)
    | [] => pure []
    | [id] => throw s!"a stash with no message: {id.quote}"
    | id :: message :: rest => do
      if id.isEmpty then
        throw s!"a stash with no id: {message.quote}"
      return { id, message } :: (← pairs rest)
  return (← pairs fields).toArray

end Editor.VersionControl.Plumbing
