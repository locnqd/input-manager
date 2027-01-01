//! The keys that can change, by the numbers that keyboards send.

use std::ffi::CStr;

/// The page of the USB standard "HID Usage Tables" that lists keys. It stands in
/// the upper half of each number in a table.
const KEY_PAGE: u64 = 0x07 << 32;

struct KeyFacts {
    name: &'static CStr,
    /// What a keyboard sends for it, the usual one first. Where there are more,
    /// nobody can tell them apart once the key is pressed.
    usages: &'static [u8],
}

macro_rules! keys {
    ($($name:literal, [$($usage:literal),+];)*) => {
        const FACTS: &[KeyFacts] = &[$(KeyFacts { name: $name, usages: &[$($usage),+] }),*];
    };
}

// The names stand in settings files: never change one. The place in this list is
// only good for one run of the app.
#[rustfmt::skip] // one line for each key
keys! {
    c"a", [0x04];
    c"b", [0x05];
    c"c", [0x06];
    c"d", [0x07];
    c"e", [0x08];
    c"f", [0x09];
    c"g", [0x0a];
    c"h", [0x0b];
    c"i", [0x0c];
    c"j", [0x0d];
    c"k", [0x0e];
    c"l", [0x0f];
    c"m", [0x10];
    c"n", [0x11];
    c"o", [0x12];
    c"p", [0x13];
    c"q", [0x14];
    c"r", [0x15];
    c"s", [0x16];
    c"t", [0x17];
    c"u", [0x18];
    c"v", [0x19];
    c"w", [0x1a];
    c"x", [0x1b];
    c"y", [0x1c];
    c"z", [0x1d];
    c"1", [0x1e];
    c"2", [0x1f];
    c"3", [0x20];
    c"4", [0x21];
    c"5", [0x22];
    c"6", [0x23];
    c"7", [0x24];
    c"8", [0x25];
    c"9", [0x26];
    c"0", [0x27];
    c"return", [0x28];
    c"escape", [0x29];
    c"delete", [0x2a];
    c"tab", [0x2b];
    c"space", [0x2c];
    c"minus", [0x2d];
    c"equal", [0x2e];
    c"left_bracket", [0x2f];
    c"right_bracket", [0x30];
    c"backslash", [0x31, 0x32];
    c"semicolon", [0x33];
    c"quote", [0x34];
    c"grave", [0x35];
    c"comma", [0x36];
    c"period", [0x37];
    c"slash", [0x38];
    c"caps_lock", [0x39];
    c"f1", [0x3a];
    c"f2", [0x3b];
    c"f3", [0x3c];
    c"f4", [0x3d];
    c"f5", [0x3e];
    c"f6", [0x3f];
    c"f7", [0x40];
    c"f8", [0x41];
    c"f9", [0x42];
    c"f10", [0x43];
    c"f11", [0x44];
    c"f12", [0x45];
    c"f13", [0x68, 0x46];
    c"f14", [0x69, 0x47];
    c"f15", [0x6a, 0x48];
    c"f16", [0x6b];
    c"f17", [0x6c];
    c"f18", [0x6d];
    c"f19", [0x6e];
    c"f20", [0x6f];
    c"help", [0x49, 0x75];
    c"home", [0x4a];
    c"page_up", [0x4b];
    c"forward_delete", [0x4c];
    c"end", [0x4d];
    c"page_down", [0x4e];
    c"right_arrow", [0x4f];
    c"left_arrow", [0x50];
    c"down_arrow", [0x51];
    c"up_arrow", [0x52];
    c"menu", [0x65];
    c"keypad_clear", [0x53];
    c"keypad_slash", [0x54];
    c"keypad_star", [0x55];
    c"keypad_minus", [0x56];
    c"keypad_plus", [0x57];
    c"keypad_enter", [0x58];
    c"keypad_1", [0x59];
    c"keypad_2", [0x5a];
    c"keypad_3", [0x5b];
    c"keypad_4", [0x5c];
    c"keypad_5", [0x5d];
    c"keypad_6", [0x5e];
    c"keypad_7", [0x5f];
    c"keypad_8", [0x60];
    c"keypad_9", [0x61];
    c"keypad_0", [0x62];
    c"keypad_period", [0x63];
    c"keypad_equal", [0x67];
    c"keypad_comma", [0x85];
    c"iso_section", [0x64];
    c"jis_underscore", [0x87];
    c"jis_yen", [0x89];
    c"jis_kana", [0x90];
    c"jis_eisu", [0x91];
    c"left_control", [0xe0];
    c"left_shift", [0xe1];
    c"left_option", [0xe2];
    c"left_command", [0xe3];
    c"right_control", [0xe4];
    c"right_shift", [0xe5];
    c"right_option", [0xe6];
    c"right_command", [0xe7];
}

/// A key that can change or be what another one becomes.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct Key(usize);

impl Key {
    /// Every key, in the order in which lists show them.
    pub fn all() -> impl Iterator<Item = Key> {
        (0..FACTS.len()).map(Key)
    }

    /// The key at this place in the list.
    pub fn at(place: usize) -> Option<Key> {
        (place < FACTS.len()).then_some(Key(place))
    }

    /// The key with this name.
    pub fn named(name: &str) -> Option<Key> {
        Self::all().find(|key| key.name() == name)
    }

    /// The name used in settings, such as `left_command`.
    pub fn name(self) -> &'static str {
        self.c_name().to_str().expect("key names are ASCII")
    }

    pub(crate) fn c_name(self) -> &'static CStr {
        FACTS[self.0].name
    }

    pub(crate) fn place(self) -> usize {
        self.0
    }

    /// The numbers that a keyboard may send for it.
    pub(crate) fn codes(self) -> impl Iterator<Item = u64> {
        FACTS[self.0]
            .usages
            .iter()
            .map(|u| KEY_PAGE | u64::from(*u))
    }

    /// What another key sends when it becomes this one.
    pub(crate) fn code(self) -> u64 {
        KEY_PAGE | u64::from(FACTS[self.0].usages[0])
    }

    /// Whether changing what it does needs the right to read the keyboard.
    pub fn is_restricted(self) -> bool {
        self.codes().any(is_restricted)
    }
}

/// Keys that write something: letters, digits, signs, and the number pad without
/// its Enter. A system that guards them refuses a whole table if one line of it
/// changes such a key and the app may not read the keyboard.
pub(crate) fn is_restricted(code: u64) -> bool {
    code & !0xffff_ffff == KEY_PAGE
        && matches!(
            code & 0xffff_ffff,
            0x04..=0x27 | 0x2d..=0x38 | 0x54..=0x57 | 0x59..=0x64 | 0x67
        )
}
