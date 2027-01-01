# How keys are changed

This page explains how the Keyboard module lets a key do what another does, and why it takes such care with a small table. Users find [their own page](../../user/how-to/change-keys.md) elsewhere.

macOS keeps a table for each keyboard: "this key becomes that key". The app only fills it in. It hears no key, opens no device and has no event tap, so it cannot slow typing down. But a table **outlives the app**, belongs to everybody, and may be left out without a word. The rest of this page follows from these three.

```text
page  ->  settings  ->  Host  ->  module  ->  KeyTables  ->  macOS
                                                 |    ^
                                                 v    |
                                                Rust core
```

| Part | Does |
|---|---|
| `core/src/keyboard.rs` | Decides: which table results, what is ours in it, what collides, which keys need the permission, what is lost |
| `KeyTables` | The one place that hands a table to macOS. Whoever wants keys changed tells it what should count |
| `TableRecord` | Notes on the disk which lines are ours, in `changed-keys.json` beside the settings |
| `MacKeyboards` | Asks macOS for the keyboards, their tables and the permission. Tests use `MadeUpKeyboards` instead |
| `KeyCapture` | Reads the one key that a field waits for, from the app's own window |

## Who owns a line

Before macOS gets a table, the app writes down its own lines, and what stood there for the same key. So it can tell them apart later:

- **When ours go,** only those lines are taken out that still are as we put them in. What they pushed aside comes back.
- **After a crash,** the next start reads the note and takes the old lines back.
- **After a restart of the Mac,** the note counts for nothing: all tables are gone then, and the numbers of the keyboards begin anew. The note holds the id of that start of the Mac.
- **If the note cannot be written,** nothing new is changed.
- **If macOS does not take ours out,** the note stays. The app reads the table back to see that. It tries three times at once, as it may be about to quit, and then every 5 seconds while it runs. A list without any keyboard counts as a failure too.

*Example:* Another program made Caps Lock do nothing. You let it become Escape. The note says "Caps Lock to Escape is ours, before it was nothing". When you quit, Caps Lock does nothing again.

One keyboard can be several services for macOS, each with its own table. All with the same maker and model get the same.

## Keys that need a permission

Apple's source says that a table with one restricted key from an app without Input Monitoring is left out **as a whole**. Setting it still answers "yes", and reading it back shows the new table while the keys do what they did. So:

- The app asks `IOHIDCheckAccess` first, and never trusts what it reads back.
- Without the permission, restricted keys are left out of the table and named. The free ones count.
- Keys that swap places, or take turns, wait together (`waits` in the core). Half a swap of Escape and `` ` `` would leave no key that gives Escape. A chain that does not lead back is not held back, so the page also warns of what is lost until the permission is there.
- The answer can be old, such as right after the user took the permission back. So the free keys go first, in a table of their own, and then the whole one.
- A table from an earlier run is handed over once more, as nobody knows whether it was left out.
- If another program has a restricted line there, and we have no permission, nothing of ours goes in: any table of ours would lose that line, or be left out.

Only keys that are *pressed* are restricted, not what they become. `is_restricted` in `core/src/keyboard/keys.rs` has the list.

`IOHIDRequestAccess` makes macOS ask the user. It waits for the answer, so it has a thread of its own, and only the button on the page calls it.

## Where this comes from

- [Technical Note TN2450](https://developer.apple.com/library/archive/technotes/tn2450/_index.html): the table and the numbers of the keys. It is from 2017 and says that no permission is needed, which is no longer so.
- [`IOHIDKeyboardFilter.mm`](https://github.com/apple-oss-distributions/IOHIDFamily/blob/main/IOHIDEventSystemPlugIns/IOHIDKeyboardFilter.mm): what macOS does with the table, and when it leaves it out
- [`IOHIDLibPrivate.c`](https://github.com/apple-oss-distributions/IOKitUser/blob/main/hid.subproj/IOHIDLibPrivate.c): which keys are restricted
- [`IOHIDLib.c`](https://github.com/apple-oss-distributions/IOKitUser/blob/main/hidsystem.subproj/IOHIDLib.c): how the permission is checked and asked for

**This is Apple's published source, and the macOS in use may differ.** What only a signed build on a real Mac can show:

- whether the restricted keys are really these;
- whether an app that runs hears that the permission was granted or taken back. Developers report both, and Apple's pages do not say. The app looks every 5 seconds while a restricted key is changed, and the page tells the user to open the app again if that does not help;
- whether the permission under "System & App Protection Override", which the app needs anyway, already includes this one.

The log says at the start how it stands: `Input Monitoring: allowed`, `not allowed` or `not decided yet`.

## While a field waits for a key

The field must see what the key *is*, not what it has become. So `KeyTables` gives all keys back until the key is up again. Changes of other programs stay, and the page says so.

The wait ends with the page, and not with a part of it: `KeyboardPageState.whilePageIsShown` runs while the page is there, and whatever ends it gives the changes back. So does another window, another app, closing, minimising, or a keyboard that goes away.

macOS hands over some keys as something else, such as Mute, and some not at all. On European keyboards it swaps the numbers of two keys, which `KeyCodes.swift` undoes.

## Keys that are down when the table changes

This is read from `IOHIDKeyboardFilter.mm`, not tried.

- **A held key does not repeat forever.** On a new table, macOS lets go of each held key that the old or the new one changes, and the repeat stops with it.
- **A modifier can stay down.** When a held key swaps places, the release may be sent under the wrong name. Pressing and releasing that modifier helps. To repair it, the app would have to know which keys are held, and it reads none.
- **Caps Lock can stay on** when it becomes another key. So the app switches it off on that keyboard, once, with `HIDCapsLockState`. macOS does the same for its own "Modifier Keys".

What the user sets under "Modifier Keys" in System Settings is applied before our table.

## What it costs

The tables are read and written on the queue of the Host, which touches use too. One look takes about 11 ms with three keyboards, and 15 ms at most in 200 rounds on one Mac: 7 for the permission, 3 for the list, 1 for the tables. That happens at a start or stop, after a change of the settings, and a few times after a device comes or goes, never for a touch. Touches carry their own time, so a gesture is at most that much later. Writing a table is not measured.

If macOS does not give keys back, a stop takes about 0.1 s longer.

## Limits

- The module runs only while the app has its first permission, like all others, though changing keys would work without it.
- A trial copy and the installed app see each other as "another program". Keep the part off in one of them.
- **Two users who both run the app** share the tables, but each has notes of their own. When the Mac changes hands, one gives back while the other puts in, and either may take the other's lines for another program's. Nothing guards against that yet.
- The tables count for all users of the Mac, says TN2450. That is why the app gives the keys back when another user comes.
