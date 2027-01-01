# One gate for all scrolling

**Question:** Two modules change scrolling: swipes hold it back, and the mouse wheel is turned around. For both, the app has to stand in the way of every scroll event of the Mac, and all scrolling waits for it. Where does that happen, and who may do it?

**Decision:** One gate, on a thread of its own, does both. Modules only say what they need. The gate reads two numbers that the Host writes, and each block ends by itself.

**Reasons:**
- Each place in the way costs time for every event, and each can get stuck. One is easier to keep fast and to check than two.
- In MacGesture 4.5.3 this place was on the main thread. Scrolling stood still there while an action waited for the clipboard.
- The numbers can be read without a lock, so a Host that hangs cannot hold up scrolling.
- A block with an end of its own needs nobody to lift it. If the Host had to say "free", a Host that hangs would stop all scrolling.
- Turned down: a gate in each module. Every event would pass two of them, and each module would need its own answer to "macOS switched it off".
- Turned down: asking the core for each event. It would be the simplest to explain, but scrolling would wait for whatever the core and the Host are doing.

**What follows:**
- Easier: a module that needs scrolling held back only says so. [How it works](../dev/explanation/how-scrolling-is-held-back.md) fits on one page.
- Easier: the gate is tested and [measured](../dev/how-to/measure-scrolling.md) without touching the scrolling of the Mac.
- Harder: whoever changes `ScrollWatcher.pass` must not wait, log or allocate there. No tool checks that, only the measurement shows it.
- Harder: if the gate has to give up, both modules lose it together.
