# Input Manager

A macOS menu bar app for trackpad gestures and mouse scrolling, built from modules that run only when they are switched on.

**Work in progress: there is no download yet.** You can build the app yourself. It turns trackpad gestures into actions, keeps swipes from scrolling the page, and can reverse the mouse wheel. The settings are fixed: a window for them comes later. It needs macOS 27 or later.

## How it is built

```text
trackpad, mouse  ->  Host  ->  Rust core  ->  Host  ->  keys, clicks, scrolling
```

- **Modules** know one device each, and nothing about each other.
- **The core** decides what a touch means. It knows nothing about macOS and has no clock.
- **The Host** stands between them, and is the only part that knows both sides.

| Folder | Holds |
|---|---|
| [`core/`](core) | The core, in Rust |
| [`mac/`](mac) | The macOS side, in Swift |
| [`docs/`](docs/README.md) | [How touches become actions](docs/dev/explanation/how-touches-become-actions.md), [how the app fits together](docs/dev/explanation/how-the-app-fits-together.md), [how scrolling is held back](docs/dev/explanation/how-scrolling-is-held-back.md), and why things are as they are |

## Build it

You need Rust and Xcode 27. The app ends up in `dist/`:

```shell
scripts/package-app.sh
```

Open it, then choose "Open Privacy & Security…" in its menu and turn it on under "System & App Protection Override". Without this, macOS does not let it press keys. The app is signed ad hoc, so macOS asks again after each build, unless you name an identity of your own in `SIGNING_IDENTITY`.

Switch off MacGesture and every other app for trackpad gestures first. Otherwise each gesture acts twice.

## Try the tests

```shell
cargo test --manifest-path core/Cargo.toml
scripts/test-mac.sh
```

## Thanks

The idea, and the way the gestures behave, started from [MacGesture](https://github.com/is-harshul/mac-gesture) by `is-harshul`: thank you. The code here is written anew.
