# Roll-up performance

`rollups.sh` measures one complete `recompute-rollups.sh` pass against isolated tmux servers containing 10, 50, and 100 tracked panes. Panes are distributed over at most ten windows per session and cycle through blocked, done, working, and idle states.

Run:

```sh
./benchmarks/rollups.sh
```

Optional controls:

```sh
REPEATS=5 SIZES="10 25 50 100" ./benchmarks/rollups.sh
```

## v0.1 performance budget

On the reference development machine:

- A 100-pane pass should average no more than **0.50 seconds**.
- No measured 100-pane pass should exceed **0.75 seconds**.
- Runtime at 100 panes should remain within 2x of runtime at 10 panes, indicating that tmux process startup dominates rather than per-window subprocess growth.

This is a local regression budget, not a claim that every machine must meet the same wall-clock limit. Compatibility CI should verify correctness; maintainers should rerun this benchmark before accepting changes to collection or roll-up code.

## Baseline

Measured 2026-07-15 on an Apple M1 MacBookPro17,1, macOS/Darwin 24.6.0, tmux 3.6a, three repetitions:

| Tracked panes | Average | Maximum |
|---:|---:|---:|
| 10 | 0.183s | 0.200s |
| 50 | 0.177s | 0.190s |
| 100 | 0.180s | 0.190s |

The pre-optimization implementation issued multiple tmux subprocesses per window and measured 0.773s, 2.900s, and 5.760s respectively. The current implementation takes one pane snapshot and applies one batched tmux update, removing that per-window subprocess growth.
