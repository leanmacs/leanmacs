//! JSON-RPC 2.0 as a language server speaks it: what a body read from the
//! server is ([`parse`], [`Incoming`]), the bodies the client writes
//! ([`request`], [`notification`], [`result`], [`error`]), their
//! `Content-Length` frame ([`frame`]), and the client's table of
//! outstanding requests ([`Outstanding`]).
//!
//! The client numbers its requests itself (`session.rs`), so its ids are
//! plain numbers. A server's request id is kept as the JSON value it came
//! as, a number or a string, and an answer echoes it.
//!
//! A body the client writes is assembled here with its members in a fixed
//! order (`jsonrpc`, `id`, `method`, `params`, then `result` or `error`),
//! whatever `serde_json`'s map keeps, so a server that reads them as text,
//! as the linked test's scripted server does, sees the same bytes from
//! every build.

use std::collections::BTreeMap;

use serde_json::Value;

/// What a body the server sent is.
#[derive(Debug, Clone, PartialEq)]
pub enum Incoming {
    /// A request of the client's, which must be answered once.
    Request {
        /// Its id, a number or a string.
        id: Value,
        /// Its method.
        method: String,
        /// Its params, `null` when it had none.
        params: Value,
    },
    /// The response to one of the client's requests.
    Response {
        /// The id of the request it answers.
        id: Value,
        /// Its result, or its error.
        outcome: Result<Value, Value>,
    },
    /// A notification.
    Notification {
        /// Its method.
        method: String,
        /// Its params, `null` when it had none.
        params: Value,
    },
}

/// What `body` is, or what is wrong with it: not JSON, not an object, not
/// JSON-RPC 2.0, or neither a request, a response nor a notification.
pub fn parse(body: &[u8]) -> Result<Incoming, String> {
    let value: Value =
        serde_json::from_slice(body).map_err(|error| format!("a message is not JSON: {error}"))?;
    let Value::Object(mut message) = value else {
        return Err("a message is not a JSON object".to_owned());
    };
    if message.get("jsonrpc") != Some(&Value::from("2.0")) {
        return Err("a message is not JSON-RPC 2.0".to_owned());
    }
    let params = message.remove("params").unwrap_or(Value::Null);
    match (message.remove("method"), message.remove("id")) {
        (Some(Value::String(method)), None) => Ok(Incoming::Notification { method, params }),
        (Some(Value::String(method)), Some(id)) if id.is_number() || id.is_string() => {
            Ok(Incoming::Request { id, method, params })
        }
        (Some(Value::String(_)), Some(_)) => {
            Err("a request's id is neither a number nor a string".to_owned())
        }
        (Some(_), _) => Err("a message's method is not a string".to_owned()),
        (None, Some(id)) => {
            let outcome = match (message.remove("result"), message.remove("error")) {
                (Some(result), None) => Ok(result),
                (None, Some(error)) => Err(error),
                _ => return Err("a response holds neither a result nor an error alone".to_owned()),
            };
            Ok(Incoming::Response { id, outcome })
        }
        (None, None) => Err("a message has neither a method nor an id".to_owned()),
    }
}

/// `value` as JSON text.
fn text(value: &Value) -> String {
    value.to_string()
}

/// `params` as a message's last member, none when there are none: a
/// request or notification with no params leaves the member out, as the
/// protocol's `shutdown` and `exit` are sent.
fn params_member(params: Option<&str>) -> String {
    params.map_or_else(String::new, |params| format!(",\"params\":{params}"))
}

/// The body of the client's request `id` of `method` with the params
/// `params`, JSON text, when it has any.
pub fn request(id: u64, method: &str, params: Option<&str>) -> Vec<u8> {
    format!(
        "{{\"jsonrpc\":\"2.0\",\"id\":{id},\"method\":{}{}}}",
        text(&Value::from(method)),
        params_member(params)
    )
    .into_bytes()
}

/// The body of the client's notification of `method` with the params
/// `params`, JSON text, when it has any.
pub fn notification(method: &str, params: Option<&str>) -> Vec<u8> {
    format!(
        "{{\"jsonrpc\":\"2.0\",\"method\":{}{}}}",
        text(&Value::from(method)),
        params_member(params)
    )
    .into_bytes()
}

/// The body of the client's answer `result` to the server's request `id`.
pub fn result(id: &Value, result: &Value) -> Vec<u8> {
    format!(
        "{{\"jsonrpc\":\"2.0\",\"id\":{},\"result\":{}}}",
        text(id),
        text(result)
    )
    .into_bytes()
}

/// The body of the client's error `code` with `message` to the server's
/// request `id`.
pub fn error(id: &Value, code: i64, message: &str) -> Vec<u8> {
    format!(
        "{{\"jsonrpc\":\"2.0\",\"id\":{},\"error\":{{\"code\":{code},\"message\":{}}}}}",
        text(id),
        text(&Value::from(message))
    )
    .into_bytes()
}

/// `body` framed as the protocol frames a message: its
/// `Content-Length: <bytes>\r\n\r\n` header, then the body.
pub fn frame(body: &[u8]) -> Vec<u8> {
    let mut framed = format!("Content-Length: {}\r\n\r\n", body.len()).into_bytes();
    framed.extend_from_slice(body);
    framed
}

/// What a request of the client's asks.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Kind {
    /// The connection's first request.
    Initialize,
    /// A hover of the document at this path.
    Hover(String),
    /// A completion in a document.
    Completion {
        /// The document's path.
        path: String,
        /// Lean's ticket for it.
        ticket: u64,
    },
    /// A resolve of an item of a completion in a document.
    Resolve {
        /// The completion's document's path.
        path: String,
        /// Lean's ticket for it.
        ticket: u64,
    },
    /// The request before `exit`.
    Shutdown,
}

impl Kind {
    /// The path of the document it asks about; none for a request of the
    /// connection's.
    pub fn path(&self) -> Option<&str> {
        match self {
            Self::Hover(path) | Self::Completion { path, .. } | Self::Resolve { path, .. } => {
                Some(path)
            }
            Self::Initialize | Self::Shutdown => None,
        }
    }
}

/// A request of the client's with no response yet.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Pending {
    /// What it asks.
    pub kind: Kind,
    /// Whether it was withdrawn: its response is dropped.
    pub withdrawn: bool,
}

/// The client's requests sent and not yet responded to, by id, withdrawn
/// ones among them: a withdrawn request stays until its response comes, as
/// the protocol's model keeps it (`lsp-api`'s `LspApiTest/Protocol.lean`).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Outstanding {
    /// The entries, by id.
    entries: BTreeMap<u64, Pending>,
}

impl Outstanding {
    /// Records the request `id` asking `kind`: whether it was recorded, not
    /// while `id` is outstanding.
    pub fn insert(&mut self, id: u64, kind: Kind) -> bool {
        if self.entries.contains_key(&id) {
            return false;
        }
        self.entries.insert(
            id,
            Pending {
                kind,
                withdrawn: false,
            },
        );
        true
    }

    /// Takes the request a response to `id` answers, once, with its number;
    /// none for an id not outstanding, a string or a number that is no id
    /// of ours.
    pub fn take(&mut self, id: &Value) -> Option<(u64, Pending)> {
        let number = id.as_u64()?;
        Some((number, self.entries.remove(&number)?))
    }

    /// Withdraws every live request `which` picks, and gives their ids,
    /// lowest first: those a withdrawal cancels.
    pub fn withdraw(&mut self, which: impl Fn(&Kind) -> bool) -> Vec<u64> {
        self.entries
            .iter_mut()
            .filter(|(_, entry)| !entry.withdrawn && which(&entry.kind))
            .map(|(&id, entry)| {
                entry.withdrawn = true;
                id
            })
            .collect()
    }

    /// The live hovers, by id and path, lowest first.
    pub fn hovers(&self) -> Vec<(u64, String)> {
        self.entries
            .iter()
            .filter(|(_, entry)| !entry.withdrawn)
            .filter_map(|(&id, entry)| match &entry.kind {
                Kind::Hover(path) => Some((id, path.clone())),
                Kind::Initialize
                | Kind::Completion { .. }
                | Kind::Resolve { .. }
                | Kind::Shutdown => None,
            })
            .collect()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn a_frame_is_the_content_length_in_bytes_a_blank_line_and_the_body() {
        assert_eq!(frame(b"{}"), b"Content-Length: 2\r\n\r\n{}".to_vec());
        let body = "{\"a\":\"\u{2192}\"}".as_bytes();
        assert_eq!(body.len(), 11, "the arrow is three bytes");
        let mut expected = b"Content-Length: 11\r\n\r\n".to_vec();
        expected.extend_from_slice(body);
        assert_eq!(frame(body), expected);
    }

    #[test]
    fn a_request_a_response_and_a_notification_are_told_apart() {
        assert_eq!(
            parse(br#"{"jsonrpc":"2.0","id":3,"method":"workspace/configuration","params":{"items":[]}}"#),
            Ok(Incoming::Request {
                id: json!(3),
                method: "workspace/configuration".into(),
                params: json!({"items": []}),
            })
        );
        assert_eq!(
            parse(br#"{"jsonrpc":"2.0","id":0,"result":{"capabilities":{}}}"#),
            Ok(Incoming::Response {
                id: json!(0),
                outcome: Ok(json!({"capabilities": {}})),
            })
        );
        assert_eq!(
            parse(br#"{"jsonrpc":"2.0","id":1,"result":null}"#),
            Ok(Incoming::Response {
                id: json!(1),
                outcome: Ok(Value::Null),
            })
        );
        assert_eq!(
            parse(br#"{"jsonrpc":"2.0","id":1,"error":{"code":-32800,"message":"cancelled"}}"#),
            Ok(Incoming::Response {
                id: json!(1),
                outcome: Err(json!({"code": -32800, "message": "cancelled"})),
            })
        );
        assert_eq!(
            parse(br#"{"jsonrpc":"2.0","method":"window/logMessage"}"#),
            Ok(Incoming::Notification {
                method: "window/logMessage".into(),
                params: Value::Null,
            })
        );
    }

    #[test]
    fn a_server_request_s_number_or_string_id_is_kept() {
        let string = parse(
            br#"{"jsonrpc":"2.0","id":"register_lean_watcher","method":"client/registerCapability"}"#,
        );
        assert!(
            matches!(&string, Ok(Incoming::Request { id, .. }) if *id == json!("register_lean_watcher")),
            "{string:?}"
        );
        let number =
            parse(br#"{"jsonrpc":"2.0","id":7,"method":"window/workDoneProgress/create"}"#);
        assert!(
            matches!(&number, Ok(Incoming::Request { id, .. }) if *id == json!(7)),
            "{number:?}"
        );
    }

    #[test]
    fn a_body_that_is_not_json_not_json_rpc_2_0_or_neither_a_request_nor_a_response_is_refused() {
        for body in [
            &b"Content-Length: 2"[..],
            b"[1]",
            br#"{"jsonrpc":"1.0","method":"x"}"#,
            br#"{"method":"x"}"#,
            br#"{"jsonrpc":"2.0"}"#,
            br#"{"jsonrpc":"2.0","method":3}"#,
            br#"{"jsonrpc":"2.0","id":{},"method":"x"}"#,
            br#"{"jsonrpc":"2.0","id":1}"#,
            br#"{"jsonrpc":"2.0","id":1,"result":null,"error":{}}"#,
        ] {
            assert!(parse(body).is_err(), "{}", String::from_utf8_lossy(body));
        }
    }

    #[test]
    fn the_client_s_bodies_are_json_rpc_with_their_members_in_order() {
        assert_eq!(
            request(0, "initialize", Some("{}")),
            br#"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{}}"#.to_vec()
        );
        assert_eq!(
            request(2, "shutdown", None),
            br#"{"jsonrpc":"2.0","id":2,"method":"shutdown"}"#.to_vec()
        );
        assert_eq!(
            notification("initialized", Some("{}")),
            br#"{"jsonrpc":"2.0","method":"initialized","params":{}}"#.to_vec()
        );
        assert_eq!(
            notification("exit", None),
            br#"{"jsonrpc":"2.0","method":"exit"}"#.to_vec()
        );
        assert_eq!(
            result(&json!("register_lean_watcher"), &Value::Null),
            br#"{"jsonrpc":"2.0","id":"register_lean_watcher","result":null}"#.to_vec()
        );
        assert_eq!(
            error(&json!(0), -32601, "no \"such\" method"),
            br#"{"jsonrpc":"2.0","id":0,"error":{"code":-32601,"message":"no \"such\" method"}}"#
                .to_vec()
        );
    }

    #[test]
    fn an_id_is_outstanding_once_and_its_response_is_taken_once() {
        let mut outstanding = Outstanding::default();
        assert!(outstanding.insert(1, Kind::Hover("/a".into())));
        assert!(
            !outstanding.insert(1, Kind::Shutdown),
            "a second entry under one id"
        );
        assert_eq!(
            outstanding.take(&json!("1")),
            None,
            "a string is no id of ours"
        );
        assert_eq!(
            outstanding.take(&json!(1)),
            Some((
                1,
                Pending {
                    kind: Kind::Hover("/a".into()),
                    withdrawn: false,
                }
            ))
        );
        assert_eq!(outstanding.take(&json!(1)), None, "taken once");
    }

    #[test]
    fn a_withdrawal_marks_the_live_entries_it_picks_once_and_keeps_them_outstanding() {
        let mut outstanding = Outstanding::default();
        outstanding.insert(0, Kind::Initialize);
        outstanding.insert(1, Kind::Hover("/a".into()));
        outstanding.insert(2, Kind::Hover("/b".into()));
        let hover = |kind: &Kind| matches!(kind, Kind::Hover(_));
        assert_eq!(outstanding.withdraw(hover), [1, 2]);
        assert_eq!(outstanding.withdraw(hover), Vec::<u64>::new(), "once");
        assert_eq!(outstanding.hovers(), Vec::new());
        assert!(matches!(
            outstanding.take(&json!(2)),
            Some((
                2,
                Pending {
                    withdrawn: true,
                    ..
                }
            ))
        ));
    }

    #[test]
    fn a_document_s_requests_name_its_path_and_the_connection_s_none() {
        let path = String::from("/a");
        assert_eq!(Kind::Hover(path.clone()).path(), Some("/a"));
        assert_eq!(
            Kind::Completion {
                path: path.clone(),
                ticket: 1
            }
            .path(),
            Some("/a")
        );
        assert_eq!(Kind::Resolve { path, ticket: 2 }.path(), Some("/a"));
        assert_eq!(Kind::Initialize.path(), None);
        assert_eq!(Kind::Shutdown.path(), None);
    }
}
