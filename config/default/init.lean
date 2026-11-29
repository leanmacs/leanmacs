-- The default config's root: the one file whose `setup` the editor runs. It
-- is the starter leader map of `Config/Leader.lean`, and a layout with a
-- bottom edge, where the run panel (`SPC r r`) docks. An edge with no window
-- docked takes no room, so until a run the windows are tiled as without it.
--
-- A config is this file, `init.lean`, and the files under `Config/` it
-- imports, each a Lean module: `Config/Leader.lean` is `Config.Leader`. To
-- use the map in a config of your own, copy `Config/Leader.lean` into it,
-- import it as below and call `leaderMap` from your `setup`.

import Editor
import Config.Leader

open Editor

def setup : SetupM Unit := do
  leaderMap
  -- The run panel, `*run*`, docks at this edge, 30 percent of the frame.
  layout (.edge .bottom 30 Layout.default)
