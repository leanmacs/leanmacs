/-!
# What a client tells a session: its orders

The orders any job may send a session (`AgentsApi.Job.send`): a prompt,
which begins a turn and does not wait for its end; a cancel of the current
turn; a change of mode, and a change of one of the agent's settings
(`Setting`), which only a caller's order sends, never the implementation by
itself (the editor sends no setting of its own: a mode or a setting goes out
only when a caller orders it, `docs/design/README.md`, "The user's Claude
settings"); and the answer to a parked permission request.
-/

namespace AgentsApi

/-- An order to a session. -/
inductive Order where
  /-- Send `text` as a prompt, beginning a turn. -/
  | prompt (text : String)
  /-- Cancel the current turn: its parked permission requests are answered
  `cancelled` (`Event.withdrawn`), then the agent is told. -/
  | cancel
  /-- Set the session's mode to `id`. -/
  | setMode (id : String)
  /-- Set the session's setting `id` (`Setting.id`) to `value`. It is
  answered once the agent has answered it: the agent's new list of settings
  comes first, as `Event.settings`, then the reply; a value the agent
  refuses is refused with the agent's words. -/
  | setConfigOption (id value : String)
  /-- Answer the parked permission request `ticket` with the option
  `optionId`. -/
  | answer (ticket : Nat) (optionId : String)
  deriving DecidableEq, Repr, Inhabited

end AgentsApi
