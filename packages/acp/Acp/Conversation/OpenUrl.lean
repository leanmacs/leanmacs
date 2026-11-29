import Acp.Conversation.References
import Editor.Api
import Editor.Command.Call
import Editor.Link
import Editor.Links

/-!
# Opening an agent's URL, once it is confirmed

The two commands a guarded URL link of a conversation runs
(`Acp/Conversation/References.lean`; agent-chat-interface phase 6):

- **`agent-open-url <url>`** (`openUrlCommand`, `References.openUrlName`)
  refuses a text the core would not hand the system opener
  (`Link.urlScheme?`), saying ``agent-open-url: `<text>` is not a URL``
  with no prompt, and otherwise opens the prompt `Open <url>? (y or n) `
  (`References.openLabel`), the whole destination whatever the link's text
  said, whose continuation is the next command with the URL.
- **`agent-open-url-confirm <answer> <url>`** (`confirmUrlCommand`,
  `References.confirmUrlName`), the prompt's continuation, whose answer
  comes first: on `y` or `yes`, trimmed, in any case
  (`References.confirms`), it follows the URL as the core follows a URL
  link (`Links.followTarget`), so the URL reaches the core's job `url-open`
  exactly as an unguarded link's would; on any other answer it says
  `agent-open-url: did not open <url>`. A cancelled prompt runs no
  continuation, so nothing.

Neither has an ex name: the user reaches them through a link alone.
`Acp.setup` registers both (`Acp/Conversation.lean`, "The commands").

Pinned by `AcpTest.openUrlChecks`.
-/

namespace Acp.Conversation.OpenUrl

open Editor
open Acp.Conversation.References

/-- `agent-open-url` (the module docs): its one argument is the URL. -/
def openUrlCommand (call : Call) : EditorM Unit := do
  let .str url :: _ := call.arguments | return
  match Link.urlScheme? url with
  | none =>
    message s!"{openUrlName}: `{url}` is not a URL"
  | some _ =>
    if let .error refusal←
        prompt (openLabel url) { command := confirmUrlName, arguments := [.str url] } then
      message s!"{openUrlName}: {refusal.describe}"

/-- `agent-open-url-confirm` (the module docs): the answer, then the URL. -/
def confirmUrlCommand (call : Call) : EditorM Unit := do
  let .str answer :: .str url :: _ := call.arguments | return
  if confirms answer then
    Links.followTarget call (.url url)
  else
    message s!"{openUrlName}: did not open {url}"

end Acp.Conversation.OpenUrl
