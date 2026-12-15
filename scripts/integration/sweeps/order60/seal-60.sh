#!/usr/bin/env bash
# The v0.58.0 seal on next @03714a1b (the owner: "Cut a release once CI is green", 2026-12-14). No order ran; the release
# carries everything on next since v0.57.0: the `[package] backend` key and manifest key warnings (F190, N215), the dependency
# and perf-workflow fixes of 2026-12-10, literal arms (B788), the `auto` import (B789), completion after trait defaults (E372),
# the `auto` hover (E373), typed element tags (E374), window options (F198), native build feedback (N216 slice 1).
# Base = vilan 0.57.0 (a6a0df79c). The INSTALLED toolchain is a build of next (the owner: "update the local toolchain while
# waiting"), so the base is named explicitly: the released pair kept beside it as vilan-0.57.0 and vilan-lsp-0.57.0.
# Base kolt = the exhibit clone order60/kolt (a copy of order59's) at cd11999 = the v0.57.0 exhibit tip (the old source layout
# the harness knows, migrated for 0.57.0 by the compiler's own --fix; generated inputs carried). Nothing since v0.57.0 breaks
# it, so base and tip check ONE source: no VILAN_PERF_TIP_KOLT. The owner's checkout is never touched.
# Run on a quiet box (no lane cargo); ADVANCE=1 because this is the final seal (conditional on a green verdict); reset
# perf/budgets.toml from sweeps/order60/budgets-pre-seal.toml and the e121 state from e121-state-pre-seal.json before ANY re-run.
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.nvm/versions/node/v24.2.0/bin:$PATH"
export CARGO_BUILD_JOBS=6
E="$HOME/.vilan/perf-exhibit/order60"
export VILAN_PERF_KOLT_DIR="$E/kolt"
export VILAN_PERF_KOLT_COMMIT=cd11999
export VILAN_PERF_BASE="$HOME/.vilan/bin/vilan-0.57.0"
export VILAN_PERF_LSP_BASE="$HOME/.vilan/bin/vilan-lsp-0.57.0"
export VILAN_PERF_ADVANCE=1
# VILAN_PERF_THRESHOLD unset = perf_gate's default 1.10; VILAN_SEAL_PERF_ONLY=1 for a re-run of the perf leg alone.
exec bash "$(cd "$(dirname "$0")/../.." && pwd)/seal.sh"
