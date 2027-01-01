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
    /// How much further or less far than their middle one of the fingers went,
    /// at the most. About 0 if they all went the same way together, large if
    /// they moved apart or towards each other.
    pub(crate) apart: f32,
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
    /// No finger is left, and all lifted within one report. So nobody can say
    /// what the touch was.
    Lost,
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
    /// The single fingers, where they landed and where they are now.
    each_at_start: Vec<Point>,
    each_at_last: Vec<Point>,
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
            let before = std::mem::replace(&mut self.state, State::Waiting);
            return Some(match before {
                State::Down(_) => Moment::Lost,
                State::Waiting | State::Over => Moment::Released,
            });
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
            each_at_start: on_the_pad(points).collect(),
            each_at_last: on_the_pad(points).collect(),
            furthest: 0.0,
            moved: None,
        }
    }

    fn moved_to(&mut self, now: f64, points: &[Point], movement_begins_at: f32) {
        let (Some(start), Some(here)) = (self.start, middle(points)) else {
            return;
        };
        self.last = Some(here);
        // Without all of them nobody can say who is missing.
        if on_the_pad(points).count() == self.each_at_start.len() {
            self.each_at_last.clear();
            self.each_at_last.extend(on_the_pad(points));
        }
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
            apart: apart(&self.each_at_start, &self.each_at_last),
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

/// How far the finger that differs the most is from going the way of all.
///
/// A trackpad need not name the fingers in the same order each time. So the
/// lowest finger at the start is compared with the lowest at the end, and so on,
/// and the same from left to right.
fn apart(from: &[Point], to: &[Point]) -> f32 {
    let along = |position: fn(&Point) -> f32| {
        let sorted = |points: &[Point]| {
            let mut all: Vec<f32> = points.iter().map(position).collect();
            all.sort_by(f32::total_cmp);
            all
        };
        let ways: Vec<f32> = sorted(to)
            .iter()
            .zip(sorted(from))
            .map(|(to, from)| to - from)
            .collect();
        let middle = ways.iter().sum::<f32>() / ways.len() as f32;
        let differs = ways.iter().map(|way| (way - middle).abs());
        differs.fold(0.0, f32::max)
    };
    along(|p| p.x).max(along(|p| p.y))
}

/// Leaves out fingers that are beyond the edge.
fn on_the_pad(points: &[Point]) -> impl Iterator<Item = Point> {
    let is_on = |p: &Point| (0.0..=1.0).contains(&p.x) && (0.0..=1.0).contains(&p.y);
    points.iter().copied().filter(is_on)
}

/// The average position of the fingers on the trackpad.
fn middle(points: &[Point]) -> Option<Point> {
    let mut count = 0.0;
    let mut sum = Point { x: 0.0, y: 0.0 };
    for point in on_the_pad(points) {
        sum.x += point.x;
        sum.y += point.y;
        count += 1.0;
    }
    (count > 0.0).then_some(Point {
        x: sum.x / count,
        y: sum.y / count,
    })
}
