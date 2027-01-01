# Measurements

What Input Manager costs: processor time, delay and scrolling beside MacGesture 4.5.3, and its own memory.

Input Manager should come close to MacGesture 4.5.3, not beat it. It needs 4 to 7 times the processor time for touches, and its actions come at most 0.2 ms later. In ordinary use it took more memory, 56 MB against 21 MB, in a [rough comparison](#ordinary-use).

All of it, except [ordinary use](#ordinary-use), was measured on 2027-01-01 on one Mac with an Apple chip and macOS 27.3. Other programs were open, so the numbers differ from run to run. Nobody measured with a hand on the trackpad.

| What was measured | Commit |
|---|---|
| Input Manager: touches, delay, scrolling | `17d5268` |
| Input Manager before reports waited | `02d36f1` |
| Input Manager: memory | `f4d4a59`, with a few lines added that open and close the window |
| MacGesture 4.5.3 | `73ead68` in its own repository. Only its code for touches and scrolling ran, with stand-ins for keys, clipboard and apps |

## Processor time for touches

Both were built for release, got the same reports at the pace of a real trackpad, and ran three times with their default settings. No key was pressed. Times are in ms of processor time for the whole run, without what the player of the reports needs itself:

| Reports | Input Manager | Input Manager before reports waited | MacGesture 4.5.3 |
|---|---|---|---|
| One finger moves the pointer, made up: 5,010 reports in 43 s | 39 to 45 | 145 to 155 | 6 to 7 |
| A recording of all kinds of gestures: 10,995 reports in 350 s | 146 to 172 | 379 to 492 | 32 to 39 |

So one finger that moves all the time costs about 0.1 % of one processor core, and MacGesture 4.5.3 about 0.015 %.

**Why it is more:** In MacGesture, the thread on which macOS reports the touches does all the work. Here that thread hands them to the Host, so that nothing that hangs can hold up macOS. Waking the Host costs more than what it does then. [Some reports wait](../explanation/how-the-app-fits-together.md#why-some-reports-wait) for this reason.

**What it leaves out:** what macOS needs to bring the touches to the app, and the actions themselves.

## From the last finger to the action

The same three runs of the recording. It holds 70 prompts, each a gesture that a person was asked to make. In 68 both apps do the same: an action in 43, and nothing in 25. In the other two, the person pinched or spread four fingers: MacGesture takes that for a swipe and closes or opens tabs, and Input Manager does nothing, [on purpose](quirks.md#where-the-app-differs-on-purpose).

37 prompts led to exactly one action that could be timed in both apps. Counted is the time at which the action would begin:

| | Input Manager | MacGesture 4.5.3 |
|---|---|---|
| A tap that waits for another one | 350 to 351 ms | 371 to 373 ms |
| The same, but a touch follows that is no tap: two prompts | 102 to 103 and 142 to 143 ms after that touch | 124 to 125 and 164 to 165 ms |
| A swipe, or a tap that waits for nothing | Less than 0.2 ms after the report that decides it | At that report |

Over all 37, Input Manager was 0.2 ms later at most, and up to 23 ms earlier.

## A scroll event

The function that macOS calls for each event, called 200,000 times in a row with the same made-up event. Middle value of seven such rounds, in millionths of a ms:

| Event | Input Manager | MacGesture 4.5.3 |
|---|---|---|
| Mouse wheel, turned around | 57 | 47 |
| Trackpad, let through | 22 | 42 |
| Rolling on after the fingers lifted | 19 | 59 |
| Trackpad, held back | 21 | 33 |

Nobody can feel any of these. What can be felt is a wait for something else: [measure scrolling](../how-to/measure-scrolling.md) looks for that.

## Memory

Read with `footprint`, the number that Activity Monitor calls "Memory". The app had all modules off, and its settings window opened beside the screen:

| | The window is let go when it closes | The window is kept, as before |
|---|---|---|
| Just started | 14 MB | 15 MB |
| Settings window open | 52 to 57 MB | 56 to 57 MB |
| Settings window closed again | 46 to 47 MB | 56 MB |

What stays after closing is mostly small pieces of memory that the first window brings with it. Which part of SwiftUI or of the app holds them was not found out.

With the window on the screen and the modules on, it can be more: 147 MB with the window open and 80 to 90 MB afterwards were seen in an earlier version. How they were counted is not known, and nobody measured it again.

## Ordinary use

Both apps on the same Mac while somebody worked with it, read with `ps`:

| | Running for | Memory | Processor time |
|---|---|---|---|
| MacGesture 4.5.3 | 37 hours | 21 MB | 58.5 s |
| Input Manager, its settings window opened before | 65 minutes | 56 MB | 2.9 s |

**This is only a rough comparison.** The times differ in length and lie on different days, and nobody counted how much the trackpad was used. The memory that `ps` shows is not the number of the table above, which comes from `footprint`.
