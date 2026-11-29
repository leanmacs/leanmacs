import Acp.Conversation.References
import AcpTest.Check

/-!
# Model tests: `Acp/Conversation/References.lean`

`referencesChecks`: every URL target of an agent's description made the
open-url command with its destination and every other target kept
(`guardUrls`); a tool output row's references resolved against the
conversation's root at the row's offsets, a URL among them guarded, a
relative one unlinked with no root, and a bare `file:` URL not linked
(`outputLinks`); and the confirmation's label and the answers that confirm
(`openLabel`, `confirms`). Agent-chat-interface phase 6. The test driver's
root, `AcpTest/Model.lean`, runs them.
-/

namespace AcpTest

open Editor
open Acp.Conversation.References

/-- The checks of `Acp/Conversation/References.lean`. -/
def referencesChecks : List Check :=
  [{  name :=
        "guardUrls makes every URL target the open-url command with that URL and leaves every other target as it is"
      run := do
        let command : Invocation := { command := "agent-follow-call", arguments := [.str "c"] }
        let rich : RichText :=
          { text := "a url, a place, a ref and a command"
            spans := #[{ start := 0, stop := 5, face := ⟨"text.link"⟩ }]
            links :=
              #[{ start := 2, stop := 5, target := .url "https://e.x/a" },
                { start := 9, stop := 14, target := .location "/a/b.rs" 2 0 },
                { start := 18, stop := 21, target := .reference "rdm" "task/x" },
                { start := 28, stop := 35, target := .command command }] }
        let guarded := guardUrls rich
        let expected : Array LinkTarget :=
          #[.command { command := openUrlName, arguments := [.str "https://e.x/a"] },
            .location "/a/b.rs" 2 0, .reference "rdm" "task/x", .command command]
        saw
            (guarded.links.map (·.target) == expected &&
              guarded.links.map (fun link => (link.start, link.stop)) ==
                rich.links.map (fun link => (link.start, link.stop)) &&
              { guarded with links := rich.links } == rich)
            s!"{repr guarded.links}" },
    { name :=
        "outputLinks gives each reference of an output row, resolved against the root, at the row's offsets, a URL guarded"
      run := do
        let row := "  notes.txt:3: gamma see https://x.y/a"
        let url := "  notes.txt:3: gamma see ".utf8ByteSize
        let links := outputLinks (some "/work/example") row
        let expected : Array Link :=
          #[{ start := 2, stop := 2 + "notes.txt:3".utf8ByteSize
              target := .location "/work/example/notes.txt" 2 0 },
            { start := url, stop := url + "https://x.y/a".utf8ByteSize
              target := .command { command := openUrlName, arguments := [.str "https://x.y/a"] } }]
        saw (links == expected) s!"{repr links}" },
    { name := "with no root a relative reference in output is not linked, an absolute one is"
      run := do
        let links := outputLinks none "  notes.txt:3: x /work/a.rs:2:fn"
        let start := "  notes.txt:3: x ".utf8ByteSize
        saw
            (links ==
              #[{ start, stop := start + "/work/a.rs:2".utf8ByteSize
                  target := .location "/work/a.rs" 1 0 }])
            s!"{repr links}" },
    { name := "a bare file: URL in output is not linked"
      run := do
        let links := outputLinks (some "/work/example") "  file:///tmp/x.command"
        saw links.isEmpty s!"{repr links}" },
    { name := "confirms is y or yes, trimmed, in any case"
      run :=
        saw
          (confirms " Yes " && confirms "y" && !confirms "n" && !confirms "" && !confirms "yess" &&
            openLabel "https://e.x/a" == "Open https://e.x/a? (y or n) ")
          s!"{openLabel "https://e.x/a"}" }]

end AcpTest
