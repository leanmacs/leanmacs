import Editor.Link
import Editor.Markdown.Target
import ModelTest.Check

/-!
# Model tests: `Editor/Markdown/Target.lean`

The model tests of `Editor/Markdown/Target.lean`: `markdownTargetChecks`. The
root module `ModelTest` runs them; its module doc says what each shows.
-/

namespace ModelTest

open Editor
open Editor.Markdown

/-- The root the target checks resolve relative paths against. -/
def targetRoot : System.FilePath :=
  "/work"

/-- The checks of what a Markdown destination and a bare reference name
(`Editor/Markdown/Target.lean`). -/
def markdownTargetChecks : List Check :=
  [{  name := "a destination in each web scheme, in any case, is a URL as it is"
      run :=
        pure <|
          ["https://x.y/a", "http://x.y", "mailto:me@x.y", "ftp://x.y/f", "file:///etc/hosts",
                "HTTPS://X.Y"].all
            fun url => targetOf none url == some (.url url) },
    { name := "a destination in any other scheme is a reference in it, for its resolver"
      run :=
        pure <|
          targetOf none "rdm:task/x" == some (.reference "rdm" "task/x") &&
            targetOf none "a:1" == some (.reference "a" "1") },
    { name :=
        "an absolute path is a location as it is, with or without a root, its line and column made rows and columns from 0"
      run :=
        pure <|
          targetOf none "/etc/hosts" == some (.location "/etc/hosts" 0 0) &&
            targetOf (some targetRoot) "/etc/hosts:3" == some (.location "/etc/hosts" 2 0) &&
            targetOf none "/a/b.rs:12:5" == some (.location "/a/b.rs" 11 4) },
    { name := "a relative path is resolved against the root, and with no root is not linked"
      run :=
        pure <|
          targetOf (some targetRoot) "src/main.rs:12:5" ==
              some (.location (targetRoot / "src/main.rs") 11 4) &&
            targetOf (some targetRoot) "images/logo.png" ==
              some (.location (targetRoot / "images/logo.png") 0 0) &&
            targetOf none "src/main.rs:12:5" == none &&
            targetOf none "images/logo.png" == none },
    { name := "a path whose name holds a dot and a line is a location, not a scheme"
      run :=
        pure <|
          targetOf (some targetRoot) "README.md:4" ==
            some (.location (targetRoot / "README.md") 3 0) },
    { name :=
        "a destination in angle brackets is read without them: a path with a blank is a location, and a URL a URL"
      run :=
        pure <|
          targetOf (some targetRoot) "<a b.md>" == some (.location (targetRoot / "a b.md") 0 0) &&
            targetOf (some targetRoot) "<https://x>" == some (.url "https://x") &&
            targetOf (some targetRoot) "<src/a.rs:3>" ==
              some (.location (targetRoot / "src/a.rs") 2 0) },
    { name :=
        "a path's fragment or query is left out before its line is read, and a reference's and a URL's are kept"
      run :=
        pure <|
          targetOf (some targetRoot) "x.md#sec" == some (.location (targetRoot / "x.md") 0 0) &&
            targetOf (some targetRoot) "x.md:3#sec" == some (.location (targetRoot / "x.md") 2 0) &&
            targetOf (some targetRoot) "docs/a.md?raw=1" ==
              some (.location (targetRoot / "docs/a.md") 0 0) &&
            targetOf (some targetRoot) "/a/b.md:2:4#x" == some (.location "/a/b.md" 1 3) &&
            targetOf none "rdm:src/a.lean@abc#L3" == some (.reference "rdm" "src/a.lean@abc#L3") &&
            targetOf none "https://x.y/a#b" == some (.url "https://x.y/a#b") &&
            targetOf (some targetRoot) "?q" == none },
    { name := "a backslash escape in a destination is its character"
      run :=
        pure <|
          targetOf (some targetRoot) "a\\_b\\(1\\).md" ==
              some (.location (targetRoot / "a_b(1).md") 0 0) &&
            targetOf (some targetRoot) "a\\b.md" == some (.location (targetRoot / "a\\b.md") 0 0) },
    { name := "an empty destination and one to a heading of the same document are not linked"
      run :=
        pure <|
          targetOf (some targetRoot) "" == none && targetOf (some targetRoot) "#top" == none },
    { name :=
        "a bare http or https token in text is a URL, its trailing punctuation dropped, and a scheme alone is not"
      run :=
        pure <|
          references none "see https://x.y/a. and (http://b.c)!" ==
              #[(4, 17, .url "https://x.y/a"), (24, 34, .url "http://b.c")] &&
            references none "https:// alone" == #[] },
    { name :=
        "a path:line token is a location, a path:line:column one too, and its trailing punctuation is dropped"
      run :=
        pure <|
          references (some targetRoot) "at src/a.rs:12, and /b/c.lean:3:9." ==
            #[(3, 14, .location (targetRoot / "src/a.rs") 11 0),
              (20, 33, .location "/b/c.lean" 2 8)] },
    { name :=
        "a token whose path holds no slash or dot, or a colon, or whose line or column is not a whole number of at least 1, is not a location"
      run :=
        pure <|
          references (some targetRoot) "a:1 https://x:80 x/y:0 x/y:3:0 x/y:z a:b:c.rs:1 x.rs:-1" ==
            #[(4, 16, .url "https://x:80")] },
    { name :=
        "a path:line or path:line:column token followed by a colon and text is a location over its path and line"
      run :=
        pure <|
          let text := "src/a.rs:12:fn main() /b/c.lean:3:9:let x"
          let start := "src/a.rs:12:fn main() ".utf8ByteSize
          references (some targetRoot) text ==
            #[(0, "src/a.rs:12".utf8ByteSize, .location (targetRoot / "src/a.rs") 11 0),
              (start, start + "/b/c.lean:3:9".utf8ByteSize, .location "/b/c.lean" 2 8)] },
    { name :=
        "a path:line token followed by text with colons of its own is a location over its path and line, and one whose column is 0 is not linked"
      run :=
        pure <|
          references (some targetRoot) "src/a.rs:12:std::io a.rs:3:0:let" ==
            #[(0, "src/a.rs:12".utf8ByteSize, .location (targetRoot / "src/a.rs") 11 0)] },
    { name :=
        "a path:line or path:line:column token followed by a colon and text that starts with a digit but is no whole number is a location over its path and line"
      run :=
        pure <|
          let text := "app.log:120:2026-11-29 x/y:3:0z c.py:12:3.14 a.rs:3:5:2026-11-29"
          let second := "app.log:120:2026-11-29 ".utf8ByteSize
          let third := "app.log:120:2026-11-29 x/y:3:0z ".utf8ByteSize
          let fourth := "app.log:120:2026-11-29 x/y:3:0z c.py:12:3.14 ".utf8ByteSize
          references (some targetRoot) text ==
            #[(0, "app.log:120".utf8ByteSize, .location (targetRoot / "app.log") 119 0),
              (second, second + "x/y:3".utf8ByteSize, .location (targetRoot / "x/y") 2 0),
              (third, third + "c.py:12".utf8ByteSize, .location (targetRoot / "c.py") 11 0),
              (fourth, fourth + "a.rs:3:5".utf8ByteSize, .location (targetRoot / "a.rs") 2 4)] },
    { name :=
        "a path:line or path:line:column token followed by a colon and a whole number, or by a colon alone, is read as before"
      run :=
        pure <|
          let start := "x/y:3:0 a.rs:3:5:6 ".utf8ByteSize
          references (some targetRoot) "x/y:3:0 a.rs:3:5:6 a.rs:3:" ==
            #[(start, start + "a.rs:3".utf8ByteSize, .location (targetRoot / "a.rs") 2 0)] },
    { name := "a relative path:line token with no root is not linked"
      run := pure <| references none "src/a.rs:12" == #[] },
    { name := "a reference after multibyte text is at its byte offset"
      run :=
        pure <|
          references (some targetRoot) "é漢 src/a.rs:2" ==
            #[(6, 16, .location (targetRoot / "src/a.rs") 1 0)] },
    { name :=
        "a file: URL, in any case, with an empty host or localhost, names the location of its absolute path, its line read and its fragment and query left out"
      run :=
        pure <|
          fileLocation? "file:///tmp/x.command" == some (.location "/tmp/x.command" 0 0) &&
            fileLocation? "FILE://LocalHost/a/b.lean:3:2" == some (.location "/a/b.lean" 2 1) &&
            fileLocation? "file:/a/b.md#sec" == some (.location "/a/b.md" 0 0) &&
            fileLocation? "File:///a/b.md?raw=1" == some (.location "/a/b.md" 0 0) },
    { name :=
        "a file: URL of another host, or of no absolute path, and a URL in another scheme name no location"
      run :=
        pure <|
          fileLocation? "file://server/share/x.app" == none && fileLocation? "file:a.md" == none &&
            fileLocation? "file://" == none &&
            fileLocation? "file:" == none &&
            fileLocation? "https://x.y/a.md" == none },
    { name := "with file: URLs followed as URLs every target is kept as it is"
      run :=
        pure <|
          let targets : List LinkTarget :=
            [.url "file:///tmp/x.command", .url "https://x.y", .location "/a" 0 0,
              .reference "rdm" "task/x"]
          targets.all fun target => FileUrls.url.follow target == some target },
    { name :=
        "with file: URLs followed as locations a file: URL is its path's location or not linked, never a URL, and every other target is kept as it is"
      run :=
        pure <|
          FileUrls.location.follow (.url "file:///tmp/x.command") ==
              some (.location "/tmp/x.command" 0 0) &&
            FileUrls.location.follow (.url "FILE:///tmp/y.app") ==
              some (.location "/tmp/y.app" 0 0) &&
            FileUrls.location.follow (.url "file://server/x.app") == none &&
            FileUrls.location.follow (.url "https://x.y") == some (.url "https://x.y") &&
            FileUrls.location.follow (.url "mailto:me@x.y") == some (.url "mailto:me@x.y") &&
            FileUrls.location.follow (.location "/a" 1 2) == some (.location "/a" 1 2) &&
            FileUrls.location.follow (.reference "rdm" "task/x") ==
              some (.reference "rdm" "task/x") }]

end ModelTest
