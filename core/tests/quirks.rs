//! Behaviour that may surprise, taken over from MacGesture 4.5.3 on purpose.
//! `docs/dev/reference/quirks.md` explains each one under the same number.

mod support;

use input_core::{Frame, Point};
use support::*;

/// When each action ran, counted from the first finger of the first touch.
fn times(touches: &[(f64, Touch)]) -> Vec<(f64, String)> {
    let mut player = Player::new(other_settings());
    for (at, touch) in touches {
        player.play(1000.0 + at, touch);
    }
    player.wait_until(60_000.0);
    player
        .actions()
        .map(|(at, action)| (at - 1000.0, action))
        .collect()
}

/// Four fingers at rest, but the three upper ones move from `from` to `to`. The
/// thumb stays where it is.
fn pinch(player: &mut Player, at: f64, from: f32, to: f32) {
    let steps = 40;
    for i in 0..=steps {
        let y = from + (to - from) * i as f32 / steps as f32;
        let points = [(0.4, 0.3), (0.4, y), (0.5, y), (0.6, y)].map(|(x, y)| Point { x, y });
        // The last finger to land is the first to lift.
        for (after, fingers) in [(0.0, 4), (8.0, 3), (16.0, 0)] {
            if fingers == 4 || i == steps {
                let points = &points[..fingers];
                let frame = Frame {
                    device: 0,
                    fingers: fingers as i32,
                    points,
                };
                player.touch(at + f64::from(i) * STEP + after, frame);
            }
        }
    }
}

#[test]
fn quirk_1_pinching_with_the_thumb_at_rest_is_a_swipe() {
    // Three of four fingers move 15 %, so the middle moves 11 %.
    let mut player = Player::new(other_settings());
    pinch(&mut player, 1000.0, 0.7, 0.55);
    pinch(&mut player, 3000.0, 0.7, 0.55);
    assert_eq!(
        player.summary(),
        "swipe 4F down -> close_tab; swipe 4F down -> close_tab"
    );
    let mut player = Player::new(other_settings());
    pinch(&mut player, 1000.0, 0.55, 0.7);
    assert_eq!(player.summary(), "swipe 4F up -> new_tab");
    // They move 10 %, so the middle moves 7.5 %: not enough.
    let mut player = Player::new(other_settings());
    pinch(&mut player, 1000.0, 0.7, 0.6);
    assert_eq!(player.summary(), "nothing");
}

#[test]
fn quirk_2_a_tap_that_slides_is_a_swipe() {
    let sliding = swipe(4, -0.04, -0.13, 104.0);
    // Alone, and as the second tap of two.
    let alone = [(0.0, sliding.clone())];
    let second = [(0.0, tap(4)), (180.0, sliding)];
    for touches in [&alone[..], &second[..]] {
        assert_eq!(
            result(&other_settings(), touches),
            "swipe 4F down -> close_tab"
        );
    }
}

#[test]
fn quirk_3_three_taps_depend_on_when_each_one_ends() {
    let three = |ends: [f64; 3]| ends.map(|end| (end - TAP, tap(4)));
    for (ends, expected) in [
        ([88.0, 268.0, 448.0], "nothing"),
        ([88.0, 418.0, 658.0], "tap 4F x2 -> refresh_page"),
        ([88.0, 428.0, 768.0], "tap 4F x1 -> copy"),
        ([88.0, 428.0, 868.0], "tap 4F x1 -> copy; tap 4F x1 -> copy"),
    ] {
        assert_eq!(
            result(&other_settings(), &three(ends)),
            expected,
            "{ends:?}"
        );
    }
    // The third tap lifts all fingers within one report, see quirk 6.
    let mut touches = three([88.0, 268.0, 448.0]);
    touches[2].1.lifting = vec![(0.0, 0)];
    assert_eq!(result(&other_settings(), &touches), "nothing");
}

#[test]
fn quirk_4_a_second_tap_on_the_edge_of_the_window_counts() {
    // Last finger up after 88 ms, and again exactly 300 ms later.
    let touches = [(0.0, tap(4)), (300.0, tap(4))];
    assert_eq!(
        result(&other_settings(), &touches),
        "tap 4F x2 -> refresh_page"
    );
}

#[test]
fn quirk_5_a_second_tap_that_lifts_too_late_swallows_the_first() {
    // Lands 262 ms after the first tap, lifts 350 ms after it.
    let touches = [(0.0, tap(4)), (350.0, tap(4))];
    assert_eq!(result(&other_settings(), &touches), "tap 4F x1 -> copy");
}

#[test]
fn quirk_6_lifting_all_fingers_within_one_report_loses_the_gesture() {
    for touch in [tap(4), up(4)] {
        let at_once = Touch {
            lifting: vec![(0.0, 0)],
            ..touch
        };
        assert_eq!(result(&other_settings(), &[(0.0, at_once)]), "nothing");
    }
}

#[test]
fn quirk_6_such_a_touch_holds_up_the_tap_before_it() {
    let lost = Touch {
        lifting: vec![(0.0, 0)],
        ..tap(4)
    };
    // The first tap waits for as long as nothing else happens ...
    let mut player = Player::new(other_settings());
    player.play(1000.0, &tap(4));
    player.play(1150.0, &lost);
    player.wait_until(30_000.0);
    assert_eq!(player.summary(), "nothing");
    // ... and comes out when the next touch turns out to be no tap.
    player.play(30_000.0, &hold(3, 400.0));
    assert_eq!(player.summary(), "tap 4F x1 -> copy");
}

#[test]
fn quirk_7_fingers_that_lift_one_by_one_still_make_a_tap() {
    let one_by_one = vec![(0.0, 3), (40.0, 2), (80.0, 1), (120.0, 0)];
    let touch = Touch {
        lifting: one_by_one,
        ..tap(4)
    };
    // The window begins with the last finger: 72 + 120 + 300.
    assert_eq!(
        times(&[(0.0, touch)]),
        [(492.0, "tap 4F x1 -> copy".into())]
    );
}

#[test]
fn quirk_8_three_taps_do_nothing_when_only_one_and_two_are_set() {
    let touches = [(0.0, tap(4)), (180.0, tap(4)), (360.0, tap(4))];
    assert_eq!(result(&other_settings(), &touches), "nothing");
}

#[test]
fn quirk_9_what_needs_no_waiting_happens_at_the_first_lift() {
    let search = |at| (at, "tap 3F x1 -> search_google".to_string());
    // 8 ms until all fingers are down, then 64 ms.
    assert_eq!(
        times(&[(0.0, tap(3)), (180.0, tap(3))]),
        [search(72.0), search(252.0)]
    );
    assert_eq!(
        times(&[(0.0, up(4))]),
        [(248.0, "swipe 4F up -> new_tab".into())]
    );
}

#[test]
fn quirk_10_a_touch_that_is_no_tap_lets_the_tap_before_it_through() {
    // The window closes at 88 + 300 = 388 ms, while four fingers rest until 646.
    let touches = [(0.0, tap(4)), (238.0, hold(4, 400.0))];
    assert_eq!(times(&touches), [(646.0, "tap 4F x1 -> copy".into())]);
    // It is over before the window closes: the tap waits for the window.
    let touches = [(0.0, tap(4)), (100.0, hold(4, 160.0))];
    assert_eq!(times(&touches), [(388.0, "tap 4F x1 -> copy".into())]);
}

#[test]
fn quirk_11_a_swipe_or_another_tap_swallows_the_tap_before_it() {
    let swipe = [(0.0, tap(4)), (188.0, up(4))];
    assert_eq!(result(&other_settings(), &swipe), "swipe 4F up -> new_tab");
    let other = [(0.0, tap(4)), (188.0, tap(3))];
    assert_eq!(
        result(&other_settings(), &other),
        "tap 3F x1 -> search_google"
    );
}
