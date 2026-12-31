//! Decides what a touch was: a swipe, a tap or neither.

use super::touch::Touch;
use crate::{Action, Direction, Settings, SwipeSettings, TapSettings};

/// Trackpads report in steps of 8 ms, so a touch often lasts exactly as long as
/// a tap may. What is lost in calculating must not decide then.
const ROUNDING_MS: f64 = 0.001;

#[derive(Debug, PartialEq)]
pub(crate) enum Verdict {
    /// A swipe. Its action may be "none": it is still a swipe, not a tap.
    Swipe {
        direction: Direction,
        action: Action,
    },
    /// A tap, and nothing else can follow from it.
    TapAtOnce,
    /// A tap that may turn out to be the first of several.
    TapThatWaits,
    Neither,
}

/// A swipe wins over a tap.
pub(crate) fn judge(touch: &Touch, settings: &Settings) -> Verdict {
    if let Some(group) = settings.swipes.group(touch.fingers)
        && let Some(direction) = swipe_direction(touch, &settings.swipes)
    {
        let action = group.action(direction);
        return Verdict::Swipe { direction, action };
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
    touch.lasted_ms > taps.longer_than_ms
        && touch.lasted_ms <= taps.at_most_ms + ROUNDING_MS
        && touch.furthest < taps.moves_less_than
}

fn swipe_direction(touch: &Touch, swipes: &SwipeSettings) -> Option<Direction> {
    let way = touch.way?;
    // A quick flick can be over within one report.
    let took_ms = touch
        .moved_for_ms
        .map_or(touch.lasted_ms, |ms| ms.max(swipes.one_report_ms));
    let is_swipe = (swipes.at_least_ms..=swipes.at_most_ms).contains(&took_ms)
        && way.y.abs() >= swipes.distance
        && way.y.abs() >= way.x.abs() * swipes.straightness;
    is_swipe.then_some(if way.y > 0.0 {
        Direction::Up
    } else {
        Direction::Down
    })
}
