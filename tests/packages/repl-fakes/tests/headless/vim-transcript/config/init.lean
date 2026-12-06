import Editor
open Editor

-- `step-lean` releases the next held beat of `fake-lean`'s session 1, through
-- the job the fixture package `repl-fakes` registers (`ReplFakes.stepJob`),
-- so the script streams the turn one step at a time.
def setup : SetupM Unit :=
  command "step-lean" (discard <| startJob "repl-fake-step" [.str "fake-lean", .nat 1])
