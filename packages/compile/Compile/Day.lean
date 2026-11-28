/-!
# The day of a run: `{day}` in a run's command

A run's line may hold the placeholder `{day}` (`dayPlaceholder`), which a
start replaces with the day (`Compile/Run.lean`, "Starting a run"): a
puzzle's solution is run on the input of its day, and the day is in the
name of the file being edited. Pure Lean with no outside world and nothing
of the editor, so it is its own model.

- **The day of a file** (`dayOf?`) is the last run of ASCII digits in its
  name, the final path component only, padded with zeros to at least two
  digits: `Day03.lean` and `Day3.lean` give `03`, `2024Day03.lean` gives
  `03`, `Day123.lean` gives `123`, and `/aoc/2024/Day3.lean` gives `03`, its
  directories' digits ignored. A name with no digit, `Util.lean` or
  `*run*`, gives none, as does the empty name.
- **The substitution** (`substituteDay`) replaces every `{day}` of the
  line with the day. A line with no `{day}` passes unchanged and needs no
  day; one with `{day}` and no day is refused with `noDay`, which names
  the placeholder.

Pinned by `CompileTest.compileDayChecks`.
-/

namespace Editor.Compile

/-- The placeholder a run's line names the day with. -/
def dayPlaceholder : String :=
  "{day}"

/-- What a start says of a line that holds `{day}` when there is no day to
put there. -/
def noDay : String :=
  s!"run: no day for {dayPlaceholder}: the buffer's file name holds no digits and this workspace has no last run"

/-- The last run of ASCII digits in `name`, if it has one. -/
def lastDigits (name : String) : Option String :=
  let (last, current) :=
    name.toList.foldl
      (fun (state : Option String × String) (char : Char) =>
        let (last, current) := state
        if char.isDigit then (last, current.push char)
        else if current.isEmpty then (last, current) else (some current, ""))
      (none, "")
  if current.isEmpty then last else some current

/-- The day of the file `path` ("The day of a file", in the module docs):
the last run of digits in its final component, padded to two digits. -/
def dayOf? (path : String) : Option String :=
  let name := ((path.splitOn "/").getLast?).getD path
  (lastDigits name).map fun digits =>
    if digits.length < 2 then String.ofList (List.replicate (2 - digits.length) '0') ++ digits
    else digits

/-- `line` with every `{day}` replaced with `day` ("The substitution", in
the module docs): unchanged when it holds none, and refused with `noDay`
when it holds one and there is no day. -/
def substituteDay (line : String) (day : Option String) : Except String String :=
  if (line.splitOn dayPlaceholder).length ≤ 1 then .ok line
  else
    match day with
    | some day => .ok (line.replace dayPlaceholder day)
    | none => .error noDay

end Editor.Compile
