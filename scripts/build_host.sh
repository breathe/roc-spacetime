#!/usr/bin/env bash
# Builds the host and puts it where `roc build` looks for it. Once is enough for writing
# apps; again after a change to `host/`.
set -euo pipefail
cd "$(dirname "$0")/.."
cargo build --release --target wasm32-unknown-unknown --package roc-spacetime-host
install -d platform/targets/wasm32
install -m644 "${CARGO_TARGET_DIR:-target}/wasm32-unknown-unknown/release/libhost.a" platform/targets/wasm32/libhost.a
