import Editor.Api
import Editor.Completion.AtPoint
import Editor.Completion.Later
import Repl
import Repl.Complete
import ReplApi.Backend

/-!
# Completion at point, on the editor

The editor side of the completion the REPL answers in its input region
(docs/design/repl.md, "Completion at point (phase 3)"), over the pure rules
of `Repl/Complete.lean`. The answer comes from the session's backend
asynchronously, so the editor thread never waits on it:

1. **The at-point source** (`atPoint`, named `repl`, the mode `repl`'s):
   in a REPL buffer, it reads the buffer's record in the store
   `repl-sessions`, the input region's start and the backend's
   registration (`Backend.named`), and answers as `Complete.regionAt?`
   says: the region's start to the cursor, completed from the source
   `repl`, or none, so the chain's next source is asked. It runs no `IO`,
   waits on nothing and writes nothing.
2. **The source's job** `repl-complete`, registered over
   `Editor.Completion.handing hand`, only hands the order to the editor
   thread.
3. **The hand** (`hand`, on the editor thread): with the session at point
   still in the order's view at the order's generation, on a REPL buffer
   whose session is open, it reads the region's whole text and the
   cursor's offset in characters and starts the job `repl-ask`
   (`Complete.Ask`). When anything is missing, or the job is refused, the
   source is answered with nothing.
4. **The ask** (`askWork`, the job `repl-ask`, over the backend point):
   `ask session (.complete text offset)`, finished with `answered`.
5. **The answer** (`answered`, on the editor thread): the reply mapped to
   candidates (`Complete.candidates`) and added to the session at point,
   then its source answered; a refusal answers with nothing. A batch of a
   stale generation, or for a session closed since, is dropped by the core.

Pinned by `ReplTest.listedChecks` (the at-point source on the models, held
to the at-point contract) and, on the stepped stage over repl-api's fake,
by `ReplTest.Linked.completionChecks`.
-/

namespace Repl.Complete.Listed

open Editor
open ReplApi

/-- The at-point source `repl` (the module docs). -/
def atPoint : Editor.Completion.AtPoint :=
  { name := atPointName, triggers := triggerCharacters
    ask := fun spot => do
      let .ok target ← spot.view.target | return none
      let id := target.window.buffer
      let some record ← ofBuffer? id | return none
      let some (start, _) ← regionOf id | return none
      let triggers := ((← Backend.named record.backend).map (·.completionTriggers)).getD #[]
      return regionAt? start spot.offset spot.occasion triggers (record.phase == .open) }

/-- The source of `order` answered with nothing. -/
def answerNothing (order : Editor.Completion.Order) : EditorM Unit :=
  EditorState.ask (.sourceAnswered order.view order.index order.generation false)

/-- The command the job `repl-complete` ends with (the module docs, step 3). -/
def hand (order : Editor.Completion.Order) : EditorM Unit := do
  let some session := (← editorState).atPoint | return
  if session.view != order.view then
    return
  let some asking := session.candidates.asking[order.index]? | return
  if asking.generation != order.generation then
    return
  let some record ← ofBuffer? session.buffer | answerNothing order
  let some sessionNumber := record.session | answerNothing order
  if record.phase != .open then
    answerNothing order
    return
  let some (start, text) ← regionOf session.buffer | answerNothing order
  let some (head, _) ← collapsedHead session.view | answerNothing order
  if head < start then
    answerNothing order
    return
  let ask : Ask :=
    { number := record.number, backend := record.backend, session := sessionNumber
      view := order.view.index, index := order.index, generation := order.generation, text
      offset := charOffset text (head - start) }
  if let .error _← startJob askJob (askArguments ask) then
    answerNothing order

/-- The answer `reply` to `ask` (the module docs, step 5). -/
def answered (ask : Ask) (reply : Except Refusal (Option ReplApi.Completion)) : EditorM Unit := do
  let view : ViewId := ⟨ask.view⟩
  if let .ok answer := reply then
    let found := candidates ask.text ask.offset answer
    unless found.isEmpty do
      discard <| EditorState.ask (.addCandidates view ask.index ask.generation found)
  EditorState.ask (.sourceAnswered view ask.index ask.generation false)

/-- The job `repl-ask` (the module docs, step 4). -/
def askWork (backends : Array Backend) (arguments : List Argument) : Work := fun _ => do
  let some ask := askOf? arguments | throw s!"{askJob}: its arguments are no ask"
  let some backend := Backend.choose backends ask.backend
    | return answered ask (.error (.refused s!"no backend named {ask.backend}"))
  let reply ← backend.ask ask.session (.complete ask.text ask.offset)
  return answered ask reply

end Repl.Complete.Listed
