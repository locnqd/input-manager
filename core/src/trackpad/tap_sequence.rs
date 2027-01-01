//! Waits whether another tap follows, and counts them.

use super::verdict::Swipe;
use crate::clock::{at_least, at_most};

/// Three taps are the most, so nothing is left to wait for.
const MOST_TAPS: u8 = 3;

/// What waited this much too long is dropped: the user is somewhere else by then.
const TOO_LATE_MS: f64 = 1000.0;

/// It is certain now what the touches so far were.
#[derive(Debug, Clone, Copy, PartialEq)]
pub(crate) enum Outcome {
    /// So many taps in a row, and no more follow.
    Taps { fingers: u8, count: u8 },
    /// What looked like a sliding tap was a swipe.
    Swipe(Swipe),
}

/// How the fingers of a tap moved.
#[derive(Debug, Clone, Copy, PartialEq)]
pub(crate) enum TapKind {
    AtRest,
    /// Alone it is no tap, but this swipe or nothing.
    Sliding(Option<Swipe>),
}

#[derive(Debug)]
pub(crate) struct TapSequence {
    window_ms: f64,
    waiting: Option<Waiting>,
}

#[derive(Debug)]
struct Waiting {
    fingers: u8,
    count: u8,
    /// Only the first tap can be a sliding one, see [`TapSequence::add`].
    kind: TapKind,
    /// When the window closes.
    due_at: f64,
    /// Fingers are down again. The window goes on, but nothing is decided
    /// before that touch is over.
    paused: bool,
}

impl Waiting {
    /// What it is if no other tap belongs to it.
    fn alone(self) -> Option<Outcome> {
        let Self { fingers, count, .. } = self;
        match self.kind {
            TapKind::AtRest => Some(Outcome::Taps { fingers, count }),
            TapKind::Sliding(swipe) => swipe.map(Outcome::Swipe),
        }
    }

    /// The same, but taps are dropped.
    fn without_taps(self) -> Option<Outcome> {
        let outcome = self.alone();
        outcome.filter(|outcome| matches!(outcome, Outcome::Swipe(_)))
    }
}

impl TapSequence {
    pub(crate) fn new(window_ms: f64) -> Self {
        Self {
            window_ms,
            waiting: None,
        }
    }

    /// Whether a sliding tap may belong here. It is never the third of three.
    pub(crate) fn takes_sliding(&self) -> bool {
        self.waiting.as_ref().is_none_or(|w| w.count == 1)
    }

    /// A tap is complete. Says what is certain by that.
    ///
    /// Too late, or with other fingers: the taps so far are dropped, not
    /// finished. These are quirks 6 and 11 in `docs/dev/reference/quirks.md`.
    /// Two taps of which one slid are never the beginning of three.
    pub(crate) fn add(&mut self, now: f64, fingers: u8, kind: TapKind) -> Option<Outcome> {
        let before = self.waiting.take();
        let (count, slid, left_over) = match before {
            Some(w) if w.fingers == fingers && at_most(now, w.due_at) => {
                let slid = w.kind != TapKind::AtRest || kind != TapKind::AtRest;
                (w.count + 1, slid, None)
            }
            Some(w) => (1, false, w.without_taps()),
            None => (1, false, None),
        };
        if count >= MOST_TAPS || slid {
            return Some(Outcome::Taps { fingers, count });
        }
        self.waiting = Some(Waiting {
            fingers,
            count,
            kind,
            due_at: now + self.window_ms,
            paused: false,
        });
        left_over
    }

    /// Fingers are down again: wait for what becomes of them. What may be a
    /// swipe does not wait for longer than its window: it is late already.
    pub(crate) fn pause(&mut self) {
        if let Some(waiting) = &mut self.waiting {
            waiting.paused = waiting.kind == TapKind::AtRest;
        }
    }

    /// The new touch was no tap. Says what waited if its window is closed.
    pub(crate) fn resume(&mut self, now: f64) -> Option<Outcome> {
        if let Some(waiting) = &mut self.waiting {
            waiting.paused = false;
        }
        self.finish_if_due(now)
    }

    /// Says what waited if its window is closed, but not if that was long ago.
    pub(crate) fn finish_if_due(&mut self, now: f64) -> Option<Outcome> {
        let is_due = |w: &mut Waiting| !w.paused && at_least(now, w.due_at);
        let waited = self.waiting.take_if(is_due)?;
        at_most(now, waited.due_at + TOO_LATE_MS)
            .then(|| waited.alone())
            .flatten()
    }

    /// Something else happened: the taps so far lead to nothing. A swipe that
    /// waited still counts.
    pub(crate) fn give_up(&mut self) -> Option<Outcome> {
        self.waiting.take()?.without_taps()
    }

    /// Nothing that waited counts any more.
    pub(crate) fn forget(&mut self) {
        self.waiting = None;
    }

    /// When something is certain by itself, unless something stops it.
    pub(crate) fn due_at(&self) -> Option<f64> {
        let waiting = self.waiting.as_ref().filter(|w| !w.paused);
        waiting.map(|w| w.due_at)
    }
}
