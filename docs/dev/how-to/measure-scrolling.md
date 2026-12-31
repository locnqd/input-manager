# Measure scrolling

Check that scrolling does not wait for the app, after a change to the scroll gate or the Host.

```shell
scripts/measure-scrolling.sh
```

It takes about ten seconds and is safe at any time: the events are made up and never leave the tool. It uses the build that ships.

It sends 10,000 events through the gate twice and measures how long each one is in there:

1. **Idle:** nothing else to do.
2. **Busy:** searches run one after another, each waiting 180 ms for the clipboard, and the Host hangs on purpose until the last event is through.

The main thread of the tool hangs in both runs, as that of an app does while it is busy. It fails above any of these limits:

| Limit | What it catches |
|---|---|
| Half of the events: 0.1 ms | Work that every event has to wait for |
| 99.9 % of the events: 10 ms | A wait that comes back now and then, such as 60 ms for each hundredth event that is held back |
| Every event: 90 ms | A single wait for an action: that is half of what a search waits |
| All events through: 30 s | A gate that waits for the main thread, so that nothing gets through |

A shared machine that is slow by itself stays far below them, as the numbers show.

## What was measured

On 2027-01-01, in ms:

| Where | | Median | 99.9 % are below | Worst |
|---|---|---|---|---|
| A Mac on a desk | Idle | 0.0001 | 0.0005 | 0.0164 |
| | Busy | 0.0001 | 0.0008 | 0.0067 |
| GitHub's machine | Idle | 0.0017 | 0.0605 | 2.3235 |
| | Busy | 0.0017 | 0.0280 | 0.5546 |
| The same, before the main thread hung too | Idle | 0.0021 | 0.0591 | 0.2488 |
| | Busy | 0.0019 | 0.0944 | 0.9912 |

The worst value differs from run to run, so these are examples and not a bound. GitHub's machine is shared with others. That may be why its values are higher, but nobody looked into it.

## What it does not show

A wait below 90 ms that hits fewer than 10 of the 10,000 events passes.

How long macOS itself needs to bring an event to the gate and on to the app. `scripts/try-live.sh scrolling` measures that with the real gate, see [run unattended](run-unattended.md).
