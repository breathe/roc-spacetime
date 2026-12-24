#!/usr/bin/env bash
# Writes the Rust side of the Roc types that cross to the host, as the pinned compiler lays
# them out: again after a change to `platform/Host.roc`, to what `platform/main.roc`
# provides, or to the pinned Roc. The first argument is the folder, `host/src` by default.
set -euo pipefail
cd "$(dirname "$0")/.."
roc glue "$ROC_RUST_GLUE" "${1:-host/src}" platform/main.roc
