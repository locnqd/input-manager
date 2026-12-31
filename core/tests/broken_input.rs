//! Touch data that is wrong, incomplete or never ends. The rule: rather no
//! action than a wrong one, and scrolling never stays blocked.

mod support;

use input_core::{Command, Core, Event, Frame, Point, ScrollBlock, Settings};
use support::*;

const UNUSABLE: Command = Command::TouchDataUnusable;

fn count_unusable(player: &Player) -> usize {
    player
        .log
        .iter()
        .filter(|(_, command)| *command == UNUSABLE)
        .count()
}

/// A normal tap still works, so nothing is stuck.
fn assert_still_works(player: &mut Player, at: f64) {
    let before = player.actions().count();
    player.play(at, &tap(4));
    player.wait_until(at + 5000.0);
    let new: Vec<String> = player.actions().skip(before).map(|(_, a)| a).collect();
    assert_eq!(new, ["tap 4F x1 -> new_tab"]);
    assert_eq!(player.blocked(), ScrollBlock::Nothing);
}

/// Frames that cannot be true.
fn strange_frames() -> Vec<(&'static str, i32, Vec<Point>)> {
    let with = |x, y| {
        let mut points = points(4);
        points[1] = Point { x, y };
        points
    };
    vec![
        ("NaN", 4, with(f32::NAN, 0.5)),
        ("infinite", 4, with(0.5, f32::INFINITY)),
        ("minus infinite", 4, with(f32::NEG_INFINITY, 0.5)),
        ("far outside", 4, with(0.5, 7.0)),
        ("all zero", 4, vec![Point { x: 0.0, y: 0.0 }; 4]),
        ("20 fingers", 20, points(20)),
        ("20 fingers without positions", 20, vec![]),
        ("fewer than no fingers", -1, vec![]),
        ("the lowest number", i32::MIN, vec![]),
        ("more positions than fingers", 3, points(4)),
    ]
}

#[test]
fn strange_frames_are_reported_once_and_never_act() {
    for (name, fingers, points) in strange_frames() {
        let mut player = Player::new(Settings::default());
        let frame = Frame {
            device: 0,
            fingers,
            points: &points,
        };
        for i in 0..10 {
            player.touch(1000.0 + f64::from(i) * STEP, frame);
            assert_eq!(
                count_unusable(&player),
                usize::from(i >= 2),
                "{name}, frame {i}"
            );
        }
        player.rest(1080.0, 1);
        player.rest(1088.0, 0);
        player.wait_until(5000.0);
        assert_eq!(player.summary(), "nothing", "{name}");
        assert_still_works(&mut player, 6000.0);
    }
}

#[test]
fn one_strange_frame_spoils_its_touch_and_the_tap_before_it() {
    for (name, fingers, points) in strange_frames() {
        let mut player = Player::new(Settings::default());
        player.play(1000.0, &tap(4));
        for (after, n, good) in tap(4).frames() {
            let at = 1150.0 + after;
            player.touch(
                at,
                Frame {
                    device: 0,
                    fingers: n,
                    points: &good,
                },
            );
            if after == 40.0 {
                player.touch(
                    at + 4.0,
                    Frame {
                        device: 0,
                        fingers,
                        points: &points,
                    },
                );
            }
        }
        player.wait_until(5000.0);
        assert_eq!(player.summary(), "nothing", "{name}");
        assert_eq!(count_unusable(&player), 0, "{name}");
        assert_still_works(&mut player, 6000.0);
    }
}

/// Plays 100 taps. Every `nth` report cannot be true.
fn play_every_nth_strange(nth: usize) -> Player {
    let mut player = Player::new(Settings::default());
    let mut count = 0;
    for i in 0..100 {
        for (after, fingers, points) in tap(4).frames() {
            count += 1;
            let frame = Frame {
                device: 0,
                fingers: if count % nth == 0 { -1 } else { fingers },
                points: &points,
            };
            player.touch(1000.0 + f64::from(i) * 1000.0 + after, frame);
        }
    }
    player
}

#[test]
fn strange_frames_between_good_ones_are_reported_once() {
    for nth in 2..=tap(4).frames().len() {
        let player = play_every_nth_strange(nth);
        assert_eq!(count_unusable(&player), 1, "every {nth}th");
    }
}

#[test]
fn a_strange_frame_now_and_then_is_not_reported() {
    for nth in [30, 50, 500] {
        let player = play_every_nth_strange(nth);
        assert_eq!(count_unusable(&player), 0, "every {nth}th");
    }
}

#[test]
fn gestures_that_never_act_are_always_reported() {
    for nth in 1..100 {
        let player = play_every_nth_strange(nth);
        assert!(
            player.actions().count() > 0 || count_unusable(&player) > 0,
            "every {nth}th"
        );
    }
}

#[test]
fn endless_frames_do_nothing_and_ask_for_few_wake_ups() {
    let mut core = Core::new(Settings::default());
    let points = &points(4);
    let mut commands = 0;
    for i in 0..200_000 {
        let frame = Frame {
            device: 0,
            fingers: 4,
            points,
        };
        let at_ms = f64::from(i) * STEP;
        commands += core.handle(Event::Touch { at_ms, frame }).len();
        commands += core.handle(Event::Wake { at_ms }).len();
    }
    // For each report one end time for the block, after each wake-up one wish,
    // and a few at the beginning.
    assert!(commands <= 400_010, "{commands}");
}

#[test]
fn a_trackpad_that_goes_silent_blocks_nothing_and_does_nothing() {
    for fingers in [1, 2, 3, 4, 5] {
        let mut player = Player::new(Settings::default());
        for i in 0..5 {
            player.rest(1000.0 + f64::from(i) * STEP, fingers);
        }
        player.wait_until(1032.0 + 1000.0);
        assert_eq!(player.blocked(), ScrollBlock::Nothing, "{fingers} fingers");
        // It comes back in the middle of the touch: still no action.
        player.rest(9000.0, fingers);
        player.rest(9008.0, fingers - 1);
        player.rest(9016.0, 0);
        player.wait_until(20_000.0);
        assert_eq!(player.summary(), "nothing", "{fingers} fingers");
        assert_still_works(&mut player, 21_000.0);
    }
}

#[test]
fn another_trackpad_takes_over_from_a_silent_one() {
    let mut player = Player::new(Settings::default());
    player.rest(1000.0, 4);
    player.play_on(7, 5000.0, &tap(4));
    player.wait_until(9000.0);
    assert_eq!(player.summary(), "tap 4F x1 -> new_tab");
}

#[test]
fn two_trackpads_are_not_one_hand() {
    // Both at once, their frames mixed. The one touched first counts.
    let mut player = Player::new(Settings::default());
    let (first, second) = (up(3).frames(), hold(4, 280.0).frames());
    let mut frames: Vec<_> = first.into_iter().map(|f| (1, f)).collect();
    frames.extend(second.into_iter().map(|(at, n, p)| (2, (at + 4.0, n, p))));
    frames.sort_by(|a, b| a.1.0.total_cmp(&b.1.0));
    for (device, (at, fingers, points)) in &frames {
        let (device, fingers) = (*device, *fingers);
        player.touch(
            1000.0 + at,
            Frame {
                device,
                fingers,
                points,
            },
        );
    }
    player.wait_until(5000.0);
    assert_eq!(player.summary(), "swipe 3F up -> mission_control");
}

#[test]
fn resting_fingers_do_not_become_a_tap_when_the_other_trackpad_is_released() {
    let mut player = Player::new(Settings::default());
    let four = &points(4);
    let second = |player: &mut Player, at: f64, fingers: i32| {
        let points = &four[..fingers as usize];
        player.touch(
            at,
            Frame {
                device: 2,
                fingers,
                points,
            },
        );
    };
    player.rest(1000.0, 1);
    second(&mut player, 1010.0, 4);
    player.rest(1500.0, 0);
    // 60 ms are the length of a tap, but the fingers have been there for longer.
    second(&mut player, 1510.0, 4);
    second(&mut player, 1570.0, 3);
    second(&mut player, 1578.0, 0);
    player.wait_until(5000.0);
    assert_eq!(player.summary(), "nothing");
}

#[test]
fn time_that_steps_back_a_little_does_no_harm() {
    let mut player = Player::new(Settings::default());
    for (i, (after, fingers, points)) in tap(4).frames().iter().enumerate() {
        let at = 1000.0 + after - if i % 2 == 0 { 0.0 } else { 10.0 };
        player.touch(
            at,
            Frame {
                device: 0,
                fingers: *fingers,
                points,
            },
        );
    }
    player.wait_until(5000.0);
    assert_eq!(player.summary(), "tap 4F x1 -> new_tab");
}

#[test]
fn a_clock_that_starts_anew_drops_what_was_going_on() {
    let mut core = Core::new(Settings::default());
    let four = &points(4);
    let mut touch = |at_ms, n: i32| {
        let frame = Frame {
            device: 0,
            fingers: n,
            points: &four[..n as usize],
        };
        core.handle(Event::Touch { at_ms, frame })
    };
    touch(1_000_000.0, 4);
    let restarted = touch(50.0, 4);
    assert!(
        restarted.contains(&Command::BlockScroll {
            block: ScrollBlock::Nothing,
            at_most_ms: 0.0
        }),
        "{restarted:?}"
    );
    touch(60.0, 3);
    assert_eq!(touch(70.0, 0), []);
    // From here on, all is well: a tap, one second later.
    touch(1000.0, 4);
    touch(1060.0, 3);
    let after_tap = touch(1070.0, 0);
    assert!(
        after_tap.contains(&Command::WakeAfter { ms: 350.0 }),
        "{after_tap:?}"
    );
}

#[test]
fn a_time_that_is_no_time_never_acts() {
    for bad in [f64::NAN, f64::INFINITY, f64::NEG_INFINITY] {
        let mut core = Core::new(Settings::default());
        let mut said = Vec::new();
        let four = &points(4);
        for fingers in [4, 4, 4, 4, 3, 1, 0] {
            let points = &four[..fingers as usize];
            let frame = Frame {
                device: 0,
                fingers,
                points,
            };
            said.extend(core.handle(Event::Touch { at_ms: bad, frame }));
            said.extend(core.handle(Event::Wake { at_ms: bad }));
        }
        assert_eq!(said, [UNUSABLE]);
    }
}

#[test]
fn a_finger_beyond_the_edge_is_left_out() {
    // It jumps, but it does not count: still a tap.
    let mut player = Player::new(Settings::default());
    for (i, (after, fingers, mut points)) in tap(4).frames().into_iter().enumerate() {
        if points.len() == 4 {
            points[3] = Point {
                x: 1.05,
                y: if i % 2 == 0 { 0.1 } else { 0.9 },
            };
        }
        player.touch(
            1000.0 + after,
            Frame {
                device: 0,
                fingers,
                points: &points,
            },
        );
    }
    player.wait_until(5000.0);
    assert_eq!(player.summary(), "tap 4F x1 -> new_tab");
}

/// Random input, the same in every run. No panic, and no block that stays.
#[test]
fn random_input_never_breaks_the_core() {
    let mut state = 0x9E37_79B9_7F4A_7C15_u64;
    let mut random = |below: u64| {
        state ^= state << 13;
        state ^= state >> 7;
        state ^= state << 17;
        state % below
    };
    let odd = [f32::NAN, f32::INFINITY, -1.0, 2.0, 0.0, 1.0];
    for _ in 0..300 {
        let mut player = Player::new(other_settings());
        let mut at = 1000.0;
        for _ in 0..300 {
            at += random(40) as f64;
            let most = if random(20) == 0 { 25 } else { 6 };
            let fingers = random(most) as i32;
            let mut points = points(fingers);
            if random(30) == 0 && fingers > 0 {
                points[0].x = odd[random(6) as usize];
            }
            player.touch(
                at,
                Frame {
                    device: random(2),
                    fingers,
                    points: &points,
                },
            );
        }
        player.wait_until(at + 5000.0);
        assert_eq!(player.blocked(), ScrollBlock::Nothing);
    }
}
