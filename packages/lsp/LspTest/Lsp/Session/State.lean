import Lsp.Session.State
import LspTest.Check
import LspTest.Support.Session

/-!
# Model tests: `Lsp/Session/State.lean`

`sessionStateChecks`: a session's record as pure functions: the fold of a
run's events; a crash count of 1, then 2, each starting a new run; the third
in a row stopping the session and saying why once; `checked` resetting the
count; a refusal of the child stopping at once and one of the service
counted; an end while `ending` dropping the record, or starting a fresh run
for a buffer attached since; `lsp-restart`'s new run of a stopped,
starting, started or ending session, its crash count 0, an end of the old
run coming to nothing; the last close of a started session queuing
the close and then the end, of one not started cancelling its job, and of a
stopped one dropping it; the outbox in order with its sender's flag; a
report read against its version, the older ones released; and the bound on
the versions kept. The test driver's root, `LspTest/Model.lean`, runs them.
-/

namespace LspTest

open LspApi
open Lsp.Session

/-- `record` after the ends `endings` of its run in turn, each of the run
it is at then, with every outcome. -/
def endedIn (record : Record) (endings : List Ending) : Record × Array Outcome :=
  endings.foldl
    (fun (record, outcomes) ending =>
      let (record, outcome, _) := record.ended record.run ending
      (record, outcomes.push outcome))
    (record, #[])

/-- A crash: the server exited 1. -/
def exited : Ending :=
  .stop (.exited 1)

/-- The checks of a session's record. -/
def sessionStateChecks : List Check :=
  [{  name := "a run's progress is lsp-api's fold of its events, and its word the mode line's"
      run :=
        pure <|
          let record := startedRecord.afterBatch { events := #[.state .checking] }
          let done :=
            record.afterBatch
              { events := #[.diagnostics mainPath (some 1) .utf16 #[], .state .checked] }
          startedRecord.stateName == "starting" && record.stateName == "checking" &&
            done.stateName == "checked" &&
            done.words? == none },
    { name :=
        "a first crash and a second each start a new run, the count 1 then 2, the documents to be opened again and their snapshots released"
      run :=
        pure <|
          let (once, outcome, released) := startedRecord.ended 1 exited
          let (twice, again, _) := once.ended 2 exited
          outcome == .restart && once.crashes == 1 && once.run == 2 && once.phase == .starting &&
            once.progress == .starting &&
            once.documents.all (!·.opened) &&
            released == #[7] &&
            again == .restart &&
            twice.crashes == 2 &&
            twice.run == 3 },
    { name :=
        "the third crash in a row stops the session, saying why once, and a later end says nothing"
      run :=
        pure <|
          let (stopped, outcomes) := endedIn startedRecord [exited, exited, exited]
          let (after, later, _) := stopped.ended stopped.run exited
          outcomes == #[.restart, .restart, .stop "the language server exited 1"] &&
            stopped.stateName == "stopped" &&
            stopped.words? == some "the language server exited 1" &&
            later == .nothing &&
            after == stopped },
    { name := "a checked progress resets the crash count, so two crashes more start a fourth run"
      run :=
        pure <|
          let (once, _) := endedIn startedRecord [exited]
          let checked := { once with phase := .started answered }.afterEvent (.state .checked)
          let (after, outcomes) := endedIn checked [exited, exited]
          checked.crashes == 0 && outcomes == #[.restart, .restart] && after.run == 4 &&
            after.crashes == 2 },
    { name :=
        "a refusal of the child stops the session at once; a refusal of the service is a crash"
      run :=
        pure <|
          let (child, outcome, _) := startedRecord.ended 1 (.child "no such program")
          let (service, counted, _) := startedRecord.ended 1 (.service "refused: initialize")
          outcome == .stop "no such program" && child.phase == .stopped "no such program" &&
            counted == .restart &&
            service.crashes == 1 },
    { name := "an end of an older run changes nothing"
      run :=
        pure <|
          let (after, outcome, released) := startedRecord.ended 7 exited
          after == startedRecord && outcome == .nothing && released.isEmpty },
    { name :=
        "the last close of a started session queues the document's close and then the end, which a send of the ending session takes; an end then drops the record"
      run :=
        pure <|
          let (ending, closed, released) := startedRecord.close 1
          let (_, outcome, _) := ending.ended 1 exited
          closed == .ending && ending.phase == .ending answered && released == #[7] &&
            ending.outbox == #[.notice (.close mainPath), .end] &&
            (ending.toSend.map (·.2)) == some (1, #[.notice (.close mainPath), .end]) &&
            outcome == .drop },
    { name :=
        "a buffer attached while ending waits, and the end starts a fresh run for it with a crash count of 0"
      run :=
        pure <|
          let (ending, _, _) := { startedRecord with crashes := 2 }.close 1
          let (waiting, now) := ending.attach 2 "/work/example/Other.lean"
          let (fresh, outcome, _) := waiting.ended 1 (.stop .shutDown)
          !now && outcome == .restart && fresh.crashes == 0 && fresh.run == 2 &&
            fresh.documents.map (·.buffer) == #[2] },
    { name :=
        "lsp-restart of a stopped session starts a new run, its crash count 0, its documents to be opened again"
      run :=
        pure <|
          let (stopped, _) := endedIn startedRecord [exited, exited, exited]
          let (fresh, released) := stopped.restartAsked
          let (_, again) := endedIn fresh [exited, exited, exited]
          fresh.run == stopped.run + 1 && fresh.phase == .starting && fresh.progress == .initial &&
            fresh.crashes == 0 &&
            fresh.documents.all (!·.opened) &&
            fresh.documents.size == stopped.documents.size &&
            fresh.words? == none &&
            released.isEmpty &&
            again == #[.restart, .restart, .stop "the language server exited 1"] },
    { name :=
        "lsp-restart of a starting session starts a new run, its crash count 0, and an end of the old run comes to nothing"
      run :=
        pure <|
          let starting : Record :=
            { key := leanKey, crashes := 1, documents := #[{ buffer := 1, path := mainPath }] }
          let (fresh, released) := starting.restartAsked
          let (after, outcome, _) := fresh.ended 1 exited
          fresh.run == 2 && fresh.phase == .starting && fresh.crashes == 0 &&
            fresh.documents.map (·.buffer) == #[1] &&
            released.isEmpty &&
            outcome == .nothing &&
            after == fresh },
    { name :=
        "lsp-restart of a started session starts a new run, its outbox and snapshots dropped, and an end of the old run comes to nothing"
      run :=
        pure <|
          let queued := { startedRecord with crashes := 2 }.queue (.notice (.save mainPath))
          let (fresh, released) := { queued with sending := true }.restartAsked
          let (after, outcome, _) := fresh.ended 1 exited
          fresh.run == 2 && fresh.phase == .starting && fresh.crashes == 0 &&
            fresh.outbox.isEmpty &&
            !fresh.sending &&
            fresh.documents.all (!·.opened) &&
            released == #[7] &&
            outcome == .nothing &&
            after == fresh },
    { name :=
        "lsp-restart of an ending session with a buffer attached since starts a new run for it"
      run :=
        pure <|
          let (ending, _, _) := startedRecord.close 1
          let (ending, _) := ending.attach 2 otherPath
          let (fresh, _) := ending.restartAsked
          let (after, outcome, _) := fresh.ended 1 (.stop .shutDown)
          fresh.run == 2 && fresh.phase == .starting && fresh.crashes == 0 &&
            fresh.documents.map (fun document => (document.buffer, document.opened)) ==
              #[(2, false)] &&
            fresh.outbox.isEmpty &&
            outcome == .nothing &&
            after == fresh },
    { name :=
        "the last close before the session started cancels its job, and a stopped session's last close drops it, queuing nothing"
      run :=
        pure <|
          let starting : Record :=
            { key := leanKey, documents := #[{ buffer := 1, path := mainPath }] }
          let (_, cancelled, _) := starting.close 1
          let stopped := { startedRecord with phase := .stopped "the language server exited 1" }
          let (after, dropped, _) := stopped.close 1
          cancelled == .cancel && dropped == .drop && after.outbox.isEmpty },
    { name := "a stopped session sends nothing: its changes and its saves queue no order"
      run :=
        pure <|
          let stopped := { startedRecord with phase := .stopped "the language server exited 1" }
          let (changed, _) := stopped.changed 1 4 8 #[.whole "x"]
          (changed.saved 1).outbox.isEmpty && (stopped.toSend).isNone },
    { name :=
        "the outbox keeps its orders in order; one send at a time takes them all, and its end drops what it sent, or the whole outbox when refused"
      run :=
        pure <|
          let (changed, _) := startedRecord.changed 1 4 8 #[.whole "def x := 2\n"]
          let queued := (changed.saved 1).queue .end
          match queued.toSend with
          | none => false
          | some (sending, session, orders) =>
            let more := sending.queue (.notice (.close mainPath))
            orders ==
                #[.notice (.change mainPath 2 #[.whole "def x := 2\n"]), .notice (.save mainPath),
                  .end] &&
              session == 1 &&
              sending.sending &&
              more.toSend.isNone &&
              (more.sent (some 3)).outbox == #[.notice (.close mainPath)] &&
              !(more.sent (some 3)).sending &&
              (more.sent none).outbox.isEmpty },
    { name :=
        "a report is read against its version, every older one released; with no version against the last; a version no longer held is none"
      run :=
        pure <|
          let (two, _) := startedRecord.changed 1 4 8 #[.whole "a"]
          let (three, _) := two.changed 1 5 9 #[.whole "b"]
          match three.document? 1 with
          | none => false
          | some document =>
            let atTwo := document.reported (some 2)
            let last := document.reported none
            (atTwo.map fun (chosen, kept, released) =>
                  (chosen.revision, kept.sent.map (·.version), released)) ==
                some (4, #[2, 3], #[7]) &&
              (last.map (·.1.version)) == some 3 &&
              (document.reported (some 9)).isNone },
    { name := "a document keeps at most 32 versions: past it the oldest's snapshot is released"
      run :=
        pure <|
          let (record, released) :=
            (List.range 32).foldl
              (fun (record, released) index =>
                let (record, more) := record.changed 1 (4 + index) (100 + index) #[.whole "x"]
                (record, released ++ more))
              (startedRecord, (#[] : Array Nat))
          ((record.document? 1).map (·.sent.size)) == some sentBound && released == #[7] &&
            ((record.document? 1).map (·.version)) == some 33 },
    { name := "orders written as arguments are read back as they were written"
      run :=
        pure <|
          let orders : Array Order :=
            #[.notice (.open mainPath 1 "def x := 1\n"), .notice (.change mainPath 2 #[.whole "y"]),
              .hover 3 "/p" ⟨1, 2⟩, .complete 4 "/p" ⟨0, 17⟩, .resolve 5 4 2, .end,
              .notice (.close mainPath)]
          Order.list? (Order.listArguments orders) == some orders &&
            Order.list? (Order.listArguments orders).dropLast == none }]

end LspTest
