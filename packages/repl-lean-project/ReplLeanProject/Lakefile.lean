import Editor.Job

/-!
# Finding the nearest lakefile

Where a session of the backend `lean-project` runs its repl
(docs/design/repl.md, "The Lean project backend"): the directory of the
nearest lakefile from the directory the session is started in, which the
REPL gives as the focused buffer's workspace root, else its file's
directory (`packages/repl/Repl.lean`, `contextFor`).

- **The candidates** (`candidates`, pure) are, for the start and then each
  directory above it up to `/`, nearest first, `<dir>/lakefile.lean` and
  then `<dir>/lakefile.toml`: Lake reads `lakefile.lean` when both are
  there. A start that is not absolute has none, and trailing separators
  are dropped.
- **The lakefile** (`find`) is the first candidate the file service gives a
  stamp (`Process.firstStamped`); a directory named so is refused a stamp,
  so it counts as absent. The answer is its directory, or none.
- **None found** is the start's refusal, in `noLakefile`'s words.

Pinned by `ReplLeanProjectTest.lakefileChecks`.
-/

namespace ReplLeanProject.Lakefile

open Editor

/-- The names of a Lake project's lakefile, in the order Lake reads them. -/
def names : Array String :=
  #["lakefile.lean", "lakefile.toml"]

/-- The directories from `start` up to `/`, nearest first; none for a start
that is not absolute. -/
def directories (start : System.FilePath) : Array System.FilePath :=
  if !start.isAbsolute then #[]
  else
    let parts := start.components.filter (!·.isEmpty)
    ((List.range (parts.length + 1)).reverse.map fun count =>
        System.FilePath.mk ("/" ++ "/".intercalate (parts.take count))).toArray

/-- The file `name` in `directory`. -/
def under (directory : System.FilePath) (name : String) : System.FilePath :=
  if directory.toString == "/" then System.FilePath.mk ("/" ++ name) else directory / name

/-- Every path a lakefile may be at for a session started in `start`, in the
order they are tried (the module docs). -/
def candidates (start : System.FilePath) : Array System.FilePath :=
  (directories start).flatMap fun directory => names.map (under directory)

/-- The directory of the nearest lakefile from `start`, or none. -/
def find (start : System.FilePath) : JobM (Option System.FilePath) := do
  let found ← Process.firstStamped (candidates start)
  return found.bind (·.parent)

/-- Why a session started in `directory` is refused when no lakefile is
found. -/
def noLakefile (directory : String) : String :=
  s!"no lakefile.lean or lakefile.toml in {directory} or a directory above it"

end ReplLeanProject.Lakefile
