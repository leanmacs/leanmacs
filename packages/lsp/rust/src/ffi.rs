//! The library's C interface, declared with the package wrapper's macro
//! (`editor_package::package!`): its two exported symbols, its init
//! ([`editor_package_init`]) and its declaration
//! ([`editor_package_declaration`]: interface 2, the shape of
//! [`LspFunctions`], which the glue's `LSP_INTERFACE` names, and the runtime
//! the wrapper needs), and the table of C functions it answers
//! ([`LspFunctions`], behind the table's size), through which the package's
//! glue (`ffi/glue.c`) forwards lsp's `@[extern]` calls. A change to the
//! table's shape is a new interface version, here and in the glue together:
//! interface 2 added `complete` and `resolve` after `hover`.
//!
//! The init is the wrapper's ([`editor_package::Package::export`]): it
//! refuses no runtime and one smaller than the wrapper requires, the table
//! unwritten; otherwise it makes the library's state once ([`Loaded::new`]:
//! the service `lsp` registered through the runtime, and the process's one
//! [`Lsp`] over it and a connector that takes children over through the
//! runtime), writes the table and answers 0. A second init answers the same
//! table. Each table function reaches the state through [`PACKAGE`], and
//! answers false, or none, before the library is loaded.
//!
//! Plain data only, in the wrapper's FFI-safe types, so no function here has
//! `unsafe` of its own: each is declared with the wrapper's `functions!`,
//! whose body sees what the caller lent borrowed for the call alone. A text
//! crosses as [`Bytes`], read as its `&[u8]` with U+FFFD in place of each
//! invalid sequence (a Lean string is UTF-8); a reply as one [`RawReply`]
//! written through an [`Out`] in a single call, its text the encoding
//! `reply.rs` defines, a [`Lent`] the glue hands back through the table's
//! `free` ([`editor_package::buffer::free`]), so this library's allocator
//! frees what it made. A change's list crosses as text too, one change a
//! line ([`changes_of`]). A version past the protocol's `i32`, or a line
//! or character past its `u32`, is refused at the start of the call, as is
//! a change list that does not read. The table is a static of the library,
//! valid for the life of the process, since the core never unloads the
//! library.

use editor_package::buffer::{Bytes, Lent, Out};
use editor_package::{Package, Runtime, Service, functions, package};

use crate::reply::{Change, Position, changes_of};
use crate::session::Order;
use crate::{Lsp, Threads};

/// The name lsp's service registers under, through the runtime.
pub const SERVICE_NAME: &str = "lsp";

/// The library, once its init has run: the process's lsp service, which
/// reports through the runtime's service and takes children over through
/// the runtime.
pub struct Loaded {
    /// The process's lsp service.
    lsp: Lsp<Service, Threads<Runtime>>,
}

impl Loaded {
    /// The library's init: registers the service `lsp` through `runtime`
    /// and makes the process's one [`Lsp`] over it, whose connector takes
    /// children over through `runtime`.
    pub fn new(runtime: Runtime) -> Self {
        Self {
            lsp: Lsp::new(runtime.register(SERVICE_NAME), Threads::new(runtime)),
        }
    }
}

/// The library's service, once its init has run; none before.
fn lsp() -> Option<&'static Lsp<Service, Threads<Runtime>>> {
    PACKAGE.state().map(|loaded| &loaded.lsp)
}

/// A reply as it crosses the boundary, mirrored by the glue's
/// `lsp_raw_reply`: `{ lsp_lent text; }`.
#[repr(C)]
#[derive(Debug)]
pub struct RawReply {
    /// The reply's text, UTF-8, the encoding `reply.rs` defines, lent by
    /// this library until it is handed back through the table's `free`.
    pub text: Lent,
}

/// lsp's functions, behind the table's size, mirrored by the glue's
/// `lsp_table` in this order.
#[repr(C)]
#[derive(Debug)]
pub struct LspFunctions {
    /// Starts a session on a child ([`Lsp::start`]).
    pub start:
        extern "C" fn(request: u64, child: u64, root: Bytes<'_>, language: Bytes<'_>) -> bool,
    /// Waits for a session's next events ([`Lsp::next`]).
    pub next: extern "C" fn(request: u64, session: u64) -> bool,
    /// Opens a document ([`Lsp::order`]).
    pub open: extern "C" fn(
        request: u64,
        session: u64,
        path: Bytes<'_>,
        version: u64,
        text: Bytes<'_>,
    ) -> bool,
    /// Changes a document ([`Lsp::order`]).
    pub change: extern "C" fn(
        request: u64,
        session: u64,
        path: Bytes<'_>,
        version: u64,
        changes: Bytes<'_>,
    ) -> bool,
    /// Saves a document ([`Lsp::order`]).
    pub save: extern "C" fn(request: u64, session: u64, path: Bytes<'_>) -> bool,
    /// Closes a document ([`Lsp::order`]).
    pub close: extern "C" fn(request: u64, session: u64, path: Bytes<'_>) -> bool,
    /// Asks a hover ([`Lsp::order`]).
    pub hover: extern "C" fn(
        request: u64,
        session: u64,
        path: Bytes<'_>,
        line: u64,
        character: u64,
    ) -> bool,
    /// Asks a completion ([`Lsp::order`]).
    pub complete: extern "C" fn(
        request: u64,
        session: u64,
        ticket: u64,
        path: Bytes<'_>,
        line: u64,
        character: u64,
    ) -> bool,
    /// Asks a resolve of a completion's item ([`Lsp::order`]).
    pub resolve:
        extern "C" fn(request: u64, session: u64, ticket: u64, completion: u64, index: u64) -> bool,
    /// Ends a session ([`Lsp::order`]).
    pub end: extern "C" fn(request: u64, session: u64) -> bool,
    /// Takes a request's reply into a [`RawReply`] ([`Lsp::take`]).
    pub take: extern "C" fn(request: u64, out: Out<'_, RawReply>) -> bool,
    /// Withdraws a request ([`Lsp::cancel`]).
    pub withdraw: extern "C" fn(request: u64) -> bool,
    /// Asks for a flush ([`Lsp::flush`]).
    pub flush: extern "C" fn(request: u64),
    /// Hands back a reply's text, freed by this library's allocator
    /// ([`editor_package::buffer::free`]).
    pub free: extern "C" fn(text: Lent),
}

package! {
    interface 2;

    /// lsp's library: its init ([`Loaded::new`]) and its table.
    pub static PACKAGE: Package<Loaded, LspFunctions> = Package::new(
        Loaded::new,
        LspFunctions {
            start,
            next,
            open,
            change,
            save,
            close,
            hover,
            complete,
            resolve,
            end,
            take,
            withdraw,
            flush,
            free: editor_package::buffer::free,
        },
    );
}

/// The text of `bytes`, U+FFFD in place of each invalid sequence; a Lean
/// string is UTF-8.
fn text_of(bytes: &[u8]) -> String {
    String::from_utf8_lossy(bytes).into_owned()
}

/// `version` as the protocol's, if it fits its `i32`.
pub fn version_of(version: u64) -> Option<i32> {
    i32::try_from(version).ok()
}

/// The position at `line` and `character`, if each fits the protocol's
/// `u32`.
pub fn position_of(line: u64, character: u64) -> Option<Position> {
    Some(Position {
        line: u32::try_from(line).ok()?,
        character: u32::try_from(character).ok()?,
    })
}

/// The change list `text` says ([`changes_of`]).
fn change_list(text: &[u8]) -> Option<Vec<Change>> {
    changes_of(&text_of(text))
}

/// Hands the session `session` the order `order`, as the request `request`,
/// when there is one: whether it started.
fn ordered(request: u64, session: u64, order: Option<Order>) -> bool {
    order.is_some_and(|order| lsp().is_some_and(|lsp| lsp.order(request, session, order)))
}

functions! {
    /// Starts a session of the language `language` in the root `root` on
    /// the streaming child `child`, as the request `request`
    /// ([`Lsp::start`]): whether it started.
    extern "C" fn start(request: u64, child: u64, root: Bytes<'_>, language: Bytes<'_>) -> bool {
        lsp().is_some_and(|lsp| lsp.start(request, child, &text_of(root), &text_of(language)))
    }

    /// Waits for the session `session`'s next events, as the request
    /// `request` ([`Lsp::next`]): whether it started.
    extern "C" fn next(request: u64, session: u64) -> bool {
        lsp().is_some_and(|lsp| lsp.next(request, session))
    }

    /// Opens the document `path` of the session `session` at `version` with
    /// `text`, as the request `request`: whether it started.
    extern "C" fn open(
        request: u64,
        session: u64,
        path: Bytes<'_>,
        version: u64,
        text: Bytes<'_>,
    ) -> bool {
        let order = version_of(version).map(|version| Order::Open {
            path: text_of(path),
            version,
            text: text_of(text),
        });
        ordered(request, session, order)
    }

    /// Changes the document `path` of the session `session` to `version` by
    /// the changes `changes` lists ([`changes_of`]), as the request
    /// `request`: whether it started.
    extern "C" fn change(
        request: u64,
        session: u64,
        path: Bytes<'_>,
        version: u64,
        changes: Bytes<'_>,
    ) -> bool {
        let order = version_of(version).and_then(|version| {
            Some(Order::Change {
                path: text_of(path),
                version,
                changes: change_list(changes)?,
            })
        });
        ordered(request, session, order)
    }

    /// Saves the document `path` of the session `session`, as the request
    /// `request`: whether it started.
    extern "C" fn save(request: u64, session: u64, path: Bytes<'_>) -> bool {
        ordered(request, session, Some(Order::Save { path: text_of(path) }))
    }

    /// Closes the document `path` of the session `session`, as the request
    /// `request`: whether it started.
    extern "C" fn close(request: u64, session: u64, path: Bytes<'_>) -> bool {
        ordered(request, session, Some(Order::Close { path: text_of(path) }))
    }

    /// Asks the session `session` what is at `line` and `character` of the
    /// open document `path`, as the request `request`: whether it started.
    extern "C" fn hover(
        request: u64,
        session: u64,
        path: Bytes<'_>,
        line: u64,
        character: u64,
    ) -> bool {
        let order = position_of(line, character).map(|position| Order::Hover {
            path: text_of(path),
            position,
        });
        ordered(request, session, order)
    }

    /// Asks the session `session` what may be completed at `line` and
    /// `character` of the open document `path`, its answer under `ticket`,
    /// as the request `request`: whether it started.
    extern "C" fn complete(
        request: u64,
        session: u64,
        ticket: u64,
        path: Bytes<'_>,
        line: u64,
        character: u64,
    ) -> bool {
        let order = position_of(line, character).map(|position| Order::Complete {
            ticket,
            path: text_of(path),
            position,
        });
        ordered(request, session, order)
    }

    /// Asks the session `session` for the item `index` of the completion
    /// `completion`'s answer, with its documentation, its answer under
    /// `ticket`, as the request `request`: whether it started.
    extern "C" fn resolve(
        request: u64,
        session: u64,
        ticket: u64,
        completion: u64,
        index: u64,
    ) -> bool {
        ordered(
            request,
            session,
            Some(Order::Resolve {
                ticket,
                completion,
                index,
            }),
        )
    }

    /// Ends the session `session`, as the request `request`: whether it
    /// started.
    extern "C" fn end(request: u64, session: u64) -> bool {
        ordered(request, session, Some(Order::End))
    }

    /// Takes the reply to the request `request` ([`Lsp::take`]): returns
    /// whether there was one, and if so writes its text to `out`.
    extern "C" fn take(request: u64, out: Out<'_, RawReply>) -> bool {
        let Some(reply) = lsp().and_then(|lsp| lsp.take(request)) else {
            return false;
        };
        out.put(RawReply {
            text: Lent::of(reply.encode().into_bytes()),
        });
        true
    }

    /// Withdraws the request `request` ([`Lsp::cancel`]), and returns
    /// whether it was in use.
    extern "C" fn withdraw(request: u64) -> bool {
        lsp().is_some_and(|lsp| lsp.cancel(request))
    }

    /// Asks for `request` to be completed through the runtime once every
    /// `start` and order started before has been ([`Lsp::flush`]).
    extern "C" fn flush(request: u64) {
        if let Some(lsp) = lsp() {
            lsp.flush(request);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_version_past_i32_and_a_position_past_u32_are_refused() {
        assert_eq!(version_of(1), Some(1));
        assert_eq!(version_of(2_147_483_647), Some(i32::MAX));
        assert_eq!(version_of(2_147_483_648), None);
        assert_eq!(
            position_of(0, 4),
            Some(Position {
                line: 0,
                character: 4
            })
        );
        assert_eq!(position_of(4_294_967_296, 0), None);
        assert_eq!(position_of(0, 4_294_967_296), None);
    }

    #[test]
    fn a_change_list_crosses_as_text_and_a_malformed_one_reads_as_none() {
        assert_eq!(
            change_list(b"whole\ttext=x"),
            Some(vec![Change::Whole("x".into())])
        );
        assert_eq!(change_list(b"whole"), None);
    }
}
