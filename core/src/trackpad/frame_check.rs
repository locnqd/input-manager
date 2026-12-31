//! Finds touch data that cannot be true. The system does not document its touch
//! data. If its layout changes one day, this is where it shows.

use crate::{Frame, Point};

/// A trackpad tells at most so many fingers apart.
const MOST_FINGERS: usize = 11;
/// Positions run from 0 to 1. A little beyond the edge is still believable.
const BELIEVABLE: std::ops::RangeInclusive<f32> = -0.1..=1.1;
/// One strange report can be an accident. So many are not, unless there are as
/// many good touches between them.
const TOO_MANY: u32 = 3;

/// Weighs strange reports against good touches. Good reports do not count: one
/// strange report spoils its whole touch, however good the others are.
#[derive(Debug, Default)]
pub(crate) struct FrameCheck {
    strange: u32,
    reported: bool,
}

impl FrameCheck {
    /// The number of fingers, or nothing if the report cannot be true.
    pub(crate) fn fingers(frame: &Frame) -> Option<u8> {
        let fingers = usize::try_from(frame.fingers).ok()?;
        let points = frame.points;
        let believable = fingers <= MOST_FINGERS
            && points.len() <= fingers
            && points.iter().all(is_believable)
            && !two_in_one_place(points);
        believable.then_some(fingers as u8)
    }

    /// Counts a touch without any strange report, from landing to lifting.
    pub(crate) fn count_good_touch(&mut self) {
        self.strange = self.strange.saturating_sub(1);
        self.reported &= self.strange > 0;
    }

    /// Counts one more strange report. True when it is the one that makes the
    /// data unusable. It says so again only after the data was good for a while.
    pub(crate) fn count_strange(&mut self) -> bool {
        self.strange = (self.strange + 1).min(TOO_MANY);
        let is_too_much = self.strange == TOO_MANY;
        is_too_much && !std::mem::replace(&mut self.reported, true)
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
