# How the app recovers

Which faults the app gets over, who notices them, and why it stops at some. What the user sees is in [What recovers by itself](../../user/explanation/what-recovers-by-itself.md).

## Three rules
1. **Free first.** Whatever goes wrong, the core is dropped. With it goes all that it asked for: scrolling is free, no timer runs, and no action waits.
2. **The rest of a touch never counts.** After each new start, a touch that may have begun before is left out until all fingers are up.
3. **Anew, but not for ever.** One fault costs one gesture. Three of a kind within a minute switch the module off, and the panel says why.

## Who notices what

| What happens | Who notices | What follows |
|---|---|---|
| Sleep, wake, another user | `SystemWatch` in `App`, from the notices of macOS | Sleep: `Host.fallAsleep` closes all modules and the scroll gate, because some time passes before the Mac really sleeps and after it wakes. Wake: `Host.restartModules`. Another user: `Host.setAway` closes all modules and the scroll gate |
| A trackpad comes or goes | `DeviceWatch` in `Modules/Trackpad`, from IOKit | The event `devicesChanged`. The Host looks 0.5, 1.5 and 3 s later, and opens the module anew only if `hasOtherDevices` says so. See below |
| The permission | `Permission` in `App` looks every 3 s, and when the panel opens. macOS does not tell | The modules start or stop |
| Times that stand still or run backwards, are no number, or more than 500 reports in a second | `ReportCheck` in `Modules/Trackpad` | The report goes on as one that the core counts as unusable |
| Impossible positions or counts | The core | It leaves the touch out. Too many without good touches between them: "Touch data is not usable" |
| No report for 1 s while a finger is down | The Host. The recordings have a report at least every 16 ms, also while fingers rest | The module is opened anew. The third time within a minute, it is switched off |
| The core fails | The Host | A new core at the next event. The third time within a minute, the module that sent the event is switched off |
| The settings file changes | `FileWatch` in `SettingsStorage`, from FSEvents, also behind a link. The app looks too when the panel opens and before each change of its own | A good file counts at once. Another one is left alone: `SettingsKeeper.Trouble`. Single entries that cannot be used are named, and the rest counts: `AppSettings.unusable` |

The scroll gate has its own page: [How scrolling is held back](how-scrolling-is-held-back.md).

## Why it looks for trackpads three times
MultitouchSupport may list a trackpad later than IOKit tells of it, and one can come while the others are being opened. So the Host looks after each start too, not only after a notice. The watch begins before the trackpads are listed, so nothing is lost between the two.

Each trackpad has a number in the registry of IOKit that is new each time it comes. Only if the numbers differ from those that were opened, the module is opened anew: that ends the touch that is going on. The first look comes before a trackpad that is gone counts as silent.

If the numbers ever differed each time, this would end every touch. So ten times within a minute is the most. Then the trackpads that are open stay open, and the Host looks again when the minute is over.

## What it cannot know
- **A trackpad that macOS lists more than 3 s after its last notice** stays closed until the next start of the module. "Restart" opens it. No such case is known.
- **A wake-up that macOS does not tell of.** All stays closed then, scrolling is free, and the panel says "Paused while the Mac sleeps". Opening the panel or the window, or switching anything, proves that the Mac is awake: `AppModel` opens all again. A change of the file by hand or of the permission proves nothing, as it can come right before the sleep.
- **The user is still there between the notice of sleep and the sleep.** Whoever opens the panel in those seconds opens the trackpads again. The clock of the app stands still during sleep, so a tap made right before it, which still waits for a second one, acts on waking up.
- **A trackpad that says nothing since it was opened** looks like one that nobody touches. If fingers were already down, the rest of their touch can then count as a new one.
- **Two writers in the same moment.** The app looks at the settings file right before it writes. Whoever saves in between, a few thousandths of a second, loses the change.
- **A change in the window while the file is broken** counts until the file is in order. Then the file wins.

## Let it fail on purpose
A build for developers has a switch that lets every core fail at the same report. About 120 reports are one second with fingers on the trackpad:

```shell
swift run --package-path mac InputManager --settings-folder "$(mktemp -d)" --core-fails-after 300
```

This uses the real trackpad, and needs the permission for keys. With `--settings-folder`, your own settings are left alone. Builds for users do not have the switch, and CI checks that.

## Play thousands of days
`RandomRecoveryTests` plays 10,000 made-up days: touches on two trackpads mixed with sleep, users, the permission, trackpads that are listed late, silence and changes of the settings, some of it at once. After each event scrolling has to be free and no key may be down. While the Mac falls asleep, nothing may be open or act. In the middle of a day, single swipes, taps and double taps have to run their action exactly once. At the end of a day the panel has to be right, and the next swipe has to work without a click. The seeds are fixed. A day that fails is named, with its events and the log of the app. Fewer days, for a quick look:

```shell
RANDOM_DAYS=500 swift test --package-path mac --filter RandomRecoveryTests
```

## Read the log
```shell
/usr/bin/log stream --predicate 'subsystem == "io.github.locnqd.input-manager"'
```

Lines begin with what they are about, such as `trackpad:`, `scrolling:`, `core:` or `settings file:`. The log is public on that Mac. **Never write into it what the user selected, copied or opened, nor a path.**
