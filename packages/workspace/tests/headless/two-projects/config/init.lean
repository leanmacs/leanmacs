import Editor
open Editor

-- The keys of the two-project workflow, as the default config binds them
-- (config/default/Config/Leader.lean): the project switch, the project's
-- buffers and every open buffer.

def setup : SetupM Unit := do
  bindKey "<leader> p p" "project-switch" (desc := "Switch project")
  bindKey "<leader> p b" "project-buffer-switch" (desc := "Switch project buffer")
  bindKey "<leader> b b" "switch-buffer" (desc := "Switch buffer")
