//! Where the gestures differ from MacGesture 4.5.3 because the user wanted it.
//! `docs/dev/reference/quirks.md` lists these places.

mod support;

use input_core::{Frame, Point};
use support::*;

/// Fingers that each go their own way: where they land, and how far up they
/// move. They lift one by one, and change places in the list on the way, as a
/// trackpad may do.
fn each_its_own_way(at: f64, ms: f64, fingers: &[(f32, f32, f32)]) -> String {
    let mut player = Player::new(other_settings());
    let steps = (ms / STEP).round() as i32;
    let count = fingers.len();
    let mut send = |after, left: usize, progress: f32, turned| {
        let mut points: Vec<Point> = fingers[..left]
            .iter()
            .map(|(x, y, way)| Point {
                x: *x,
                y: y + way * progress,
            })
            .collect();
        points.rotate_left(turned % left.max(1));
        let frame = Frame {
            device: 0,
            fingers: left as i32,
            points: &points,
        };
        player.touch(at + after, frame);
    };
    for i in 0..=steps {
        let progress = i as f32 / steps as f32;
        send(f64::from(i) * STEP, count, progress, i as usize);
    }
    let end = f64::from(steps) * STEP;
    send(end + 8.0, 1, 1.0, 0);
    send(end + 16.0, 0, 1.0, 0);
    player.wait_until(60_000.0);
    player.summary()
}

/// The thumb below, moving `thumb`, the others above it, moving `others`.
fn hand(fingers: usize, thumb: f32, others: f32) -> Vec<(f32, f32, f32)> {
    let above = (1..fingers).map(|i| (0.3 + 0.1 * i as f32, 0.6, others));
    std::iter::once((0.4, 0.3, thumb)).chain(above).collect()
}

fn slow(fingers: usize, thumb: f32, others: f32) -> String {
    each_its_own_way(1000.0, 320.0, &hand(fingers, thumb, others))
}

// Pinching

#[test]
fn a_pinch_is_no_swipe_even_if_the_thumb_rests() {
    for fingers in [3, 4] {
        for (thumb, others) in [(0.0, -0.2), (0.0, 0.2), (0.1, -0.25), (-0.1, 0.25)] {
            let did = slow(fingers, thumb, others);
            assert_eq!(did, "nothing", "{fingers} fingers, {thumb}, {others}");
        }
    }
}

#[test]
fn a_swipe_counts_if_all_fingers_go_the_same_way_together() {
    // One finger may fall behind: here the thumb goes half as far.
    for thumb in [-0.2, -0.1] {
        assert_eq!(slow(4, thumb, -0.2), "swipe 4F down -> close_tab");
        assert_eq!(slow(4, -thumb, 0.2), "swipe 4F up -> new_tab");
        assert_eq!(slow(3, thumb, -0.2), "swipe 3F down -> app_expose");
    }
    // A quarter as far is too little.
    assert_eq!(slow(3, -0.05, -0.2), "nothing");
    assert_eq!(slow(4, 0.05, 0.2), "nothing");
}

#[test]
fn a_finger_that_leaves_the_edge_does_not_turn_a_swipe_into_a_pinch() {
    let mut fingers = hand(4, -0.3, -0.3);
    fingers[0] = (0.4, 0.1, -0.15);
    let did = each_its_own_way(1000.0, 320.0, &fingers);
    assert_eq!(did, "swipe 4F down -> close_tab");
}

#[test]
fn a_quick_pinch_is_no_tap() {
    // The middle of all fingers stays where it is.
    let did = each_its_own_way(1000.0, 80.0, &hand(4, 0.15, -0.05));
    assert_eq!(did, "nothing");
}

// Late taps

/// What ran at which time, counted from the first finger.
fn log(until: f64, touches: &[(f64, Touch)]) -> Vec<(f64, String)> {
    let mut player = Player::new(other_settings());
    for (at, touch) in touches {
        player.play(1000.0 + at, touch);
    }
    player.wait_until(1000.0 + until);
    let actions = player.actions();
    actions.map(|(at, did)| (at - 1000.0, did)).collect()
}

fn only(at: f64, did: &str) -> Vec<(f64, String)> {
    vec![(at, did.into())]
}

#[test]
fn a_tap_never_acts_after_a_touch_that_was_lost() {
    let lost = Touch {
        lifting: vec![(0.0, 0)],
        ..tap(4)
    };
    for next in [500.0, 30_000.0] {
        let touches = [(0.0, tap(4)), (150.0, lost.clone()), (next, hold(3, 400.0))];
        assert_eq!(log(60_000.0, &touches), []);
    }
}

#[test]
fn a_tap_does_not_act_if_fingers_rest_for_long_after_it() {
    let copy = "tap 4F x1 -> copy";
    // The window closes at 388. The fingers rest until 1108 or 1608.
    let touches = |ms| [(0.0, tap(4)), (200.0, hold(4, ms))];
    assert_eq!(log(9000.0, &touches(900.0)), only(1108.0, copy));
    assert_eq!(log(9000.0, &touches(1400.0)), []);
}

#[test]
fn a_tap_does_not_act_if_the_alarm_rings_much_too_late() {
    use input_core::{Command, Core, Event};
    for (rings_at, acts) in [(1300.0, true), (2500.0, false)] {
        let mut core = Core::new(other_settings());
        for (after, fingers, points) in tap(4).frames() {
            let points = &points;
            let frame = Frame {
                device: 0,
                fingers,
                points,
            };
            let at_ms = 1000.0 + after;
            core.handle(Event::Touch { at_ms, frame });
        }
        let at_ms = 1000.0 + rings_at;
        let said = core.handle(Event::Wake { at_ms });
        let did = |c: &Command| matches!(c, Command::RunAction { .. });
        assert_eq!(said.iter().any(did), acts, "{rings_at}");
    }
}
