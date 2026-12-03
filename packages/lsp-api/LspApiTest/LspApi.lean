import Editor.Config.Packages
import LspApi
import LspApiTest.Check

/-!
# Model tests: `LspApi.lean`

`lspApiChecks`: the service's request vocabulary read back as it was
written, a malformed request refused, the server registration point a
choice by language, a server's command and its root's candidates, a
session's state as the fold of its events and its words, and a stop's and
a refusal's words. The test driver's root, `LspApiTest/Model.lean`, runs
them.
-/

namespace LspApiTest

open Editor
open LspApi

/-- A range of the first line, from `start` to `stop`. -/
def lineRange (start stop : Nat) : LspApi.Range :=
  { start := { line := 0, character := start }, stop := { line := 0, character := stop } }

/-- Every request the vocabulary has, with each notice and both changes. -/
def requests : List Request :=
  [.start 7 "/work/example" "lean", .next 3,
    .send 3 (.open "/work/example/Main.lean" 1 "def x := 1\n"),
    .send 3
      (.change "/work/example/Main.lean" 2 #[.whole "def x := 2\n", .edit (lineRange 4 5) "y"]),
    .send 3 (.change "/work/example/Main.lean" 3 #[]), .send 3 (.save "/work/example/Main.lean"),
    .send 3 (.close "/work/example/Main.lean"),
    .hover 3 "/work/example/Main.lean" { line := 2, character := 9 },
    .complete 3 4 "/work/example/Main.lean" { line := 0, character := 17 }, .resolve 3 5 4 2,
    .end 3]

/-- A package named `name` that registers each of `servers`. -/
def registering (name : String) (servers : List Server) : Package :=
  { name, setup := servers.forM Extension.add }

/-- The servers `packages` register, in registration order. -/
def registeredServers (packages : Array Package) : Array Server :=
  packages.flatMap fun package =>
    package.registered.extensions.filterMap fun (key, value) =>
      if key == TypeName.typeName Server then value.get? Server else none

/-- The lake rule: a root holds `lakefile.toml` or `lakefile.lean`. -/
def lakeRule : RootRule :=
  { markers := #["lakefile.toml", "lakefile.lean"] }

/-- The checks of `LspApi.lean`. -/
def lspApiChecks : List Check :=
  [{  name :=
        "every request of the service lsp, start, next, send with each notice and both changes, hover, complete, resolve and end, is read back as it was written"
      run := do
        let back := requests.map fun request => Request.ofPackage? request.toPackage
        saw (back == requests.map some) s!"{repr back}" },
    { name :=
        "a request of another service, an unknown operation, a missing or extra argument, a notice of an unknown kind and a change count that does not match are read as no request of the service"
      run := do
        let started := (Request.start 7 "/w" "lean").toPackage
        let changed := (Request.send 3 (.change "/w/a" 2 #[.whole "a"])).toPackage
        let malformed : List PackageRequest :=
          [{ started with service := "agents" }, { started with operation := "stop" },
            { started with arguments := started.arguments.dropLast },
            { started with arguments := started.arguments ++ [.nat 1] },
            { service := serviceName, operation := "next", arguments := [] },
            { service := serviceName, operation := "end", arguments := [.str "3"] },
            { service := serviceName, operation := "send",
              arguments := [.nat 3, .str "shout", .str "/w/a"] },
            { service := serviceName, operation := "send", arguments := [.nat 3, .str "save"] },
            { changed with arguments := changed.arguments.dropLast },
            { changed with arguments := changed.arguments ++ [.str "whole", .str "b"] },
            { service := serviceName, operation := "hover",
              arguments := [.nat 3, .str "/w/a", .nat 1] },
            { service := serviceName, operation := "complete",
              arguments := [.nat 3, .str "/w/a", .nat 1, .nat 2] },
            { service := serviceName, operation := "resolve",
              arguments := [.nat 3, .nat 4, .nat 5] }]
        let read := malformed.map Request.ofPackage?
        saw (read.all (·.isNone)) s!"{repr read}" },
    { name :=
        "the server registration point is a choice by language: the latest server of a language is chosen, a later server of another language is not, and a language nobody registered has none"
      run := do
        let first : Server := { language := "lean", program := "first", root := lakeRule }
        let second : Server := { language := "lean", program := "second", root := lakeRule }
        let other : Server :=
          { language := "rust", program := "rust-analyzer", root := { markers := #["Cargo.toml"] } }
        let servers := registeredServers #[registering "a" [first], registering "b" [second, other]]
        let chosen := (Server.choose servers "lean").map (·.program)
        saw
            (servers.size == 3 && chosen == some "second" &&
              (Server.choose servers "rust").map (·.program) == some "rust-analyzer" &&
              (Server.choose servers "json").isNone)
            s!"registered {servers.map (·.program)}, chosen {chosen}" },
    { name :=
        "a server's command runs its program with its arguments and environment in the root, and the message bound is sixteen mebibytes"
      run := do
        let server : Server :=
          { language := "lean", program := "lake", arguments := #["serve"]
            environment := { set := #[("A", "1")] }, root := lakeRule }
        let command := server.command "/work/example"
        saw
            (command ==
                { program := "lake", arguments := #["serve"],
                  environment := { set := #[("A", "1")] }
                  directory := "/work/example" } &&
              messageBound == 16777216)
            s!"{repr command}" },
    { name :=
        "a file's root candidates are its directory and then each parent, nearest first, up to the root directory"
      run := do
        let candidates := RootRule.candidates "/a/b/c.lean"
        let top := RootRule.candidates "/c.lean"
        saw (candidates == ["/a/b", "/a", "/"] && top == ["/"]) s!"{candidates}, {top}" },
    { name :=
        "a session's state is starting at first, a progress event sets checking or checked, its end stops it with why, and diagnostics and a hover leave it as it was"
      run := do
        let fold (events : List LspApi.Event) : SessionState :=
          events.foldl SessionState.after SessionState.initial
        let diagnostics : LspApi.Event := .diagnostics "/w/a" (some 1) .utf16 #[]
        let hover : LspApi.Event := .hover 1 .utf16 "" none
        let states :=
          [fold [], fold [diagnostics, hover], fold [.state .checking],
            fold [.state .checking, diagnostics], fold [.state .checking, .state .checked, hover],
            fold [.state .checked, .ended (.exited 1)], fold [.ended .shutDown, diagnostics]]
        saw
            (states ==
              [.starting, .starting, .checking, .checking, .checked, .stopped (.exited 1),
                .stopped .shutDown])
            s!"{repr states}" },
    { name := "a session's state is said in the mode line's four words"
      run := do
        let said :=
          [SessionState.starting, .checking, .checked, .stopped .shutDown].map SessionState.name
        saw (said == ["starting", "checking", "checked", "stopped"]) s!"{said}" },
    { name := "why a session stopped is said in words, each kind its own"
      run := do
        let said :=
          [Stop.describe .shutDown, Stop.describe (.exited 1), Stop.describe (.signalled 9),
            Stop.describe .messageTooLong, Stop.describe (.failed "gone"),
            Stop.describe (.protocolError "bad")]
        saw
            (said ==
              ["the session was shut down", "the language server exited 1",
                "the language server was ended by signal 9",
                "a message of the language server's was too long",
                "a read of the language server failed: gone",
                "the language server broke the protocol: bad"])
            s!"{said}" },
    { name :=
        "a refusal is said in words: a child's start by the process error's own words, a service's refusal with its reason, and a missing service by its name"
      run := do
        let child : ProcessError := .notFound "lake"
        let said :=
          [Refusal.describe (.child child), Refusal.describe (.service (.refused "no events")),
            Refusal.describe (.service (.noSuchService "lsp"))]
        saw (said == [child.describe, "refused: no events", "no service lsp"]) s!"{said}" }]

end LspApiTest
