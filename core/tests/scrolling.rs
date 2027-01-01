//! When scrolling is held back.

mod support;

use input_core::{Command, ScrollBlock, Settings};
use support::*;

/// Each change of the block, counted from the first finger.
fn blocks(settings: Settings, touch: &Touch) -> Vec<(f64, ScrollBlock)> {
    let mut player = Player::new(settings);
    player.play(1000.0, touch);
    player.wait_until(60_000.0);
    let mut changes: Vec<(f64, ScrollBlock)> = said(&player)
        .map(|(at, block, _)| (at - 1000.0, block))
        .collect();
    changes.dedup_by_key(|(_, block)| *block);
    changes
}

/// Each time the core said what to block: when, what, and until when at most.
fn said(player: &Player) -> impl Iterator<Item = (f64, ScrollBlock, f64)> + '_ {
    player.log.iter().filter_map(|(at, command)| match command {
        Command::BlockScroll { block, at_most_ms } => Some((*at, *block, at + at_most_ms)),
        _ => None,
    })
}

#[test]
fn a_swipe_blocks_scrolling_and_what_rolls_on_after_it() {
    use ScrollBlock::*;
    // All down at 8 ms, first lift at 248, one finger left at 256.
    let expected = [(0.0, Everything), (256.0, Momentum), (2248.0, Nothing)];
    assert_eq!(blocks(Settings::default(), &up(4)), expected);
}

#[test]
fn two_fingers_scroll_after_30_ms() {
    use ScrollBlock::*;
    let scroll = swipe(2, 0.0, 0.3, 400.0);
    assert_eq!(
        blocks(Settings::default(), &scroll),
        [(0.0, Everything), (30.0, Nothing)]
    );
}

#[test]
fn a_new_touch_lets_scrolling_through_again() {
    let mut player = Player::new(Settings::default());
    player.play(1000.0, &up(4));
    player.wait_until(1400.0);
    assert_eq!(player.blocked(), ScrollBlock::Momentum);
    player.rest(1500.0, 2);
    assert_eq!(player.blocked(), ScrollBlock::Everything);
    player.wait_until(1530.0);
    assert_eq!(player.blocked(), ScrollBlock::Nothing);
}

#[test]
fn nothing_is_blocked_without_a_reason() {
    let mut off = Settings::default();
    off.scroll.block_during_swipes = false;
    assert_eq!(blocks(off, &up(4)), []);

    let mut no_swipes = Settings::default();
    no_swipes.swipes.three.enabled = false;
    no_swipes.swipes.four.enabled = false;
    assert_eq!(blocks(no_swipes, &up(4)), []);
}

#[test]
fn fingers_without_a_swipe_are_blocked_only_at_the_beginning() {
    use ScrollBlock::*;
    let mut only_three = Settings::default();
    only_three.swipes.four.enabled = false;
    let expected = [
        (0.0, Everything),
        (30.0, Momentum),
        (248.0, Everything),
        (256.0, Momentum),
        (2248.0, Nothing),
    ];
    assert_eq!(blocks(only_three, &up(4)), expected);
}

#[test]
fn no_setting_blocks_scrolling_for_ever() {
    for wrong in [f64::NAN, f64::INFINITY, f64::NEG_INFINITY, 1e300, -1.0] {
        let mut settings = Settings::default();
        settings.scroll.opening_ms = wrong;
        settings.scroll.momentum_ms = wrong;
        let mut player = Player::new(settings.clone());
        // Two fingers that scroll and stay down: free after half a second.
        for i in 0..70 {
            player.rest(1000.0 + f64::from(i) * STEP, 2);
        }
        assert_eq!(player.blocked(), ScrollBlock::Nothing, "{wrong}, scrolling");
        // A swipe: free 5 seconds later.
        let mut player = Player::new(settings);
        player.play(1000.0, &up(4));
        player.wait_until(1256.0 + 5000.0);
        assert_eq!(player.blocked(), ScrollBlock::Nothing, "{wrong}, swipe");
    }
}

/// So whoever obeys the end times alone, because the core is not asked any
/// more, frees scrolling no later than the core would.
#[test]
fn every_block_says_when_it_ends_at_the_latest() {
    // Four fingers rest for three seconds, longer than any end time.
    let mut player = Player::new(Settings::default());
    for i in 0..375 {
        player.rest(1000.0 + f64::from(i) * STEP, 4);
    }
    for (at, block, until) in said(&player) {
        assert_eq!((block, until), (ScrollBlock::Everything, at + 1000.0));
    }
    assert_eq!(said(&player).count(), 375, "each report says it anew");

    // What rolls on ends 2 seconds after the last report with four fingers.
    let mut player = Player::new(Settings::default());
    player.play(1000.0, &up(4));
    let last = said(&player).last();
    assert_eq!(last, Some((1256.0, ScrollBlock::Momentum, 3248.0)));

    // Two fingers: after the opening.
    let mut player = Player::new(Settings::default());
    player.rest(1000.0, 2);
    player.rest(1008.0, 2);
    let expected = [(1000.0, ScrollBlock::Everything, 1030.0)];
    assert_eq!(said(&player).collect::<Vec<_>>(), expected);
}
