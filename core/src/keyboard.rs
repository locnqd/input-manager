//! Changing what keys do, for one keyboard at a time.
//!
//! The system keeps a table for each keyboard: "what comes in as this goes out as
//! that". Each line is looked up once, so two keys can swap places. Other
//! programs write into the same table, and a program hands over the whole of it.
//! So [`plan`] starts from what stands there: it takes our own lines out, puts
//! back what they had pushed aside, and adds the lines that count now.

mod keys;

pub use keys::Key;
use keys::is_restricted;

/// This key becomes that key.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct KeyChange {
    /// The key that is pressed.
    pub from: Key,
    /// What it does then.
    pub to: Key,
}

/// One line of the table that the system keeps.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Line {
    /// The number of the key that is pressed.
    pub from: u64,
    /// The number that comes out.
    pub to: u64,
}

/// A line that we put in, to be recognised later.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct OwnLine {
    /// As it stands in the table.
    pub line: Line,
    /// Where another program had sent this key before.
    pub pushed_aside: Option<u64>,
}

/// What has to happen so that the changes count.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Plan {
    /// The table is right as it is. These lines in it are ours.
    Keep(Vec<OwnLine>),
    /// Hand over this table. These lines in it are ours then.
    Set(Vec<Line>, Vec<OwnLine>),
    /// The system would refuse every table that keeps the lines of another
    /// program, so all has to stay as it is.
    Blocked,
}

/// `table` is what stands there now. `ours` are the lines that we may have put
/// in, also some that never got there. Without `may_restricted`, the changes that
/// [`waits`] names are left out, so that the others count.
pub fn plan(table: &[Line], ours: &[OwnLine], changes: &[KeyChange], may_restricted: bool) -> Plan {
    let mut new = without(table, ours);
    let mut new_ours = Vec::new();
    for change in changes {
        if change.from == change.to || (!may_restricted && waits(change, changes)) {
            continue;
        }
        for from in change.from.codes() {
            let line = Line {
                from,
                to: change.to.code(),
            };
            let pushed_aside = put(&mut new, line);
            new_ours.push(OwnLine { line, pushed_aside });
        }
    }
    if does_the_same(&new, table) {
        return Plan::Keep(new_ours);
    }
    if !may_restricted && new.iter().any(|line| is_restricted(line.from)) {
        return Plan::Blocked;
    }
    Plan::Set(new, new_ours)
}

/// Whether a change cannot count without the permission for restricted keys. Keys
/// that swap places wait for each other: half a swap would leave one of them
/// without any key that gives it.
pub fn waits(change: &KeyChange, changes: &[KeyChange]) -> bool {
    change.from.is_restricted() || ring(change, changes).iter().any(|c| c.from.is_restricted())
}

/// The changes that lead from one key to the next and back to the first, if they
/// do: two for a swap, more if keys take turns.
fn ring(first: &KeyChange, changes: &[KeyChange]) -> Vec<KeyChange> {
    let mut ring = vec![*first];
    let mut key = first.to;
    while key != first.from && ring.len() <= changes.len() {
        let Some(next) = changes.iter().find(|change| change.from == key) else {
            return vec![];
        };
        ring.push(*next);
        key = next.to;
    }
    if key == first.from { ring } else { vec![] }
}

/// The table as the others left it. A line that somebody has changed since is
/// not ours any more.
fn without(table: &[Line], ours: &[OwnLine]) -> Vec<Line> {
    let mut rest = Vec::with_capacity(table.len());
    for (place, line) in table.iter().enumerate() {
        let counts = !table[..place].iter().any(|l| l.from == line.from);
        match ours.iter().find(|own| counts && own.line == *line) {
            None => rest.push(*line),
            Some(own) => rest.extend(own.pushed_aside.map(|to| Line { to, ..*line })),
        }
    }
    rest
}

/// The first line of a key counts. Returns what it said before.
fn put(table: &mut Vec<Line>, line: Line) -> Option<u64> {
    if let Some(old) = table.iter_mut().find(|l| l.from == line.from) {
        return Some(std::mem::replace(old, line).to);
    }
    table.push(line);
    None
}

/// The order of the lines means nothing.
fn does_the_same(a: &[Line], b: &[Line]) -> bool {
    let says = |table: &[Line], from| table.iter().find(|l| l.from == from).map(|l| l.to);
    a.iter()
        .chain(b)
        .all(|l| says(a, l.from) == says(b, l.from))
}

/// The keys that nobody can do without, and that no key gives any more once the
/// changes count. For Command it is the left one. Assumes a keyboard that has
/// every key, as nobody can ask it.
pub fn lost_keys(changes: &[KeyChange]) -> Vec<Key> {
    const NEEDED: [&[&str]; 5] = [
        &["left_command", "right_command"],
        &["escape"],
        &["return"],
        &["delete"],
        &["space"],
    ];
    let becomes = |key: Key| {
        let change = changes.iter().find(|change| change.from == key);
        change.map_or(key, |change| change.to)
    };
    NEEDED
        .iter()
        .filter(|ways| !Key::all().any(|key| ways.contains(&becomes(key).name())))
        .filter_map(|ways| Key::named(ways[0]))
        .collect()
}
