//! The C layer. `include/input_core.h` describes it for the caller: change both
//! files together.
//!
//! A panic never crosses this border. It comes out as a status, and the core it
//! happened in answers nothing else from then on.
#![allow(unsafe_code)]

// Without unwinding a panic ends the whole app, and nothing here can catch it.
#[cfg(not(panic = "unwind"))]
compile_error!("the C layer needs panic = \"unwind\"");

use std::ffi::c_char;
use std::panic::{AssertUnwindSafe, catch_unwind};
use std::ptr;

use crate::{
    Action, Command, Core, Direction, Event, Frame, Gesture, Key, KeyChange, Line, OwnLine, Plan,
    Point, ScrollBlock, ScrollSettings, Settings, SwipeGroup, SwipeSettings, TapGroup, TapSettings,
    lost_keys, plan, waits,
};

/// `INPUT_CORE_MOST_COMMANDS`
const MOST_COMMANDS: usize = 8;

#[repr(i32)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CStatus {
    Ok = 0,
    InvalidArgument = 1,
    Panicked = 2,
}

/// The core behind the pointer that the caller holds.
pub struct CCore {
    core: Core,
    panicked: bool,
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct CTapGroup {
    enabled: bool,
    actions: [i32; 3],
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct CSwipeGroup {
    enabled: bool,
    up: i32,
    down: i32,
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct CSettings {
    tap_longer_than_ms: f64,
    tap_at_most_ms: f64,
    tap_window_ms: f64,
    swipe_at_least_ms: f64,
    swipe_at_most_ms: f64,
    swipe_one_report_ms: f64,
    scroll_opening_ms: f64,
    scroll_momentum_ms: f64,
    tap_moves_less_than: f32,
    swipe_distance: f32,
    swipe_straightness: f32,
    swipe_movement_begins_at: f32,
    three_finger_taps: CTapGroup,
    four_finger_taps: CTapGroup,
    five_finger_taps: CTapGroup,
    three_finger_swipes: CSwipeGroup,
    four_finger_swipes: CSwipeGroup,
    block_scroll_during_swipes: bool,
}

#[repr(C)]
#[derive(Clone, Copy)]
pub struct CPoint {
    x: f32,
    y: f32,
}

#[repr(C)]
#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub struct CCommand {
    wake_after_ms: f64,
    block_at_most_ms: f64,
    kind: i32,
    action: i32,
    scroll_block: i32,
    fingers: u8,
    tap_count: u8,
    swipe_is_up: bool,
}

// The header asserts the same sizes, and a test compares the order of the fields.
const _: () = assert!(size_of::<CSettings>() == 160);
const _: () = assert!(size_of::<CCommand>() == 32);
const _: () = assert!(size_of::<CKeyChange>() == 8);
const _: () = assert!(size_of::<CKeyLine>() == 16);
const _: () = assert!(size_of::<COwnKeyLine>() == 32);
const _: () = assert!(size_of::<CKeyPlan>() == 24);

#[unsafe(no_mangle)]
pub extern "C" fn input_core_default_settings() -> CSettings {
    CSettings::from(&Settings::default())
}

/// # Safety
/// `settings` points to valid settings that nobody else uses during the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn input_core_limit_settings(settings: *mut CSettings) -> CStatus {
    // SAFETY: the caller keeps the promise above.
    let Some(settings) = (unsafe { settings.as_mut() }) else {
        return CStatus::InvalidArgument;
    };
    let Some(known) = settings.to_settings() else {
        return CStatus::InvalidArgument;
    };
    *settings = CSettings::from(&known.within_limits());
    CStatus::Ok
}

/// # Safety
/// `settings` points to valid settings.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn input_core_create(settings: *const CSettings) -> *mut CCore {
    // SAFETY: the caller keeps the promise above.
    let settings = unsafe { settings.as_ref() };
    let core = catch_unwind(|| {
        settings
            .copied()
            .and_then(CSettings::to_settings)
            .map(Core::new)
    });
    match core {
        Ok(Some(core)) => Box::into_raw(Box::new(CCore {
            core,
            panicked: false,
        })),
        _ => ptr::null_mut(),
    }
}

/// # Safety
/// `core` comes from `input_core_create` and is not used again.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn input_core_free(core: *mut CCore) {
    if !core.is_null() {
        // SAFETY: the caller keeps the promise above.
        let core = unsafe { Box::from_raw(core) };
        let _ = catch_unwind(AssertUnwindSafe(|| drop(core)));
    }
}

/// # Safety
/// `core` comes from `input_core_create`, `points` holds `point_count` points,
/// `commands` has room for `MOST_COMMANDS`, `command_count` can be written, and
/// nobody else uses them during the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn input_core_touch(
    core: *mut CCore,
    at_ms: f64,
    device: u64,
    fingers: i32,
    points: *const CPoint,
    point_count: usize,
    commands: *mut CCommand,
    command_count: *mut usize,
) -> CStatus {
    let points: &[CPoint] = match (points.is_null(), point_count) {
        (_, 0) => &[],
        (true, _) => &[], // refused below
        // SAFETY: the caller keeps the promise above.
        (false, _) => unsafe { std::slice::from_raw_parts(points, point_count) },
    };
    if points.len() != point_count {
        // SAFETY: the caller keeps the promise above.
        unsafe { write_count(command_count, 0) };
        return CStatus::InvalidArgument;
    }
    // SAFETY: the caller keeps the promise above.
    unsafe {
        answer(core, commands, command_count, |core| {
            let points: Vec<Point> = points.iter().map(|p| Point { x: p.x, y: p.y }).collect();
            let frame = Frame {
                device,
                fingers,
                points: &points,
            };
            core.handle(Event::Touch { at_ms, frame })
        })
    }
}

/// # Safety
/// As for `input_core_touch`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn input_core_wake(
    core: *mut CCore,
    at_ms: f64,
    commands: *mut CCommand,
    command_count: *mut usize,
) -> CStatus {
    // SAFETY: the caller keeps the promise above.
    unsafe {
        answer(core, commands, command_count, |core| {
            core.handle(Event::Wake { at_ms })
        })
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn input_core_action_name(action: i32) -> *const c_char {
    Action::from_number(action).map_or(ptr::null(), |action| action.c_name().as_ptr())
}

#[repr(C)]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CKeyChange {
    from: i32,
    to: i32,
}

#[repr(C)]
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct CKeyLine {
    from: u64,
    to: u64,
}

#[repr(C)]
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct COwnKeyLine {
    line: CKeyLine,
    pushed_aside: u64,
    has_pushed_aside: bool,
}

#[repr(C)]
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct CKeyPlan {
    kind: i32,
    table_count: usize,
    ours_count: usize,
}

/// `INPUT_CORE_MOST_LOST_KEYS`
const MOST_LOST_KEYS: usize = 5;

#[unsafe(no_mangle)]
pub extern "C" fn input_core_key_name(key: i32) -> *const c_char {
    key_at(key).map_or(ptr::null(), |key| key.c_name().as_ptr())
}

#[unsafe(no_mangle)]
pub extern "C" fn input_core_key_is_restricted(key: i32) -> bool {
    key_at(key).is_some_and(Key::is_restricted)
}

/// # Safety
/// `changes` holds `change_count` changes, `lost` has room for `MOST_LOST_KEYS`,
/// and `lost_count` can be written.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn input_core_lost_keys(
    changes: *const CKeyChange,
    change_count: usize,
    lost: *mut i32,
    lost_count: *mut usize,
) -> CStatus {
    // SAFETY: the caller keeps the promise above.
    unsafe { write_count(lost_count, 0) };
    // SAFETY: the same.
    let changes = unsafe { list(changes, change_count) }.and_then(to_changes);
    let Some(changes) = changes.filter(|_| !lost.is_null() && !lost_count.is_null()) else {
        return CStatus::InvalidArgument;
    };
    let Ok(keys) = catch_unwind(|| lost_keys(&changes)) else {
        return CStatus::Panicked;
    };
    // SAFETY: there is room for as many keys as the core can name.
    unsafe {
        for (i, key) in keys.iter().take(MOST_LOST_KEYS).enumerate() {
            lost.add(i).write(key.place() as i32);
        }
        write_count(lost_count, keys.len().min(MOST_LOST_KEYS));
    }
    CStatus::Ok
}

/// # Safety
/// `changes` holds `change_count` changes, and `waiting` has room for as many
/// answers.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn input_core_waiting_changes(
    changes: *const CKeyChange,
    change_count: usize,
    waiting: *mut bool,
) -> CStatus {
    // SAFETY: the caller keeps the promise above.
    let changes = unsafe { list(changes, change_count) }.and_then(to_changes);
    let Some(changes) = changes.filter(|_| !waiting.is_null()) else {
        return CStatus::InvalidArgument;
    };
    let answers = catch_unwind(|| {
        changes
            .iter()
            .map(|c| waits(c, &changes))
            .collect::<Vec<_>>()
    });
    let Ok(answers) = answers else {
        return CStatus::Panicked;
    };
    for (i, answer) in answers.iter().enumerate() {
        // SAFETY: there is room for one answer for each change.
        unsafe { waiting.add(i).write(*answer) };
    }
    CStatus::Ok
}

/// # Safety
/// Each list holds as many entries as its count says. `new_table` has room for
/// `table_count + INPUT_CORE_MOST_LINES_OF_A_KEY * change_count` lines, `new_ours`
/// for `INPUT_CORE_MOST_LINES_OF_A_KEY * change_count`, `answer` can be written,
/// and nobody else uses them during the call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn input_core_plan_keys(
    table: *const CKeyLine,
    table_count: usize,
    ours: *const COwnKeyLine,
    ours_count: usize,
    changes: *const CKeyChange,
    change_count: usize,
    may_restricted: bool,
    new_table: *mut CKeyLine,
    new_ours: *mut COwnKeyLine,
    answer: *mut CKeyPlan,
) -> CStatus {
    // SAFETY: the caller keeps the promise above.
    let lists = unsafe {
        (
            list(table, table_count),
            list(ours, ours_count),
            list(changes, change_count).and_then(to_changes),
        )
    };
    let (Some(table), Some(ours), Some(changes)) = lists else {
        return CStatus::InvalidArgument;
    };
    if new_table.is_null() || new_ours.is_null() || answer.is_null() {
        return CStatus::InvalidArgument;
    }
    let plan = catch_unwind(|| {
        let table: Vec<Line> = table.iter().copied().map(Line::from).collect();
        let ours: Vec<OwnLine> = ours.iter().copied().map(OwnLine::from).collect();
        plan(&table, &ours, &changes, may_restricted)
    });
    let Ok(plan) = plan else {
        return CStatus::Panicked;
    };
    let (kind, lines, own) = match plan {
        Plan::Keep(ours) => (0, vec![], ours),
        Plan::Set(table, ours) => (1, table, ours),
        Plan::Blocked => (2, vec![], vec![]),
    };
    // SAFETY: a table grows by no more than the lines of the changes.
    unsafe {
        for (i, line) in lines.iter().enumerate() {
            new_table.add(i).write(CKeyLine::from(*line));
        }
        for (i, line) in own.iter().enumerate() {
            new_ours.add(i).write(COwnKeyLine::from(*line));
        }
        answer.write(CKeyPlan {
            kind,
            table_count: lines.len(),
            ours_count: own.len(),
        });
    }
    CStatus::Ok
}

fn key_at(place: i32) -> Option<Key> {
    usize::try_from(place).ok().and_then(Key::at)
}

/// Nothing if one of the keys is unknown.
fn to_changes(changes: &[CKeyChange]) -> Option<Vec<KeyChange>> {
    let change = |c: &CKeyChange| {
        Some(KeyChange {
            from: key_at(c.from)?,
            to: key_at(c.to)?,
        })
    };
    changes.iter().map(change).collect()
}

/// Nothing for a null pointer that should hold something.
///
/// # Safety
/// `start` is null or holds `count` entries for as long as the list is used.
unsafe fn list<'a, T>(start: *const T, count: usize) -> Option<&'a [T]> {
    match (start.is_null(), count) {
        (_, 0) => Some(&[]),
        (true, _) => None,
        // SAFETY: the caller keeps the promise above.
        (false, _) => Some(unsafe { std::slice::from_raw_parts(start, count) }),
    }
}

impl From<CKeyLine> for Line {
    fn from(CKeyLine { from, to }: CKeyLine) -> Self {
        Self { from, to }
    }
}

impl From<Line> for CKeyLine {
    fn from(Line { from, to }: Line) -> Self {
        Self { from, to }
    }
}

impl From<COwnKeyLine> for OwnLine {
    fn from(own: COwnKeyLine) -> Self {
        Self {
            line: own.line.into(),
            pushed_aside: own.has_pushed_aside.then_some(own.pushed_aside),
        }
    }
}

impl From<OwnLine> for COwnKeyLine {
    fn from(own: OwnLine) -> Self {
        Self {
            line: own.line.into(),
            pushed_aside: own.pushed_aside.unwrap_or(0),
            has_pushed_aside: own.pushed_aside.is_some(),
        }
    }
}

/// Asks the core and writes down its commands.
///
/// # Safety
/// As for `input_core_touch`.
unsafe fn answer(
    core: *mut CCore,
    commands: *mut CCommand,
    command_count: *mut usize,
    ask: impl FnOnce(&mut Core) -> Vec<Command>,
) -> CStatus {
    // SAFETY: the caller keeps the promise above.
    unsafe { write_count(command_count, 0) };
    // SAFETY: the same.
    let Some(core) = (unsafe { core.as_mut() }) else {
        return CStatus::InvalidArgument;
    };
    if commands.is_null() || command_count.is_null() {
        return CStatus::InvalidArgument;
    }
    let answers = match core.guarded(ask) {
        Ok(answers) => answers,
        Err(status) => return status,
    };
    for (i, command) in answers.iter().enumerate() {
        // SAFETY: `guarded` returns at most MOST_COMMANDS, and there is room.
        unsafe { commands.add(i).write(CCommand::from(command)) };
    }
    // SAFETY: the caller keeps the promise above.
    unsafe { write_count(command_count, answers.len()) };
    CStatus::Ok
}

/// # Safety
/// `count` is null or can be written.
unsafe fn write_count(count: *mut usize, value: usize) {
    if !count.is_null() {
        // SAFETY: the caller keeps the promise above.
        unsafe { count.write(value) };
    }
}

impl CCore {
    /// Asks the core. After a panic its state cannot be trusted, so it is never
    /// asked again.
    fn guarded(
        &mut self,
        ask: impl FnOnce(&mut Core) -> Vec<Command>,
    ) -> Result<Vec<Command>, CStatus> {
        if self.panicked {
            return Err(CStatus::Panicked);
        }
        catch_unwind(AssertUnwindSafe(|| {
            let commands = ask(&mut self.core);
            assert!(commands.len() <= MOST_COMMANDS, "too many commands");
            commands
        }))
        .map_err(|_| {
            self.panicked = true;
            CStatus::Panicked
        })
    }
}

impl From<&Command> for CCommand {
    fn from(command: &Command) -> Self {
        let empty = CCommand::default();
        match *command {
            Command::RunAction { gesture, action } => match gesture {
                Gesture::Tap { fingers, count } => CCommand {
                    kind: 1,
                    action: action as i32,
                    fingers,
                    tap_count: count,
                    ..empty
                },
                Gesture::Swipe { fingers, direction } => CCommand {
                    kind: 2,
                    action: action as i32,
                    fingers,
                    swipe_is_up: direction == Direction::Up,
                    ..empty
                },
            },
            Command::BlockScroll { block, at_most_ms } => CCommand {
                kind: 3,
                block_at_most_ms: at_most_ms,
                scroll_block: match block {
                    ScrollBlock::Nothing => 0,
                    ScrollBlock::Momentum => 1,
                    ScrollBlock::Everything => 2,
                },
                ..empty
            },
            Command::WakeAfter { ms } => CCommand {
                kind: 4,
                wake_after_ms: ms,
                ..empty
            },
            Command::TouchDataUnusable => CCommand { kind: 5, ..empty },
        }
    }
}

impl From<TapGroup> for CTapGroup {
    fn from(group: TapGroup) -> Self {
        Self {
            enabled: group.enabled,
            actions: group.actions.map(|action| action as i32),
        }
    }
}

impl From<SwipeGroup> for CSwipeGroup {
    fn from(group: SwipeGroup) -> Self {
        Self {
            enabled: group.enabled,
            up: group.up as i32,
            down: group.down as i32,
        }
    }
}

impl CTapGroup {
    fn to_group(self) -> Option<TapGroup> {
        let [once, twice, three_times] = self.actions.map(Action::from_number);
        Some(TapGroup {
            enabled: self.enabled,
            actions: [once?, twice?, three_times?],
        })
    }
}

impl CSwipeGroup {
    fn to_group(self) -> Option<SwipeGroup> {
        Some(SwipeGroup {
            enabled: self.enabled,
            up: Action::from_number(self.up)?,
            down: Action::from_number(self.down)?,
        })
    }
}

impl From<&Settings> for CSettings {
    fn from(settings: &Settings) -> Self {
        let Settings {
            taps,
            swipes,
            scroll,
        } = settings;
        Self {
            tap_longer_than_ms: taps.longer_than_ms,
            tap_at_most_ms: taps.at_most_ms,
            tap_window_ms: taps.window_ms,
            swipe_at_least_ms: swipes.at_least_ms,
            swipe_at_most_ms: swipes.at_most_ms,
            swipe_one_report_ms: swipes.one_report_ms,
            scroll_opening_ms: scroll.opening_ms,
            scroll_momentum_ms: scroll.momentum_ms,
            tap_moves_less_than: taps.moves_less_than,
            swipe_distance: swipes.distance,
            swipe_straightness: swipes.straightness,
            swipe_movement_begins_at: swipes.movement_begins_at,
            three_finger_taps: taps.three.into(),
            four_finger_taps: taps.four.into(),
            five_finger_taps: taps.five.into(),
            three_finger_swipes: swipes.three.into(),
            four_finger_swipes: swipes.four.into(),
            block_scroll_during_swipes: scroll.block_during_swipes,
        }
    }
}

impl CSettings {
    /// Nothing if an action has an unknown number.
    fn to_settings(self) -> Option<Settings> {
        Some(Settings {
            taps: TapSettings {
                longer_than_ms: self.tap_longer_than_ms,
                at_most_ms: self.tap_at_most_ms,
                moves_less_than: self.tap_moves_less_than,
                window_ms: self.tap_window_ms,
                three: self.three_finger_taps.to_group()?,
                four: self.four_finger_taps.to_group()?,
                five: self.five_finger_taps.to_group()?,
            },
            swipes: SwipeSettings {
                distance: self.swipe_distance,
                straightness: self.swipe_straightness,
                at_least_ms: self.swipe_at_least_ms,
                at_most_ms: self.swipe_at_most_ms,
                movement_begins_at: self.swipe_movement_begins_at,
                one_report_ms: self.swipe_one_report_ms,
                three: self.three_finger_swipes.to_group()?,
                four: self.four_finger_swipes.to_group()?,
            },
            scroll: ScrollSettings {
                block_during_swipes: self.block_scroll_during_swipes,
                opening_ms: self.scroll_opening_ms,
                momentum_ms: self.scroll_momentum_ms,
            },
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const HEADER: &str = include_str!("../include/input_core.h");

    fn new_core() -> *mut CCore {
        // SAFETY: the settings are valid.
        unsafe { input_core_create(&input_core_default_settings()) }
    }

    /// Calls `input_core_wake` and returns the status and the commands.
    fn wake(core: *mut CCore, at_ms: f64) -> (CStatus, Vec<CCommand>) {
        let mut commands = [CCommand::default(); MOST_COMMANDS];
        let mut count = 99;
        // SAFETY: `core` is null or valid, and there is room for the answer.
        let status = unsafe { input_core_wake(core, at_ms, commands.as_mut_ptr(), &mut count) };
        (status, commands[..count].to_vec())
    }

    #[test]
    fn a_panic_becomes_a_status_and_a_new_core_works() {
        let broken = new_core();
        // SAFETY: `broken` is valid.
        let answer = unsafe { &mut *broken }.guarded(|_| panic!("made to fail for this test"));
        assert_eq!(answer, Err(CStatus::Panicked));
        assert_eq!(wake(broken, 1.0), (CStatus::Panicked, vec![]));
        // SAFETY: `broken` is valid and not used again.
        unsafe { input_core_free(broken) };

        let fresh = new_core();
        assert_eq!(wake(fresh, 1.0), (CStatus::Ok, vec![]));
        // SAFETY: `fresh` is valid and not used again.
        unsafe { input_core_free(fresh) };
    }

    #[test]
    fn settings_survive_the_border() {
        let mut settings = Settings::default();
        settings.taps.five.actions[2] = Action::CustomShortcut;
        settings.swipes.four.down = Action::Undo;
        settings.scroll.block_during_swipes = false;
        assert_eq!(CSettings::from(&settings).to_settings(), Some(settings));
    }

    #[test]
    fn numbers_are_limited_and_choices_kept() {
        let mut settings = input_core_default_settings();
        settings.tap_window_ms = 1e9;
        settings.four_finger_swipes.down = Action::Undo as i32;
        // SAFETY: the settings are valid.
        let status = unsafe { input_core_limit_settings(&mut settings) };
        assert_eq!(status, CStatus::Ok);
        assert_eq!(settings.tap_window_ms, 1000.0);
        assert_eq!(settings.four_finger_swipes.down, Action::Undo as i32);
    }

    #[test]
    fn wrong_arguments_are_refused() {
        let mut settings = input_core_default_settings();
        settings.four_finger_taps.actions[0] = 999;
        // SAFETY: both arguments are allowed.
        unsafe {
            assert!(input_core_create(&settings).is_null());
            assert!(input_core_create(ptr::null()).is_null());
            input_core_free(ptr::null_mut());
        }
        assert_eq!(wake(ptr::null_mut(), 1.0).0, CStatus::InvalidArgument);
        // SAFETY: both arguments are allowed.
        unsafe {
            let refused = CStatus::InvalidArgument;
            assert_eq!(input_core_limit_settings(&mut settings), refused);
            assert_eq!(input_core_limit_settings(ptr::null_mut()), refused);
        }
        assert!(input_core_action_name(999).is_null());

        let core = new_core();
        let mut commands = [CCommand::default(); MOST_COMMANDS];
        let mut count = 99;
        // SAFETY: a null pointer with a count is refused before it is read.
        let status = unsafe {
            let out = commands.as_mut_ptr();
            input_core_touch(core, 1.0, 0, 4, ptr::null(), 4, out, &mut count)
        };
        assert_eq!((status, count), (CStatus::InvalidArgument, 0));
        // SAFETY: `core` is valid and not used again.
        unsafe { input_core_free(core) };
    }

    /// Checks that the header asserts the same place for each field. The Swift
    /// build then checks that the C compiler agrees.
    macro_rules! assert_same_places {
        ($rust:ty, $c:literal, $($field:ident $(= $c_field:literal)?),+) => {$(
            #[allow(unused_mut, unused_assignments)]
            let mut name = stringify!($field);
            $(name = $c_field;)?
            let place = std::mem::offset_of!($rust, $field);
            let line = format!("INPUT_CORE_PLACE({}, {name}, {place});", $c);
            assert!(HEADER.contains(&line), "missing in the header: {line}");
        )+};
    }

    #[test]
    fn header_has_the_same_fields_in_the_same_places() {
        assert_same_places!(CPoint, "InputCorePoint", x, y);
        assert_same_places!(CKeyChange, "InputCoreKeyChange", from, to);
        assert_same_places!(CKeyLine, "InputCoreKeyLine", from, to);
        assert_same_places!(
            COwnKeyLine,
            "InputCoreOwnKeyLine",
            line,
            pushed_aside,
            has_pushed_aside
        );
        assert_same_places!(CKeyPlan, "InputCoreKeyPlan", kind, table_count, ours_count);
        assert_same_places!(CTapGroup, "InputCoreTapGroup", enabled, actions = "once");
        assert_same_places!(CSwipeGroup, "InputCoreSwipeGroup", enabled, up, down);
        assert_same_places!(
            CCommand,
            "InputCoreCommand",
            wake_after_ms,
            block_at_most_ms,
            kind,
            action,
            scroll_block,
            fingers,
            tap_count,
            swipe_is_up
        );
        assert_same_places!(
            CSettings,
            "InputCoreSettings",
            tap_longer_than_ms,
            tap_at_most_ms,
            tap_window_ms,
            swipe_at_least_ms,
            swipe_at_most_ms,
            swipe_one_report_ms,
            scroll_opening_ms,
            scroll_momentum_ms,
            tap_moves_less_than,
            swipe_distance,
            swipe_straightness,
            swipe_movement_begins_at,
            three_finger_taps,
            four_finger_taps,
            five_finger_taps,
            three_finger_swipes,
            four_finger_swipes,
            block_scroll_during_swipes
        );
    }

    #[test]
    fn a_plan_survives_the_border() {
        let key = |name| Key::named(name).unwrap();
        let changes = [CKeyChange {
            from: key("caps_lock").place() as i32,
            to: key("escape").place() as i32,
        }];
        let before = [CKeyLine {
            from: 0x7_0000_0039,
            to: 0,
        }];
        let mut table = [CKeyLine::default(); 3];
        let mut ours = [COwnKeyLine::default(); 2];
        let mut answer = CKeyPlan::default();
        let mut ask = |changes: *const CKeyChange, count| {
            // SAFETY: the lists are as long as said, and there is room for the answer.
            unsafe {
                input_core_plan_keys(
                    before.as_ptr(),
                    1,
                    ptr::null(),
                    0,
                    changes,
                    count,
                    false,
                    table.as_mut_ptr(),
                    ours.as_mut_ptr(),
                    &mut answer,
                )
            }
        };
        assert_eq!(ask(ptr::null(), 1), CStatus::InvalidArgument);
        let unknown = CKeyChange { from: -1, to: 0 };
        assert_eq!(ask(&unknown, 1), CStatus::InvalidArgument);
        assert_eq!(ask(changes.as_ptr(), 1), CStatus::Ok);
        let set = CKeyPlan {
            kind: 1,
            table_count: 1,
            ours_count: 1,
        };
        assert_eq!(answer, set);
        let line = CKeyLine {
            from: 0x7_0000_0039,
            to: 0x7_0000_0029,
        };
        assert_eq!(table[0], line);
        // Another program had switched the key off.
        let own = COwnKeyLine {
            line,
            pushed_aside: 0,
            has_pushed_aside: true,
        };
        assert_eq!(ours[0], own);

        let mut lost = [0; MOST_LOST_KEYS];
        let mut count = 9;
        let away = CKeyChange {
            from: changes[0].to,
            to: changes[0].from,
        };
        // SAFETY: there is room for the answer.
        let status = unsafe { input_core_lost_keys(&away, 1, lost.as_mut_ptr(), &mut count) };
        assert_eq!((status, count, lost[0]), (CStatus::Ok, 1, changes[0].to));
    }

    #[test]
    fn keys_come_out_by_their_place() {
        let last = Key::all().count() as i32;
        assert!(input_core_key_name(last).is_null() && input_core_key_name(-1).is_null());
        for (place, key) in Key::all().enumerate() {
            // SAFETY: the name is there and lives forever.
            let name = unsafe { std::ffi::CStr::from_ptr(input_core_key_name(place as i32)) };
            assert_eq!(name.to_str(), Ok(key.name()));
            assert_eq!(
                input_core_key_is_restricted(place as i32),
                key.is_restricted()
            );
            assert!(key.codes().count() <= 2, "INPUT_CORE_MOST_LINES_OF_A_KEY");
        }
        assert!(HEADER.contains("INPUT_CORE_MOST_LINES_OF_A_KEY 2"));
        assert!(HEADER.contains(&format!("INPUT_CORE_MOST_LOST_KEYS {MOST_LOST_KEYS}")));
    }

    #[test]
    fn header_lists_the_same_actions() {
        for action in Action::ALL {
            let name = action.name().to_uppercase();
            let line = format!("INPUT_CORE_ACTION_{name} = {},", *action as i32);
            assert!(HEADER.contains(&line), "missing in the header: {line}");
        }
        let listed = HEADER.matches("    INPUT_CORE_ACTION_").count();
        assert_eq!(listed, Action::ALL.len());
        assert!(HEADER.contains(&format!("INPUT_CORE_MOST_COMMANDS {MOST_COMMANDS}")));
    }
}
