//! From touch frames to gestures. This file holds the order of the steps, the
//! files below it hold one step each:
//!
//! 1. `frame_check`: can this frame be true?
//! 2. `devices`: is this the trackpad we are following?
//! 3. `touch`: follow the fingers from landing to lifting.
//! 4. `verdict`: was that a tap, a swipe or neither?
//! 5. `tap_sequence`: wait whether another tap follows.
//! 6. `scroll_gate`: should scrolling be held back right now?

mod devices;
mod frame_check;
mod scroll_gate;
mod tap_sequence;
mod touch;
mod verdict;

use self::devices::Devices;
use self::frame_check::FrameCheck;
use self::scroll_gate::ScrollGate;
use self::tap_sequence::{Outcome, TapKind, TapSequence};
use self::touch::{Moment, Touch, TouchTracker};
use self::verdict::{Swipe, Verdict, judge};
use crate::{Command, Frame, Gesture, ScrollBlock, Settings};

/// A trackpad reports about every 8 ms while it is touched. After so long
/// without a report it is gone, for example unplugged.
const SILENCE_MS: f64 = 1000.0;

#[derive(Debug)]
pub(crate) struct Trackpad {
    settings: Settings,
    devices: Devices,
    check: FrameCheck,
    touch: TouchTracker,
    taps: TapSequence,
    /// A tap that counts as soon as the last finger is up.
    tap_at_release: Option<(u8, TapKind)>,
    scroll: ScrollGate,
    /// What the caller was last told to block, and until when.
    blocked: (ScrollBlock, f64),
    /// While fingers are down: when they count as gone if no report comes.
    silent_at: Option<f64>,
}

impl Trackpad {
    pub(crate) fn new(settings: Settings) -> Self {
        Self {
            devices: Devices::default(),
            check: FrameCheck::default(),
            touch: TouchTracker::new(settings.swipes.movement_begins_at),
            taps: TapSequence::new(settings.taps.window_ms),
            tap_at_release: None,
            scroll: ScrollGate::new(&settings),
            blocked: (ScrollBlock::Nothing, 0.0),
            silent_at: None,
            settings,
        }
    }

    /// Does what became due by itself up to `now`.
    pub(crate) fn time_passed(&mut self, now: f64, commands: &mut Vec<Command>) {
        let outcome = self.taps.finish_if_due(now);
        self.run(outcome, commands);
        if self.silent_at.is_some_and(|at| now >= at) {
            self.forget_everything();
        }
    }

    /// Handles one report of a trackpad.
    pub(crate) fn frame(&mut self, now: f64, frame: &Frame, commands: &mut Vec<Command>) {
        let Some(fingers) = FrameCheck::fingers(frame) else {
            return self.strange_frame(frame.device, commands);
        };
        if !self.devices.follows(frame.device, fingers > 0) {
            return;
        }
        self.silent_at = (fingers > 0).then_some(now + SILENCE_MS);
        self.scroll.fingers_changed(now, fingers);
        match self.touch.follow(now, fingers, frame.points) {
            Some(Moment::Landed) => self.taps.pause(),
            Some(Moment::Ended(touch)) => self.touch_ended(now, &touch, commands),
            Some(Moment::Released) => {
                self.check.count_good_touch();
                if let Some((fingers, kind)) = self.tap_at_release.take() {
                    let outcome = self.taps.add(now, fingers, kind);
                    self.run(outcome, commands);
                }
            }
            Some(Moment::Lost) => {
                self.check.count_good_touch();
                // It may have been the second tap. The first alone would do
                // something else than the user wanted.
                let outcome = self.taps.give_up();
                self.run(outcome, commands);
            }
            None => {}
        }
    }

    /// Handles a report that cannot be true, or that has no valid time.
    pub(crate) fn strange_frame(&mut self, device: u64, commands: &mut Vec<Command>) {
        self.forget_everything();
        self.devices.skip_until_lifted(device);
        if self.check.count_strange() {
            commands.push(Command::TouchDataUnusable);
        }
    }

    /// Whatever goes on now leads to nothing, and nothing is held back. Fingers
    /// that are down have to be lifted before they count again.
    pub(crate) fn forget_everything(&mut self) {
        self.devices.leave_current();
        self.touch.reset();
        self.taps.forget();
        self.tap_at_release = None;
        self.scroll.reset();
        self.silent_at = None;
    }

    /// Tells the caller if something else has to be blocked from now on, or the
    /// same for longer.
    pub(crate) fn update_scroll_block(&mut self, now: f64, commands: &mut Vec<Command>) {
        let (block, until) = self.scroll.block(now, self.silent_at);
        let is_free = |block| block == ScrollBlock::Nothing;
        if (is_free(block) && is_free(self.blocked.0)) || (block, until) == self.blocked {
            return;
        }
        self.blocked = (block, until);
        let at_most_ms = until - now;
        commands.push(Command::BlockScroll { block, at_most_ms });
    }

    /// When something happens by itself next.
    pub(crate) fn next_due(&self, now: f64) -> Option<f64> {
        [
            self.taps.due_at(),
            self.scroll.next_change(now),
            self.silent_at,
        ]
        .into_iter()
        .flatten()
        .min_by(f64::total_cmp)
    }

    fn touch_ended(&mut self, now: f64, touch: &Touch, commands: &mut Vec<Command>) {
        let fingers = touch.fingers;
        let verdict = match judge(touch, &self.settings) {
            Verdict::SlidingTap(alone) if !self.taps.takes_sliding() => {
                alone.map_or(Verdict::Neither, Verdict::Swipe)
            }
            verdict => verdict,
        };
        // What the touches before this one were, and what this one is.
        let (before, this) = match verdict {
            Verdict::Swipe(swipe) => (self.taps.give_up(), Some(Outcome::Swipe(swipe))),
            Verdict::TapAtOnce => {
                let tap = Outcome::Taps { fingers, count: 1 };
                (self.taps.give_up(), Some(tap))
            }
            Verdict::TapThatWaits => {
                self.tap_at_release = Some((fingers, TapKind::AtRest));
                (None, None)
            }
            Verdict::SlidingTap(alone) => {
                self.tap_at_release = Some((fingers, TapKind::Sliding(alone)));
                (None, None)
            }
            Verdict::Neither => (self.taps.resume(now), None),
        };
        self.run(before, commands);
        self.run(this, commands);
    }

    fn run(&self, outcome: Option<Outcome>, commands: &mut Vec<Command>) {
        let (gesture, action) = match outcome {
            Some(Outcome::Taps { fingers, count }) => {
                let action = self.settings.taps.action(fingers, count);
                (Gesture::Tap { fingers, count }, action)
            }
            Some(Outcome::Swipe(swipe)) => {
                let Swipe {
                    fingers,
                    direction,
                    action,
                } = swipe;
                (Gesture::Swipe { fingers, direction }, action)
            }
            None => return,
        };
        if action.is_set() {
            commands.push(Command::RunAction { gesture, action });
        }
    }
}
