# The settings file

Everything you choose is in one file. This page lists what stands in it, for whoever wants to copy it to another Mac, keep a second version, or change it by hand.

```text
~/Library/Application Support/input-manager/settings.json
```

"Show in Finder" on the page "App" leads there. Only you can read the file.

**You can change the file while Input Manager runs.** Your change counts as soon as you save it. If the app cannot read what you saved, it leaves the file alone and says so. Until the file is in order, the settings that you see in the window count.

## What the app does with it

| What it finds | What it does |
|---|---|
| No file at the start | It writes one, with the [settings from MacGesture](settings-from-macgesture.md) if there are any, else with the defaults |
| A name is missing | The default counts |
| A value of the wrong kind, such as `"on": "false"` or `"on": 0` instead of `"on": false` | The default counts. The good values beside it count too |
| A number is too small or too large | The nearest one allowed counts |
| An unknown action | That gesture does nothing. The name stays until you choose another action |
| A shortcut with an unknown key or modifier, such as `cmd` instead of `command` | It does nothing. It stays in the file until you record another |
| An unknown key or keyboard below `keyboard` | That change does not count. It stays in the file |
| A name it does not know | It stays in the file |
| The file is damaged at the start | It is kept beside the new one under a dated name, such as `settings 2027-01-31 18.05.09.json`. The defaults count, and the panel says so |
| The file is damaged while the app runs | It is left alone, and the settings that you see in the window count. What you change in the window lasts until the file is in order, or until you click "Start a New File": then the damaged one gets a dated name |
| The file is gone while the app runs | The settings stay. The next change writes the file again |
| A newer app wrote it, or it cannot be read, or `settings.json` is a folder or a link that leads nowhere | It is left alone. At the start the defaults count. While the app runs, the settings that you see in the window go on. What you change lasts until you quit, unless you click "Start a New File": then the old one gets a dated name |
| The file is read-only or locked | The app reads it, but does not replace it by itself, also if it is damaged. The panel says so at your first change, and what you change lasts until you quit |
| It cannot be saved, such as on a full disk | The old file stays whole. The panel says so, and what you change lasts until you quit |

**The panel names every entry that the app cannot use as it is,** such as `trackpad.taps.window_ms`: those of the wrong kind, beyond their limits, or with an unknown action, key or modifier. If there are more than five, it shows four and how many more there are, and the [log](../explanation/what-recovers-by-itself.md#see-afterwards-what-happened) has all of them. The file stays in use. Most entries of a page are written anew when you change something there, and then a wrong value is replaced. Right before, the app keeps a copy of the file under a dated name.

If the file is damaged, unreadable or from a newer app, or `app.opens_at_login` is neither `true` nor `false`, the app does not know whether you want it to open at login, so it leaves that as macOS has it.

A link at `settings.json` stays a link: the app reads and writes the file that it leads to, and a dated name is given in that file's folder.

Only one Input Manager at a time can use a folder. A second one says so and quits. The empty file `.in-use` is there for that.

## An example

This file sets three things and leaves the rest to the defaults:

```json
{
  "version": 1,
  "trackpad": {
    "taps": { "window_ms": 300 },
    "five_finger_taps": {
      "on": true,
      "once": {
        "action": "custom_shortcut",
        "shortcut": { "key_code": 40, "modifiers": ["command", "shift"] }
      }
    }
  }
}
```

## The names

`version` is 1. All other names are in one of five sections.

### `app` and `actions`
| Name | Default | What it means |
|---|---|---|
| `app.enabled` | `true` | The switch at the top of the panel |
| `app.opens_at_login` | `true` | Counts only while the app is in `/Applications` |
| `actions.opens_links_in_background` | `false` | The window in front stays there when a gesture opens a link |

### `mouse`
| Name | Default | What it means |
|---|---|---|
| `mouse.on` | `false` | Reverse the mouse wheel |

### `keyboard`
| Name | Default | What it means |
|---|---|---|
| `keyboard.key_changes.on` | `false` | Changed keys |
| `keyboard.key_changes.keyboards` | empty | What changes, for each keyboard |

```json
"keyboards": {
  "1234:00ab": {
    "name": "PC Keyboard",
    "keys": { "left_command": "left_option", "left_option": "left_command" }
  }
}
```

A keyboard is called `built_in`, or by the numbers of its maker and its model: twice four digits, 0 to 9 and a to f, in small letters. The window fills this in for you. `name` is only for the page while the keyboard is not connected.

In `keys`, the key before the colon becomes the one after it. Each key can stand in front once, and a key that becomes itself does not count. These are all names:

| Group | Names |
|---|---|
| Letters and digits * | `a` to `z`, `0` to `9` |
| Signs * | `minus`, `equal`, `left_bracket`, `right_bracket`, `backslash`, `semicolon`, `quote`, `grave`, `comma`, `period`, `slash` |
| Modifiers | `left_` or `right_`, then `control`, `shift`, `option`, `command`. Also `caps_lock` |
| Editing | `space`, `return`, `escape`, `delete`, `tab`, `forward_delete`, `help`, `menu` |
| Going places | `home`, `end`, `page_up`, `page_down`, `left_arrow`, `right_arrow`, `up_arrow`, `down_arrow` |
| Function keys | `f1` to `f20` |
| Number pad | `keypad_` and then `0` to `9` *, `slash` *, `star` *, `minus` *, `plus` *, `period` *, `equal` *, `clear`, `enter`, `comma` |
| Some keyboards only | `iso_section` *, `jis_underscore`, `jis_yen`, `jis_kana`, `jis_eisu` |

Those with a star need [Input Monitoring](../how-to/change-keys.md#letters-digits-and-the-number-pad-need-a-permission) to be changed. To become one of them needs nothing. Signs are named after their place on a US keyboard.

`changed-keys.json`, in the same folder, is no setting: the app notes there what it has changed, to take it back after a crash. It can stay there after you unplug a keyboard, which does no harm.

### `trackpad`: gestures
`trackpad.on` switches all of them, and is `true` at first.

| Name | At first | Holds |
|---|---|---|
| `three_finger_taps` | on: `search_google`, `none`, `none` | `on`, and `once`, `twice`, `three_times` |
| `four_finger_taps` | on: `new_tab`, `close_tab`, `reopen_tab` | the same |
| `five_finger_taps` | off: `none`, `none`, `none` | the same |
| `three_finger_swipes` | on: `mission_control`, `app_expose` | `on`, and `up`, `down` |
| `four_finger_swipes` | on: `new_tab`, `close_tab` | the same |

Each gesture, such as `once` or `up`, holds an `action` and may hold a `shortcut`:

| Group | Actions |
|---|---|
| Browser | `search_google`, `new_tab`, `close_tab`, `reopen_tab`, `refresh_page` |
| Editing | `copy`, `paste`, `undo` |
| Mouse | `middle_click`, `right_click` |
| macOS | `mission_control`, `app_expose`, `launchpad`, `spotlight` |
| Other | `custom_shortcut` presses the `shortcut` beside it, `none` does nothing |

`launchpad` opens "Apps", the overview of all apps in Spotlight. macOS 26 put it in the place of Launchpad.

A `shortcut` has a `key_code`, the number that macOS gives to a key, and `modifiers`: any of `command`, `shift`, `option`, `control`. It is easier to record it in the window. It stays when you choose another action, so that you can go back to it.

### `trackpad`: limits
Times are in milliseconds. Distances are parts of the trackpad: 0.03 is 3 % of its width or height. The window shows four of these, those with a star.

| Name | Default | Allowed | What it means |
|---|---|---|---|
| `taps.longer_than_ms` | 20 | 0 to 500 | A shorter touch is no tap |
| `taps.at_most_ms` * | 120 | 50 to 1000 | A longer touch is no tap |
| `taps.window_ms` * | 350 | 150 to 1000 | The next tap must end within this time |
| `taps.moves_less_than` * | 0.03 | 0.005 to 0.5 | Fingers that slide further make no tap |
| `swipes.at_least_ms` | 10 | 0 to 1000 | A shorter swipe does not count |
| `swipes.at_most_ms` | 3000 | 100 to 10000 | A longer swipe does not count |
| `swipes.one_report_ms` | 12 | 0 to 100 | The time counted for a swipe that the trackpad reported only once |
| `swipes.distance` | 0.08 | 0.02 to 1 | How far a swipe has to go |
| `swipes.straightness` | 1.5 | 0 to 10 | How many times further up or down than sideways |
| `swipes.movement_begins_at` | 0.015 | 0 to 0.5 | Fingers that moved this far no longer rest |
| `scrolling.held_back_by_swipes` * | `true` | | The page stays still during swipes |
| `scrolling.opening_ms` | 30 | 0 to 500 | How long scrolling is held back when 3 or 4 fingers land, before it is clear what they do |
| `scrolling.momentum_ms` | 2000 | 0 to 5000 | How long the page is kept from rolling on after a swipe |
