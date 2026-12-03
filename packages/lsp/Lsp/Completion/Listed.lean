import Editor.Api
import Editor.Completion.AtPoint
import Lsp.Completion
import Lsp.Session.Store

/-!
# Completions at point, on the editor

The editor side of the completion lsp answers at point
(`docs/design/language-servers.md`, "Completions at point, as built"), over
the pure rules of `Lsp/Completion.lean`:

- **The at-point source** (`atPoint`, named `lsp`, asked by itself after
  `.`): in a buffer a started session follows, whose document it has
  opened, it answers the identifier before the cursor
  (`LspApi.Completion.identifierBytes`, read on the cursor's line),
  completed from the source `lsp`; elsewhere none, so the next at-point
  source of the buffer's chain is asked. It reads the store `lsp` follows
  its buffers in and the text, and writes nothing.
- **The answer** (`answered`): `lsp-events` hands each completion event of
  its batch (`Lsp.Session.eventsCommand`). One of another ticket, session
  or run changes nothing. The answer is judged (`Completion.verdict`)
  against the session at point now: listed, its items mapped to
  candidates (`Completion.candidates`) and added as one batch, the source
  answered with the server's incomplete flag; or dropped, the source
  answered with nothing. The delivered answer is kept for a resolve.
- **A refusal** (`unanswered`): a refused send or the session's end answers
  a completion still asked with nothing, so a session at point never waits
  on a server that will not answer.
- **The resolve's answer** (`resolved`): `lsp-events` hands each resolve
  event; the resolve pending of that ticket documents its candidate
  (`EditorState.documentCandidate`), the choice kept.

The order that asks (`Lsp.Session.hand`) and the resolve the reconciler
asks (`Lsp.Session.resolveChosen`) need the session's sync and its outbox,
so they live in `Lsp/Session.lean`, which imports this module.

Pinned by `LspTest.listedChecks` (the at-point source on the models, held to
the at-point contract) and, on the stepped host over `lsp-api`'s fake, by
`LspTest.Linked.completionShownChecks` (the answer, the refusal's drop and
the resolve).
-/

namespace Lsp.Completion.Listed

open Editor

/-- What is kept of the completions, in the unscoped store. -/
def kept : EditorM Kept := do
  return (← editorState).workspaces.getUnscoped store

/-- Keeps `now` in the store, unless it is `was`. -/
def keepKept (was now : Kept) : EditorM Unit := do
  if was != now then
    Workspace.setUnscoped store now

/-- The at-point source `lsp` (the module docs). -/
def atPoint : Editor.Completion.AtPoint :=
  { name := atPointName, triggers := ['.']
    ask := fun spot => do
      let .ok target ← spot.view.target | return none
      let buffer := target.window.buffer.index
      let followed := (← editorState).workspaces.getUnscoped Session.store
      let followedHere :=
        followed.sessions.any fun record =>
          record.started?.isSome && (record.document? buffer).any (·.opened)
      if !followedHere then
        return none
      let text := target.buffer.text
      let lineStart ← text.motion .lineStart spot.offset
      let before ← text.slice lineStart spot.offset
      return some
          { start := spot.offset - LspApi.Completion.identifierBytes before, stop := spot.offset
            sources := [.source sourceName] } }

/-- The source of `asked` answered with nothing. -/
def answerNothing (asked : Asked) : EditorM Unit :=
  EditorState.ask (.sourceAnswered ⟨asked.view⟩ asked.index asked.generation false)

/-- Where the session at point is now, if one is open: its region as the
session holds it and the primary cursor. The ask (`Lsp.Session.hand`) and
the answer's verdict (`answered`) both read it, so an answer is judged
against the region it was asked over. -/
def now? : EditorM (Option Now) := do
  let some session := (← editorState).atPoint | return none
  let some target := (← editorState).target? session.view | return none
  try
    let (start, stop, _) ← (session.region : TextM _)
    let selection ← target.selection
    let some range := selection.ranges[selection.primary]? | return none
    return some
        { view := session.view.index, buffer := session.buffer.index, start, stop
          cursor := range.head }
  catch _ =>
    return none

/-- The answer `answer` to the completion of `ticket`, asked of the run
`run` of `key`'s session, its ranges in `encoding` (the module docs). -/
def answered (key : Session.Key) (run ticket : Nat) (encoding : LspApi.Encoding)
    (answer : LspApi.Completion.Answer) : EditorM Unit := do
  let was ← kept
  let some asked := was.asked | return
  if asked.ticket != ticket || asked.key != key || asked.run != run then
    return
  match verdict asked (← now?) with
  | .drop =>
    keepKept was { was with asked := none }
    answerNothing asked
  | .list =>
    let mapped := candidates asked encoding answer
    let delivered : Delivered :=
      { ticket, key, run, view := asked.view, index := asked.index, generation := asked.generation
        items := mapped.map (·.2) }
    keepKept was
        { was with
          asked := none, delivered := some delivered }
    discard <|
        EditorState.ask
          (.addCandidates ⟨asked.view⟩ asked.index asked.generation (mapped.map (·.1)))
    EditorState.ask (.sourceAnswered ⟨asked.view⟩ asked.index asked.generation answer.incomplete)

/-- The completion still asked of the run `run` of `key`'s session, if one
is, answered with nothing: its send was refused, or the session ended. -/
def unanswered (key : Session.Key) (run : Nat) : EditorM Unit := do
  let was ← kept
  let some asked := was.asked | return
  if asked.key != key || asked.run != run then
    return
  keepKept was { was with asked := none }
  answerNothing asked

/-- The documentation `documentation` answered for the resolve of `ticket`,
asked of the run `run` of `key`'s session (the module docs). -/
def resolved (key : Session.Key) (run ticket : Nat)
    (documentation : Option Editor.Completion.Documentation) : EditorM Unit := do
  let was ← kept
  let some delivered := was.delivered | return
  if delivered.key != key || delivered.run != run then
    return
  let some (position, now) := delivered.resolved? ticket | return
  keepKept was { was with delivered := some now }
  if let some documentation := documentation then
    discard <|
        EditorState.ask
          (.documentCandidate ⟨delivered.view⟩ delivered.index delivered.generation position
            documentation)

end Lsp.Completion.Listed
