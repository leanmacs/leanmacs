//! One session with a language server, as a state machine that holds no
//! thread, no channel and no clock: it is handed Lean's orders
//! ([`Session::order`]), the server's message bodies
//! ([`Session::received`]) and the child's end ([`Session::ended`]), and
//! answers what to write ([`Session::take_outgoing`]), which of Lean's
//! requests are ready ([`Session::take_ready`]) and the events Lean may see
//! ([`Session::take_events`]). The service (`lib.rs`) runs it under its one
//! lock, and its connector writes and pulls on threads of its own.
//!
//! # The exchange
//!
//! - **Start** ([`Session::start`]): `initialize` (id 0), its params
//!   `capabilities.rs`'s. Its result's encoding and sync are read, and the
//!   start is ready, `started`, once `initialized` is queued. An encoding
//!   never offered, or an error answered to `initialize`, ends the session
//!   as a protocol error, and the start is refused.
//! - **Notices** (`open`, `change`, `save`, `close`): each written as its
//!   notification, the document's `languageId` the session's language and
//!   its version the order's, and its request ready, `sent`, once the
//!   connector has written it. A `save` carries no text. Refused, at once:
//!   an order before `started`, or once `end` was asked; an open of a
//!   document already open; a change, save, close or hover of one not
//!   open; a change whose version is not greater than the document's last;
//!   and an edit sent to a server that takes only whole texts.
//! - **Hover**: `textDocument/hover`, its request ready at once, `asked`
//!   with its JSON-RPC id as its number.
//! - **End**: `shutdown`, then, on its response, `exit`, which every
//!   request still outstanding is withdrawn at; the end is ready, `ended`,
//!   once `exit` is written.
//!
//! The client numbers its requests 0, 1, 2, … , `initialize` first, so a
//! hover's number is its id and `shutdown` takes the next id after every
//! hover's (`jsonrpc::Outstanding`). A response to an id not outstanding is
//! dropped, with no event.
//!
//! # Withdrawals
//!
//! A hover withdraws every live hover of the session, and a close every
//! live hover of its document: a hover is live until its answer is handed
//! to Lean, so one whose answer is queued and not yet taken is withdrawn
//! too, as the protocol's model holds it (`lsp-api`'s
//! `LspApiTest/Protocol.lean`). Each gets its `$/cancelRequest`, before the
//! new hover or the `didClose`; its queued answer is removed, and its
//! response, when it comes, an answer or the server's `RequestCancelled`,
//! is dropped by its id. A live hover answered with an error is a hover
//! event with empty contents and no range, so every live hover gets one
//! answer event.
//!
//! # What the server sends
//!
//! - **Its requests** are answered at once, with the minimal valid reply:
//!   `workspace/configuration` an array of `null`, one an item asked;
//!   `client/registerCapability` and `window/workDoneProgress/create`
//!   `null`; any other the error `MethodNotFound` (-32601). Each is
//!   answered once: a second request under an id already asked is
//!   dropped, and so is any once `exit` is on its way.
//! - **`publishDiagnostics`** of an open document's `file:` URI is that
//!   document's diagnostics event (`queue.rs` keeps only the latest a
//!   document has queued); of any other URI, no event.
//! - **`$/progress`**'s work-done `begin` opens a token and `end` closes it.
//! - **Every other notification** goes to the language's entry
//!   (`entry.rs`), and is dropped unless the entry reads it.
//!
//! After each notification, and after an open or a close, the session's
//! state is computed and posted when it changes (`queue.rs`): `checking`
//! while a token is open or the entry says an open document's check is in
//! progress, `checked` otherwise. Nothing is posted before `started`.
//!
//! # The end
//!
//! The session's last event says how it ended ([`Session::ended`]): after
//! `exit` was written, `shutDown` when the server exited 0 and `exited`
//! with its status otherwise (a server exits 1 when `exit` comes without
//! `shutdown`, so a status after a clean exchange is the server's own
//! verdict); otherwise as the child ended. A start or an end still
//! waiting is refused. A body that is not JSON-RPC 2.0 ends it at once as a
//! protocol error ([`Stop::ProtocolError`]): from then on it writes
//! nothing, refuses every order, and drops whatever else the server sends,
//! and the child's end, when it comes, posts no second end. A well-formed
//! message whose params do not read as its method's is dropped.

use std::collections::{HashMap, HashSet};

use lsp_types::{
    DidChangeTextDocumentParams, DidCloseTextDocumentParams, DidOpenTextDocumentParams,
    DidSaveTextDocumentParams, HoverParams, NumberOrString, ProgressParams, ProgressParamsValue,
    PublishDiagnosticsParams, TextDocumentContentChangeEvent, TextDocumentIdentifier,
    TextDocumentItem, TextDocumentPositionParams, VersionedTextDocumentIdentifier,
    WorkDoneProgress, WorkDoneProgressParams,
};
use serde_json::Value;

use crate::capabilities;
use crate::convert;
use crate::entry::{self, Entry};
use crate::jsonrpc::{self, Incoming, Kind, Outstanding};
use crate::queue::Queue;
use crate::reply::{Change, Encoding, Event, Position, Progress, Reply, Started, Stop, Sync};
use crate::uri;

/// The JSON-RPC error a request the client does not handle is answered with.
pub const METHOD_NOT_FOUND: i64 = -32601;

/// How the child ended, as its last delivery said.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Ending {
    /// It exited with this status.
    Exited(i32),
    /// It was ended by this signal.
    Signalled(i32),
    /// A message was longer than the bound.
    MessageTooLong,
    /// A read failed, or the child was ended by its job: the words.
    Failed(String),
}

/// An order Lean hands a session.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Order {
    /// The document at `path` is open, at `version`, with `text`.
    Open {
        /// Its absolute path.
        path: String,
        /// Its version.
        version: i32,
        /// Its text.
        text: String,
    },
    /// The document at `path` changed, to `version`, by `changes` in order.
    Change {
        /// Its absolute path.
        path: String,
        /// Its new version.
        version: i32,
        /// The changes.
        changes: Vec<Change>,
    },
    /// The document at `path` was saved.
    Save {
        /// Its absolute path.
        path: String,
    },
    /// The document at `path` is closed.
    Close {
        /// Its absolute path.
        path: String,
    },
    /// Ask what is at `position` of the open document `path`.
    Hover {
        /// Its absolute path.
        path: String,
        /// Where.
        position: Position,
    },
    /// End the session.
    End,
}

/// A message to write to the server, and the request of Lean's it readies
/// once it is written, with that request's reply.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Outgoing {
    /// The message's body, JSON text, which the writer frames.
    pub body: Vec<u8>,
    /// The request readied once it is written, and its reply then.
    pub then: Option<(u64, Reply)>,
}

/// Where the connection is in its life.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Stage {
    /// `initialize` sent, the start `start` waiting for its answer.
    Initializing {
        /// Lean's start request.
        start: u64,
    },
    /// `initialized` sent: documents and hovers may go.
    Running,
    /// `shutdown` sent, the end `end` waiting for its answer.
    ShuttingDown {
        /// Lean's end request.
        end: u64,
    },
    /// `exit` sent.
    Exiting,
    /// The session's last event is posted.
    Over,
}

/// One session.
pub struct Session {
    /// The language: every document's language id.
    language: String,
    /// Where the connection is.
    stage: Stage,
    /// The id of the client's next request.
    next_id: u64,
    /// The client's requests with no response yet.
    outstanding: Outstanding,
    /// The hovers whose answers are queued and not yet taken, by id and
    /// path: live until a `next` takes them.
    answered: Vec<(u64, String)>,
    /// Each open document's last version, by path.
    documents: HashMap<String, i32>,
    /// The encoding of the session's positions.
    encoding: Encoding,
    /// How the server takes a document's changes.
    sync: Sync,
    /// The language's entry.
    entry: Box<dyn Entry>,
    /// The `$/progress` work-done tokens open.
    tokens: HashSet<String>,
    /// The events not yet taken.
    queue: Queue,
    /// The id of every request of the server's, in the order asked, each
    /// answered at once.
    asked: Vec<Value>,
    /// The messages to write, oldest first.
    outgoing: Vec<Outgoing>,
    /// Lean's requests ready, oldest first, with their replies.
    ready: Vec<(u64, Reply)>,
}

impl std::fmt::Debug for Session {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        formatter
            .debug_struct("Session")
            .field("language", &self.language)
            .field("stage", &self.stage)
            .field("documents", &self.documents)
            .field("queue", &self.queue)
            .finish_non_exhaustive()
    }
}

/// `serialized`'s JSON text: a value of `lsp-types` always serialises.
fn json_text(serialized: Result<String, serde_json::Error>) -> String {
    serialized.unwrap_or_else(|_| "null".to_owned())
}

/// A progress token as one key, whether it is a number or a string.
fn token_key(token: &NumberOrString) -> String {
    match token {
        NumberOrString::Number(number) => format!("number {number}"),
        NumberOrString::String(text) => format!("string {text}"),
    }
}

/// What an error response says, in words: its message when it has one.
fn words_of(error: &Value) -> String {
    error["message"]
        .as_str()
        .map_or_else(|| error.to_string(), str::to_owned)
}

impl Session {
    /// A session of `language` in the root `root`, started as Lean's request
    /// `start`: `initialize` is queued to be written. None for a root that
    /// is not an absolute path.
    pub fn start(start: u64, root: &str, language: &str) -> Option<Self> {
        let params = capabilities::initialize_params_of(root)?;
        let mut session = Self {
            language: language.to_owned(),
            stage: Stage::Initializing { start },
            next_id: 1,
            outstanding: Outstanding::default(),
            answered: Vec::new(),
            documents: HashMap::new(),
            encoding: Encoding::Utf16,
            sync: Sync::Full,
            entry: entry::for_language(language),
            tokens: HashSet::new(),
            queue: Queue::default(),
            asked: Vec::new(),
            outgoing: Vec::new(),
            ready: Vec::new(),
        };
        session.outstanding.insert(0, Kind::Initialize);
        session.write(
            jsonrpc::request(0, "initialize", Some(&params.to_string())),
            None,
        );
        Some(session)
    }

    /// The messages to write, oldest first, taken.
    pub fn take_outgoing(&mut self) -> Vec<Outgoing> {
        std::mem::take(&mut self.outgoing)
    }

    /// Lean's requests ready, oldest first, with their replies, taken.
    pub fn take_ready(&mut self) -> Vec<(u64, Reply)> {
        std::mem::take(&mut self.ready)
    }

    /// The events Lean may see, oldest first, taken: from now on they are
    /// handed to Lean, so no withdrawal reaches them.
    pub fn take_events(&mut self) -> Vec<Event> {
        self.answered.clear();
        self.queue.take()
    }

    /// Whether an event is queued.
    pub fn has_events(&self) -> bool {
        !self.queue.is_empty()
    }

    /// Whether the session's last event is posted.
    pub fn is_over(&self) -> bool {
        self.stage == Stage::Over
    }

    /// The session's state now: `checking` while a work-done token is open
    /// or the entry says an open document's check is in progress, `checked`
    /// otherwise.
    pub fn progress(&self) -> Progress {
        if !self.tokens.is_empty() || self.entry.in_progress() {
            Progress::Checking
        } else {
            Progress::Checked
        }
    }

    /// Queues the message `body`, readying `then` once it is written.
    fn write(&mut self, body: Vec<u8>, then: Option<(u64, Reply)>) {
        self.outgoing.push(Outgoing { body, then });
    }

    /// Readies `request` refused, for `reason`.
    fn refuse(&mut self, request: u64, reason: impl Into<String>) {
        self.ready.push((request, Reply::Refused(reason.into())));
    }

    /// The id of the client's next request, taken.
    fn next_request(&mut self) -> u64 {
        let id = self.next_id;
        self.next_id += 1;
        id
    }

    /// Posts the session's state if it changed, once it has started and
    /// until `exit` is on its way.
    fn settle(&mut self) {
        if matches!(self.stage, Stage::Running | Stage::ShuttingDown { .. }) {
            let progress = self.progress();
            self.queue.state(progress);
        }
    }

    /// Withdraws every live hover of a document `which` picks: each gets its
    /// `$/cancelRequest`, lowest id first, and its queued answer is removed.
    fn withdraw_hovers(&mut self, which: impl Fn(&str) -> bool) {
        let mut ids = self
            .outstanding
            .withdraw(|kind| matches!(kind, Kind::Hover(path) if which(path)));
        let (queued, kept): (Vec<_>, Vec<_>) = std::mem::take(&mut self.answered)
            .into_iter()
            .partition(|(_, path)| which(path));
        self.answered = kept;
        for (id, _) in queued {
            self.queue.withdraw_hover(id);
            ids.push(id);
        }
        ids.sort_unstable();
        for id in ids {
            self.write(
                jsonrpc::notification("$/cancelRequest", Some(&format!("{{\"id\":{id}}}"))),
                None,
            );
        }
    }

    /// Ends the session for `stop`: a start or an end still waiting is
    /// refused, and `stop` is the last event.
    fn finish(&mut self, stop: Stop) {
        match self.stage {
            Stage::Initializing { start } => self.refuse(
                start,
                format!("the session ended before it started: {}", stop.describe()),
            ),
            Stage::ShuttingDown { end } => self.refuse(
                end,
                format!("the session ended before it shut down: {}", stop.describe()),
            ),
            Stage::Running | Stage::Exiting => {}
            Stage::Over => return,
        }
        self.stage = Stage::Over;
        self.outgoing.clear();
        self.queue.stopped(stop);
    }

    /// The child ended as `ending` says.
    pub fn ended(&mut self, ending: Ending) {
        let stop = match (self.stage, ending) {
            (Stage::Exiting, Ending::Exited(0)) => Stop::ShutDown,
            (_, Ending::Exited(code)) => Stop::Exited(code),
            (_, Ending::Signalled(signal)) => Stop::Signalled(signal),
            (_, Ending::MessageTooLong) => Stop::MessageTooLong,
            (_, Ending::Failed(words)) => Stop::Failed(words),
        };
        self.finish(stop);
    }

    /// The server sent the message `body`.
    pub fn received(&mut self, body: &[u8]) {
        if self.is_over() {
            return;
        }
        match jsonrpc::parse(body) {
            Err(words) => self.finish(Stop::ProtocolError(words)),
            Ok(Incoming::Response { id, outcome }) => self.response(&id, outcome),
            Ok(Incoming::Request { id, method, params }) => {
                self.server_request(id, &method, &params);
            }
            Ok(Incoming::Notification { method, params }) => self.notification(&method, params),
        }
    }

    /// The server's response `outcome` to the request `id`.
    fn response(&mut self, id: &Value, outcome: Result<Value, Value>) {
        let Some((number, pending)) = self.outstanding.take(id) else {
            return;
        };
        match pending.kind {
            Kind::Initialize => self.initialized(outcome),
            Kind::Hover(path) => {
                if pending.withdrawn {
                    return;
                }
                let (contents, range) =
                    outcome.map_or_else(|_| (String::new(), None), convert::hover);
                self.queue.hover(Event::Hover {
                    request: number,
                    encoding: self.encoding,
                    contents,
                    range,
                });
                self.answered.push((number, path));
            }
            Kind::Shutdown => {
                if let Stage::ShuttingDown { end } = self.stage {
                    self.outstanding.withdraw(|_| true);
                    self.write(
                        jsonrpc::notification("exit", None),
                        Some((end, Reply::Ended)),
                    );
                    self.stage = Stage::Exiting;
                }
            }
        }
    }

    /// The server's answer `outcome` to `initialize`.
    fn initialized(&mut self, outcome: Result<Value, Value>) {
        let Stage::Initializing { start } = self.stage else {
            return;
        };
        let result = match outcome {
            Ok(result) => result,
            Err(error) => {
                self.finish(Stop::ProtocolError(format!(
                    "the server answered initialize with an error: {}",
                    words_of(&error)
                )));
                return;
            }
        };
        match capabilities::encoding_of(&result) {
            Err(words) => self.finish(Stop::ProtocolError(words)),
            Ok(encoding) => {
                self.encoding = encoding;
                self.sync = capabilities::sync_of(&result);
                self.write(jsonrpc::notification("initialized", Some("{}")), None);
                self.stage = Stage::Running;
                self.ready.push((
                    start,
                    Reply::Started(Started {
                        session: 0,
                        encoding,
                        sync: self.sync,
                    }),
                ));
            }
        }
    }

    /// The server's request `id` of `method` with `params`, answered at once.
    fn server_request(&mut self, id: Value, method: &str, params: &Value) {
        if matches!(self.stage, Stage::Exiting) || self.asked.contains(&id) {
            return;
        }
        let body = match method {
            "workspace/configuration" => {
                let items = params["items"].as_array().map_or(0, Vec::len);
                jsonrpc::result(&id, &Value::Array(vec![Value::Null; items]))
            }
            "client/registerCapability" | "window/workDoneProgress/create" => {
                jsonrpc::result(&id, &Value::Null)
            }
            _ => jsonrpc::error(
                &id,
                METHOD_NOT_FOUND,
                &format!("this client does not handle {method}"),
            ),
        };
        self.asked.push(id);
        self.write(body, None);
    }

    /// The server's notification of `method` with `params`.
    fn notification(&mut self, method: &str, params: Value) {
        if matches!(self.stage, Stage::Exiting) {
            return;
        }
        match method {
            "textDocument/publishDiagnostics" => {
                if let Ok(published) = serde_json::from_value::<PublishDiagnosticsParams>(params)
                    && let Some(path) = uri::path_of(&published.uri)
                    && self.documents.contains_key(&path)
                {
                    let version = published
                        .version
                        .and_then(|version| u32::try_from(version).ok());
                    self.queue.diagnostics(Event::Diagnostics {
                        path,
                        version,
                        encoding: self.encoding,
                        items: convert::diagnostics(published),
                    });
                }
            }
            "$/progress" => {
                if let Ok(ProgressParams {
                    token,
                    value: ProgressParamsValue::WorkDone(progress),
                }) = serde_json::from_value::<ProgressParams>(params)
                {
                    match progress {
                        WorkDoneProgress::Begin(_) => {
                            self.tokens.insert(token_key(&token));
                        }
                        WorkDoneProgress::End(_) => {
                            self.tokens.remove(&token_key(&token));
                        }
                        WorkDoneProgress::Report(_) => {}
                    }
                }
            }
            _ => self.entry.notification(method, &params),
        }
        self.settle();
    }

    /// Hands the session Lean's order `order`, as the request `request`,
    /// which is ready at once when it is refused or a hover, and otherwise
    /// once its message is written.
    pub fn order(&mut self, request: u64, order: Order) {
        match self.stage {
            Stage::Running => {}
            Stage::Initializing { .. } => {
                return self.refuse(request, "the session has not started");
            }
            Stage::ShuttingDown { .. } | Stage::Exiting => {
                return self.refuse(request, "the session is ending");
            }
            Stage::Over => return self.refuse(request, "the session has ended"),
        }
        match order {
            Order::Open {
                path,
                version,
                text,
            } => self.open(request, path, version, text),
            Order::Change {
                path,
                version,
                changes,
            } => self.change(request, &path, version, changes),
            Order::Save { path } => {
                let Some(uri) = self.open_uri(request, &path) else {
                    return;
                };
                let params = DidSaveTextDocumentParams {
                    text_document: TextDocumentIdentifier { uri },
                    text: None,
                };
                self.notice(
                    request,
                    "textDocument/didSave",
                    &json_text(serde_json::to_string(&params)),
                );
            }
            Order::Close { path } => self.close(request, &path),
            Order::Hover { path, position } => self.hover(request, path, position),
            Order::End => {
                let id = self.next_request();
                self.outstanding.insert(id, Kind::Shutdown);
                self.write(jsonrpc::request(id, "shutdown", None), None);
                self.stage = Stage::ShuttingDown { end: request };
            }
        }
    }

    /// Queues the notice of `method` with `params`, readying `request`,
    /// `sent`, once it is written.
    fn notice(&mut self, request: u64, method: &str, params: &str) {
        self.write(
            jsonrpc::notification(method, Some(params)),
            Some((request, Reply::Sent)),
        );
    }

    /// The URI of the open document `path`, or none, `request` refused.
    fn open_uri(&mut self, request: u64, path: &str) -> Option<lsp_types::Uri> {
        if !self.documents.contains_key(path) {
            self.refuse(request, format!("{path} is not open"));
            return None;
        }
        let uri = uri::uri_of(path);
        if uri.is_none() {
            self.refuse(request, format!("{path} is not an absolute path"));
        }
        uri
    }

    /// Opens the document `path` at `version` with `text`.
    fn open(&mut self, request: u64, path: String, version: i32, text: String) {
        if self.documents.contains_key(&path) {
            return self.refuse(request, format!("{path} is open already"));
        }
        let Some(uri) = uri::uri_of(&path) else {
            return self.refuse(request, format!("{path} is not an absolute path"));
        };
        let params = DidOpenTextDocumentParams {
            text_document: TextDocumentItem {
                uri,
                language_id: self.language.clone(),
                version,
                text,
            },
        };
        self.documents.insert(path.clone(), version);
        self.entry.opened(&path);
        self.notice(
            request,
            "textDocument/didOpen",
            &json_text(serde_json::to_string(&params)),
        );
        self.settle();
    }

    /// Changes the document `path` to `version` by `changes`.
    fn change(&mut self, request: u64, path: &str, version: i32, changes: Vec<Change>) {
        let Some(&last) = self.documents.get(path) else {
            return self.refuse(request, format!("{path} is not open"));
        };
        if version <= last {
            return self.refuse(
                request,
                format!("version {version} of {path} is not greater than {last}"),
            );
        }
        if self.sync == Sync::Full
            && changes
                .iter()
                .any(|change| matches!(change, Change::Edit(..)))
        {
            return self.refuse(request, "the server takes only a document's whole text");
        }
        let Some(uri) = self.open_uri(request, path) else {
            return;
        };
        let params = DidChangeTextDocumentParams {
            text_document: VersionedTextDocumentIdentifier { uri, version },
            content_changes: changes
                .into_iter()
                .map(|change| match change {
                    Change::Whole(text) => TextDocumentContentChangeEvent {
                        range: None,
                        range_length: None,
                        text,
                    },
                    Change::Edit(range, text) => TextDocumentContentChangeEvent {
                        range: Some(convert::protocol_range(range)),
                        range_length: None,
                        text,
                    },
                })
                .collect(),
        };
        self.documents.insert(path.to_owned(), version);
        self.notice(
            request,
            "textDocument/didChange",
            &json_text(serde_json::to_string(&params)),
        );
    }

    /// Closes the document `path`: its live hovers withdrawn, its queued
    /// diagnostics removed, then `didClose`.
    fn close(&mut self, request: u64, path: &str) {
        let Some(uri) = self.open_uri(request, path) else {
            return;
        };
        self.withdraw_hovers(|of| of == path);
        self.queue.close(path);
        self.documents.remove(path);
        self.entry.closed(path);
        let params = DidCloseTextDocumentParams {
            text_document: TextDocumentIdentifier { uri },
        };
        self.notice(
            request,
            "textDocument/didClose",
            &json_text(serde_json::to_string(&params)),
        );
        self.settle();
    }

    /// Asks a hover of the document `path` at `position`, withdrawing every
    /// live hover first.
    fn hover(&mut self, request: u64, path: String, position: Position) {
        let Some(uri) = self.open_uri(request, &path) else {
            return;
        };
        self.withdraw_hovers(|_| true);
        let id = self.next_request();
        self.outstanding.insert(id, Kind::Hover(path));
        let params = HoverParams {
            text_document_position_params: TextDocumentPositionParams {
                text_document: TextDocumentIdentifier { uri },
                position: convert::position(position),
            },
            work_done_progress_params: WorkDoneProgressParams::default(),
        };
        self.write(
            jsonrpc::request(
                id,
                "textDocument/hover",
                Some(&json_text(serde_json::to_string(&params))),
            ),
            None,
        );
        self.ready.push((request, Reply::Asked(id)));
    }
}

#[cfg(test)]
mod tests;
