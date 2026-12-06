import Acp.Repl.State
import AgentsApiTest.Fake

/-!
# The tests' support: a client of acp's REPL state

What the pure checks of `Acp/Repl/State.lean` and `Acp/Repl/Map.lean`
drive the state with (`AcpTest/Acp/Repl/State.lean`,
`AcpTest/Acp/Repl/Map.lean`, `AcpTest/Acp/Repl/Service.lean`): a client that starts each request as a wait
of its own and takes its reply once completed (`Client`), the renders owed
handed back drawn as their key (`Client.drawAll`), and the events the
agents fake's script sends for a prompt, an answer or a cancel
(`scriptEvents`).
-/

namespace AcpTest.Repl

open Acp.Repl
open AgentsApiTest

/-- A client of the pure state: the state, the next wait's id, and the
waits completed and not yet taken. -/
structure Client where
  /-- The state. -/
  state : State := {}
  /-- The next wait's id. -/
  nextId : UInt64 := 1
  /-- The waits completed and not yet taken. -/
  completed : Array UInt64 := #[]

namespace Client

/-- Starts `request` and takes its reply if it completed: the reply, or none
for a request the state parked, whose wait is the id before `nextId`. -/
def ask (client : Client) (request : Request) : Option Reply × Client :=
  let id := client.nextId
  let (woken, state) := State.start id request client.state
  let client :=
    { client with
      state, nextId := id + 1, completed := client.completed ++ woken.toArray }
  if client.completed.contains id then
    let (reply, state) := State.take id client.state
    (reply.toOption,
      { client with
        state, completed := client.completed.filter (· != id) })
  else (none, client)

/-- Starts `request` and drops its reply. -/
def tell (client : Client) (request : Request) : Client :=
  (client.ask request).2

/-- Each render owed of `owed` handed back for session `session`, drawn as a
text naming its key. -/
def drawn (client : Client) (session : Nat) (owed : Array Owed) : Client :=
  if owed.isEmpty then client
  else
    client.tell
      (.rendered session (owed.map fun owed => (owed.key, { text := s!"drawn {owed.key}\n" })))

/-- Applies `events` to session `session` and hands back each render owed,
drawn. -/
def drawAll (client : Client) (session : Nat) (events : Array AgentsApi.Event) : Client :=
  match client.ask (.apply session events) with
  | (some (.applied (.ok (owed, _))), client) => client.drawn session owed
  | (_, client) => client

/-- The events session `session` hands over now: a `next`'s batch, or none
when it would wait (the wait withdrawn) or was refused. -/
def take (client : Client) (session : Nat) : Array ReplApi.Event × Client :=
  match client.ask (.next session) with
  | (some (.batch (.ok batch)), client) => (batch.events, client)
  | (some _, client) => (#[], client)
  | (none, client) =>
    (#[], { client with state := State.withdraw (client.nextId - 1) client.state })

/-- The request that mints a session of `claude-code` in `/work/example`,
resuming `resume`. -/
def create (resume : Option String := none) : Request :=
  .create "claude-code" "/work/example" resume

/-- A session minted (`create`) and opened as `opened`, loaded or not: the
client and its number. -/
def opened (client : Client := {}) (resume : Option String := none)
    (opened : AgentsApi.Opened :=
      { session := 1, sessionId := "sess-0001", mode := some "mode-auto", modes := Contract.modes })
    (loaded : Bool := false) : Client × Nat :=
  match client.ask (create resume) with
  | (some (.created number), client) => (client.tell (.opened number opened loaded), number)
  | (_, client) => (client, 0)

end Client

/-- The events the agents fake's `moves` send in the turn `turn`, its
tickets numbered from `ticket`: the events, and the next ticket. -/
def movesEvents (moves : List Fake.Move) (turn : Nat) (ticket : Nat) :
    Array AgentsApi.Event × Nat :=
  moves.foldl
    (fun (events, ticket) move =>
      match move with
      | .event event => (events.push event, ticket)
      | .ask call options => (events.push (.permission ticket (some turn) call options), ticket + 1)
      | .endTurn reason => (events.push (.turnEnded turn reason), ticket)
      | .exit code => (events.push (.ended (.exited code)), ticket))
    (#[], ticket)

end AcpTest.Repl
