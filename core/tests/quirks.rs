//! Behaviour that may surprise, taken over from MacGesture 4.5.3 on purpose.
//! `docs/dev/reference/quirks.md` explains each one under the same number.
//! Numbers 1, 4 and 13 are gone: see `not_as_in_macgesture.rs`.

mod support;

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

/// As quick as a tap, but it goes 13 % of the trackpad.
fn flick(x: f32, y: f32) -> Touch {
    swipe(4, x, y, 104.0)
}

#[test]
fn quirk_2_a_tap_that_slides_is_a_swipe() {
    let sliding = flick(-0.04, -0.13);
    // Alone, and as the second tap of two. It acts at the first lift.
    let close = "swipe 4F down -> close_tab";
    let alone = times(&[(0.0, sliding.clone())]);
    assert_eq!(alone, [(112.0, close.into())]);
    let second = times(&[(0.0, tap(4)), (180.0, sliding)]);
    assert_eq!(second, [(292.0, close.into())]);
}

#[test]
fn quirk_2_fingers_that_stay_after_a_flick_change_nothing() {
    for left in [1, 2, 3] {
        let staying = Touch {
            lifting: vec![(0.0, left), (10_000.0, 0)],
            ..flick(0.0, -0.13)
        };
        let did = times(&[(0.0, staying)]);
        assert_eq!(
            did,
            [(112.0, "swipe 4F down -> close_tab".into())],
            "{left}"
        );
    }
}

#[test]
fn quirk_2_two_flicks_are_two_swipes() {
    let (up, down) = (flick(0.0, 0.13), flick(0.0, -0.13));
    let new = "swipe 4F up -> new_tab";
    let close = "swipe 4F down -> close_tab";
    for (first, second, did) in [
        (&up, &up, [new, new]),
        (&down, &down, [close, close]),
        (&up, &down, [new, close]),
        (&down, &up, [close, new]),
    ] {
        let times = times(&[(0.0, first.clone()), (180.0, second.clone())]);
        assert_eq!(times, [(112.0, did[0].into()), (292.0, did[1].into())]);
    }
    let sideways = [(0.0, flick(0.13, 0.0)), (180.0, flick(0.13, 0.0))];
    assert_eq!(times(&sideways), []);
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
    // The third tap lifts all fingers within one report, see quirk 14.
    let mut touches = three([88.0, 268.0, 448.0]);
    touches[2].1.lifting = vec![(0.0, 0)];
    assert_eq!(result(&other_settings(), &touches), "nothing");
}

#[test]
fn quirk_5_a_second_tap_on_the_edge_of_the_window_counts() {
    // Last finger up after 88 ms, and again exactly 300 ms later.
    let touches = [(0.0, tap(4)), (300.0, tap(4))];
    assert_eq!(
        result(&other_settings(), &touches),
        "tap 4F x2 -> refresh_page"
    );
}

#[test]
fn quirk_6_a_second_tap_that_lifts_too_late_swallows_the_first() {
    // Lands 262 ms after the first tap, lifts 350 ms after it.
    let touches = [(0.0, tap(4)), (350.0, tap(4))];
    assert_eq!(result(&other_settings(), &touches), "tap 4F x1 -> copy");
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

#[test]
fn quirk_14_lifting_all_fingers_within_one_report_loses_the_gesture() {
    for touch in [tap(4), up(4)] {
        let at_once = Touch {
            lifting: vec![(0.0, 0)],
            ..touch
        };
        assert_eq!(result(&other_settings(), &[(0.0, at_once)]), "nothing");
    }
}
