//! Follows the fingers of one touch, from landing to lifting.
//!
//! ```text
//!            3 or more fingers            fewer fingers than the most so far
//! Waiting ----------------------> Down ------------------------------------> Over
//!    ^                              |                                          |
//!    +------------------------------+------------------------------------------+
//!                              no finger is left
//! ```
//!
//! The touch is judged when the *first* finger lifts, since nobody lifts all
//! fingers at exactly the same moment. From then on the others are ignored.

use crate::Point;

/// Gestures need at least so many fingers.
const FEWEST_FINGERS: u8 = 3;

/// A touch that ended, reduced to what is needed to judge it.
#[derive(Debug, Clone, PartialEq)]
pub(crate) struct Touch {
    /// The most fingers that were down at once.
    pub(crate) fingers: u8,
    /// From the moment they were all down to the first one lifting.
    pub(crate) lasted_ms: f64,
    /// From the first to the last report away from the landing place, if any.
    pub(crate) moved_for_ms: Option<f64>,
    /// The way from the landing place to the end, if the positions are known.
    pub(crate) way: Option<Point>,
    /// The longest distance from the landing place at any time.
    pub(crate) furthest: f32,
}

/// Something worth telling happened.
#[derive(Debug, PartialEq)]
pub(crate) enum Moment {
    /// Enough fingers for a gesture are down.
    Landed,
    /// The first finger lifted.
    Ended(Touch),
    /// No finger is left.
    Released,
}

#[derive(Debug)]
pub(crate) struct TouchTracker {
    state: State,
    movement_begins_at: f32,
}

#[derive(Debug)]
enum State {
    Waiting,
    Down(Hand),
    Over,
}

/// All fingers together, treated as one point: their middle.
#[derive(Debug)]
struct Hand {
    fingers: u8,
    landed_at: f64,
    start: Option<Point>,
    last: Option<Point>,
    furthest: f32,
    /// First and last report away from the landing place.
    moved: Option<(f64, f64)>,
}

impl TouchTracker {
    pub(crate) fn new(movement_begins_at: f32) -> Self {
        Self {
            state: State::Waiting,
            movement_begins_at,
        }
    }

    /// Starts anew, as if no finger were down.
    pub(crate) fn reset(&mut self) {
        self.state = State::Waiting;
    }

    pub(crate) fn follow(&mut self, now: f64, fingers: u8, points: &[Point]) -> Option<Moment> {
        if fingers == 0 {
            self.state = State::Waiting;
            return Some(Moment::Released);
        }
        match &mut self.state {
            State::Waiting if fingers >= FEWEST_FINGERS => {
                self.state = State::Down(Hand::landed(now, fingers, points));
                Some(Moment::Landed)
            }
            // One more finger: the touch begins again with it.
            State::Down(hand) if fingers > hand.fingers => {
                *hand = Hand::landed(now, fingers, points);
                None
            }
            State::Down(hand) if fingers == hand.fingers => {
                hand.moved_to(now, points, self.movement_begins_at);
                None
            }
            State::Down(hand) => {
                let touch = hand.summary(now);
                self.state = State::Over;
                Some(Moment::Ended(touch))
            }
            State::Waiting | State::Over => None,
        }
    }
}

impl Hand {
    fn landed(now: f64, fingers: u8, points: &[Point]) -> Self {
        let middle = middle(points);
        Self {
            fingers,
            landed_at: now,
            start: middle,
            last: middle,
            furthest: 0.0,
            moved: None,
        }
    }

    fn moved_to(&mut self, now: f64, points: &[Point], movement_begins_at: f32) {
        let (Some(start), Some(here)) = (self.start, middle(points)) else {
            return;
        };
        self.last = Some(here);
        let distance = way(start, here).length();
        self.furthest = self.furthest.max(distance);
        if distance >= movement_begins_at {
            let first = self.moved.map_or(now, |(first, _)| first);
            self.moved = Some((first, now));
        }
    }

    fn summary(&self, now: f64) -> Touch {
        Touch {
            fingers: self.fingers,
            lasted_ms: now - self.landed_at,
            moved_for_ms: self.moved.map(|(first, last)| last - first),
            way: self.start.zip(self.last).map(|(from, to)| way(from, to)),
            furthest: self.furthest,
        }
    }
}

impl Point {
    fn length(self) -> f32 {
        (self.x * self.x + self.y * self.y).sqrt()
    }
}

fn way(from: Point, to: Point) -> Point {
    Point {
        x: to.x - from.x,
        y: to.y - from.y,
    }
}

/// The average position, leaving out fingers that are beyond the edge.
fn middle(points: &[Point]) -> Option<Point> {
    let on_the_pad = |p: &&Point| (0.0..=1.0).contains(&p.x) && (0.0..=1.0).contains(&p.y);
    let mut count = 0.0;
    let mut sum = Point { x: 0.0, y: 0.0 };
    for point in points.iter().filter(on_the_pad) {
        sum.x += point.x;
        sum.y += point.y;
        count += 1.0;
    }
    (count > 0.0).then_some(Point {
        x: sum.x / count,
        y: sum.y / count,
    })
}
