import BuffersApi
import BuffersApiTest.Fake
import Editor.Api
import Editor.Command.Call
import Editor.Extension
import Editor.File.Model
import Editor.Setup
import Editor.Store
import Editor.Test.Linked.Host
import Editor.Test.Workspace
import FilesApiTest.Fake
import ReplApi.Open
import ReplApiTest.Check
import ReplApiTest.Fake.Service

/-!
# The open contract

The properties every implementation of the open request is held to
(`ReplApi/Open.lean`), published for an implementation's linked test:
`openContractChecks context implementation` runs each on a host stepped on
the check's thread (`Editor.Test.Linked.Stage.stepped`), so every job's
code and every request runs on a step of the check's. `repl-api`'s own
linked test runs it on the open fake (`ReplApiTest/OpenFake.lean`), the
model, and `repl`'s on its `repl-open`.

Each check's stage (`withOpenStage`) is handed `files-api`'s fake,
`buffers-api`'s fake (whose `close-buffer` runs the hook
`BuffersApi.Closing`), the core's test kit's attach stand-in (a buffer that
takes in a file gets the workspace at `/work/example`), the
implementation's packages, and a caller package of the contract's own
(`callerPackage`), which registers the backend `contract-repl` (started in
a workspace, its buffers getting the minor mode `contract-keys`) over
`repl-api`'s fake service, playing `contractScript`, whose turn adds the
input as an output item and ends on the next step; the command
`contract-open`, which asks for the check's request with `ReplApi.open`
and keeps what it answered (`answerWords`) in an unscoped store of its own;
`contract-send-one` and `contract-send-two`, which run `repl-send` with the
texts `one` and `two` on their own target; `contract-probe`, which says
what is made of the requested name and the answer `contract-open` kept;
and `contract-commands`, which says
which of the REPL's commands repl-api names for others to run
(`ReplApi.runNames`) no command is registered under. Every step of a check
moves the stage's clock past any pause a session job keeps between batches
(`contractPause`) before stepping to rest.

1. An open request makes exactly one buffer of the asked name, with the
   backend's minor mode, in the context's workspace, shown in the focused
   view exactly when `visit`, and starts one session whose start carries
   the request's context, resume and tag and that buffer's number; and
   `ReplApi.open` answers with that buffer.
2. A request's first input is ordered once, after the start was asked,
   never before, and exactly once.
3. `repl-send <text>` in the buffer, its session idle, orders exactly that
   input.
3b. `repl-send <text>` mid-turn orders nothing while the turn is in flight,
   and orders that input exactly once after the turn ends.
4. Closing the buffer orders the stop, and the session ends.
5. A request naming a backend nobody registered, and one whose workspace
   context has no workspace at its root, are refused with `repl-open`'s
   words (`OpenRefusal.describe`), and open nothing: no buffer of the name
   and no start; and `ReplApi.open` answers with that refusal.
6. Every command repl-api names for another package to run
   (`ReplApi.runNames`) is registered, so an alias of one is never
   `no such command`, on the model as on the REPL.
-/

namespace ReplApiTest.Linked

open Editor
open Editor.Test
open Editor.Test.Linked
open ReplApi

/-- The root of the workspace every check's buffer is in. -/
def openRoot : String :=
  "/work/example"

/-- The file a check opens: a marker of the workspace. -/
def openMarker : String :=
  "/work/example/lakefile.lean"

/-- The contract's backend: started in a workspace, its buffers getting the
minor mode `contract-keys`. -/
def contractBackend : Registration :=
  { name := "contract-repl", language := "markdown", startsIn := .workspace
    minorMode := some "contract-keys" }

/-- The id a session of `contractScript` can be resumed by. -/
def contractResume : String :=
  "contract-1"

/-- The contract's script: an input's turn adds the output item
`out-<turn>` of its text, and ends on the next step; it resumes
`contractResume`, replaying nothing. -/
def contractScript : Fake.Script where
  onInput turn text :=
    [#[.turnStarted, .add (Fake.plainItem s!"out-{turn}" .output text)], #[.turnEnded .completed]]
  history id := if id == contractResume then some #[] else none
  resumeId := some contractResume

/-- The name the contract's requests give their buffer. -/
def contractName : String :=
  "*contract*"

/-- The contract's request: a buffer of `contract-repl` in the workspace,
named `contractName`, resuming `contractResume`, tagged, with no first
input, shown for `contract-open`. -/
def openRequest : Open :=
  { backend := contractBackend.name, context := .workspace openRoot
    resume := some contractResume, tag := some "contract tag", name := some contractName
    opener := "contract-open" }

/-- The name of the caller's command that asks for its request. -/
def callerOpen : String :=
  "contract-open"

/-- The name of the caller's command that runs `repl-send one`. -/
def callerSendOne : String :=
  "contract-send-one"

/-- The name of the caller's command that runs `repl-send two`. -/
def callerSendTwo : String :=
  "contract-send-two"

/-- The name of the caller's command that says what is made of the
requested name: `probe: count <buffers of the name>; minors [<modes>];
root <its workspace's root>; index <its number>; focused <whether the
focused view shows it>; shown <whether any window shows it>`. -/
def callerProbe : String :=
  "contract-probe"

/-- The name of the caller's command that says which of `ReplApi.runNames`
no command is registered under: `commands: missing [<names>]`. -/
def callerCommands : String :=
  "contract-commands"

/-- What `ReplApi.open` answered, as the probe says it: `made <buffer>` or
`refused <the refusal's words>`. -/
def answerWords : Except OpenRefusal BufferId → String
  | .ok id => s!"made {id.index}"
  | .error refusal => s!"refused {refusal.describe}"

/-- The caller's cell for what `contract-open` was answered, `none` before
it ran. -/
def answerKept : Store String :=
  { name := "repl-api-open-caller-answer", version := 1, initial := "none", encode := .str
    decode := fun
      | .str text => some text
      | _ => none }

/-- The caller package (the module docs). -/
def callerPackage (request : Open) : Package :=
  { name := "repl-api-open-caller"
    setup := do
      Extension.add (Fake.backend contractBackend)
      commandWith callerOpen fun call => do
          let answer ← ReplApi.open call.target request
          Workspace.setUnscoped answerKept (answerWords answer)
      commandWith callerSendOne fun call => do
          discard <| runCommand sendName { target := call.target, arguments := [.str "one"] }
      commandWith callerSendTwo fun call => do
          discard <| runCommand sendName { target := call.target, arguments := [.str "two"] }
      commandWith callerProbe fun call => do
          let state ← editorState
          let answer := state.workspaces.getUnscoped answerKept
          let named :=
            (List.range state.buffers.size).filterMap fun index =>
              match state.buffers[index]? with
              | some (some buffer) =>
                if buffer.name == contractName then some (index, buffer) else none
              | _ => none
          match named with
          | (index, buffer) :: _ =>
            let root :=
              ((state.workspaceOf? ⟨index⟩).bind fun (workspace, _) =>
                    workspace.location.root?.map toString).getD
                "none"
            let shown := state.windows.any (·.buffer.index == index)
            message
                s!"probe: count {named.length}; minors {buffer.minors.toList}; root {root}; index {index}; focused {call.target.window.buffer.index == index}; shown {shown}; answer {answer}"
          | [] =>
            message s!"probe: count 0; answer {answer}"
      commandWith callerCommands fun _ => do
          let registered ← commandNames
          let missing := runNames.filter (!registered.contains ·)
          message s!"commands: missing {missing}" }

/-- The file fake's model: `/work/example` holding an empty
`lakefile.lean`. -/
def openFiles : FileModel :=
  ((({} : FileModel).withDirectory "/").withDirectory "/work").withDirectory openRoot |>.withFile
    openMarker .empty

/-- How far each step of a check moves the stage's clock: past any pause a
session job keeps between batches (the REPL's is 50 ms). -/
def contractPause : Nat :=
  1000

/-- Runs `check` against a host stepped on the check's thread over a stepped
stage of `context`'s elaborator with no config, handed the module docs'
packages with `implementation` and the caller package asking for
`request`, whose package service `repl-fake` is a fake of
`contract-repl` playing `contractScript`. `check` is handed the session
and the fake. -/
def withOpenStage (context : HostContext) (implementation : Array Package) (request : Open)
    (check : Session → Fake → IO Bool) : IO Bool := do
  let fake ← Fake.new #[(contractBackend.name, contractScript)]
  let packages :=
    #[FilesApiTest.fake, BuffersApiTest.fake, attachPackage (Workspace.Found.ofMarker openRoot)] ++
      implementation ++
      #[callerPackage request]
  let stage ← Stage.new context context.elaborator (memorySource []) { packages }
  let stage ← stage.stepped openFiles {} (packageFakes := #[fake.packageFake])
  onStage stage fun drive stage => check (Session.ofStage drive "/" stage) fake

/-- Moves the stage's clock past a session job's pause and steps to rest
(the module docs). -/
def rested (session : Session) : IO Unit := do
  session.clock.advance contractPause
  session.step
  session.clock.advance contractPause
  session.step

/-- Opens the workspace's marker, so the focused buffer is in the
workspace at `openRoot`, and steps to rest. -/
def inOpenWorkspace (session : Session) : IO Unit := do
  session.ask [.reload]
  session.ask [.open openMarker]
  rested session

/-- Runs the caller's command `name`, steps to rest, and returns what the
echo area then says. -/
def ranCaller (session : Session) (name : String) : IO String := do
  session.ask [.run name]
  rested session
  session.echo

/-- What `contract-probe` says. -/
def probeOf (session : Session) : IO String := do
  session.ask [.run callerProbe]
  session.echo

/-- The orders the fake was handed, oldest first. -/
def ordersHanded (fake : Fake) : IO (Array Order) := do
  return (← fake.log).filterMap fun
      | .order _ _ order => some order
      | _ => none

/-- Whether `text` holds `part`. -/
def holds (text part : String) : Bool :=
  (text.splitOn part).length > 1

/-- The number after `index ` in a probe's words. -/
def indexIn (probe : String) : Option Nat :=
  match probe.splitOn "index " with
  | _ :: rest :: _ => String.toNat? (String.ofList (rest.toList.takeWhile Char.isDigit))
  | _ => none

/-- A check that `request`, asked from a buffer of the workspace, is refused
with `refusal`'s words and opens nothing. -/
def refusedOpen (context : HostContext) (implementation : Array Package) (name : String)
    (request : Open) (refusal : OpenRefusal) : Check :=
  { name
    run :=
      withOpenStage context implementation request fun session fake => do
        inOpenWorkspace session
        let said ← ranCaller session callerOpen
        let probe ← probeOf session
        let starts ← fake.starts
        saw
            (holds said refusal.describe &&
              holds probe s!"probe: count 0; answer refused {refusal.describe}" &&
              starts.isEmpty)
            s!"said {said}; probe {probe}; starts {repr starts}" }

/-- The open contract's checks (the module docs) of `implementation`, the
packages that register `repl-open` and the REPL's commands. -/
def openContractChecks (context : HostContext) (implementation : Array Package) : List Check :=
  [{  name :=
        "open contract 1: an open request makes one buffer of its name, with the backend's minor mode, in the context's workspace, shown, and starts its session with the request's context, resume, tag and that buffer"
      run :=
        withOpenStage context implementation openRequest fun session fake => do
          inOpenWorkspace session
          discard <| ranCaller session callerOpen
          let probe ← probeOf session
          let starts ← fake.starts
          let expected : Start :=
            { context := openRequest.context, resume := openRequest.resume
              tag := openRequest.tag, buffer := indexIn probe }
          saw
              (holds probe "probe: count 1; minors [contract-keys]; root /work/example;" &&
                holds probe "focused true; shown true" &&
                (indexIn probe).any (fun index => holds probe s!"; answer made {index}") &&
                starts == #[(contractBackend.name, expected)])
              s!"probe {probe}; starts {repr starts}" },
    { name :=
        "open contract 1: an open request with visit false makes its buffer and starts its session, and shows it nowhere"
      run :=
        withOpenStage context implementation { openRequest with visit := false } fun session fake =>
          do
          inOpenWorkspace session
          discard <| ranCaller session callerOpen
          let probe ← probeOf session
          let starts ← fake.starts
          saw
              (holds probe "probe: count 1; minors [contract-keys];" &&
                holds probe "focused false; shown false" &&
                (indexIn probe).any (fun index => holds probe s!"; answer made {index}") &&
                starts.size == 1)
              s!"probe {probe}; starts {repr starts}" },
    { name :=
        "open contract 2: a request's first input is ordered after its session's start, never before, exactly once"
      run :=
        withOpenStage context implementation { openRequest with input := some "first" }
          fun session fake => do
          inOpenWorkspace session
          session.send (.run callerOpen)
          unless ← session.handled do
            return false
          -- The caller's command has run, and no fake has stepped: nothing
          -- has been asked of the backend.
          let early ← fake.log
          rested session
          let log ← fake.log
          let startedAt := log.findIdx? (· matches .start ..)
          let orderedAt := log.findIdx? (· matches .order _ _ (.input "first"))
          let after :=
            match startedAt, orderedAt with
            | some started, some ordered => started < ordered
            | _, _ => false
          let orders ← ordersHanded fake
          saw (early.isEmpty && after && orders == #[.input "first"])
              s!"early {repr early}; log {repr log}" },
    { name := "open contract 3: repl-send with a text, its session idle, orders exactly that input"
      run :=
        withOpenStage context implementation openRequest fun session fake => do
          inOpenWorkspace session
          discard <| ranCaller session callerOpen
          discard <| ranCaller session callerSendOne
          let orders ← ordersHanded fake
          saw (orders == #[.input "one"]) s!"orders {repr orders}" },
    { name :=
        "open contract 3b: repl-send with a text mid-turn orders nothing while the turn is in flight, and that input once after the turn ends"
      run :=
        withOpenStage context implementation openRequest fun session fake => do
          inOpenWorkspace session
          discard <| ranCaller session callerOpen
          discard <| ranCaller session callerSendOne
          discard <| ranCaller session callerSendTwo
          let during ← ordersHanded fake
          fake.step contractBackend.name 1
          rested session
          let after ← ordersHanded fake
          fake.step contractBackend.name 1
          rested session
          let settled ← ordersHanded fake
          saw
              (during == #[.input "one"] && after == #[.input "one", .input "two"] &&
                settled == after)
              s!"during {repr during}; after {repr after}; settled {repr settled}" },
    { name := "open contract 4: closing the buffer orders its session's stop, and the session ends"
      run :=
        withOpenStage context implementation openRequest fun session fake => do
          inOpenWorkspace session
          discard <| ranCaller session callerOpen
          session.ask [.run BuffersApi.closeName]
          rested session
          let orders ← ordersHanded fake
          let held ← fake.sessionOf contractBackend.name 1
          let probe ← probeOf session
          saw (orders == #[.stop] && held.any (·.ended) && holds probe "probe: count 0")
              s!"orders {repr orders}; session {repr held}; probe {probe}" },
    refusedOpen context implementation
      "open contract 5: a request naming a backend nobody registered is refused with repl-open's words, and opens nothing"
      { openRequest with backend := "nobody" } (.noBackend "nobody"),
    refusedOpen context implementation
      "open contract 5: a request whose workspace has no workspace at its root is refused with repl-open's words, and opens nothing"
      { openRequest with context := .workspace "/work/nowhere" } (.noWorkspaceAt "/work/nowhere"),
    { name :=
        "open contract 6: every command repl-api names for another package to run is registered"
      run :=
        withOpenStage context implementation openRequest fun session _ => do
          inOpenWorkspace session
          let said ← ranCaller session callerCommands
          saw (holds said "commands: missing []") s!"said {said}" }]

end ReplApiTest.Linked
