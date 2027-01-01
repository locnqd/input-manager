# How scrolling is held back

A swipe with three or four fingers must not also scroll the page. This page says how the app prevents that, and why scrolling never waits for it or stays stuck.

macOS lets an app stand in the way of every scroll event of the Mac. Whatever that app does, all scrolling waits for it. In MacGesture 4.5.3 this place was on the main thread, beside actions that wait up to 180 ms for the clipboard. Here it is the **scroll gate**, on a thread of its own that does nothing else.

```text
fingers       ->  Trackpad module  ->  Host  ->  core  ->  Host
                                                            |  "hold back everything until 1080"
                                                            v
                                                     [ two numbers ]
                                                            ^  reads them, waits for nobody
                                                            |
scroll event  ->  macOS  ------------------------------>  gate  ->  the app under the pointer
```

The upper way may take as long as it likes. The lower way only reads two numbers and the clock.

## One swipe, step by step

Four fingers swipe down, with three- and four-finger swipes both set. Times are in ms:

| Time | What happens | Scrolling |
|---|---|---|
| 0 | Four fingers land. The core says "hold back everything until 1000" | Held back |
| 80 | Ten more reports have come, one every 8 ms, and the Host takes them together: "until 1080". So it goes on, about every 80 ms | Held back |
| 200 | The first finger lifts, and the action of the swipe begins. It may wait for 180 ms | Held back. The gate does not wait with it: an event is through in about 0.001 |
| 208 | The last report with three fingers: "until 1208" | Held back |
| 216 | All fingers are up: "hold back only momentum until 2208" | What rolls on by itself is held back |
| 700 | Two fingers land for ordinary scrolling. They could be the first of four, so: "everything until 730" | Held back |
| 730 | There are still two: "hold back nothing" | Free |

macOS lets scrolling roll on after the fingers have left. That is the momentum, and after a swipe nobody wants it. A new touch ends it, so the gate lets it go then.

## How long each block lasts

| Block | Ends after | Why |
|---|---|---|
| A new touch, any number of fingers | 30 ms | Fingers land one after the other. Two may be the beginning of four |
| Three or four fingers are down | 1000 ms after the last report | Reports come about every 8 ms. After a second of silence the touch is forgotten |
| Momentum | 2000 ms after the last report with three or four fingers | By then the rolling has mostly ended |
| Whatever the gate is told | **5000 ms at most** | A last limit, in the gate itself |

The first three are settings of the core. **The 5000 ms change nothing in normal use:** the longest block in ordinary use is 2000 ms, and the most the settings allow is 5000 ms.

If only swipes with three fingers do something, four fingers hold back nothing while they are down, and the other way round.

## Why it always comes free again
- **Each block carries its own end.** The gate compares it with the clock for each event. Nobody has to tell it that a block is over, so it also ends while the Host, the core or an action hangs. *Example:* The Host hangs in the middle of the swipe above, right after the report at 96. That one still waits, and the Host last took reports at 80. So scrolling is free at 1080.
- **The end counts from the touch,** not from the moment the Host got to it. A Host that wakes up late holds back nothing for old touches.
- **The app is killed:** macOS takes the gate away with it.
- **macOS finds the gate too slow** and switches it off. Scrolling is free from then on. The app switches the gate on again and counts. The third time within a minute, or the sixth within 24 hours, it closes the gate for good, and the panel says so. "Try Again" opens it. The hours count only while the Mac is awake, and the count begins anew after sleep, because the gate is opened anew then.
- **The permission is taken away.** The app looks every 3 to 4 seconds and closes the gate. It also looks before it switches the gate on again. Once the permission is back, so is the gate. If macOS still refuses it then, the Host tries four times more, 2 seconds apart.

## Turning the mouse wheel around
macOS has one setting, "Natural scrolling", for trackpad and mouse together. The Mouse module turns the wheel back while that setting is on. The gate does the turning, because a second place in the way of scrolling would cost time twice.

- A trackpad scrolls in a continuous movement, a wheel in steps, and macOS marks each event with that. Only steps are turned, so the trackpad is never touched. A Magic Mouse counts as continuous.
- An event says ten times how far it goes: two axes, in lines, pixels and fractions of a line, and since macOS 27 also as the wheel sent it, before and after fast turns are made faster. macOS works out some of them from others. So all ten are read before the first is written, or else one would be turned twice.
- A wheel is never held back, also not during a swipe.

## When there is no gate
The gate is open only while a module that is on needs it: the Trackpad module if a swipe is set to do something, or the Mouse module while "Natural scrolling" is on. Otherwise there is no gate and no thread.

How to check the times: [measure scrolling](../how-to/measure-scrolling.md). Why there is one gate for both: [decision](../../decisions/2027-01-01-one-scroll-gate.md).
