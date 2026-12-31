# Measure scrolling

Check that scrolling does not wait for the app, after a change to the scroll gate or the Host.

```shell
scripts/measure-scrolling.sh
```

It takes about ten seconds and is safe at any time: the events are made up and never leave the tool. It uses the build that ships.

It sends 10,000 events through the gate twice and measures how long each one is in there:

1. **Idle:** nothing else happens.
2. **Busy:** searches run one after another, each waiting 180 ms for the clipboard, and the Host hangs on purpose.

It fails if the median is above 0.1 ms or the worst above 90 ms. That is half of what a search waits: whoever waits for one is above it.

## What was measured

On 2027-01-01, in ms:

| Where | | Median | 99.9 % are below | Worst |
|---|---|---|---|---|
| A Mac on a desk | Idle | 0.0001 | 0.0022 | 0.0185 |
| | Busy | 0.0001 | 0.0006 | 0.0073 |
| GitHub's machine | Idle | 0.0018 | 0.0687 | 0.3967 |
| | Busy | 0.0011 | 0.0195 | 0.0586 |
| The same, a later run | Idle | 0.0020 | 0.0742 | 0.7117 |
| | Busy | 0.0015 | 0.0322 | 0.1580 |

The worst differs from run to run: on the same Mac it had been 0.0023 idle and 0.0048 busy before. The worst of these, 0.7117 ms, came while nothing else happened. GitHub's machine is shared with others. That may be why, but nobody looked into it.

## What it does not show
How long macOS itself needs to bring an event to the gate and on to the app. `scripts/try-live.sh scrolling` measures that with the real gate, see [run unattended](run-unattended.md).
