import Lsp.Codec
import LspTest.Check

/-!
# Model tests: `Lsp/Codec.lean`

`codecChecks`: the golden lines of the crate's encoding, the same literals
as `rust/src/reply.rs`'s tests, decoded into `lsp-api`'s events and
replies; a line that does not decode refused, never a panic; the replies
read back as the request they answer; and a change's list written as the
crate's `changes_of` reads it, the same text as its test. The test
driver's root, `LspTest/Model.lean`, runs them.
-/

namespace LspTest

open LspApi
open Lsp.Codec

/-- A range of the first line, from `start` to `stop`. -/
def firstLine (start stop : Nat) : LspApi.Range :=
  { start := { line := 0, character := start }, stop := { line := 0, character := stop } }

/-- The golden lines and the events they decode to: the same literals as
`reply.rs`'s `each_event_encodes_to_its_golden_line`. -/
def goldenEvents : List (String × LspApi.Event) :=
  [("diagnostics\tpath=/work/example/Main.lean\tversion=1\tencoding=utf16\titem.severity=error\titem.startLine=0\titem.startCharacter=15\titem.stopLine=0\titem.stopCharacter=18\titem.message=type mismatch\\n  \"a\"\titem.source=Lean 4",
      .diagnostics "/work/example/Main.lean" (some 1) .utf16
        #[{ range := firstLine 15 18, message := "type mismatch\n  \"a\"",
            source := some "Lean 4" }]),
    ("diagnostics\tpath=/work/example/Other.lean\tencoding=utf8\titem.severity=warning\titem.startLine=0\titem.startCharacter=0\titem.stopLine=0\titem.stopCharacter=1\titem.message=unused\titem.code=42\titem.severity=hint\titem.startLine=0\titem.startCharacter=2\titem.stopLine=0\titem.stopCharacter=3\titem.message=a\\tb",
      .diagnostics "/work/example/Other.lean" none .utf8
        #[{ range := firstLine 0 1, severity := .warning, message := "unused", code := some "42" },
          { range := firstLine 2 3, severity := .hint, message := "a\tb" }]),
    ("diagnostics\tpath=/work/example/Main.lean\tversion=2\tencoding=utf16",
      .diagnostics "/work/example/Main.lean" (some 2) .utf16 #[]),
    ("diagnostics\tpath=/work/example/Main.lean\tencoding=utf16\titem.severity=information\titem.startLine=0\titem.startCharacter=0\titem.stopLine=0\titem.stopCharacter=0\titem.message=",
      .diagnostics "/work/example/Main.lean" none .utf16
        #[{ range := firstLine 0 0, severity := .information, message := "" }]),
    ("hover\trequest=2\tencoding=utf16\tcontents=```lean\\nx : Nat\\n```\tstartLine=0\tstartCharacter=4\tstopLine=0\tstopCharacter=5",
      .hover 2 .utf16 "```lean\nx : Nat\n```" (some (firstLine 4 5))),
    ("hover\trequest=3\tencoding=utf8\tcontents=", .hover 3 .utf8 "" none),
    ("completion\tticket=4\tencoding=utf16\tincomplete=false\titem.label=foldl\titem.kind=3\titem.detail=Nat -> Nat\titem.format=markdown\titem.documentation=Folds *left*.\\nMore.\titem.text=foldl\titem.startLine=0\titem.startCharacter=15\titem.stopLine=0\titem.stopCharacter=17\titem.label=forM\titem.text=forM",
      .completion 4 .utf16
        {
          items :=
            #[{ label := "foldl", kind := LspApi.Completion.Kind.ofNumber? 3
                detail := some "Nat -> Nat",
                documentation := some (.markdown "Folds *left*.\nMore.")
                text := "foldl", edit := some (firstLine 15 17) },
              { label := "forM", text := "forM" }] }),
    ("completion\tticket=5\tencoding=utf8\tincomplete=true",
      .completion 5 .utf8 { incomplete := true }),
    ("resolved\tticket=6\tformat=markdown\tdocumentation=Folds *left*.\\nMore.",
      .resolved 6 (some (.markdown "Folds *left*.\nMore."))),
    ("resolved\tticket=7\tformat=plaintext\tdocumentation=Nat", .resolved 7 (some (.plain "Nat"))),
    ("resolved\tticket=8", .resolved 8 none), ("state\tprogress=checking", .state .checking),
    ("state\tprogress=checked", .state .checked), ("stopped\thow=shutDown", .ended .shutDown),
    ("stopped\thow=exited\tcode=3", .ended (.exited 3)),
    ("stopped\thow=signalled\tsignal=9", .ended (.signalled 9)),
    ("stopped\thow=messageTooLong", .ended .messageTooLong),
    ("stopped\thow=failed\twords=gone", .ended (.failed "gone")),
    ("stopped\thow=protocolError\twords=not JSON", .ended (.protocolError "not JSON"))]

/-- The reason of `reply`, if it is a refusal. -/
def refusalOf (reply : Editor.PackageReply) : Option String :=
  match reply with
  | .error (.refused reason) => some reason
  | _ => none

/-- Whether `reply` is a refusal. -/
def isRefused (reply : Editor.PackageReply) : Bool :=
  (refusalOf reply).isSome

/-- The value of type `α` `reply` holds, if it holds one. -/
def valueOf (α : Type) [TypeName α] (reply : Editor.PackageReply) : Option α :=
  match reply with
  | .ok value => value.get? α
  | .error _ => none

/-- The checks of the codec. -/
def codecChecks : List Check :=
  [{  name :=
        "each golden line of the crate's encoding decodes to its event, escapes undone, lists in order, optional fields absent"
      run := do
        let wrong := goldenEvents.filter fun (line, event) => (event? line).toOption != some event
        saw wrong.isEmpty s!"{wrong.map fun (line, _) => (line, repr (event? line))}" },
    { name :=
        "stopped reads as each of lsp-api's stops, so the end's reply ended and the session's last event never read as each other"
      run := do
        let stops :=
          goldenEvents.filterMap fun (line, event) =>
            match event with
            | .ended stop => some (line, stop)
            | _ => none
        let ended := ended? "stopped\thow=shutDown"
        let stopped := event? "ended"
        saw
            (stops.length == 6 && ended.toOption.isNone && stopped.toOption.isNone &&
              (ended? "ended").toOption.isSome)
            s!"{stops.length} stops, ended {repr ended.toOption}, stopped {repr stopped.toOption}" },
    { name :=
        "the golden started, sent, asked, ended and refused lines decode to their replies, and a batch's lines to its events"
      run := do
        let started := started? "started\tsession=1\tencoding=utf16\tsync=incremental"
        let full := started? "started\tsession=2\tencoding=utf8\tsync=full"
        let batch := batch? "state\tprogress=checking\nstopped\thow=shutDown"
        saw
            (started.toOption == some { session := 1, encoding := .utf16, sync := .incremental } &&
              full.toOption == some { session := 2, encoding := .utf8, sync := .full } &&
              (sent? "sent").toOption == some {} &&
              (asked? "asked\trequest=7").toOption == some { request := 7 } &&
              (ended? "ended").toOption == some {} &&
              refusal? "refused\treason=no\\nsuch" == some "no\nsuch" &&
              batch.toOption == some { events := #[.state .checking, .ended .shutDown] })
            s!"started {repr started}, batch {repr batch}" },
    { name :=
        "a line that does not decode is refused, never a panic: a bad escape, an unknown kind, a missing field, a field out of order, an extra field, a number that is not one, a flag that is not one, a completion kind past 25, a documentation format of no known name, an empty batch"
      run := do
        let bad :=
          ["state\tprogress=checking\\q", "shout\ttext=a", "hover\trequest=1\tencoding=utf16",
            "hover\tencoding=utf16\trequest=1\tcontents=", "state\tprogress=checked\textra=1",
            "hover\trequest=one\tencoding=utf16\tcontents=", "stopped\thow=sideways",
            "state\tprogress", "diagnostics\tpath=/a\tencoding=utf32",
            "diagnostics\tpath=/a\tencoding=utf16\titem.severity=fatal\titem.startLine=0\titem.startCharacter=0\titem.stopLine=0\titem.stopCharacter=0\titem.message=",
            "hover\trequest=1\tencoding=utf16\tcontents=\tstartLine=0",
            "completion\tticket=1\tencoding=utf16\tincomplete=maybe",
            "completion\tticket=1\tencoding=utf16\tincomplete=false\titem.label=a\titem.kind=26\titem.text=a",
            "completion\tticket=1\tencoding=utf16\tincomplete=false\titem.label=a",
            "resolved\tticket=1\tformat=html\tdocumentation=a",
            "resolved\tticket=1\tformat=markdown"]
        let decoded := bad.map event?
        saw
            (decoded.all (·.toOption.isNone) && (batch? "").toOption.isNone &&
              (started? "started\tsession=1\tencoding=utf16\tsync=sideways").toOption.isNone &&
              (sent? "sent\textra=1").toOption.isNone)
            s!"{decoded.map (·.toOption.isSome)}" },
    { name :=
        "a reply reads back as the request it answers: start's session, next's batch, send's sent, hover's number, end's ended, a refusal's reason, and a line of another kind refused"
      run := do
        let started := reply (.start 3 "/w" "lean") "started\tsession=1\tencoding=utf16\tsync=full"
        let next := reply (.next 1) "state\tprogress=checked"
        let sent := reply (.send 1 (.save "/w/Main.lean")) "sent"
        let asked :=
          reply (.hover 1 "/w/Main.lean" { line := 0, character := 4 }) "asked\trequest=2"
        let ended := reply (.«end» 1) "ended"
        let refused := reply (.«end» 1) "refused\treason=the session 1 has ended"
        let crossed := reply (.«end» 1) "sent"
        let crossedNext := reply (.next 1) "ended"
        saw
            ((valueOf Started started).map (·.session) == some 1 &&
              valueOf Batch next == some { events := #[.state .checked] } &&
              (valueOf Sent sent).isSome &&
              valueOf Asked asked == some { request := 2 } &&
              (valueOf Ended ended).isSome &&
              refusalOf refused == some "the session 1 has ended" &&
              isRefused crossed &&
              isRefused crossedNext)
            s!"crossed {isRefused crossed}, {isRefused crossedNext}" },
    { name :=
        "a change's list is written one change a line as the crate reads it, its values escaped: the same text as reply.rs's test"
      run := do
        let text := changesText #[.whole "def x : Nat := 1\n", .edit (firstLine 15 18) "\t1"]
        saw
            (text ==
                "whole\ttext=def x : Nat := 1\\n\nedit\tstartLine=0\tstartCharacter=15\tstopLine=0\tstopCharacter=18\ttext=\\t1" &&
              changesText #[] == "")
            s!"{repr text}" }]

end LspTest
