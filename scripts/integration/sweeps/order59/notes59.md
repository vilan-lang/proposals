# The v0.57.0 cut, 2026-12-04

The owner's word: "Do it", to a list that named the release. No order ran; the release carries everything on `next` since v0.56.1 (124 commits): the struct keys (B711 S1 to S5), six JS miscompile fixes and one native build fix, the editor work of 2026-11-17 and 2026-11-18, and E371.

## What happened, in order

| step | result |
|---|---|
| reap | 57 merged worktrees and 72 branches removed; disk 83 GB to 488 GB free. Six worktrees left (unmerged commits or dirty files): `e361`, `gfx-spike`, `incr-58`, `path-58`, `e370-58`, `lens-t4`. |
| seal, pass 1, next 3d3e1f6c | every correctness leg green (union 12,099 passed); perf RED: twelve `reference` rows x1.010 to x1.031 of their ceilings, and the `parse break` mandate row skipped on the tip. |
| the fix, next 8e0aa1da | twelve `[[bump]]` rows under 3 % (M213); `scripts/lsp-latency.py` anchors name both spellings of a line the S2b migration rewrites, pinned. |
| seal, pass 2, next 8e0aa1da | every leg green, perf green. CI green 16/16. |
| cut | `cut-release.sh 0.57.0` applied without `--commit`; the two crates outside the workspace bumped by hand (N205); release commit fe4b95b4. |
| CI on the release commit | one Windows shard hung in a native test for 36 minutes (N213); cancelled, re-run, green 16/16. |
| tag `v0.57.0`, `release.yml` | gate green; the macOS arm64 build was never given a runner (GitHub: capacity) and the publish jobs skipped; re-run of the failed job, green 21/21, 10 assets. npm, the marketplace, Open VSX published. |
| fold | main = next = a6a0df79; docs and site deployed; playground manifest v0.57.0; toolchain 0.57.0 in `~/.vilan/bin` and the VS Code extension. |
| after | `release/0.56` deleted (local and origin; the tag keeps the commit); the integration target cleaned (123 GB). |

## The perf leg, pass 2 (base v0.56.1)

- The large app's `vilan check`: CPU x0.950, peak RSS x0.915 (516.6 MB to 472.5 MB), instructions x0.966. Base and tip checked different sources (a breaking release): the tip checked a copy migrated by the compiler's own `check --fix`.
- Editor rows, instructions edit-to-idle: leaf keystroke x0.902 (CPU to diagnostics 1170 ms to 890 ms), shared module x0.789, model x0.823, model with importers open x0.867, css x0.891 (1280 ms to 1080 ms), parse break x0.936, parse repair x0.940.
- The twelve bump rows, all class `reference`, item M213, absorbed at the cut: math 1.005, watch 1.007, browser 1.021, fullstack 1.012, router 1.024, reactive-ui 1.022, ssr 1.021, canvas 1.022, rpc 1.003, todo 1.018, walkthrough 1.021, genapp:46 1.004. None over 3 %, none on the large app.

## Tracker

Closed (7): B753, B758, B760, E371, M211, N212, and M209 (its close was written on 2026-11-18 and never applied). Filed: M213 (the keys' check cost), N213 (the CI hang), N214 (a dependency advisory in the extension's lockfile). Stamped: B711 (shipped; open for the owner's rulings), M213, N205. Also committed here: three item entries and one close file the integrator wrote on 2026-11-18 and left uncommitted (M208, M210, M27; `sweeps/order58/closes-lspfix-1118.json`).

## Lessons

1. A stage gate that measures the large app and CI's `ci` rows does not see a cost on small programs. A lane that grows a std module every program loads measures two or three web examples against the released binary at its own gate (M213).
2. A codemod that respells a line moves the editor harness's anchors. The anchor names both spellings now; a future breaking respelling adds its own.
3. A hung test holds a CI runner until the job limit: the default nextest profile has no kill and the test jobs no `timeout-minutes` (N213).
4. `release.yml` reporting failure with every gate green can be a runner that never arrived; read the job's annotations before anything else, and `gh run rerun --failed` re-runs the build and the skipped publish jobs.
5. The npm registry answered `latest = 0.56.1` for about a minute after `publish-npm` finished green.
