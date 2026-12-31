# Rust core, Swift shell

**Question:** The app has two kinds of work: talking to macOS, and deciding what a touch means. Should one language do both?

**Decision:** The deciding is a Rust library, the talking to macOS is Swift.

**Reasons:**
- The menu bar, windows, permissions and keys of macOS are made for Swift. Rust would need a layer for each of them.
- Deciding needs only numbers: positions and times go in, commands come out. A library that cannot reach macOS cannot depend on it by accident, so it can be tested on any computer, without a trackpad and without waiting.
- The same core could serve another system later. That is a possibility, not a plan.
- Turned down: Swift for everything. It is one language less, but nothing would keep the two kinds of work apart except discipline.

**What follows:**
- Easier: gestures are tested without a trackpad and without waiting, and each rule has one place.
- Harder: two languages, two build tools, and [a border between them](2027-01-01-c-layer-by-hand.md). The Rust library has to be built before the Swift side, which `scripts/test-mac.sh` does.
