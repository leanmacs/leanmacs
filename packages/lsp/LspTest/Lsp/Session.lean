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
state, and the mode line's two segments; and for getting to them: the four
moves to a diagnostic, each bound in normal state to its key (`] d`, `[ d`,
`] e`, `[ e`), which the stepped checks cannot type since their stage runs
the test scheme, `diagnostics-list` with its ex name `diagnostics`,
`diagnostics-visit`, and the list's mode filling `activate` and `refresh`.
The test driver's root, `LspTest/Model.lean`, runs them.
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
          s!"values {values.map (·.name)}; commands {commands}; escape {escape}" },
    { name :=
        "lsp's setup registers diagnostic-next, -previous, -next-error and -previous-error, bound to ] d, [ d, ] e and [ e in normal state, diagnostics-list with the ex name diagnostics, diagnostics-visit, and the mode diagnostics-list filling activate with diagnostics-visit and refresh with diagnostics-list"
      run :=
          let registry := hostedRegistry #[lspSetup]
          let commands := registry.entries.map (·.registration.name)
          let boundTo (keys command : String) : Bool :=
          registry.bindings.any fun entry =>
            entry.binding.command == command && entry.binding.states == ["normal"] &&
              (Key.parseStrokes keys).toOption == some entry.binding.keys
          let keys :=
          [("] d", "diagnostic-next"), ("[ d", "diagnostic-previous"),
              ("] e", "diagnostic-next-error"), ("[ e", "diagnostic-previous-error")]
          let named :=
          ["diagnostic-next", "diagnostic-previous", "diagnostic-next-error",
              "diagnostic-previous-error", "diagnostics-list", "diagnostics-visit"]
          saw
          (named.all commands.contains && keys.all (fun (k, c) => boundTo k c) &&
            (registry.ex? "diagnostics").map (·.command) == some "diagnostics-list" &&
            (registry.mode? "diagnostics-list").map (·.roles) ==
              some [(Role.activate, "diagnostics-visit"), (Role.refresh, "diagnostics-list")])
          s!"commands {commands}; keys {keys.map fun (k, c) => (k, boundTo k c)}; ex {(registry.ex? "diagnostics").map (·.command)}" }]

end LspTest
