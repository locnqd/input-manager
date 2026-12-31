//! Every number and choice that the user, or the app for them, can change.

use crate::{Action, Direction};

/// All settings. They stay the same for the life of a [`Core`](crate::Core):
/// for other settings, make a new one. It brings each number within its limits,
/// which stand in [`Settings::within_limits`].
#[derive(Debug, Clone, PartialEq, Default)]
pub struct Settings {
    /// Taps.
    pub taps: TapSettings,
    /// Swipes.
    pub swipes: SwipeSettings,
    /// Holding back scrolling during gestures.
    pub scroll: ScrollSettings,
}

/// What taps with one number of fingers do.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct TapGroup {
    /// Off: these taps are ignored.
    pub enabled: bool,
    /// For one tap, two taps and three taps. An action that would do nothing,
    /// such as a custom shortcut without a key, is handed in as `None`: else the
    /// tap before it waits for nothing, or a swipe holds back scrolling.
    pub actions: [Action; 3],
}

/// What makes a touch a tap.
#[derive(Debug, Clone, PartialEq)]
pub struct TapSettings {
    /// A tap lasts longer than this.
    pub longer_than_ms: f64,
    /// A tap lasts at most this long.
    pub at_most_ms: f64,
    /// The fingers stay closer than this to where they landed. The trackpad is
    /// 1 wide and 1 high.
    pub moves_less_than: f32,
    /// How long after a tap the next one still belongs to it. Both count from
    /// the moment when the last finger is up.
    pub window_ms: f64,
    /// Three fingers.
    pub three: TapGroup,
    /// Four fingers.
    pub four: TapGroup,
    /// Five fingers.
    pub five: TapGroup,
}

/// What swipes with one number of fingers do.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SwipeGroup {
    /// Off: these swipes are ignored.
    pub enabled: bool,
    /// For a swipe up.
    pub up: Action,
    /// For a swipe down.
    pub down: Action,
}

/// What makes a touch a swipe.
#[derive(Debug, Clone, PartialEq)]
pub struct SwipeSettings {
    /// The way up or down is at least this long.
    pub distance: f32,
    /// The way up or down is at least so many times the way to the side.
    pub straightness: f32,
    /// The movement takes at least this long.
    pub at_least_ms: f64,
    /// The movement takes at most this long.
    pub at_most_ms: f64,
    /// The movement begins and ends at least this far from the landing place.
    pub movement_begins_at: f32,
    /// A movement seen in a single report counts as this long.
    pub one_report_ms: f64,
    /// Three fingers.
    pub three: SwipeGroup,
    /// Four fingers.
    pub four: SwipeGroup,
}

/// When scrolling is held back, so that a swipe does not also scroll the page.
#[derive(Debug, Clone, PartialEq)]
pub struct ScrollSettings {
    /// Off: scrolling is never held back.
    pub block_during_swipes: bool,
    /// So long after the first finger landed, everything is held back: it may
    /// still become a swipe.
    pub opening_ms: f64,
    /// So long after 3 or 4 fingers were last down, scrolling that rolls on is
    /// held back.
    pub momentum_ms: f64,
}

impl Default for TapSettings {
    fn default() -> Self {
        let group = |enabled, actions| TapGroup { enabled, actions };
        Self {
            longer_than_ms: 20.0,
            at_most_ms: 120.0,
            moves_less_than: 0.03,
            window_ms: 350.0,
            three: group(true, [Action::SearchGoogle, Action::None, Action::None]),
            four: group(true, [Action::NewTab, Action::CloseTab, Action::ReopenTab]),
            five: group(false, [Action::None; 3]),
        }
    }
}

impl Default for SwipeSettings {
    fn default() -> Self {
        let group = |up, down| SwipeGroup {
            enabled: true,
            up,
            down,
        };
        Self {
            distance: 0.08,
            straightness: 1.5,
            at_least_ms: 10.0,
            at_most_ms: 3000.0,
            movement_begins_at: 0.015,
            one_report_ms: 12.0,
            three: group(Action::MissionControl, Action::AppExpose),
            four: group(Action::NewTab, Action::CloseTab),
        }
    }
}

impl Default for ScrollSettings {
    fn default() -> Self {
        Self {
            block_during_swipes: true,
            opening_ms: 30.0,
            momentum_ms: 2000.0,
        }
    }
}

impl Settings {
    /// The same settings, but no number is beyond what makes sense. Otherwise a
    /// wrong one could, for example, hold back scrolling for ever.
    #[rustfmt::skip] // one line for each number
    pub(crate) fn within_limits(mut self) -> Self {
        let normal = Self::default();
        let (taps, usual_taps) = (&mut self.taps, normal.taps);
        limit(&mut taps.longer_than_ms, usual_taps.longer_than_ms, 0.0, 500.0);
        limit(&mut taps.at_most_ms, usual_taps.at_most_ms, 50.0, 1000.0);
        limit(&mut taps.window_ms, usual_taps.window_ms, 150.0, 1000.0);
        limit(&mut taps.moves_less_than, usual_taps.moves_less_than, 0.005, 0.5);

        let (swipes, usual_swipes) = (&mut self.swipes, normal.swipes);
        limit(&mut swipes.at_least_ms, usual_swipes.at_least_ms, 0.0, 1000.0);
        limit(&mut swipes.at_most_ms, usual_swipes.at_most_ms, 100.0, 10_000.0);
        limit(&mut swipes.one_report_ms, usual_swipes.one_report_ms, 0.0, 100.0);
        limit(&mut swipes.distance, usual_swipes.distance, 0.02, 1.0);
        limit(&mut swipes.straightness, usual_swipes.straightness, 0.0, 10.0);
        limit(&mut swipes.movement_begins_at, usual_swipes.movement_begins_at, 0.0, 0.5);

        let (scroll, usual_scroll) = (&mut self.scroll, normal.scroll);
        limit(&mut scroll.opening_ms, usual_scroll.opening_ms, 0.0, 500.0);
        limit(&mut scroll.momentum_ms, usual_scroll.momentum_ms, 0.0, 5000.0);
        self
    }
}

/// Brings `value` within its limits. What is no number at all becomes `usual`.
fn limit<T: PartialOrd + Copy>(value: &mut T, usual: T, low: T, high: T) {
    if *value < low {
        *value = low;
    } else if *value > high {
        *value = high;
    } else if (*value).partial_cmp(&low).is_none() {
        *value = usual;
    }
}

impl TapSettings {
    /// The group for so many fingers, if it is on and does anything.
    pub(crate) fn group(&self, fingers: u8) -> Option<&TapGroup> {
        let group = match fingers {
            3 => &self.three,
            4 => &self.four,
            5 => &self.five,
            _ => return None,
        };
        (group.enabled && group.actions.iter().any(|a| a.is_set())).then_some(group)
    }

    /// What `count` taps with `fingers` fingers do.
    pub(crate) fn action(&self, fingers: u8, count: u8) -> Action {
        self.group(fingers)
            .and_then(|group| group.actions.get(usize::from(count).checked_sub(1)?))
            .copied()
            .unwrap_or(Action::None)
    }
}

impl TapGroup {
    /// Whether one tap has to wait, because two or three do something too.
    pub(crate) fn waits_for_more(&self) -> bool {
        self.actions[1].is_set() || self.actions[2].is_set()
    }
}

impl SwipeSettings {
    /// The group for so many fingers, if it is on.
    pub(crate) fn group(&self, fingers: u8) -> Option<&SwipeGroup> {
        let group = match fingers {
            3 => &self.three,
            4 => &self.four,
            _ => return None,
        };
        group.enabled.then_some(group)
    }
}

impl SwipeGroup {
    pub(crate) fn action(&self, direction: Direction) -> Action {
        match direction {
            Direction::Up => self.up,
            Direction::Down => self.down,
        }
    }

    /// Whether a swipe in any direction does something.
    pub(crate) fn does_anything(&self) -> bool {
        self.up.is_set() || self.down.is_set()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Settings with `value` in place of every number.
    fn all_numbers(value: f64) -> Settings {
        let mut settings = Settings::default();
        let part = value as f32;
        settings.taps.longer_than_ms = value;
        settings.taps.at_most_ms = value;
        settings.taps.window_ms = value;
        settings.taps.moves_less_than = part;
        settings.swipes.distance = part;
        settings.swipes.straightness = part;
        settings.swipes.at_least_ms = value;
        settings.swipes.at_most_ms = value;
        settings.swipes.movement_begins_at = part;
        settings.swipes.one_report_ms = value;
        settings.scroll.opening_ms = value;
        settings.scroll.momentum_ms = value;
        settings
    }

    #[test]
    fn every_number_is_brought_within_its_limits() {
        let normal = Settings::default();
        assert_eq!(normal.clone().within_limits(), normal);
        assert_eq!(all_numbers(f64::NAN).within_limits(), normal);
        for wrong in [f64::INFINITY, f64::NEG_INFINITY, 1e30, -1e30] {
            let limited = all_numbers(wrong).within_limits();
            assert_ne!(limited, normal);
            // Not one number is left as it was.
            let text = format!("{limited:?}");
            assert!(!text.contains("inf") && !text.contains("e30"), "{text}");
            assert_eq!(limited.clone().within_limits(), limited);
        }
    }
}
