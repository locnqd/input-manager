# What recovers by itself

Input Manager is meant to run for weeks without you looking after it. This page says what it gets over alone, and when it needs you.

**One rule comes first:** whenever something is not right, scrolling works as if the app were not there. A gesture that something interrupted does nothing. Make it again.

## Nothing to do for you

| What happens | What the app does |
|---|---|
| The Mac sleeps and wakes | It closes everything before, and opens it anew on waking. Gestures work again at once |
| The Mac wakes, but does not tell the app | All stays closed, and the icon is pale. Open the panel or switch anything, and gestures work again |
| A trackpad comes, goes or is replaced | It opens the trackpads that are there, a few seconds later at the most. After ten changes within a minute, it takes up to a minute |
| There is no trackpad | It waits for one. The panel says "No trackpad found" |
| Another user takes over the Mac | It closes everything until you are back, and changed keys do what they did |
| A keyboard with changed keys is plugged in again | Its changes should be back within a few seconds. Not tried on a real keyboard yet |
| macOS does not give changed keys back when you switch them off | It tries again every few seconds while it runs, and the panel says so |
| The app ends without giving changed keys back | It takes them back at its next start. [Without the app](../how-to/change-keys.md#when-a-key-is-stuck) |
| You take the permission away | It notices within a few seconds, and stops all gestures |
| You give the permission back | It goes on within a few seconds |
| The trackpad sends one odd report | That gesture does nothing |
| The trackpad falls silent in the middle of a touch | It frees scrolling after a second and opens the trackpad anew. Touches count again half a second later |
| The part that recognizes gestures fails | It starts that part anew |
| You change the settings file by hand | Your change counts as soon as the file is saved |
| You delete the settings file | The settings stay, and your next change writes the file again |
| The Mac takes the scrolling away from the app | It takes it back. If that happens again and again, it stops and waits for you: see "Scrolling is left as it is" below |
| The Mac does not let the app change scrolling at the start | It tries again for about eight seconds, and after each sleep |

## The panel says so, and you decide

| What the panel says | What it means | What to do |
|---|---|---|
| "Touch data is not usable" | Many reports of the trackpad made no sense. After an update of macOS, the app may not understand it any more | Switch "Trackpad gestures" off and on. If it comes back, look for a newer Input Manager |
| "Touches end without a word from the trackpad" | It fell silent three times within a minute | The same. Another trackpad may help |
| "Stopped after repeated faults" | The app itself failed three times within a minute | The same. Reports are welcome as [issues](https://github.com/locnqd/input-manager/issues), without a promise of an answer |
| "1 key needs Input Monitoring", or another line below "Changed keys" | Some changed keys do not count, all others do | See [Change what a key does](../how-to/change-keys.md#when-the-page-or-the-panel-says-something) |
| "Scrolling is left as it is" | The app could not change scrolling. Gestures work, but a swipe scrolls the page too | "Try Again" |
| "Somebody changed the settings file, and now it cannot be read" | The settings that you see in the window count, and the file is left alone | Put the file in order, or click "Start a New File" |
| "The settings file has entries that Input Manager cannot use" | The entries named there are of the wrong kind, beyond their limits or unknown. All others count | Put them in order in the file, or choose anew in the window. [What counts meanwhile](../reference/settings-file.md#what-the-app-does-with-it) |
| "Your settings are not saved" | The disk is full, or the file is read-only or locked, for example | Make room or allow writing, then click "Save Again" |

Switching off stops here on purpose. An app that goes on with data it does not understand might press keys that you did not ask for.

"Restart", on the page "App", opens all trackpads anew, those too that were given up.

## See afterwards what happened

The app writes into the log of macOS: starts and ends, sleep, the permission, trackpads, faults, and each gesture with the name of its action. It never writes which keys you press or change, what you select, search for or copy, nor which link or app you use. This shows the last hour:

```shell
/usr/bin/log show --last 1h --predicate 'subsystem == "io.github.locnqd.input-manager"'
```

macOS keeps it for some days. Whoever is an administrator of this Mac can read it.
