//! The session on its own: each test hands it orders, the server's bodies
//! and the child's end, on the test's thread, and reads what it would
//! write, which of Lean's requests are ready and the events it queued.

use serde_json::{Value, json};

use super::*;
use crate::reply::{Diagnostic, Range, Severity};

/// The root the tests start in.
const ROOT: &str = "/work/example";

/// The document the tests open.
const MAIN: &str = "/work/example/Main.lean";

/// Its URI.
const MAIN_URI: &str = "file:///work/example/Main.lean";

/// Lean's start request.
const START: u64 = 100;

/// The written messages, as JSON, taken, and each one's request readied
/// once written, as the connector would report it.
fn written(session: &mut Session) -> (Vec<Value>, Vec<(u64, Reply)>) {
    let mut messages = Vec::new();
    let mut readied = Vec::new();
    for outgoing in session.take_outgoing() {
        messages.push(serde_json::from_slice(&outgoing.body).expect("the session writes JSON"));
        readied.extend(outgoing.then);
    }
    (messages, readied)
}

/// The written messages' methods, or `response` for an answer.
fn methods(messages: &[Value]) -> Vec<String> {
    messages
        .iter()
        .map(|message| {
            message["method"]
                .as_str()
                .map_or_else(|| "response".to_owned(), str::to_owned)
        })
        .collect()
}

/// Hands the session the server's message `message`.
fn send(session: &mut Session, message: &Value) {
    session.received(message.to_string().as_bytes());
}

/// The server's notification of `method` with `params`.
fn notify(session: &mut Session, method: &str, params: &Value) {
    send(
        session,
        &json!({"jsonrpc": "2.0", "method": method, "params": params}),
    );
}

/// A session of `language` whose `initialize` was answered with
/// `capabilities`, its writes so far and its ready requests taken.
fn started_with(language: &str, capabilities: &Value) -> Session {
    let mut session = Session::start(START, ROOT, language).expect("an absolute root");
    let (messages, _) = written(&mut session);
    assert_eq!(methods(&messages), ["initialize"]);
    send(
        &mut session,
        &json!({"jsonrpc": "2.0", "id": 0, "result": {"capabilities": capabilities}}),
    );
    let (messages, _) = written(&mut session);
    assert_eq!(methods(&messages), ["initialized"]);
    session.take_ready();
    session
}

/// A Lean session, incremental, in UTF-16.
fn started() -> Session {
    started_with("lean", &json!({"textDocumentSync": 2}))
}

/// `session` with `MAIN` open at version 1, its writes, readies and events
/// so far taken.
fn opened(mut session: Session) -> Session {
    session.order(
        1,
        Order::Open {
            path: MAIN.into(),
            version: 1,
            text: "def x : Nat := \"a\"\n".into(),
        },
    );
    written(&mut session);
    session.take_ready();
    session.take_events();
    session
}

/// The reason of a ready refusal of `request`, if it is one.
fn refusal(ready: &[(u64, Reply)], request: u64) -> Option<String> {
    ready.iter().find_map(|(id, reply)| match reply {
        Reply::Refused(reason) if *id == request => Some(reason.clone()),
        _ => None,
    })
}

/// A hover at 0:4 of `path`.
fn hover_at(path: &str) -> Order {
    Order::Hover {
        path: path.into(),
        position: Position {
            line: 0,
            character: 4,
        },
    }
}

#[test]
fn start_writes_initialize_and_its_response_writes_initialized_and_readies_started() {
    let mut session = Session::start(START, ROOT, "lean").expect("an absolute root");
    let (messages, readied) = written(&mut session);
    assert_eq!(messages.len(), 1);
    assert_eq!(messages[0]["id"], json!(0));
    assert_eq!(messages[0]["method"], json!("initialize"));
    assert_eq!(
        messages[0]["params"],
        capabilities::initialize_params_of(ROOT).expect("params")
    );
    assert!(readied.is_empty());
    assert!(session.take_ready().is_empty(), "not before the answer");

    send(
        &mut session,
        &json!({"jsonrpc": "2.0", "id": 0, "result": {"capabilities": {"positionEncoding": "utf-8", "textDocumentSync": {"change": 2}}}}),
    );
    let (messages, _) = written(&mut session);
    assert_eq!(
        messages,
        [json!({"jsonrpc": "2.0", "method": "initialized", "params": {}})]
    );
    assert_eq!(
        session.take_ready(),
        [(
            START,
            Reply::Started(Started {
                session: 0,
                encoding: Encoding::Utf8,
                sync: Sync::Incremental,
            })
        )]
    );
    assert!(!session.has_events(), "no state before a document");
    assert!(Session::start(START, "work/example", "lean").is_none());
}

#[test]
fn an_order_before_started_is_refused() {
    let mut session = Session::start(START, ROOT, "lean").expect("an absolute root");
    written(&mut session);
    session.order(
        1,
        Order::Open {
            path: MAIN.into(),
            version: 1,
            text: String::new(),
        },
    );
    session.order(2, Order::End);
    let ready = session.take_ready();
    assert!(refusal(&ready, 1).is_some());
    assert!(refusal(&ready, 2).is_some());
    assert_eq!(written(&mut session).0, Vec::<Value>::new());
}

#[test]
fn the_notices_write_their_notifications_in_the_session_s_language_at_the_order_s_version() {
    let mut session = started_with("lean", &json!({"textDocumentSync": 2}));
    session.order(
        1,
        Order::Open {
            path: MAIN.into(),
            version: 1,
            text: "def x : Nat := \"a\"\n".into(),
        },
    );
    session.order(
        2,
        Order::Change {
            path: MAIN.into(),
            version: 2,
            changes: vec![
                Change::Whole("def x : Nat := 1\n".into()),
                Change::Edit(
                    Range {
                        start: Position {
                            line: 0,
                            character: 15,
                        },
                        stop: Position {
                            line: 0,
                            character: 16,
                        },
                    },
                    "2".into(),
                ),
            ],
        },
    );
    session.order(3, Order::Save { path: MAIN.into() });
    session.order(4, Order::Close { path: MAIN.into() });
    assert!(session.take_ready().is_empty(), "each once it is written");
    let (messages, readied) = written(&mut session);
    assert_eq!(
        messages,
        [
            json!({"jsonrpc": "2.0", "method": "textDocument/didOpen", "params": {"textDocument": {"uri": MAIN_URI, "languageId": "lean", "version": 1, "text": "def x : Nat := \"a\"\n"}}}),
            json!({"jsonrpc": "2.0", "method": "textDocument/didChange", "params": {"textDocument": {"uri": MAIN_URI, "version": 2}, "contentChanges": [
                {"text": "def x : Nat := 1\n"},
                {"range": {"start": {"line": 0, "character": 15}, "end": {"line": 0, "character": 16}}, "text": "2"},
            ]}}),
            json!({"jsonrpc": "2.0", "method": "textDocument/didSave", "params": {"textDocument": {"uri": MAIN_URI}}}),
            json!({"jsonrpc": "2.0", "method": "textDocument/didClose", "params": {"textDocument": {"uri": MAIN_URI}}}),
        ]
    );
    assert_eq!(
        readied,
        [
            (1, Reply::Sent),
            (2, Reply::Sent),
            (3, Reply::Sent),
            (4, Reply::Sent)
        ]
    );
}

#[test]
fn an_open_twice_a_notice_or_hover_of_one_not_open_a_version_not_greater_and_an_edit_to_a_full_server_are_refused()
 {
    let mut session = opened(started_with("lean", &json!({"textDocumentSync": 1})));
    let other = "/work/example/Other.lean";
    session.order(
        10,
        Order::Open {
            path: MAIN.into(),
            version: 1,
            text: String::new(),
        },
    );
    session.order(
        11,
        Order::Change {
            path: other.into(),
            version: 2,
            changes: Vec::new(),
        },
    );
    session.order(12, Order::Save { path: other.into() });
    session.order(13, Order::Close { path: other.into() });
    session.order(14, hover_at(other));
    session.order(
        15,
        Order::Change {
            path: MAIN.into(),
            version: 1,
            changes: vec![Change::Whole(String::new())],
        },
    );
    let range = Range {
        start: Position {
            line: 0,
            character: 0,
        },
        stop: Position {
            line: 0,
            character: 1,
        },
    };
    session.order(
        16,
        Order::Change {
            path: MAIN.into(),
            version: 2,
            changes: vec![Change::Edit(range, "x".into())],
        },
    );
    let ready = session.take_ready();
    for request in 10..=16 {
        assert!(refusal(&ready, request).is_some(), "request {request}");
    }
    assert_eq!(
        written(&mut session).0,
        Vec::<Value>::new(),
        "nothing written"
    );
    session.order(
        17,
        Order::Change {
            path: MAIN.into(),
            version: 2,
            changes: vec![Change::Whole("x".into())],
        },
    );
    assert_eq!(
        methods(&written(&mut session).0),
        ["textDocument/didChange"]
    );
}

#[test]
fn a_second_hover_cancels_the_first_before_its_request_and_the_first_s_late_answer_is_dropped() {
    let mut session = opened(started());
    session.order(20, hover_at(MAIN));
    assert_eq!(session.take_ready(), [(20, Reply::Asked(1))]);
    let (messages, _) = written(&mut session);
    assert_eq!(
        messages,
        [
            json!({"jsonrpc": "2.0", "id": 1, "method": "textDocument/hover", "params": {"textDocument": {"uri": MAIN_URI}, "position": {"line": 0, "character": 4}}})
        ]
    );
    session.order(21, hover_at(MAIN));
    assert_eq!(session.take_ready(), [(21, Reply::Asked(2))]);
    let (messages, _) = written(&mut session);
    assert_eq!(
        messages[0],
        json!({"jsonrpc": "2.0", "method": "$/cancelRequest", "params": {"id": 1}})
    );
    assert_eq!(messages[1]["method"], json!("textDocument/hover"));
    assert_eq!(messages[1]["id"], json!(2));

    send(
        &mut session,
        &json!({"jsonrpc": "2.0", "id": 1, "error": {"code": -32800, "message": "cancelled"}}),
    );
    send(
        &mut session,
        &json!({"jsonrpc": "2.0", "id": 2, "result": {"contents": {"kind": "markdown", "value": "x : Nat"}}}),
    );
    assert_eq!(
        session.take_events(),
        [Event::Hover {
            request: 2,
            encoding: Encoding::Utf16,
            contents: "x : Nat".into(),
            range: None,
        }]
    );
}

#[test]
fn a_hover_whose_answer_is_queued_and_not_taken_is_withdrawn_by_the_next_hover_too() {
    let mut session = opened(started());
    session.order(20, hover_at(MAIN));
    written(&mut session);
    send(
        &mut session,
        &json!({"jsonrpc": "2.0", "id": 1, "result": {"contents": "first"}}),
    );
    session.order(21, hover_at(MAIN));
    let (messages, _) = written(&mut session);
    assert_eq!(
        methods(&messages),
        ["$/cancelRequest", "textDocument/hover"]
    );
    send(
        &mut session,
        &json!({"jsonrpc": "2.0", "id": 2, "result": null}),
    );
    assert_eq!(
        session.take_events(),
        [Event::Hover {
            request: 2,
            encoding: Encoding::Utf16,
            contents: String::new(),
            range: None,
        }],
        "the first's queued answer removed, and null is no information"
    );
}

#[test]
fn a_live_hover_answered_with_an_error_is_an_answer_with_no_information() {
    let mut session = opened(started());
    session.order(20, hover_at(MAIN));
    written(&mut session);
    send(
        &mut session,
        &json!({"jsonrpc": "2.0", "id": 1, "error": {"code": -32603, "message": "internal"}}),
    );
    assert_eq!(
        session.take_events(),
        [Event::Hover {
            request: 1,
            encoding: Encoding::Utf16,
            contents: String::new(),
            range: None,
        }]
    );
}

#[test]
fn a_close_cancels_its_hovers_before_its_did_close_and_drops_its_queued_and_later_events() {
    let mut session = opened(started());
    session.order(20, hover_at(MAIN));
    written(&mut session);
    notify(
        &mut session,
        "textDocument/publishDiagnostics",
        &json!({"uri": MAIN_URI, "version": 1, "diagnostics": []}),
    );
    session.order(21, Order::Close { path: MAIN.into() });
    let (messages, _) = written(&mut session);
    assert_eq!(
        methods(&messages),
        ["$/cancelRequest", "textDocument/didClose"]
    );
    assert_eq!(messages[0]["params"], json!({"id": 1}));
    send(
        &mut session,
        &json!({"jsonrpc": "2.0", "id": 1, "result": {"contents": "late"}}),
    );
    notify(
        &mut session,
        "textDocument/publishDiagnostics",
        &json!({"uri": MAIN_URI, "version": 1, "diagnostics": []}),
    );
    assert_eq!(
        session.take_events(),
        [Event::State(Progress::Checked)],
        "no event of the closed document; its close finished its check"
    );
}

#[test]
fn server_requests_get_their_minimal_replies_once_each_a_string_id_echoed_and_an_unknown_one_method_not_found()
 {
    let mut session = started();
    for (id, method, params) in [
        (
            json!("register_lean_watcher"),
            "client/registerCapability",
            json!({"registrations": []}),
        ),
        (
            json!(0),
            "workspace/configuration",
            json!({"items": [{"section": "a"}, {"section": "b"}]}),
        ),
        (
            json!(1),
            "window/workDoneProgress/create",
            json!({"token": "t"}),
        ),
        (json!(2), "workspace/inlayHint/refresh", Value::Null),
        (json!(2), "workspace/inlayHint/refresh", Value::Null),
    ] {
        send(
            &mut session,
            &json!({"jsonrpc": "2.0", "id": id, "method": method, "params": params}),
        );
    }
    let (messages, _) = written(&mut session);
    assert_eq!(
        messages,
        [
            json!({"jsonrpc": "2.0", "id": "register_lean_watcher", "result": null}),
            json!({"jsonrpc": "2.0", "id": 0, "result": [null, null]}),
            json!({"jsonrpc": "2.0", "id": 1, "result": null}),
            json!({"jsonrpc": "2.0", "id": 2, "error": {"code": -32601, "message": "this client does not handle workspace/inlayHint/refresh"}}),
        ],
        "the second request under id 2 is not answered again"
    );
    assert!(!session.has_events());
}

#[test]
fn end_writes_shutdown_then_exit_on_its_response_and_then_refuses_every_order() {
    let mut session = opened(started());
    session.order(20, hover_at(MAIN));
    written(&mut session);
    session.order(30, Order::End);
    let (messages, _) = written(&mut session);
    assert_eq!(
        messages,
        [json!({"jsonrpc": "2.0", "id": 2, "method": "shutdown"})],
        "the id after every hover's"
    );
    session.order(31, Order::Save { path: MAIN.into() });
    assert!(refusal(&session.take_ready(), 31).is_some());
    send(
        &mut session,
        &json!({"jsonrpc": "2.0", "id": 2, "result": null}),
    );
    let (messages, readied) = written(&mut session);
    assert_eq!(messages, [json!({"jsonrpc": "2.0", "method": "exit"})]);
    assert_eq!(readied, [(30, Reply::Ended)], "once exit is written");
    send(
        &mut session,
        &json!({"jsonrpc": "2.0", "id": 1, "result": {"contents": "late"}}),
    );
    send(
        &mut session,
        &json!({"jsonrpc": "2.0", "id": 9, "method": "workspace/configuration", "params": {"items": []}}),
    );
    assert_eq!(
        written(&mut session).0,
        Vec::<Value>::new(),
        "no answer once exit is sent"
    );
    session.order(32, hover_at(MAIN));
    assert!(refusal(&session.take_ready(), 32).is_some());
    session.ended(Ending::Exited(0));
    assert_eq!(session.take_events(), [Event::Stopped(Stop::ShutDown)]);
}

#[test]
fn the_child_s_end_maps_to_the_last_event() {
    /// The last event of a session started and ended as `ending`, after
    /// `exit` was written when `exited`.
    fn last(ending: Ending, exited: bool) -> Vec<Event> {
        let mut session = started();
        if exited {
            session.order(30, Order::End);
            send(
                &mut session,
                &json!({"jsonrpc": "2.0", "id": 1, "result": null}),
            );
        }
        session.take_events();
        session.ended(ending);
        session.take_events()
    }
    assert_eq!(
        last(Ending::Exited(0), true),
        [Event::Stopped(Stop::ShutDown)]
    );
    assert_eq!(
        last(Ending::Exited(3), true),
        [Event::Stopped(Stop::Exited(3))]
    );
    assert_eq!(
        last(Ending::Exited(0), false),
        [Event::Stopped(Stop::Exited(0))]
    );
    assert_eq!(
        last(Ending::Signalled(9), false),
        [Event::Stopped(Stop::Signalled(9))]
    );
    assert_eq!(
        last(Ending::MessageTooLong, false),
        [Event::Stopped(Stop::MessageTooLong)]
    );
    assert_eq!(
        last(Ending::Failed("gone".into()), true),
        [Event::Stopped(Stop::Failed("gone".into()))]
    );
}

#[test]
fn an_end_whose_shutdown_is_not_answered_when_the_child_ends_is_refused() {
    let mut session = started();
    session.order(30, Order::End);
    session.ended(Ending::Exited(1));
    assert_eq!(
        refusal(&session.take_ready(), 30).as_deref(),
        Some("the session ended before it shut down: the language server exited 1")
    );
    assert_eq!(session.take_events(), [Event::Stopped(Stop::Exited(1))]);
}

#[test]
fn a_body_that_is_not_json_rpc_ends_the_session_as_a_protocol_error_and_nothing_more_is_written() {
    let mut session = opened(started());
    session.received(b"not json");
    assert!(session.is_over());
    let events = session.take_events();
    assert!(
        matches!(events.as_slice(), [Event::Stopped(Stop::ProtocolError(_))]),
        "{events:?}"
    );
    send(
        &mut session,
        &json!({"jsonrpc": "2.0", "id": 5, "method": "workspace/configuration", "params": {"items": []}}),
    );
    session.order(20, hover_at(MAIN));
    assert!(refusal(&session.take_ready(), 20).is_some());
    session.ended(Ending::Exited(1));
    assert_eq!(written(&mut session).0, Vec::<Value>::new());
    assert!(!session.has_events(), "no second end");
}

#[test]
fn an_encoding_never_offered_refuses_the_start_and_ends_the_session_as_a_protocol_error() {
    let mut session = Session::start(START, ROOT, "lean").expect("an absolute root");
    written(&mut session);
    send(
        &mut session,
        &json!({"jsonrpc": "2.0", "id": 0, "result": {"capabilities": {"positionEncoding": "utf-32"}}}),
    );
    let reason = refusal(&session.take_ready(), START).expect("refused");
    assert!(reason.contains("utf-32"), "{reason}");
    assert!(matches!(
        session.take_events().as_slice(),
        [Event::Stopped(Stop::ProtocolError(_))]
    ));
    assert_eq!(
        written(&mut session).0,
        Vec::<Value>::new(),
        "no initialized"
    );
}

#[test]
fn an_initialize_answered_with_an_error_refuses_the_start_and_ends_the_session_as_a_protocol_error()
{
    let mut session = Session::start(START, ROOT, "lean").expect("an absolute root");
    written(&mut session);
    send(
        &mut session,
        &json!({"jsonrpc": "2.0", "id": 0, "error": {"code": -32603, "message": "boom"}}),
    );
    let ready = session.take_ready();
    assert!(
        matches!(
            ready.as_slice(),
            [(START, Reply::Refused(reason))] if reason.contains("boom")
        ),
        "only the start, refused for the server's words: {ready:?}"
    );
    assert!(matches!(
        session.take_events().as_slice(),
        [Event::Stopped(Stop::ProtocolError(_))]
    ));
    assert_eq!(
        written(&mut session).0,
        Vec::<Value>::new(),
        "no initialized"
    );
}

#[test]
fn a_start_the_child_s_end_overtakes_is_refused() {
    let mut session = Session::start(START, ROOT, "lean").expect("an absolute root");
    session.ended(Ending::Exited(2));
    assert_eq!(
        refusal(&session.take_ready(), START).as_deref(),
        Some("the session ended before it started: the language server exited 2")
    );
    assert_eq!(session.take_events(), [Event::Stopped(Stop::Exited(2))]);
}

#[test]
fn a_just_opened_lean_document_posts_checking_and_no_checked_until_its_progress_finishes() {
    let mut session = started();
    session.order(
        1,
        Order::Open {
            path: MAIN.into(),
            version: 1,
            text: String::new(),
        },
    );
    assert_eq!(session.take_events(), [Event::State(Progress::Checking)]);
    notify(
        &mut session,
        "textDocument/publishDiagnostics",
        &json!({"uri": MAIN_URI, "version": 1, "diagnostics": [{"range": {"start": {"line": 0, "character": 15}, "end": {"line": 0, "character": 18}}, "severity": 1, "message": "type mismatch"}]}),
    );
    assert_eq!(
        session.take_events(),
        [Event::Diagnostics {
            path: MAIN.into(),
            version: Some(1),
            encoding: Encoding::Utf16,
            items: vec![Diagnostic {
                range: Range {
                    start: Position {
                        line: 0,
                        character: 15,
                    },
                    stop: Position {
                        line: 0,
                        character: 18,
                    },
                },
                severity: Severity::Error,
                message: "type mismatch".into(),
                source: None,
                code: None,
            }],
        }],
        "still checking: no state of its own"
    );
}

#[test]
fn diagnostics_of_a_document_not_open_or_a_uri_that_is_no_file_s_are_no_event() {
    let mut session = opened(started());
    for uri in ["file:///work/example/Other.lean", "untitled:Main.lean"] {
        notify(
            &mut session,
            "textDocument/publishDiagnostics",
            &json!({"uri": uri, "diagnostics": []}),
        );
    }
    notify(
        &mut session,
        "textDocument/publishDiagnostics",
        &json!({"diagnostics": []}),
    );
    assert!(!session.has_events(), "{:?}", session.take_events());
    assert!(
        !session.is_over(),
        "unreadable params are dropped, not fatal"
    );
}

#[test]
fn work_done_progress_begin_and_end_give_checking_then_checked() {
    let mut session = started_with("rust", &json!({}));
    notify(
        &mut session,
        "$/progress",
        &json!({"token": 1, "value": {"kind": "begin", "title": "indexing"}}),
    );
    notify(
        &mut session,
        "$/progress",
        &json!({"token": 1, "value": {"kind": "report", "percentage": 50}}),
    );
    notify(
        &mut session,
        "$/progress",
        &json!({"token": 1, "value": {"kind": "end"}}),
    );
    assert_eq!(
        session.take_events(),
        [
            Event::State(Progress::Checking),
            Event::State(Progress::Checked)
        ]
    );
}
