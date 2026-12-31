# How the app fits together

This page follows one gesture from the trackpad to the key, and says what happens when something goes wrong on the way. You do not need to know Swift to read it. What the core decides is on [another page](how-touches-become-actions.md).

```text
Trackpad module  ->  Host  ->  Rust core  ->  Host  ->  action queue  ->  macOS
```

| Part | Does | Never does |
|---|---|---|
| Trackpad module | Reads the fingers, and puts their times on the clock of the Mac | Decides anything |
| Host | Keeps the order, owns the core, the clock and the one timer, switches modules on and off | Knows a device or a key |
| Core | Decides what the fingers meant | Asks for the time |
| Action queue | Presses keys, clicks, opens links, one action after the other | Holds up the Host |

## One tap, step by step

Four fingers tap once. One tap is set to copy and two taps to something else, so the app has to wait. Times are in ms:

| Time | What happens |
|---|---|
| 0 | Four fingers land. macOS calls the Trackpad module, and calls it again about every 8 ms |
| 0 | The module finds the four positions and sends them to the Host. The Host puts them in its queue and asks the core |
| 0 | The core answers "block all scrolling" and "wake me". The Host keeps the first and sets its timer for the second |
| 64 | The first finger lifts. It is a tap, but nothing runs yet |
| 80 | The last finger lifts. The core answers "wake me after 350 ms" |
| 430 | The timer rings. The Host asks the core, which answers "run copy" |
| 430 | The Host hands "copy" to the action queue and is free again |
| 430 | The action queue presses ⌘C |
| 445 | It releases ⌘C. Only now may the next action begin |

If only one tap is set, there is nothing to wait for: ⌘C is pressed at 64.

The Host only keeps what the core says about scrolling. Nothing holds back scrolling yet.

## Searching for selected text

There is no way to ask every app what is selected, except to copy it. So the clipboard is borrowed:

1. Keep what is on the clipboard, in all its forms.
2. Press ⌘C, and look every 5 ms, for up to 180 ms, whether something new is there.
3. Read it, and put the old contents back, unless somebody copied something newer in the meantime.
4. Search for the text. If nothing was copied, open the link under the pointer instead.

**What can still get lost:** If the app in front answers after more than 180 ms, its copy stays on the clipboard. If Input Manager is killed between steps 2 and 3, so does the selected text. A normal quit waits for step 3.

## When something goes wrong

| What | Then |
|---|---|
| The core meets a fault | Scrolling is free at once, and a new core takes over. After three faults within a minute, the module is switched off, and the menu says so |
| The touch data makes no sense | The module is switched off, and the menu says "Touch data is not usable" |
| The permission is missing | No module runs, and the menu says where to grant it |
| The Mac slept | All modules start again, because there may be other trackpads |

**A new core never sees the rest of a touch.** Two fingers that are left of three would look like a tap of their own. So whenever there is a new core, the Host leaves out every trackpad with a finger on it until all have lifted. Fingers that are down in the first half second after a module started count as such a rest too.

## Off means off

A module that is off holds no device and no timer, and there is no core either. While nobody touches the trackpad, nothing runs: macOS calls the app when a finger arrives. The one exception is a missing permission: macOS does not tell when it is granted, so the app looks every 5 seconds until then.
