//! What comes out of the core.

use crate::{Action, Gesture};

/// Which scroll events must not reach the apps.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ScrollBlock {
    /// Let everything through.
    Nothing,
    /// Hold back only the scrolling that rolls on after the fingers left.
    Momentum,
    /// Hold back all scrolling.
    Everything,
}

/// Something the caller has to do now.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Command {
    /// Carry out this action.
    RunAction {
        /// What the fingers did.
        gesture: Gesture,
        /// What it is set to do.
        action: Action,
    },
    /// Block this kind of scrolling, until the next command of this kind.
    /// A new core begins with nothing blocked and does not know what the one
    /// before it blocked: whoever replaces or frees a core frees scrolling first.
    BlockScroll(ScrollBlock),
    /// Send [`Event::Wake`](crate::Event::Wake) after so many milliseconds.
    /// It replaces an earlier wish: one timer is enough.
    WakeAfter {
        /// Counted from the time of the event that this answers.
        ms: f64,
    },
    /// Too many touch reports made no sense, so the data cannot be trusted:
    /// three in a row, or many with good ones in between. Comes once, and again
    /// only if the data was good for a while.
    TouchDataUnusable,
}
