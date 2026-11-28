import Editor.BeforeScene
import Editor.Key.Notation
import Editor.Package
import Editor.Test.Hosted
import LspTest.Check
import LspTest.Lsp.Lean

/-!
# Model tests: `Lsp/Session.lean`

`setupChecks`: what the package's setup (`Lsp.setup`) registers for the
diagnostics it shows, read as a host installs it (`hostedRegistry`): its
value before the scene, the commands `diagnostic-show` and
`lsp-float-close`, the float's mode filling `quit`, `<Escape>` in normal
state, and the mode line's two segments. The test driver's root,
`LspTest/Model.lean`, runs them.
-/

namespace LspTest

open Editor
open Editor.Test

/-- The checks of what the setup registers for the diagnostics shown. -/
def setupChecks : List Check :=
  [{  name :=
        "lsp's setup registers its value before the scene, diagnostic-show, lsp-float-close, the float's mode filling quit with it, <Escape> in normal state to it, and the segments diagnostics and language-server"
      run :=
          let registry := hostedRegistry #[lspSetup]
          let values := BeforeScene.registered registry.extensionsAt
          let commands := registry.entries.map (·.registration.name)
          let escape :=
          registry.bindings.any fun entry =>
            entry.binding.command == Lsp.Float.closeName && entry.binding.states == ["normal"] &&
              (Key.parseStrokes "<Escape>").toOption == some entry.binding.keys
          saw
          (values.map (·.name) == #["lsp"] && commands.contains "diagnostic-show" &&
            commands.contains "lsp-float-close" &&
            (registry.mode? "lsp-float").map (·.roles) == some [(Role.quit, "lsp-float-close")] &&
            escape &&
            (registry.segment? "diagnostics").isSome &&
            (registry.segment? "language-server").isSome)
          s!"values {values.map (·.name)}; commands {commands}; escape {escape}" }]

end LspTest
