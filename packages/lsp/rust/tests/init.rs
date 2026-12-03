//! lsp's init and its table on the package wrapper's fake runtime
//! (`editor_package::fake::FakeRuntime`), as the core's load calls them:
//! the declaration says interface 2, the glue's `LSP_INTERFACE`; the init
//! answers the package's table, the same one twice, and registers
//! the service `lsp` once; an order to a session never started, started
//! through the table, completes at once through the runtime with that
//! service's id and the request's id, and its reply, taken once through the
//! table, is the text `reply.rs` defines, handed back through the table's
//! `free`, and so does a completion's and a resolve's; a `start` of a child the fake's source does not hold is refused
//! at its start, as a take-over of an unknown child is, and completes
//! nothing; a version or position past the protocol's, and a change list
//! that does not read, are refused at their start; and every buffer the
//! runtime lent is handed back. No `unsafe`: the wrapper's types make the
//! table's functions safe to call. The init's refusal of no runtime and of
//! one too small is the wrapper's (`editor-package`'s `tests/declare.rs`).
//!
//! An integration test of its own, and one test, because the library's
//! state is process-wide: once loaded, it stays loaded. What the table
//! answers before any init is `tests/not_loaded.rs`, a process of its own
//! that never loads it.

#![deny(unsafe_code)]

use std::ffi::c_void;
use std::ptr;

use editor_package::buffer::{Bytes, Lent, Out};
use editor_package::fake::FakeRuntime;
use editor_package::raw::INIT_LOADED;
use lsp_service::ffi::{PACKAGE, RawReply, editor_package_declaration, editor_package_init};

/// A place for a reply that owns nothing yet.
fn place() -> RawReply {
    RawReply {
        text: Lent::empty(),
    }
}

#[test]
fn lsp_s_init_on_the_fake_registers_once_and_its_table_answers_refuses_and_hands_back_through_the_runtime()
 {
    assert_eq!(
        editor_package_declaration.interface, 2,
        "the glue's LSP_INTERFACE"
    );
    let fake = FakeRuntime::new().leak();
    let table: *const c_void = ptr::from_ref(PACKAGE.table()).cast();

    assert_eq!(fake.init(editor_package_init), (INIT_LOADED, table));
    assert_eq!(fake.init(editor_package_init), (INIT_LOADED, table));
    let services = fake.services();
    assert_eq!(services.len(), 1, "registered once");
    let (name, lsp) = services[0].clone();
    assert_eq!(name, "lsp");
    let functions = PACKAGE.table().functions();

    // An order to a session never started completes at once, refused.
    let path = Bytes::of(b"/work/example/Main.lean");
    assert!((functions.save)(41, 99, path));
    assert_eq!(fake.next_completion(), Some((lsp, 41)));
    let mut reply = place();
    assert!((functions.take)(41, Out::of(&mut reply)));
    assert_eq!(
        reply.text.as_bytes(),
        b"refused\treason=the session 99 has ended"
    );
    (functions.free)(reply.text);
    assert!(!(functions.take)(41, Out::of(&mut place())), "taken once");
    assert!(!(functions.withdraw)(41));

    // So do a completion and a resolve.
    assert!((functions.complete)(46, 99, 5, path, 0, 17));
    assert_eq!(fake.next_completion(), Some((lsp, 46)));
    assert!((functions.resolve)(47, 99, 6, 5, 0));
    assert_eq!(fake.next_completion(), Some((lsp, 47)));
    for request in [46, 47] {
        let mut reply = place();
        assert!((functions.take)(request, Out::of(&mut reply)));
        assert_eq!(
            reply.text.as_bytes(),
            b"refused\treason=the session 99 has ended"
        );
        (functions.free)(reply.text);
    }

    assert!(
        !(functions.start)(42, 7, Bytes::of(b"/work/example"), Bytes::of(b"lean")),
        "no child 7 in the fake's source: the take-over is refused"
    );
    assert!(
        !(functions.open)(43, 99, path, 1 << 31, Bytes::of(b"")),
        "a version past i32"
    );
    assert!(
        !(functions.hover)(44, 99, path, 1 << 32, 0),
        "a line past u32"
    );
    assert!(
        !(functions.change)(45, 99, path, 2, Bytes::of(b"whole")),
        "a change list that does not read"
    );
    assert!(
        !(functions.complete)(48, 99, 5, path, 0, 1 << 32),
        "a completion's character past u32"
    );
    assert_eq!(
        fake.next_completion(),
        None,
        "a refused start completes nothing"
    );
    assert_eq!(fake.outstanding(), 0, "every lent buffer handed back");
}
