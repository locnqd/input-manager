# One Host between the modules

**Question:** The trackpad, the mouse, the core and the actions have to work together. Who may talk to whom?

**Decision:** Only the Host knows them all. A module hands its events to the Host, the Host asks the core, and passes the commands on.

```text
modules  ->  Host  ->  Rust core  ->  Host  ->  action queue or scroll gate
```

**Reasons:**
- A module can be switched off, changed or added without touching another one.
- All events pass one place in one order. The core needs that order, and faults are easier to follow.
- Turned down: modules that call each other. It is shorter for two modules, but with each new one the number of connections grows.
- Turned down: every module with its own core. Holding back scrolling already needs both the trackpad and the scroll events.

**What follows:**
- Easier: to follow one gesture, read one path from left to right.
- Harder: the Host must stay thin. Reasoning belongs in the core: a module that needs its own adds one file there.
- How it works: [How the app fits together](../dev/explanation/how-the-app-fits-together.md).
