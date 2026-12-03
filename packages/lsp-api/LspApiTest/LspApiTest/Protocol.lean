import LspApiTest.Check
import LspApiTest.Protocol

/-!
# Model tests: `LspApiTest/Protocol.lean`

The checks of the protocol's model (`LspApiTest.Protocol`): what `step`
takes and refuses, and what `replay` says of a trace. The theorems over
every reachable state are `LspApiTest/Protocol/Theorems.lean`'s; these pin
the steps one at a time, so a change to a rule fails a sentence that says
which.
-/

namespace LspApiTest

open LspApiTest.Protocol

/-- The state `actions` reach from the initial state, or `none` when a step
is refused. -/
private def after (actions : List Action) : Option State :=
  (replay actions).toOption

/-- The document the checks open. -/
private def mainPath : Path :=
  "/work/example/Main.lean"

/-- The second document some checks open beside `mainPath`. -/
private def otherPath : Path :=
  "/work/example/Other.lean"

/-- The exchange that starts a connection: `initialize` as request 0, its
response, and `initialized`. -/
private def started : List Action :=
  [.request 0 .initialize, .respond 0, .notify .initialized]

/-- A connection started, with `mainPath` open. -/
private def opened : List Action :=
  started ++ [.notify (.didOpen mainPath)]

/-- A connection started, with `mainPath` and `otherPath` open. -/
private def bothOpened : List Action :=
  started ++ [.notify (.didOpen mainPath), .notify (.didOpen otherPath)]

/-- The checks of the protocol's model. -/
def protocolChecks : List Check :=
  [{  name :=
        "a response to a request that is not outstanding is refused, and so is a second response to one request"
      run := do
        let nothing := (State.init.step (.respond 1)).isNone
        let twice :=
          (after (opened ++ [.request 1 (.hover mainPath), .respond 1, .respond 1])).isNone
        let again :=
          (after (opened ++ [.request 1 (.hover mainPath), .request 1 (.hover mainPath)])).isNone
        saw (nothing && twice && again)
            s!"to nothing refused {nothing}, twice refused {twice}, an id outstanding sent again refused {again}" },
    { name :=
        "documents and hovers are refused before initialized, initialize is refused twice, and the start reaches running"
      run := do
        let early := (after [.request 0 .initialize, .notify (.didOpen mainPath)]).isNone
        let unanswered := (after [.request 0 .initialize, .notify .initialized]).isNone
        let hover := (after (started ++ [.request 1 (.hover mainPath)])).isNone
        let twice := (after [.request 0 .initialize, .respond 0, .request 1 .initialize]).isNone
        let running := (after started).map (·.stage)
        saw (early && unanswered && hover && twice && running == some .running)
            s!"open early refused {early}, initialized unanswered refused {unanswered}, hover of a document not open refused {hover}, initialize twice refused {twice}, stage {repr running}" },
    { name := "a document is opened once, and a change, save or close of one not open is refused"
      run := do
        let twice := (after (opened ++ [.notify (.didOpen mainPath)])).isNone
        let others :=
          [.didChange "/other", .didSave "/other", .didClose "/other"].map fun notice =>
            (after (opened ++ [.notify notice])).isNone
        let held :=
          (after (opened ++ [.notify (.didChange mainPath), .notify (.didSave mainPath)])).isSome
        saw (twice && others.all id && held)
            s!"open twice refused {twice}, others refused {others}, change and save held {held}" },
    { name :=
        "a second hover withdraws the first: its id is cancelled, its response delivers nothing, and the second's delivers its document"
      run := do
        let state :=
          after
            (opened ++
              [.request 1 (.hover mainPath), .request 2 (.hover mainPath), .respond 1, .respond 2])
        saw
            (state.map (·.cancels) == some [1] && state.map (·.delivered) == some [mainPath] &&
              state.map (·.outstanding) == some [])
            s!"{repr state}" },
    { name :=
        "a close withdraws the document's hover, and a later publish of it, or the hover's response, delivers nothing"
      run := do
        let state :=
          after
            (opened ++
              [.request 1 (.hover mainPath), .notify (.didClose mainPath), .publish mainPath,
                .respond 1])
        let other := after (opened ++ [.publish "/other"])
        saw
            (state.map (·.cancels) == some [1] && state.map (·.delivered) == some [] &&
              state.map (·.opened) == some [] &&
              other.map (·.delivered) == some [])
            s!"{repr state}" },
    -- Seen to bite once by hand, on 2026-11-28: with the close rule's
    -- `Pending.isOf path` made `fun _ => true`, and again made the hovers'
    -- filter (`Pending.isHover` then), the close of B withdraws A's hover and
    -- this check fails.
    { name :=
        "a close of one document leaves another's hover live: with A and B open, a hover of A, then B closed, A's id is not cancelled and its response delivers A"
      run := do
        let state :=
          after
            (bothOpened ++
              [.request 1 (.hover mainPath), .notify (.didClose otherPath), .respond 1])
        saw
            (state.map (·.cancels) == some [] && state.map (·.delivered) == some [mainPath] &&
              state.map (·.opened) == some [mainPath] &&
              state.map (·.outstanding) == some [])
            s!"{repr state}" },
    -- Seen to bite once by hand, on 2026-11-28: with the hover rule's
    -- same-kind filter (`Pending.isHover` then, `Pending.isLike kind` since
    -- completion phase 4) made `Pending.isOf path`, a same-path filter, the
    -- hover of B leaves A's live and this check fails.
    { name :=
        "a hover of one document withdraws another's: with A and B open, a hover of A, then a hover of B, A's id is cancelled and its response delivers nothing"
      run := do
        let state :=
          after
            (bothOpened ++
              [.request 1 (.hover mainPath), .request 2 (.hover otherPath), .respond 1])
        saw
            (state.map (·.cancels) == some [1] && state.map (·.delivered) == some [] &&
              state.map (·.outstanding) == some [{ id := 2, kind := .hover otherPath }])
            s!"{repr state}" },
    { name :=
        "a completion withdraws every earlier completion and a resolve every earlier resolve, of any document, and neither withdraws a request of another kind: each withdrawn id is cancelled and its response delivers nothing"
      run := do
        let state :=
          after
            (bothOpened ++
              [.request 1 (.hover mainPath), .request 2 (.completion mainPath),
                .request 3 (.resolve mainPath), .request 4 (.completion otherPath),
                .request 5 (.resolve otherPath), .respond 1, .respond 2, .respond 3, .respond 4,
                .respond 5])
        saw
            (state.map (·.cancels) == some [2, 3] &&
              state.map (·.delivered) == some [mainPath, otherPath, otherPath] &&
              state.map (·.outstanding) == some [])
            s!"{repr state}" },
    { name :=
        "a completion and a resolve of a document not open are refused, and a close withdraws both of its document, leaving another's live"
      run := do
        let unopened := (after (opened ++ [.request 1 (.completion otherPath)])).isNone
        let unresolved := (after (opened ++ [.request 1 (.resolve otherPath)])).isNone
        let state :=
          after
            (bothOpened ++
              [.request 1 (.completion mainPath), .request 2 (.resolve mainPath),
                .request 3 (.hover otherPath), .notify (.didClose mainPath), .respond 1, .respond 2,
                .respond 3])
        saw
            (unopened && unresolved && state.map (·.cancels) == some [1, 2] &&
              state.map (·.delivered) == some [otherPath])
            s!"completion of a document not open refused {unopened}, resolve refused {unresolved}, {repr state}" },
    { name :=
        "the end: shutdown only while running, exit only after its response and refused while a server request is pending, and every outstanding request withdrawn"
      run := do
        let early := (after [.request 0 .initialize, .request 1 .shutdown]).isNone
        let unanswered := (after (opened ++ [.request 9 .shutdown, .notify .exit])).isNone
        let pending :=
          (after (opened ++ [.ask 7, .request 9 .shutdown, .respond 9, .notify .exit])).isNone
        let state :=
          after
            (opened ++
              [.request 1 (.hover mainPath), .ask 7, .answer 7, .request 9 .shutdown, .respond 9,
                .notify .exit])
        let late :=
          (after (opened ++ [.request 9 .shutdown, .respond 9, .notify .exit, .ask 8])).isNone
        saw
            (early && unanswered && pending && state.map (·.stage) == some .exited &&
              state.map (·.outstanding) ==
                some [{ id := 1, kind := .hover mainPath, withdrawn := true }] &&
              state.map (·.opened) == some [] &&
              late)
            s!"shutdown early refused {early}, exit unanswered refused {unanswered}, exit with a request pending refused {pending}, a request after exit refused {late}, {repr state}" },
    { name :=
        "a server request answered twice, or one never asked, is refused, and one is asked once"
      run := do
        let once := after (started ++ [.ask 7, .answer 7])
        let twice := (after (started ++ [.ask 7, .answer 7, .answer 7])).isNone
        let unknown := (after (started ++ [.answer 7])).isNone
        let asked := (after (started ++ [.ask 7, .ask 7])).isNone
        saw
            (once.map (·.answers) == some [7] && once.map (·.pending) == some [] && twice &&
              unknown &&
              asked)
            s!"once {repr once}, twice refused {twice}, unknown refused {unknown}, asked again refused {asked}" },
    { name :=
        "a close abandons the server requests pending, never answering them, and refuses every step after it"
      run := do
        let state :=
          after (opened ++ [.ask 7, .ask 8, .answer 8, .request 1 (.hover mainPath), .close])
        let later := (after (started ++ [.close, .publish mainPath])).isNone
        saw
            (state.map (·.abandoned) == some [7] && state.map (·.answers) == some [8] &&
              state.map (·.pending) == some [] &&
              state.map (·.outstanding) == some [] &&
              state.map (·.opened) == some [] &&
              state.map (·.closed) == some true &&
              later)
            s!"{repr state}, a step after the close refused {later}" },
    { name := "replay names the first step a trace breaks, and its index"
      run := do
        let broken := replay (opened ++ [.respond 5, .close])
        let held :=
          match broken with
          | .error violation => violation.index == 4 && violation.action == .respond 5
          | .ok _ => false
        saw held s!"{repr broken}" }]

end LspApiTest
