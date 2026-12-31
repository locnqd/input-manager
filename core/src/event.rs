//! What goes into the core.

/// Where one finger is: 0 to 1 from left to right, and from bottom to top.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Point {
    /// 0 is the left edge, 1 the right one.
    pub x: f32,
    /// 0 is the edge near the user, 1 the far one.
    pub y: f32,
}

/// One report of a trackpad: all fingers that touch it at this moment.
#[derive(Debug, Clone, Copy)]
pub struct Frame<'a> {
    /// Tells trackpads apart. Any number, as long as it stays the same.
    pub device: u64,
    /// How many fingers the trackpad reports. It can be more than `points` holds.
    pub fingers: i32,
    /// Where they are, as far as that is known.
    pub points: &'a [Point],
}

/// Something happened at `at_ms`: milliseconds on a clock that only runs
/// forward. Which clock does not matter, but all events must use the same one.
#[derive(Debug, Clone, Copy)]
pub enum Event<'a> {
    /// A trackpad reported its fingers.
    Touch {
        /// When the trackpad saw them.
        at_ms: f64,
        /// What it saw.
        frame: Frame<'a>,
    },
    /// The time asked for with [`Command::WakeAfter`](crate::Command::WakeAfter)
    /// is over. Too many of these, or early ones, do no harm.
    Wake {
        /// The time now.
        at_ms: f64,
    },
}

impl Event<'_> {
    /// When it happened.
    pub fn at_ms(&self) -> f64 {
        match self {
            Event::Touch { at_ms, .. } | Event::Wake { at_ms } => *at_ms,
        }
    }
}
