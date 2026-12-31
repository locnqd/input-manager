# How the app fits together

This page follows one gesture from the trackpad to the key, and says what happens when something goes wrong on the way. You do not need to know Swift to read it. What the core decides is on [another page](how-touches-become-actions.md).

```text
Trackpad module  ->  Host  ->  Rust core  ->  Host  ->  action queue  ->  macOS
   Mouse module  ->                                 ->  scroll gate   ->
```

| Part | Does | Never does |
|---|---|---|
| Trackpad module | Reads the fingers, and puts their times on the clock of the Mac | Decides anything |
| Mouse module | Says whether the mouse wheel has to be turned around | Sees a scroll event |
| Host | Keeps the order, owns the core, the clock and the timers, switches modules on and off | Knows a device or a key |
| Core | Decides what the fingers meant | Asks for the time |
| Action queue | Presses keys, clicks, opens links, one action after the other | Holds up the Host, or runs an action late |
| Scroll gate | Holds back scrolling during swipes, turns the wheel around | Waits for any other part |

## One tap, step by step

Four fingers tap once. One tap is set to copy and two taps to something else, so the app has to wait. Times are in ms:

| Time | What happens |
|---|---|
| 0 | Four fingers land. macOS calls the Trackpad module, and calls it again about every 8 ms |
| 0 | The module finds the four positions and sends them to the Host. The Host puts them in its queue and asks the core |
| 0 | The core answers "block all scrolling" and "wake me". The Host passes the first on to the scroll gate and sets its timer for the second |
| 64 | The first finger lifts. It is a tap, but nothing runs yet |
| 80 | The last finger lifts. The core answers "wake me after 350 ms" |
| 430 | The timer rings. The Host asks the core, which answers "run copy" |
| 430 | The Host hands "copy" to the action queue and is free again |
| 430 | The action queue presses ⌘C |
| 445 | It releases ⌘C. Only now may the next action begin |

If only one tap is set, there is nothing to wait for: ⌘C is pressed at 64.

What happens to scrolling meanwhile is on [its own page](how-scrolling-is-held-back.md).

## Late is worse than never

A key goes to the window that is in front when it is pressed. If something holds up an action for seconds, that may be another window, and ⌘W closes the wrong one. So each action carries the time at which it was due, and is dropped if it is more than **1 second** old when its turn comes.

*Example:* A search looks for a link, and the app in front does not answer for 2 seconds. Meanwhile, at 500, a swipe asks for "close tab". The search ends at 2000 without opening anything, and "close tab" is dropped.

**Why 1 second:** In ordinary use only another action holds up an action. The slowest is a search with nothing selected: 195 ms, and then the look for a link, which is over within a few 100 ms. By 1 second you have seen that nothing happened, and may have gone on.

- The time counts from the gesture, also if the timer or the Host was late.
- What can take long looks at the time again afterwards: a search before it presses ⌘C and before it opens anything, a click before it is made.
- Another app has 0.2 seconds for each question about its windows.
- What waits is also dropped when the app or a module is switched off, when you quit, and when the Mac goes to sleep. An action that has begun ends properly: keys are released, and the clipboard is given back.

The one tap that may still act late is [quirk 4](../reference/quirks.md), which comes from the core and is kept on purpose.

## Searching for selected text

There is no way to ask every app what is selected, except to copy it. So the clipboard is borrowed:

1. Keep what is on the clipboard, in all its forms. If macOS does not let the app read it, or one form cannot be read, the search ends here and touches nothing.
2. Press ⌘C, and look every 5 ms, for up to 180 ms, whether something new is there.
3. Read it, and put the old contents back, unless somebody copied something newer in the meantime.
4. Search for the text. If nothing was copied, open the link under the pointer instead.

**What can still get lost:** If the app in front answers after more than 180 ms, its copy stays on the clipboard. If Input Manager is killed between steps 2 and 3, so does the selected text. A normal quit waits for step 3.

**When a search does nothing:** The first time, a note below the menu bar icon says why, and from then on the menu does. If macOS does not allow reading the clipboard, a button in the menu makes macOS ask. If something on the clipboard cannot be kept, copying something else helps.

## When something goes wrong

| What | Then |
|---|---|
| The core meets a fault | Scrolling is free at once, and a new core takes over. After three faults within a minute, the module is switched off, and the menu says so |
| macOS switches the scroll gate off because it was slow | It is switched on again. The third time within a minute it is closed, scrolling is left as it is, and the menu says so |
| The touch data makes no sense | The module is switched off, and the menu says "Touch data is not usable" |
| A module cannot start, such as without a trackpad | The menu says why, and the Host tries again every 5 seconds and when the Mac wakes up |
| The permission is missing | No module runs, and the menu says where to grant it |
| The Mac goes to sleep | Whatever waited is dropped |
| The Mac slept | All modules start again, because there may be other trackpads |

**A new core never sees the rest of a touch.** Two fingers that are left of three would look like a tap of their own. So whenever there is a new core, the Host leaves out every trackpad with a finger on it until all have lifted. Fingers that are down in the first half second after a module started count as such a rest too.

## Off means off

A module that is off holds no device and no timer, and there is no core either. While nobody touches the trackpad, nothing runs: macOS calls the app when a finger arrives. The scroll gate is only there while a module that is on needs it.

In three cases the app looks again every 5 seconds, because macOS does not tell:
- while the permission is missing;
- while a module is on but cannot start;
- while the Mouse module is on, whether "Natural scrolling" was changed.
