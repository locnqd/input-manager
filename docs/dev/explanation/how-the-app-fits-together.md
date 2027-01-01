# How the app fits together

This page follows one gesture from the trackpad to the key, and says what happens when something goes wrong on the way. You do not need to know Swift to read it. What the core decides is on [another page](how-touches-become-actions.md).

```text
Trackpad module  ->  Host  ->  Rust core  ->  Host  ->  action queue  ->  macOS
   Mouse module  ->                                 ->  scroll gate   ->
Keyboard module  <-  Host                           ->  macOS
```

| Part | Does | Never does |
|---|---|---|
| Trackpad module | Reads the fingers, and puts their times on the clock of the Mac | Decides anything |
| Mouse module | Says whether the mouse wheel has to be turned around | Sees a scroll event |
| Keyboard module | Tells macOS [which key becomes which](how-keys-are-changed.md) | Hears a key |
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
| 8 to 56 | The same fingers are still down. Nothing can happen yet, so these reports [wait](#why-some-reports-wait), and the Host sleeps |
| 64 | The first finger lifts. The Host gets this report and all that waited, and asks the core about each. It is a tap, but nothing runs yet |
| 80 | The last finger lifts. The core answers "wake me after 350 ms" |
| 430 | The timer rings. The Host asks the core, which answers "run copy" |
| 430 | The Host hands "copy" to the action queue and is free again |
| 430 | The action queue presses ⌘C |
| 445 | It releases ⌘C. Only now may the next action begin |

If only one tap is set, there is nothing to wait for: ⌘C is pressed at 64.

What happens to scrolling meanwhile is on [its own page](how-scrolling-is-held-back.md).

## Why some reports wait

A trackpad reports 125 times a second while a finger is on it, also when you only move the pointer. The work on one report is tiny. What costs is waking the thread of the Host for it.

A tap or a swipe ends when a finger lifts, so a report with the same fingers as the one before changes nothing at once. It waits in the `Inbox` of the Host. The Host is called when the number of fingers or the trackpad changes, for anything that is no touch, and when enough reports wait: 10, about 80 ms, or 25, about 200 ms, for one finger, which only moves the pointer. It then takes all of them in their order, each with its own time. Before the timer of the core or the check for a silent trackpad does anything, the Host takes what waits as well.

So the core is asked the same questions in the same order as if nothing had waited, and every action runs at the same time. This is what can differ:

- **An impossible place** reported by the same fingers is noticed later, by as long as the reports wait.
- **Scrolling** is held back until 1 second after the last report that the Host *took*, not the last that came. If the core fails on a report that waited, scrolling is free up to about 80 ms later. If the trackpad falls silent right then, it can be up to about 960 ms later.
- **A module is switched or started anew directly,** such as when a trackpad comes or goes: the reports that wait are dropped, and the core never hears of them. Its touch would have been dropped anyway. Before sleep, new settings and the end of the app, the Host takes them first.

## Late is worse than never

A key goes to the window that is in front when it is pressed. If something holds up an action, that may be another window, and ⌘W closes the wrong one. So each action carries the time at which it was due. When its turn comes, it is dropped in two cases:

- **Another app is in front now than at that time.** If the same one is back, the action still runs: a browser that opens a link in the background is in front for a moment too. A gesture made in that very moment is dropped, because nobody knows which of the two windows it was meant for.
- **It is more than 1 second old.**

*Example:* A search looks for a link until 700. Meanwhile, at 300, a swipe asks for "close tab", and at 600 you go to another app. At 700 it is the turn of "close tab": 600 is later than 300, so it is dropped. If you swipe at 650, in the new app, it runs. If you stay but the search takes until 2000, "close tab" is dropped because it is too old.

Mission Control, Launchpad and Spotlight look the same in every app, so only the second rule counts for them.

**What it does not prevent:** A tap that may become a double tap waits for up to 350 ms before its action is due. If you go to another app in that time, the action lands there, as in MacGesture 4.5.3.

**What it cannot tell:** another window or tab of the *same* app. If you change windows within that second, a held up action lands in the new one. To notice that, the app would have to ask the app in front about its window for every action, and that app may take long to answer. A few ms also pass until macOS says that another app is in front. And a panel such as Spotlight or a launcher takes the keys without counting as the app in front, so a held up key can land there.

**Why 1 second:** In ordinary use only another action holds up an action. The slowest is a search with nothing selected: 195 ms, and then the look for a link, which is over within a few 100 ms. By 1 second you have seen that nothing happened, and may have gone on.

- The time counts from the gesture, also if the timer or the Host was late.
- What can take long checks both again afterwards: a search before it presses ⌘C and before it opens anything, a click before it is made.
- Another app has 0.2 seconds for each question about its windows.
- An app that is never in front can be slowed down by macOS ("App Nap"), and its timers ring late then. Apple names no exception for apps in the menu bar. So while a gesture can come, Input Manager asks macOS not to do that. The Mac and its screen still go to sleep on their own.
- What waits is also dropped when the app or a module is switched off, when you quit, and when the Mac goes to sleep. An action that has begun ends properly: keys are released, and the clipboard is given back.

The core keeps the same rule: a tap that waited for a second one is dropped if its time was over more than a second ago. One limit stays: if some fingers of a tap rest on the trackpad, it is complete only when they lift, and acts then ([quirk 7](../reference/quirks.md#7-fingers-that-lift-one-by-one-still-make-a-tap)).

## Searching for selected text

There is no way to ask every app what is selected, except to copy it. So the clipboard is borrowed:

1. Keep what is on the clipboard, in all its forms. If macOS does not let the app read it, or one form cannot be read, the search ends here and touches nothing.
2. Press ⌘C, and look every 5 ms, for up to 180 ms, whether something new is there.
3. Read it, and put the old contents back, unless somebody copied something newer in the meantime.
4. Search for the text. If nothing was copied, open the link under the pointer instead.

**What can still get lost:** If the app in front answers after more than 180 ms, its copy stays on the clipboard. If Input Manager is killed between steps 2 and 3, so does the selected text. A normal quit waits for step 3.

**When a search does nothing:** That is so if the clipboard cannot be read or kept, or if the search took more than a second. The first time, a note below the menu bar icon says why, and from then on the panel does. If macOS does not allow reading the clipboard, a button in the panel makes macOS ask. If something on the clipboard cannot be kept, copying something else helps. If you went to another app or switched the app off, it ends without a word.

## When something goes wrong

| What | Then |
|---|---|
| The core meets a fault | Scrolling is free at once, and a new core takes over. After three faults within a minute, the module is switched off, and the panel says so |
| macOS switches the scroll gate off because it was slow | It is switched on again. The third time within a minute, or the sixth within a day, it is closed, scrolling is left as it is, and the panel says so |
| The touch data makes no sense | The module is switched off, and the panel says "Touch data is not usable" |
| A module cannot start, such as without a trackpad | The panel says why, and the Host tries again every 5 seconds and when the Mac wakes up. There you can try at once, or switch the module off |
| Part of a module does not work, such as the changed keys of one keyboard | The module goes on and tells the Host with `ModuleEvent.trouble`. The panel says what is missing |
| The permission is missing, or is taken away | No module runs, the scroll gate is closed, and the panel says where to grant it. Once it is granted, all of it comes back by itself |
| The Mac goes to sleep | All modules and the scroll gate close until it wakes up, and whatever waited is dropped |
| The Mac slept | All modules start again |

[How the app recovers](how-the-app-recovers.md) has all of it: other users, trackpads that come and go, odd reports, and a settings file changed by hand.

**A new core never sees the rest of a touch.** Two fingers that are left of three would look like a tap of their own. So whenever there is a new core, the Host leaves out every trackpad with a finger on it until all have lifted. Fingers that are down in the first half second after a module started count as such a rest too.

## When you change a setting

The panel and the window change one value in `AppModel`, which holds all settings. From there it goes two ways:

1. **To the file,** at once. New contents go into a second file, which takes the place of the first only when all of it is on the disk. So there is never half a file.
2. **To the Host,** which takes it in its turn, after the touches that came before. It frees scrolling, lets go of the core and drops the actions that wait. The action queue learns the shortcuts and how links open, and a new core gets the new settings. The new setting counts from the next touch.

*Example:* You swipe with four fingers, and another setting arrives in the middle. Scrolling is free from that moment, no action runs, and the fingers still on the trackpad are left out until all have lifted.

Each module brings its own page and its own section of the file. The app puts the pages into the window in the order of one list, `AllModules.swift`, and knows nothing about what is on them.

## Off means off

A module that is off holds no device and no timer, and there is no core either. The one exception is a changed key that macOS has not given back: the app keeps trying. While nobody touches the trackpad, almost nothing runs: macOS calls the app when a finger arrives. The scroll gate is only there while a module that is on needs it.

Some things the app has to look up again and again, because macOS does not tell:
- every 3 to 4 seconds, whether it has the permission. **An open gate without the permission could hold up all scrolling,** so this never stops;
- every 5 seconds, while a module is on but cannot start, whether it can now;
- every 5 seconds, while the Mouse module is on, whether "Natural scrolling" was changed;
- every 5 seconds, while a changed key needs Input Monitoring, whether that was granted or taken back;
- every 5 seconds, while macOS has not given changed keys back, whether it does now;
- every 2 seconds, while the settings window is open at the page "Keyboard", which keyboards there are;
- every 5 seconds, while the scroll gate is open, whether macOS has taken it away.
