//! What becomes of a keyboard's table.

use input_core::{Key, KeyChange, Line, OwnLine, Plan, lost_keys, plan, waits};

const PAGE: u64 = 0x07 << 32;
const A: u64 = PAGE | 0x04;
const CAPS: u64 = PAGE | 0x39;
const F18: u64 = PAGE | 0x6d;
const ESCAPE: u64 = PAGE | 0x29;
const LEFT_OPTION: u64 = PAGE | 0xe2;
const LEFT_COMMAND: u64 = PAGE | 0xe3;

fn change(from: &str, to: &str) -> KeyChange {
    let key = |name| Key::named(name).unwrap_or_else(|| panic!("no key {name}"));
    KeyChange {
        from: key(from),
        to: key(to),
    }
}

fn line(from: u64, to: u64) -> Line {
    Line { from, to }
}

fn own(from: u64, to: u64, pushed_aside: Option<u64>) -> OwnLine {
    OwnLine {
        line: line(from, to),
        pushed_aside,
    }
}

fn set(plan: Plan) -> (Vec<Line>, Vec<OwnLine>) {
    match plan {
        Plan::Set(table, ours) => (table, ours),
        other => panic!("nothing to set: {other:?}"),
    }
}

#[test]
fn windows_and_alt_swap_places_and_go_back() {
    let swap = [
        change("left_command", "left_option"),
        change("left_option", "left_command"),
    ];
    let (table, ours) = set(plan(&[], &[], &swap, false));
    let swapped = vec![
        line(LEFT_COMMAND, LEFT_OPTION),
        line(LEFT_OPTION, LEFT_COMMAND),
    ];
    assert_eq!(table, swapped);
    assert_eq!(plan(&table, &ours, &swap, false), Plan::Keep(ours.clone()));
    assert_eq!(plan(&table, &ours, &[], false), Plan::Set(vec![], vec![]));
}

#[test]
fn what_another_program_changed_survives() {
    let others = [line(CAPS, ESCAPE), line(LEFT_OPTION, F18)];
    let mine = [
        change("caps_lock", "left_command"),
        change("escape", "caps_lock"),
    ];
    let (table, ours) = set(plan(&others, &[], &mine, false));
    assert!(table.contains(&line(CAPS, LEFT_COMMAND)) && table.contains(&others[1]));
    assert_eq!(ours[0], own(CAPS, LEFT_COMMAND, Some(ESCAPE)));
    let (back, rest) = set(plan(&table, &ours, &[], false));
    assert_eq!((back, rest), (others.to_vec(), vec![]));
}

#[test]
fn a_line_that_somebody_changed_since_is_not_ours_any_more() {
    let ours = [own(CAPS, LEFT_COMMAND, Some(ESCAPE))];
    for table in [vec![line(CAPS, F18)], vec![]] {
        assert_eq!(plan(&table, &ours, &[], false), Plan::Keep(vec![]));
    }
}

/// The app may have ended before or after the system took the new table.
#[test]
fn after_a_crash_either_table_is_recognised() {
    let ours = [
        own(CAPS, ESCAPE, None),
        own(CAPS, F18, None),
        own(ESCAPE, F18, Some(CAPS)),
    ];
    let foreign = line(LEFT_OPTION, F18);
    let before = [line(CAPS, ESCAPE), foreign, line(ESCAPE, CAPS)];
    let after = [line(CAPS, F18), foreign, line(ESCAPE, F18)];
    for table in [before, after] {
        let (rest, _) = set(plan(&table, &ours, &[], false));
        assert_eq!(rest, [foreign, line(ESCAPE, CAPS)]);
    }
}

#[test]
fn the_same_line_of_another_program_stays_when_ours_goes() {
    let theirs = [line(CAPS, ESCAPE)];
    let mine = [change("caps_lock", "escape")];
    let Plan::Keep(ours) = plan(&theirs, &[], &mine, false) else {
        panic!("it already stands there")
    };
    assert_eq!(ours, [own(CAPS, ESCAPE, Some(ESCAPE))]);
    assert_eq!(plan(&theirs, &ours, &[], false), Plan::Keep(vec![]));
}

/// One restricted line would make the system refuse the free ones too.
#[test]
fn restricted_keys_are_left_out_without_the_permission() {
    let mixed = [
        change("a", "f18"),
        change("caps_lock", "a"),
        change("keypad_1", "escape"),
    ];
    let (table, _) = set(plan(&[], &[], &mixed, false));
    assert_eq!(table, [line(CAPS, A)]);
    let (table, _) = set(plan(&[], &[], &mixed, true));
    assert_eq!(table.len(), 3);
}

/// Half a swap would take a key away: nothing would give Escape.
#[test]
fn keys_that_take_turns_wait_for_each_other() {
    let swap = [change("escape", "grave"), change("grave", "escape")];
    let turns = [
        change("tab", "f1"),
        change("f1", "q"),
        change("q", "tab"),
        change("caps_lock", "tab"),
    ];
    assert_eq!(plan(&[], &[], &swap, false), Plan::Keep(vec![]));
    assert_eq!(set(plan(&[], &[], &swap, true)).0.len(), 2);
    let waiting =
        |changes: &[KeyChange]| -> Vec<_> { changes.iter().map(|c| waits(c, changes)).collect() };
    assert_eq!(waiting(&swap), [true, true]);
    assert_eq!(waiting(&turns), [true, true, true, false]);
    assert_eq!(waiting(&[change("escape", "q")]), [false]);
    // It leads into a swap, but is no part of it.
    let beside = [change("f1", "f2"), change("f2", "f3"), change("f3", "f2")];
    assert_eq!(waiting(&beside), [false, false, false]);
}

#[test]
fn a_restricted_line_of_another_program_is_never_dropped() {
    let theirs = [line(A, F18)];
    let mine = [change("caps_lock", "escape")];
    assert_eq!(plan(&theirs, &[], &mine, false), Plan::Blocked);
    let (table, ours) = set(plan(&theirs, &[], &mine, true));
    assert_eq!(table, [line(A, F18), line(CAPS, ESCAPE)]);
    // The permission is gone, and ours cannot even be taken out.
    assert_eq!(plan(&table, &ours, &[], false), Plan::Blocked);
    // Nothing has to be handed over for these.
    assert_eq!(plan(&theirs, &[], &[], false), Plan::Keep(vec![]));
    assert_eq!(plan(&table, &ours, &mine, false), Plan::Keep(ours));
}

#[test]
fn only_keys_that_write_are_restricted() {
    for name in [
        "a",
        "z",
        "1",
        "0",
        "minus",
        "slash",
        "keypad_0",
        "keypad_slash",
    ] {
        assert!(Key::named(name).unwrap().is_restricted(), "{name}");
    }
    for name in [
        "return",
        "escape",
        "delete",
        "tab",
        "space",
        "caps_lock",
        "f1",
        "f20",
        "up_arrow",
        "keypad_clear",
        "keypad_enter",
        "menu",
        "left_command",
        "right_shift",
    ] {
        assert!(!Key::named(name).unwrap().is_restricted(), "{name}");
    }
}

/// Print Screen of a PC keyboard arrives as F13.
#[test]
fn a_key_with_two_numbers_changes_under_both() {
    let (table, ours) = set(plan(&[], &[], &[change("f13", "escape")], false));
    assert_eq!(
        table,
        [line(PAGE | 0x68, ESCAPE), line(PAGE | 0x46, ESCAPE)]
    );
    assert_eq!(ours.len(), 2);
}

#[test]
fn keys_have_names_of_their_own_and_no_number_twice() {
    let names: std::collections::HashSet<_> = Key::all().map(Key::name).collect();
    assert_eq!(names.len(), Key::all().count());
    // As a table with a line for every key.
    let all: Vec<_> = Key::all()
        .map(|from| change(from.name(), if from.name() == "f1" { "f2" } else { "f1" }))
        .collect();
    let (table, ours) = set(plan(&[], &[], &all, true));
    assert_eq!(table.len(), ours.len());
    assert!(ours.iter().all(|own| own.pushed_aside.is_none()));
}

#[test]
fn a_key_that_nobody_can_do_without_is_missed() {
    let lost = |changes: &[KeyChange]| -> Vec<_> {
        lost_keys(changes).into_iter().map(Key::name).collect()
    };
    assert!(lost(&[]).is_empty());
    assert_eq!(lost(&[change("escape", "caps_lock")]), ["escape"]);
    let swap = [change("escape", "caps_lock"), change("caps_lock", "escape")];
    assert!(lost(&swap).is_empty());
    assert!(lost(&[change("left_command", "left_option")]).is_empty());
    let both = [
        change("left_command", "left_option"),
        change("right_command", "return"),
        change("return", "space"),
        change("delete", "tab"),
        change("space", "tab"),
    ];
    assert_eq!(lost(&both), ["left_command", "delete"]);
}
