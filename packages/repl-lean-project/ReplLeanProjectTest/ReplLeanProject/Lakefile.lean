import Editor.Job.Model
import ReplApi.Backend
import ReplLeanProject.Lakefile
import ReplLeanProjectTest.Check

/-!
# Tests: `ReplLeanProject/Lakefile.lean`

`lakefileChecks`: where a session's repl runs. The candidates, pure, are
repl-api's walk of a marked place (`ReplApi.Place.markerPaths`, whose
order and edges `ReplApiTest.backendChecks` pins) over `lakefile.lean` then
`lakefile.toml`; and `find`, run on the job port's model over a file model,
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
        "the candidates are repl-api's marker paths of a lakefile from the start, lakefile.lean before lakefile.toml, as Lake reads them"
      run := do
        let found := Lakefile.candidates "/work/p/src"
        let walked := ReplApi.Place.markerPaths "/work/p/src" #["lakefile.lean", "lakefile.toml"]
        saw
            (Lakefile.names == #["lakefile.lean", "lakefile.toml"] &&
              found == walked.map System.FilePath.mk)
            s!"{found}" },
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
