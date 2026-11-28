import Editor.ModeLine
import Lsp.Diagnostics
import Lsp.Reported
import Lsp.Session.Locals

/-!
# The mode line's diagnostics and session state

The two segments the package `lsp` contributes to the mode line as data
(`docs/design/language-servers.md`, "Diagnostics shown, as built"), each a
pure function of the window's `ModeLine.Context`, reading the buffer's
values as version control's `review` segment reads its record. The core's
default order lists both, on the right after the pending keys
(`ModeLine.Order.standard`, `Editor/ModeLine.lean`).

- **`diagnostics`** (`diagnosticsSegment`): in a buffer with a report
  (`lsp-diagnostics`), three fields, `E <n>`, `W <n>` and `i <n>`, the
  errors, warnings and information reported (`counts`), each in its mark
  face, shown at 0 too so the row keeps its shape; hints are not counted.
  None in a buffer with no report.
- **`language-server`** (`serverSegment`): in a buffer with a session's
  status (`lsp-session`), one field, `<language> <state>` (`lean
  checking`), in `mode-line.secondary`. The state is the status's word:
  `starting`, `checking`, `checked` or `stopped`. Why a session stopped is
  said in the echo area, not here. None in a buffer with no session.

Pinned by `LspTest.segmentsChecks`.
-/

namespace Lsp.Diagnostics

open Editor

/-- The value called `name` of the buffer `context` describes. -/
def localOf (context : ModeLine.Context) (name : String) : Option Value :=
  (context.buffer.locals.find? (·.1 == name)).map (·.2)

/-- The fields of `diagnostics` for `context` (the module docs). -/
def diagnosticsFields (context : ModeLine.Context) : Array StatusField :=
  match (localOf context Reported.localName).bind Reported.decode with
  | some reported =>
    let (errors, warnings, information) := counts reported
    #[ModeLine.field s!"E {errors}" (Severity.markFace .error),
      ModeLine.field s!"W {warnings}" (Severity.markFace .warning),
      ModeLine.field s!"i {information}" (Severity.markFace .information)]
  | none => #[]

/-- The fields of `language-server` for `context` (the module docs). -/
def serverFields (context : ModeLine.Context) : Array StatusField :=
  match (localOf context Session.Status.localName).bind Session.Status.decode with
  | some status => #[ModeLine.field s!"{status.language} {status.state}" ModeLine.secondaryFace]
  | none => #[]

/-- The segment `diagnostics`. -/
def diagnosticsSegment : Segment :=
  { name := segmentName, fields := diagnosticsFields }

/-- The segment `language-server`. -/
def serverSegment : Segment :=
  { name := serverSegmentName, fields := serverFields }

end Lsp.Diagnostics
