# How touches become actions

This page explains the core, the part in `core/` that decides what your fingers meant. You do not need to know Rust to read it.

## What goes in, what comes out

A trackpad sends a **report** about every 8 ms while it is touched: how many fingers, and where. The core gets each report together with its time. It answers with a list of **commands**, often an empty one:

| Command | Meaning |
|---|---|
| Run action X | A gesture is certain. Do what it is set to do |
| Block scrolling: nothing, momentum or everything, for at most N ms | A swipe must not also scroll the page. "Momentum" is the scrolling that rolls on after the fingers left. While fingers hold the block, each report says it anew |
| Wake me after N ms | Something is due then, even if no finger moves |
| Touch data is not usable | Too many reports could not be true |

## The states of a touch

```text
          3 or more fingers down          the first finger lifts
Waiting ------------------------> Down ---------------------------> Over
   ^                                                                  |
   +------------------------- no finger is left ----------------------+
```

- **Waiting.** One or two fingers are normal pointing and scrolling. The core ignores them.
- **Down.** The core remembers when and where the fingers landed, how far they have moved, and the most fingers seen. One more finger starts this state again.
- **Over.** The core judges the touch when the *first* finger lifts, because nobody lifts all fingers at the same moment. What the others still do is ignored.

The verdict is usually one of three:

| Verdict | When, with the default settings |
|---|---|
| Swipe | At least 8 % of the trackpad up or down, at least 1.5 times as far as to the side, and all fingers the same way together |
| Tap | Longer than 20 ms, at most 120 ms, and moved less than 3 % |
| Neither | Everything else, such as resting fingers or a pinch |

With four fingers there is one more: a **sliding tap**, as quick as a tap but with fingers that slid. Next to another tap it makes a double tap. Alone it is a swipe, or nothing. [Where the app differs on purpose](../reference/quirks.md#where-the-app-differs-on-purpose) has the limits.

## Why a tap sometimes waits

If two or three taps are set to do something, the first tap cannot act at once: a second one may follow. So it waits for a **window**, 350 ms by default. If only one tap is set, it acts immediately.

Here is one tap with four fingers, set to paste, with a double tap set too. Times are in ms:

| Time | What happens | What the core says |
|---|---|---|
| 0 | Four fingers land | Block all scrolling, for at most a second. Wake me (for its own checks) |
| 64 | The first finger lifts after 64 ms, without moving | Nothing: a tap, but it waits for the last finger |
| 80 | The last finger lifts | Wake me after 350 ms. Block only momentum, for at most 2 seconds |
| 430 | Nothing else came | Run "paste" |

A second tap whose last finger lifts at 300 would make it a double tap instead, and "paste" would never run.

## Why the core has no clock

The core never asks what time it is. It is told, with every event. When it needs to act later, it asks to be woken.

- **Tests do not wait.** Half a second is only a number, so hundreds of gestures take a moment.
- **The same input always gives the same result.** A recording can be played again and again. If a result changes, the code changed.
- **A busy Mac does no harm.** If the wake-up comes late, the core still decides by the times of the touches. An early or extra wake-up does nothing.

## When the data is wrong

macOS does not document its touch data, so the core checks each report: positions far outside the trackpad, impossible finger counts, two fingers in exactly the same place. One such report spoils its touch: no action rather than a wrong one. Three such reports give the command "touch data is not usable". Each good touch in between makes up for one of them.

If a trackpad falls silent in the middle of a touch for a second, the core forgets the touch and frees scrolling. Of two trackpads touched at once, the one touched first counts.

## Where to find it

`core/src/trackpad.rs` holds the order of the steps. Each step is one file in `core/src/trackpad/`:

| Step | File |
|---|---|
| 1. Can this report be true? | `frame_check.rs` |
| 2. Is it the trackpad we follow? | `devices.rs` |
| 3. Follow the fingers | `touch.rs` |
| 4. Swipe, tap or neither? | `verdict.rs` |
| 5. Wait for another tap | `tap_sequence.rs` |
| 6. Hold back scrolling | `scroll_gate.rs` |
