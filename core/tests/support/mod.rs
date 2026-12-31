//! Made-up touches for the tests. All times are in milliseconds.
#![allow(dead_code)] // each test file uses only a part

mod player;

pub use player::Player;

use input_core::{Action, Frame, Point, Settings};

/// The trackpad reports this often.
pub const STEP: f64 = 8.0;
/// From the first finger down to the last one up, for [`tap`].
pub const TAP: f64 = 88.0;

/// The defaults, with other actions than the app comes with: two taps with four
/// fingers do something, three do not.
pub fn other_settings() -> Settings {
    let mut settings = Settings::default();
    settings.taps.window_ms = 300.0;
    settings.taps.four.actions = [Action::Copy, Action::RefreshPage, Action::None];
    settings.taps.five.enabled = true;
    settings.taps.five.actions[0] = Action::Spotlight;
    settings
}

/// One touch, from the first finger down to the last one up.
#[derive(Clone)]
pub struct Touch {
    /// The most fingers that are down.
    pub fingers: i32,
    /// How long they are all down.
    pub hold: f64,
    /// How far they all move meanwhile.
    pub way: (f32, f32),
    /// How far apart they are at the end, compared with the beginning.
    pub spread: f32,
    /// Fingers left, and how long after the first one lifted.
    pub lifting: Vec<(f64, i32)>,
}

pub fn hold(fingers: i32, hold: f64) -> Touch {
    let lifting = match fingers {
        1 | 2 => vec![(0.0, 0)],
        n => vec![(0.0, n - 1), (STEP, 1), (2.0 * STEP, 0)],
    };
    Touch {
        fingers,
        hold,
        way: (0.0, 0.0),
        spread: 1.0,
        lifting,
    }
}

pub fn tap(fingers: i32) -> Touch {
    hold(fingers, 64.0)
}

pub fn swipe(fingers: i32, x: f32, y: f32, ms: f64) -> Touch {
    Touch {
        way: (x, y),
        ..hold(fingers, ms)
    }
}

pub fn up(fingers: i32) -> Touch {
    swipe(fingers, 0.0, 0.25, 240.0)
}

pub fn down(fingers: i32) -> Touch {
    swipe(fingers, 0.0, -0.25, 240.0)
}

/// `fingers` points next to each other around the middle of the trackpad.
pub fn points(fingers: i32) -> Vec<Point> {
    spread_points(fingers, fingers, (0.0, 0.0), 1.0)
}

fn spread_points(shown: i32, of: i32, moved: (f32, f32), spread: f32) -> Vec<Point> {
    let point = |i: i32| Point {
        x: 0.5 + moved.0 + (i as f32 - (of - 1) as f32 / 2.0) * 0.12 * spread,
        y: 0.5 + moved.1 + if i % 2 == 0 { 0.02 } else { -0.02 } * spread,
    };
    (0..shown).map(point).collect()
}

impl Touch {
    /// The frames of this touch: time since its first frame, fingers, points.
    pub fn frames(&self) -> Vec<(f64, i32, Vec<Point>)> {
        let mut frames = Vec::new();
        let mut frame = |at, shown, progress: f32| {
            let moved = |way: f32| way * (progress - 0.5);
            let moved = (moved(self.way.0), moved(self.way.1));
            let spread = 1.0 + (self.spread - 1.0) * progress;
            frames.push((at, shown, spread_points(shown, self.fingers, moved, spread)));
        };
        // Fingers never land all at once.
        let landed = if self.fingers > 2 { STEP } else { 0.0 };
        if landed > 0.0 {
            frame(0.0, 2, 0.0);
        }
        let count = (self.hold / STEP).round() as i32;
        for i in 0..count {
            let progress = i as f32 / (count - 1).max(1) as f32;
            frame(landed + f64::from(i) * STEP, self.fingers, progress);
        }
        for (after, left) in &self.lifting {
            frame(landed + self.hold + after, *left, 1.0);
        }
        frames
    }
}

impl Player {
    /// Plays a touch whose first finger lands at `at`.
    pub fn play(&mut self, at: f64, touch: &Touch) {
        self.play_on(0, at, touch);
    }

    /// The same on the trackpad with this number.
    pub fn play_on(&mut self, device: u64, at: f64, touch: &Touch) {
        for (after, fingers, points) in touch.frames() {
            let points = &points;
            self.touch(
                at + after,
                Frame {
                    device,
                    fingers,
                    points,
                },
            );
        }
    }

    /// Hands in one frame of `fingers` fingers at rest.
    pub fn rest(&mut self, at: f64, fingers: i32) {
        let points = &points(fingers);
        self.touch(
            at,
            Frame {
                device: 0,
                fingers,
                points,
            },
        );
    }

    /// The actions without their times, such as `tap 4F x1 -> paste; ...`.
    pub fn summary(&self) -> String {
        let actions: Vec<String> = self.actions().map(|(_, action)| action).collect();
        if actions.is_empty() {
            "nothing".into()
        } else {
            actions.join("; ")
        }
    }
}

/// Plays touches that begin at the given times, waits, and names the actions.
pub fn result(settings: &Settings, touches: &[(f64, Touch)]) -> String {
    let mut player = Player::new(settings.clone());
    for (at, touch) in touches {
        player.play(1000.0 + at, touch);
    }
    player.wait_until(60_000.0);
    player.summary()
}
