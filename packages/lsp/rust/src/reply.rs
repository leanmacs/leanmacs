//! The plain events a session produces, the replies to Lean's requests, and
//! the text they cross the C boundary as, which `lsp-api`'s types mirror
//! and `lsp`'s Lean library decodes (`Lsp/Codec.lean`); and the one text
//! Lean hands the crate, a change list ([`changes_of`]).
//!
//! # The encoding
//!
//! A line is a kind word, then tab-separated `name=value` fields. A value
//! escapes `\` as `\\`, a tab as `\t`, a line feed as `\n` and a carriage
//! return as `\r`, so a line holds no tab but between fields and no line
//! feed at all. An optional field is left out when absent. A list repeats
//! its fields in order, each item starting with the same field.
//!
//! - The replies: `started` (`session=`, `encoding=utf8|utf16`,
//!   `sync=full|incremental`), `sent`, `asked` (`request=`), `ended` (the
//!   end's reply), and `refused` (`reason=`).
//! - A batch: one line an event, joined by line feeds.
//!   - `diagnostics`: `path=`, `version=` when the server gave one,
//!     `encoding=`, then each item's `item.severity=`, `item.startLine=`,
//!     `item.startCharacter=`, `item.stopLine=`, `item.stopCharacter=`,
//!     `item.message=`, and `item.source=`, `item.code=` when present;
//!   - `hover`: `request=`, `encoding=`, `contents=`, and the range's
//!     `startLine=`, `startCharacter=`, `stopLine=`, `stopCharacter=` when
//!     there is one;
//!   - `completion`: `ticket=`, `encoding=`, `incomplete=true|false`, then
//!     each item's `item.label=`, `item.kind=` (the protocol's number) and
//!     `item.detail=` when present, `item.format=markdown|plaintext` and
//!     `item.documentation=` when it has documentation, `item.text=`, and
//!     its edit range's `item.startLine=`, `item.startCharacter=`,
//!     `item.stopLine=`, `item.stopCharacter=` when it has one;
//!   - `resolved`: `ticket=`, then `format=markdown|plaintext` and
//!     `documentation=` when the server gave documentation;
//!   - `state`: `progress=checking|checked`;
//!   - `stopped`: `how=shutDown|exited|signalled|messageTooLong|failed|protocolError`,
//!     with `code=`, `signal=` or `words=`. It is `lsp-api`'s `ended`
//!     event, named `stopped` on the wire so it never reads as the end's
//!     reply.
//!
//! The same golden lines are held as literals in this module's tests and in
//! `LspTest/Lsp/Codec.lean`, so the two sides cannot drift; and the replay
//! fixtures' expected files (`tests/fixtures/*.events`) are in this
//! encoding, so a fixture pins the bytes Lean decodes.
//!
//! No `lsp-types` type is here: `convert.rs` makes these from the
//! protocol's.

use std::fmt::Write as _;

/// What a position's character counts.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Encoding {
    /// UTF-8 bytes.
    Utf8,
    /// UTF-16 code units, the protocol's default.
    Utf16,
}

impl Encoding {
    /// Its word on the wire.
    const fn word(self) -> &'static str {
        match self {
            Self::Utf8 => "utf8",
            Self::Utf16 => "utf16",
        }
    }
}

/// How the server takes a document's changes.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Sync {
    /// Each change is the document's whole text.
    Full,
    /// A change may be an edit of a range.
    Incremental,
}

impl Sync {
    /// Its word on the wire.
    const fn word(self) -> &'static str {
        match self {
            Self::Full => "full",
            Self::Incremental => "incremental",
        }
    }
}

/// A place in a document, zero-based, its character counted in the
/// session's encoding.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Position {
    /// The line.
    pub line: u32,
    /// The character within the line.
    pub character: u32,
}

/// A span of a document, from `start` up to `stop`, which it does not hold.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Range {
    /// Where it starts.
    pub start: Position,
    /// Where it ends, past its last character.
    pub stop: Position,
}

/// How severe a diagnostic is.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Severity {
    /// An error, and what a diagnostic with no severity is.
    Error,
    /// A warning.
    Warning,
    /// Information.
    Information,
    /// A hint.
    Hint,
}

impl Severity {
    /// Its word on the wire.
    const fn word(self) -> &'static str {
        match self {
            Self::Error => "error",
            Self::Warning => "warning",
            Self::Information => "information",
            Self::Hint => "hint",
        }
    }
}

/// One diagnostic of a document.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Diagnostic {
    /// The span it is about.
    pub range: Range,
    /// How severe it is.
    pub severity: Severity,
    /// What it says.
    pub message: String,
    /// Who produced it, when the server said.
    pub source: Option<String>,
    /// Its code, as text, when the server gave one.
    pub code: Option<String>,
}

/// How a documentation's text is written.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Format {
    /// Markdown.
    Markdown,
    /// Plain text.
    Plaintext,
}

impl Format {
    /// Its word on the wire.
    const fn word(self) -> &'static str {
        match self {
            Self::Markdown => "markdown",
            Self::Plaintext => "plaintext",
        }
    }
}

/// A completion item's documentation.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Documentation {
    /// How its text is written.
    pub format: Format,
    /// Its text.
    pub text: String,
}

/// One item of a completion's answer.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Item {
    /// What the item is shown as.
    pub label: String,
    /// Its kind, the protocol's number, when the server gave one.
    pub kind: Option<u32>,
    /// Its detail, such as a type, when the server gave one.
    pub detail: Option<String>,
    /// Its documentation, when the server gave some.
    pub documentation: Option<Documentation>,
    /// The text it inserts.
    pub text: String,
    /// The span its text replaces, when the server said; otherwise the
    /// client's choice.
    pub edit: Option<Range>,
}

/// How far the session's checks are.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Progress {
    /// Some open document's check is in progress.
    Checking,
    /// Every open document's check has finished.
    Checked,
}

/// Why a session stopped.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Stop {
    /// Lean ended it, and the server exited 0 after `exit`.
    ShutDown,
    /// The server exited with this status.
    Exited(i32),
    /// The server was ended by this signal.
    Signalled(i32),
    /// A message of the server's was longer than the bound.
    MessageTooLong,
    /// A read failed, or the child was ended by its job: the words.
    Failed(String),
    /// The server broke the protocol: what was wrong.
    ProtocolError(String),
}

impl Stop {
    /// Why the session stopped, in words, as `lsp-api`'s `Stop.describe`
    /// words it.
    pub fn describe(&self) -> String {
        match self {
            Self::ShutDown => "the session was shut down".to_owned(),
            Self::Exited(code) => format!("the language server exited {code}"),
            Self::Signalled(signal) => {
                format!("the language server was ended by signal {signal}")
            }
            Self::MessageTooLong => "a message of the language server's was too long".to_owned(),
            Self::Failed(words) => format!("a read of the language server failed: {words}"),
            Self::ProtocolError(words) => {
                format!("the language server broke the protocol: {words}")
            }
        }
    }
}

/// One thing a session produced.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Event {
    /// A document's diagnostics: they replace its previous set whole.
    Diagnostics {
        /// The document's absolute path.
        path: String,
        /// The server's version of it, when it gave one.
        version: Option<u32>,
        /// The encoding of their positions.
        encoding: Encoding,
        /// The diagnostics.
        items: Vec<Diagnostic>,
    },
    /// The answer to a hover.
    Hover {
        /// The hover's number.
        request: u64,
        /// The encoding of its range.
        encoding: Encoding,
        /// Its markdown, empty when the server had no information.
        contents: String,
        /// The span it is about, when the server said.
        range: Option<Range>,
    },
    /// The answer to a completion.
    Completion {
        /// The completion's ticket, Lean's number for it.
        ticket: u64,
        /// The encoding of its items' ranges.
        encoding: Encoding,
        /// Whether the server said the list is incomplete, so typing more
        /// should ask again.
        incomplete: bool,
        /// The items, in the server's order.
        items: Vec<Item>,
    },
    /// The answer to a resolve of a completion item.
    Resolved {
        /// The resolve's ticket, Lean's number for it.
        ticket: u64,
        /// The item's documentation, when the server gave some.
        documentation: Option<Documentation>,
    },
    /// The session's progress.
    State(Progress),
    /// The session ended: its last event.
    Stopped(Stop),
}

/// What `start` answers.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Started {
    /// The service's number for the session.
    pub session: u64,
    /// The encoding of the session's positions.
    pub encoding: Encoding,
    /// How the server takes a document's changes.
    pub sync: Sync,
}

/// A request's reply, as it crosses the C boundary.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Reply {
    /// The session started.
    Started(Started),
    /// A `next`'s events, at least one.
    Batch(Vec<Event>),
    /// A notice on its way.
    Sent,
    /// A hover, completion or resolve asked, by its number.
    Asked(u64),
    /// The end's `exit` on its way.
    Ended,
    /// Why the request was not answered.
    Refused(String),
}

/// One change of a document Lean sends.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Change {
    /// The document's whole text.
    Whole(String),
    /// The text of the range replaced.
    Edit(Range, String),
}

/// `value` escaped for a field.
pub fn escape(value: &str) -> String {
    let mut escaped = String::with_capacity(value.len());
    for character in value.chars() {
        match character {
            '\\' => escaped.push_str("\\\\"),
            '\t' => escaped.push_str("\\t"),
            '\n' => escaped.push_str("\\n"),
            '\r' => escaped.push_str("\\r"),
            other => escaped.push(other),
        }
    }
    escaped
}

/// `value` with its escapes undone; `None` for a backslash that starts no
/// escape.
pub fn unescape(value: &str) -> Option<String> {
    let mut plain = String::with_capacity(value.len());
    let mut characters = value.chars();
    while let Some(character) = characters.next() {
        if character == '\\' {
            plain.push(match characters.next()? {
                '\\' => '\\',
                't' => '\t',
                'n' => '\n',
                'r' => '\r',
                _ => return None,
            });
        } else {
            plain.push(character);
        }
    }
    Some(plain)
}

/// A line's kind word and its fields, in order, their values unescaped;
/// `None` for a field with no `=` or a bad escape.
pub fn fields(line: &str) -> Option<(String, Vec<(String, String)>)> {
    let mut parts = line.split('\t');
    let kind = parts.next()?.to_owned();
    let named = parts
        .map(|part| {
            let (name, value) = part.split_once('=')?;
            Some((name.to_owned(), unescape(value)?))
        })
        .collect::<Option<Vec<_>>>()?;
    Some((kind, named))
}

/// A line under construction: a kind word and its fields.
struct Line(String);

impl Line {
    /// A line of the kind `kind`.
    fn of(kind: &str) -> Self {
        Self(kind.to_owned())
    }

    /// Adds the field `name` of `value`.
    fn field(&mut self, name: &str, value: impl std::fmt::Display) -> &mut Self {
        let _ = write!(self.0, "\t{name}={}", escape(&value.to_string()));
        self
    }

    /// Adds the field `name` of `value`, when there is one.
    fn optional(&mut self, name: &str, value: Option<impl std::fmt::Display>) -> &mut Self {
        if let Some(value) = value {
            self.field(name, value);
        }
        self
    }

    /// Adds a range's four fields, each name after `prefix`.
    fn range(&mut self, prefix: &str, range: &Range) -> &mut Self {
        self.field(&format!("{prefix}startLine"), range.start.line)
            .field(&format!("{prefix}startCharacter"), range.start.character)
            .field(&format!("{prefix}stopLine"), range.stop.line)
            .field(&format!("{prefix}stopCharacter"), range.stop.character)
    }

    /// Adds a documentation's `format` and `documentation` fields, each
    /// name after `prefix`.
    fn documentation(&mut self, prefix: &str, documentation: &Documentation) -> &mut Self {
        self.field(&format!("{prefix}format"), documentation.format.word())
            .field(&format!("{prefix}documentation"), &documentation.text)
    }

    /// The line.
    fn done(&mut self) -> String {
        std::mem::take(&mut self.0)
    }
}

impl Event {
    /// The event's line.
    pub fn encode(&self) -> String {
        match self {
            Self::Diagnostics {
                path,
                version,
                encoding,
                items,
            } => {
                let mut line = Line::of("diagnostics");
                line.field("path", path)
                    .optional("version", *version)
                    .field("encoding", encoding.word());
                for item in items {
                    line.field("item.severity", item.severity.word())
                        .range("item.", &item.range)
                        .field("item.message", &item.message)
                        .optional("item.source", item.source.as_ref())
                        .optional("item.code", item.code.as_ref());
                }
                line.done()
            }
            Self::Hover {
                request,
                encoding,
                contents,
                range,
            } => {
                let mut line = Line::of("hover");
                line.field("request", request)
                    .field("encoding", encoding.word())
                    .field("contents", contents);
                if let Some(range) = range {
                    line.range("", range);
                }
                line.done()
            }
            Self::Completion {
                ticket,
                encoding,
                incomplete,
                items,
            } => {
                let mut line = Line::of("completion");
                line.field("ticket", ticket)
                    .field("encoding", encoding.word())
                    .field("incomplete", incomplete);
                for item in items {
                    line.field("item.label", &item.label)
                        .optional("item.kind", item.kind)
                        .optional("item.detail", item.detail.as_ref());
                    if let Some(documentation) = &item.documentation {
                        line.documentation("item.", documentation);
                    }
                    line.field("item.text", &item.text);
                    if let Some(edit) = &item.edit {
                        line.range("item.", edit);
                    }
                }
                line.done()
            }
            Self::Resolved {
                ticket,
                documentation,
            } => {
                let mut line = Line::of("resolved");
                line.field("ticket", ticket);
                if let Some(documentation) = documentation {
                    line.documentation("", documentation);
                }
                line.done()
            }
            Self::State(progress) => Line::of("state")
                .field(
                    "progress",
                    match progress {
                        Progress::Checking => "checking",
                        Progress::Checked => "checked",
                    },
                )
                .done(),
            Self::Stopped(stop) => {
                let mut line = Line::of("stopped");
                match stop {
                    Stop::ShutDown => line.field("how", "shutDown"),
                    Stop::Exited(code) => line.field("how", "exited").field("code", code),
                    Stop::Signalled(signal) => {
                        line.field("how", "signalled").field("signal", signal)
                    }
                    Stop::MessageTooLong => line.field("how", "messageTooLong"),
                    Stop::Failed(words) => line.field("how", "failed").field("words", words),
                    Stop::ProtocolError(words) => {
                        line.field("how", "protocolError").field("words", words)
                    }
                };
                line.done()
            }
        }
    }
}

impl Reply {
    /// The reply's text: one line, but a batch's, which is its events' lines
    /// joined by line feeds.
    pub fn encode(&self) -> String {
        match self {
            Self::Started(started) => Line::of("started")
                .field("session", started.session)
                .field("encoding", started.encoding.word())
                .field("sync", started.sync.word())
                .done(),
            Self::Batch(events) => events
                .iter()
                .map(Event::encode)
                .collect::<Vec<_>>()
                .join("\n"),
            Self::Sent => "sent".to_owned(),
            Self::Asked(request) => Line::of("asked").field("request", request).done(),
            Self::Ended => "ended".to_owned(),
            Self::Refused(reason) => Line::of("refused").field("reason", reason).done(),
        }
    }
}

/// The field `name` of `value` as a number.
fn number(value: &str) -> Option<u32> {
    value.parse().ok()
}

/// A change list's text read back: one change a line, `whole` then `text=`,
/// or `edit` then the range's `startLine=`, `startCharacter=`, `stopLine=`,
/// `stopCharacter=` and `text=`; `None` for a line that is not one, as
/// `Lsp.Codec.changesText` writes them.
pub fn changes_of(text: &str) -> Option<Vec<Change>> {
    text.lines()
        .filter(|line| !line.is_empty())
        .map(|line| {
            let (kind, named) = fields(line)?;
            let value = |index: usize, name: &str| {
                named
                    .get(index)
                    .filter(|(field, _)| field == name)
                    .map(|(_, value)| value.as_str())
            };
            match (kind.as_str(), named.len()) {
                ("whole", 1) => Some(Change::Whole(value(0, "text")?.to_owned())),
                ("edit", 5) => {
                    let start = Position {
                        line: number(value(0, "startLine")?)?,
                        character: number(value(1, "startCharacter")?)?,
                    };
                    let stop = Position {
                        line: number(value(2, "stopLine")?)?,
                        character: number(value(3, "stopCharacter")?)?,
                    };
                    Some(Change::Edit(
                        Range { start, stop },
                        value(4, "text")?.to_owned(),
                    ))
                }
                _ => None,
            }
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A range of the first line, from `start` to `stop`.
    fn first_line(start: u32, stop: u32) -> Range {
        Range {
            start: Position {
                line: 0,
                character: start,
            },
            stop: Position {
                line: 0,
                character: stop,
            },
        }
    }

    // The golden lines: the same literals are in `LspTest/Lsp/Codec.lean`.

    #[test]
    fn each_event_encodes_to_its_golden_line() {
        let cases: Vec<(Event, &str)> = vec![
            (
                Event::Diagnostics {
                    path: "/work/example/Main.lean".into(),
                    version: Some(1),
                    encoding: Encoding::Utf16,
                    items: vec![Diagnostic {
                        range: first_line(15, 18),
                        severity: Severity::Error,
                        message: "type mismatch\n  \"a\"".into(),
                        source: Some("Lean 4".into()),
                        code: None,
                    }],
                },
                "diagnostics\tpath=/work/example/Main.lean\tversion=1\tencoding=utf16\titem.severity=error\titem.startLine=0\titem.startCharacter=15\titem.stopLine=0\titem.stopCharacter=18\titem.message=type mismatch\\n  \"a\"\titem.source=Lean 4",
            ),
            (
                Event::Diagnostics {
                    path: "/work/example/Other.lean".into(),
                    version: None,
                    encoding: Encoding::Utf8,
                    items: vec![
                        Diagnostic {
                            range: first_line(0, 1),
                            severity: Severity::Warning,
                            message: "unused".into(),
                            source: None,
                            code: Some("42".into()),
                        },
                        Diagnostic {
                            range: first_line(2, 3),
                            severity: Severity::Hint,
                            message: "a\tb".into(),
                            source: None,
                            code: None,
                        },
                    ],
                },
                "diagnostics\tpath=/work/example/Other.lean\tencoding=utf8\titem.severity=warning\titem.startLine=0\titem.startCharacter=0\titem.stopLine=0\titem.stopCharacter=1\titem.message=unused\titem.code=42\titem.severity=hint\titem.startLine=0\titem.startCharacter=2\titem.stopLine=0\titem.stopCharacter=3\titem.message=a\\tb",
            ),
            (
                Event::Diagnostics {
                    path: "/work/example/Main.lean".into(),
                    version: Some(2),
                    encoding: Encoding::Utf16,
                    items: Vec::new(),
                },
                "diagnostics\tpath=/work/example/Main.lean\tversion=2\tencoding=utf16",
            ),
            (
                Event::Diagnostics {
                    path: "/work/example/Main.lean".into(),
                    version: None,
                    encoding: Encoding::Utf16,
                    items: vec![Diagnostic {
                        range: first_line(0, 0),
                        severity: Severity::Information,
                        message: String::new(),
                        source: None,
                        code: None,
                    }],
                },
                "diagnostics\tpath=/work/example/Main.lean\tencoding=utf16\titem.severity=information\titem.startLine=0\titem.startCharacter=0\titem.stopLine=0\titem.stopCharacter=0\titem.message=",
            ),
            (
                Event::Hover {
                    request: 2,
                    encoding: Encoding::Utf16,
                    contents: "```lean\nx : Nat\n```".into(),
                    range: Some(first_line(4, 5)),
                },
                "hover\trequest=2\tencoding=utf16\tcontents=```lean\\nx : Nat\\n```\tstartLine=0\tstartCharacter=4\tstopLine=0\tstopCharacter=5",
            ),
            (
                Event::Hover {
                    request: 3,
                    encoding: Encoding::Utf8,
                    contents: String::new(),
                    range: None,
                },
                "hover\trequest=3\tencoding=utf8\tcontents=",
            ),
            (
                Event::Completion {
                    ticket: 4,
                    encoding: Encoding::Utf16,
                    incomplete: false,
                    items: vec![
                        Item {
                            label: "foldl".into(),
                            kind: Some(3),
                            detail: Some("Nat -> Nat".into()),
                            documentation: Some(Documentation {
                                format: Format::Markdown,
                                text: "Folds *left*.\nMore.".into(),
                            }),
                            text: "foldl".into(),
                            edit: Some(first_line(15, 17)),
                        },
                        Item {
                            label: "forM".into(),
                            kind: None,
                            detail: None,
                            documentation: None,
                            text: "forM".into(),
                            edit: None,
                        },
                    ],
                },
                "completion\tticket=4\tencoding=utf16\tincomplete=false\titem.label=foldl\titem.kind=3\titem.detail=Nat -> Nat\titem.format=markdown\titem.documentation=Folds *left*.\\nMore.\titem.text=foldl\titem.startLine=0\titem.startCharacter=15\titem.stopLine=0\titem.stopCharacter=17\titem.label=forM\titem.text=forM",
            ),
            (
                Event::Completion {
                    ticket: 5,
                    encoding: Encoding::Utf8,
                    incomplete: true,
                    items: Vec::new(),
                },
                "completion\tticket=5\tencoding=utf8\tincomplete=true",
            ),
            (
                Event::Resolved {
                    ticket: 6,
                    documentation: Some(Documentation {
                        format: Format::Markdown,
                        text: "Folds *left*.\nMore.".into(),
                    }),
                },
                "resolved\tticket=6\tformat=markdown\tdocumentation=Folds *left*.\\nMore.",
            ),
            (
                Event::Resolved {
                    ticket: 7,
                    documentation: Some(Documentation {
                        format: Format::Plaintext,
                        text: "Nat".into(),
                    }),
                },
                "resolved\tticket=7\tformat=plaintext\tdocumentation=Nat",
            ),
            (
                Event::Resolved {
                    ticket: 8,
                    documentation: None,
                },
                "resolved\tticket=8",
            ),
            (Event::State(Progress::Checking), "state\tprogress=checking"),
            (Event::State(Progress::Checked), "state\tprogress=checked"),
            (Event::Stopped(Stop::ShutDown), "stopped\thow=shutDown"),
            (
                Event::Stopped(Stop::Exited(3)),
                "stopped\thow=exited\tcode=3",
            ),
            (
                Event::Stopped(Stop::Signalled(9)),
                "stopped\thow=signalled\tsignal=9",
            ),
            (
                Event::Stopped(Stop::MessageTooLong),
                "stopped\thow=messageTooLong",
            ),
            (
                Event::Stopped(Stop::Failed("gone".into())),
                "stopped\thow=failed\twords=gone",
            ),
            (
                Event::Stopped(Stop::ProtocolError("not JSON".into())),
                "stopped\thow=protocolError\twords=not JSON",
            ),
        ];
        for (event, line) in cases {
            assert_eq!(event.encode(), line, "{event:?}");
        }
    }

    #[test]
    fn each_reply_encodes_to_its_golden_line() {
        assert_eq!(
            Reply::Started(Started {
                session: 1,
                encoding: Encoding::Utf16,
                sync: Sync::Incremental,
            })
            .encode(),
            "started\tsession=1\tencoding=utf16\tsync=incremental"
        );
        assert_eq!(
            Reply::Started(Started {
                session: 2,
                encoding: Encoding::Utf8,
                sync: Sync::Full,
            })
            .encode(),
            "started\tsession=2\tencoding=utf8\tsync=full"
        );
        assert_eq!(Reply::Sent.encode(), "sent");
        assert_eq!(Reply::Asked(7).encode(), "asked\trequest=7");
        assert_eq!(Reply::Ended.encode(), "ended");
        assert_eq!(
            Reply::Refused("no\nsuch".into()).encode(),
            "refused\treason=no\\nsuch"
        );
        assert_eq!(
            Reply::Batch(vec![
                Event::State(Progress::Checking),
                Event::Stopped(Stop::ShutDown)
            ])
            .encode(),
            "state\tprogress=checking\nstopped\thow=shutDown"
        );
    }

    #[test]
    fn an_escaped_value_holds_no_tab_and_no_line_feed_and_reads_back() {
        let escaped = escape("a\tb\nc\rd\\e");
        assert_eq!(escaped, "a\\tb\\nc\\rd\\\\e");
        assert!(!escaped.contains(['\t', '\n', '\r']));
        assert_eq!(unescape(&escaped).as_deref(), Some("a\tb\nc\rd\\e"));
        assert_eq!(unescape("bad\\x"), None);
        assert_eq!(fields("state\tprogress"), None);
    }

    #[test]
    fn a_change_list_reads_back_both_kinds_escapes_undone() {
        // The same text is `LspTest/Lsp/Codec.lean`'s `changesText` golden.
        let changes = changes_of(
            "whole\ttext=def x : Nat := 1\\n\nedit\tstartLine=0\tstartCharacter=15\tstopLine=0\tstopCharacter=18\ttext=\\t1",
        );
        assert_eq!(
            changes,
            Some(vec![
                Change::Whole("def x : Nat := 1\n".into()),
                Change::Edit(first_line(15, 18), "\t1".into()),
            ])
        );
        assert_eq!(changes_of(""), Some(Vec::new()));
        assert_eq!(
            changes_of("whole\ttext="),
            Some(vec![Change::Whole(String::new())])
        );
    }

    #[test]
    fn a_change_line_of_another_kind_a_missing_or_stray_field_or_a_bad_number_is_refused() {
        assert_eq!(changes_of("replace\ttext=x"), None);
        assert_eq!(changes_of("whole"), None);
        assert_eq!(changes_of("whole\ttext=x\textra=y"), None);
        assert_eq!(changes_of("whole\tbody=x"), None);
        assert_eq!(
            changes_of("edit\tstartLine=0\tstartCharacter=1\tstopLine=0\ttext=x"),
            None
        );
        assert_eq!(
            changes_of("edit\tstartLine=-1\tstartCharacter=1\tstopLine=0\tstopCharacter=2\ttext=x"),
            None
        );
        assert_eq!(
            changes_of("edit\tstartCharacter=1\tstartLine=0\tstopLine=0\tstopCharacter=2\ttext=x"),
            None
        );
        assert_eq!(changes_of("whole\ttext=bad\\x"), None);
    }
}
