import BuffersApi
import BuffersApiTest.Check
import BuffersApiTest.Contract
import BuffersApiTest.Fake
import Editor.Extension
import Editor.Test.Models
import Editor.Test.States

/-!
# Model tests: `BuffersApi.lean`

`buffersApiChecks`: the interface library `buffers-api`'s names, its fake
held to its contract, and the contract biting on implementations that
leave something out or close without the hook; and which buffers count
as open (`BuffersApi.counts`, `BuffersApi.isLast`), on states built here.
The test driver's root,
`BuffersApiTest/Model.lean`, runs them; its module doc says what each shows.
-/

namespace BuffersApiTest

open Editor
open Editor.Test

/-- Whether every check of `buffers-api`'s contract over `package` holds. -/
def buffersKeeps (package : Package) : Bool :=
  (BuffersApiTest.contractChecks package).all (·.2)

/-- The checks of `buffers-api` that do not hold over `package`. -/
def buffersFailing (package : Package) : List String :=
  ((BuffersApiTest.contractChecks package).filter (!·.2)).map (·.1)

/-- A package of the buffer commands' name that registers the fake's commands
and a `Buffers` value whose `close` removes the buffer, every window that
shows it showing the buffer 0 first, and runs no hook. -/
def hooklessBuffers : Package :=
  let close (id : BufferId) : EditorM Unit := do
    let state ← editorState
    for view in state.frame.everyWindow do
      if (state.window? view).any (·.buffer == id) then
        discard <| view.show ⟨0⟩
    discard <| id.remove
  { name := BuffersApi.implementationName
    setup := do
      commandWith BuffersApi.switchName fun _ => pure ()
      commandWith BuffersApi.listName fun _ => pure ()
      commandWith BuffersApi.closeName fun call => close call.target.window.buffer
      Extension.add ({ name := BuffersApi.implementationName, close } : BuffersApi.Buffers) }

/-- `state` with a buffer `name` over a text of its own, holding the file
at `path` when one is given, and no window on it. -/
def withBuffer (name : String) (path : Option System.FilePath) (state : EditorState) :
    TextM EditorState := do
  let text ← createText name
  let history ← UndoTree.over text
  let file := path.map fun path => ({ path, stamp := some noteStamp } : Buffer.File)
  return { state with buffers := state.buffers.push (some { name, text, history, file }) }

/-- The initial state at 640 by 480, its scratch buffer 0, with the buffers
of `added` after it, in order: each a name and, for a buffer of a file, its
path. -/
def bufferState (added : List (String × Option System.FilePath)) : Option EditorState :=
  onTextModel do
    let mut state ← EditorState.initial ⟨640, 480⟩
    for (name, path) in added do
      state ← withBuffer name path state
    return state

/-- The checks of which buffers count as open (`BuffersApi.counts`,
`BuffersApi.isLast`), on states built here: the scratch buffer is 0 and the
buffers added follow it. -/
def countingChecks : List Check :=
  let note : Option System.FilePath := some "/files/note.txt"
  let crlf : Option System.FilePath := some "/files/crlf.txt"
  [{  name :=
        "the initial state's scratch buffer, alone, is the last: it does not count, and no other buffer does"
      run :=
        pure <|
          (bufferState []).any fun state =>
            BuffersApi.isLast state ⟨0⟩ && !BuffersApi.counts state ⟨0⟩ },
    { name :=
        "with a file's buffer open beside the scratch, the file's buffer counts and is the last, and the scratch is not"
      run :=
        pure <|
          (bufferState [("note.txt", note)]).any fun state =>
            BuffersApi.counts state ⟨1⟩ && BuffersApi.isLast state ⟨1⟩ &&
              !BuffersApi.isLast state ⟨0⟩ },
    { name := "with two files' buffers open, neither is the last"
      run :=
        pure <|
          (bufferState [("note.txt", note), ("crlf.txt", crlf)]).any fun state =>
            !BuffersApi.isLast state ⟨1⟩ && !BuffersApi.isLast state ⟨2⟩ &&
              !BuffersApi.isLast state ⟨0⟩ },
    { name :=
        "a buffer list or another buffer with no file beside one file's buffer does not count: the file's buffer is the last, and the buffer with no file is not"
      run :=
        pure <|
          (bufferState [("note.txt", note), ("*buffers*", none)]).any fun state =>
            !BuffersApi.counts state ⟨2⟩ && BuffersApi.isLast state ⟨1⟩ &&
              !BuffersApi.isLast state ⟨2⟩ },
    { name :=
        "the minibuffer's buffer, with a prompt open, does not count: the one file's buffer is still the last"
      run :=
        pure <|
          (bufferState [("note.txt", note)]).any fun state =>
            match prompted state with
            | (.ok view, asked) =>
              match asked.window? view with
              | some window =>
                !BuffersApi.counts asked window.buffer && BuffersApi.isLast asked ⟨1⟩ &&
                  !BuffersApi.isLast asked ⟨0⟩
              | none => false
            | (.error _, _) => false },
    { name := "a buffer that is not there does not count"
      run := pure <| (bufferState []).any fun state => !BuffersApi.counts state ⟨5⟩ }]

/-- The checks of `buffers-api` (`BuffersApi.lean`). -/
def buffersApiChecks : List Check :=
  [{    name := "the names buffers-api declares: switch-buffer, list-buffers and close-buffer"
        run :=
          pure
            (BuffersApi.names == #["switch-buffer", "list-buffers", "close-buffer"] &&
              BuffersApi.implementationName == "buffers") },
      { name := "the fake keeps the contract: every check of it holds"
        run := pure (buffersKeeps BuffersApiTest.fake) },
      { name :=
          "a package that registers every command but close-buffer fails the contract: its name's check, and the close through it"
        run :=
          pure <|
            let lacking : Package :=
              { name := BuffersApi.implementationName
                setup := BuffersApiTest.fakeSetup (dropped := [BuffersApi.closeName]) }
            (buffersFailing lacking).length == 2 &&
              (buffersFailing lacking).all fun sentence =>
                (sentence.splitOn s!"`{BuffersApi.closeName}`").length > 1 },
      { name :=
          "an implementation whose close runs no hook fails the contract: both closes' checks are false, and those of what it registers hold"
        run := pure ((buffersFailing hooklessBuffers).length == 2) }] ++ countingChecks

end BuffersApiTest
