import Editor.BeforeScene
import Editor.Extension
import Editor.Key.Notation
import Editor.Package
import Editor.Test.Hosted
import Editor.Vocabulary
import LspTest.Check
import LspTest.Lsp.Lean

/-!
# Model tests: `Lsp/Session.lean`

`setupChecks`: what the package's setup (`Lsp.setup`) registers for the
diagnostics it shows, read as a host installs it (`hostedRegistry`): its
value before the scene, the commands `diagnostic-show` and
`lsp-float-close`, the float's mode filling `quit`, `<Escape>` in normal
state, and the mode line's two segments; and for getting to them: the four
motions to a diagnostic at the vocabulary's point, each exclusive and a
jump, and their keys (`] d`, `[ d`, `] e`, `[ e`) bound as motions, which
the stepped checks cannot type since their stage runs the test scheme
(evil's checks type such keys, `EvilTest.evilContributedChecks`),
`diagnostics-list` with its ex name `diagnostics`, `diagnostics-visit`, and
the list's mode filling `activate` and `refresh`; and for the hover:
`lsp-hover`, and `K` bound to it in normal state; and for completion at
point: the at-point source `lsp` with its trigger `.`, its use in the mode
`code`, the completion source `lsp` and its job `lsp-complete`.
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
        "lsp's setup registers the motions diagnostic-next, -previous, -next-error and -previous-error at the vocabulary's point, each exclusive and a jump, binds ] d, [ d, ] e and [ e to them as motions in no states, with their descriptions, and registers diagnostics-list with the ex name diagnostics, diagnostics-visit, and the mode diagnostics-list filling activate with diagnostics-visit and refresh with diagnostics-list"
      run :=
        let registry := hostedRegistry #[lspSetup]
        let commands := registry.entries.map (·.registration.name)
        let motions :=
          hostedAsked registry do
            return (← Extension.values Vocabulary.Motion).map fun motion =>
                (motion.name, motion.jumps, motion.reach == .exclusive)
        let named :=
          ["diagnostic-next", "diagnostic-previous", "diagnostic-next-error",
            "diagnostic-previous-error"]
        let keys :=
          [("] d", "diagnostic-next", "Next diagnostic"),
            ("[ d", "diagnostic-previous", "Previous diagnostic"),
            ("] e", "diagnostic-next-error", "Next error"),
            ("[ e", "diagnostic-previous-error", "Previous error")]
        let boundTo (keys motion desc : String) : Bool :=
          registry.bindings.any fun entry =>
            entry.binding.motion && entry.binding.command == motion &&
              entry.binding.states.isEmpty &&
              entry.binding.desc == some desc &&
              (Key.parseStrokes keys).toOption == some entry.binding.keys
        saw
          (motions == some (named.toArray.map (·, true, true)) &&
            keys.all (fun (k, m, d) => boundTo k m d) &&
            !named.any commands.contains &&
            commands.contains "diagnostics-list" &&
            commands.contains "diagnostics-visit" &&
            (registry.ex? "diagnostics").map (·.command) == some "diagnostics-list" &&
            (registry.mode? "diagnostics-list").map (·.roles) ==
              some [(Role.activate, "diagnostics-visit"), (Role.refresh, "diagnostics-list")])
          s!"motions {motions}; keys {keys.map fun (k, m, d) => (k, boundTo k m d)}; ex {(registry.ex? "diagnostics").map (·.command)}" },
    { name :=
        "lsp's setup registers lsp-hover and binds K to it in normal state, described Show hover"
      run :=
        let registry := hostedRegistry #[lspSetup]
        let commands := registry.entries.map (·.registration.name)
        let bound :=
          registry.bindings.filter fun entry =>
            (Key.parseStrokes "K").toOption == some entry.binding.keys
        saw
          (commands.contains "lsp-hover" &&
            bound.any fun entry =>
              entry.binding.command == "lsp-hover" && entry.binding.states == ["normal"] &&
                !entry.binding.motion &&
                entry.binding.desc == some "Show hover")
          s!"lsp-hover {commands.contains "lsp-hover"}; K {bound.map fun entry => (entry.binding.command, entry.binding.states, entry.binding.desc)}" },
    { name :=
        "lsp's setup registers the at-point source lsp, asked by itself after `.`, has the mode code ask it, and registers the completion source lsp of the category lsp, answered later by the job lsp-complete and asked again while incomplete, and that job"
      run :=
        let registry := hostedRegistry #[lspSetup]
        let atPoint := registry.atPoint? "lsp"
        let source := registry.source? "lsp"
        let used :=
          registry.atPointUses.any fun use => use.mode == some "code" && use.source == "lsp"
        saw
          (atPoint.map (·.triggers) == some ['.'] && used &&
            source.map (·.category) == some "lsp" &&
            source.bind (·.later) == some { job := "lsp-complete", reask := .whileIncomplete 0 } &&
            (registry.findJob? "lsp-complete").isSome)
          s!"at-point {atPoint.map (·.triggers)}; used {used}; source {source.map (·.category)} {repr (source.bind (·.later))}; job {(registry.findJob? "lsp-complete").isSome}" }]

end LspTest
