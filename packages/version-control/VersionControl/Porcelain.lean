import VcApi

/-!
# Reading git's porcelain status

`parseStatus` reads what `git -c status.renames=true -c diff.renames=true
status --porcelain=v2 -z --branch --untracked-files=all --find-renames`
prints (`VersionControl/Git.lean`) as a `Printed`: the `Status`, and the
upstream git names, which a status takes once the git implementation has
read the branch's configured remote and branch (`Printed.withConfig`), as
git's status prints neither. It is pure, and
tested on output git printed, checked in as fixtures
(`VersionControlTest.versionControlParserChecks`).

## The records

The output is records, each ended by a NUL; a trailing empty record is
allowed. Each record is UTF-8, or the whole output is refused.

| Record | Fields | Meaning |
|---|---|---|
| `# branch.head <name>` | | `.branch name` |
| `# branch.head (detached)` | | `.detached` |
| `# branch.upstream <name>` | | the upstream, named `name` (`Tracking`) |
| `# branch.ab +<ahead> -<behind>` | | how `HEAD` stands against the upstream (`Divergence`); git prints it only when the upstream's commit is there and `HEAD` is born |
| any other `# ...` header | | ignored |
| `1 XY sub mH mI mW hH hI path` | 7 fields after the kind, then the path | a change; the path is the rest of the record, so spaces survive |
| `2 XY sub mH mI mW hH hI Xscore path` | 8 fields after the kind, then the path | a rename; the next record is its origin. `R.` and the like are a staged rename; `.R` is a rename in the working tree; copies (`C`) are pinned off by the command line, and refused |
| `u XY sub m1 m2 m3 mW h1 h2 h3 path` | 9 fields after the kind, then the path | a conflict |
| `? path` | | untracked |

- In `1` and `2` records, each of `X` (staged) and `Y` (unstaged) maps
  `.` to no change, `M` and `T` to `modified`, `A` to `added` and `D` to
  `deleted`.
- **A rename in the working tree** (`.R`) is git pairing a file deleted
  from the working tree with a file added with intent to add (`git add
  -N`) holding its content. It is not a state of its own: it reads as git
  prints it with renames off, the origin an unstaged deletion and the path
  an unstaged addition. When the origin has a record of its own, a staged
  change, the two join into one file, staged and unstaged.
- In a `u` record, `XY` names the conflict: `UU`, `AA`, `DD`, `AU`, `UA`,
  `DU` and `UD`.
- An unknown kind, an unknown `XY`, a rename with no origin after it, a
  record with too few fields or an empty path, a `branch.ab` that is not
  two counts, and output with no `branch.head` header are refused, with the
  record quoted.
- The files are sorted as a status holds them (`VersionControl.sorted`):
  git lists conflicts and untracked files after the other changes.
-/

namespace Editor.VersionControl.Porcelain

/-- A change as `X` or `Y` of a `1` or `2` record says it: `none` for `.`,
and nothing for a letter it is not. -/
def change? : Char → Option (Option Change)
  | '.' => some none
  | 'M' => some (some .modified)
  | 'T' => some (some .modified)
  | 'A' => some (some .added)
  | 'D' => some (some .deleted)
  | _ => none

/-- A conflict as the `XY` of a `u` record says it. -/
def conflict? : String → Option Conflict
  | "UU" => some .bothModified
  | "AA" => some .bothAdded
  | "DD" => some .bothDeleted
  | "AU" => some .addedByUs
  | "UA" => some .addedByThem
  | "DU" => some .deletedByUs
  | "UD" => some .deletedByThem
  | _ => none

/-- The first `count` space-separated fields of `text` and the rest after
them, each field ended by one space; `none` when there are fewer, or when
the rest is empty. -/
def fields (count : Nat) (text : String) : Option (List String × String) :=
  let parts := text.splitOn " "
  if parts.length ≤ count then none
  else
    let rest := " ".intercalate (parts.drop count)
    if rest.isEmpty then none else some (parts.take count, rest)

/-- What a record that cannot be read is refused with: `why`, and the record
quoted. -/
def refused {α : Type} (why : String) (record : String) : Except String α :=
  .error s!"{why}: {record.quote}"

/-- The headers read so far: what is checked out, its upstream's name and
how `HEAD` stands against it. -/
structure Headers where
  /-- What is checked out, once `branch.head` is read. -/
  head : Option Head := none
  /-- The upstream's name, once `branch.upstream` is read. -/
  upstream : Option String := none
  /-- The counts of `branch.ab`, once it is read. -/
  divergence : Option Divergence := none

/-- The counts of a `branch.ab` header's value, `+<ahead> -<behind>`; none
when it is not two counts. -/
def divergence? (value : String) : Option Divergence :=
  match value.splitOn " " with
  | [ahead, behind] =>
    if ahead.startsWith "+" && behind.startsWith "-" then do
      let ahead ← (ahead.drop 1).toString.toNat?
      let behind ← (behind.drop 1).toString.toNat?
      return { ahead, behind }
    else none
  | _ => none

/-- Reads the records `records` into `headers` and `files`, through at most
`fuel` records. -/
def readRecords :
    Nat → List String → Headers → Array FileStatus → Except String (Headers × Array FileStatus)
  | 0, _, headers, files => .ok (headers, files)
  | _, [], headers, files => .ok (headers, files)
  | fuel + 1, record :: rest, headers, files =>
    if record.isEmpty then
      if rest.isEmpty then .ok (headers, files) else refused "an empty record" record
    else
      if record.startsWith "# " then
        let header := (record.drop 2).toString
        if header.startsWith "branch.head " then
          let name := (header.drop "branch.head ".length).toString
          let head := if name == "(detached)" then Head.detached else .branch name
          readRecords fuel rest { headers with head := some head } files
        else
          if header.startsWith "branch.upstream " then
            let name := (header.drop "branch.upstream ".length).toString
            readRecords fuel rest { headers with upstream := some name } files
          else
            if header.startsWith "branch.ab " then
              match divergence? (header.drop "branch.ab ".length).toString with
              | some divergence => readRecords fuel rest { headers with divergence } files
              | none => refused "a branch.ab header that is not two counts" record
            else readRecords fuel rest headers files
      else
        if record.startsWith "1 " then
          match fields 7 (record.drop 2).toString with
          | some (xy :: _, path) =>
            match xy.toList with
            | [x, y] =>
              match change? x, change? y with
              | some none, some none => refused "a change record that changes nothing" record
              | some staged, some unstaged =>
                readRecords fuel rest headers
                  (files.push { path, state := .changed staged unstaged })
              | _, _ => refused "a change record with an unknown XY" record
            | _ => refused "a change record with an unknown XY" record
          | _ => refused "a change record with too few fields" record
        else
          if record.startsWith "2 " then
            match fields 8 (record.drop 2).toString with
            | some (xy :: _, path) =>
              match xy.toList with
              | ['.', 'R'] =>
                match rest with
                | origin :: rest =>
                  if origin.isEmpty then refused "a rename record with no origin" record
                  else
                    readRecords fuel rest headers
                      ((files.push { path := origin, state := .changed none (some .deleted) }).push
                        { path, state := .changed none (some .added) })
                | [] => refused "a rename record with no origin" record
              | ['R', y] =>
                match change? y, rest with
                | some unstaged, origin :: rest =>
                  if origin.isEmpty then refused "a rename record with no origin" record
                  else
                    readRecords fuel rest headers
                      (files.push { path, state := .renamed origin unstaged })
                | some _, [] => refused "a rename record with no origin" record
                | none, _ => refused "a rename record with an unknown XY" record
              | ['C', _] => refused "a copy record, though the command line pins copies off" record
              | _ => refused "a rename record with an unknown XY" record
            | _ => refused "a rename record with too few fields" record
          else
            if record.startsWith "u " then
              match fields 9 (record.drop 2).toString with
              | some (xy :: _, path) =>
                match conflict? xy with
                | some how =>
                  readRecords fuel rest headers (files.push { path, state := .conflicted how })
                | none => refused "a conflict record with an unknown XY" record
              | _ => refused "a conflict record with too few fields" record
            else
              if record.startsWith "? " then
                let path := (record.drop 2).toString
                if path.isEmpty then refused "an untracked record with no path" record
                else readRecords fuel rest headers (files.push { path, state := .untracked })
              else refused "a record of an unknown kind" record

/-- The records of `bytes`: split on NUL, each decoded as UTF-8; `none` when
one is not UTF-8. -/
def records (bytes : ByteArray) : Option (List String) :=
  let (pieces, start) :=
    (List.range bytes.size).foldl (init := ((#[] : Array ByteArray), 0)) fun (pieces, start) at_ =>
      if bytes.get! at_ == 0 then (pieces.push (bytes.extract start at_), at_ + 1)
      else (pieces, start)
  let pieces := pieces.push (bytes.extract start bytes.size)
  pieces.toList.mapM String.fromUTF8?

/-- `files`, sorted, with two changes of one path joined into one, the
staged change of either and the unstaged change of either: a rename in the
working tree's origin and the origin's own record ("A rename in the working
tree", in the module docs). -/
def joined (files : Array FileStatus) : Array FileStatus :=
  (sorted files).foldl
    (fun (kept : Array FileStatus) file =>
      match kept.back?, file.state with
      | some last, .changed staged unstaged =>
        match last.state with
        | .changed lastStaged lastUnstaged =>
          if last.path == file.path then
            kept.pop.push
              { file with state := .changed (lastStaged <|> staged) (lastUnstaged <|> unstaged) }
          else kept.push file
        | _ => kept.push file
      | _, _ => kept.push file)
    #[]

/-- The upstream git's status names: its name and how `HEAD` stands against
it, not its remote or branch, which git's status does not print. -/
structure Tracking where
  /-- Its name as git names it. -/
  name : String
  /-- The counts of `branch.ab`, if git printed them. -/
  divergence : Option Divergence := none
  deriving DecidableEq, Repr

/-- What git's status printed: the status, with no upstream, and the
upstream it names, if any. -/
structure Printed where
  /-- What is checked out and the files, its upstream none. -/
  status : Status
  /-- The upstream git named. -/
  tracking : Option Tracking := none
  deriving DecidableEq, Repr

/-- The status `printed` is, its upstream named by git and carrying the
checked-out branch's configured remote and merged ref, as
`Plumbing.parseBranchConfig` reads them (`configured`): a remote of `.` is a
local branch's, so none, and the merged ref is named less `refs/heads/`.
An upstream git names whose configuration is not both set cannot be read. -/
def Printed.withConfig (printed : Printed) (configured : Option (String × String)) :
    Except String Status :=
  match printed.tracking, configured with
  | none, _ => .ok printed.status
  | some tracking, some (remote, merge) =>
    .ok
      { printed.status with
        upstream :=
          some
            { name := tracking.name, remote := if remote == "." then none else some remote
              branch :=
                if merge.startsWith "refs/heads/" then (merge.drop "refs/heads/".length).toString
                else merge
              divergence := tracking.divergence } }
  | some tracking, none =>
    .error
      s!"git names the upstream {tracking.name.quote}, but its branch's remote and merge are not both configured"

/-- What `git -c status.renames=true -c diff.renames=true status
--porcelain=v2 -z --branch --untracked-files=all --find-renames` printed,
read ("The records", in the module docs), or why it cannot be read. -/
def parseStatus (bytes : ByteArray) : Except String Printed := do
  let some records := records bytes | throw "a record is not UTF-8"
  let (headers, files) ← readRecords (records.length + 1) records {} #[]
  let some head := headers.head | throw "there is no branch.head header"
  return {
      status := { head, files := joined files }
      tracking := headers.upstream.map fun name => { name, divergence := headers.divergence } }

end Editor.VersionControl.Porcelain
