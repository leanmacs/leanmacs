//! Each hand-written fixture (`tests/fixtures/<name>.jsonl`, see its
//! README) replayed through the real service against a lockstep server,
//! and the replies it produced checked against the fixture's checked-in
//! sequence (`tests/fixtures/<name>.events`), in the encoding Lean decodes
//! (`reply.rs`).
//!
//! The replay runs the service (`Lsp`) on the package wrapper's recording
//! completer and a connector ([`ReplayConnector`]) whose writes land in a
//! vector, on the test's thread. It walks the fixture's lines in order:
//!
//! - **A `lean` line** is an order of Lean's, as the C table's arguments,
//!   performed under a fresh request id; with `"refused": true` it must be
//!   refused at its start.
//! - **A `client` line** must be the next message the crate wrote, equal as
//!   JSON values, whole: the crate's ids are its own and deterministic, so
//!   nothing is rewritten, and the `initialize` line pins the capabilities
//!   the client offers. The write is then reported done, as `lsp-write`
//!   reports it.
//! - **A `server` line** is a body the scripted server sends, handed to the
//!   session as `lsp-pull` hands one.
//! - **An `exit` line** is the server's end, its status.
//!
//! After each line every completion the completer reported is taken, in
//! order, and its reply's lines appended to what was produced: so a
//! `.events` file is every reply taken, `started`, each `sent`, `asked` and
//! `ended`, and each `next`'s batch, one line an event. A replay fails on a
//! message the crate wrote that the fixture does not expect, or wrote out of
//! order, on one it expects that the crate never wrote, and on a reply
//! `refused`. On a mismatch of the produced lines the test prints them, so
//! updating the expected file after a deliberate change is a copy that
//! review reads. The fixtures are read with `include_str!`, so the test
//! touches no file.

use std::cell::RefCell;
use std::collections::VecDeque;
use std::rc::Rc;
use std::sync::{Arc, Mutex};

use editor_package::RecordingCompleter;
use lsp_service::reply::{Position, Reply, changes_of};
use lsp_service::session::{Ending, Order, Outgoing};
use lsp_service::{Connector, Inbound, Inbox, Lsp, Outlet};
use serde_json::Value;

/// The messages a session handed to be written, oldest first.
type Written = Arc<Mutex<VecDeque<Outgoing>>>;

/// An outlet into the replay's vector.
struct Recorded(Written);

impl Outlet for Recorded {
    fn send(&self, message: Outgoing) {
        self.0.lock().expect("unpoisoned").push_back(message);
    }
}

/// The one session's side of the connection: its inbox, and what it wrote.
type Side = Rc<RefCell<Option<(Inbox, Written)>>>;

/// A connector that keeps the session's inbox for the replay, and lands its
/// writes in a vector.
struct ReplayConnector {
    /// The session's side, once it is connected.
    side: Side,
}

impl Connector for ReplayConnector {
    fn connect(&self, _child: u64, inbox: Inbox) -> Result<Box<dyn Outlet>, String> {
        let written: Written = Arc::default();
        *self.side.borrow_mut() = Some((inbox, Arc::clone(&written)));
        Ok(Box::new(Recorded(written)))
    }
}

/// The service, the session's side, and what the replay produced.
struct Replay {
    /// The service.
    lsp: Lsp<&'static RecordingCompleter, ReplayConnector>,
    /// What reports its completions.
    completer: &'static RecordingCompleter,
    /// The session's side.
    side: Side,
    /// The session's number, once its start was taken.
    session: u64,
    /// The last request id ordered under.
    request: u64,
    /// The lines produced, in order.
    produced: Vec<String>,
}

/// The string `name` of `order`.
fn text(order: &Value, name: &str) -> String {
    order[name]
        .as_str()
        .unwrap_or_else(|| panic!("an order's {name} is text: {order}"))
        .to_owned()
}

/// The number `name` of `order`.
fn number(order: &Value, name: &str) -> u64 {
    order[name]
        .as_u64()
        .unwrap_or_else(|| panic!("an order's {name} is a number: {order}"))
}

impl Replay {
    /// A service with no session.
    fn new() -> Self {
        let completer: &'static RecordingCompleter = Box::leak(Box::new(RecordingCompleter::new()));
        let side: Side = Rc::default();
        Self {
            lsp: Lsp::new(
                completer,
                ReplayConnector {
                    side: Rc::clone(&side),
                },
            ),
            completer,
            side,
            session: 0,
            request: 100,
            produced: Vec::new(),
        }
    }

    /// The session's inbox and its writes.
    fn side(&self) -> (Inbox, Written) {
        let side = self.side.borrow();
        let (inbox, written) = side.as_ref().expect("the session is connected");
        (Arc::clone(inbox), Arc::clone(written))
    }

    /// Performs Lean's order `line`, under a fresh request id: whether it
    /// started.
    fn order(&mut self, line: &Value) -> bool {
        self.request += 1;
        let id = self.request;
        let (kind, order) = line
            .as_object()
            .and_then(|object| object.iter().next())
            .unwrap_or_else(|| panic!("a lean line names its order: {line}"));
        let path = || text(order, "path");
        let version = || i32::try_from(number(order, "version")).expect("a version");
        let session = self.session;
        let ordered = |order: Order| self.lsp.order(id, session, order);
        match kind.as_str() {
            "start" => self
                .lsp
                .start(id, 1, &text(order, "root"), &text(order, "language")),
            "next" => self.lsp.next(id, session),
            "open" => ordered(Order::Open {
                path: path(),
                version: version(),
                text: text(order, "text"),
            }),
            "change" => ordered(Order::Change {
                path: path(),
                version: version(),
                changes: changes_of(&text(order, "changes")).expect("a change list"),
            }),
            "save" => ordered(Order::Save { path: path() }),
            "close" => ordered(Order::Close { path: path() }),
            "hover" => ordered(Order::Hover {
                path: path(),
                position: Position {
                    line: u32::try_from(number(order, "line")).expect("a line"),
                    character: u32::try_from(number(order, "character")).expect("a character"),
                },
            }),
            "complete" => ordered(Order::Complete {
                ticket: number(order, "ticket"),
                path: path(),
                position: Position {
                    line: u32::try_from(number(order, "line")).expect("a line"),
                    character: u32::try_from(number(order, "character")).expect("a character"),
                },
            }),
            "resolve" => ordered(Order::Resolve {
                ticket: number(order, "ticket"),
                completion: number(order, "completion"),
                index: number(order, "index"),
            }),
            "end" => ordered(Order::End),
            other => panic!("no such order: {other}"),
        }
    }

    /// Holds the next message the crate wrote to `expected`, and reports it
    /// written.
    fn expect(&self, expected: &Value, index: usize) {
        let (inbox, written) = self.side();
        let message = written.lock().expect("unpoisoned").pop_front();
        let message = message.unwrap_or_else(|| {
            panic!("line {index}: the crate wrote nothing; the fixture expects {expected}")
        });
        let body: Value = serde_json::from_slice(&message.body).expect("the crate writes JSON");
        assert_eq!(&body, expected, "line {index}: what the crate wrote");
        if let Some((request, reply)) = message.then {
            inbox(Inbound::Wrote {
                request,
                reply,
                written: Ok(()),
            });
        }
    }

    /// Takes every completion reported, in order, and appends its reply's
    /// lines.
    fn take_replies(&mut self, index: usize) {
        for id in self.completer.take() {
            let reply = self
                .lsp
                .take(id)
                .unwrap_or_else(|| panic!("line {index}: request {id} reported with no reply"));
            if let Reply::Started(started) = &reply {
                self.session = started.session;
            }
            let text = reply.encode();
            assert!(
                !matches!(reply, Reply::Refused(_)),
                "line {index}: a reply refused: {text}"
            );
            self.produced.extend(text.lines().map(str::to_owned));
        }
    }

    /// Replays `fixture`, and gives the produced lines.
    fn run(mut self, fixture: &str) -> Vec<String> {
        for (at, line) in fixture.lines().enumerate() {
            let index = at + 1;
            let entry: Value = serde_json::from_str(line).expect("a fixture line is JSON");
            if let Some(order) = entry.get("lean") {
                let refused = entry["refused"] == Value::Bool(true);
                assert_eq!(
                    self.order(order),
                    !refused,
                    "line {index}: whether {order} started"
                );
            } else if let Some(expected) = entry.get("client") {
                self.expect(expected, index);
            } else if let Some(message) = entry.get("server") {
                let (inbox, _) = self.side();
                inbox(Inbound::Body(message.to_string().into_bytes()));
            } else if let Some(code) = entry.get("exit") {
                let (inbox, _) = self.side();
                let code = i32::try_from(code.as_i64().expect("a status")).expect("a status");
                inbox(Inbound::Ended(Ending::Exited(code)));
            } else {
                panic!("line {index}: no such line: {line}");
            }
            self.take_replies(index);
        }
        let (_, written) = self.side();
        let unread: Vec<String> = written
            .lock()
            .expect("unpoisoned")
            .drain(..)
            .map(|message| String::from_utf8_lossy(&message.body).into_owned())
            .collect();
        assert!(unread.is_empty(), "the crate wrote more: {unread:?}");
        self.produced
    }
}

/// Replays `fixture` and holds the produced lines to `expected`, printing
/// them on a mismatch.
fn replays_to(fixture: &str, expected: &str) {
    let produced = Replay::new().run(fixture);
    let text = produced.join("\n") + "\n";
    assert!(
        text == expected,
        "the produced lines differ from the checked-in ones; they are:\n{text}"
    );
}

#[test]
fn the_lean_open_fixture_replays_to_its_checked_in_events() {
    replays_to(
        include_str!("fixtures/lean-open.jsonl"),
        include_str!("fixtures/lean-open.events"),
    );
}

#[test]
fn the_superseded_fixture_gives_one_diagnostics_event_of_a_document_the_second_s() {
    replays_to(
        include_str!("fixtures/superseded.jsonl"),
        include_str!("fixtures/superseded.events"),
    );
}

#[test]
fn the_progress_fixture_gives_checking_then_checked_and_no_event_of_its_own() {
    replays_to(
        include_str!("fixtures/progress.jsonl"),
        include_str!("fixtures/progress.events"),
    );
}

#[test]
fn the_server_requests_fixture_answers_each_and_an_unknown_one_with_method_not_found() {
    replays_to(
        include_str!("fixtures/server-requests.jsonl"),
        include_str!("fixtures/server-requests.events"),
    );
}

#[test]
fn the_exchange_fixture_sends_initialize_initialized_and_the_open_then_shutdown_and_exit() {
    replays_to(
        include_str!("fixtures/exchange.jsonl"),
        include_str!("fixtures/exchange.events"),
    );
}

#[test]
fn the_hover_fixture_cancels_the_first_hover_and_gives_one_answer_the_second_s() {
    replays_to(
        include_str!("fixtures/hover.jsonl"),
        include_str!("fixtures/hover.events"),
    );
}

#[test]
fn the_hover_queued_fixture_drops_a_first_answer_not_yet_taken() {
    replays_to(
        include_str!("fixtures/hover-queued.jsonl"),
        include_str!("fixtures/hover-queued.events"),
    );
}

#[test]
fn the_close_fixture_drops_every_event_of_the_closed_document() {
    replays_to(
        include_str!("fixtures/close.jsonl"),
        include_str!("fixtures/close.events"),
    );
}

#[test]
fn the_completion_fixture_asks_at_the_position_and_gives_lean_s_items_in_order() {
    replays_to(
        include_str!("fixtures/completion.jsonl"),
        include_str!("fixtures/completion.events"),
    );
}

#[test]
fn the_completion_withdrawn_fixture_cancels_the_first_completion_and_gives_one_answer_the_second_s()
{
    replays_to(
        include_str!("fixtures/completion-withdrawn.jsonl"),
        include_str!("fixtures/completion-withdrawn.events"),
    );
}

#[test]
fn the_resolve_fixture_sends_the_taken_item_back_unchanged_and_gives_its_documentation() {
    replays_to(
        include_str!("fixtures/resolve.jsonl"),
        include_str!("fixtures/resolve.events"),
    );
}

#[test]
fn the_close_completion_fixture_cancels_the_completion_before_did_close_and_drops_its_answer() {
    replays_to(
        include_str!("fixtures/close-completion.jsonl"),
        include_str!("fixtures/close-completion.events"),
    );
}

#[test]
fn the_crash_fixture_ends_with_the_server_s_exit_and_refuses_a_later_next() {
    replays_to(
        include_str!("fixtures/crash.jsonl"),
        include_str!("fixtures/crash.events"),
    );
}

#[test]
fn a_client_line_that_differs_from_what_the_crate_writes_fails_the_replay() {
    let fixture = include_str!("fixtures/exchange.jsonl").replacen(
        "\"versionSupport\":true",
        "\"versionSupport\":false",
        1,
    );
    let failed = std::panic::catch_unwind(move || Replay::new().run(&fixture));
    assert!(
        failed.is_err(),
        "a client offering no version support would be caught"
    );
}

#[test]
fn a_message_the_crate_writes_and_the_fixture_leaves_out_fails_the_replay() {
    let fixture: String = include_str!("fixtures/exchange.jsonl")
        .lines()
        .filter(|line| !line.contains("\"method\":\"initialized\""))
        .map(|line| format!("{line}\n"))
        .collect();
    let failed = std::panic::catch_unwind(move || Replay::new().run(&fixture));
    assert!(failed.is_err(), "an unexpected initialized would be caught");
}

#[test]
fn a_message_the_fixture_expects_and_the_crate_never_writes_fails_the_replay() {
    let fixture = format!(
        "{}{}\n",
        include_str!("fixtures/exchange.jsonl"),
        r#"{"client": {"jsonrpc": "2.0", "method": "exit"}}"#
    );
    let failed = std::panic::catch_unwind(move || Replay::new().run(&fixture));
    assert!(
        failed.is_err(),
        "a second exit the crate never writes would be caught"
    );
}

#[test]
fn a_reply_refused_fails_the_replay() {
    let fixture = format!(
        "{}{}\n",
        include_str!("fixtures/exchange.jsonl")
            .lines()
            .take(4)
            .map(|line| format!("{line}\n"))
            .collect::<String>(),
        r#"{"lean": {"save": {"path": "/work/example/Other.lean"}}}"#
    );
    let failed = std::panic::catch_unwind(move || Replay::new().run(&fixture));
    assert!(failed.is_err(), "a save of a document not open is refused");
}
