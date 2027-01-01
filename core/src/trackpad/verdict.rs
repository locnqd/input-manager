//! Decides what a touch was: a swipe, a tap or neither.

use super::touch::Touch;
use crate::clock::{at_least, at_most};
use crate::{Action, Direction, Settings, SwipeSettings, TapSettings};

/// In a swipe no finger differs from the middle of all by more than this part
/// of the way. In the swipes measured it was up to 0.26, in pinches 1.76 and
/// more, and it is 1 if the thumb rests while three fingers move towards it.
const SWIPE_APART: f32 = 0.6;

/// Fingers that moved apart or together this far did not tap. In taps it was up
/// to 0.03.
const PINCH_APART: f32 = 0.08;

/// A tap may slide if it is one of two: so long at most, and so far at most. The
/// quickest swipe measured took 144 ms and went 0.23, the shortest one 0.14 in
/// 171 ms.
const SLIDE_AT_MOST_MS: f64 = 150.0;
const SLIDE_LESS_THAN: f32 = 0.2;

#[derive(Debug, Clone, Copy, PartialEq)]
pub(crate) struct Swipe {
    pub(crate) fingers: u8,
    pub(crate) direction: Direction,
    /// May be "none": it is still a swipe, not a tap.
    pub(crate) action: Action,
}

#[derive(Debug, PartialEq)]
pub(crate) enum Verdict {
    Swipe(Swipe),
    /// A tap, and nothing else can follow from it.
    TapAtOnce,
    /// A tap that may turn out to be the first of several.
    TapThatWaits,
    /// Quick like a tap, but the fingers slid. Together with a tap before or
    /// after it, it is a double tap. Alone it is this swipe, or nothing.
    SlidingTap(Option<Swipe>),
    Neither,
}

/// A swipe wins over a tap.
pub(crate) fn judge(touch: &Touch, settings: &Settings) -> Verdict {
    let swipe = settings.swipes.group(touch.fingers).and_then(|group| {
        let direction = swipe_direction(touch, &settings.swipes)?;
        Some(Swipe {
            fingers: touch.fingers,
            direction,
            action: group.action(direction),
        })
    });
    if is_sliding_tap(touch, &settings.taps) {
        return Verdict::SlidingTap(swipe);
    }
    if let Some(swipe) = swipe {
        return Verdict::Swipe(swipe);
    }
    match settings.taps.group(touch.fingers) {
        Some(group) if is_tap(touch, &settings.taps) => {
            if group.waits_for_more() {
                Verdict::TapThatWaits
            } else {
                Verdict::TapAtOnce
            }
        }
        _ => Verdict::Neither,
    }
}

fn is_tap(touch: &Touch, taps: &TapSettings) -> bool {
    !at_most(touch.lasted_ms, taps.longer_than_ms)
        && at_most(touch.lasted_ms, taps.at_most_ms)
        && touch.furthest < taps.moves_less_than
        && touch.apart < PINCH_APART
}

/// Only with four fingers, and only if two taps with them do something.
fn is_sliding_tap(touch: &Touch, taps: &TapSettings) -> bool {
    touch.fingers == 4
        && taps.action(4, 2).is_set()
        && !at_most(touch.lasted_ms, taps.longer_than_ms)
        && at_most(touch.lasted_ms, SLIDE_AT_MOST_MS)
        && (taps.moves_less_than..SLIDE_LESS_THAN).contains(&touch.furthest)
        && touch.apart < PINCH_APART
}

fn swipe_direction(touch: &Touch, swipes: &SwipeSettings) -> Option<Direction> {
    let way = touch.way?;
    // A quick flick can be over within one report.
    let took_ms = touch
        .moved_for_ms
        .map_or(touch.lasted_ms, |ms| ms.max(swipes.one_report_ms));
    let is_swipe = at_least(took_ms, swipes.at_least_ms)
        && at_most(took_ms, swipes.at_most_ms)
        && way.y.abs() >= swipes.distance
        && way.y.abs() >= way.x.abs() * swipes.straightness
        && touch.apart <= way.y.abs() * SWIPE_APART;
    is_swipe.then_some(if way.y > 0.0 {
        Direction::Up
    } else {
        Direction::Down
    })
}
