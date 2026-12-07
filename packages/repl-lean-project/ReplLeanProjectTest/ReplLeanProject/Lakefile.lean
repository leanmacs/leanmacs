import Editor.Job.Model
import ReplLeanProject.Lakefile
import ReplLeanProjectTest.Check

/-!
# Tests: `ReplLeanProject/Lakefile.lean`

`lakefileChecks`: where a session's repl runs. The candidates, pure, are
each directory's `lakefile.lean` then its `lakefile.toml`, from the start
up to `/`; and `find`, run on the job port's model over a file model,
answers the nearest lakefile's directory, `lakefile.lean` and
`lakefile.toml` alike, none where there is none, and passes over a
directory named `lakefile.lean`.
-/

namespace ReplLeanProjectTest

open Editor
open ReplLeanProject

/-- The file model holding `directories` and an empty file at each of
`files`. -/
def lakeFiles (directories files : List System.FilePath) : FileModel :=
  let model := directories.foldl FileModel.withDirectory ({} : FileModel)
  files.foldl (fun model path => model.withFile path .empty) model

/-- What `Lakefile.find start` answers over `files`, in words. -/
def foundIn (files : FileModel) (start : System.FilePath) : String :=
  match (JobM.runModel (Lakefile.find start) { files }).1 with
  | .finished (some directory) => directory.toString
  | .finished none => "none"
  | .failed message => s!"failed {message}"
  | .cancelled => "cancelled"

/-- The directories of every model below. -/
def lakeDirectories : List System.FilePath :=
  ["/", "/work", "/work/p", "/work/p/src", "/work/q"]

/-- The checks of finding the nearest lakefile. -/
def lakefileChecks : List Check :=
  [{  name :=
        "the candidates are each directory's lakefile.lean then its lakefile.toml, from the start up to /, nearest first"
      run := do
        let found := Lakefile.candidates "/work/p/src"
        let expected : Array System.FilePath :=
          #["/work/p/src/lakefile.lean", "/work/p/src/lakefile.toml", "/work/p/lakefile.lean",
            "/work/p/lakefile.toml", "/work/lakefile.lean", "/work/lakefile.toml", "/lakefile.lean",
            "/lakefile.toml"]
        saw (found == expected) s!"{found}" },
    { name :=
        "a start with a trailing separator has the candidates of one without, and / has its own two"
      run := do
        let trailing := Lakefile.candidates "/work/p/"
        let root := Lakefile.candidates "/"
        saw
            (trailing == Lakefile.candidates "/work/p" &&
              root == (#["/lakefile.lean", "/lakefile.toml"] : Array System.FilePath))
            s!"{trailing} {root}" },
    { name := "a start that is not absolute has no candidates"
      run := do
        let found := Lakefile.candidates "work/p"
        saw found.isEmpty s!"{found}" },
    { name :=
        "find answers the directory of the nearest lakefile: a lakefile.toml above the start, and the start's own over one further up"
      run := do
        let above := foundIn (lakeFiles lakeDirectories ["/work/p/lakefile.toml"]) "/work/p/src"
        let nearest :=
          foundIn (lakeFiles lakeDirectories ["/work/p/lakefile.lean", "/work/lakefile.toml"])
            "/work/p"
        saw (above == "/work/p" && nearest == "/work/p") s!"{above} {nearest}" },
    { name := "find answers none where no directory up to / holds a lakefile"
      run := do
        let found := foundIn (lakeFiles lakeDirectories ["/work/p/lakefile.toml"]) "/work/q"
        saw (found == "none") found },
    { name := "find passes over a directory named lakefile.lean, as it is refused a stamp"
      run := do
        let found :=
          foundIn
            (lakeFiles (lakeDirectories ++ [("/work/p/src/lakefile.lean" : System.FilePath)])
              ["/work/p/lakefile.toml"])
            "/work/p/src"
        saw (found == "/work/p") found },
    { name := "the refusal for no lakefile names the start's directory"
      run := do
        let words := Lakefile.noLakefile "/work/q"
        saw (words == "no lakefile.lean or lakefile.toml in /work/q or a directory above it")
            words }]

end ReplLeanProjectTest
