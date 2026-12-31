//! What each gesture does, with two different settings.

mod support;

use input_core::Settings;
use support::*;

/// Touches with their start times, then the result with the defaults, then with
/// `other_settings`.
type Row = (&'static str, Vec<(f64, Touch)>, &'static str, &'static str);

fn one(touch: Touch) -> Vec<(f64, Touch)> {
    vec![(0.0, touch)]
}

#[rustfmt::skip]
fn table() -> Vec<Row> {
    let pinch = |spread| one(Touch { spread, ..hold(4, 300.0) });
    let nothing = "nothing";
    vec![
        ("4 fingers, 1 tap", one(tap(4)), "tap 4F x1 -> new_tab", "tap 4F x1 -> copy"),
        ("4 fingers, 2 taps", vec![(0.0, tap(4)), (180.0, tap(4))], "tap 4F x2 -> close_tab", "tap 4F x2 -> refresh_page"),
        ("4 fingers, 3 taps", vec![(0.0, tap(4)), (180.0, tap(4)), (360.0, tap(4))], "tap 4F x3 -> reopen_tab", nothing),
        ("3 fingers, 1 tap", one(tap(3)), "tap 3F x1 -> search_google", "tap 3F x1 -> search_google"),
        ("5 fingers, 1 tap", one(tap(5)), nothing, "tap 5F x1 -> spotlight"),
        ("6 fingers, 1 tap", one(tap(6)), nothing, nothing),
        ("two taps far apart", vec![(0.0, tap(4)), (500.0, tap(4))],
            "tap 4F x1 -> new_tab; tap 4F x1 -> new_tab", "tap 4F x1 -> copy; tap 4F x1 -> copy"),
        ("taps with 4, then 3 fingers", vec![(0.0, tap(4)), (150.0, tap(3))], "tap 3F x1 -> search_google", "tap 3F x1 -> search_google"),

        ("3 fingers up", one(up(3)), "swipe 3F up -> mission_control", "swipe 3F up -> mission_control"),
        ("3 fingers down", one(down(3)), "swipe 3F down -> app_expose", "swipe 3F down -> app_expose"),
        ("4 fingers up", one(up(4)), "swipe 4F up -> new_tab", "swipe 4F up -> new_tab"),
        ("4 fingers down", one(down(4)), "swipe 4F down -> close_tab", "swipe 4F down -> close_tab"),
        ("5 fingers up", one(up(5)), nothing, nothing),
        ("a flick within two reports", one(swipe(4, 0.0, 0.2, 16.0)), "swipe 4F up -> new_tab", "swipe 4F up -> new_tab"),
        ("a slow swipe", one(swipe(3, 0.0, 0.25, 2000.0)), "swipe 3F up -> mission_control", "swipe 3F up -> mission_control"),
        ("a swipe slower than 3 s", one(swipe(3, 0.0, 0.25, 3500.0)), nothing, nothing),
        ("a swipe of 7 %", one(swipe(3, 0.0, 0.07, 240.0)), nothing, nothing),
        ("a swipe of 9 %", one(swipe(3, 0.0, 0.09, 240.0)), "swipe 3F up -> mission_control", "swipe 3F up -> mission_control"),
        ("to the side", one(swipe(4, 0.25, 0.0, 240.0)), nothing, nothing),
        ("up, but too slanted", one(swipe(4, 0.18, 0.25, 240.0)), nothing, nothing),
        ("up, slightly slanted", one(swipe(4, 0.15, 0.25, 240.0)), "swipe 4F up -> new_tab", "swipe 4F up -> new_tab"),

        ("resting 4 fingers", one(hold(4, 600.0)), nothing, nothing),
        ("a tap of 16 ms is too short", one(hold(4, 16.0)), nothing, nothing),
        ("a tap of 24 ms", one(hold(4, 24.0)), "tap 4F x1 -> new_tab", "tap 4F x1 -> copy"),
        ("a tap of 112 ms", one(hold(4, 112.0)), "tap 4F x1 -> new_tab", "tap 4F x1 -> copy"),
        ("a tap of 120 ms", one(hold(4, 120.0)), "tap 4F x1 -> new_tab", "tap 4F x1 -> copy"),
        ("a tap of 128 ms is too long", one(hold(4, 128.0)), nothing, nothing),
        ("a tap that slides 2 %", one(swipe(4, 0.02, 0.0, 64.0)), "tap 4F x1 -> new_tab", "tap 4F x1 -> copy"),
        ("a tap that slides 4 %", one(swipe(4, 0.04, 0.0, 64.0)), nothing, nothing),
        ("scrolling with 2 fingers", one(swipe(2, 0.0, 0.3, 400.0)), nothing, nothing),
        ("moving 1 finger", one(swipe(1, 0.3, 0.0, 400.0)), nothing, nothing),
        ("pinching", pinch(0.4), nothing, nothing),
        ("spreading", pinch(1.8), nothing, nothing),
    ]
}

#[test]
fn every_gesture_does_what_the_table_says() {
    for (name, touches, defaults, others) in table() {
        assert_eq!(
            result(&Settings::default(), &touches),
            defaults,
            "{name}, defaults"
        );
        assert_eq!(
            result(&other_settings(), &touches),
            others,
            "{name}, other settings"
        );
    }
}

#[test]
fn a_tap_of_120_ms_counts_however_long_the_mac_has_been_running() {
    // Times in seconds cannot be written exactly, so 120 ms come out as
    // slightly more or less, depending on when they begin.
    for i in 0..5000 {
        let landed = 1000.0 + f64::from(i) * 97.003;
        let mut player = Player::new(Settings::default());
        player.rest(landed * 1000.0, 4);
        player.rest((landed + 0.12) * 1000.0, 3);
        player.rest((landed + 0.128) * 1000.0, 0);
        player.wait_until(landed * 1000.0 + 5000.0);
        assert_eq!(player.summary(), "tap 4F x1 -> new_tab", "{landed}");
    }
}

#[test]
fn a_group_that_is_off_does_nothing() {
    let mut settings = Settings::default();
    settings.taps.four.enabled = false;
    settings.swipes.three.enabled = false;
    assert_eq!(result(&settings, &one(tap(4))), "nothing");
    assert_eq!(result(&settings, &one(up(3))), "nothing");
    assert_eq!(result(&settings, &one(up(4))), "swipe 4F up -> new_tab");
}

#[test]
fn the_window_decides_whether_two_taps_belong_together() {
    for window in [150.0, 300.0, 350.0, 1000.0] {
        let mut settings = other_settings();
        settings.taps.window_ms = window;
        let lifted_after = |ms: f64| [(0.0, tap(4)), (ms, tap(4))];
        for ms in 1..=6 {
            let ms = f64::from(ms);
            let inside = result(&settings, &lifted_after(window - ms));
            assert_eq!(inside, "tap 4F x2 -> refresh_page", "{window} - {ms}");
            let outside = result(&settings, &lifted_after(window + ms));
            assert_eq!(outside, "tap 4F x1 -> copy", "{window} + {ms}");
        }
    }
}

#[test]
fn the_edge_of_the_window_counts_however_long_the_mac_has_been_running() {
    for i in 0..5000 {
        let landed = 1000.0 + f64::from(i) * 97.003;
        let mut player = Player::new(other_settings());
        // Two taps whose last fingers lift exactly 0.3 s apart.
        for begin in [0.0, 0.3] {
            for (after, fingers) in [(0.0, 4), (0.064, 3), (0.072, 0)] {
                player.rest((landed + begin + after) * 1000.0, fingers);
            }
        }
        player.wait_until(landed * 1000.0 + 5000.0);
        assert_eq!(player.summary(), "tap 4F x2 -> refresh_page", "{landed}");
    }
}

#[test]
fn a_window_that_makes_no_sense_is_brought_within_its_limits() {
    // 0.15 s and 1 s are the limits, 0.35 s the default.
    for (window, still_inside) in [(0.0, 150.0), (f64::INFINITY, 1000.0), (f64::NAN, 350.0)] {
        let mut settings = other_settings();
        settings.taps.window_ms = window;
        let mut player = Player::new(settings);
        player.play(1000.0, &tap(4));
        player.wait_until(1000.0 + TAP + still_inside - 1.0);
        assert_eq!(player.summary(), "nothing", "{window}");
        player.wait_until(1000.0 + TAP + still_inside);
        assert_eq!(player.summary(), "tap 4F x1 -> copy", "{window}");
    }
}
