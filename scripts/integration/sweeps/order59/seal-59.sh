#!/usr/bin/env bash
# The v0.57.0 seal on next @8e0aa1da (pass 1 ran on 3d3e1f6c: every leg green but perf; 8e0aa1da adds the M213 bump rows and the harness anchor fix) (the owner: "Do it", 2026-12-04, to the list that named the release): everything since
# v0.56.1 = the LSP and incremental work of 2026-11-17, four JS miscompile fixes, B753/B758, and the struct keys B711 S1-S5.
# Base = vilan 0.56.1 (12b8f86a5). The INSTALLED toolchain is a build of next since 2026-12-04 (the owner: "Install from
# next"), so the base is named explicitly: the released pair kept beside it as vilan-0.56.1 and vilan-lsp-0.56.1.
# Base kolt = the exhibit clone order59/kolt at 76067e7 (= order58b's exhibit: the old source layout the harness knows;
# checks clean under 0.56.1). ACROSS A BREAKING CHANGE FOR KOLT (B711 S2b: a store handle's field is read with field
# syntax, the call form is gone): the tip checks its own MIGRATED copy, VILAN_PERF_TIP_KOLT = order59/kolt-tip (git archive
# of the clone's cd11999 = 76067e7 + the compiler's own `check --fix`, 417 sites in 28 files; src/lucide and
# src/search-dict carried; built once; checks clean under the tip). The owner's checkout is never touched.
# Run with NO CI in flight and no lane cargo, on a quiet box; ADVANCE=1 because this is the final seal (conditional on a
# green verdict); reset perf/budgets.toml from sweeps/order59/budgets-pre-seal.toml before ANY re-run.
export PATH="$HOME/.local/bin:$HOME/.cargo/bin:$HOME/.nvm/versions/node/v24.2.0/bin:$PATH"
export CARGO_BUILD_JOBS=6
E="$HOME/.vilan/perf-exhibit/order59"
export VILAN_PERF_KOLT_DIR="$E/kolt"
export VILAN_PERF_KOLT_COMMIT=76067e7
export VILAN_PERF_TIP_KOLT="$E/kolt-tip"
export VILAN_PERF_BASE="$HOME/.vilan/bin/vilan-0.56.1"
export VILAN_PERF_LSP_BASE="$HOME/.vilan/bin/vilan-lsp-0.56.1"
export VILAN_PERF_ADVANCE=1
# VILAN_PERF_THRESHOLD unset = perf_gate's default 1.10; VILAN_SEAL_PERF_ONLY=1 for a re-run of the perf leg alone.
exec bash "$(cd "$(dirname "$0")/../.." && pwd)/seal.sh"
