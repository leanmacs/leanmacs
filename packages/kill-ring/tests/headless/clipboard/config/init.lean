-- A config for the kill commands' clipboard fixtures: `kills-shown`, as in
-- `../kills/config/init.lean`, which says the kill ring in the echo area,
-- newest entry first, each its label and its text quoted, joined with
-- ` | `, `no kills` on an empty ring; `clipboard-shown`, which reads the
-- clipboard with no note and says `clipboard "<text quoted>"`,
-- `clipboard holds no text` or `no clipboard`; and `clipboard-elsewhere`,
-- which writes `copied elsewhere` to the clipboard with no note, standing in
-- for another program. A script runs a command only after the keys it
-- shows, since it is itself the last command once it has run.
import Editor

open Editor

def setup : SetupM Unit := do
  command "kills-shown" do
    let entries := (← editorState).kills.entries
    message <|
      if entries.isEmpty then "no kills"
      else " | ".intercalate (entries.toList.map fun entry => s!"{entry.made} {entry.text.quote}")
  command "clipboard-shown" do
    match ← Clipboard.read with
    | .ok (some text) => message s!"clipboard {text.quote}"
    | .ok none => message "clipboard holds no text"
    | .error .unavailable => message "no clipboard"
  command "clipboard-elsewhere" do
    discard <| Clipboard.write "copied elsewhere"
