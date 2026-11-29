import Editor.Markdown.Target
import Editor.RichText

/-!
# References and links in a conversation, made safe to follow

What in a conversation is a followable reference, and how a URL the agent
wrote is guarded before it is opened (agent-chat-interface phase 6;
`docs/design/agent-hosting.md`, "Following references and links"). Pure.

- **One rule for a reference.** A tool call's output text is read for
  references by the core's `Markdown.references`
  (`Editor/Markdown/Target.lean`, "A reference in text"), the same rule the
  rendered prompts and messages use: a bare `http(s)://` token, a
  `path:line[:column]` token, and the `path:line[:column]` that starts a
  `path:line:text` token (a grep or ripgrep `-n` line). Each shown row of
  an output text is read on its own (`outputLinks`), at the row's offsets.
- **Relative paths resolve against the conversation's workspace root.**
  An ACP session's working directory is its workspace root, since acp
  starts the agent there, so `cargo`'s `src/main.rs:4:18` and a relative
  grep line name files under it. With no root a relative reference is not
  linked, an absolute one is. A `..` that leaves the root is allowed:
  following only visits a file in the editor, as an absolute path in the
  same output could, and nothing is executed.
- **Never the system opener for a path.** A recognised `path:line` is a
  `.location`, visited in the editor through the jump list. A bare
  `file:` token is not linked at all: it is neither a web URL nor a
  location by the reference rule.
- **An agent's URL is shown and confirmed before it is opened.** Every
  `.url` target of agent-derived text, a rendered prompt's or message's
  description and a tool output's references, is made the command
  `agent-open-url <url>` (`openUrlName`; `guarded`, `guardUrls`). Following
  it asks `Open <url>? (y or n) ` (`openLabel`) with the whole destination,
  whatever the link's text said; its continuation,
  `agent-open-url-confirm` (`confirmUrlName`), opens the URL on `y` or
  `yes`, trimmed, in any case (`confirms`), and nothing on any other answer
  (`Acp/Conversation/OpenUrl.lean`). A location, a scheme reference
  (`rdm:task/x`, which a resolver follows inside the editor) and a command
  are kept as they are.

Pinned by `AcpTest.referencesChecks`.
-/

namespace Acp.Conversation.References

open Editor

/-- The name of the command a guarded URL link runs, `agent-open-url`: it
asks before the URL, its one argument, is opened. -/
def openUrlName : String :=
  "agent-open-url"

/-- The name of `agent-open-url`'s confirmation's continuation,
`agent-open-url-confirm`: its arguments are the answer and the URL. -/
def confirmUrlName : String :=
  "agent-open-url-confirm"

/-- `target` guarded (the module docs): a URL is the command
`agent-open-url` with that URL; any other target is as it is. -/
def guarded : LinkTarget → LinkTarget
  | .url url => .command { command := openUrlName, arguments := [.str url] }
  | target => target

/-- `rich` with every link's target guarded (`guarded`), its text, its
ranges and every other part as they were. -/
def guardUrls (rich : RichText) : RichText :=
  { rich with links := rich.links.map fun link => { link with target := guarded link.target } }

/-- The links of one shown row of a tool call's output, `row` with its
indent (the module docs): each reference the core's rule finds in it, at
the row's offsets, a relative path resolved against `root` and a URL
guarded. -/
def outputLinks (root : Option System.FilePath) (row : String) : Array Link :=
  (Markdown.references root row).map fun (start, stop, target) =>
    { start, stop, target := guarded target }

/-- The label of the prompt that asks before `url` is opened. -/
def openLabel (url : String) : String :=
  s!"Open {url}? (y or n) "

/-- Whether `answer` confirms: `y` or `yes`, trimmed and in any case. -/
def confirms (answer : String) : Bool :=
  let answer := answer.trimAscii.toString.toLower
  answer == "y" || answer == "yes"

end Acp.Conversation.References
