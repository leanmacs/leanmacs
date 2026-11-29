//! A session's two threads' loops over the taken-over child: the pull
//! ([`Pump::step`]) and the writer ([`write_all`]).
//!
//! - **Pulled**: each pull of the child ([`ChildStreams::pull`]) hands each
//!   message body of its standard output to the session, in order, and
//!   drops its standard error, which is pulled all the same so the child
//!   never blocks on it. The core frames standard output as
//!   `Content-Length` messages and bounds them (`LspApi.Job.start`), so a
//!   body arrives whole and a message past the bound arrives as the end it
//!   caused. The last delivery says how the child ended ([`ending_of`]),
//!   which is the last thing handed over; a pull answered cancelled (the
//!   child was ended by its job) ends it as a failure that says so.
//! - **Written**: each message the session queued is framed
//!   (`jsonrpc::frame`) and written whole, one [`ChildStreams::write`] a
//!   message, in the order queued, from the writer's own thread, the
//!   child's one writer. A message that readies one of Lean's requests
//!   hands the write's outcome back, the platform's words when its input
//!   is closed.
//!
//! Each loop is tested on the package wrapper's scripted child
//! (`editor_package::stream::fake::ScriptedChild`), each delivery scripted
//! as the core frames it.

use std::sync::Arc;
use std::sync::mpsc::Receiver;

use editor_package::frame::Frames;
use editor_package::stream::{ChildStreams, Ended, Pulled};

use crate::session::{Ending, Outgoing};
use crate::{Inbound, Inbox, jsonrpc};

/// What a pull answered cancelled says: the child was ended by its job.
pub const ENDED_BY_ITS_JOB: &str = "the child was ended by its job";

/// How `ended` reads as the session's end.
pub fn ending_of(ended: &Ended) -> Ending {
    match ended {
        Ended::Exited { code } => Ending::Exited(*code),
        Ended::Signalled { signal } => Ending::Signalled(*signal),
        Ended::MessageTooLong { .. } => Ending::MessageTooLong,
        Ended::LineTooLong { bound, .. } => Ending::Failed(format!(
            "a line of standard error was longer than {bound} bytes"
        )),
        Ended::Failed(words) => Ending::Failed(words.clone()),
    }
}

/// What pulls the child's standard output into the session.
pub struct Pump {
    /// The child.
    streams: Arc<dyn ChildStreams>,
    /// Where its messages and its end go.
    inbox: Inbox,
}

impl Pump {
    /// A pump of `streams` into `inbox`.
    pub fn new(streams: Arc<dyn ChildStreams>, inbox: Inbox) -> Self {
        Self { streams, inbox }
    }

    /// Pulls once: hands on every body of standard output delivered, drops
    /// standard error, and at the child's end, or its cancel, hands on how
    /// it ended. Whether to pull again.
    pub fn step(&self) -> bool {
        let Pulled::Delivered(delivery) = self.streams.pull() else {
            (self.inbox)(Inbound::Ended(Ending::Failed(ENDED_BY_ITS_JOB.to_owned())));
            return false;
        };
        let bodies = match delivery.out {
            Frames::Messages(bodies) | Frames::Lines(bodies) => bodies,
            Frames::Bytes(bytes) if bytes.is_empty() => Vec::new(),
            Frames::Bytes(bytes) => vec![bytes],
        };
        for body in bodies {
            (self.inbox)(Inbound::Body(body));
        }
        match delivery.ended {
            Some(ended) => {
                (self.inbox)(Inbound::Ended(ending_of(&ended)));
                false
            }
            None => true,
        }
    }
}

/// Writes each message `messages` gives, framed, through `streams`, in
/// order, until every sender has gone, handing each write's outcome to
/// `inbox` for a message that readies a request.
pub fn write_all(
    streams: &dyn ChildStreams,
    messages: &Receiver<Outgoing>,
    inbox: &(dyn Fn(Inbound) + Send + Sync),
) {
    for message in messages {
        let written = streams
            .write(jsonrpc::frame(&message.body))
            .map_err(|closed| closed.0);
        if let Some((request, reply)) = message.then {
            inbox(Inbound::Wrote {
                request,
                reply,
                written,
            });
        }
    }
}

#[cfg(test)]
mod tests {
    use std::sync::Mutex;
    use std::sync::mpsc;

    use editor_package::frame::Stream;
    use editor_package::stream::Delivery;
    use editor_package::stream::fake::ScriptedChild;

    use super::*;
    use crate::reply::Reply;

    /// An inbox that records what it is handed, and its record.
    fn recording() -> (Inbox, Arc<Mutex<Vec<Inbound>>>) {
        let record: Arc<Mutex<Vec<Inbound>>> = Arc::default();
        let into = Arc::clone(&record);
        (
            Arc::new(move |inbound| into.lock().expect("unpoisoned").push(inbound)),
            record,
        )
    }

    /// What `record` holds, taken.
    fn taken(record: &Mutex<Vec<Inbound>>) -> Vec<Inbound> {
        std::mem::take(&mut *record.lock().expect("unpoisoned"))
    }

    /// A delivery of the bodies `out` of standard output, the lines `err` of
    /// standard error, and `ended`.
    fn delivery(out: &[&str], err: &[&str], ended: Option<Ended>) -> Delivery {
        Delivery {
            out: Frames::Messages(out.iter().map(|body| body.as_bytes().to_vec()).collect()),
            err: Frames::Lines(err.iter().map(|line| line.as_bytes().to_vec()).collect()),
            ended,
        }
    }

    #[test]
    fn bodies_are_handed_on_in_order_standard_error_is_dropped_and_the_exit_comes_last() {
        let child = ScriptedChild::new(true)
            .delivery(delivery(
                &["{\"one\":1}", "{\"two\":2}"],
                &["a line on stderr"],
                None,
            ))
            .delivery(delivery(
                &["{\"three\":3}"],
                &[],
                Some(Ended::Exited { code: 0 }),
            ));
        let (inbox, record) = recording();
        let pump = Pump::new(Arc::new(child), inbox);
        assert!(pump.step());
        assert_eq!(
            taken(&record),
            [
                Inbound::Body(b"{\"one\":1}".to_vec()),
                Inbound::Body(b"{\"two\":2}".to_vec())
            ]
        );
        assert!(!pump.step(), "the child's end is the last pull");
        assert_eq!(
            taken(&record),
            [
                Inbound::Body(b"{\"three\":3}".to_vec()),
                Inbound::Ended(Ending::Exited(0))
            ]
        );
    }

    #[test]
    fn each_end_maps_and_a_cancel_says_the_job_ended_the_child() {
        let end = |ended: Ended| {
            let (inbox, record) = recording();
            let pump = Pump::new(
                Arc::new(ScriptedChild::new(true).delivery(delivery(&[], &[], Some(ended)))),
                inbox,
            );
            assert!(!pump.step());
            taken(&record)
        };
        assert_eq!(
            end(Ended::Signalled { signal: 15 }),
            [Inbound::Ended(Ending::Signalled(15))]
        );
        assert_eq!(
            end(Ended::MessageTooLong {
                stream: Stream::Out,
                bound: 16
            }),
            [Inbound::Ended(Ending::MessageTooLong)]
        );
        assert_eq!(
            end(Ended::Failed("a bad header".into())),
            [Inbound::Ended(Ending::Failed("a bad header".into()))]
        );
        assert!(matches!(
            end(Ended::LineTooLong {
                stream: Stream::Err,
                bound: 8
            })
            .as_slice(),
            [Inbound::Ended(Ending::Failed(_))]
        ));

        let cancelled = ScriptedChild::new(true);
        let (inbox, record) = recording();
        let pump = Pump::new(Arc::new(cancelled.clone()), inbox);
        cancelled.cancel();
        assert!(!pump.step());
        assert_eq!(
            taken(&record),
            [Inbound::Ended(Ending::Failed(ENDED_BY_ITS_JOB.into()))]
        );
    }

    #[test]
    fn the_writer_writes_one_framed_message_a_write_in_order_and_a_closed_input_is_refused_with_its_words()
     {
        let child = ScriptedChild::new(true);
        let (inbox, record) = recording();
        let (sender, receiver) = mpsc::channel();
        sender
            .send(Outgoing {
                body: b"{\"a\":1}".to_vec(),
                then: None,
            })
            .expect("sent");
        sender
            .send(Outgoing {
                body: b"{}".to_vec(),
                then: Some((7, Reply::Sent)),
            })
            .expect("sent");
        drop(sender);
        write_all(&child, &receiver, &*inbox);
        assert_eq!(
            child.written(),
            [
                b"Content-Length: 7\r\n\r\n{\"a\":1}".to_vec(),
                b"Content-Length: 2\r\n\r\n{}".to_vec()
            ]
        );
        assert_eq!(
            taken(&record),
            [Inbound::Wrote {
                request: 7,
                reply: Reply::Sent,
                written: Ok(())
            }]
        );

        let closed = ScriptedChild::new(false);
        let (sender, receiver) = mpsc::channel();
        sender
            .send(Outgoing {
                body: b"{}".to_vec(),
                then: Some((8, Reply::Ended)),
            })
            .expect("sent");
        drop(sender);
        write_all(&closed, &receiver, &*inbox);
        let refused = taken(&record);
        assert!(
            matches!(
                refused.as_slice(),
                [Inbound::Wrote { request: 8, written: Err(words), .. }] if !words.is_empty()
            ),
            "{refused:?}"
        );
    }
}
