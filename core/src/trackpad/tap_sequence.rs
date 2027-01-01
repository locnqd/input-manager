//! Waits whether another tap follows, and counts them.

use crate::clock::{at_least, at_most};

/// Three taps are the most, so nothing is left to wait for.
const MOST_TAPS: u8 = 3;

/// Taps that waited this much too long are dropped: the user is somewhere else
/// by then.
const TOO_LATE_MS: f64 = 1000.0;

/// So many taps in a row, and it is certain that no more follow.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct Taps {
    pub(crate) fingers: u8,
    pub(crate) count: u8,
}

#[derive(Debug)]
pub(crate) struct TapSequence {
    window_ms: f64,
    waiting: Option<Waiting>,
}

#[derive(Debug)]
struct Waiting {
    taps: Taps,
    /// When the window closes.
    due_at: f64,
    /// Fingers are down again. The window goes on, but nothing is decided
    /// before that touch is over.
    paused: bool,
}

impl TapSequence {
    pub(crate) fn new(window_ms: f64) -> Self {
        Self {
            window_ms,
            waiting: None,
        }
    }

    /// A tap is complete. Returns the taps if they are all there now.
    ///
    /// Too late, or with other fingers: the taps so far are dropped, not
    /// finished. These are quirks 6 and 11 in `docs/dev/reference/quirks.md`.
    pub(crate) fn add(&mut self, now: f64, fingers: u8) -> Option<Taps> {
        let count = match self.waiting.take() {
            Some(w) if w.taps.fingers == fingers && at_most(now, w.due_at) => w.taps.count + 1,
            _ => 1,
        };
        let taps = Taps { fingers, count };
        if count >= MOST_TAPS {
            return Some(taps);
        }
        self.waiting = Some(Waiting {
            taps,
            due_at: now + self.window_ms,
            paused: false,
        });
        None
    }

    /// Fingers are down again: wait for what becomes of them.
    pub(crate) fn pause(&mut self) {
        if let Some(waiting) = &mut self.waiting {
            waiting.paused = true;
        }
    }

    /// The new touch was no tap. Returns the taps if their window is closed.
    pub(crate) fn resume(&mut self, now: f64) -> Option<Taps> {
        if let Some(waiting) = &mut self.waiting {
            waiting.paused = false;
        }
        self.finish_if_due(now)
    }

    /// Returns the taps if their window is closed, but not if that was long ago.
    pub(crate) fn finish_if_due(&mut self, now: f64) -> Option<Taps> {
        self.waiting
            .take_if(|w| !w.paused && at_least(now, w.due_at))
            .filter(|w| at_most(now, w.due_at + TOO_LATE_MS))
            .map(|w| w.taps)
    }

    /// Something else happened: the taps so far lead to nothing.
    pub(crate) fn cancel(&mut self) {
        self.waiting = None;
    }

    /// When the window closes, unless something stops it.
    pub(crate) fn due_at(&self) -> Option<f64> {
        self.waiting
            .as_ref()
            .filter(|w| !w.paused)
            .map(|w| w.due_at)
    }
}
