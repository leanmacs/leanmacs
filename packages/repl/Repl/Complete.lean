import Editor.Completion
import Editor.Completion.AtPoint
import Editor.Completion.Later
import ReplApi.Session

/-!
# Completion at point, pure

Every rule of the completion the REPL answers in its input region
(docs/design/repl.md, "Completion at point (phase 3)"), as pure data the
editor side (`Repl/Complete/Listed.lean`) reads and writes. The candidates
come from the session's backend, asked through repl-api's completion query
(`ReplApi.Query.complete`).

## The names

The at-point source `repl` (`atPointName`), which the mode `repl` lists,
answers the input region up to the cursor, completed from the completion
source `repl` (`sourceName`, of the category `repl`). That source answers
later from the job `repl-complete` (`jobName`), registered over
`Editor.Completion.handing`, which hands its order to the editor thread;
there the job `repl-ask` (`askJob`) is started over the backend point to
ask the backend. It is asked once a session at point (`Reask.never`): the
core's style narrows the candidates as more is typed.

## When it answers (`regionAt?`)

Only in the input region of an open session: the cursor at or after the
region's start, on a key, or on a typed trigger the backend's registration
lists (`Registration.completionTriggers`); never on a pause. The region is
from the input region's start to the cursor. Since an at-point source's
triggers are fixed when it is registered, and each backend has its own, the
source declares every ASCII punctuation character (`triggerCharacters`)
and answers a trigger only when the buffer's backend lists it; a backend
trigger outside them is asked only by a key.

## The answer (`candidates`)

A backend's candidate names a range of the region's text in characters.
It is offered when `start ≤ stop ≤` the cursor's offset, as the region's
first `start` characters, then its text, then the region's characters from
`stop` to the cursor, labelled its label or else its text, with its
annotation: accepting replaces the text before the cursor, so the text the
candidate does not name, between its stop and the cursor, is kept. A
candidate reaching past the cursor is dropped: accepting replaces the text
before the cursor only.

## The ask (`Ask`)

What `repl-ask` is started with: the REPL, its backend and session, the
asking view, the source's index and generation, the region's whole text
and the cursor's offset in it, in characters (`askArguments`, `askOf?`).

## Where an addition goes

| Addition | Where |
|---|---|
| Something more the backend is asked | A field of `ReplApi.Query.complete`, and of `Ask` and its arguments here |
| Something more a candidate carries | A field of `ReplApi.Candidate`, mapped in `candidates` |
| A new occasion the source answers | A case of `regionAt?` |

Pinned by `ReplTest.completeChecks`.
-/

namespace Repl.Complete

open Editor
open Editor.Completion (Occasion Region)

/-- The name of the at-point source. -/
def atPointName : String :=
  "repl"

/-- The name of the completion source, which is also its candidates'
group. -/
def sourceName : String :=
  "repl"

/-- The category of the completion source. -/
def category : String :=
  "repl"

/-- The job that hands the source's order to the editor thread. -/
def jobName : String :=
  "repl-complete"

/-- The job that asks the backend. -/
def askJob : String :=
  "repl-ask"

/-- The completion source `repl`: answered later, by the job
`repl-complete`, asked once a session at point. -/
def source : Editor.Completion.Source :=
  Editor.Completion.Source.answeringLater sourceName category jobName .never

/-- The at-point source's static triggers: every printable ASCII punctuation
character (the module docs). -/
def triggerCharacters : List Char :=
  "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~".toList

/-- The region the at-point source answers at `offset`, with the input region
starting at `start`, on `occasion`, for a backend whose triggers are
`triggers` and a session open or not (the module docs). -/
def regionAt? (start offset : Nat) (occasion : Occasion) (triggers : Array Char) (isOpen : Bool) :
    Option Region :=
  if !isOpen || offset < start then none
  else
    let region : Region := { start, stop := offset, sources := [.source sourceName] }
    match occasion with
    | .key => some region
    | .trigger char => if triggers.contains char then some region else none
    | .pause _ => none

/-- How many characters of `text` its first `bytes` bytes hold. -/
def charOffset (text : String) (bytes : Nat) : Nat :=
  (text.toList.foldl
      (fun (count, walked) char =>
        if walked < bytes then (count + 1, walked + char.utf8Size) else (count, walked))
      (0, 0)).1

/-- The candidates of the backend's answer `reply` for the region's text
`text` at the cursor `offset`, in characters (the module docs). -/
def candidates (text : String) (offset : Nat) (reply : Option ReplApi.Completion) :
    Array Editor.Completion.Candidate :=
  match reply with
  | none => #[]
  | some answer =>
    answer.candidates.filterMap fun candidate =>
      if candidate.start ≤ candidate.stop && candidate.stop ≤ offset then
        let chars := text.toList
        some
          { text :=
              String.ofList (chars.take candidate.start) ++ candidate.text ++
                String.ofList ((chars.take offset).drop candidate.stop)
            label := some (candidate.label.getD candidate.text)
            annotation := candidate.annotation }
      else none

/-- What the job `repl-ask` is started with (the module docs). -/
structure Ask where
  /-- The REPL's number. -/
  number : Nat
  /-- Its backend's name. -/
  backend : String
  /-- The backend's number for its session. -/
  session : Nat
  /-- The view of the session at point. -/
  view : Nat
  /-- The asking source's index. -/
  index : Nat
  /-- The asking source's generation. -/
  generation : Nat
  /-- The input region's whole text. -/
  text : String
  /-- The cursor's offset in it, in characters. -/
  offset : Nat
  deriving DecidableEq, Repr, Inhabited

/-- `ask` as the job's arguments. -/
def askArguments (ask : Ask) : List Argument :=
  [.nat ask.number, .str ask.backend, .nat ask.session, .nat ask.view, .nat ask.index,
    .nat ask.generation, .str ask.text, .nat ask.offset]

/-- The ask `arguments` are, wholly. -/
def askOf? : List Argument → Option Ask
  |
  [.nat number, .str backend, .nat session, .nat view, .nat index, .nat generation, .str text,
      .nat offset] =>
    some { number, backend, session, view, index, generation, text, offset }
  | _ => none

end Repl.Complete
