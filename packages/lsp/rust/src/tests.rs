//! The service on the package wrapper's recording completer
//! (`editor_package::RecordingCompleter`), its sessions connected by a
//! connector whose writes land in a vector the test reads and reports
//! written, and whose server side is the test, handing bodies and the
//! child's end to the session's inbox. So every report the service makes is
//! made on the test's thread, during a call of the test's, and the test
//! reads them in order.

use std::cell::RefCell;
use std::rc::Rc;

use editor_package::RecordingCompleter;
use serde_json::{Value, json};

use super::*;
use crate::reply::{Encoding, Progress, Started, Stop, Sync};
use crate::session::Ending;

/// The server's side of one session's connection.
struct ServerSide {
    /// The session's inbox.
    inbox: Inbox,
    /// The messages the service handed to be written, not yet read.
    written: Arc<Mutex<Vec<Outgoing>>>,
}

/// An outlet into a vector.
struct Recorded(Arc<Mutex<Vec<Outgoing>>>);

impl Outlet for Recorded {
    fn send(&self, message: Outgoing) {
        self.0.lock().expect("unpoisoned").push(message);
    }
}

/// A child number the stepped connector refuses, as a refused take-over.
const REFUSED: u64 = 404;

/// A connector whose sessions' server sides are kept for the test.
struct Stepped {
    /// Each session's server side, in the order connected.
    servers: Rc<RefCell<Vec<ServerSide>>>,
}

impl Connector for Stepped {
    fn connect(&self, child: u64, inbox: Inbox) -> Result<Box<dyn Outlet>, String> {
        if child == REFUSED {
            return Err("the take-over was refused".to_owned());
        }
        let written: Arc<Mutex<Vec<Outgoing>>> = Arc::default();
        self.servers.borrow_mut().push(ServerSide {
            inbox,
            written: Arc::clone(&written),
        });
        Ok(Box::new(Recorded(written)))
    }
}

/// The document the tests open.
const MAIN: &str = "/work/example/Main.lean";

/// Its URI.
const MAIN_URI: &str = "file:///work/example/Main.lean";

/// The service over a recording completer and the stepped connector, and
/// the servers' sides.
struct Rig {
    /// The service.
    lsp: Lsp<&'static RecordingCompleter, Stepped>,
    /// The servers' sides.
    servers: Rc<RefCell<Vec<ServerSide>>>,
}

impl Rig {
    /// A service with no request, over a recording completer of its own.
    fn new() -> Self {
        let servers: Rc<RefCell<Vec<ServerSide>>> = Rc::default();
        let completer: &'static RecordingCompleter = Box::leak(Box::new(RecordingCompleter::new()));
        Self {
            lsp: Lsp::new(
                completer,
                Stepped {
                    servers: Rc::clone(&servers),
                },
            ),
            servers,
        }
    }

    /// The requests reported since the last read, in order.
    fn reported(&self) -> Vec<u64> {
        self.lsp.shared.completer.take()
    }

    /// The inbox of the `index`-th session connected, from 1.
    fn inbox(&self, index: usize) -> Inbox {
        Arc::clone(&self.servers.borrow()[index - 1].inbox)
    }

    /// Writes every message the `index`-th session handed over, reporting
    /// each write, and gives them as JSON.
    fn written(&self, index: usize) -> Vec<Value> {
        let messages = std::mem::take(
            &mut *self.servers.borrow()[index - 1]
                .written
                .lock()
                .expect("unpoisoned"),
        );
        let inbox = self.inbox(index);
        messages
            .into_iter()
            .map(|message| {
                if let Some((request, reply)) = message.then {
                    inbox(Inbound::Wrote {
                        request,
                        reply,
                        written: Ok(()),
                    });
                }
                serde_json::from_slice(&message.body).expect("the session writes JSON")
            })
            .collect()
    }

    /// Hands the `index`-th session's server the message `message`.
    fn send(&self, index: usize, message: &Value) {
        self.inbox(index)(Inbound::Body(message.to_string().into_bytes()));
    }

    /// Ends the `index`-th session's child as `ending`.
    fn end(&self, index: usize, ending: Ending) {
        self.inbox(index)(Inbound::Ended(ending));
    }

    /// Starts a Lean session as the request `id`, answers its `initialize`
    /// and reads its `initialized`: the session's number, from its reply.
    fn started(&self, id: u64) -> u64 {
        assert!(self.lsp.start(id, 7, "/work/example", "lean"));
        let index = self.servers.borrow().len();
        let initialize = self.written(index).remove(0);
        assert!(self.reported().is_empty(), "not before the server answers");
        self.send(
            index,
            &json!({"jsonrpc": "2.0", "id": initialize["id"], "result": {"capabilities": {"textDocumentSync": 2}}}),
        );
        assert_eq!(self.reported(), [id]);
        assert_eq!(self.written(index)[0]["method"], json!("initialized"));
        match self.lsp.take(id) {
            Some(Reply::Started(started)) => started.session,
            other => panic!("not started: {other:?}"),
        }
    }

    /// Opens `MAIN` in the session `session` as the request `id`, its notice
    /// written and its reply taken.
    fn opened(&self, id: u64, session: u64, index: usize) {
        assert!(self.lsp.order(
            id,
            session,
            Order::Open {
                path: MAIN.into(),
                version: 1,
                text: String::new(),
            },
        ));
        self.written(index);
        assert_eq!(self.reported(), [id]);
        assert_eq!(self.lsp.take(id), Some(Reply::Sent));
    }

    /// Publishes `MAIN`'s diagnostics, none, at `version`, from the
    /// `index`-th session's server.
    fn publish(&self, index: usize, version: i32) {
        self.send(
            index,
            &json!({"jsonrpc": "2.0", "method": "textDocument/publishDiagnostics", "params": {"uri": MAIN_URI, "version": version, "diagnostics": []}}),
        );
    }
}

/// `MAIN`'s diagnostics, none, at `version`.
fn none_at(version: u32) -> Event {
    Event::Diagnostics {
        path: MAIN.into(),
        version: Some(version),
        encoding: Encoding::Utf16,
        items: Vec::new(),
    }
}

#[test]
fn a_start_completes_once_the_server_answers_initialize_with_the_service_s_number_for_the_session()
{
    let rig = Rig::new();
    assert!(rig.lsp.start(1, 7, "/work/example", "lean"));
    assert!(
        !rig.lsp.start(1, 7, "/work/example", "lean"),
        "the id is in use"
    );
    assert!(
        !rig.lsp.start(2, 7, "work/example", "lean"),
        "a root that is no absolute path"
    );
    assert!(
        !rig.lsp.start(3, REFUSED, "/work/example", "lean"),
        "the take-over was refused"
    );
    assert_eq!(rig.lsp.sessions(), 1);
    let initialize = rig.written(1).remove(0);
    assert!(rig.reported().is_empty());
    rig.send(
        1,
        &json!({"jsonrpc": "2.0", "id": initialize["id"], "result": {"capabilities": {"textDocumentSync": 2}}}),
    );
    assert_eq!(rig.reported(), [1], "one completion");
    assert_eq!(
        rig.lsp.take(1),
        Some(Reply::Started(Started {
            session: 1,
            encoding: Encoding::Utf16,
            sync: Sync::Incremental,
        }))
    );
    assert_eq!(rig.lsp.take(1), None, "taken once");
    assert_eq!(
        rig.written(1),
        [json!({"jsonrpc": "2.0", "method": "initialized", "params": {}})]
    );
}

#[test]
fn a_request_withdrawn_before_it_completes_is_never_completed() {
    let rig = Rig::new();
    let session = rig.started(1);
    assert!(rig.lsp.order(
        2,
        session,
        Order::Open {
            path: MAIN.into(),
            version: 1,
            text: String::new(),
        },
    ));
    assert!(rig.lsp.cancel(2));
    assert!(!rig.lsp.cancel(2), "withdrawn once");
    rig.written(1);
    assert!(rig.reported().is_empty(), "no completion once withdrawn");
    assert_eq!(rig.lsp.take(2), None);
}

#[test]
fn an_order_completes_once_its_notice_is_written_and_a_session_never_started_refuses_at_once() {
    let rig = Rig::new();
    let session = rig.started(1);
    assert!(rig.lsp.order(
        2,
        session,
        Order::Open {
            path: MAIN.into(),
            version: 1,
            text: String::new(),
        },
    ));
    assert!(!rig.lsp.order(2, session, Order::End), "the id is in use");
    assert!(rig.reported().is_empty(), "not before it is written");
    rig.written(1);
    assert_eq!(rig.reported(), [2]);
    assert_eq!(rig.lsp.take(2), Some(Reply::Sent));

    assert!(rig.lsp.order(3, 99, Order::End));
    assert_eq!(rig.reported(), [3]);
    assert_eq!(
        rig.lsp.take(3),
        Some(Reply::Refused("the session 99 has ended".into()))
    );
}

#[test]
fn a_next_completes_on_the_first_event_or_at_once_with_every_event_held_and_a_second_pending_one_is_refused()
 {
    let rig = Rig::new();
    let session = rig.started(1);
    assert!(rig.lsp.next(10, session));
    assert!(!rig.lsp.next(11, session), "a second while one is pending");
    assert!(!rig.lsp.next(12, 99), "a session not held");
    assert!(rig.reported().is_empty());
    assert!(rig.lsp.order(
        2,
        session,
        Order::Open {
            path: MAIN.into(),
            version: 1,
            text: String::new(),
        },
    ));
    assert_eq!(rig.reported(), [10], "the open's checking readies it");
    rig.written(1);
    assert_eq!(rig.reported(), [2]);
    assert_eq!(
        rig.lsp.take(10),
        Some(Reply::Batch(vec![Event::State(Progress::Checking)]))
    );

    rig.publish(1, 1);
    rig.publish(1, 1);
    assert!(rig.lsp.next(13, session));
    assert_eq!(rig.reported(), [13], "at once: the session holds events");
    assert_eq!(
        rig.lsp.take(13),
        Some(Reply::Batch(vec![none_at(1)])),
        "every event held, the superseded one dropped"
    );
}

#[test]
fn events_queued_while_a_next_is_ready_and_not_taken_are_filtered_up_to_its_take() {
    let rig = Rig::new();
    let session = rig.started(1);
    rig.opened(2, session, 1);
    assert!(rig.lsp.next(10, session));
    assert_eq!(rig.reported(), [10]);
    rig.publish(1, 1);
    rig.publish(1, 1);
    assert!(
        rig.lsp
            .order(3, session, Order::Close { path: MAIN.into() })
    );
    rig.written(1);
    assert_eq!(rig.reported(), [3]);
    assert_eq!(
        rig.lsp.take(10),
        Some(Reply::Batch(vec![
            Event::State(Progress::Checking),
            Event::State(Progress::Checked)
        ])),
        "the closed document's diagnostics, queued after the next was ready, are gone"
    );
}

#[test]
fn a_ready_next_whose_events_were_all_filtered_out_is_the_state_as_it_stands() {
    let rig = Rig::new();
    let session = rig.started(1);
    rig.opened(2, session, 1);
    assert!(rig.lsp.next(10, session));
    assert_eq!(
        rig.lsp.take(10),
        Some(Reply::Batch(vec![Event::State(Progress::Checking)]))
    );
    rig.reported();
    assert!(rig.lsp.order(
        3,
        session,
        Order::Hover {
            path: MAIN.into(),
            position: crate::reply::Position {
                line: 0,
                character: 4
            },
        }
    ));
    assert_eq!(rig.lsp.take(3), Some(Reply::Asked(1)));
    rig.written(1);
    assert!(rig.lsp.next(11, session));
    rig.send(
        1,
        &json!({"jsonrpc": "2.0", "id": 1, "result": {"contents": "x"}}),
    );
    assert_eq!(rig.reported(), [3, 11]);
    assert!(rig.lsp.order(
        4,
        session,
        Order::Hover {
            path: MAIN.into(),
            position: crate::reply::Position {
                line: 0,
                character: 4
            },
        }
    ));
    assert_eq!(
        rig.lsp.take(11),
        Some(Reply::Batch(vec![Event::State(Progress::Checking)])),
        "the first hover's answer was withdrawn before the next was taken"
    );
}

#[test]
fn a_next_after_the_last_event_is_taken_is_refused_and_the_session_is_freed() {
    let rig = Rig::new();
    let session = rig.started(1);
    rig.end(1, Ending::Exited(1));
    assert!(rig.lsp.next(10, session));
    assert_eq!(rig.reported(), [10]);
    assert_eq!(
        rig.lsp.take(10),
        Some(Reply::Batch(vec![Event::Stopped(Stop::Exited(1))]))
    );
    assert_eq!(rig.lsp.sessions(), 0, "freed once its last event is taken");
    assert!(!rig.lsp.next(11, session), "no such session any more");
    assert!(rig.lsp.order(12, session, Order::End));
    assert_eq!(
        rig.lsp.take(12),
        Some(Reply::Refused(format!("the session {session} has ended")))
    );
}

#[test]
fn a_session_ended_after_its_job_withdrew_a_next_is_freed() {
    let rig = Rig::new();
    let session = rig.started(1);
    assert!(rig.lsp.next(10, session));
    assert!(rig.lsp.cancel(10));
    rig.opened(2, session, 1);
    assert_eq!(rig.lsp.sessions(), 1);
    rig.end(1, Ending::Exited(0));
    assert!(
        rig.reported().is_empty(),
        "the withdrawn next is not completed"
    );
    assert_eq!(rig.lsp.sessions(), 0);
}

#[test]
fn a_withdrawn_start_drops_the_session_and_a_start_the_child_s_end_overtakes_is_refused() {
    let rig = Rig::new();
    assert!(rig.lsp.start(1, 7, "/work/example", "lean"));
    assert!(rig.lsp.cancel(1));
    assert_eq!(rig.lsp.sessions(), 0);
    rig.send(
        1,
        &json!({"jsonrpc": "2.0", "id": 0, "result": {"capabilities": {}}}),
    );
    assert!(rig.reported().is_empty());

    assert!(rig.lsp.start(2, 7, "/work/example", "lean"));
    rig.end(2, Ending::Exited(2));
    assert_eq!(rig.reported(), [2]);
    assert_eq!(
        rig.lsp.take(2),
        Some(Reply::Refused(
            "the session ended before it started: the language server exited 2".into()
        ))
    );
    assert_eq!(rig.lsp.sessions(), 0, "no job knows its number");
}

#[test]
fn a_flush_is_reported_behind_every_start_and_order_before_it_and_not_behind_a_pending_next() {
    let rig = Rig::new();
    let session = rig.started(1);
    assert!(rig.lsp.next(10, session));
    rig.lsp.flush(20);
    assert_eq!(rig.reported(), [20], "at once: only a next is pending");

    assert!(rig.lsp.start(2, 7, "/work/example", "lean"));
    assert!(rig.lsp.order(
        3,
        session,
        Order::Open {
            path: MAIN.into(),
            version: 1,
            text: String::new(),
        },
    ));
    assert_eq!(rig.reported(), [10], "the open's checking");
    rig.lsp.flush(21);
    assert!(rig.reported().is_empty(), "behind the start and the open");
    rig.written(1);
    assert_eq!(rig.reported(), [3]);
    let initialize = rig.written(2).remove(0);
    rig.send(
        2,
        &json!({"jsonrpc": "2.0", "id": initialize["id"], "result": {"capabilities": {}}}),
    );
    assert_eq!(rig.reported(), [2, 21]);
}

#[test]
fn an_end_completes_once_exit_is_written_and_the_last_event_is_shut_down() {
    let rig = Rig::new();
    let session = rig.started(1);
    assert!(rig.lsp.order(2, session, Order::End));
    let shutdown = rig.written(1).remove(0);
    assert_eq!(shutdown["method"], json!("shutdown"));
    rig.send(
        1,
        &json!({"jsonrpc": "2.0", "id": shutdown["id"], "result": null}),
    );
    assert!(rig.reported().is_empty(), "not before exit is written");
    assert_eq!(
        rig.written(1),
        [json!({"jsonrpc": "2.0", "method": "exit"})]
    );
    assert_eq!(rig.reported(), [2]);
    assert_eq!(rig.lsp.take(2), Some(Reply::Ended));
    rig.end(1, Ending::Exited(0));
    assert!(rig.lsp.next(10, session));
    assert_eq!(
        rig.lsp.take(10),
        Some(Reply::Batch(vec![Event::Stopped(Stop::ShutDown)]))
    );
}

#[test]
fn a_notice_whose_write_is_refused_completes_refused_with_the_platform_s_words() {
    let rig = Rig::new();
    let session = rig.started(1);
    assert!(rig.lsp.order(
        2,
        session,
        Order::Open {
            path: MAIN.into(),
            version: 1,
            text: String::new(),
        },
    ));
    let message = rig.servers.borrow()[0]
        .written
        .lock()
        .expect("unpoisoned")
        .remove(0);
    let (request, reply) = message.then.expect("the open readies its request");
    rig.inbox(1)(Inbound::Wrote {
        request,
        reply,
        written: Err("Broken pipe".into()),
    });
    assert_eq!(rig.reported(), [2]);
    assert_eq!(rig.lsp.take(2), Some(Reply::Refused("Broken pipe".into())));
}

#[test]
fn a_completion_s_items_are_resolvable_once_a_next_has_taken_its_answer() {
    let rig = Rig::new();
    let session = rig.started(1);
    rig.opened(2, session, 1);
    assert!(rig.lsp.next(10, session));
    assert_eq!(rig.reported(), [10]);
    rig.lsp.take(10);
    let complete = Order::Complete {
        ticket: 5,
        path: MAIN.into(),
        position: crate::reply::Position {
            line: 0,
            character: 17,
        },
    };
    assert!(rig.lsp.order(3, session, complete));
    assert_eq!(rig.reported(), [3], "ready at once");
    assert_eq!(rig.lsp.take(3), Some(Reply::Asked(1)));
    assert_eq!(
        rig.written(1)[0]["method"],
        json!("textDocument/completion")
    );
    let item = json!({"label": "foldl", "kind": 3, "data": ["file:///work/example/Main.lean", 0, 17, 0, "example"]});
    rig.send(
        1,
        &json!({"jsonrpc": "2.0", "id": 1, "result": {"isIncomplete": false, "items": [item]}}),
    );
    let resolve = |ticket| Order::Resolve {
        ticket,
        completion: 5,
        index: 0,
    };
    assert!(rig.lsp.order(4, session, resolve(6)));
    assert_eq!(rig.reported(), [4]);
    assert_eq!(
        rig.lsp.take(4),
        Some(Reply::Refused(
            "no completion item 0 of 5 to resolve".into()
        )),
        "not before a next has taken the answer"
    );
    assert!(rig.lsp.next(11, session));
    assert_eq!(rig.reported(), [11]);
    assert_eq!(
        rig.lsp.take(11),
        Some(Reply::Batch(vec![Event::Completion {
            ticket: 5,
            encoding: Encoding::Utf16,
            incomplete: false,
            items: vec![crate::reply::Item {
                label: "foldl".into(),
                kind: Some(3),
                detail: None,
                documentation: None,
                text: "foldl".into(),
                edit: None,
            }],
        }]))
    );
    assert!(rig.lsp.order(5, session, resolve(7)));
    assert_eq!(rig.reported(), [5]);
    assert_eq!(rig.lsp.take(5), Some(Reply::Asked(2)));
    assert_eq!(
        rig.written(1),
        [json!({"jsonrpc": "2.0", "id": 2, "method": "completionItem/resolve", "params": item})]
    );
    rig.send(
        1,
        &json!({"jsonrpc": "2.0", "id": 2, "result": {"label": "foldl", "documentation": "Folds."}}),
    );
    assert!(rig.lsp.next(12, session));
    assert_eq!(
        rig.lsp.take(12),
        Some(Reply::Batch(vec![Event::Resolved {
            ticket: 7,
            documentation: Some(crate::reply::Documentation {
                format: crate::reply::Format::Plaintext,
                text: "Folds.".into(),
            }),
        }]))
    );
}
