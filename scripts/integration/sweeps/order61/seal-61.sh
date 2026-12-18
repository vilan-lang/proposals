#!/usr/bin/env bash
# The v0.59.0 seal on next @9442da90 (the owner: "Cut the release.", 2026-12-18). No order ran; the release carries everything
# on next since v0.58.0: the dev host for GPU apps (F197 S1-S5: the host split, the node addon, the frame clock and close,
# `vilan run --watch` / `--inspect` on it, and the addon shipped inside the release archives), the shrink gap on Windows (F203),
# the window tests' own exit code (B793), and the lane reports of Orders 43 and 44 gone from the top level.
# Base = vilan 0.58.0 (e3d610b88). The INSTALLED toolchain is a build of next 9442da906 (installed 2026-12-18 11:20, not by the
# integrator), and no released pair was kept, so the base was rebuilt from origin/main e3d610b88 in the worktree base-058
# (cargo build --release -p vilan-cli -p vilan-lsp) and copied beside the installed pair as vilan-0.58.0 and vilan-lsp-0.58.0.
# Base kolt = the exhibit clone order61/kolt (a copy of order60's) at cd11999 = the v0.57.0 exhibit tip. Nothing since v0.58.0
# breaks it, so base and tip check ONE source: no VILAN_PERF_TIP_KOLT. The owner's checkout is never touched.
# Run on a quiet box (no lane cargo); ADVANCE=1 because this is the final seal (conditional on a green verdict); reset
# perf/budgets.toml from sweeps/order61/budgets-pre-seal.toml and the e121 state from e121-state-pre-seal.json before ANY re-run.
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.nvm/versions/node/v24.2.0/bin:$PATH"
export CARGO_BUILD_JOBS=6
E="$HOME/.vilan/perf-exhibit/order61"
export VILAN_PERF_KOLT_DIR="$E/kolt"
export VILAN_PERF_KOLT_COMMIT=cd11999
export VILAN_PERF_BASE="$HOME/.vilan/bin/vilan-0.58.0"
export VILAN_PERF_LSP_BASE="$HOME/.vilan/bin/vilan-lsp-0.58.0"
export VILAN_PERF_ADVANCE=1
# VILAN_PERF_THRESHOLD unset = perf_gate's default 1.10; VILAN_SEAL_PERF_ONLY=1 for a re-run of the perf leg alone.
exec bash "$(cd "$(dirname "$0")/../.." && pwd)/seal.sh"
