//! Finds touch data that cannot be true. The system does not document its touch
//! data. If its layout changes one day, this is where it shows.

use crate::{Frame, Point};

/// A trackpad tells at most so many fingers apart.
const MOST_FINGERS: usize = 11;
/// Positions run from 0 to 1. A little beyond the edge is still believable.
const BELIEVABLE: std::ops::RangeInclusive<f32> = -0.1..=1.1;
/// One bad report can be an accident. So many in a row cannot.
const TOO_MANY_IN_A_ROW: u32 = 3;

/// Counts strange reports.
#[derive(Debug, Default)]
pub(crate) struct FrameCheck {
    strange_in_a_row: u32,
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
        self.strange_in_a_row = 0;
        Some(fingers as u8)
    }

    /// Counts one more strange report. True when it is the one that makes the
    /// data unusable: not before, and not again for the reports after it.
    pub(crate) fn count_strange(&mut self) -> bool {
        self.strange_in_a_row = self.strange_in_a_row.saturating_add(1);
        self.strange_in_a_row == TOO_MANY_IN_A_ROW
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
