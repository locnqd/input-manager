//! Finds touch data that cannot be true. The system does not document its touch
//! data. If its layout changes one day, this is where it shows.

use crate::{Frame, Point};

/// A trackpad tells at most so many fingers apart.
const MOST_FINGERS: usize = 11;
/// Positions run from 0 to 1. A little beyond the edge is still believable.
const BELIEVABLE: std::ops::RangeInclusive<f32> = -0.1..=1.1;
/// Each strange report weighs as much as so many good ones. Data of which more
/// than every ninth report is strange is therefore noticed sooner or later.
const WEIGHT: u32 = 8;
/// One strange report can be an accident. Three in a row cannot, and neither
/// can many with good ones in between.
const TOO_MUCH: u32 = 3 * WEIGHT;

/// Weighs strange reports against good ones.
#[derive(Debug, Default)]
pub(crate) struct FrameCheck {
    weight: u32,
    reported: bool,
}

impl FrameCheck {
    /// The number of fingers, or nothing if the report cannot be true.
    pub(crate) fn fingers(&mut self, frame: &Frame) -> Option<u8> {
        let fingers = usize::try_from(frame.fingers).ok()?;
        let points = frame.points;
        let believable = fingers <= MOST_FINGERS
            && points.len() <= fingers
            && points.iter().all(is_believable)
            && !two_in_one_place(points);
        if !believable {
            return None;
        }
        self.weight = self.weight.saturating_sub(1);
        self.reported &= self.weight > 0;
        Some(fingers as u8)
    }

    /// Counts one more strange report. True when it is the one that makes the
    /// data unusable. It says so again only after the data was good for a while.
    pub(crate) fn count_strange(&mut self) -> bool {
        self.weight = (self.weight + WEIGHT).min(TOO_MUCH);
        let is_too_much = self.weight == TOO_MUCH;
        is_too_much && !std::mem::replace(&mut self.reported, is_too_much)
    }
}

fn is_believable(point: &Point) -> bool {
    BELIEVABLE.contains(&point.x) && BELIEVABLE.contains(&point.y)
}

/// Data read from the wrong place is often all zero.
fn two_in_one_place(points: &[Point]) -> bool {
    points
        .iter()
        .enumerate()
        .any(|(i, point)| points[i + 1..].contains(point))
}
