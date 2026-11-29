import Editor.Api
import Lsp.Float
import Lsp.Hover
import Lsp.Session.State

/-!
# The type under the cursor, on the editor

The editor side of the hover (`docs/design/language-servers.md`, "The type
under the cursor, as built"), over the pure rules of `Lsp/Hover.lean`:

- **The number** (`asked`): `lsp-send`'s end hands each hover it asked, by
  its ticket and the hover's number (`Lsp.Session.sentCommand`).
- **The answer** (`answered`): `lsp-events` hands each hover event of its
  batch (`Lsp.Session.eventsCommand`).

Each reads the store `lsp-hover`, applies the pure rule and keeps the
store when it changed. With contents taken, the pending hover is cleared
and the answer decided (`verdict`) against what its window shows now
(`Float.sourceOf`): a float beside the cursor (`Float.open`), `lsp-hover:
no information`, or nothing. Both are delivered commands, so the loop does
not clear what they say.

It imports nothing of `Lsp.Session`, which imports it.
-/

namespace Lsp.Hover.Shown

open Editor

/-- What is kept of the hovers, in the unscoped store. -/
def kept : EditorM Kept := do
  return (← editorState).workspaces.getUnscoped store

/-- The answer `contents` to `pending`, decided (the module docs). -/
def decide (pending : Pending) (contents : String) : EditorM Unit := do
  match verdict pending (← Float.sourceOf ⟨pending.view⟩) contents with
  | .drop =>
    pure ()
  | .nothing =>
    message noInformation
  | .float text spans =>
    let some target := (← editorState).target? ⟨pending.view⟩ | return
    Float.open target pending.offset text spans

/-- Keeps `pending` after a rule, from what the store held, `was`; with
contents taken, clears it and decides them. -/
def settle (was : Kept) (pending : Pending) (taken : Option String) : EditorM Unit := do
  match taken with
  | none =>
    if was.pending != some pending then
      Workspace.setUnscoped store { was with pending := some pending }
  | some contents =>
    Workspace.setUnscoped store { was with pending := none }
    decide pending contents

/-- The sender of the run `run` of `key`'s session asked each hover of
`pairs`, a ticket and the hover's number (the module docs). -/
def asked (key : Session.Key) (run : Nat) (pairs : Array (Nat × Nat)) : EditorM Unit := do
  for (ticket, request) in pairs do
    let was ← kept
    let some pending := was.pending | return
    if pending.key != key || pending.run != run then
      return
    let (now, taken) := pending.asked ticket request
    settle was now taken

/-- The answer `contents` of the hover `request` of the run `run` of `key`'s
session came (the module docs). -/
def answered (key : Session.Key) (run request : Nat) (contents : String) : EditorM Unit := do
  let was ← kept
  let some pending := was.pending | return
  let (now, taken) := pending.answered key run request contents
  settle was now taken

end Lsp.Hover.Shown
