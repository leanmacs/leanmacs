# Markdown fixtures

Each fixture is a pair: a Markdown text, `<case>.md`, and the layers the
library answers of it parsed once for a rendered view,
`<case>.layers.json` (`lean/Editor/Markdown/Cases.lean`). The Lean model of
the syntax tree port answers each text its canned layers, so the renderer's
and the rendered view's tests (`lean/ModelTest/Editor/Markdown/`) run on
the library's real parses with no Rust; `contract-test`
(`ContractTest.markdownCaseChecks`) holds the library to answer each text
exactly the layers checked in beside it.

| Fixture | What it holds |
|---|---|
| `prose.md` | paragraphs, a soft break, a hard break of two spaces and one of a backslash, emphasis, strong, a code span, two escapes and inline HTML |
| `headings.md` | ATX headings of levels 1 to 6 and a setext heading of each level |
| `code.md` | a `rust` fence, a `json` fence, a fence in a language no grammar has, an indented block, and a fence inside a list item |
| `table.md` | a header, three body rows, one of them with a missing cell, and a code span in a cell |
| `links.md` | inline links to a URL, an `rdm:` reference, an absolute `path:line` and a relative `path:line:column`; an autolink, an email autolink, a bare URL, a `path:line` in prose and in a code span, an image, an image inside a link (a badge), and a reference link with its definition |
| `folds.md` | headings of levels 1, 2, 3, 2 and 1, and three fences, the last of them empty |
| `lists.md` | a bullet list with a nested list, an ordered list, a block quote with a nested quote, and a thematic break |
| `view.md` | a heading, a paragraph with emphasis, a link and a `path:line`, and a fence: what the rendered view's checks write into a buffer |
| `stream.md` | a whole streamed document: a heading, a paragraph, a fence, a table and a paragraph with a relative link |
| `stream-head.md` | its first chunk, cut mid-paragraph: what the first render parses |
| `stream-tail-1.md` ... `stream-tail-3.md` | the tails each later chunk has parsed: the last block so far and the chunk, cut inside an open fence the next chunk closes and in a table that gains a row |
| `empty.md` | the empty document, of no block: what a reply streamed from nothing renders first |
| `reply-head.md` | a reply's first chunk, one unfinished paragraph: what its first append to the empty render parses |
| `reply.md` | the whole reply, the paragraph finished and a table after it: what the append to `reply-head.md`'s one block parses, its tail being the whole source |
| `agent-reply.md` | a reply recorded from a Claude Code session, trimmed: a paragraph with emphasis, a code span and a link, a `rust` fence and a two-column table of three rows: what a conversation's message renders, in the core's checks and `acp`'s |
| `agent-file-links.md` | a message an agent could write whose link texts hide `file:` URLs, as an inline link, an autolink and an image, beside an `https` link: what the core's checks render with `file:` URLs as URLs and as locations, and what `acp`'s checks show a conversation never hands the system opener |

The fixtures are read by the model test kit's `Editor.Test.Markdown`
(`lean/Editor/Test/Markdown.lean`), which the core's checks and a
package's tests import. The stream's chunks are
`Editor.Test.Markdown.streamChunks`, and the reply's `replyChunks`; the
tails are what `Markdown.Doc.tail` asks after each.

## Refreshing a layers file

When the library's answer changes (a grammar, a rendered query or the
injection rule), `contract-test` fails the fixture's check and prints the
library's answer as a layers file, between `contract-test: the library's
layers of tests/markdown/<case>.md:` and `contract-test: end of <case>`.
Read it before checking it in: each capture should name the node it says.

Lake does not track a file read with `include_str`: a build after a fixture
changes keeps the modules that read it as they were. Remove their traces,
`lean/.lake/build/lib/lean/ContractTest/Editor/Markdown/Cases.trace` and
`lean/.lake/build/lib/lean/Editor/Test/Markdown.trace`, so the next
build reads the fixtures again. A clean checkout, as the gate's, always
reads them.
