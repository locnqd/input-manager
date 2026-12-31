//! What the fingers did, once that is certain.

/// The way a swipe went.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Direction {
    /// Away from the user.
    Up,
    /// Towards the user.
    Down,
}

/// A recognised gesture.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Gesture {
    /// `count` taps in a row, each with `fingers` fingers.
    Tap {
        /// 3, 4 or 5.
        fingers: u8,
        /// 1, 2 or 3.
        count: u8,
    },
    /// All fingers moved together.
    Swipe {
        /// 3 or 4.
        fingers: u8,
        /// Where they went.
        direction: Direction,
    },
}
