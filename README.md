# Input Manager

A macOS menu bar app for trackpad gestures and mouse scrolling, built from modules that run only when they are switched on.

**Work in progress: there is nothing to install yet.** So far there is the part that recognises gestures, with its tests. The app around it comes next. It will need macOS 27 or later.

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
| [`docs/`](docs/README.md) | [How touches become actions](docs/dev/explanation/how-touches-become-actions.md), and why things are as they are |

## Try the tests

You need Rust and Xcode 27.

```shell
cargo test --manifest-path core/Cargo.toml
scripts/test-mac.sh
```

## Thanks

The idea, and the way the gestures behave, started from [MacGesture](https://github.com/is-harshul/mac-gesture) by `is-harshul`: thank you. The code here is written anew.
