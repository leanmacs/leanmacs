//! The contract of the window port: the rules every [`Platform`] keeps, as a
//! check that runs one.
//!
//! The rules:
//!
//! - **`Opened` comes first, with a name.** The first thing a run reports is
//!   [`Input::Opened`], and the platform's name in it is not empty.
//! - **Files to open come after `Opened`.** This is the rule above, read
//!   for [`Input::OpenFiles`]: a platform told of files before its window
//!   opened holds them, and one that reports them first breaks it
//!   ([`Violation::FirstInputNotOpened`]).
//! - **A close ends the run.** Once [`Platform::close`] has been called, from
//!   a thread other than the one in [`Platform::run`], the run returns `Ok`
//!   before it is next idle ([`Platform::wait_idle`]): one still running at
//!   that idle has not acted on the close
//!   ([`Violation::IdleAfterClose`]). The check asks the system for no quit, so its close
//!   comes with none pending; a close with one pending may end the process
//!   instead ([`Platform::close`]), which no check inside the process can
//!   see. [`ScriptedPlatform`](crate::ScriptedPlatform) models it, and the
//!   real adapter shows it in a process of its own.
//! - **Nothing is reported once the run has returned.**
//! - **A close with no run in progress is harmless**: before a run it does
//!   not end the run that follows, and after one it reports nothing.
//! - **A request with no run in progress is harmless**: one asked before a
//!   run is not reported first by the run that follows, and one asked after
//!   a run reports nothing. The check asks for a title, which is harmless
//!   on a real desktop, to keep running ([`Request::KeepRunning`]), with
//!   no quit pending, and for a menu bar with no menu in it
//!   ([`Request::Menu`]).
//! - **The drawer is told the window opened before anyone hears of it.**
//!   The first thing a run tells its [`Drawer`] is [`Canvas::Opened`], and it
//!   tells it before it reports its first input: whoever learns of the
//!   window from the report finds what draws in it already made.
//! - **The drawer is told the window is closing, once, last.** A run tells
//!   [`Canvas::Closing`] before it returns and tells nothing after it, so
//!   that whatever was made on the window is let go while the window is
//!   still there.
//! - **A platform that cannot open a window tells the drawer nothing.**
//! - **A window in fullscreen has no corners to keep clear of.** A
//!   [`Input::Resized`] that says fullscreen says a corner clearance of 0
//!   ([`Violation::CornerInFullscreen`]).
//! - **A window in fullscreen has no title bar over its content.** A
//!   [`Input::Resized`] that says fullscreen says a top inset of 0
//!   ([`Violation::TopInsetInFullscreen`]).
//!
//! What a window does with a request while it runs is the contract of
//! [`requests`], which needs no platform.
//!
//! A platform that cannot open a window does not pass: the contract is of a
//! window that opens.
//!
//! The check keeps which thing a platform told its drawer and never the
//! native window in it: the verdict is taken on another thread, and a
//! native window is the telling thread's.
//!
//! Whether a close made before the run is remembered is judged by the run's
//! idle ([`Platform::wait_idle`]), never by time. The check asks a platform
//! to close before its run, and once the run has reported its first input
//! it waits for the run's first idle: the run has acted on everything asked
//! of it and waits for more. A run that acts on that early close is never
//! idle, and returns with no close asked of it, however late:
//! [`Violation::ReturnedBeforeClose`]. Only once the run is idle, and has
//! not returned, does the check ask its own close. After that close it
//! waits for the run's idle again: a run that returns first passes however
//! long that takes, and one still running at that idle fails
//! ([`Violation::IdleAfterClose`]). Time is only a hang guard: [`SETTLE`],
//! or what [`Check::settling_for`] says, on the first idle, and the check's
//! bound on the run's opening and its return
//! ([`Violation::NeverIdle`], [`Violation::DidNotReturn`], each a hang).
//!
//! What the idle does not rule out: an ask the system makes later and by
//! itself, as AppKit's second `terminate:` may come after the run's idle
//! (`editor-platform-winit`'s `terminate.rs`); and a run that would return
//! by itself after its first idle, which passes if the check's close comes
//! first. Neither is the platform's doing a check inside the process can
//! tell apart from a close.
//!
//! There are two ways to run the check, and they judge the same things.
//! [`check`] runs the platform on a new thread and is for a platform that
//! may run on any thread, as the fake may. A real platform has to run on the
//! process's main thread, so its caller runs [`Check::run`] there and takes
//! the [`Check::verdict`] on another thread. Neither waits for a platform
//! without a bound: a run that never returns is a verdict, not a hang.
//!
//! The check keeps every resize the run reported, in order
//! ([`Check::resizes`]), for whoever ran it to say what the window said of
//! itself: `editor-platform-winit`'s example prints them, which is how a
//! real window's corner clearance and top inset are seen.
//!
//! The crate docs say where the real adapter is held to this.

pub mod requests;

use std::fmt;
use std::sync::{Arc, Condvar, Mutex, MutexGuard, PoisonError};
use std::thread;
use std::time::{Duration, Instant};

use editor_wait::{self as wait, HangGuard};

use crate::{
    CannotOpen, Canvas, Drawer, Input, Menu, Platform, Report, Request, Resize, WindowOptions,
};

/// A rule of the contract that a platform broke. It is `PartialEq` only, as
/// [`Input`] is.
#[derive(Debug, Clone, PartialEq)]
pub enum Violation {
    /// No window could be opened, for the reason given.
    CouldNotOpen(String),
    /// Nothing was reported within the bound of the run starting.
    NothingReported,
    /// The first input was this, and not [`Input::Opened`].
    FirstInputNotOpened(Input),
    /// The platform's name in [`Input::Opened`] was empty.
    EmptyName,
    /// The run returned `Ok` with no close asked of it while it ran: a
    /// close made before the run ended it, or it ended by itself.
    ReturnedBeforeClose,
    /// A hang: the run had not returned this long after it was asked to
    /// close, and was not idle either.
    DidNotReturn(Duration),
    /// The run was still running when it was idle after it was asked to
    /// close: it had not acted on the close.
    IdleAfterClose,
    /// A hang: the run was not idle within this long of its first input,
    /// so the check could not tell whether a close made before it was
    /// remembered.
    NeverIdle(Duration),
    /// This was reported after the run had returned.
    ReportedAfterReturn(Input),
    /// The first thing the drawer was told was this, by its variant's name,
    /// and not [`Canvas::Opened`].
    FirstToldNotOpened(&'static str),
    /// The first input was reported before the drawer had been told
    /// [`Canvas::Opened`].
    ReportedBeforeTold,
    /// The run returned without the drawer having been told
    /// [`Canvas::Closing`].
    ClosingNotTold,
    /// The drawer was told this, by its variant's name, after it had been
    /// told [`Canvas::Closing`], or after the run had returned.
    ToldAfterClosing(&'static str),
    /// No window could be opened, and the drawer had been told this, by its
    /// variant's name, all the same.
    ToldThoughItCouldNotOpen(&'static str),
    /// This resize said the window is in fullscreen and has a corner
    /// clearance other than 0.
    CornerInFullscreen(Resize),
    /// This resize said the window is in fullscreen and has a top inset
    /// other than 0.
    TopInsetInFullscreen(Resize),
}

impl fmt::Display for Violation {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::CouldNotOpen(reason) => write!(f, "no window could be opened: {reason}"),
            Self::NothingReported => f.write_str("the window reported nothing"),
            Self::FirstInputNotOpened(input) => {
                write!(f, "the first input was {input:?}, not `Opened`")
            }
            Self::EmptyName => f.write_str("the platform's name in `Opened` was empty"),
            Self::ReturnedBeforeClose => {
                f.write_str("the run returned before it was asked to close")
            }
            Self::DidNotReturn(bound) => {
                write!(
                    f,
                    "a hang: the run had not returned {bound:?} after the close"
                )
            }
            Self::IdleAfterClose => f.write_str("the run was idle after the close, still running"),
            Self::NeverIdle(bound) => {
                write!(
                    f,
                    "a hang: the run was not idle within {bound:?} of its first input"
                )
            }
            Self::ReportedAfterReturn(input) => {
                write!(f, "{input:?} was reported after the run had returned")
            }
            Self::FirstToldNotOpened(told) => {
                write!(f, "the drawer was first told `{told}`, not `Opened`")
            }
            Self::ReportedBeforeTold => {
                f.write_str("an input was reported before the drawer was told `Opened`")
            }
            Self::ClosingNotTold => {
                f.write_str("the run returned without telling the drawer `Closing`")
            }
            Self::ToldAfterClosing(told) => {
                write!(f, "the drawer was told `{told}` after `Closing`")
            }
            Self::ToldThoughItCouldNotOpen(told) => {
                write!(
                    f,
                    "no window could be opened, and the drawer was told `{told}`"
                )
            }
            Self::CornerInFullscreen(size) => {
                write!(
                    f,
                    "a resize in fullscreen said a corner clearance of {}",
                    size.corner_clearance
                )
            }
            Self::TopInsetInFullscreen(size) => {
                write!(
                    f,
                    "a resize in fullscreen said a top inset of {}",
                    size.top_inset
                )
            }
        }
    }
}

/// The name of what `canvas` tells, for a [`Violation`] to say.
fn name(canvas: &Canvas) -> &'static str {
    match canvas {
        Canvas::Opened { .. } => "Opened",
        Canvas::Resized(_) => "Resized",
        Canvas::Refresh(_) => "Refresh",
        Canvas::Damaged => "Damaged",
        Canvas::Hidden(_) => "Hidden",
        Canvas::Closing => "Closing",
    }
}

/// hang guard: the run's first idle after its first input
/// ([`Platform::wait_idle`]), which the check waits for before it asks its
/// close, unless [`Check::settling_for`] says another; only a run that never
/// idles reaches it, and the check then fails as a hang
/// ([`Violation::NeverIdle`]).
pub const SETTLE: HangGuard = HangGuard::on(
    "the run's first idle after its first input",
    Duration::from_secs(20),
);

/// The title the check asks for with no run in progress, before the run and
/// after it.
const STRAY_TITLE: &str = "editor: asked with no window running";

/// One run of a platform under the contract.
///
/// A clone is the same check: one thread runs it and another takes its
/// verdict.
#[derive(Clone)]
pub struct Check {
    /// How the window is opened.
    options: WindowOptions,
    /// How long the platform has to report [`Input::Opened`], and then to
    /// return once it is asked to close: a hang guard.
    bound: HangGuard,
    /// The hang guard on the run's first idle after its first input.
    settle: HangGuard,
    /// What the run has done so far.
    progress: Arc<Shared>,
}

/// A [`Progress`] that threads share and wait on.
#[derive(Default)]
struct Shared {
    /// What the run has done so far.
    progress: Mutex<Progress>,
    /// Signalled whenever the progress changes.
    changed: Condvar,
}

/// What a run under the check has done so far.
#[derive(Default)]
struct Progress {
    /// When the run began.
    started: Option<Instant>,
    /// The first input the run reported.
    first: Option<Input>,
    /// Every resize the run reported before it returned, in order.
    resizes: Vec<Resize>,
    /// When the run was asked to close, from the other thread. It is set
    /// only while the run has not returned.
    close_asked: Option<Instant>,
    /// Whether the run's first idle did not come within the settle guard,
    /// so the close was asked all the same.
    never_idle: bool,
    /// Whether the run was idle after the close, still running.
    idle_after_close: bool,
    /// When the run returned, and what it returned.
    returned: Option<(Instant, Result<(), CannotOpen>)>,
    /// The first input reported after the run had returned.
    late: Option<Input>,
    /// The first thing the drawer was told, by its variant's name.
    first_told: Option<&'static str>,
    /// Whether the first input was reported before the drawer had been told
    /// anything.
    reported_untold: bool,
    /// Whether the drawer was told [`Canvas::Closing`] before the run
    /// returned.
    closing_told: bool,
    /// The first thing the drawer was told after [`Canvas::Closing`] or
    /// after the run had returned, by its variant's name.
    told_late: Option<&'static str>,
    /// Whether everything the check does to the platform is done.
    finished: bool,
}

impl Shared {
    /// Locks the progress. The lock is never held while a platform runs, so
    /// a poisoned lock still guards consistent progress.
    fn progress(&self) -> MutexGuard<'_, Progress> {
        self.progress.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Changes the progress and wakes whoever waits on it.
    fn update(&self, change: impl FnOnce(&mut Progress)) {
        change(&mut self.progress());
        self.changed.notify_all();
    }

    /// Takes one input from the platform: the first of the run, a resize,
    /// or one that arrived after the run had returned. The other inputs
    /// between are the platform's own business.
    fn record(&self, input: Input) {
        self.update(|progress| {
            if progress.returned.is_some() {
                progress.late.get_or_insert(input);
                return;
            }
            if let Input::Resized(size) = input {
                progress.resizes.push(size);
            }
            if progress.first.is_none() {
                progress.first = Some(input);
                progress.reported_untold = progress.first_told.is_none();
            }
        });
    }

    /// Takes one thing the platform told the drawer: which thing it was,
    /// and never the native window in it, which is not this thread's to
    /// keep.
    fn tell(&self, canvas: &Canvas) {
        let told = name(canvas);
        let closing = matches!(canvas, Canvas::Closing);
        self.update(|progress| {
            if progress.returned.is_some() || progress.closing_told {
                progress.told_late.get_or_insert(told);
                return;
            }
            progress.first_told.get_or_insert(told);
            progress.closing_told = closing;
        });
    }

    /// Parks the calling thread until `ready` holds of the progress or
    /// `guard` has run out, and returns the progress, locked. `ready` is
    /// read at each change of the progress, which notifies it; `guard` is a
    /// hang guard.
    fn wait(
        &self,
        guard: HangGuard,
        ready: impl Fn(&Progress) -> bool,
    ) -> MutexGuard<'_, Progress> {
        wait::wait_while(&self.changed, self.progress(), guard, |progress| {
            !ready(progress)
        })
        .0
    }
}
#[expect(
    clippy::disallowed_methods,
    reason = "the window contract's own readings of the real clock: when the run started, was asked to close and returned, which its hang guards are taken from"
)]
impl Check {
    /// A check that opens the window as `options` say, and gives the
    /// platform `bound` to report [`Input::Opened`] and `bound` again to
    /// return once it is asked to close: a hang guard, which only a
    /// platform that hangs reaches. It guards the run's first idle by
    /// [`SETTLE`].
    pub fn new(options: WindowOptions, bound: HangGuard) -> Self {
        Self {
            options,
            bound,
            settle: SETTLE,
            progress: Arc::default(),
        }
    }

    /// The same check, with `settle` the hang guard on the run's first idle
    /// after its first input, in place of [`SETTLE`].
    #[must_use]
    pub fn settling_for(mut self, settle: HangGuard) -> Self {
        self.settle = settle;
        self
    }

    /// Runs `platform` on the calling thread, under the check: asks it to
    /// close before the run, from another thread once it has reported its
    /// first input and been idle, and again after the run; and after its
    /// own close waits, on that thread, for the run's return or its next
    /// idle. It returns when the platform's run does, which for a platform
    /// that ignores the close is never: take the [`verdict`](Self::verdict)
    /// on another thread.
    ///
    /// A platform that has reported nothing by the bound, or not been idle
    /// by the settle guard, is asked to close all the same, so that the
    /// run can end.
    pub fn run(&self, platform: &impl Platform) {
        // With no run in progress these must do nothing: were the close
        // remembered, the run below would end before the close that is
        // meant for it, which the wait for its idle below is there to see; were
        // the request, the run would report it before `Opened`. A title is
        // asked because it is harmless on a real desktop; keeping running
        // is asked because it answers a quit, and none is pending; a menu
        // bar with no menu in it, because it is the application's and
        // would outlive a window that remembered it.
        platform.close();
        platform.request(Request::Title(STRAY_TITLE.into()));
        platform.request(Request::KeepRunning);
        platform.request(Request::Menu(Menu::default()));

        self.progress
            .update(|progress| progress.started = Some(Instant::now()));
        let report: Report = {
            let progress = Arc::clone(&self.progress);
            Arc::new(move |input| progress.record(input))
        };
        let drawer: Drawer = {
            let progress = Arc::clone(&self.progress);
            Arc::new(move |canvas| progress.tell(&canvas))
        };
        thread::scope(|scope| {
            scope.spawn(|| {
                if self.ask_to_close(platform) {
                    platform.close();
                    // A run that acts on the close returns, and is never
                    // idle again: one idle now has not.
                    #[expect(
                        clippy::disallowed_methods,
                        reason = "the contract waits on the run's idle after its close, the readout it judges a return by"
                    )]
                    let idle = platform.wait_idle(self.bound);
                    if idle {
                        self.progress
                            .update(|progress| progress.idle_after_close = true);
                    }
                }
            });
            let result = platform.run(self.options, report, drawer);
            self.progress
                .update(|progress| progress.returned = Some((Instant::now(), result)));
        });

        // Anything these make the platform report is reported after its run.
        platform.close();
        platform.request(Request::Title(STRAY_TITLE.into()));
        platform.request(Request::KeepRunning);
        platform.request(Request::Menu(Menu::default()));
        self.progress.update(|progress| progress.finished = true);
    }

    /// Waits until the run is due its close, and records that it is asked
    /// for: once the run has reported its first input and been idle, or at
    /// the bound if it has reported nothing. A run that was not idle by the
    /// settle guard has returned, or is waited for to return under the
    /// bound; one that has not by then is asked to close all the same, its
    /// never being idle recorded. Returns whether the close is to be made;
    /// it is not when the run has returned already.
    fn ask_to_close(&self, platform: &impl Platform) -> bool {
        let returned = |progress: &Progress| progress.returned.is_some();
        let reported = self
            .progress
            .wait(self.bound, |progress| {
                progress.first.is_some() || returned(progress)
            })
            .first
            .is_some();
        #[expect(
            clippy::disallowed_methods,
            reason = "the contract waits on the run's first idle, the readout it judges a remembered close by"
        )]
        let idle = reported && platform.wait_idle(self.settle);
        // A run that was not idle returned, or ran out the settle guard: the
        // run's own return, which its thread records, tells them apart.
        // The lock is held from seeing that the run has not returned to
        // recording the close, so a close is recorded only of a run that
        // was still going.
        let mut progress = if idle || !reported {
            self.progress.progress()
        } else {
            self.progress.wait(self.bound, returned)
        };
        if returned(&progress) {
            return false;
        }
        progress.never_idle = reported && !idle;
        progress.close_asked = Some(Instant::now());
        drop(progress);
        self.progress.changed.notify_all();
        true
    }

    /// Every [`Input::Resized`] the run has reported so far, in order: none
    /// before it starts, and none it reported after it returned.
    pub fn resizes(&self) -> Vec<Resize> {
        self.progress.progress().resizes.clone()
    }

    /// What the check found. It waits for [`run`](Self::run) to start and
    /// then to finish, or for the run to be idle after the check's close
    /// with no return, which is [`Violation::IdleAfterClose`]. Its guards
    /// are hang guards: a run that has done neither by them is a
    /// [`Violation::NeverIdle`] if it was never idle, and a
    /// [`Violation::DidNotReturn`] otherwise.
    pub fn verdict(&self) -> Result<(), Violation> {
        // Each wait below is cut to the bound, so the loop looks again at how
        // long the platform still has.
        loop {
            let progress = self.progress.wait(self.bound, |progress| {
                progress.finished || (progress.idle_after_close && progress.returned.is_none())
            });
            if progress.finished || progress.returned.is_some() {
                return self.judge(&progress);
            }
            if progress.idle_after_close {
                return Err(Violation::IdleAfterClose);
            }
            // hang guard: the platform has the bound to report, then the
            // settle guard to be idle and the bound to return if it is not,
            // and then the bound once it has been asked to close; only a
            // hang reaches them, and the check then fails as a hang.
            let allowed_until = match (progress.close_asked, progress.started) {
                (Some(asked), _) => asked + self.bound.bound(),
                (None, Some(started)) => {
                    started
                        + self.bound.bound()
                        + self.settle.bound()
                        + self.bound.bound()
                        + self.bound.bound()
                }
                (None, None) => continue,
            };
            if Instant::now() >= allowed_until {
                return Err(self.hang(&progress));
            }
        }
    }

    /// The hang a run that has not returned by its guards is: never idle,
    /// or not returned after the close.
    fn hang(&self, progress: &Progress) -> Violation {
        if progress.never_idle {
            Violation::NeverIdle(self.settle.bound())
        } else {
            Violation::DidNotReturn(self.bound.bound())
        }
    }

    /// The rules, held against a run that has returned.
    fn judge(&self, progress: &Progress) -> Result<(), Violation> {
        let Some((_, result)) = &progress.returned else {
            return Err(self.hang(progress));
        };
        if let Err(cannot_open) = result {
            return Err(match progress.first_told {
                Some(told) => Violation::ToldThoughItCouldNotOpen(told),
                None => Violation::CouldNotOpen(cannot_open.reason.clone()),
            });
        }
        match &progress.first {
            None => return Err(Violation::NothingReported),
            Some(Input::Opened { platform }) if platform.is_empty() => {
                return Err(Violation::EmptyName);
            }
            Some(Input::Opened { .. }) => {}
            Some(other) => return Err(Violation::FirstInputNotOpened(other.clone())),
        }
        match progress.first_told {
            Some("Opened") => {}
            Some(other) => return Err(Violation::FirstToldNotOpened(other)),
            None => return Err(Violation::ReportedBeforeTold),
        }
        if progress.reported_untold {
            return Err(Violation::ReportedBeforeTold);
        }
        // A return is judged by order alone: after the check's close, and
        // before the run was idle again.
        if progress.close_asked.is_none() {
            return Err(Violation::ReturnedBeforeClose);
        }
        if progress.idle_after_close {
            return Err(Violation::IdleAfterClose);
        }
        if progress.never_idle {
            return Err(Violation::NeverIdle(self.settle.bound()));
        }
        if let Some(late) = &progress.late {
            return Err(Violation::ReportedAfterReturn(late.clone()));
        }
        if !progress.closing_told {
            return Err(Violation::ClosingNotTold);
        }
        if let Some(told) = progress.told_late {
            return Err(Violation::ToldAfterClosing(told));
        }
        if let Some(size) = progress
            .resizes
            .iter()
            .find(|size| size.fullscreen && size.corner_clearance != 0)
        {
            return Err(Violation::CornerInFullscreen(*size));
        }
        if let Some(size) = progress
            .resizes
            .iter()
            .find(|size| size.fullscreen && size.top_inset != 0)
        {
            return Err(Violation::TopInsetInFullscreen(*size));
        }
        Ok(())
    }
}

/// Runs `platform` under the contract on a new thread, opening the window as
/// `options` say, and returns what the check found.
///
/// `bound` is how long the platform has to report [`Input::Opened`], and
/// then to return once it is asked to close. A platform that never returns
/// fails at the bound, and the thread it was run on is left behind.
pub fn check<P>(platform: Arc<P>, options: WindowOptions, bound: HangGuard) -> Result<(), Violation>
where
    P: Platform + Send + 'static,
{
    let check = Check::new(options, bound);
    let runner = check.clone();
    thread::spawn(move || runner.run(&*platform));
    check.verdict()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{Resize, ScriptedPlatform};
    use editor_wait::Stopwatch;

    /// hang guard: the run's reports and its return once asked to close;
    /// only a hang reaches the bound, and the check then fails as a hang. No
    /// platform that keeps the contract comes near it: a check that holds
    /// returns long before it, and one that fails for another reason does
    /// not wait for it, but for one that reports nothing or is never idle,
    /// which the check waits out the bound for before it asks its close.
    const GENEROUS: HangGuard = HangGuard::on(
        "the run's reports and its return once asked to close",
        Duration::from_secs(5),
    );

    /// hang guard, run out on purpose: a platform that never returns, held
    /// for good; the check pins the hang. A bound short enough to wait out,
    /// for a platform that is expected to miss it.
    const SHORT: HangGuard =
        HangGuard::held("a platform that never returns", Duration::from_millis(50));

    /// Something a thread waits for and another opens, once.
    #[derive(Default)]
    struct Gate {
        /// Whether the gate is open.
        open: Mutex<bool>,
        /// Signalled when it opens.
        opened: Condvar,
    }

    impl Gate {
        /// Opens the gate, for good.
        fn open(&self) {
            *self.open.lock().unwrap_or_else(PoisonError::into_inner) = true;
            self.opened.notify_all();
        }

        /// Parks the calling thread until the gate is open, or `guard` has
        /// run out first; says whether it opened.
        fn wait_within(&self, guard: HangGuard) -> bool {
            let open = self.open.lock().unwrap_or_else(PoisonError::into_inner);
            *wait::wait_while(&self.opened, open, guard, |open| !*open).0
        }

        /// Parks the calling thread until the gate is open.
        fn wait(&self) {
            let mut open = self.open.lock().unwrap_or_else(PoisonError::into_inner);
            while !*open {
                open = self
                    .opened
                    .wait(open)
                    .unwrap_or_else(PoisonError::into_inner);
            }
        }
    }

    /// [`Input::Opened`] from a platform called `name`.
    fn opened(name: &str) -> Input {
        Input::Opened {
            platform: name.into(),
        }
    }

    /// What a platform that keeps the contract tells the drawer first: the
    /// window is open, with no native window.
    fn told_opened() -> Canvas {
        Canvas::Opened {
            window: None,
            size: ScriptedPlatform::SIZE,
            refresh_millihertz: None,
        }
    }

    /// What a platform does wrong in telling the drawer. In everything else
    /// it keeps the contract.
    #[derive(Clone, Copy)]
    enum Telling {
        /// It tells the drawer nothing at all.
        Nothing,
        /// It tells `Opened` only after it has reported `Opened`.
        OpenedAfterReporting,
        /// It tells that the window is damaged before it tells `Opened`.
        DamagedFirst,
        /// It never tells `Closing`.
        NoClosing,
        /// It tells that the window is damaged after `Closing`.
        DamagedAfterClosing,
        /// It tells `Closing` twice.
        ClosingTwice,
        /// It tells `Closing` only when it is asked to close after its run
        /// has returned.
        ClosingAfterReturn,
    }

    /// A platform that reports `Opened`, waits for a close asked during its
    /// run, and tells the drawer wrongly in one way.
    struct Tells {
        /// What it does wrong.
        how: Telling,
        /// The close the run waits for.
        closing: Closing,
        /// What the last run was given to tell with, once it has returned.
        kept: Mutex<Option<Drawer>>,
    }

    impl Tells {
        fn new(how: Telling) -> Arc<Self> {
            Arc::new(Self {
                how,
                closing: Closing::default(),
                kept: Mutex::new(None),
            })
        }
    }

    impl Platform for Tells {
        fn run(
            &self,
            _options: WindowOptions,
            report: Report,
            drawer: Drawer,
        ) -> Result<(), CannotOpen> {
            self.closing.begin();
            match self.how {
                Telling::Nothing => report(opened("tells")),
                Telling::OpenedAfterReporting => {
                    report(opened("tells"));
                    drawer(told_opened());
                }
                Telling::DamagedFirst => {
                    drawer(Canvas::Damaged);
                    drawer(told_opened());
                    report(opened("tells"));
                }
                _ => {
                    drawer(told_opened());
                    report(opened("tells"));
                }
            }
            self.closing.wait();
            match self.how {
                Telling::Nothing | Telling::NoClosing => {}
                Telling::DamagedAfterClosing => {
                    drawer(Canvas::Closing);
                    drawer(Canvas::Damaged);
                }
                Telling::ClosingTwice => {
                    drawer(Canvas::Closing);
                    drawer(Canvas::Closing);
                }
                Telling::ClosingAfterReturn => {
                    *self.kept.lock().unwrap_or_else(PoisonError::into_inner) = Some(drawer);
                }
                _ => drawer(Canvas::Closing),
            }
            Ok(())
        }

        fn close(&self) {
            self.closing.ask();
            let kept = self.kept.lock().unwrap_or_else(PoisonError::into_inner);
            if let Some(drawer) = kept.as_ref() {
                drawer(Canvas::Closing);
            }
        }

        fn request(&self, _: Request) {}

        fn wait_idle(&self, guard: HangGuard) -> bool {
            self.closing.wait_idle(guard)
        }
    }

    /// A platform that tells the drawer its window is open and then cannot
    /// open one.
    struct FailsHavingTold;

    impl Platform for FailsHavingTold {
        fn run(
            &self,
            _options: WindowOptions,
            _report: Report,
            drawer: Drawer,
        ) -> Result<(), CannotOpen> {
            drawer(told_opened());
            Err(CannotOpen {
                reason: "no display".into(),
            })
        }

        fn close(&self) {}

        fn request(&self, _: Request) {}

        fn wait_idle(&self, _: HangGuard) -> bool {
            false
        }
    }

    #[test]
    fn a_platform_that_reports_before_it_tells_the_drawer_it_opened_is_refused() {
        for how in [Telling::Nothing, Telling::OpenedAfterReporting] {
            assert_eq!(
                check(Tells::new(how), WindowOptions::default(), GENEROUS),
                Err(Violation::ReportedBeforeTold)
            );
        }
    }

    #[test]
    fn a_platform_that_tells_the_drawer_something_before_it_opened_is_refused() {
        assert_eq!(
            check(
                Tells::new(Telling::DamagedFirst),
                WindowOptions::default(),
                GENEROUS
            ),
            Err(Violation::FirstToldNotOpened("Damaged"))
        );
    }

    #[test]
    fn a_platform_that_returns_without_telling_the_drawer_it_is_closing_is_refused() {
        for how in [Telling::NoClosing, Telling::ClosingAfterReturn] {
            assert_eq!(
                check(Tells::new(how), WindowOptions::default(), GENEROUS),
                Err(Violation::ClosingNotTold)
            );
        }
    }

    #[test]
    fn a_platform_that_tells_the_drawer_anything_after_closing_is_refused() {
        assert_eq!(
            check(
                Tells::new(Telling::DamagedAfterClosing),
                WindowOptions::default(),
                GENEROUS
            ),
            Err(Violation::ToldAfterClosing("Damaged"))
        );
        assert_eq!(
            check(
                Tells::new(Telling::ClosingTwice),
                WindowOptions::default(),
                GENEROUS
            ),
            Err(Violation::ToldAfterClosing("Closing"))
        );
    }

    #[test]
    fn a_platform_that_cannot_open_and_told_the_drawer_all_the_same_is_refused() {
        assert_eq!(
            check(
                Arc::new(FailsHavingTold),
                WindowOptions::default(),
                GENEROUS
            ),
            Err(Violation::ToldThoughItCouldNotOpen("Opened"))
        );
    }

    #[test]
    fn each_thing_a_window_tells_has_its_name() {
        let size = ScriptedPlatform::SIZE;
        for (canvas, named) in [
            (told_opened(), "Opened"),
            (Canvas::Resized(size), "Resized"),
            (Canvas::Refresh(Some(60_000)), "Refresh"),
            (Canvas::Damaged, "Damaged"),
            (Canvas::Hidden(true), "Hidden"),
            (Canvas::Closing, "Closing"),
        ] {
            assert_eq!(name(&canvas), named);
        }
    }

    /// The close a run waits for, which only a close asked while the run is
    /// in progress is: one asked before the run, or after it, is forgotten.
    /// The run is idle while it waits for it with none asked
    /// ([`wait_idle`](Self::wait_idle)): the shared state of the test
    /// platforms that keep the contract's idle.
    #[derive(Default)]
    struct Closing {
        /// Whether a run is in progress, whether it has been asked to
        /// close, and whether it waits.
        run: Mutex<InProgress>,
        /// Signalled at each change of the run: a close asked, the run's
        /// wait begun, and its end.
        changed: Condvar,
    }

    /// What [`Closing::run`] guards.
    #[derive(Default)]
    struct InProgress {
        /// Whether a run is in progress.
        running: bool,
        /// Whether that run has been asked to close.
        asked: bool,
        /// Whether that run waits for its close.
        waiting: bool,
        /// How many runs have ended.
        ended: u64,
    }

    impl Closing {
        fn run(&self) -> MutexGuard<'_, InProgress> {
            self.run.lock().unwrap_or_else(PoisonError::into_inner)
        }

        /// A run begins, with no close asked of it.
        fn begin(&self) {
            let mut run = self.run();
            run.running = true;
            run.asked = false;
            run.waiting = false;
        }

        /// Whether a run is in progress.
        fn running(&self) -> bool {
            self.run().running
        }

        /// Whether the run in progress has been asked to close.
        fn asked(&self) -> bool {
            self.run().asked
        }

        /// Asks the run in progress to close, if there is one.
        fn ask(&self) {
            let mut run = self.run();
            if run.running {
                run.asked = true;
                self.changed.notify_all();
            }
        }

        /// Parks the calling thread until the run that began has been asked
        /// to close, and ends that run. It is idle while it waits.
        fn wait(&self) {
            let mut run = self.run();
            run.waiting = true;
            self.changed.notify_all();
            while !run.asked {
                run = self
                    .changed
                    .wait(run)
                    .unwrap_or_else(PoisonError::into_inner);
            }
            run.running = false;
            run.waiting = false;
            run.ended += 1;
            self.changed.notify_all();
        }

        /// The run in progress waits for its close with none asked: what
        /// [`Platform::wait_idle`] says of the platforms built on this.
        /// False at once with no run in progress, and once that run ends.
        fn wait_idle(&self, guard: HangGuard) -> bool {
            let run = self.run();
            if !run.running {
                return false;
            }
            let began = run.ended;
            let idle = |run: &InProgress| run.ended == began && run.waiting && !run.asked;
            let (run, _) = wait::wait_while(&self.changed, run, guard, |run| {
                !(idle(run) || run.ended != began)
            });
            idle(&run)
        }

        /// Parks the calling thread until the run in progress has ended, or
        /// `guard` has run out first. Returns at once with no run in
        /// progress.
        fn wait_end(&self, guard: HangGuard) {
            let run = self.run();
            if !run.running {
                return;
            }
            let began = run.ended;
            let _ = wait::wait_while(&self.changed, run, guard, |run| run.ended == began);
        }
    }

    /// A platform that reports `inputs` and then waits for a close asked
    /// during its run: the shape of a platform that keeps the contract, for
    /// the broken ones below to differ from in one thing each.
    struct Reports {
        /// What a run reports, in order.
        inputs: Vec<Input>,
        /// The close the run waits for.
        closing: Closing,
    }

    impl Reports {
        fn new(inputs: Vec<Input>) -> Arc<Self> {
            Arc::new(Self {
                inputs,
                closing: Closing::default(),
            })
        }
    }

    impl Platform for Reports {
        fn run(
            &self,
            _options: WindowOptions,
            report: Report,
            drawer: Drawer,
        ) -> Result<(), CannotOpen> {
            self.closing.begin();
            drawer(told_opened());
            for input in &self.inputs {
                report(input.clone());
            }
            self.closing.wait();
            drawer(Canvas::Closing);
            Ok(())
        }

        fn close(&self) {
            self.closing.ask();
        }

        fn request(&self, _: Request) {}

        fn wait_idle(&self, guard: HangGuard) -> bool {
            self.closing.wait_idle(guard)
        }
    }

    /// A platform that reports `Opened` and ignores every close. Its run
    /// returns only when the test releases it, so no thread outlives the
    /// test.
    #[derive(Default)]
    struct Deaf {
        /// Opened by the test when it is done.
        released: Gate,
        /// Whether its run has reported and waits: idle, whatever it is
        /// asked.
        idle: Mutex<bool>,
        /// Signalled when `idle` changes.
        changed: Condvar,
    }

    impl Deaf {
        /// Says whether the run is idle, and wakes the waits.
        fn idle(&self, idle: bool) {
            *self.idle.lock().unwrap_or_else(PoisonError::into_inner) = idle;
            self.changed.notify_all();
        }
    }

    impl Platform for Deaf {
        fn run(
            &self,
            _options: WindowOptions,
            report: Report,
            drawer: Drawer,
        ) -> Result<(), CannotOpen> {
            drawer(told_opened());
            report(opened("deaf"));
            self.idle(true);
            self.released.wait();
            self.idle(false);
            drawer(Canvas::Closing);
            Ok(())
        }

        fn close(&self) {}

        fn request(&self, _: Request) {}

        fn wait_idle(&self, guard: HangGuard) -> bool {
            let idle = self.idle.lock().unwrap_or_else(PoisonError::into_inner);
            *wait::wait_while(&self.changed, idle, guard, |idle| !*idle).0
        }
    }

    /// A platform that keeps what it was given to report with, and reports
    /// through it when it is asked to close after its run has returned.
    #[derive(Default)]
    struct Lingering {
        /// The close the run waits for.
        closing: Closing,
        /// What the last run was given to report with, once it has returned.
        kept: Mutex<Option<Report>>,
    }

    impl Platform for Lingering {
        fn run(
            &self,
            _options: WindowOptions,
            report: Report,
            drawer: Drawer,
        ) -> Result<(), CannotOpen> {
            self.closing.begin();
            drawer(told_opened());
            report(opened("lingering"));
            self.closing.wait();
            drawer(Canvas::Closing);
            *self.kept.lock().unwrap_or_else(PoisonError::into_inner) = Some(report);
            Ok(())
        }

        fn close(&self) {
            self.closing.ask();
            let kept = self.kept.lock().unwrap_or_else(PoisonError::into_inner);
            if let Some(report) = kept.as_ref() {
                report(Input::Focus(false));
            }
        }

        fn request(&self, _: Request) {}

        fn wait_idle(&self, guard: HangGuard) -> bool {
            self.closing.wait_idle(guard)
        }
    }

    /// A platform that remembers a close made before its run: the run
    /// reports `Opened` and returns, with no close asked of it, as an event
    /// loop does that finds a stale close in its queue.
    #[derive(Default)]
    struct Remembers {
        /// Opened by any close, for good, whether a run is in progress or
        /// not.
        closed: Gate,
    }

    impl Platform for Remembers {
        fn run(
            &self,
            _options: WindowOptions,
            report: Report,
            drawer: Drawer,
        ) -> Result<(), CannotOpen> {
            drawer(told_opened());
            report(opened("remembers"));
            self.closed.wait();
            drawer(Canvas::Closing);
            Ok(())
        }

        fn close(&self) {
            self.closed.open();
        }

        fn request(&self, _: Request) {}

        /// It acts on the close it remembers, so it is never idle: it says
        /// no once that close is there to act on.
        fn wait_idle(&self, _: HangGuard) -> bool {
            self.closed.wait();
            false
        }
    }

    #[test]
    fn a_platform_that_remembers_a_close_made_before_its_run_is_refused() {
        let platform = Arc::new(Remembers::default());
        let check = Check::new(WindowOptions::default(), GENEROUS);

        let runner = check.clone();
        thread::spawn(move || runner.run(&*platform));

        assert_eq!(check.verdict(), Err(Violation::ReturnedBeforeClose));
    }

    /// A platform that remembers a close made before its run, as
    /// [`Remembers`] does, and acts on it however late: its run reports
    /// `Opened` and holds its return at a gate, which opens at the first
    /// wait for its idle or at a close asked during its run, whichever comes
    /// first; then the run returns.
    #[derive(Default)]
    struct RemembersSlowly {
        /// The run's return, held until it opens.
        gate: Gate,
        /// The run in progress, which waits on `gate` rather than on its
        /// close.
        closing: Closing,
    }

    impl Platform for RemembersSlowly {
        fn run(
            &self,
            _options: WindowOptions,
            report: Report,
            drawer: Drawer,
        ) -> Result<(), CannotOpen> {
            self.closing.begin();
            drawer(told_opened());
            report(opened("remembers slowly"));
            self.gate.wait();
            self.closing.ask();
            self.closing.wait();
            drawer(Canvas::Closing);
            Ok(())
        }

        fn close(&self) {
            if self.closing.running() {
                self.gate.open();
            }
        }

        fn request(&self, _: Request) {}

        /// It acts on the close it remembers, so it is never idle: the gate
        /// opens, and the wait says no once the run has returned.
        fn wait_idle(&self, guard: HangGuard) -> bool {
            self.gate.open();
            self.closing.wait_idle(guard)
        }
    }

    #[test]
    fn a_platform_that_acts_on_a_close_made_before_its_run_is_refused_however_late_it_returns() {
        assert_eq!(
            check(
                Arc::new(RemembersSlowly::default()),
                WindowOptions::default(),
                GENEROUS
            ),
            Err(Violation::ReturnedBeforeClose)
        );
    }

    /// A platform that keeps the contract slowly: once asked to close, its
    /// run holds its return until a wait for its idle is begun after the
    /// close, which then says no as the run returns.
    #[derive(Default)]
    struct SlowToClose {
        /// The close the run waits for.
        closing: Closing,
        /// The run's return after the close, held until it opens.
        gate: Gate,
    }

    impl Platform for SlowToClose {
        fn run(
            &self,
            _options: WindowOptions,
            report: Report,
            drawer: Drawer,
        ) -> Result<(), CannotOpen> {
            self.closing.begin();
            drawer(told_opened());
            report(opened("slow to close"));
            self.closing.wait();
            self.gate.wait();
            drawer(Canvas::Closing);
            Ok(())
        }

        fn close(&self) {
            self.closing.ask();
        }

        fn request(&self, _: Request) {}

        fn wait_idle(&self, guard: HangGuard) -> bool {
            if self.closing.asked() {
                self.gate.open();
            }
            self.closing.wait_idle(guard)
        }
    }

    #[test]
    fn a_platform_that_returns_after_the_close_before_it_is_idle_passes_however_long_it_takes() {
        assert_eq!(
            check(
                Arc::new(SlowToClose::default()),
                WindowOptions::default(),
                GENEROUS
            ),
            Ok(())
        );
    }

    /// A platform that reports `Opened` and is never idle, whatever it is
    /// asked: its run is busy until the test releases it, so no thread
    /// outlives the test.
    #[derive(Default)]
    struct Busy {
        /// Opened by the test when it is done.
        released: Gate,
    }

    impl Platform for Busy {
        fn run(
            &self,
            _options: WindowOptions,
            report: Report,
            drawer: Drawer,
        ) -> Result<(), CannotOpen> {
            drawer(told_opened());
            report(opened("busy"));
            self.released.wait();
            drawer(Canvas::Closing);
            Ok(())
        }

        fn close(&self) {}

        fn request(&self, _: Request) {}

        /// Never idle: the guard runs out, or the run is released.
        fn wait_idle(&self, guard: HangGuard) -> bool {
            let _ = self.released.wait_within(guard);
            false
        }
    }

    #[test]
    fn a_platform_that_never_returns_or_idles_is_refused_at_its_guard() {
        let platform = Arc::new(Busy::default());
        let check = Check::new(WindowOptions::default(), SHORT).settling_for(SHORT);
        let began = Stopwatch::start("the platform's guards");

        let runner = check.clone();
        {
            let platform = Arc::clone(&platform);
            thread::spawn(move || runner.run(&*platform));
        }
        let verdict = check.verdict();

        // real time under test: the platform has its whole guard, a lower
        // bound that load only makes surer.
        let took = began.elapsed();
        platform.released.open();
        assert_eq!(verdict, Err(Violation::NeverIdle(SHORT.bound())));
        assert!(
            took >= SHORT.bound(),
            "the platform had its whole guard: {took:?}"
        );
        // hang guard, run out on purpose: the `Busy` platform never idles
        // or returns, so the check ends at its guards; the check pins the
        // hang.
        assert!(
            took < GENEROUS.bound(),
            "the check ended at its guards: {took:?}"
        );
    }

    /// A platform that remembers a request made with no run in progress,
    /// and reports it, as a resize, first when its next run begins: as an
    /// adapter would whose channel outlives its window.
    #[derive(Default)]
    struct RemembersRequests {
        /// The close the run waits for.
        closing: Closing,
        /// The requests asked so far, whether a run was in progress or not.
        remembered: Mutex<Vec<Request>>,
    }

    impl Platform for RemembersRequests {
        fn run(
            &self,
            _options: WindowOptions,
            report: Report,
            drawer: Drawer,
        ) -> Result<(), CannotOpen> {
            self.closing.begin();
            drawer(told_opened());
            let remembered = std::mem::take(
                &mut *self
                    .remembered
                    .lock()
                    .unwrap_or_else(PoisonError::into_inner),
            );
            if !remembered.is_empty() {
                report(Input::Resized(ScriptedPlatform::SIZE));
            }
            report(opened("remembers requests"));
            self.closing.wait();
            drawer(Canvas::Closing);
            Ok(())
        }

        fn close(&self) {
            self.closing.ask();
        }

        fn request(&self, request: Request) {
            self.remembered
                .lock()
                .unwrap_or_else(PoisonError::into_inner)
                .push(request);
        }

        fn wait_idle(&self, guard: HangGuard) -> bool {
            self.closing.wait_idle(guard)
        }
    }

    #[test]
    fn a_platform_that_remembers_a_request_made_before_its_run_is_refused() {
        assert_eq!(
            check(
                Arc::new(RemembersRequests::default()),
                WindowOptions::default(),
                GENEROUS
            ),
            Err(Violation::FirstInputNotOpened(Input::Resized(
                ScriptedPlatform::SIZE
            )))
        );
    }

    /// A platform that remembers only a [`Request::KeepRunning`] made with
    /// no run in progress, as an adapter would whose pending quit outlives
    /// its window, and reports it as [`RemembersRequests`] does.
    #[derive(Default)]
    struct RemembersKeepRunning(RemembersRequests);

    impl Platform for RemembersKeepRunning {
        fn run(
            &self,
            options: WindowOptions,
            report: Report,
            drawer: Drawer,
        ) -> Result<(), CannotOpen> {
            self.0.run(options, report, drawer)
        }

        fn close(&self) {
            self.0.close();
        }

        fn request(&self, request: Request) {
            if request == Request::KeepRunning {
                self.0.request(request);
            }
        }

        fn wait_idle(&self, guard: HangGuard) -> bool {
            self.0.closing.wait_idle(guard)
        }
    }

    #[test]
    fn a_platform_that_remembers_a_keep_running_asked_before_its_run_is_refused() {
        assert_eq!(
            check(
                Arc::new(RemembersKeepRunning::default()),
                WindowOptions::default(),
                GENEROUS
            ),
            Err(Violation::FirstInputNotOpened(Input::Resized(
                ScriptedPlatform::SIZE
            )))
        );
    }

    /// A platform that remembers only a [`Request::Menu`] made with no run
    /// in progress, as an adapter would whose menu bar outlives its window,
    /// and reports it as [`RemembersRequests`] does.
    #[derive(Default)]
    struct RemembersMenus(RemembersRequests);

    impl Platform for RemembersMenus {
        fn run(
            &self,
            options: WindowOptions,
            report: Report,
            drawer: Drawer,
        ) -> Result<(), CannotOpen> {
            self.0.run(options, report, drawer)
        }

        fn close(&self) {
            self.0.close();
        }

        fn request(&self, request: Request) {
            if matches!(request, Request::Menu(_)) {
                self.0.request(request);
            }
        }

        fn wait_idle(&self, guard: HangGuard) -> bool {
            self.0.closing.wait_idle(guard)
        }
    }

    #[test]
    fn a_platform_that_remembers_a_menu_asked_before_its_run_is_refused() {
        assert_eq!(
            check(
                Arc::new(RemembersMenus::default()),
                WindowOptions::default(),
                GENEROUS
            ),
            Err(Violation::FirstInputNotOpened(Input::Resized(
                ScriptedPlatform::SIZE
            )))
        );
    }

    #[test]
    fn the_contract_holds_of_the_scripted_platform_with_composition_allowed_and_not() {
        for composition in [true, false] {
            let platform = Arc::new(ScriptedPlatform::sample());

            let verdict = check(
                Arc::clone(&platform),
                WindowOptions {
                    composition,
                    ..WindowOptions::default()
                },
                GENEROUS,
            );

            assert_eq!(verdict, Ok(()));
            assert_eq!(
                platform.runs(),
                [WindowOptions {
                    composition,
                    ..WindowOptions::default()
                }]
            );
        }
    }

    #[test]
    fn the_contract_holds_of_a_platform_that_reports_only_that_it_opened() {
        let platform = Arc::new(ScriptedPlatform::new(Vec::new()));

        assert_eq!(check(platform, WindowOptions::default(), GENEROUS), Ok(()));
    }

    #[test]
    fn a_platform_that_cannot_open_a_window_is_refused_with_its_reason() {
        let platform = Arc::new(ScriptedPlatform::failing("no display"));

        assert_eq!(
            check(platform, WindowOptions::default(), GENEROUS),
            Err(Violation::CouldNotOpen("no display".into()))
        );
    }

    #[test]
    fn a_platform_that_reports_an_input_before_opened_is_refused() {
        let platform = Reports::new(vec![Input::Focus(true), opened("early")]);

        assert_eq!(
            check(platform, WindowOptions::default(), GENEROUS),
            Err(Violation::FirstInputNotOpened(Input::Focus(true)))
        );
    }

    #[test]
    fn a_platform_that_reports_files_to_open_before_opened_is_refused() {
        // As an adapter would that reported the files of a cold start as
        // they arrived, before its window had opened.
        let files = Input::OpenFiles(vec!["/Users/me/notes.txt".into()]);
        let platform = Reports::new(vec![files.clone(), opened("eager")]);

        assert_eq!(
            check(platform, WindowOptions::default(), GENEROUS),
            Err(Violation::FirstInputNotOpened(files))
        );
    }

    #[test]
    fn a_platform_whose_resize_in_fullscreen_says_a_corner_clearance_is_refused() {
        // A window in fullscreen has no rounded corners to keep clear of.
        let cornered = Resize {
            fullscreen: true,
            corner_clearance: 5,
            ..ScriptedPlatform::SIZE
        };
        let platform = Reports::new(vec![opened("cornered"), Input::Resized(cornered)]);

        assert_eq!(
            check(platform, WindowOptions::default(), GENEROUS),
            Err(Violation::CornerInFullscreen(cornered))
        );
    }

    #[test]
    fn a_platform_whose_windowed_resize_says_a_corner_clearance_keeps_the_contract() {
        let windowed = Resize {
            corner_clearance: 14,
            ..ScriptedPlatform::SIZE
        };
        let square = Resize {
            fullscreen: true,
            ..ScriptedPlatform::SIZE
        };
        let platform = Reports::new(vec![
            opened("cornered"),
            Input::Resized(windowed),
            Input::Resized(square),
        ]);

        assert_eq!(check(platform, WindowOptions::default(), GENEROUS), Ok(()));
    }

    #[test]
    fn a_platform_whose_resize_in_fullscreen_says_a_top_inset_is_refused() {
        // A window in fullscreen has no title bar over its content.
        let covered = Resize {
            fullscreen: true,
            top_inset: 28,
            ..ScriptedPlatform::SIZE
        };
        let platform = Reports::new(vec![opened("covered"), Input::Resized(covered)]);

        assert_eq!(
            check(platform, WindowOptions::default(), GENEROUS),
            Err(Violation::TopInsetInFullscreen(covered))
        );
    }

    #[test]
    fn a_platform_whose_windowed_resize_says_a_top_inset_keeps_the_contract() {
        let windowed = Resize {
            top_inset: 28,
            ..ScriptedPlatform::SIZE
        };
        let fullscreen = Resize {
            fullscreen: true,
            ..ScriptedPlatform::SIZE
        };
        let platform = Reports::new(vec![
            opened("covered"),
            Input::Resized(windowed),
            Input::Resized(fullscreen),
        ]);

        assert_eq!(check(platform, WindowOptions::default(), GENEROUS), Ok(()));
    }

    #[test]
    fn a_check_keeps_every_resize_the_run_reported_in_order() {
        let first = Resize {
            corner_clearance: 14,
            ..ScriptedPlatform::SIZE
        };
        let second = Resize {
            width: 1440,
            height: 900,
            ..first
        };
        let platform = ScriptedPlatform::new(vec![
            Input::Resized(first),
            Input::Focus(true),
            Input::Resized(second),
        ]);
        let check = Check::new(WindowOptions::default(), GENEROUS);
        assert_eq!(check.resizes(), [], "nothing before the run");

        let verdict = std::thread::scope(|scope| {
            let judge = scope.spawn(|| check.verdict());
            check.run(&platform);
            judge.join().expect("the verdict is given")
        });

        assert_eq!(verdict, Ok(()));
        assert_eq!(check.resizes(), [first, second]);
    }

    #[test]
    fn a_platform_whose_opened_has_an_empty_name_is_refused() {
        let platform = Reports::new(vec![opened("")]);

        assert_eq!(
            check(platform, WindowOptions::default(), GENEROUS),
            Err(Violation::EmptyName)
        );
    }

    #[test]
    fn a_platform_still_running_at_its_idle_after_the_close_is_refused_at_that_idle() {
        // It ignores the close and is idle: refused at that idle, with no
        // time measured.
        let platform = Arc::new(Deaf::default());

        let verdict = check(Arc::clone(&platform), WindowOptions::default(), GENEROUS);

        platform.released.open();
        assert_eq!(verdict, Err(Violation::IdleAfterClose));
    }

    /// What [`DeafOnceAsked::run`] guards.
    #[derive(Default)]
    struct Deafness {
        /// Whether a run is in progress.
        running: bool,
        /// Whether that run has reported `Opened`, and is idle unless asked
        /// to close.
        reported: bool,
        /// Whether that run has been asked to close.
        asked: bool,
    }

    /// A platform that reports `Opened` and is idle until it is asked to
    /// close during its run; then it ignores the close and is never idle
    /// again. Its run returns only when the test releases it, so no thread
    /// outlives the test.
    #[derive(Default)]
    struct DeafOnceAsked {
        /// Opened by the test when it is done.
        released: Gate,
        /// Whether a run is in progress, has reported and has been asked to
        /// close.
        run: Mutex<Deafness>,
        /// Signalled when `run` changes.
        changed: Condvar,
    }

    impl DeafOnceAsked {
        fn run(&self) -> MutexGuard<'_, Deafness> {
            self.run.lock().unwrap_or_else(PoisonError::into_inner)
        }

        /// Changes the run, and wakes the waits.
        fn update(&self, change: impl FnOnce(&mut Deafness)) {
            change(&mut self.run());
            self.changed.notify_all();
        }
    }

    impl Platform for DeafOnceAsked {
        fn run(
            &self,
            _options: WindowOptions,
            report: Report,
            drawer: Drawer,
        ) -> Result<(), CannotOpen> {
            self.update(|run| run.running = true);
            drawer(told_opened());
            report(opened("deaf once asked"));
            self.update(|run| run.reported = true);
            self.released.wait();
            self.update(|run| run.running = false);
            drawer(Canvas::Closing);
            Ok(())
        }

        /// A close asked during the run is ignored, and the run is never
        /// idle again; one with no run in progress does nothing.
        fn close(&self) {
            self.update(|run| run.asked |= run.running);
        }

        fn request(&self, _: Request) {}

        /// Idle once the run has reported, until it is asked to close; after
        /// that, never: the wait is held on the release until the guard.
        fn wait_idle(&self, guard: HangGuard) -> bool {
            let run = self.run();
            let (run, _) = wait::wait_while(&self.changed, run, guard, |run| {
                !(run.reported || run.asked)
            });
            if run.reported && !run.asked {
                return true;
            }
            drop(run);
            let _ = self.released.wait_within(guard);
            false
        }
    }

    #[test]
    fn a_platform_that_ignores_a_close_and_never_idles_again_is_refused_at_the_bound_and_the_check_does_not_hang()
     {
        let platform = Arc::new(DeafOnceAsked::default());
        let began = Stopwatch::start("the platform's whole bound");

        let verdict = check(Arc::clone(&platform), WindowOptions::default(), SHORT);

        // real time under test: the platform has its whole bound, a lower
        // bound that load only makes surer.
        let took = began.elapsed();
        platform.released.open();
        assert_eq!(verdict, Err(Violation::DidNotReturn(SHORT.bound())));
        assert!(
            took >= SHORT.bound(),
            "the platform had its whole bound: {took:?}"
        );
        // hang guard, run out on purpose: the `DeafOnceAsked` platform never
        // returns or idles once asked to close, so the check ends at its
        // bound; the check pins the hang.
        assert!(
            took < GENEROUS.bound(),
            "the check ended at the bound: {took:?}"
        );
    }

    /// A platform that reports `Opened`, is never idle, and returns on a
    /// close asked during its run.
    #[derive(Default)]
    struct Restless {
        /// The close the run waits for.
        closing: Closing,
    }

    impl Platform for Restless {
        fn run(
            &self,
            _options: WindowOptions,
            report: Report,
            drawer: Drawer,
        ) -> Result<(), CannotOpen> {
            self.closing.begin();
            drawer(told_opened());
            report(opened("never idle"));
            self.closing.wait();
            drawer(Canvas::Closing);
            Ok(())
        }

        fn close(&self) {
            self.closing.ask();
        }

        fn request(&self, _: Request) {}

        /// Never idle: the guard runs out, or the run ends.
        fn wait_idle(&self, guard: HangGuard) -> bool {
            self.closing.wait_end(guard);
            false
        }
    }

    #[test]
    fn a_platform_that_is_never_idle_and_returns_on_the_close_is_refused_as_never_idle() {
        // The bound is generous, so the first input is waited for on its
        // event; the settle guard is run out on purpose. The check then waits
        // the bound out for a return the platform makes only on the close.
        let check = Check::new(WindowOptions::default(), GENEROUS).settling_for(SHORT);
        let platform = Restless::default();

        let verdict = std::thread::scope(|scope| {
            let judge = scope.spawn(|| check.verdict());
            check.run(&platform);
            judge.join().expect("the verdict is given")
        });

        assert_eq!(verdict, Err(Violation::NeverIdle(SHORT.bound())));
        assert_eq!(platform.closing.run().ended, 1, "the run returned");
    }

    #[test]
    fn a_platform_that_reports_nothing_is_refused_at_the_bound() {
        let platform = Reports::new(Vec::new());

        // The bound only ends the run; a generous one keeps scheduling delays
        // off the verdict.
        assert_eq!(
            check(platform, WindowOptions::default(), GENEROUS),
            Err(Violation::NothingReported)
        );
    }

    #[test]
    fn a_platform_that_reports_after_its_run_has_returned_is_refused() {
        let platform = Arc::new(Lingering::default());

        assert_eq!(
            check(platform, WindowOptions::default(), GENEROUS),
            Err(Violation::ReportedAfterReturn(Input::Focus(false)))
        );
    }

    #[test]
    fn a_check_run_on_the_calling_thread_gives_its_verdict_to_another() {
        let platform = ScriptedPlatform::sample();
        let check = Check::new(WindowOptions::default(), GENEROUS);

        let verdict = std::thread::scope(|scope| {
            let judge = scope.spawn(|| check.verdict());
            check.run(&platform);
            judge.join().expect("the verdict is given")
        });

        assert_eq!(verdict, Ok(()));
        assert_eq!(platform.runs(), [WindowOptions::default()]);
    }
}
