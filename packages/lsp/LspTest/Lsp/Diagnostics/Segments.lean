import Editor.Test.Config
import Lsp.Diagnostics.Segments
import LspTest.Check

/-!
# Model tests: `Lsp/Diagnostics/Segments.lean`

`segmentsChecks`: the mode line's counts and session state, read from the
buffer's values, and none without them. The test driver's root,
`LspTest/Model.lean`, runs them.
-/

namespace LspTest

open Editor
open Editor.Test
open Lsp
open Lsp.Diagnostics

/-- The context of a window on the core kit's buffer holding `locals`. -/
def segmentContext (locals : Array (String × Value)) : ModeLine.Context :=
  loopContext { loopLean with locals }

/-- The checks of the mode line's two segments. -/
def segmentsChecks : List Check :=
  let reported : Reported :=
    { revision := 0
      items :=
        #[{ start := 0, stop := 1, severity := .error, message := "e" },
          { start := 0, stop := 1, severity := .warning, message := "w" },
          { start := 0, stop := 1, severity := .warning, message := "w" },
          { start := 0, stop := 1, severity := .hint, message := "h" }] }
  let status : Session.Status := { language := "lean", root := "/work", state := "checking" }
  [{  name :=
        "diagnostics gives E, W and i with the buffer's counts, each in its mark face, 0 included and hints not counted, and nothing for a buffer with no report"
      run :=
        pure <|
          let fields :=
            diagnosticsSegment.fields (segmentContext #[(Reported.localName, reported.encode)])
          diagnosticsSegment.name == "diagnostics" &&
            fields.map (fun field => (field.text, field.face.name)) ==
              #[("E 1", "diagnostic-mark.error"), ("W 2", "diagnostic-mark.warning"),
                ("i 0", "diagnostic-mark.info")] &&
            (diagnosticsSegment.fields (segmentContext #[])).isEmpty },
    { name :=
        "language-server gives the session's language and state word in mode-line.secondary, no stop reason, and nothing for a buffer with no session"
      run :=
        pure <|
          let stopped :=
            { status with
              state := "stopped", words := some "it exited 1" }
          let fields (status : Session.Status) :=
            (serverSegment.fields (segmentContext #[(Session.Status.localName, status.encode)])).map
              fun field => (field.text, field.face.name)
          serverSegment.name == "language-server" &&
            fields status == #[("lean checking", "mode-line.secondary")] &&
            fields stopped == #[("lean stopped", "mode-line.secondary")] &&
            (serverSegment.fields (segmentContext #[])).isEmpty }]

end LspTest
