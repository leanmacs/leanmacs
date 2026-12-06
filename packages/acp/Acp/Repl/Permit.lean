import Acp.Conversation.State

/-!
# acp as a REPL backend: what the policy and the audit log read of a batch

A REPL session's permission requests go through the chat's policy and
audit log (docs/design/agent-hosting.md, "acp as a REPL backend, as built",
and "Permissions, as built"). The pump applies each batch at the service
`acp-repl`, which holds the session's conversation, while the policy is
chosen and the log written on the editor thread
(`Acp.Permissions.settle`). So a batch they read is handed there as a
permit (`Permit`): the conversation after the batch, kept to what they read
of it, and the batch. Pure:

- **Whether a batch is one** (`Permit.of?`): a batch that holds a
  permission request, a withdrawal or the session's end; any other gives
  none, so most batches hand nothing over.
- **What is kept** (`Permit.kept`): the conversation's number, agent,
  workspace, agent session id and end, and its pending requests; nothing
  else of it is read.
- **Its arguments** (`Permit.toArguments`, `Permit.ofArguments?`): the
  number, the agent, the root, the session id and the end when there are
  ones, the count of the pending requests and each as the chat keeps an
  item (`Conversation.itemArguments`), then the batch. A REPL session's
  workspace is local, at its root.

Pinned by `AcpTest.replPermitChecks`.
-/

namespace Acp.Repl

open AgentsApi
open Editor (Argument)

/-- What the policy and the audit log read of a batch applied to a REPL
session (the module docs). -/
structure Permit where
  /-- The conversation after the batch, kept to what they read (`kept`). -/
  conversation : Conversation
  /-- The batch. -/
  batch : Batch
  deriving DecidableEq, Repr

namespace Permit

/-- Whether the policy or the audit log reads `event`: a permission
request, a withdrawal or the session's end. -/
def reads : Event → Bool
  | .permission .. | .withdrawn _ | .ended _ => true
  | _ => false

/-- `conversation` kept to what the policy and the audit log read (the module
docs). -/
def kept (conversation : Conversation) : Conversation :=
  { number := conversation.number, agent := conversation.agent
    location := conversation.location, sessionId := conversation.sessionId
    ended := conversation.ended
    items :=
      conversation.items.filter fun item =>
        match item with
        | .permission _ _ _ _ .pending => true
        | _ => false }

/-- The permit of `batch` applied to `conversation`, the conversation after
it, if the policy or the audit log reads the batch. -/
def of? (conversation : Conversation) (batch : Batch) : Option Permit :=
  if batch.events.any reads then some { conversation := kept conversation, batch } else none

/-- The permit as arguments (the module docs). -/
def toArguments (permit : Permit) : List Argument :=
  let conversation := permit.conversation
  [.nat conversation.number, .str conversation.agent, .str conversation.root] ++
    Arguments.optionalString conversation.sessionId ++
    Arguments.optionalString conversation.ended ++
    (.nat conversation.items.size ::
      conversation.items.toList.flatMap Conversation.itemArguments) ++
    permit.batch.toArguments

/-- The permit `arguments` are, wholly (`toArguments`). -/
def ofArguments? : List Argument → Option Permit
  | .nat number :: .str agent :: .str root :: rest => do
    let (sessionId, rest) ← Arguments.optionalString? rest
    let (ended, rest) ← Arguments.optionalString? rest
    let .nat count :: rest := rest | none
    let (items, rest) ← Arguments.many Conversation.item?.read count rest #[]
    let batch ← Batch.ofArguments? rest
    return {
        conversation := { number, agent, location := .local root, sessionId, ended, items }
        batch }
  | _ => none

end Permit

end Acp.Repl
