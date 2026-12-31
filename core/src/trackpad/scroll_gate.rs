//! Decides when scrolling is held back, so that a swipe does not also scroll.

use crate::{ScrollBlock, ScrollSettings, Settings};

#[derive(Debug)]
pub(crate) struct ScrollGate {
    settings: ScrollSettings,
    /// Finger counts whose swipes do something.
    swiping: Vec<u8>,
    fingers: u8,
    /// Until then a new touch may still become a swipe.
    opening_until: Option<f64>,
    /// Until then scrolling may still roll on after a swipe.
    momentum_until: Option<f64>,
}

impl ScrollGate {
    pub(crate) fn new(settings: &Settings) -> Self {
        let does_anything = |fingers: &u8| {
            let group = settings.swipes.group(*fingers);
            group.is_some_and(|group| group.does_anything())
        };
        Self {
            settings: settings.scroll.clone(),
            swiping: [3, 4].into_iter().filter(does_anything).collect(),
            fingers: 0,
            opening_until: None,
            momentum_until: None,
        }
    }

    pub(crate) fn fingers_changed(&mut self, now: f64, fingers: u8) {
        if fingers == 0 {
            self.opening_until = None;
        } else if self.fingers == 0 {
            self.opening_until = Some(now + self.settings.opening_ms);
            // A new touch stops whatever still rolls on.
            self.momentum_until = None;
        }
        // Also when only one of the two counts is in use, as in 4.5.3.
        if fingers == 3 || fingers == 4 {
            self.momentum_until = Some(now + self.settings.momentum_ms);
        }
        self.fingers = fingers;
    }

    /// No finger is down and nothing rolls on.
    pub(crate) fn reset(&mut self) {
        self.fingers = 0;
        self.opening_until = None;
        self.momentum_until = None;
    }

    pub(crate) fn block(&self, now: f64) -> ScrollBlock {
        let before = |end: Option<f64>| end.is_some_and(|end| now < end);
        if !self.is_in_use() {
            ScrollBlock::Nothing
        } else if self.swiping.contains(&self.fingers) || before(self.opening_until) {
            ScrollBlock::Everything
        } else if before(self.momentum_until) {
            ScrollBlock::Momentum
        } else {
            ScrollBlock::Nothing
        }
    }

    /// When the answer of [`block`](Self::block) may change by itself.
    pub(crate) fn next_change(&self, now: f64) -> Option<f64> {
        [self.opening_until, self.momentum_until]
            .into_iter()
            .flatten()
            .filter(|end| self.is_in_use() && *end > now)
            .min_by(f64::total_cmp)
    }

    fn is_in_use(&self) -> bool {
        self.settings.block_during_swipes && !self.swiping.is_empty()
    }
}
