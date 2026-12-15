# The v0.58.0 cut, 2026-12-14

The owner's word: "Cut a release once CI is green and update the local toolchain while waiting". No order ran; the release carries everything on `next` since v0.57.0 (22 commits): the window options (F198), `backend = "rust"` in the manifest (F190), the native build's progress on standard error (N216 slice 1), `auto` fills that add their import (B789), literal arms that default together (B788), and four editor fixes (E372, E373, E374, the unknown-key warning).

## What happened, in order

| step | result |
|---|---|
| toolchain | `install-dev` from next 03714a1b into `~/.vilan/bin` and the VS Code extension, while CI ran; the released 0.57.0 pair kept beside it as the perf base. |
| seal, pass 1, next 03714a1b | union 12,212 passed; doc-tests, clippy, windows, audit, fmt, vilan-fmt, wasm, canary green; perf green. Native whole-set RED, 436 of 437: `n216_a_native_run_says_what_it_does…`. |
| the fix, next 323c6e18 | the relay of cargo's standard error took `Blocking waiting for file lock on package cache` for the build's first work, so an up-to-date build opened with `Building …` and closed with "built in 0.2s". The lines are still passed through; they no longer open the build or mark it as work. One unit pin (shown red with the fix planted out); the end-to-end pins do not count those lines. Whole-set native 437 of 437. |
| seal, perf only, next 323c6e18 | green (the e121 state reset from its pre-seal copy first). |
| CI on next | 14 of 16 green; the two Linux test shards queued for hours: the self-hosted runner was offline. The owner brought it back; 16 of 16. |
| cut | `cut-release.sh 0.58.0` applied without `--commit`; the two crates outside the workspace bumped by hand (N205); `ci-local.sh gfx webview` and `--quick` green; release commit 79994800. |
| CI on the release commit | green 16 of 16, first run. |
| tag `v0.58.0`, `release.yml` | green 21 of 21, first run; 10 assets. |
| fold | main = next = e3d610b8; docs and site deployed; playground manifest v0.58.0; toolchain 0.58.0 in `~/.vilan/bin` and the VS Code extension. |

## The perf leg (base v0.57.0, tip 323c6e18)

- The large app's `vilan check`: CPU x1.031, peak RSS x1.002, instructions x1.000.
- Editor rows, instructions edit-to-idle: leaf keystroke x1.003, css x1.002, parse break x1.005; the other five rows within x1.003. No row over its ceiling, no bump row.

## Tracker

Stamped: N216 (the relay fix), F197 (S1 built). Closed earlier the same day: B788, B789, E372, E373, E374, F198.

## Lessons

1. A pin that counts the CLI's own lines on standard error must say what it does with lines from the tools underneath. Cargo prints lock waits whenever two builds overlap; a lane's targeted run and CI's shards never overlap two native builds, the seal's whole-set differential does. The whole-set leg belongs in the gates of any lane that changes what a native build prints.
2. The notices check compares against `cargo about generate -o FILE` with carriage returns stripped. Redirecting its standard output instead adds a trailing newline and fails the comparison by one byte.
3. Restoring a file from a saved copy after planting a bug leaves the older modification time, and cargo keeps the planted build. `touch` the file after the restore.
4. The Linux test shards run only on the self-hosted runner. Check `gh api repos/<org>/<repo>/actions/runners` at the push, not an hour later.
