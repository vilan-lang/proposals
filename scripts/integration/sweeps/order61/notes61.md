# The v0.59.0 cut, 2026-12-18

The owner's word: "Cut the release." No order ran; the release carries everything on `next` since v0.58.0 (13 first-parent commits): the dev host for GPU apps (F197 S1 to S5, the node addon inside every archive), resizing on Windows (F203, F191), the JPEG decoder's parity (B791), the window tests' exit code (B793), and the removal of the top-level lane reports. For the first time `main` took the release through a pull request (the owner: "let's open a PR instead of manually pushing to `main` for this release").

## What happened, in order

| step | result |
|---|---|
| perf base | The installed toolchain was a build of next 9442da90, not the release. The released 0.58.0 pair was rebuilt from `origin/main` e3d610b8 in a detached worktree and kept beside it as the base. |
| seal, next 9442da90 | union 12,253 passed (38 skipped); doc-tests, native whole-set (437), clippy, windows, audit, fmt, vilan-fmt, wasm, canary green; perf green. One pass. |
| cut | `cut-release.sh 0.59.0` applied without `--commit`; by hand only the three notices files outside the workspace. `ci-local.sh fmt vilan-fmt clippy audit gfx webview windows`, 105 release tests and `--quick` green; release commit bafb136a. |
| CI on the release commit | attempt 1 red on the gfx job alone: B794 again (39 idle pumps in 2 s at 280 Hz, bound 3). Attempt 2 green, 16 of 16. |
| tag `v0.59.0`, `release.yml` | green 21 of 21 after one re-run of the Intel macOS build, which no hosted runner acquired; 10 assets. The Linux x86_64 and Windows archives were downloaded: checksums match, each carries the addon and its notices. |
| pull request 21, `next` to `main` | opened after the tag; merged on the owner's word ("Merge it") with a merge commit titled `Merge v0.59.0 — main catches the release train`: d6e7ba9a, tree identical to the tag's. Its one red check was CodeQL (not required): two `rust/access-invalid-pointer` alerts in the addon's `napi.rs`. |
| fold | `fold-release.sh v0.59.0` reported the main step done and did the rest: main = next = d6e7ba9a; docs and site deployed; playground manifest v0.59.0; toolchain 0.59.0 in `~/.vilan/bin` and the VS Code extension. |

## The perf leg (base v0.58.0, tip 9442da90)

- The large app's `vilan check`: CPU x1.003, peak RSS x1.000, instructions x1.000.
- Editor rows, instructions edit-to-idle: all eight within x0.998 to x1.001. Example rows: none over x1.0014.

## Beside the cut

Two lanes ran on Opus while the seal and the release built, both off 9442da90 and forbidden to touch `CHANGELOG.md`: the unused-import record (E379) and the local registry's first two slices (F205 S1 and S2, ruled the same day, R1 to R8). Both were merged onto a landing branch off the release commit with their changelog entries; the full suite on that tree: 12,349 passed. A third commit there reads the two flagged pointers through `as_ref`. The landing branch was merged into `next` locally after the fold and waits for the owner's push word.

## Tracker

Filed: B794, E379, F205. Stamped: B793, B794 (second sighting), E379, F197, F205. Ledger: row 320 re-keyed, one new row.

## Lessons

1. The fold by pull request works with the script unchanged, on two conditions: `next` stays at the release commit from the tag until the merge, and the checkout that holds local `main` is fast-forwarded to origin's before `fold-release.sh` runs. Without the second, the script sees a `main` that lacks the tag and would make a second merge commit.
2. `gh pr merge --match-head-commit` takes the full 40-character id. Build it with `git rev-parse`, never by splicing.
3. A pull request from `next` to `main` runs CodeQL over the whole release's diff, so alerts in code that has been on `next` for days first appear there. The check is not required; read the alerts before the merge and say what they are.
4. A lane that runs beside a cut must not write `CHANGELOG.md`: its entry would land in the section being released. Take the entry text in the lane's report and write it under a new `## Unreleased` after the release commit.
5. Check what the installed toolchain is before a seal. A dev install of `next` prints the release's version number with another commit, and the perf leg would have compared the tip against itself.
6. B794 has now cost two CI attempts in one day at a steady 20 wakes a second. A flake seen twice at the same rate is a periodic source; instrument it before the next release.
