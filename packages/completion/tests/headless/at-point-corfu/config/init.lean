import Editor
open Editor

-- A config with an at-point source of its own, triggered by `.`, over
-- members whose candidates carry kinds and annotations. It chooses no
-- display, so a session at point is shown with the default set's, the
-- `completion` package's `corfu`.

def setup : SetupM Unit := do
  defineSource
    (Completion.Source.fixed "members" "member"
      #[{ text := "foldl", kind := some "function", annotation := some "(f : b -> a -> b)" },
        { text := "forM", kind := some "method", annotation := some "m Unit" },
        { text := "fold", kind := some "variable" },
        { text := "first" }])
  defineAtPoint
    { name := "dots", triggers := ['.']
      ask := fun spot =>
        pure (some { start := spot.offset, stop := spot.offset, sources := [.source "members"] }) }
  useAtPoint "dots"
