# Compare recordings

Check that a change of the core gives the same actions as before, with recorded touches instead of a trackpad.

1. Make the list of the version you trust, and then the list of your change:

   ```shell
   cargo run --release --manifest-path core/Cargo.toml --example list-actions -- RECORDING.jsonl > before.txt
   ```

2. Compare them. No output means that nothing changed:

   ```shell
   diff before.txt after.txt
   ```

Each line of a list is one prompt: its number and attempt, what the person was asked to do, and the actions that came of it.

```text
01.1 tap4x1 | tap 4F x1 -> new_tab
02.1 hold4 | nothing
```

**A recording shows how somebody moves. Keep it out of the repository:** the folder name `recordings/` is ignored by Git.

## Through the Host
The Host hands the touches to the core in the app, and lets [some of them wait](../explanation/how-the-app-fits-together.md#why-some-reports-wait). It must not change what comes out:

```shell
scripts/compare-host.sh RECORDING.jsonl
```

It prints the lines that differ, or how many are the same. It runs no action.

`list-actions-through-host`, the Swift tool behind it, also takes a copy of the settings of MacGesture, a property list, in place of the second file below. They go through the settings file of the app on their way to the core.

## Other settings
The defaults are used unless you name a second file. What it leaves out keeps its default:

```json
{
  "tap_window_ms": 300,
  "four_finger_taps": ["copy", "refresh_page", "none"],
  "three_finger_swipes": ["mission_control", "none"]
}
```

Taps list the actions for one, two and three taps, swipes those for up and down. The names of all settings are in `core/examples/list-actions/settings_file.rs`, the names of the actions in `core/src/action.rs`.

## What a recording looks like
Each line is a JSON object with a `type`:

| `type` | Holds |
|---|---|
| `header` | `format`, always 1. It is the first line |
| `prompt` | `prompt` and `attempt`, two numbers, and `kind`, a short name for what was asked |
| `frame` | One report: `prompt`, `attempt`, `device`, `t` in seconds, `n` fingers, and `p`, a list of positions `[x, y]` from 0 to 1. `null` stands for a number that JSON cannot write |
| `redo` | `prompt` and `attempt` that the person wants to repeat |
| `end` | The recording ended |

An action belongs to the prompt of the last report before it. A made-up tap with three fingers looks like this:

```json
{"type":"header","format":1}
{"type":"prompt","prompt":1,"attempt":1,"kind":"tap3x1"}
{"type":"frame","prompt":1,"attempt":1,"device":1,"t":10.000,"n":3,"p":[[0.4,0.5],[0.5,0.5],[0.6,0.5]]}
{"type":"frame","prompt":1,"attempt":1,"device":1,"t":10.064,"n":2,"p":[[0.4,0.5],[0.5,0.5]]}
{"type":"frame","prompt":1,"attempt":1,"device":1,"t":10.072,"n":0,"p":[]}
{"type":"end"}
```
