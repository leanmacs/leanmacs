import Editor.Highlight
import Editor.Mode
import Editor.SyntaxTree.Model
import Editor.Test.Keys
import Editor.Test.Models
import FilesApi
import Repl.Compiled
import Repl.Send
import ReplTest.Check
import ReplTest.Support.Vim

/-!
# Model tests: `Repl/Send.lean`

`sendModeChecks`: the minor mode `repl-source` and what the package
registers for the send commands, pure. The mode's localleader suffixes are
`r`, `l` and `d`, to `repl-send-region`, `repl-send-line` and
`repl-send-declaration`, each described, and under the Vim scheme's name
each after the localleader yields its command with nothing pending; the
package registers the three commands, their ex names, the job
`repl-route`, the mode and its hook at `files-api`'s `FilesApi.Opened`.
The declaration at point (`Declaration.at`), on the editor's models over a
text of the syntax model's JSON grammar whose text objects query captures
each object of an array as `declaration.outer`: a head on a top-level
object's first byte, inside the object nested in it and on its last byte
answers exactly that object's text, and a head on the comma between two
objects, or in a text with no tree, answers none. The test driver's root, `ReplTest/Model.lean`, runs them.
-/

namespace ReplTest

open Editor
open Editor.Test

/-- The localleader suffixes of the mode `repl-source`, each with its
command. -/
def sendSuffixes : List (String × String) :=
  [("r", Repl.Send.regionName), ("l", Repl.Send.lineName), ("d", Repl.Send.declarationName)]

/-- The text the declaration checks ask of: a JSON array of three objects,
the second holding an array of two. -/
private def objectsText : String :=
  "[{\"a\": 1},\n {\"b\": [{\"c\": 2}, {\"d\": 3}]},\n {\"e\": 4}]\n"

/-- The second top-level object of `objectsText`. -/
private def secondObject : String :=
  "{\"b\": [{\"c\": 2}, {\"d\": 3}]}"

/-- Where `secondObject` starts in `objectsText`. -/
private def secondStart : Nat :=
  ((objectsText.splitOn secondObject).headD "").utf8ByteSize

/-- What `Declaration.at` answers at each of `heads` of `objectsText`, on the
editor's models, entered with the syntax model's JSON grammar and the text
objects query `(array (object) @declaration.outer)` when `parsed`, and with
no tree otherwise; none when the run was refused. -/
private def declarationsAt (heads : List Nat) (parsed : Bool := true) :
    Option (List (Option String)) :=
  let asked : EditorM (List (Option String)) := do
    let text ← createText objectsText
    if parsed then
      Highlight.enter "json-objects" text
          { grammar := "json", highlights := some SyntaxTreeModel.highlights
            textObjects := some "(array (object) @declaration.outer)" }
    heads.mapM (Repl.Send.Declaration.at text)
  match asked.runModel editorModel with
  | (.ok answered, _) => some answered
  | (.error _, _) => none

/-- The checks of the mode `repl-source` and the send commands'
registrations. -/
def sendModeChecks : List Check :=
  [{  name :=
        "repl-mode phase 10: the mode repl-source's localleader suffixes are r, l and d, to the region, the line and the declaration, each described"
      run := do
        saw
            (Repl.Send.mode.locals == sendSuffixes &&
              Repl.Send.mode.localDescs.map (·.1) == sendSuffixes.map (·.1) &&
              Repl.Send.mode.localDescs.all (!·.2.isEmpty) &&
              Repl.package.registered.modes.any (·.name == Repl.Send.modeName))
            s!"{Repl.Send.mode.locals}" },
    { name :=
        "repl-mode phase 10: under the Vim scheme's name, each localleader suffix of repl-source yields its send command and leaves nothing pending"
      run := do
        match sourceDriver vimNamed with
        | none =>
          saw false "no driver"
        | some driver =>
          let yielded :=
            sendSuffixes.map fun (suffix, command) =>
              (command, yieldedIn.yieldedOf driver (vimNamed.leaders.localLeader ++ keys suffix))
          saw
              (yielded.all fun (command, yields, pending) =>
                yields.getLast? == some (some (invoke command)) && yields.dropLast.all (·.isNone) &&
                  pending.isEmpty)
              s!"{repr yielded}" },
    { name :=
        "repl-mode phase 10: the package registers repl-send-region, repl-send-line and repl-send-declaration with their ex names, the job repl-route and the hook repl-source at FilesApi.Opened"
      run := do
        let registered := Repl.package.registered
        let commands := registered.commands.map (·.name)
        let ex := registered.ex.map (·.name)
        let hooks :=
          registered.extensions.filterMap fun (key, value) =>
            if key == TypeName.typeName FilesApi.Opened then value.get? FilesApi.Opened else none
        saw
            (sendSuffixes.all
                (fun (_, command) => commands.contains command && ex.contains command) &&
              registered.jobs.any (·.name == Repl.Send.routeJob) &&
              hooks.map (·.name) == #[Repl.Send.modeName])
            s!"{commands}, {ex}, {hooks.map (·.name)}" },
    { name :=
        "repl-mode phase 10 criterion 2: the declaration at a head on a top-level object's first byte, inside the object nested in it and on its last byte is exactly that object, and at the comma between two objects, or in a text with no tree, there is none"
      run := do
        let nested := secondStart + ((secondObject.splitOn "{\"c\"").headD "").utf8ByteSize
        let last := secondStart + secondObject.utf8ByteSize - 1
        let inside := declarationsAt [secondStart, nested, last]
        let comma := declarationsAt [secondStart - 3]
        let plain := declarationsAt [secondStart] (parsed := false)
        saw
            (inside == some [some secondObject, some secondObject, some secondObject] &&
              comma == some [none] &&
              plain == some [none])
            s!"{inside}, {comma}, {plain}" }]

end ReplTest
