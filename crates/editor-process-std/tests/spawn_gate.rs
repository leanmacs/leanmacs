//! A child is never made while another spawn's pipe is not yet
//! close-on-exec: the spawn gate holds it back (`src/gate.rs`).
//!
//! The test stands where std's spawn stands on macOS between `pipe(2)` and
//! the `fcntl(2)` that sets each end close-on-exec: it holds the gate,
//! makes a pipe that is not close-on-exec, starts a spawn on another
//! thread, waits for that spawn to wait at the gate, and only then sets
//! the pipe's ends close-on-exec and lets the gate go. So the spawn would
//! make its child inside the window on every run, were it not held back;
//! the child must then hold no end of the pipe, which the test reads once
//! the child exists: the read end sees the pipe's end at once, with the
//! test's own write end closed.
//!
//! It is a test binary of its own, because the gate is the process's: a
//! spawn of another test would wait at it too. Its child runs in a
//! temporary directory the test makes and removes, and is killed and
//! reaped before the test returns. Seen to bite once by hand, on
//! 2026-11-29: with the gate taken out of `StdProcesses::spawn`, the
//! spawn never waits at it and the child holds the pipe's write end, so
//! both assertions fail.

use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
use std::sync::mpsc;
use std::thread;
use std::time::Duration;

use editor_wait::HangGuard;

use editor_process::{Child, Command, Input, Processes};
use editor_process_std::{StdProcesses, hold_spawns};

/// hang guard: the spawn the test starts waiting at the gate it holds,
/// which must come; only a hang reaches the bound.
const HELD_BACK: HangGuard = HangGuard::on(
    "the spawn the gate holds back waiting at it",
    Duration::from_secs(10),
);

/// hang guard: the held-back spawn's child, made once the gate is let go,
/// which must come; only a hang reaches the bound.
const MADE: HangGuard = HangGuard::on("the held-back spawn's child", Duration::from_secs(10));

/// A pipe made as std makes one on macOS before its `fcntl`: neither end
/// close-on-exec. Its read end, then its write end.
fn pipe_not_close_on_exec() -> (OwnedFd, OwnedFd) {
    let mut ends = [0; 2];
    // SAFETY: `pipe` is given a pointer to two ints, which it fills with
    // two new descriptors on success; each is then owned once.
    let made = unsafe { libc::pipe(ends.as_mut_ptr()) };
    assert_eq!(made, 0, "a pipe can be made");
    // SAFETY: both descriptors were just made by `pipe` and nothing else
    // owns them.
    unsafe { (OwnedFd::from_raw_fd(ends[0]), OwnedFd::from_raw_fd(ends[1])) }
}

/// Sets `fd` close-on-exec, as std's spawn does once its pipe is made.
fn set_close_on_exec(fd: &OwnedFd) {
    // SAFETY: `fcntl` with `F_SETFD` and an int argument on a descriptor
    // `fd` owns and keeps open for the call.
    let set = unsafe { libc::fcntl(fd.as_raw_fd(), libc::F_SETFD, libc::FD_CLOEXEC) };
    assert_ne!(set, -1, "the descriptor can be set close-on-exec");
}

/// Whether the pipe whose read end is `read` has ended: no write end is
/// open anywhere. Read once, without blocking: a write end still open, in
/// a child that inherited it, answers `EAGAIN`.
fn pipe_ended(read: &OwnedFd) -> bool {
    // SAFETY: `fcntl` on a descriptor `read` owns, with `F_SETFL` and an
    // int argument, then `read` into a one-byte buffer of this frame.
    unsafe {
        assert_ne!(
            libc::fcntl(read.as_raw_fd(), libc::F_SETFL, libc::O_NONBLOCK),
            -1,
            "the read end can be made non-blocking"
        );
        let mut byte = 0_u8;
        libc::read(read.as_raw_fd(), (&raw mut byte).cast(), 1) == 0
    }
}

#[test]
#[expect(
    clippy::disallowed_methods,
    reason = "the adapter's own test on a real child process"
)]
fn a_child_is_not_made_while_another_spawn_s_pipe_is_not_yet_close_on_exec() {
    let directory = tempfile::tempdir().expect("a temporary directory can be made");
    let held = hold_spawns();
    let (read, write) = pipe_not_close_on_exec();
    let (sender, made) = mpsc::channel();
    let path = directory.path().to_path_buf();
    let spawner = thread::spawn(move || {
        let command = Command::new("/bin/sleep", ["600"], &path);
        sender
            .send(StdProcesses::system().spawn(&command, Input::Closed))
            .ok();
    });
    // inferred-waits W98: stays (the gate's own test; the only spawn in
    // this binary is the one it holds back)
    let held_back = held.await_spawn_held_back(HELD_BACK);
    set_close_on_exec(&read);
    set_close_on_exec(&write);
    drop(held);
    let child = editor_wait::recv(&made, MADE)
        .expect("the spawn answers")
        .expect("the child starts");
    drop(write);
    let ended = pipe_ended(&read);
    child.kill();
    child.wait();
    spawner.join().expect("the spawning thread ends");
    assert!(
        ended,
        "the child holds the write end of the other spawn's pipe"
    );
    assert!(held_back, "the spawn did not wait at the gate");
}
