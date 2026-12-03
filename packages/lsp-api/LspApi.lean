import LspApi.Job

/-!
# The interface package `lsp-api`

What a session with a language server is to the editor, in its own terms
and with no protocol in sight (`docs/design/language-servers.md`). The
client is generic: servers are named per language, Lean's first.

- positions as the server gives them, with their encoding, and a
  document's changes (`LspApi/Position.lean`);
- the plain events a session produces: a document's diagnostics at a
  version, a hover's answer, a completion's answer and a resolve's, the
  session's progress and its end (`LspApi/Event.lean`);
- a completion's answer, its items and their kinds, and the pure mapping of
  an item to the editor's completion candidate that replaces the
  identifier before the cursor (`LspApi/Completion.lean`);
- a session's state, `starting`, `checking`, `checked` or `stopped`, as one
  fold over its events (`LspApi/State.lean`);
- the server registration point, `LspApi.Server`, a choice by language,
  with its root rule (`LspApi/Server.lean`);
- the service `lsp`, its requests, its replies and its rules, which
  requests are withdrawn among them (`LspApi/Request.lean`), and the typed
  wrappers a job reaches it through (`LspApi/Job.lean`);
- a session's values as command arguments, which a job that runs a session
  posts and is started with: an event, a batch, a started session, a stop
  and a list of notices (`LspApi/Arguments.lean`).

It imports `LspApi.Job`, which imports every other module of the library.
It holds no behaviour and registers nothing. The package `lsp`
(lsp-diagnostics-runner phase 4) implements the service over a language
server's JSON-RPC; consumers import this package alone. The test library
publishes the protocol's model with its theorems, the fake of the service,
its contract and the fixture support that brings the fake to a stepped
fixture (`LspApiTest/FixtureSupport.lean`).

## Where an addition goes

| Addition | Where |
|---|---|
| A new event | A case of `Event`, the implementation's encoder and decoder, its arguments (`Event.toArguments` and `Event.take?`, `LspApi/Arguments.lean`), the fake's moves (`LspApiTest/Fake.lean`), and a property of the contract (`LspApiTest/Contract.lean`) if it has a rule |
| A new value a job posts or is started with | Its `toArguments` and `take?` in `LspApi/Arguments.lean`, with a round trip in `LspApiTest/LspApi/Arguments.lean` |
| A new notice or request | A case of `Notice` or `Request`, its encoding in `toPackage` and `ofPackage?`, a wrapper in `LspApi/Job.lean`, the model's `Notice` or `Kind` (`LspApiTest/Protocol.lean`), the fake, and a property of the contract |
| A new request of a document | Its `Kind` carries the document, so `didClose` withdraws it |
| A new field of a server entry | A field of `Server` (`LspApi/Server.lean`) |
| A new rule of the protocol | An action or a check of `LspApiTest/Protocol.lean`, and a theorem beside it |
-/
