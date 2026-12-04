-- A config for the kill commands' fixtures: the command `kills-shown`, which
-- says the kill ring in the echo area, newest entry first, each its label
-- and its text quoted, joined with ` | `; `no kills` on an empty ring. A
-- script runs it only after the keys it shows, since it is itself the last
-- command once it has run.
import Editor

open Editor

def setup : SetupM Unit :=
  command "kills-shown" do
    let entries := (← editorState).kills.entries
    message <|
      if entries.isEmpty then "no kills"
      else " | ".intercalate (entries.toList.map fun entry => s!"{entry.made} {entry.text.quote}")
