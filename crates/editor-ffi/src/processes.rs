//! The process service: commands run to their end, and streaming children
//! read and written a request at a time, completed through the completion
//! queue.
//!
//! This is the third service behind the completion queue, in the shape of
//! the timer and the file services (the crate docs, "Services and
//! completions"). A job in Lean asks for a run with an id
//! ([`editor_ffi_processes_run`]); it returns at once, the service's run
//! thread does the work, keeps the result under the id and queues an
//! [`EventKind::Completion`](crate::events::EventKind::Completion) whose code
//! is the id; the caller then takes the result once
//! ([`editor_ffi_processes_take`]). Rust never calls Lean.
//!
//! What a run does, and every rule of the service (which commands are
//! refused before a spawn, the output limit, what cancelling means, that
//! shutdown kills every group and reaps every child) is `editor-process`'s
//! ([`editor_process::service::Service`]), pinned there on the port's fake
//! and, by the contract, on real processes. This module only takes a
//! command apart, forwards, and lays a result out.
//!
//! The pieces:
//!
//! - [`command_of`] reads a command and its limit from words and one
//!   string, trusting nothing.
//! - [`encoded`] lays a [`RunResult`] out as a status, words, a detail and
//!   the two streams.
//! - [`open_of`] reads an open of a streaming child, and [`encoded_stream`]
//!   lays a reply about one out in the same record.
//! - The process has one service, over the machine's processes
//!   (`editor_process_std::StdProcesses`), in a static made on its first
//!   use. That static is the one place in this crate's sources that makes
//!   the adapter: the root `clippy.toml` refuses its constructor
//!   everywhere else, so the unit tests below run on the fake and start no
//!   process.
//! - [`editor_ffi_library_start`] provides that service as
//!   `editor-service`'s stream source (the private module `streams`, a
//!   zero-sized value that forwards to the static), so a package's crate
//!   takes over a streaming child a job opened through `editor-service`
//!   alone ([`editor_service::stream::take_over`]). The child is then the
//!   crate's to pull and write, and the job's read, write and close of it
//!   are refused; its cancel and shutdown still end it.
//!
//! # How a command crosses
//!
//! Words, then one string that holds every text of the command end to end,
//! in the words' order:
//!
//! | Words | Then |
//! |---|---|
//! | the limit, in bytes, of each stream | |
//! | clear: 0 or 1 | |
//! | the count of arguments | the byte length of each |
//! | the count of variables set | the byte lengths of each name and its value |
//! | the count of variables unset | the byte length of each |
//! | the byte length of the program | |
//! | the byte length of the directory | |
//!
//! Words that cannot be read, a clear that is neither 0 nor 1, lengths that
//! do not add up to the string, a length that ends inside a character, and
//! a string that is not UTF-8 are refused: the run is not started and the
//! call returns false.
//!
//! # How a result crosses
//!
//! [`editor_ffi_processes_take`] fills a [`RawProcessResult`]: a status,
//! words, a detail string and the two streams' bytes, each a buffer the
//! caller hands back with [`editor_ffi_text_free`](crate::text::editor_ffi_text_free).
//!
//! | Result | Status | Words |
//! |---|---|---|
//! | Ran | 0 | the exit's kind (0 a status, 1 a signal), then its number |
//! | The directory is not absolute | 1 | |
//! | The program is not absolute and names a directory | 2 | |
//! | Not found | 3 | |
//! | Denied | 4 | |
//! | A stream past the limit | 5 | the stream (0 out, 1 err), the limit |
//! | Shut down | 6 | |
//! | Failed | 7 | |
//! | Cut: a run that keeps its head went past its limit | 9 | |
//! | Ended: a run that keeps its ends went past its limit | 13 | the exit's kind and number, as Ran's; then for each stream, out then err: what was kept (0 whole, 1 its ends), how many bytes it wrote, and its head's length |
//!
//! Every refusal carries its detail, the platform's words naming the
//! program and the directory. The streams are empty but for a run that
//! ran, was cut or ended: a cut run's standard output is its first `limit`
//! bytes, and an ended run's stream is all of it, or its head then its
//! tail, split at the head's length. Status 8 is a refusal as input
//! closed, and 10 to 12 are a streaming child's, so 9 was the first a
//! run's result did not use, and 13 the next after it.
//!
//! # How a streaming child crosses
//!
//! An open's words are three, then a run's words above, then its string:
//!
//! | Words | Then |
//! |---|---|
//! | the input: 0 closed, 1 a pipe | |
//! | the framing of standard output: 0 lines, 1 bytes, 2 Content-Length | |
//! | the framing of standard error, the same | |
//! | a run's words, whose limit is the bound | a run's string |
//!
//! Words that spell no open are refused: the child is not started and the
//! call returns false. The child is named by the open's id from then on;
//! each read, write and close is a wait with an id of its own, completed
//! once on the completion queue. Every reply crosses as a
//! [`RawStreamReply`], the record of a run's result:
//!
//! | Reply | Status | Words |
//! |---|---|---|
//! | A refusal | 1, 2, 3, 4, 6, 7, as a run's | |
//! | Input closed | 8 | |
//! | Opened | 10 | |
//! | Delivered | 11 | for each stream, out then err: its framing (0 lines, 1 bytes), and for lines their count and each one's length; then the end: 0 not yet, 1 exited and the exit's kind and number, 2 a line too long and its stream (0 out, 1 err) and the bound, 3 failed, whose words the detail is |
//! | Written | 12 | |
//!
//! A delivery's two buffers are its streams' bytes, the lines end to end
//! without their line feeds.
//!
//! A child opened with framing 2 (`Content-Length`) is meant to be handed
//! to a package's crate ([`editor_ffi_library_start`],
//! [`editor_service::stream::take_over`]), which pulls its messages Rust
//! to Rust. A job does not read messages, so a read of one that reaches
//! this crate ([`editor_ffi_processes_take_stream`]) is a read that failed,
//! decided here and nowhere else: a still-running child's group is killed
//! and the service forgets it, as for a read that failed, its messages
//! stream crosses as framing 1 with no bytes, its other stream as it is,
//! and the end is 3 whose detail names what arrived, each messages
//! stream's count and bytes, or the message too long and its stream, then
//! the end it had. So no delivery crosses with messages, or with the
//! service's end for a message too long.
//!
//! # The C functions
//!
//! | Function | Does |
//! |---|---|
//! | [`editor_ffi_processes_run`] | Starts a run. False, starting nothing, for words that spell no command, an id in use, or when the system refuses the run its thread |
//! | [`editor_ffi_processes_run_input`] | Starts a run as [`editor_ffi_processes_run`] does, with a copy of the bytes it is lent as the child's standard input, then end of file |
//! | [`editor_ffi_processes_run_head`] | Starts a run fed its input as [`editor_ffi_processes_run_input`] does, that keeps the first `limit` bytes of its standard output and ends its child there (status 9) |
//! | [`editor_ffi_processes_run_ends`] | Starts a run as [`editor_ffi_processes_run`] does that keeps the first and last bytes of each stream past `limit`, never kills its child there, and reads both streams to their end (status 13) |
//! | [`editor_ffi_processes_take`] | Fills a [`RawProcessResult`] and returns true, or returns false when the service keeps no result for the id |
//! | [`editor_ffi_processes_open`] | Starts a streaming child. False, starting nothing, for words that spell no open, an id in use, or when the system refuses its thread |
//! | [`editor_ffi_processes_read`] | Asks for a child's next delivery. False for a child a package's crate took over |
//! | [`editor_ffi_processes_write`] | Copies the bytes and asks for them to be written to a child's input. False for a child taken over |
//! | [`editor_ffi_processes_close_input`] | Closes a child's input. False for a child taken over |
//! | [`editor_ffi_processes_take_stream`] | Fills a [`RawStreamReply`] and returns true, or returns false when the service keeps no reply for the wait. A delivery of `Content-Length` messages is the child's failure, and a child still running is killed and forgotten |
//! | [`editor_ffi_processes_held`] | Whether a child is held at its bound: 0 no, 1 yes, 2 no such child. A readout for tests |
//! | [`editor_ffi_processes_await_held`] | Waits until a child is held at its bound, and says whether it was: false once the bound has passed first, and at once for no such child. A bound past what the clock can count is no bound. A readout for tests |
//! | [`editor_ffi_processes_flush`] | Asks for an id to be completed once every run before it has ended and every child cancelled before it has been reaped; keeps no reply. False for an id in use |
//! | [`editor_ffi_processes_cancel`] | Cancels a run, a streaming child or a wait on one, killing the child's group, and says whether there was anything to cancel |
//! | [`editor_ffi_processes_pending`] | Runs and streaming children whose child is not yet reaped, results not taken, waits not answered or not taken, and the flushes waiting |
//! | [`editor_ffi_library_start`] | Provides the process service as `editor-service`'s stream source, through which a package's crate takes over a streaming child a job opened (`editor_service::stream::take_over`); the entry point calls it before Lean runs. Idempotent |
//! | [`editor_ffi_processes_shutdown`] | Kills every group, runs and streaming children alike, and returns once every child is reaped; a later run or open is refused as shut down |

use std::path::PathBuf;
use std::sync::LazyLock;
use std::time::Duration;

use editor_wait::HangGuard;

use editor_process::frame::{Frames, Framing};
use editor_process::service::{End, Kept, RunResult, Service, StreamReply, Streaming};
use editor_process::{Command, Environment, Exit, Input, RefusalKind, Stream};
use editor_process_std::StdProcesses;

use crate::events;
use crate::text;
use crate::words::{self, Reader, Writer};

mod streams;

/// The id of the process service as an event's source: a completion of a
/// run comes from the library source with this id.
pub const SERVICE: u64 = 3;

/// The process's process service, over the machine's processes. It is made
/// on its first use, by a run or by shutdown.
#[expect(
    clippy::disallowed_methods,
    reason = "the process's process service is over the real processes; this static is the one place in the crate's sources that makes the adapter"
)]
static PROCESSES: LazyLock<Service<StdProcesses>> = LazyLock::new(|| {
    Service::new(StdProcesses::system(), |id| {
        events::complete(SERVICE, id);
    })
});

/// Starts what the library holds for the process before Lean runs: it
/// provides the process's process service as `editor-service`'s stream
/// source ([`editor_service::stream::provide`]), so a package's crate can
/// take over a streaming child a job opened. The entry point (`editor_entry`
/// in `lean/ffi/glue.c`) calls it first, before Lean can ask the library
/// for anything. It makes and starts nothing, and is safe to call again: a
/// later call changes nothing.
#[unsafe(no_mangle)]
pub extern "C" fn editor_ffi_library_start() {
    editor_service::stream::provide(&streams::PROVIDED);
}

/// The command and the limit that `words` and `strings` spell, in the
/// layout the module docs give. `None` when they spell none.
pub fn command_of(words: &[u8], strings: &[u8]) -> Option<(Command, u64)> {
    let strings = std::str::from_utf8(strings).ok()?;
    let mut reader = Reader::new(words)?;
    let mut texts = Texts { strings, at: 0 };
    let limit = reader.word()?;
    let clear = match reader.word()? {
        0 => false,
        1 => true,
        _ => return None,
    };
    let mut arguments = Vec::with_capacity(reader.count(1)?);
    for _ in 0..arguments.capacity() {
        arguments.push(texts.next(reader.size()?)?);
    }
    let count = reader.count(2)?;
    let mut set = Vec::with_capacity(count);
    for _ in 0..count {
        let (name, value) = (reader.size()?, reader.size()?);
        set.push((texts.next(name)?, texts.next(value)?));
    }
    let count = reader.count(1)?;
    let mut unset = Vec::with_capacity(count);
    for _ in 0..count {
        unset.push(texts.next(reader.size()?)?);
    }
    let program = texts.next(reader.size()?)?;
    let directory = PathBuf::from(texts.next(reader.size()?)?);
    reader.finish()?;
    (texts.at == strings.len()).then_some((
        Command {
            program,
            arguments,
            environment: Environment { clear, set, unset },
            directory,
        },
        limit,
    ))
}

/// The command and the streaming that the words and the string of an open
/// spell: three words, the input (0 closed, 1 a pipe), which only the
/// streaming carries, and the framing of standard output and of standard
/// error (0 lines, 1 bytes, 2 Content-Length), then a run's
/// words, whose limit is read as the bound. `None` when they spell none.
pub fn open_of(words: &[u8], strings: &[u8]) -> Option<(Command, Streaming)> {
    let mut reader = Reader::new(words.get(..24)?)?;
    let input = match reader.word()? {
        0 => Input::Closed,
        1 => Input::Pipe,
        _ => return None,
    };
    let framing = |word| match word {
        0 => Some(Framing::Lines),
        1 => Some(Framing::Bytes),
        2 => Some(Framing::ContentLength),
        _ => None,
    };
    let out = framing(reader.word()?)?;
    let err = framing(reader.word()?)?;
    reader.finish()?;
    let (command, bound) = command_of(&words[24..], strings)?;
    Some((
        command,
        Streaming {
            input,
            out,
            err,
            bound,
        },
    ))
}

/// The texts of a command, read off one string in order.
struct Texts<'a> {
    /// The string.
    strings: &'a str,
    /// Where the next text starts.
    at: usize,
}

impl Texts<'_> {
    /// The next text, `len` bytes long. `None` past the string's end, or
    /// for a length that ends inside a character.
    fn next(&mut self, len: usize) -> Option<String> {
        let end = self.at.checked_add(len)?;
        let text = self.strings.get(self.at..end)?;
        self.at = end;
        Some(text.to_owned())
    }
}

/// A run's result laid out as it crosses: the module docs' table.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Encoded {
    /// The status.
    pub status: u64,
    /// The words.
    pub words: Vec<u64>,
    /// The detail: empty for a run that ran.
    pub detail: String,
    /// The standard output of a run that ran.
    pub stdout: Vec<u8>,
    /// The standard error of a run that ran.
    pub stderr: Vec<u8>,
}

/// The status of a refusal of `kind`.
///
/// The match on `editor-process`'s [`RefusalKind`] is exhaustive on
/// purpose. This crate must act on every kind: each crosses the C boundary
/// as a status this function chooses, so a new kind has to be given its
/// status here, and a row in the module docs' tables, before the crate
/// builds.
const fn refusal_status(kind: RefusalKind) -> u64 {
    match kind {
        RefusalKind::RelativeDirectory => 1,
        RefusalKind::RelativeProgram => 2,
        RefusalKind::NotFound => 3,
        RefusalKind::Denied => 4,
        RefusalKind::ShutDown => 6,
        RefusalKind::Failed => 7,
        RefusalKind::InputClosed => 8,
    }
}

/// `result` laid out as it crosses.
pub fn encoded(result: RunResult) -> Encoded {
    let bare = |status, words: Vec<u64>, detail: String| Encoded {
        status,
        words,
        detail,
        stdout: Vec::new(),
        stderr: Vec::new(),
    };
    match result {
        RunResult::Ran {
            exit,
            stdout,
            stderr,
        } => Encoded {
            status: 0,
            words: exit_words(exit).to_vec(),
            detail: String::new(),
            stdout,
            stderr,
        },
        RunResult::Refused(refusal) => {
            bare(refusal_status(refusal.kind), Vec::new(), refusal.detail)
        }
        RunResult::OutputTooLarge { stream, limit } => {
            let stream = match stream {
                Stream::Out => 0,
                Stream::Err => 1,
            };
            bare(5, vec![stream, limit], String::new())
        }
        RunResult::Cut { stdout, stderr } => Encoded {
            status: 9,
            words: Vec::new(),
            detail: String::new(),
            stdout,
            stderr,
        },
        RunResult::Ended {
            exit,
            stdout,
            stderr,
        } => {
            let mut words = exit_words(exit).to_vec();
            let stdout = kept_words(stdout, &mut words);
            let stderr = kept_words(stderr, &mut words);
            Encoded {
                status: 13,
                words,
                detail: String::new(),
                stdout,
                stderr,
            }
        }
    }
}

/// The words of `exit`: its kind (0 a status, 1 a signal), then its
/// number, one below 0 as its 64-bit two's complement.
fn exit_words(exit: Exit) -> [u64; 2] {
    let (kind, number) = match exit {
        Exit::Code(code) => (0, code),
        Exit::Signal(signal) => (1, signal),
    };
    [kind, i64::from(number).cast_unsigned()]
}

/// The words of what a run that keeps its ends kept of a stream, pushed
/// onto `words`: its kind (0 whole, 1 its ends), how many bytes it wrote,
/// and its head's length; and its buffer, all of it or its head then its
/// tail.
///
/// The match on `editor-process`'s [`Kept`] is exhaustive on purpose:
/// each kind crosses the C boundary as a word this function chooses.
fn kept_words(kept: Kept, words: &mut Vec<u64>) -> Vec<u8> {
    match kept {
        Kept::Whole(bytes) => {
            words.extend([0, bytes.len() as u64, bytes.len() as u64]);
            bytes
        }
        Kept::Ends {
            mut head,
            tail,
            written,
        } => {
            words.extend([1, written, head.len() as u64]);
            head.extend_from_slice(&tail);
            head
        }
    }
}

/// The words of `frames`: its framing (0 lines, 1 bytes), and for lines
/// their count and each one's length; and its bytes end to end.
///
/// The match on `editor-service`'s [`Frames`] is exhaustive on purpose, as
/// [`encoded_stream`]'s is: each framing crosses the C boundary as a word
/// this function chooses. Messages, which a job does not read, cross as
/// bytes with none; the delivery's end says what they were
/// ([`encoded_stream`]).
fn frames_words(frames: Frames, words: &mut Vec<u64>) -> Vec<u8> {
    match frames {
        Frames::Bytes(bytes) => {
            words.push(1);
            bytes
        }
        Frames::Lines(lines) => {
            words.push(0);
            words.push(lines.len() as u64);
            words.extend(lines.iter().map(|line| line.len() as u64));
            lines.concat()
        }
        Frames::Messages(_) => {
            words.push(1);
            Vec::new()
        }
    }
}

/// A stream's name in a failure's detail.
const fn stream_name(stream: Stream) -> &'static str {
    match stream {
        Stream::Out => "standard output",
        Stream::Err => "standard error",
    }
}

/// The words naming the messages of `frames`, on `stream`, which a job
/// does not read: their count and their bodies' bytes. `None` for lines
/// and bytes, which it does.
fn unread_messages(frames: &Frames, stream: Stream) -> Option<String> {
    match frames {
        Frames::Messages(bodies) => Some(format!(
            "{} Content-Length messages of {} bytes on its {}",
            bodies.len(),
            bodies.iter().map(Vec::len).sum::<usize>(),
            stream_name(stream)
        )),
        Frames::Lines(_) | Frames::Bytes(_) => None,
    }
}

/// Whether `reply` is a delivery of `Content-Length` messages to a job,
/// which does not read them, while the service still holds the child: it
/// has not ended, so the read path kills it and the service forgets it
/// ([`taken_stream`]). A delivery with an end is the child's last, and the
/// service has already forgotten it.
fn unread_while_running(reply: &StreamReply) -> bool {
    matches!(
        reply,
        StreamReply::Delivered(delivery)
            if delivery.ended.is_none()
                && (matches!(delivery.out, Frames::Messages(_))
                    || matches!(delivery.err, Frames::Messages(_)))
    )
}

/// A reply about a streaming child laid out as it crosses: the module
/// docs' table.
///
/// The match on `editor-process`'s [`StreamReply`] and [`End`] is
/// exhaustive on purpose. This crate must act on every variant: each reply
/// must be given a status and words to cross the C boundary, so a new
/// variant has to be given its encoding here, and a row in the module docs'
/// table, before the crate builds.
///
/// A delivery of `Content-Length` messages, or one ending as a message too
/// long, is not a delivery a job reads: it crosses as failed (end 3), its
/// detail naming what arrived and then the end it had, the module docs'
/// rule. The kill of a child still running is [`taken_stream`]'s.
pub fn encoded_stream(reply: StreamReply) -> Encoded {
    let bare = |status, detail: String| Encoded {
        status,
        words: Vec::new(),
        detail,
        stdout: Vec::new(),
        stderr: Vec::new(),
    };
    match reply {
        StreamReply::Opened => bare(10, String::new()),
        StreamReply::Written => bare(12, String::new()),
        StreamReply::Refused(refusal) => bare(refusal_status(refusal.kind), refusal.detail),
        StreamReply::Delivered(delivery) => {
            let mut unread: Vec<String> = [
                unread_messages(&delivery.out, Stream::Out),
                unread_messages(&delivery.err, Stream::Err),
            ]
            .into_iter()
            .flatten()
            .collect();
            let mut words = Vec::new();
            let stdout = frames_words(delivery.out, &mut words);
            let stderr = frames_words(delivery.err, &mut words);
            // The end's words and detail as a job reads them, and how a
            // failure for what it does not read names that end after it.
            let (end, mut detail, then) = match delivery.ended {
                None => (vec![0], String::new(), None),
                Some(End::Exited(exit)) => {
                    let (kind, number, how) = match exit {
                        Exit::Code(code) => (0, code, "the status"),
                        Exit::Signal(signal) => (1, signal, "the signal"),
                    };
                    (
                        vec![1, kind, i64::from(number).cast_unsigned()],
                        String::new(),
                        Some(format!("then it exited with {how} {number}")),
                    )
                }
                Some(End::LineTooLong { stream, bound }) => (
                    vec![2, u64::from(stream == Stream::Err), bound],
                    String::new(),
                    Some(format!(
                        "then a line on its {} longer than the bound of {bound} bytes",
                        stream_name(stream)
                    )),
                ),
                Some(End::MessageTooLong { stream, bound }) => {
                    unread.push(format!(
                        "a Content-Length message on its {} longer than the bound of {bound} bytes",
                        stream_name(stream)
                    ));
                    (vec![3], String::new(), None)
                }
                Some(End::Failed(refusal)) => {
                    let then = format!("then it failed: {}", refusal.detail);
                    (vec![3], refusal.detail, Some(then))
                }
            };
            if unread.is_empty() {
                words.extend(end);
            } else {
                unread.extend(then);
                words.push(3);
                detail = format!(
                    "the library delivered what a job does not read: {}; a child opened with Content-Length framing is a package's crate's to take over",
                    unread.join("; ")
                );
            }
            Encoded {
                status: 11,
                words,
                detail,
                stdout,
                stderr,
            }
        }
    }
}

/// Takes the reply of the wait `wait` from `service`, encoded as it
/// crosses ([`encoded_stream`]), or `None` when the service keeps none. A
/// delivery of `Content-Length` messages to a child still running
/// ([`unread_while_running`]) kills the child's group and forgets it, as a
/// read that failed does: its job gets its failure, and the service holds
/// it no more.
fn taken_stream<P: editor_process::Processes + 'static>(
    service: &Service<P>,
    wait: u64,
) -> Option<Encoded> {
    let child = service.reading(wait);
    let reply = service.take_stream(wait)?;
    if unread_while_running(&reply)
        && let Some(child) = child
    {
        service.cancel(child);
    }
    Some(encoded_stream(reply))
}

/// Asks the process's service to run the command that the `words_len`
/// bytes at `words` and the `strings_len` bytes at `strings` spell, as the
/// run `id`, and returns whether it was accepted. It returns at once and
/// never blocks.
///
/// The completion is one [`EventKind::Completion`] on the completion queue,
/// from the library source [`SERVICE`], whose code is `id`; there is none
/// if the run is cancelled first. The result is then taken with
/// [`editor_ffi_processes_take`].
///
/// Returns false, starting nothing, if the words spell no command, if `id`
/// is in use, or if the operating system refused the run its thread.
///
/// [`EventKind::Completion`]: crate::events::EventKind::Completion
///
/// # Safety
///
/// `words` points to `words_len` readable bytes and `strings` to
/// `strings_len`, both unchanged for the call (no bytes at all may be lent
/// with any pointer).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_processes_run(
    id: u64,
    words: *const u8,
    words_len: usize,
    strings: *const u8,
    strings_len: usize,
) -> bool {
    // SAFETY: the caller guarantees each pointer and its length.
    let (words, strings) = unsafe {
        (
            words::borrow(words, words_len),
            words::borrow(strings, strings_len),
        )
    };
    let Some((command, limit)) = command_of(words, strings) else {
        return false;
    };
    PROCESSES.start(id, command, limit)
}

/// Starts the command the words and the string spell as the run `id`, as
/// [`editor_ffi_processes_run`] does, with its standard input fed the
/// `input_len` bytes at `input`, copied, and then closed. A child that
/// does not read them is no refusal: the run comes to what it did.
///
/// Returns false, starting nothing, as [`editor_ffi_processes_run`] does.
///
/// # Safety
///
/// `words` points to `words_len` readable bytes, `strings` to
/// `strings_len` and `input` to `input_len`, all unchanged for the call (no
/// bytes at all may be lent with any pointer).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_processes_run_input(
    id: u64,
    words: *const u8,
    words_len: usize,
    strings: *const u8,
    strings_len: usize,
    input: *const u8,
    input_len: usize,
) -> bool {
    // SAFETY: the caller guarantees each pointer and its length.
    let (words, strings, input) = unsafe {
        (
            words::borrow(words, words_len),
            words::borrow(strings, strings_len),
            words::borrow(input, input_len),
        )
    };
    let Some((command, limit)) = command_of(words, strings) else {
        return false;
    };
    PROCESSES.start_with_input(id, command, Some(input.to_vec()), limit)
}

/// Starts the command the words and the string spell as the run `id`, fed
/// the `input_len` bytes at `input` as [`editor_ffi_processes_run_input`]
/// does, keeping the head of its standard output: once that goes past
/// `limit` bytes the child's group is killed and the run comes to its first
/// `limit` bytes (status 9). Output of exactly `limit` bytes is not cut: the
/// run comes to Ran (status 0).
///
/// Returns false, starting nothing, as [`editor_ffi_processes_run`] does.
///
/// # Safety
///
/// As for [`editor_ffi_processes_run_input`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_processes_run_head(
    id: u64,
    words: *const u8,
    words_len: usize,
    strings: *const u8,
    strings_len: usize,
    input: *const u8,
    input_len: usize,
) -> bool {
    // SAFETY: the caller guarantees each pointer and its length.
    let (words, strings, input) = unsafe {
        (
            words::borrow(words, words_len),
            words::borrow(strings, strings_len),
            words::borrow(input, input_len),
        )
    };
    let Some((command, limit)) = command_of(words, strings) else {
        return false;
    };
    PROCESSES.start_head(id, command, Some(input.to_vec()), limit)
}

/// Starts the command the words and the string spell as the run `id`, its
/// standard input closed, as [`editor_ffi_processes_run`] does, keeping
/// the ends of each stream past `limit`: the child is not killed, both
/// streams are read to their end, and the run comes to each stream's
/// first and last `min(ends, limit)` bytes and how many it wrote, and how
/// the child ended (status 13). A run whose streams both stay within the
/// limit comes to Ran (status 0). It has no time limit: a cancel is what
/// ends a child that never stops writing.
///
/// Returns false, starting nothing, as [`editor_ffi_processes_run`] does.
///
/// # Safety
///
/// As for [`editor_ffi_processes_run`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_processes_run_ends(
    id: u64,
    words: *const u8,
    words_len: usize,
    strings: *const u8,
    strings_len: usize,
    ends: u64,
) -> bool {
    // SAFETY: the caller guarantees each pointer and its length.
    let (words, strings) = unsafe {
        (
            words::borrow(words, words_len),
            words::borrow(strings, strings_len),
        )
    };
    let Some((command, limit)) = command_of(words, strings) else {
        return false;
    };
    PROCESSES.start_ends(id, command, limit, ends)
}

/// The result of a run as it crosses the boundary: one record, filled in
/// one call. The module docs have the table of statuses and words.
#[repr(C)]
pub struct RawProcessResult {
    /// How the run ended.
    pub status: u64,
    /// The words: a buffer of `words_len` bytes, owned by the caller until
    /// it is handed back with
    /// [`editor_ffi_text_free`](crate::text::editor_ffi_text_free).
    pub words: *mut u8,
    /// The length of `words` in bytes.
    pub words_len: usize,
    /// The detail: a buffer of `detail_len` bytes of UTF-8, owned by the
    /// caller until it is handed back the same way.
    pub detail: *mut u8,
    /// The length of `detail` in bytes.
    pub detail_len: usize,
    /// The standard output: a buffer of `stdout_len` bytes, owned by the
    /// caller until it is handed back the same way.
    pub stdout: *mut u8,
    /// The length of `stdout` in bytes.
    pub stdout_len: usize,
    /// The standard error, the same way.
    pub stderr: *mut u8,
    /// The length of `stderr` in bytes.
    pub stderr_len: usize,
}

impl RawProcessResult {
    /// The record that lends what `encoded` holds.
    fn lending(encoded: Encoded) -> Self {
        let mut writer = Writer::with_capacity(encoded.words.len());
        for word in encoded.words {
            writer.word(word);
        }
        let (words, words_len) = words::lend(writer.finish());
        let (detail, detail_len) = text::lend(encoded.detail);
        let (stdout, stdout_len) = words::lend(encoded.stdout);
        let (stderr, stderr_len) = words::lend(encoded.stderr);
        Self {
            status: encoded.status,
            words,
            words_len,
            detail,
            detail_len,
            stdout,
            stdout_len,
            stderr,
            stderr_len,
        }
    }
}

/// Hands over the result of the run `id`, once: fills `out` and returns
/// true, or returns false, with `out` untouched, when the service keeps no
/// result for `id` (it has not ended, it was cancelled, its result was
/// taken already, or it was another service's id).
///
/// # Safety
///
/// `out` points to a writable [`RawProcessResult`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_processes_take(id: u64, out: *mut RawProcessResult) -> bool {
    let Some(result) = PROCESSES.take(id) else {
        return false;
    };
    // SAFETY: the caller guarantees `out` is writable.
    unsafe { out.write(RawProcessResult::lending(encoded(result))) };
    true
}

/// Cancels the run, the streaming child or the wait `id`, and returns
/// whether there was anything to cancel: a run or a streaming child not
/// over, a wait not answered, or a result or a reply not taken. Cancelling
/// a run or a streaming child kills its child's group if the child is
/// running; a streaming child's waits, a pending read or write among them,
/// are dropped with it. Cancelling a pending read or write drops that wait
/// alone: the child keeps running and keeps what it wrote. It is safe for
/// an id that is unknown. What is cancelled is never completed; a
/// completion already on the queue is still delivered, and the caller
/// ignores it.
#[unsafe(no_mangle)]
pub extern "C" fn editor_ffi_processes_cancel(id: u64) -> bool {
    PROCESSES.cancel(id)
}

/// Asks the process's service for the wait `id` to be completed once every
/// run started before this call has ended, every open asked before it has
/// been answered, and every streaming child cancelled or forgotten before
/// it has been reaped ([`Service::flush`]), and returns whether it was
/// accepted. It returns at once and never blocks. Its completion is queued
/// from [`SERVICE`] behind those of the runs it waited for; it keeps no
/// reply. A live streaming child and its pending read are not waited for.
///
/// Returns false, starting nothing, if `id` is in use.
#[unsafe(no_mangle)]
pub extern "C" fn editor_ffi_processes_flush(id: u64) -> bool {
    PROCESSES.flush(id)
}

/// How many runs and streaming children are not over, a cancelled one
/// being over once its child is reaped; how many results have not been
/// taken; how many waits on streaming children have not been answered or
/// not taken; and the flushes waiting: all together. A readout for tests,
/// which use it to see that a cancelled run's or streaming child's child
/// was reaped.
#[unsafe(no_mangle)]
pub extern "C" fn editor_ffi_processes_pending() -> u64 {
    words::word(PROCESSES.pending())
}

/// Asks the process's service to start the streaming child that the
/// `words_len` bytes at `words` and the `strings_len` bytes at `strings`
/// spell ([`open_of`]), named `id`, and returns whether it was accepted. It
/// returns at once. Its reply, opened (status 10) or a refusal, is taken
/// with [`editor_ffi_processes_take_stream`] once `id` is completed.
///
/// # Safety
///
/// As for [`editor_ffi_processes_run`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_processes_open(
    id: u64,
    words: *const u8,
    words_len: usize,
    strings: *const u8,
    strings_len: usize,
) -> bool {
    // SAFETY: the caller guarantees each pointer and its length.
    let (words, strings) = unsafe {
        (
            words::borrow(words, words_len),
            words::borrow(strings, strings_len),
        )
    };
    let Some((command, streaming)) = open_of(words, strings) else {
        return false;
    };
    PROCESSES.open(id, command, streaming)
}

/// Asks for the next delivery of the child `child`, as the wait `wait`:
/// completed once, with every frame read up to the take. False for a child
/// the service does not hold, a wait id in use, or a read already pending.
#[unsafe(no_mangle)]
pub extern "C" fn editor_ffi_processes_read(child: u64, wait: u64) -> bool {
    PROCESSES.read(child, wait)
}

/// Copies the `len` bytes at `bytes` and asks for them to be written to the
/// standard input of the child `child`, as the wait `wait`: completed with
/// written (status 12) once every byte is in the pipe, or as input closed
/// (status 8). False as for [`editor_ffi_processes_read`].
///
/// # Safety
///
/// `bytes` points to `len` readable bytes, unchanged for the call (no
/// bytes at all may be lent with any pointer).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_processes_write(
    child: u64,
    wait: u64,
    bytes: *const u8,
    len: usize,
) -> bool {
    // SAFETY: the caller guarantees the pointer and its length.
    let bytes = unsafe { words::borrow(bytes, len) };
    PROCESSES.write(child, wait, bytes.to_vec())
}

/// Closes the standard input of the child `child`, as the wait `wait`,
/// completed at once with written (status 12).
#[unsafe(no_mangle)]
pub extern "C" fn editor_ffi_processes_close_input(child: u64, wait: u64) -> bool {
    PROCESSES.close_input(child, wait)
}

/// Hands over the reply of the wait `wait` on a streaming child, once:
/// fills `out` and returns true, or returns false, with `out` untouched,
/// when the service keeps no reply for it. The module docs have the table
/// of statuses and words. A delivery of `Content-Length` messages, which a
/// job does not read, is the child's failure, and a child still running is
/// killed and forgotten ([`taken_stream`]).
///
/// # Safety
///
/// `out` points to a writable [`RawStreamReply`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn editor_ffi_processes_take_stream(
    wait: u64,
    out: *mut RawStreamReply,
) -> bool {
    let Some(encoded) = taken_stream(&PROCESSES, wait) else {
        return false;
    };
    // SAFETY: the caller guarantees `out` is writable.
    unsafe { out.write(RawStreamReply::lending(encoded)) };
    true
}

/// Whether the readers of the child `child` are parked on its bound: 0 not
/// held, 1 held, 2 a child the service does not hold. A readout for tests.
#[unsafe(no_mangle)]
pub extern "C" fn editor_ffi_processes_held(child: u64) -> u64 {
    match PROCESSES.held(child) {
        Some(false) => 0,
        Some(true) => 1,
        None => 2,
    }
}

/// Waits until a reader of the child `child` is parked on its bound
/// ([`Service::wait_held`]), and says whether one was: false once
/// `bound_ms` milliseconds have passed first, and at once for a child the
/// service does not hold. A readout for tests, which use it to know a child
/// is held: it returns on the park, never by a poll.
///
/// `bound_ms` is a hang guard: only a child whose readers never park
/// reaches it. A bound past what the clock can count is no bound, so
/// `u64::MAX` waits for the park however long it takes.
#[unsafe(no_mangle)]
#[expect(
    clippy::disallowed_methods,
    reason = "a C function Lean calls: it makes the guard from the caller's `bound_ms` and forwards to the readout"
)]
pub extern "C" fn editor_ffi_processes_await_held(child: u64, bound_ms: u64) -> bool {
    PROCESSES.wait_held(
        child,
        HangGuard::on(
            "a reader's park on its bound, under a Lean caller's guard",
            Duration::from_millis(bound_ms),
        ),
    )
}

/// The reply about a streaming child as it crosses: the same record as a
/// run's result, a status, words, a detail and two buffers, here the
/// delivery's standard output and standard error end to end.
pub type RawStreamReply = RawProcessResult;

/// Shuts the process's service down: cancels every run and every
/// streaming child, killing each child's group, drops every result and
/// every wait or reply not taken, and returns once every child it started
/// has been reaped. It does not wait for a stream to close. A run or an
/// open asked for later is accepted, refused as shut down (status 6) and
/// completed at once. The editor calls it before it quits; it is safe to
/// call again.
#[unsafe(no_mangle)]
pub extern "C" fn editor_ffi_processes_shutdown() {
    PROCESSES.shutdown();
}

#[cfg(test)]
pub(crate) mod tests {
    use std::sync::mpsc;
    use std::time::Duration;

    use editor_process::Refusal;
    use editor_process::fake::{FakeProcesses, Hold, Script};

    use super::*;
    use crate::words::tests::buffer;

    /// hang guard: a completion the service queues at once; only a hang
    /// reaches the bound, and the test then fails as a hang.
    const DEADLINE: HangGuard = HangGuard::on(
        "a completion the service queues at once",
        Duration::from_secs(5),
    );

    /// The id of a flush: one no test names otherwise.
    const FLUSH: u64 = u64::MAX;

    /// The words and the string of `command` with `limit`, as Lean lays
    /// them out.
    pub(crate) fn laid_out(command: &Command, limit: u64) -> (Vec<u8>, String) {
        let environment = &command.environment;
        let mut words = vec![
            limit,
            u64::from(environment.clear),
            command.arguments.len() as u64,
        ];
        let mut strings = String::new();
        for argument in &command.arguments {
            words.push(argument.len() as u64);
            strings += argument;
        }
        words.push(environment.set.len() as u64);
        for (name, value) in &environment.set {
            words.extend([name.len() as u64, value.len() as u64]);
            strings += name;
            strings += value;
        }
        words.push(environment.unset.len() as u64);
        for name in &environment.unset {
            words.push(name.len() as u64);
            strings += name;
        }
        let directory = command.directory.display().to_string();
        words.extend([command.program.len() as u64, directory.len() as u64]);
        strings += &command.program;
        strings += &directory;
        (buffer(&words), strings)
    }

    fn full() -> Command {
        Command::new("/bin/sh", ["-c", "printf é", ""], "/dïr").with_environment(Environment {
            clear: true,
            set: vec![("A".into(), "1".into()), ("".into(), "é".into())],
            unset: vec!["PATH".into()],
        })
    }

    #[test]
    fn a_command_crosses_as_words_and_one_string() {
        let command = full();
        let (words, strings) = laid_out(&command, 4096);

        assert_eq!(
            command_of(&words, strings.as_bytes()),
            Some((command, 4096))
        );
    }

    #[test]
    fn a_bare_command_crosses_with_no_lists() {
        let command = Command::new("sh", [""; 0], "/");
        let (words, strings) = laid_out(&command, 0);

        assert_eq!(
            words,
            buffer(&[0, 0, 0, 0, 0, 2, 1]),
            "the limit, clear, three empty counts, and the two lengths"
        );
        assert_eq!(command_of(&words, strings.as_bytes()), Some((command, 0)));
    }

    #[test]
    fn words_that_spell_no_command_are_refused() {
        let (words, strings) = laid_out(&full(), 9);
        let mut short = words.clone();
        short.pop();
        // A clear that is neither 0 nor 1.
        let mut bad_clear = words.clone();
        bad_clear[8] = 2;
        let mut extra = words.clone();
        extra.extend(0_u64.to_le_bytes());

        assert_eq!(
            command_of(&short, strings.as_bytes()),
            None,
            "not whole words"
        );
        assert_eq!(command_of(&bad_clear, strings.as_bytes()), None);
        assert_eq!(
            command_of(&extra, strings.as_bytes()),
            None,
            "words left over"
        );
        assert_eq!(command_of(&[], b""), None, "no words at all");
        assert_eq!(
            command_of(&buffer(&[0, 0, u64::MAX]), b""),
            None,
            "a count past the words"
        );
    }

    #[test]
    fn lengths_that_do_not_add_up_to_the_string_are_refused() {
        let (words, strings) = laid_out(&full(), 9);
        let longer = format!("{strings}x");
        let shorter = &strings[..strings.len() - 1];

        assert_eq!(
            command_of(&words, longer.as_bytes()),
            None,
            "a byte left over"
        );
        assert_eq!(command_of(&words, shorter.as_bytes()), None, "past the end");
        // The program's length cuts the two bytes of `é`.
        let cut = Command::new("é", [""; 0], "/");
        let (mut words, strings) = laid_out(&cut, 0);
        let at = words.len() - 16;
        words[at..at + 8].copy_from_slice(&1_u64.to_le_bytes());
        let at = words.len() - 8;
        words[at..].copy_from_slice(&2_u64.to_le_bytes());
        assert_eq!(
            command_of(&words, strings.as_bytes()),
            None,
            "inside a character"
        );
        // A string that is not UTF-8.
        let (words, _) = laid_out(&Command::new("a", [""; 0], "/"), 0);
        assert_eq!(command_of(&words, b"\xff/"), None);
    }

    #[test]
    fn each_result_is_its_status_and_its_words() {
        let refused = |kind| RunResult::Refused(Refusal::new(kind, "why"));
        let bare = |status, words: Vec<u64>, detail: &str| Encoded {
            status,
            words,
            detail: detail.into(),
            stdout: Vec::new(),
            stderr: Vec::new(),
        };

        assert_eq!(
            encoded(RunResult::Ran {
                exit: Exit::Code(3),
                stdout: b"out\n".to_vec(),
                stderr: b"\xff".to_vec(),
            }),
            Encoded {
                status: 0,
                words: vec![0, 3],
                detail: String::new(),
                stdout: b"out\n".to_vec(),
                stderr: b"\xff".to_vec(),
            }
        );
        assert_eq!(
            encoded(RunResult::Ran {
                exit: Exit::Signal(9),
                stdout: Vec::new(),
                stderr: Vec::new(),
            }),
            bare(0, vec![1, 9], "")
        );
        assert_eq!(
            encoded(RunResult::Ran {
                exit: Exit::Code(-1),
                stdout: Vec::new(),
                stderr: Vec::new(),
            })
            .words,
            [0, u64::MAX]
        );
        assert_eq!(
            encoded(refused(RefusalKind::RelativeDirectory)),
            bare(1, vec![], "why")
        );
        assert_eq!(
            encoded(refused(RefusalKind::RelativeProgram)),
            bare(2, vec![], "why")
        );
        assert_eq!(
            encoded(refused(RefusalKind::NotFound)),
            bare(3, vec![], "why")
        );
        assert_eq!(
            encoded(refused(RefusalKind::Denied)),
            bare(4, vec![], "why")
        );
        assert_eq!(
            encoded(RunResult::OutputTooLarge {
                stream: Stream::Err,
                limit: 4
            }),
            bare(5, vec![1, 4], "")
        );
        assert_eq!(
            encoded(RunResult::OutputTooLarge {
                stream: Stream::Out,
                limit: 7
            })
            .words,
            [0, 7]
        );
        assert_eq!(
            encoded(refused(RefusalKind::ShutDown)),
            bare(6, vec![], "why")
        );
        assert_eq!(
            encoded(refused(RefusalKind::Failed)),
            bare(7, vec![], "why")
        );
        assert_eq!(
            encoded(refused(RefusalKind::InputClosed)),
            bare(8, vec![], "why")
        );
        assert_eq!(
            encoded(RunResult::Cut {
                stdout: b"0123".to_vec(),
                stderr: b"\xff".to_vec(),
            }),
            Encoded {
                status: 9,
                words: vec![],
                detail: String::new(),
                stdout: b"0123".to_vec(),
                stderr: b"\xff".to_vec(),
            }
        );
    }

    #[test]
    fn a_run_past_its_limit_that_keeps_its_ends_crosses_as_status_13() {
        assert_eq!(
            encoded(RunResult::Ended {
                exit: Exit::Signal(15),
                stdout: Kept::Ends {
                    head: b"01".to_vec(),
                    tail: b"\xff9".to_vec(),
                    written: 10,
                },
                stderr: Kept::Whole(b"e".to_vec()),
            }),
            Encoded {
                status: 13,
                words: vec![1, 15, 1, 10, 2, 0, 1, 1],
                detail: String::new(),
                stdout: b"01\xff9".to_vec(),
                stderr: b"e".to_vec(),
            }
        );
        assert_eq!(
            encoded(RunResult::Ended {
                exit: Exit::Code(-1),
                stdout: Kept::Whole(Vec::new()),
                stderr: Kept::Ends {
                    head: b"a".to_vec(),
                    tail: b"z".to_vec(),
                    written: 1 << 40,
                },
            })
            .words,
            [0, u64::MAX, 0, 0, 0, 1, 1 << 40, 1]
        );
    }

    #[test]
    fn a_result_a_service_kept_crosses_as_the_record_lays_it_out() {
        let fake = FakeProcesses::scripted([(
            full(),
            Ok(Script::ends(Exit::Code(2)).stdout("é").stderr("e")),
        )]);
        let (sender, completed) = mpsc::channel();
        let service = Service::new(fake, move |id| {
            sender.send(id).ok();
        });
        let (words, strings) = laid_out(&full(), 64);
        let (command, limit) = command_of(&words, strings.as_bytes()).expect("a command");

        assert!(service.start(5, command, limit));
        assert_eq!(editor_wait::recv(&completed, DEADLINE), Ok(5));
        let raw = RawProcessResult::lending(encoded(service.take(5).expect("a result")));

        assert_eq!(raw.status, 0);
        // SAFETY: each buffer was lent by `lending` with its length, and is
        // taken back once.
        let [words, detail, stdout, stderr] = unsafe {
            [
                (raw.words, raw.words_len),
                (raw.detail, raw.detail_len),
                (raw.stdout, raw.stdout_len),
                (raw.stderr, raw.stderr_len),
            ]
            .map(|(pointer, len)| Box::from_raw(std::ptr::slice_from_raw_parts_mut(pointer, len)))
        };
        assert_eq!(*words, *buffer(&[0, 2]));
        assert!(detail.is_empty());
        assert_eq!(*stdout, *"é".as_bytes());
        assert_eq!(*stderr, *b"e");
    }

    use editor_process::frame::{Frames, Framing};
    use editor_process::service::{Delivery, End, StreamReply, Streaming};

    /// The words and the string of an open of `command` with `streaming`,
    /// as Lean lays them out.
    fn open_laid_out(command: &Command, streaming: Streaming) -> (Vec<u8>, String) {
        let (run, strings) = laid_out(command, streaming.bound);
        let framing = |framing| match framing {
            Framing::Lines => 0,
            Framing::Bytes => 1,
            Framing::ContentLength => 2,
        };
        let mut words = buffer(&[
            u64::from(streaming.input == Input::Pipe),
            framing(streaming.out),
            framing(streaming.err),
        ]);
        words.extend(run);
        (words, strings)
    }

    #[test]
    fn an_open_crosses_as_its_input_its_framings_and_a_runs_words_with_the_bound_for_the_limit() {
        let streaming = Streaming {
            input: Input::Pipe,
            out: Framing::Lines,
            err: Framing::Bytes,
            bound: 4096,
        };
        let (words, strings) = open_laid_out(&full(), streaming);

        assert_eq!(
            open_of(&words, strings.as_bytes()),
            Some((full(), streaming)),
            "the input is the streaming's alone"
        );
        let closed = Streaming {
            input: Input::Closed,
            out: Framing::Bytes,
            err: Framing::Lines,
            bound: 1,
        };
        let (words, strings) = open_laid_out(&full(), closed);
        assert_eq!(open_of(&words, strings.as_bytes()), Some((full(), closed)));
    }

    #[test]
    fn an_open_reads_framing_two_as_content_length() {
        for (out, err) in [
            (Framing::ContentLength, Framing::Lines),
            (Framing::Bytes, Framing::ContentLength),
        ] {
            let streaming = Streaming {
                input: Input::Pipe,
                out,
                err,
                bound: 4096,
            };
            let (words, strings) = open_laid_out(&full(), streaming);
            assert_eq!(
                open_of(&words, strings.as_bytes()),
                Some((full(), streaming))
            );
        }
    }

    #[test]
    fn open_words_that_spell_no_open_are_refused() {
        let streaming = Streaming {
            input: Input::Pipe,
            out: Framing::Lines,
            err: Framing::Lines,
            bound: 9,
        };
        let (words, strings) = open_laid_out(&full(), streaming);
        for word in 0..3 {
            let mut bad = words.clone();
            bad[word * 8] = 3;
            assert_eq!(open_of(&bad, strings.as_bytes()), None, "word {word}");
        }
        let mut input = words.clone();
        input[0] = 2;
        assert_eq!(
            open_of(&input, strings.as_bytes()),
            None,
            "an input word is 0 or 1 alone"
        );
        assert_eq!(open_of(&words[..16], b""), None, "no run after them");
        assert_eq!(open_of(&[], b""), None);
        let mut longer = strings.clone();
        longer.push('x');
        assert_eq!(open_of(&words, longer.as_bytes()), None);
    }

    fn delivered(out: Frames, err: Frames, ended: Option<End>) -> StreamReply {
        StreamReply::Delivered(Delivery { out, err, ended })
    }

    fn lines(lines: &[&str]) -> Frames {
        Frames::Lines(lines.iter().map(|line| line.as_bytes().to_vec()).collect())
    }

    #[test]
    fn each_stream_reply_is_its_status_and_its_words() {
        let bare = |status, words: Vec<u64>, detail: &str| Encoded {
            status,
            words,
            detail: detail.into(),
            stdout: Vec::new(),
            stderr: Vec::new(),
        };
        assert_eq!(encoded_stream(StreamReply::Opened), bare(10, vec![], ""));
        assert_eq!(encoded_stream(StreamReply::Written), bare(12, vec![], ""));
        for (kind, status) in [
            (RefusalKind::RelativeDirectory, 1),
            (RefusalKind::RelativeProgram, 2),
            (RefusalKind::NotFound, 3),
            (RefusalKind::Denied, 4),
            (RefusalKind::ShutDown, 6),
            (RefusalKind::Failed, 7),
            (RefusalKind::InputClosed, 8),
        ] {
            assert_eq!(
                encoded_stream(StreamReply::Refused(Refusal::new(kind, "why"))),
                bare(status, vec![], "why")
            );
        }
    }

    #[test]
    fn a_deliverys_line_lengths_add_up_to_its_buffer_and_its_end_is_its_last_words() {
        let reply = delivered(
            lines(&["one", "", "é"]),
            Frames::Bytes(b"\xffb".to_vec()),
            Some(End::Exited(Exit::Code(-1))),
        );

        let encoded = encoded_stream(reply);

        assert_eq!(encoded.status, 11);
        assert_eq!(
            encoded.words,
            [0, 3, 3, 0, 2, 1, 1, 0, u64::MAX],
            "lines, three of them and their lengths; bytes; exited with a status of -1"
        );
        assert_eq!(encoded.stdout, "oneé".as_bytes());
        assert_eq!(encoded.stderr, b"\xffb");
    }

    /// The detail of a delivery a job does not read, naming `parts`.
    fn unread(parts: &str) -> String {
        format!(
            "the library delivered what a job does not read: {parts}; a child opened with Content-Length framing is a package's crate's to take over"
        )
    }

    fn messages(bodies: &[&str]) -> Frames {
        Frames::Messages(bodies.iter().map(|body| body.as_bytes().to_vec()).collect())
    }

    #[test]
    fn a_deliverys_messages_cross_as_no_bytes_and_the_childs_failure_naming_them() {
        let encoded = encoded_stream(delivered(
            messages(&["{}", "", "\u{ff}x"]),
            lines(&["a"]),
            None,
        ));

        assert_eq!(encoded.status, 11);
        assert_eq!(
            encoded.words,
            [1, 0, 1, 1, 3],
            "bytes with none; the other stream's line; failed"
        );
        assert!(encoded.stdout.is_empty());
        assert_eq!(encoded.stderr, b"a");
        assert_eq!(
            encoded.detail,
            unread("3 Content-Length messages of 5 bytes on its standard output")
        );
    }

    #[test]
    fn a_failure_for_messages_names_each_stream_out_first_and_then_the_end_the_delivery_had() {
        let exited = encoded_stream(delivered(
            messages(&["hi"]),
            lines(&[]),
            Some(End::Exited(Exit::Code(0))),
        ));
        assert_eq!(exited.words, [1, 0, 0, 3]);
        assert_eq!(
            exited.detail,
            unread(
                "1 Content-Length messages of 2 bytes on its standard output; then it exited with the status 0"
            )
        );

        let failed = encoded_stream(delivered(
            lines(&[]),
            messages(&["one", "two"]),
            Some(End::Failed(Refusal::new(RefusalKind::Failed, "EIO"))),
        ));
        assert_eq!(failed.words, [0, 0, 1, 3]);
        assert_eq!(
            failed.detail,
            unread(
                "2 Content-Length messages of 6 bytes on its standard error; then it failed: EIO"
            )
        );

        let both = encoded_stream(delivered(
            messages(&["a"]),
            messages(&["bc"]),
            Some(End::Exited(Exit::Signal(9))),
        ));
        assert_eq!(both.words, [1, 1, 3]);
        assert_eq!(
            both.detail,
            unread(
                "1 Content-Length messages of 1 bytes on its standard output; 1 Content-Length messages of 2 bytes on its standard error; then it exited with the signal 9"
            )
        );

        let line_too_long = encoded_stream(delivered(
            messages(&[]),
            lines(&[]),
            Some(End::LineTooLong {
                stream: Stream::Err,
                bound: 64,
            }),
        ));
        assert_eq!(line_too_long.words, [1, 0, 0, 3]);
        assert_eq!(
            line_too_long.detail,
            unread(
                "0 Content-Length messages of 0 bytes on its standard output; then a line on its standard error longer than the bound of 64 bytes"
            )
        );
    }

    #[test]
    fn a_message_too_long_crosses_as_the_childs_failure_naming_its_stream_and_bound() {
        let encoded = encoded_stream(delivered(
            messages(&["ok"]),
            lines(&["e"]),
            Some(End::MessageTooLong {
                stream: Stream::Out,
                bound: 4096,
            }),
        ));

        assert_eq!(encoded.words, [1, 0, 1, 1, 3]);
        assert_eq!(encoded.stderr, b"e");
        assert_eq!(
            encoded.detail,
            unread(
                "1 Content-Length messages of 2 bytes on its standard output; a Content-Length message on its standard output longer than the bound of 4096 bytes"
            )
        );
    }

    #[test]
    fn an_empty_delivery_and_each_end_cross() {
        let empty = encoded_stream(delivered(lines(&[]), lines(&[]), None));
        assert_eq!(empty.words, [0, 0, 0, 0, 0]);
        assert!(empty.stdout.is_empty() && empty.stderr.is_empty());

        let signal = encoded_stream(delivered(
            lines(&[]),
            lines(&[]),
            Some(End::Exited(Exit::Signal(9))),
        ));
        assert_eq!(signal.words, [0, 0, 0, 0, 1, 1, 9]);
        let too_long = encoded_stream(delivered(
            lines(&[]),
            lines(&[]),
            Some(End::LineTooLong {
                stream: Stream::Err,
                bound: 64,
            }),
        ));
        assert_eq!(too_long.words, [0, 0, 0, 0, 2, 1, 64]);
        let failed = encoded_stream(delivered(
            lines(&[]),
            lines(&[]),
            Some(End::Failed(Refusal::new(RefusalKind::Failed, "EIO"))),
        ));
        assert_eq!(failed.words, [0, 0, 0, 0, 3]);
        assert_eq!(failed.detail, "EIO");
    }

    #[test]
    fn a_streaming_childs_replies_cross_from_a_service_over_the_fake() {
        let command = full();
        let fake = FakeProcesses::scripted([(
            command.clone(),
            Ok(Script::ends(Exit::Code(2)).stdout("a\nb\n")),
        )]);
        let (sender, completed) = mpsc::channel();
        let service = Service::new(fake, move |id| {
            sender.send(id).ok();
        });
        let streaming = Streaming {
            input: Input::Pipe,
            out: Framing::Lines,
            err: Framing::Lines,
            bound: 64,
        };
        let (words, strings) = open_laid_out(&full(), streaming);
        let (command, streaming) = open_of(&words, strings.as_bytes()).expect("an open");

        assert!(service.open(5, command, streaming));
        assert_eq!(editor_wait::recv(&completed, DEADLINE), Ok(5));
        assert_eq!(
            service.take_stream(5).map(encoded_stream).map(|e| e.status),
            Some(10)
        );
        let mut words = Vec::new();
        let mut stdout = Vec::new();
        for wait in 6.. {
            assert!(service.read(5, wait));
            assert_eq!(editor_wait::recv(&completed, DEADLINE), Ok(wait));
            let reply = encoded_stream(service.take_stream(wait).expect("a delivery"));
            stdout.extend(reply.stdout);
            let ended = *reply.words.last().expect("words") != 0;
            words = reply.words;
            if ended {
                break;
            }
        }
        assert_eq!(stdout, b"ab");
        assert_eq!(words[words.len() - 3..], [1, 0, 2]);
    }

    // Seen to bite once by hand, on 2026-11-28: with the cancel in
    // `taken_stream` taken out, the child held until it is killed is never
    // killed, and the test fails waiting for its reap.
    //
    // It waits on the service's flush, its own completion, which comes only
    // once the cancelled child's run has been removed. The fake's reap comes
    // before that removal (editor-process pins the order), so a wait on the
    // reap could still find the run held.
    #[test]
    fn a_jobs_read_of_a_content_length_child_still_running_kills_its_group_and_forgets_it() {
        let command = full();
        let fake = FakeProcesses::scripted([(
            command.clone(),
            Ok(Script::ends(Exit::Code(0))
                .stdout("Content-Length: 2\r\n\r\nhi")
                .hold(Hold::UntilKilled)),
        )]);
        let (sender, completed) = mpsc::channel();
        let service = Service::new(fake.clone(), move |id| {
            sender.send(id).ok();
        });
        let streaming = Streaming {
            input: Input::Closed,
            out: Framing::ContentLength,
            err: Framing::Lines,
            bound: 64,
        };
        assert!(service.open(5, command, streaming));
        assert_eq!(editor_wait::recv(&completed, DEADLINE), Ok(5));
        assert_eq!(taken_stream(&service, 5).map(|e| e.status), Some(10));
        let child = fake.record().spawned[0].0;

        assert!(service.read(5, 6));
        assert_eq!(editor_wait::recv(&completed, DEADLINE), Ok(6));
        let encoded = taken_stream(&service, 6).expect("a delivery");

        assert_eq!(encoded.words, [1, 0, 0, 3], "no bytes; no lines; failed");
        assert_eq!(
            encoded.detail,
            unread("1 Content-Length messages of 2 bytes on its standard output")
        );
        assert!(service.flush(FLUSH), "the flush's id is free");
        assert_eq!(editor_wait::recv(&completed, DEADLINE), Ok(FLUSH));
        assert_eq!(fake.record().reaped, [child]);
        assert_eq!(fake.record().killed, [child]);
        assert!(!service.read(5, 7), "the service holds it no more");
        assert_eq!(service.held(5), None);
    }
}
