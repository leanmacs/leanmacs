# Replay fixtures

The transcripts `tests/replay.rs` replays through the session, each with
the plain events it must produce.

## Provenance

The `.jsonl` files are written by hand and are synthetic. They reproduce
the message shapes of `@agentclientprotocol/claude-agent-acp` 0.110.0 as
seen in a local recording made on 2026-11-23, which is not in the
repository and never will be (owner decision, 2026-11-26: the repository
is public, and no recorded transcript is committed, verbatim or
scrubbed). The two shapes that recording lacks, a cancel and
`current_mode_update`, and `load.jsonl`'s `session/load` and
`user_message_chunk`, follow schema 1.21.2 under SDK 5.5.1.

The three files of the agent's settings, `settings.jsonl`,
`settings-load.jsonl` and `no-effort.jsonl`, reproduce the shapes of
`claude-agent-acp` 0.114.0 as seen in local recordings made on
2026-12-04, kept out of the repository under the same decision: its
options' ids, categories and types, their order, and the effort levels'
ids as the adapter lists them. `settings.jsonl`'s prompt turn follows the
recording of the prompt `/model sonnet` on a session opened on Opus, in
the order the adapter sent it: `available_commands_update`, the
`config_option_update` of the switch (the whole list, the model switched,
effort kept at its value and levels, Fast mode gone),
`available_commands_update` again, a reply chunk `Set model to ... for
this session only`, the response `end_turn` with zero usage, and after it
a `session_info_update` titled `/model`, the title the adapter gave that
turn.

`set-option.jsonl` is written to the same shapes of 0.114.0: its opening
is `settings.jsonl`'s, and its response to a client's own
`session/set_config_option` carries the whole new list, as phase 1 of
agent-model-control observed for a client's set (the whole list in the
response, with no `config_option_update` after it), here the list of
`settings.jsonl`'s update. Its error response was not observed: its shape,
the JSON-RPC error `-32602` whose message begins `Invalid params: `, is
read in the installed adapter's source (`dist/v1/acp-agent.js`,
`selectSessionConfigOption`, which throws `RequestError.invalidParams`)
and in JSON-RPC, and its words are a placeholder.

Every value is a placeholder written for these files: the session id
`sess-0001`, the working directory `/work/example` and its file
`/work/example/notes.txt`, the tool-call ids `call-read-1` and
`call-edit-1`, the message ids `msg-1` and `msg-u1`, the modes `mode-ask`
and `mode-auto`, one command `example-command`, one configuration option
`example-option`, the auth values `user@example.invalid`, `Example Org` and
`Example Plan`, the title `Example title`, the cost `0.0123` `USD`, and the
prompt, reply and file text. In the settings files: the models
`model-large` and `model-small`, with effort, and `model-plain`, with
none, named `Large`, `Small` and `Plain`; the modes and
the mode option's values `mode-ask` and `mode-auto`; the agent persona
`example-agent`; every model's, mode's and persona's description; and,
in `set-option.jsonl`, the refused value `model-none` and the error's
words `Invalid params: example refusal`.

## The format

One JSON object a line: `{"from": "client" | "agent", "msg": <JSON-RPC
message>}`, with no timestamps or byte counts. A client request's id is a
small integer, which the replay rewrites to the id our client gave it (the
SDK's are UUIDs); the agent's request ids are `0` and `1`, as the adapter
numbers them. A client line is exactly what our client writes, but for a
request's id.

The replay opens the session with the setup the second client line asks
for: a `session/new` opens a new one, and a `session/load` loads the
session it names.

A `.events` file is what the session produced: the `opened` reply's line
and each event's, in the order the session posted them, in the encoding
`src/event.rs` defines and `acp`'s Lean library decodes. A new session's
file starts with `opened`; a load's starts with the history the agent
replays before it answers, then `opened`. The replay ends the agent's
output after the last line as an exit 0, so each file ends with
`ended how=exited code=0`.

## What each file covers

- `plain.jsonl`: `initialize`, the client offering no `fs` and no
  `terminal`, and a result with `_meta`, capability fields outside the
  schema (`auth`, `providers`, `sessionCapabilities`) and `authMethods: []`;
  `session/new` and its result with two modes and a configuration option
  (category `mode`), kept on `opened` as a setting of kind `mode`; both
  auth notifications (twice) and the commands list, dropped; the
  configuration options' update, kept as a `settings` line; a prompt
  turn with `session_info_update`, `usage_update` without and then with
  `cost`, a `read` tool call that
  starts empty (with `name` and `_meta`), gains its raw input, title and
  location, and completes with text content, a `current_mode_update` the
  agent sends unasked, two chunks of one message, and the response
  `end_turn` with `usage` and `_meta`.
- `permission.jsonl`: the opening of `plain.jsonl`, its configuration
  option kept as `plain`'s is; an `edit` tool call whose raw input grows
  over two updates; an update adding a diff of the edit's strings;
  `session/request_permission` (id `0`) with the merged call and three
  options; the client's `selected` `allow-once`; an update whose whole-file
  diff and location with a line replace the earlier ones; the completed
  update with `rawOutput`; chunks, usage with cost, and `end_turn`.
- `cancel.jsonl`: the opening of `plain.jsonl`, its configuration option
  kept as `plain`'s is; a prompt turn with a tool call and
  `session/request_permission` (id `0`) parked; the client's `cancelled`
  answer to it before `session/cancel`; a late `session/request_permission`
  (id `1`) of the same turn, answered `cancelled` at once; and the prompt's
  response `cancelled`.
- `load.jsonl`: `initialize` with `loadSession: true`; `session/load` of
  `sess-0001` in `/work/example`, in place of `session/new`; the history
  the agent replays before it answers, as `session/update` notifications:
  a `user_message_chunk` `Read notes.txt.` (`msg-u1`), an
  `agent_message_chunk` `Done.` (`msg-1`), a completed `edit` tool call
  `call-edit-1` announced whole with its raw input, location and a
  whole-file diff of `/work/example/notes.txt`, and a `session_info_update`
  titled `Example title`; then the load's result with the modes `mode-ask`
  and `mode-auto` and a configuration option, kept on `opened`. Its
  `.events` holds the history before `opened`, whose `sessionId` is the
  loaded one.
- `settings.jsonl`: `session/new` answered with the adapter's whole
  ordered `configOptions` on `model-large`: the model (category `model`),
  effort (`thought_level`, from `default` up to `max`), Fast mode (`fast`,
  `speed`), ultracode (`model_config`), the mode (`mode`) and the agent
  persona (no category), each a select with descriptions; then a prompt
  `/model model-small`, answered as the live adapter answered `/model`:
  the commands list, dropped; the `config_option_update` of the switch,
  the whole list again with the model `model-small`, effort kept at `high`
  with the same levels and Fast mode gone; the commands list again; a
  reply chunk; `end_turn` with zero usage; and, after the response, a
  `session_info_update` titled `/model`. Its `.events` holds `opened` with
  every setting in the agent's order, the three of other categories kept
  as `other`, a `settings` line with the whole new list, the chunk, the
  turn's end and the title.
- `settings-load.jsonl`: the same opening as a `session/load` of
  `sess-0001`, whose `.events` holds the `opened` with the same settings.
- `set-option.jsonl`: the opening of `settings.jsonl`; a client
  `session/set_config_option` of `model` to `model-small`, answered with
  the whole list, the model switched, effort kept and Fast mode gone; and
  one of `model` to `model-none`, answered with the JSON-RPC error
  `-32602` `Invalid params: example refusal`. Its `.events` holds the
  `opened` of `settings`, the `settings` line of the response, and the
  end; the refusal is the order's reply, not an event line, and the
  replay checks its words apart.
- `no-effort.jsonl`: `session/new` on `model-plain`, whose list holds the
  model, the mode and the agent persona and no effort option, as the
  adapter sends it for a model without effort support. Its `.events` holds
  an `opened` with no setting of kind `effort`.

## Editing one

Edit the `.jsonl` file by hand, with placeholder values only, and run
`cargo test -p acp-service --test replay`. When the produced lines differ,
the test prints them; read them against the fixture, and copy them into the
`.events` file once they are what the session should produce. Treat any
change to a `.events` file on an SDK upgrade as a change of wire shape to
review (`docs/design/agent-hosting.md`, "Upgrading the SDK").
