import Editor
open Editor

-- A command that sets the scroll margin to two rows, bound to `<F5>`, which
-- the script presses first; otherwise the defaults, as in `config/`.

def setup : SetupM Unit := do
  command "scroll-margin-two" (setScrollMargin 2)
  bindKey "<F5>" "scroll-margin-two"
