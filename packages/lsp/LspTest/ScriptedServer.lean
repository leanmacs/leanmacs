import LspApiTest.Contract

/-!
# The scripted language server

A language server the contract on the library runs as a real child of the
core's process service: a POSIX `sh` script, run as `/bin/sh -c`, as acp's
scripted agent is (`AcpTest/ScriptedAgent.lean`). It plays `lsp-api`'s
canonical scenario (`LspApiTest/Contract.lean`) in raw JSON-RPC over
`Content-Length` framing, the same exchange the fake's script plays
(`LspApiTest.Fake.canonical`):

- `initialize`, which it accepts only offering the position encodings
  `utf-8` then `utf-16`, as the crate does, is answered with
  `textDocumentSync` `{openClose: true, change: 2}`, `hoverProvider` and a
  `completionProvider` that resolves, as Lean's offers, and no
  `positionEncoding`: so the session is UTF-16 and incremental;
- after `initialized`, it asks the client `client/registerCapability`
  (id `register_lean_watcher`) and `workspace/semanticTokens/refresh`
  (id 0), as Lean's server does, and the replies must be `null` and the
  error `MethodNotFound` (-32601);
- a `didOpen` of `/work/example/Main.lean` at version 1 gives a
  `$/lean/fileProgress` still processing, the document's diagnostics at
  version 1, one error `type mismatch` at 0:15-0:18, then a finished
  `$/lean/fileProgress`; a `didChange` at version 2 gives the same three,
  the diagnostics none;
- a hover is answered at once, `x : Nat` as a Lean code block, of the span
  0:4-0:5; a completion is answered at once with `LspApiTest.Contract.completed`
  as a `CompletionList`: incomplete, `foldl` of kind 3 with its detail and
  markdown documentation, then `forM` of kind 2 with plain documentation, a
  string, and a `textEdit` of 0:4-0:5; a `completionItem/resolve` is
  answered at once with the markdown documentation
  `LspApiTest.Contract.resolvedText`; `$/cancelRequest`, `didSave` and
  `didClose` are taken;
- `shutdown` is answered `null`, and `exit`, once both replies came,
  exits 0.

**Its verdict is its exit status.** Anything out of order exits 3: a
message before `initialize`'s, a document notice before `initialized`, a
reply to its requests other than the ones above or a second one, a
message of another method, `exit` before `shutdown` or before both
replies, or the end of its input first. The session then ends `exited 3`,
and the property that ends it, expecting `shutDown`, fails.

It reads a header with `read -r`, strips its carriage return, reads the
blank line, then exactly the body with `dd bs=1`; it writes each message
with its `Content-Length`, counted with `${#body}`, so every body it sends
is ASCII. It finds what a message is with `case` patterns over its text,
which depend on the crate writing a message's `jsonrpc`, `id`, `method`
and `params` in that order (`rust/src/jsonrpc.rs`), as it does: a crate
that changed that would fail the contract loudly, by that exit.

Not a Rust binary, which the Lean linked test would need a Cargo build
product of another gate task for; nor Python, which a Mac without the
developer tools lacks.
-/

namespace LspTest.ScriptedServer

/-- The script. -/
def script : String :=
  r#"CR=$(printf '\r')
recv() {
  IFS= read -r header || exit 3
  header=${header%"$CR"}
  case $header in 'Content-Length: '*) ;; *) exit 3 ;; esac
  length=${header#Content-Length: }
  IFS= read -r blank || exit 3
  [ -z "${blank%"$CR"}" ] || exit 3
  body=$(dd bs=1 count="$length" 2>/dev/null)
}
send() { printf 'Content-Length: %s\r\n\r\n%s' "${#1}" "$1"; }
id_of() { id=${body#*\"id\":}; id=${id%%,*}; }
uri='file:///work/example/Main.lean'
range() { printf '{"start":{"line":%s,"character":%s},"end":{"line":%s,"character":%s}}' "$1" "$2" "$3" "$4"; }
progress() { send '{"jsonrpc":"2.0","method":"$/lean/fileProgress","params":{"textDocument":{"uri":"'"$uri"'","version":'"$1"'},"processing":'"$2"'}}'; }
checked() {
  progress "$1" '[{"range":'"$(range 0 0 1 0)"',"kind":1}]'
  send '{"jsonrpc":"2.0","method":"textDocument/publishDiagnostics","params":{"uri":"'"$uri"'","version":'"$1"',"diagnostics":'"$2"'}}'
  progress "$1" '[]'
}
recv
case $body in *'"id":0,"method":"initialize"'*'"positionEncodings":["utf-8","utf-16"]'*) ;; *) exit 3 ;; esac
send '{"jsonrpc":"2.0","id":0,"result":{"capabilities":{"textDocumentSync":{"openClose":true,"change":2},"hoverProvider":true,"completionProvider":{"resolveProvider":true,"triggerCharacters":["."]}}}}'
recv
case $body in *'"method":"initialized"'*) ;; *) exit 3 ;; esac
send '{"jsonrpc":"2.0","id":"register_lean_watcher","method":"client/registerCapability","params":{"registrations":[]}}'
send '{"jsonrpc":"2.0","id":0,"method":"workspace/semanticTokens/refresh"}'
registered=
refreshed=
shut=
while :; do
  recv
  case $body in
    *'"id":"register_lean_watcher","result":null}')
      [ -z "$registered" ] || exit 3; registered=1 ;;
    *'"id":0,"error":{"code":-32601,'*)
      [ -z "$refreshed" ] || exit 3; refreshed=1 ;;
    *'"method":"textDocument/didOpen"'*'"version":1,'*)
      checked 1 '[{"range":'"$(range 0 15 0 18)"',"severity":1,"message":"type mismatch"}]' ;;
    *'"method":"textDocument/didChange"'*'"version":2}'*)
      checked 2 '[]' ;;
    *'"method":"textDocument/completion"'*)
      id_of
      send '{"jsonrpc":"2.0","id":'"$id"',"result":{"isIncomplete":true,"items":[{"label":"foldl","kind":3,"detail":"Nat","documentation":{"kind":"markdown","value":"Folds *left*."}},{"label":"forM","kind":2,"documentation":"Runs.","textEdit":{"range":'"$(range 0 4 0 5)"',"newText":"forM"}}]}}' ;;
    *'"method":"completionItem/resolve"'*)
      id_of
      send '{"jsonrpc":"2.0","id":'"$id"',"result":{"label":"foldl","documentation":{"kind":"markdown","value":"Folds a function over an array from the left."}}}' ;;
    *'"method":"textDocument/hover"'*)
      id_of
      send '{"jsonrpc":"2.0","id":'"$id"',"result":{"contents":{"kind":"markdown","value":"```lean\nx : Nat\n```"},"range":'"$(range 0 4 0 5)"'}}' ;;
    *'"method":"$/cancelRequest"'* | *'"method":"textDocument/didSave"'* | *'"method":"textDocument/didClose"'*) ;;
    *'"method":"shutdown"'*)
      [ -z "$shut" ] || exit 3
      id_of
      shut=1
      send '{"jsonrpc":"2.0","id":'"$id"',"result":null}' ;;
    '{"jsonrpc":"2.0","method":"exit"}')
      [ -n "$shut" ] && [ -n "$registered" ] && [ -n "$refreshed" ] || exit 3
      exit 0 ;;
    *) exit 3 ;;
  esac
done
"#

/-- The server, of the contract's language. -/
def server : LspApi.Server :=
  { language := LspApiTest.Contract.language, program := "/bin/sh", arguments := #["-c", script]
    root := { markers := #[] } }

/-- The command that runs the server in `directory`. -/
def command (directory : String) : Editor.Process.Command :=
  server.command directory

end LspTest.ScriptedServer
