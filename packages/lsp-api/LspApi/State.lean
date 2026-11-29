import LspApi.Event

/-!
# A session's state

What a session is, as the mode line shows it
(`docs/design/language-servers.md`, "The events, the state and its fold"):
`starting` from its start until its first progress, then `checking` or
`checked` as its progress says, and `stopped`, with why, once it ended.

It is kept as one fold over the session's events (`SessionState.after`).
An implementation cannot post `stopped`: a progress event carries only
`checking` or `checked`, and a session stops only by its last event,
`ended`.
-/

namespace LspApi

/-- What a session is. -/
inductive SessionState where
  /-- Started, and no progress yet. -/
  | starting
  /-- Some open document's check is in progress. -/
  | checking
  /-- Every open document's check has finished. -/
  | checked
  /-- It ended, for `why`. -/
  | stopped (why : Stop)
  deriving DecidableEq, Repr, Inhabited

namespace SessionState

/-- A session's state from its start request: `starting`. The start's answer
does not change it. -/
def initial : SessionState :=
  .starting

/-- The state's word, as the mode line shows it. -/
def name : SessionState → String
  | .starting => "starting"
  | .checking => "checking"
  | .checked => "checked"
  | .stopped _ => "stopped"

/-- The state after `event`: a progress event sets it, the end stops it, and
any other event leaves it as it was. -/
def after (state : SessionState) : Event → SessionState
  | .state .checking => .checking
  | .state .checked => .checked
  | .ended why => .stopped why
  | _ => state

end SessionState

end LspApi
