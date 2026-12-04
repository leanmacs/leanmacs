import Acp.Codec
import AcpTest.Check

/-!
# Model tests: `Acp/Codec.lean`

`codecChecks`: the golden lines of the crate's encoding, the same literals
as `rust/src/event.rs`'s tests, decoded into `agents-api`'s events and
replies, settings among them; a line that does not decode refused, never
a panic, a settings line of an unknown kind among them; the replies
read back as the request they answer; and the MCP servers written as the
crate's `servers_of` reads them. The test driver's root,
`AcpTest/Model.lean`, runs them.
-/

namespace AcpTest

open AgentsApi
open Acp.Codec

/-- A call with every kind of field, an escape in its title: `event.rs`'s
`call()`. -/
def goldenCall : ToolCall :=
  { id := "call-edit-1", title := "Edit\tnotes.txt", kind := "edit", status := "pending"
    locations := #[("/work/example/notes.txt", none), ("/work/example/b.txt", some 3)]
    content :=
      #[.text "line one\nline two", .diff "/work/example/notes.txt" (some "a\\b") "c\r\n",
        .diff "/work/example/new.txt" none "fresh"]
    rawInput := "{\"path\":\"/work/example/notes.txt\"}" }

/-- A list of settings of every kind: `event.rs`'s `settings()`. -/
def goldenSettings : Array Setting :=
  #[{ id := "model", name := "Model", kind := .model, value := "model-large"
      choices :=
        #[{ id := "model-large", name := "Large" }, { id := "model-small", name := "Small" }] },
    { id := "effort", name := "Effort", kind := .effort, value := "high"
      choices := #[{ id := "low", name := "Low" }, { id := "high", name := "High" }] },
    { id := "mode", name := "Mode", kind := .mode, value := "auto"
      choices := #[{ id := "auto", name := "Auto" }] },
    { id := "fast", name := "Fast mode", kind := .other, value := "false" }]

/-- The golden lines and the events they decode to: the same literals as
`event.rs`'s `each_event_encodes_to_its_golden_line`. -/
def goldenEvents : List (String × Event) :=
  [("chunk\tmessage=msg-1\ttext=Done.", .chunk (some "msg-1") "Done."),
    ("chunk\ttext=a\\tb", .chunk none "a\tb"),
    ("user\tmessage=msg-u1\ttext=Read notes.txt.", .userChunk (some "msg-u1") "Read notes.txt."),
    ("user\ttext=a\\tb", .userChunk none "a\tb"),
    ("toolCall\tid=call-edit-1\ttitle=Edit\\tnotes.txt\tkind=edit\tstatus=pending\tlocation.path=/work/example/notes.txt\tlocation.path=/work/example/b.txt\tlocation.line=3\tcontent.text=line one\\nline two\tdiff.path=/work/example/notes.txt\tdiff.old=a\\\\b\tdiff.new=c\\r\\n\tdiff.path=/work/example/new.txt\tdiff.new=fresh\trawInput={\"path\":\"/work/example/notes.txt\"}",
      .toolCall goldenCall),
    ("permission\tticket=1\tturn=1\tid=call-2\ttitle=\tkind=other\tstatus=pending\trawInput=\toption.id=allow-once\toption.name=Allow\toption.kind=allow_once",
      .permission 1 (some 1) { id := "call-2" }
        #[{ id := "allow-once", name := "Allow", kind := "allow_once" }]),
    ("withdrawn\tticket=2", .withdrawn 2),
    ("usage\tused=1200\tsize=200000", .usage 1200 200000 none),
    ("usage\tused=1300\tsize=200000\tcost.amount=0.0123\tcost.currency=USD",
      .usage 1300 200000 (some ("0.0123", "USD"))),
    ("title\ttext=Example title", .title "Example title"),
    ("mode\tid=mode-auto", .mode "mode-auto"),
    ("turnEnded\tturn=1\tstopReason=end_turn", .turnEnded 1 "end_turn"),
    ("ended\thow=exited\tcode=0", .ended (.exited 0)),
    ("ended\thow=signalled\tsignal=9", .ended (.signalled 9)),
    ("ended\thow=lineTooLong", .ended .lineTooLong),
    ("ended\thow=failed\twords=gone", .ended (.failed "gone")),
    ("ended\thow=protocolError\twords=bad", .ended (.protocolError "bad")),
    ("settings", .settings #[]),
    ("settings\tsetting.id=model\tsetting.name=Model\tsetting.kind=model\tsetting.value=model-large\tchoice.id=model-large\tchoice.name=Large\tchoice.id=model-small\tchoice.name=Small\tsetting.id=effort\tsetting.name=Effort\tsetting.kind=effort\tsetting.value=high\tchoice.id=low\tchoice.name=Low\tchoice.id=high\tchoice.name=High\tsetting.id=mode\tsetting.name=Mode\tsetting.kind=mode\tsetting.value=auto\tchoice.id=auto\tchoice.name=Auto\tsetting.id=fast\tsetting.name=Fast mode\tsetting.kind=other\tsetting.value=false",
      .settings goldenSettings)]

/-- The golden `opened` line, `event.rs`'s `each_reply_encodes_to_its_golden_line`. -/
def goldenOpened : String :=
  "opened\tsession=1\tsessionId=sess-0001\tmode=mode-ask\tmode.id=mode-ask\tmode.name=Ask\tmode.description=Asks first\tmode.id=mode-auto\tmode.name=Auto"

/-- The golden `opened` line with modes and settings, `event.rs`'s
`each_reply_encodes_to_its_golden_line`. -/
def goldenOpenedWithSettings : String :=
  "opened\tsession=2\tsessionId=sess-0002\tmode=mode-ask\tmode.id=mode-ask\tmode.name=Ask\tsetting.id=model\tsetting.name=Model\tsetting.kind=model\tsetting.value=model-large\tchoice.id=model-large\tchoice.name=Large\tchoice.id=model-small\tchoice.name=Small\tsetting.id=effort\tsetting.name=Effort\tsetting.kind=effort\tsetting.value=high\tchoice.id=low\tchoice.name=Low\tchoice.id=high\tchoice.name=High"

/-- The reason of `reply`, if it is a refusal. -/
def refusalOf (reply : Editor.PackageReply) : Option String :=
  match reply with
  | .error (.refused reason) => some reason
  | _ => none

/-- Whether `reply` is a refusal. -/
def isRefused (reply : Editor.PackageReply) : Bool :=
  match reply with
  | .error (.refused _) => true
  | _ => false

/-- The checks of the codec. -/
def codecChecks : List Check :=
  [{  name :=
        "each golden line of the crate's encoding decodes to its event, escapes undone, lists in order, optional fields absent"
      run := do
        let wrong := goldenEvents.filter fun (line, event) => (event? line).toOption != some event
        saw wrong.isEmpty s!"{wrong.map fun (line, _) => (line, repr (event? line))}" },
    { name :=
        "the golden opened, sent and refused lines decode to the session, the turn and the reason, and a batch's lines to its events"
      run := do
        let opened := opened? goldenOpened
        let batch := batch? "withdrawn\tticket=2\ntitle\ttext=t"
        saw
            (opened.toOption ==
                some
                  { session := 1, sessionId := "sess-0001", mode := some "mode-ask"
                    modes :=
                      #[{ id := "mode-ask", name := "Ask", description := some "Asks first" },
                        { id := "mode-auto", name := "Auto" }] } &&
              (sent? "sent\tturn=2").toOption == some { turn := some 2 } &&
              (sent? "sent").toOption == some {} &&
              refusal? "refused\treason=no\\nsuch" == some "no\nsuch" &&
              batch.toOption == some { events := #[.withdrawn 2, .title "t"] })
            s!"opened {repr opened}, batch {repr batch}" },
    { name :=
        "the golden opened line with settings decodes to the session with its modes and its settings in order, and one without has none"
      run := do
        let opened := opened? goldenOpenedWithSettings
        saw
            (opened.toOption ==
                some
                  { session := 2, sessionId := "sess-0002", mode := some "mode-ask"
                    modes := #[{ id := "mode-ask", name := "Ask" }]
                    settings := goldenSettings.extract 0 2 } &&
              ((opened? goldenOpened).toOption.map (·.settings)) == some #[])
            s!"{repr opened}" },
    { name :=
        "a settings line with an unknown kind word, or a choice with no name, is refused by the reply, never a panic"
      run := do
        let unknownKind :=
          reply (.next 1)
            "settings\tsetting.id=fast\tsetting.name=Fast mode\tsetting.kind=speed\tsetting.value=off"
        let unnamed :=
          reply (.next 1)
            "settings\tsetting.id=model\tsetting.name=Model\tsetting.kind=model\tsetting.value=a\tchoice.id=a"
        let openedUnknown :=
          reply (.open 3 "/w" #[])
            "opened\tsession=1\tsessionId=s\tsetting.id=x\tsetting.name=X\tsetting.kind=loud\tsetting.value=v"
        saw (isRefused unknownKind && isRefused unnamed && isRefused openedUnknown)
            s!"{isRefused unknownKind} {isRefused unnamed} {isRefused openedUnknown}" },
    { name :=
        "a line that does not decode is refused, never a panic: a bad escape, an unknown kind, a missing field, a field out of order, an extra field, a number that is not one, an empty batch"
      run := do
        let bad :=
          ["chunk\ttext=a\\qb", "shout\ttext=a", "turnEnded\tturn=1",
            "turnEnded\tstopReason=x\tturn=1", "withdrawn\tticket=2\textra=1",
            "withdrawn\tticket=two", "ended\thow=sideways", "chunk\ttext"]
        let decoded := bad.map event?
        saw (decoded.all (·.toOption.isNone) && (batch? "").toOption.isNone)
            s!"{decoded.map (·.toOption.isSome)}" },
    { name :=
        "a reply reads back as the request it answers: open's and load's session, next's batch, send's turn, a refusal's reason, and a line of another kind refused"
      run := do
        let openedReply := reply (.open 3 "/w" #[]) goldenOpened
        let loadedReply := reply (.load 3 "/w" #[] "sess-0001") goldenOpened
        let nextReply := reply (.next 1) "withdrawn\tticket=2"
        let sentReply := reply (.send 1 (.prompt "ask")) "sent\tturn=1"
        let refused :=
          reply (.send 1 (.answer 9 "allow")) "refused\treason=the ticket 9 is not parked"
        let crossed := reply (.next 1) goldenOpened
        let held :=
          (match openedReply with
            | .ok value => (value.get? Opened).map (·.session) == some 1
            | .error _ => false) &&
            (match loadedReply with
            | .ok value => (value.get? Opened).map (·.session) == some 1
            | .error _ => false) &&
            (match nextReply with
            | .ok value => (value.get? Batch) == some { events := #[.withdrawn 2] }
            | .error _ => false) &&
            (match sentReply with
            | .ok value => (value.get? Sent) == some { turn := some 1 }
            | .error _ => false) &&
            refusalOf refused == some "the ticket 9 is not parked" &&
            isRefused crossed
        saw held s!"crossed {isRefused crossed}" },
    { name := "the MCP servers are written one a line as the crate reads them, their values escaped"
      run := do
        let text :=
          serversText
            #[{ name := "example-server", command := "/usr/local/bin/example"
                arguments := #["--a", "b\tc"], environment := #[("KEY", "va\nlue")] },
              { name := "bare", command := "bare" }]
        saw
            (text ==
              "server\tname=example-server\tcommand=/usr/local/bin/example\targ=--a\targ=b\\tc\tenv.name=KEY\tenv.value=va\\nlue\nserver\tname=bare\tcommand=bare")
            s!"{repr text}" }]

end AcpTest
