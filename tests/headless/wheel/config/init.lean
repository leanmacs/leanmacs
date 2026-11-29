import Editor
open Editor

-- Nothing of config's own: the default layout, a scroll margin of 0, three
-- rows a notch of the wheel, and the Vim scheme that ships, whose tables
-- bind `<WheelDown>` and `<WheelUp>` to evil's `wheel-scroll-down` and
-- `wheel-scroll-up`.

def setup : SetupM Unit := do
  pure ()
