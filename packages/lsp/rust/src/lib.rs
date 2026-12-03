//! The service of the package `lsp`: a client of the Language Server
//! Protocol, on a streaming child the core's process service opened with
//! `Content-Length` framing and a Lean job handed over, posting plain
//! events and completing each request on the completion queue
//! (`docs/design/language-servers.md`, "The lsp crate, as built").
//!
//! It is `lsp-api`'s service `lsp`, which `lsp`'s Lean library binds
//! (`Lsp/Real.lean`): `start` hands it a child, `next` waits for a
//! session's events, and an order (`open`, `change`, `save`, `close`,
//! `hover`, `complete`, `resolve`, `end`) goes to a session from any job.
//!
//! It keeps the rules every service keeps (`editor-ffi`'s crate docs,
//! "Services and completions"):
//!
//! - **The caller names the request**, which a start refuses while its id
//!   is in use.
//! - **One completion for each request**, through the [`Completer`] port; a
//!   request withdrawn first ([`Lsp::cancel`]) gets none.
//! - **A flush is reported behind the work it covers** ([`Lsp::flush`]):
//!   every `start` and order started before it and not yet reported. A
//!   pending `next` is a long poll, which a flush does not wait for.
//! - **Plain data only**: a reply is taken by its request's id
//!   ([`Lsp::take`]), as the text `reply.rs` defines.
//!
//! And the session's:
//!
//! - **A `next` completes** at once when the session holds events, or once
//!   it queues one; a second `next` of a session while one is pending is
//!   refused at its start; a `next` after the session's last event is
//!   answered refused. Its reply is every event the session holds when it
//!   is taken, so the filtering rules (`queue.rs`) reach an event up to the
//!   moment Lean takes it; should they leave none, it is the session's
//!   state as it stands, so a batch is never empty.
//! - **A session's state is freed** once its last event is taken, or once
//!   it has ended after its job withdrew a `next` of it, or its start was
//!   refused because it ended first. A withdrawn `start` drops the session,
//!   as no job knows its number: its writer ends, and nothing more is
//!   written to its child, which its job ends.
//!
//! The connection is the sans-IO session (`session.rs`), held under the
//! service's one lock. The logic is here and there, over two ports: the
//! [`Completer`] and the [`Connector`], which connects a session to a child.
//! Its tests run on the package wrapper's `RecordingCompleter` and a
//! connector whose writes land in a vector the test reads, so every report
//! is made on the test's thread. The real connector ([`Threads`]) takes the
//! child over through the stream source it is handed, the package runtime
//! the core gave the library ([`editor_package::Runtime`]), and runs two
//! threads a session: `lsp-pull`, which hands each message the child
//! delivers to the session, and `lsp-write`, the child's one writer, which
//! writes each framed message in the order the session queued them under
//! the lock, so no caller of the C table blocks on a pipe.
//!
//! The crate is a library of its own, loaded by the core when the editor
//! starts (docs/design/packages.md, "A package's library, staged and loaded,
//! as built"): its one export is its init, [`ffi::editor_package_init`],
//! declared with the wrapper's macro, which is handed the core's package
//! runtime, registers the service `lsp` through it, and answers the table of
//! C functions the glue forwards lsp's `@[extern]` calls through
//! ([`ffi::LspFunctions`]). `tests/init.rs` runs the init and the table on
//! the wrapper's fake runtime, and `tests/not_loaded.rs` the table before
//! any init.
//!
//! No `lsp-types` type leaves the crate: the table's functions and the plain
//! events are the crate's own, and the root `deny.toml` lets no other crate
//! depend on `lsp-types`. The crate depends on nothing of the editor's but
//! the wrapper (`editor-package`, over the runtime's definitions, with no
//! static): it reaches the core only through the runtime, so it holds no
//! copy of the core's statics. It has no `unsafe` of its own, which the
//! compiler holds (`#![deny(unsafe_code)]`, with no site allowed).

#![deny(unsafe_code)]

pub mod capabilities;
pub mod convert;
pub mod entry;
pub mod ffi;
pub mod jsonrpc;
pub mod lean;
pub mod queue;
pub mod reply;
pub mod session;
pub mod stream;
pub mod uri;

use std::collections::HashMap;
use std::sync::mpsc;
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::thread::{self, JoinHandle};

use editor_package::Completer;
use editor_package::stream::{ChildStreams, StreamSource};

use crate::reply::{Event, Reply};
use crate::session::{Ending, Order, Outgoing, Session};

/// What a session's connection hands the service.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Inbound {
    /// A message's body the child delivered.
    Body(Vec<u8>),
    /// How the child ended: the last thing the pull hands over.
    Ended(Ending),
    /// A message was written, or its write refused with the platform's
    /// words, readying `request` with `reply` or a refusal.
    Wrote {
        /// The request the message readies.
        request: u64,
        /// Its reply once written.
        reply: Reply,
        /// The write, or why it was refused.
        written: Result<(), String>,
    },
}

/// Where a session's connection hands the service what it received.
pub type Inbox = Arc<dyn Fn(Inbound) + Send + Sync>;

/// Where the service hands a session's messages to be written, in order.
pub trait Outlet: Send {
    /// Hands `message` to be written after every one handed before.
    fn send(&self, message: Outgoing);
}

/// What connects a session to a child: the real one takes it over and runs
/// it on threads ([`Threads`]); a test's lands its writes in a vector.
pub trait Connector {
    /// Connects a session to the streaming child `child`, handing what it
    /// receives to `inbox`, and gives where its messages go.
    ///
    /// # Errors
    ///
    /// Why it could not: the take-over was refused, or no thread was given.
    fn connect(&self, child: u64, inbox: Inbox) -> Result<Box<dyn Outlet>, String>;
}

/// The real outlet: a channel to the session's writer thread.
struct Channel(mpsc::Sender<Outgoing>);

impl Outlet for Channel {
    fn send(&self, message: Outgoing) {
        // A writer that has ended has nothing left to write to.
        let _ = self.0.send(message);
    }
}

/// The real connector: takes the child over through its stream source `S`
/// (the package runtime, [`editor_package::Runtime`], in the library), and
/// runs the pull of the child's output on one thread and its writer on
/// another (`docs/design/rust-library.md`, "Threads").
#[derive(Debug)]
pub struct Threads<S> {
    /// What takes a child over.
    source: S,
    /// The threads started and not yet joined: those that have ended are
    /// joined at the next start, so none is left detached.
    workers: Mutex<Vec<JoinHandle<()>>>,
}

impl<S: StreamSource> Threads<S> {
    /// A connector over `source` that has started nothing.
    pub fn new(source: S) -> Self {
        Self {
            source,
            workers: Mutex::new(Vec::new()),
        }
    }

    /// Runs the session's pull and writer over the taken-over child
    /// `streams`.
    fn run(&self, streams: Box<dyn ChildStreams>, inbox: Inbox) -> Result<Box<dyn Outlet>, String> {
        let streams: Arc<dyn ChildStreams> = Arc::from(streams);
        let (sender, receiver) = mpsc::channel::<Outgoing>();
        let writer = {
            let streams = Arc::clone(&streams);
            let inbox = Arc::clone(&inbox);
            thread::Builder::new()
                .name("lsp-write".into())
                .spawn(move || stream::write_all(&*streams, &receiver, &*inbox))
                .map_err(|error| format!("no thread for the writer: {error}"))?
        };
        let pump = stream::Pump::new(streams, inbox);
        let pull = thread::Builder::new()
            .name("lsp-pull".into())
            .spawn(move || while pump.step() {})
            .map_err(|error| format!("no thread for the pull: {error}"))?;
        let mut workers = self.workers.lock().unwrap_or_else(PoisonError::into_inner);
        #[expect(
            clippy::disallowed_methods,
            reason = "reaps the threads that have ended, so the list stays short; it never waits and decides nothing a test sees"
        )]
        let (ended, running): (Vec<_>, Vec<_>) =
            workers.drain(..).partition(JoinHandle::is_finished);
        for ended in ended {
            let _ = ended.join();
        }
        *workers = running;
        workers.push(writer);
        workers.push(pull);
        Ok(Box::new(Channel(sender)))
    }
}

impl<S: StreamSource> Connector for Threads<S> {
    fn connect(&self, child: u64, inbox: Inbox) -> Result<Box<dyn Outlet>, String> {
        let streams = self
            .source
            .take_over(child)
            .map_err(|refused| format!("the take-over was refused: {refused:?}"))?;
        self.run(streams, inbox)
    }
}

/// What a request is of.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Kind {
    /// A `start` of the session.
    Start,
    /// A `next` of the session.
    Next,
    /// An order to the session.
    Order,
}

/// A request in use: started and not yet taken or withdrawn.
#[derive(Debug)]
struct Request {
    /// What it is of.
    kind: Kind,
    /// The session it names.
    session: u64,
    /// Its reply, once it is ready; a `next`'s is made when it is taken.
    reply: Option<Reply>,
    /// Whether it is ready to be taken.
    ready: bool,
    /// Whether its report has been made, so a flush need not wait for it.
    reported: bool,
}

/// A session the service holds.
struct Held {
    /// The connection.
    session: Session,
    /// Where its messages go, once the connector has connected it.
    outlet: Option<Box<dyn Outlet>>,
    /// The `next` waiting for its events.
    waiting: Option<u64>,
    /// Whether its job has gone: a `next` of it was withdrawn, or its start
    /// was refused because it ended first, so no job takes its events.
    abandoned: bool,
}

/// A flush not yet reported.
#[derive(Debug)]
struct Flush {
    /// Its id.
    id: u64,
    /// The requests it waits for.
    waiting: Vec<u64>,
}

/// What the service holds.
#[derive(Default)]
struct State {
    /// The requests in use, by id.
    requests: HashMap<u64, Request>,
    /// The sessions, by number.
    sessions: HashMap<u64, Held>,
    /// The last session's number.
    numbered: u64,
    /// The flushes not yet reported, oldest first.
    flushes: Vec<Flush>,
}

impl State {
    /// Takes `id` out of every flush's wait, and gives the flushes that then
    /// wait for nothing, oldest first.
    fn settled(&mut self, id: u64) -> Vec<u64> {
        for flush in &mut self.flushes {
            flush.waiting.retain(|&waited| waited != id);
        }
        let (ready, waiting): (Vec<_>, Vec<_>) = self
            .flushes
            .drain(..)
            .partition(|flush| flush.waiting.is_empty());
        self.flushes = waiting;
        ready.into_iter().map(|flush| flush.id).collect()
    }

    /// Readies `id` with `reply`, if it is still in use: whether to report
    /// it.
    fn ready(&mut self, id: u64, reply: Option<Reply>) -> bool {
        match self.requests.get_mut(&id) {
            Some(request) => {
                request.reply = reply;
                request.ready = true;
                true
            }
            None => false,
        }
    }

    /// Starts the request `id` of `kind` on the session `session`, if `id`
    /// is free: whether it started.
    fn begin(&mut self, id: u64, kind: Kind, session: u64) -> bool {
        if self.requests.contains_key(&id) {
            return false;
        }
        self.requests.insert(
            id,
            Request {
                kind,
                session,
                reply: None,
                ready: false,
                reported: false,
            },
        );
        true
    }

    /// Frees the session `number` once nothing of it is left to take: its
    /// last event posted and taken, or posted after its job went.
    fn free_if_done(&mut self, number: u64) {
        let done = self.sessions.get(&number).is_some_and(|held| {
            held.session.is_over()
                && held.waiting.is_none()
                && (!held.session.has_events() || held.abandoned)
        });
        let referenced = self
            .requests
            .values()
            .any(|request| request.session == number && request.kind == Kind::Next);
        if done && !referenced {
            self.sessions.remove(&number);
        }
    }

    /// Hands the session `number`'s messages to its outlet, once it has one,
    /// readies the requests it has ready, and its waiting `next` once it
    /// holds events or has ended, and frees it once it is done: the requests
    /// to report.
    fn after(&mut self, number: u64) -> Vec<u64> {
        let Some(held) = self.sessions.get_mut(&number) else {
            return Vec::new();
        };
        if let Some(outlet) = &held.outlet {
            for message in held.session.take_outgoing() {
                outlet.send(message);
            }
        }
        let ready = held.session.take_ready();
        let over = held.session.is_over();
        let waiting = if held.session.has_events() || over {
            held.waiting.take()
        } else {
            None
        };
        let mut report = Vec::new();
        for (id, reply) in ready {
            let starting = self
                .requests
                .get(&id)
                .is_some_and(|request| request.kind == Kind::Start);
            let reply = match reply {
                Reply::Started(mut started) => {
                    started.session = number;
                    Reply::Started(started)
                }
                Reply::Refused(reason) => {
                    // A start refused because the session ended first: no
                    // job will know the session's number.
                    if starting && let Some(held) = self.sessions.get_mut(&number) {
                        held.abandoned = true;
                    }
                    Reply::Refused(reason)
                }
                other => other,
            };
            if self.ready(id, Some(reply)) {
                report.push(id);
            }
        }
        if let Some(id) = waiting
            && self.ready(id, None)
        {
            report.push(id);
        }
        if over {
            self.free_if_done(number);
        }
        report
    }
}

/// The service, reporting through `C` and connecting sessions through `K`.
pub struct Lsp<C, K> {
    /// What the service and its sessions' inboxes share.
    shared: Arc<Shared<C>>,
    /// What connects a session.
    connector: K,
}

/// What [`Lsp`] and its sessions' inboxes share.
struct Shared<C> {
    /// What reports that a request has finished.
    completer: C,
    /// The requests and the sessions.
    state: Mutex<State>,
}

impl<C> Shared<C> {
    /// Locks the state. The lock is never held while the completer runs, and
    /// a session's code takes no lock of its own, so a poisoned lock still
    /// guards a consistent state.
    fn state(&self) -> MutexGuard<'_, State> {
        self.state.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

impl<C: Completer> Shared<C> {
    /// Reports each of `ids`, then marks it reported and reports each flush
    /// that waited only for it, behind it.
    fn report(&self, ids: Vec<u64>) {
        for id in ids {
            self.completer.complete(id);
            let ready = {
                let mut state = self.state();
                if let Some(request) = state.requests.get_mut(&id) {
                    request.reported = true;
                }
                state.settled(id)
            };
            for flush in ready {
                self.completer.complete(flush);
            }
        }
    }

    /// What the session `number`'s connection handed over.
    fn inbound(&self, number: u64, inbound: Inbound) {
        let report = {
            let mut state = self.state();
            match inbound {
                Inbound::Body(body) => match state.sessions.get_mut(&number) {
                    Some(held) => {
                        held.session.received(&body);
                        state.after(number)
                    }
                    None => Vec::new(),
                },
                Inbound::Ended(ending) => match state.sessions.get_mut(&number) {
                    Some(held) => {
                        held.session.ended(ending);
                        state.after(number)
                    }
                    None => Vec::new(),
                },
                Inbound::Wrote {
                    request,
                    reply,
                    written,
                } => {
                    let reply = match written {
                        Ok(()) => reply,
                        Err(words) => Reply::Refused(words),
                    };
                    if state.ready(request, Some(reply)) {
                        vec![request]
                    } else {
                        Vec::new()
                    }
                }
            }
        };
        self.report(report);
    }
}

impl<C: Completer + Send + Sync + 'static, K: Connector> Lsp<C, K> {
    /// A service that reports through `completer` and connects sessions
    /// through `connector`, with no request.
    pub fn new(completer: C, connector: K) -> Self {
        Self {
            shared: Arc::new(Shared {
                completer,
                state: Mutex::new(State::default()),
            }),
            connector,
        }
    }

    /// Starts a session of `language` in the root `root` on the streaming
    /// child `child`, as the request `id`. It completes once the server has
    /// answered `initialize` and `initialized` is on its way, or refused if
    /// the session ends first. Whether it started: not while `id` is in
    /// use, for a root that is no absolute path, nor when the child could
    /// not be taken over.
    pub fn start(&self, id: u64, child: u64, root: &str, language: &str) -> bool {
        let number = {
            let mut state = self.shared.state();
            if state.requests.contains_key(&id) {
                return false;
            }
            let Some(session) = Session::start(id, root, language) else {
                return false;
            };
            state.numbered += 1;
            let number = state.numbered;
            state.begin(id, Kind::Start, number);
            // Held before the connector runs, so nothing it hands over is
            // lost.
            state.sessions.insert(
                number,
                Held {
                    session,
                    outlet: None,
                    waiting: None,
                    abandoned: false,
                },
            );
            number
        };
        let shared = Arc::clone(&self.shared);
        let inbox: Inbox = Arc::new(move |inbound| shared.inbound(number, inbound));
        match self.connector.connect(child, inbox) {
            Ok(outlet) => {
                let report = {
                    let mut state = self.shared.state();
                    if let Some(held) = state.sessions.get_mut(&number) {
                        held.outlet = Some(outlet);
                        state.after(number)
                    } else {
                        // Withdrawn while the connector ran: dropped, which
                        // ends its writer.
                        drop(state);
                        drop(outlet);
                        Vec::new()
                    }
                };
                self.shared.report(report);
                true
            }
            Err(_) => {
                let mut state = self.shared.state();
                state.sessions.remove(&number);
                state.requests.remove(&id);
                false
            }
        }
    }

    /// Waits for the session's next events, as the request `id`, which
    /// completes once the session holds one. Whether it started: not while
    /// `id` is in use, for a session not held, nor while another `next` of
    /// it is pending.
    pub fn next(&self, id: u64, session: u64) -> bool {
        let report = {
            let mut state = self.shared.state();
            if state.requests.contains_key(&id) {
                return false;
            }
            let Some(held) = state.sessions.get_mut(&session) else {
                return false;
            };
            if held.waiting.is_some() {
                return false;
            }
            let now = held.session.has_events() || held.session.is_over();
            if !now {
                held.waiting = Some(id);
            }
            state.requests.insert(
                id,
                Request {
                    kind: Kind::Next,
                    session,
                    reply: None,
                    ready: now,
                    reported: false,
                },
            );
            now
        };
        if report {
            self.shared.report(vec![id]);
        }
        true
    }

    /// Hands the session `session` `order`, as the request `id`, which
    /// completes as the session says (`session.rs`), or refused at once when
    /// the session is not held or has ended. Whether it started: not while
    /// `id` is in use.
    pub fn order(&self, id: u64, session: u64, order: Order) -> bool {
        let report = {
            let mut state = self.shared.state();
            if !state.begin(id, Kind::Order, session) {
                return false;
            }
            match state.sessions.get_mut(&session) {
                Some(held) if !held.session.is_over() => {
                    held.session.order(id, order);
                    state.after(session)
                }
                _ => {
                    state.ready(
                        id,
                        Some(Reply::Refused(format!("the session {session} has ended"))),
                    );
                    vec![id]
                }
            }
        };
        self.shared.report(report);
        true
    }

    /// The reply to the request `id`, once it is ready, after which `id` is
    /// free; `None`, changing nothing, before then and for an id not in use.
    /// A `next`'s reply is every event its session holds now, or refused
    /// once the session has ended and none is left.
    pub fn take(&self, id: u64) -> Option<Reply> {
        let mut state = self.shared.state();
        if !state.requests.get(&id)?.ready {
            return None;
        }
        let request = state.requests.remove(&id)?;
        let reply = match request.kind {
            Kind::Next => match state.sessions.get_mut(&request.session) {
                Some(held) => {
                    let events = held.session.take_events();
                    if !events.is_empty() {
                        Reply::Batch(events)
                    } else if held.session.is_over() {
                        Reply::Refused(format!("the session {} has ended", request.session))
                    } else {
                        // Every event that readied it was filtered out
                        // before it was taken: the state as it stands.
                        Reply::Batch(vec![Event::State(held.session.progress())])
                    }
                }
                None => Reply::Refused(format!("the session {} has ended", request.session)),
            },
            Kind::Start | Kind::Order => request
                .reply
                .unwrap_or_else(|| Reply::Refused("no reply".to_owned())),
        };
        state.free_if_done(request.session);
        Some(reply)
    }

    /// Withdraws the request `id`, and says whether it was in use: it is
    /// reported to nobody if it was not yet. A `next` withdrawn leaves its
    /// session's events for the next one, and the session is freed once it
    /// has ended. A `start` withdrawn, before it completes or once it is
    /// ready and not taken, drops its session: no job knows its number, so
    /// no order or `next` can reach it, and its writer ends. A flush that
    /// waited only for it is reported.
    pub fn cancel(&self, id: u64) -> bool {
        let (cancelled, ready, dropped) = {
            let mut state = self.shared.state();
            match state.requests.remove(&id) {
                Some(request) => {
                    let mut dropped = None;
                    match request.kind {
                        Kind::Start => dropped = state.sessions.remove(&request.session),
                        Kind::Next => {
                            if let Some(held) = state.sessions.get_mut(&request.session) {
                                if held.waiting == Some(id) {
                                    held.waiting = None;
                                }
                                held.abandoned = true;
                            }
                        }
                        Kind::Order => {}
                    }
                    state.free_if_done(request.session);
                    (true, state.settled(id), dropped)
                }
                None => (false, Vec::new(), None),
            }
        };
        // Dropped outside the lock.
        drop(dropped);
        for flush in ready {
            self.shared.completer.complete(flush);
        }
        cancelled
    }

    /// Reports `id` once every `start` and order started before this call
    /// has been reported or withdrawn, behind their reports: at once when
    /// none is in flight. A pending `next` is not waited for.
    pub fn flush(&self, id: u64) {
        {
            let mut state = self.shared.state();
            let waiting: Vec<u64> = state
                .requests
                .iter()
                .filter(|(_, request)| request.kind != Kind::Next && !request.reported)
                .map(|(&waited, _)| waited)
                .collect();
            if !waiting.is_empty() {
                state.flushes.push(Flush { id, waiting });
                return;
            }
        }
        self.shared.completer.complete(id);
    }

    /// How many sessions the service holds.
    pub fn sessions(&self) -> usize {
        self.shared.state().sessions.len()
    }
}

#[cfg(test)]
mod tests;
