import Repl.Transcript
import ReplApiTest.Fake

/-!
# Model tests' support: transcripts beat by beat

What the layout's and the redraw's checks share (`ReplTest/Repl/Render.lean`,
`ReplTest/Repl/Redraw.lean`): every transcript a turn of one of repl-api's
fake scripts passes through, its send and then each beat (`turnBeats`), and
one walk through every script and every change a record makes to its
transcript (`walkthrough`): `echo`, `fails`, `streams`, `markdown`,
`replaces` and `rich`; a turn in flight with two inputs queued, its end, the
queue's advance and an interrupt that pauses it; a session's end, a
restart and a later session's reuse of an id; and a clear.
-/

namespace ReplTest

open ReplApi
open ReplApiTest
open Repl

/-- Every transcript the `turn`-th turn of `script` for `text` passes through
from `transcript`: the send, then each beat applied in order. -/
def turnBeats (script : Fake.Script) (turn : Nat) (text : String) (transcript : Transcript) :
    Array Transcript :=
  (script.onInput turn text).foldl
    (fun held beat => held.push (held.back!.applyBatch { events := beat })) #[transcript.send text]

/-- `held` with every transcript `next` makes from its last after it. -/
def andThen (held : Array Transcript) (next : Transcript → Array Transcript) : Array Transcript :=
  held ++ next held.back!

/-- One walk through every script and every change a record makes to its
transcript, from the empty one (the module docs), each transcript on the
way in order. -/
def walkthrough : Array Transcript :=
  let scripted :=
    [(Fake.echo, "1 + 1"), (Fake.echo, "2"), (Fake.fails, "x"), (Fake.streams, "go"),
          (Fake.markdown, "md"), (Fake.replaces, "r"), (Fake.rich, "c")].zipIdx.foldl
      (fun held ((script, text), index) => andThen held (turnBeats script (index + 1) text))
      #[({} : Transcript)]
  let queued :=
    andThen scripted fun last =>
      let sent := last.send "q"
      let inFlight := sent.applyBatch { events := (Fake.echo.onInput 8 "q").headD #[] }
      let one := inFlight.enqueue "b"
      let two := one.enqueue "c"
      let ended := two.applyBatch { events := #[.turnEnded .completed] }
      #[sent, inFlight, one, two, ended]
  let advanced :=
    andThen queued fun last =>
      match last.dequeue? with
      | some (text, rest) =>
        let sent := rest.send text
        let inFlight := sent.applyBatch { events := (Fake.echo.onInput 9 text).headD #[] }
        let interrupted := inFlight.applyBatch { events := Fake.echo.onInterrupt }
        #[sent, inFlight, interrupted, interrupted.pauseQueue]
      | none => #[]
  let restarted :=
    andThen advanced fun last =>
      let ended := last.apply (.ended .stopped)
      let noted := ended.note "session restarted"
      #[ended, noted] ++ turnBeats Fake.echo 1 "again" noted
  andThen restarted fun last => #[last.clear]

end ReplTest
