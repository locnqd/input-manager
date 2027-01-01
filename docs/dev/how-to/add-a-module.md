# Add a module

Give the app a new device or a new ability that can be switched on and off. This is what the Keyboard module, the third one, really touched.

1. **Decide in the core what has to be decided.** A file in `core/src/`, its way out in `core/src/c_api.rs` and `core/include/input_core.h`, and a Swift face in `mac/Sources/InputCore/`. Skip this if there is nothing to decide, as for the Mouse module.
2. **Write the module** in a folder of `mac/Sources/Modules/`, with two types:
   - `Module`, for the Host: `take` its settings, `start`, `stop`. After `stop`, nothing of it may be left, neither a timer nor a change in macOS. If macOS refuses to take a change back, keep trying and say so with `.trouble`.
   - `ModuleEntry`, for the app: name, symbol, defaults, page, and which entries of the settings are unusable. A module with several parts overrides `isOn(in:)` and `setOn(_:in:)`. What the page does only while it is shown goes into `whilePageIsShown()`, which is cancelled when the user leaves the page or closes the window. Do not hang it on a part of the page, which may have no view.
3. **Put macOS behind a protocol,** and a made-up one into `mac/Developer/Kit/`, so that no test touches the Mac.
4. **List it** in `mac/Package.swift`: the target, its tests, and the lists of `InputManager`, `DeveloperKit` and `AppTests`.
5. **Add one line** to `mac/Sources/App/AllModules.swift`. The switch in the panel, the page in the window and the section in the settings file follow from that.
6. **Extend the tests of the app:** `ModelBench` with the made-up device, `StartTests` with what is on at first, and `PictureTests` with the page and the states of the panel.
7. **Write it down:** the [settings file](../../user/reference/settings-file.md), a page for users, the [trial copy](start-a-trial-copy.md), where it has to be off, the changelog and the README.

## When something comes or does not work

| The module | Does this |
|---|---|
| Cannot start | Throws a `ModuleProblem`. The Host tries again every 5 seconds |
| Starts, but part of it does not work | Sends `.trouble` with one short line, and `.trouble(nil)` when it is over. "Try Again" in the panel starts it anew. With `isSolvedOnPage`, the button opens its page instead |
| Could not undo something in `stop` | Sends `.trouble` too, also later, and `.trouble(nil)` once it is done. The panel shows it while the module is off |
| Notices that a device came or went | Sends `.devicesChanged`. The Host then asks `hasOtherDevices` a few times within 3 seconds. Say yes to be started anew, or take the device in right there and say no |

One that starts actions without a trackpad gesture [needs more](../../../AGENTS.md#another-kind-of-module).
