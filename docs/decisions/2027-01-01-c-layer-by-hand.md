# C layer written by hand

**Question:** Swift cannot call Rust directly. Both understand C. Who writes the C layer between them: we, or a tool?

**Decision:** We write it by hand: `core/include/input_core.h` for Swift, `core/src/c_api.rs` for Rust.

**Reasons:** We tried the same small gesture logic in three ways, on a Mac with an M-series chip, as release builds:

| Way | Time for one event | Clean build |
|---|---|---|
| Swift alone | 20 ns | not measured |
| Rust through a C layer by hand | 6 ns | 2 s |
| Rust through UniFFI, a tool that writes the layer | 377 ns | 32 s |

- All three are fast enough: a trackpad reports about every 8 ms. What counts more is that UniFFI wrote about 1500 lines and brings outside packages, for five functions.
- cbindgen would write only the header. For a header of this size it is not worth an outside package.
- A fault in the core must not take the app down. A panic is caught at the border and comes out as a status. We tried it: the app lives on. The core with the fault then refuses to answer, and the app makes a new one. This only works while panics unwind, so the build stops if `panic = "abort"` is set.

**What follows:**
- Easier: no outside packages, short builds, and the whole border fits on two pages.
- Harder: the two files have to be changed together. Checks catch the usual slips: both sides state the size of the shared structures and the place of each field, and a test compares the list of actions.
- A new core knows nothing of the one before it. Whoever replaces or frees a core, after a fault, for new settings or because gestures are switched off, frees scrolling first. Otherwise it can stay blocked for good. The new core cannot tell fingers that were already down from fingers that land. So the Host, which saw them before, keeps them from the new core until they are lifted.
- Another language than Swift would need its own wrapper. UniFFI may be worth a new look then.
