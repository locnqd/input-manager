<p align="center"><img src="docs/images/icon.svg" width="128" alt=""></p>

# Input Manager

A macOS menu bar app for trackpad gestures, mouse scrolling and changed keys, built from modules that run only when they are switched on.

**Work in progress: there is no download yet.** You can [build the app yourself](#install-it). It turns trackpad gestures into actions, keeps swipes from scrolling the page, can reverse the mouse wheel, and can [change what a key does](docs/user/how-to/change-keys.md) on each keyboard. It needs macOS 27 or later.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/panel-dark.webp">
    <img src="docs/images/panel-light.webp" width="346" alt="The panel at the menu bar icon: a main switch, the trackpad gestures running, the mouse wheel and the changed keys off">
  </picture>
</p>

## What the gestures do at first

| | Gesture | Action |
|---|---|---|
| <img src="docs/images/gestures/tap-3.svg" width="66" alt=""> | Tap with 3 fingers | Search for the selected text, or open the link under the pointer |
| <img src="docs/images/gestures/tap-4.svg" width="66" alt=""> | Tap with 4 fingers | New tab |
| <img src="docs/images/gestures/double-tap-4.svg" width="66" alt=""> | Double tap with 4 fingers | Close tab |
| <img src="docs/images/gestures/triple-tap-4.svg" width="66" alt=""> | Triple tap with 4 fingers | Reopen the closed tab |
| <img src="docs/images/gestures/swipe-up-3.svg" width="66" alt=""> | Swipe up with 3 fingers | Mission Control |
| <img src="docs/images/gestures/swipe-down-3.svg" width="66" alt=""> | Swipe down with 3 fingers | App Exposé |
| <img src="docs/images/gestures/swipe-up-4.svg" width="66" alt=""> | Swipe up with 4 fingers | New tab |
| <img src="docs/images/gestures/swipe-down-4.svg" width="66" alt=""> | Swipe down with 4 fingers | Close tab |

You can give each of them another action or a keyboard shortcut of your own, and use more taps and five fingers too:

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/window-dark.webp">
    <img src="docs/images/window-light.webp" width="654" alt="The settings window with an action for each gesture">
  </picture>
</p>

## How it is built

- **Modules** know one device each, and nothing about each other.
- **The core** decides what a touch means. It knows nothing about macOS and has no clock.
- **The Host** stands between them, and is the only part that knows both sides.

| Folder | Holds |
|---|---|
| [`core/`](core) | The core, in Rust |
| [`mac/`](mac) | The macOS side, in Swift |
| [`docs/`](docs/README.md) | [How touches become actions](docs/dev/explanation/how-touches-become-actions.md), [how the app fits together](docs/dev/explanation/how-the-app-fits-together.md), [how scrolling is held back](docs/dev/explanation/how-scrolling-is-held-back.md), and why things are as they are |

## Install it

There is no download, so you build the app yourself, on a Mac with macOS 27 or later. You need:

| What | Where to get it |
|---|---|
| Xcode 27 | The App Store or [Apple's page for developers](https://developer.apple.com/xcode/). Open it once, so that it can finish its installation |
| Rust | [rustup.rs](https://rustup.rs) shows one command to run in Terminal |

1. **Open a new Terminal window after installing Rust,** so that it finds `cargo`. This has to print a version:

   ```shell
   cargo --version
   ```

   "command not found"? Run `. "$HOME/.cargo/env"` and try again.

   `xcodebuild -version` has to say Xcode 27. If it does not, run `sudo xcode-select --switch /Applications/Xcode.app`.
2. Get the code and build the app:

   ```shell
   git clone https://github.com/locnqd/input-manager.git
   cd input-manager
   scripts/package-app.sh
   ```

   The last line says `Built dist/Input Manager.app`. If anything fails before it, no app is there.
3. Quit MacGesture and every other app for trackpad gestures. Otherwise each gesture acts twice. Is an older Input Manager running? Quit it too.
4. Move `dist/Input Manager.app` to the folder `/Applications`, in place of an older one. Only from there can it open when you log in. Is there another copy elsewhere, such as in the folder `Applications` of your own? Remove it, so that there are not two.
5. Open it and follow [Set up your gestures](docs/user/how-to/set-up-gestures.md): without a permission from you, macOS does not let it press keys.

**After each new build, you have to give this permission again.** The app is signed without an identity, so macOS takes every build for another app: turn its switch off and on. To avoid that, name a signing identity of your own, which has to stay the same. `security find-identity -p codesigning` lists those you have:

```shell
SIGNING_IDENTITY="NAME OR HASH" scripts/package-app.sh
```

## Try the tests

```shell
cargo test --manifest-path core/Cargo.toml
scripts/test-mac.sh
```

## Faults and contributions

This is a personal project, and it takes no code contributions. Reports of faults are welcome as [issues](https://github.com/locnqd/input-manager/issues), without a promise of an answer.

## Thanks

The idea, and the way the gestures behave, started from [MacGesture](https://github.com/is-harshul/mac-gesture) by `is-harshul`: thank you. The code here is written anew.
