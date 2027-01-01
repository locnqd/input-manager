# Start a trial copy

Run a build beside the installed app, with settings of its own and without the real trackpad: to look at the panel and the window, or to see that it starts.

**A trial copy uses the real trackpad and presses real keys as soon as it has the permission and "Trackpad gestures" is on.** Both are so at first, or come with the Terminal that you start it from. So switch the modules off in its settings before it starts:

```shell
folder=$(mktemp -d)
echo '{"trackpad": {"on": false}, "mouse": {"on": false}}' > "$folder/settings.json"
swift run --package-path mac InputManager --settings-folder "$folder"
```

Build the core first if you have not yet: `cargo build --release --manifest-path core/Cargo.toml`.

A second icon appears in the menu bar. Both modules say "Off" in its panel. Ctrl-C ends the copy.

- **Do not switch on "Trackpad gestures" there** while the installed app runs: each gesture would act twice.
- "Run in 2 Seconds", on the page "App", presses real keys also while the modules are off.
- A mistyped option ends the app with a message, before it looks at any settings.
- A trial copy takes nothing over from MacGesture and does not open at login.

There is no way to give it made-up touches by hand. Tests do that with `ModelBench` in `mac/Tests/AppTests/`, and [Run unattended](run-unattended.md) does it with real keys.
