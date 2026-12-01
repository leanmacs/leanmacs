//! The gate every spawn of [`StdProcesses`](crate::StdProcesses) passes:
//! one spawn at a time in the process, and none while the gate is held
//! ([`hold_spawns`]).
//!
//! On macOS std makes a child's pipes with `pipe(2)` and then sets each
//! end close-on-exec with `fcntl(2)`: the system has no `pipe2`. A child
//! another thread makes between those two calls inherits both ends, and
//! one that lives on keeps the write end of the first child's output
//! open, so a run of the first reads its output to an end that does not
//! come until the second child exits. With every spawn behind the gate,
//! the pipes of one spawn are close-on-exec before any other spawn of the
//! adapter makes its child. Code that makes a descriptor that is not
//! close-on-exec at once, as std's spawn does, holds the gate while it
//! does ([`hold_spawns`]).
//!
//! Seen on 2026-11-29: contract-test's `runLibraryTakeIdCheck` occupies a
//! run's id with a `/bin/sleep 600` of the library's own, whose spawn on
//! the service's thread raced the job's next run, `sh -c 'exit 0'`, which
//! then read its output for as long as the sleep lived. The gate's test,
//! `tests/spawn_gate.rs`, forces that interleaving every run.

use std::sync::{Condvar, Mutex, MutexGuard, PoisonError};

use editor_wait::HangGuard;

/// What the gate holds.
struct State {
    /// Whether a spawn, or a holder of the gate, is inside it.
    held: bool,
    /// How many spawns wait in front of it.
    waiting: usize,
}

/// The process's gate.
struct Gate {
    /// What the gate holds, behind its lock.
    state: Mutex<State>,
    /// Told each time the gate is let go or a spawn starts to wait.
    changed: Condvar,
}

/// The one gate of the process.
static GATE: Gate = Gate {
    state: Mutex::new(State {
        held: false,
        waiting: 0,
    }),
    changed: Condvar::new(),
};

impl Gate {
    /// Locks what the gate holds. The lock is never held while other code
    /// runs, so a poisoned lock still guards a consistent value.
    fn state(&self) -> MutexGuard<'_, State> {
        self.state.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Waits until the gate is free, counted as waiting meanwhile, then
    /// holds it until the returned value is dropped.
    fn enter(&'static self) -> SpawnsHeld {
        let mut state = self.state();
        if state.held {
            state.waiting += 1;
            self.changed.notify_all();
            state = self
                .changed
                .wait_while(state, |state| state.held)
                .unwrap_or_else(PoisonError::into_inner);
            state.waiting -= 1;
        }
        state.held = true;
        SpawnsHeld { gate: self }
    }
}

/// The gate, held: no spawn of [`StdProcesses`](crate::StdProcesses)
/// makes a child until it is dropped.
///
/// The gate is not reentrant. While a `SpawnsHeld` is alive, the thread
/// holding it must not spawn through [`StdProcesses`](crate::StdProcesses)
/// or call [`hold_spawns`] again: either waits for this value to be
/// dropped, which it never is, so the thread waits forever.
#[must_use = "the gate is let go when this is dropped"]
pub struct SpawnsHeld {
    /// The gate it holds.
    gate: &'static Gate,
}

impl SpawnsHeld {
    /// Waits until a spawn waits in front of the gate, within `guard`, a
    /// hang guard: whether one does. A readout for tests: the gate's own
    /// test, `tests/spawn_gate.rs`, waits here for the spawn it holds
    /// back, and is the reason this is public; other code has no use for
    /// it.
    pub fn await_spawn_held_back(&self, guard: HangGuard) -> bool {
        let state = self.gate.state();
        let (state, waiting) =
            editor_wait::wait_while(&self.gate.changed, state, guard, |state| state.waiting == 0);
        drop(state);
        waiting
    }
}

impl Drop for SpawnsHeld {
    fn drop(&mut self) {
        self.gate.state().held = false;
        self.gate.changed.notify_all();
    }
}

impl std::fmt::Debug for SpawnsHeld {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        formatter.write_str("SpawnsHeld")
    }
}

/// Holds the gate: waits for a spawn inside it to make its child, then
/// keeps every other spawn of the process from making one until the value
/// is dropped.
///
/// The wait has no bound: it lasts as long as the spawn, or the other
/// holder, inside the gate keeps it. The gate is not reentrant: a thread
/// that already holds a [`SpawnsHeld`] and calls this again, or spawns
/// through [`StdProcesses`](crate::StdProcesses), waits for itself and
/// never wakes.
pub fn hold_spawns() -> SpawnsHeld {
    GATE.enter()
}
