import Editor
open Editor

-- One row a notch of the mouse wheel, in place of the editor's three.

def setup : SetupM Unit :=
  wheelRows 1
