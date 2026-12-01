import Editor
open Editor

-- `<PrimaryPress>` bound in the active keymaps to the window command that
-- closes its call's window. A binding of config's holds over every Vim
-- state's, so a click runs it in place of `pointer-set-cursor`.

def setup : SetupM Unit := do
  bindKey "<PrimaryPress>" "window-close"
