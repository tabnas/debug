#!/usr/bin/env bash
# Rust port gate. Kept in one script so local and hosted validation cannot
# quietly drift apart: .github/workflows/rust.yml runs this file, and so can
# you. `make test-rs` is the fast inner loop; this is the full gate.
#
# Every dependency comes from crates.io, at the version rs/Cargo.lock
# records: the engine (`tabnas-parser`) and the third-party crates. No
# checkout beside this one is read. The crate is built and tested against
# what a consumer of it gets.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
cd "$ROOT/rs"

# Run through the MSRV toolchain when one is available. The workflow
# installs it explicitly, but a contributor running this script gets
# whatever `cargo` is on their PATH -- and a newer toolchain accepts code
# and formatting that the MSRV rejects, so the "local and hosted cannot
# drift" claim this script exists for would hold everywhere except the
# compiler version. Loud rather than silent when the toolchain is absent,
# because a quiet fallback is the drift.
MSRV=$(awk -F'"' '/^rust-version = /{print $2; exit}' Cargo.toml)
CARGO=(cargo)
if [[ -n "$MSRV" ]]; then
  if command -v rustup >/dev/null 2>&1 && rustup toolchain list | grep -q "^$MSRV"; then
    CARGO=(cargo "+$MSRV")
  else
    echo "warning: MSRV $MSRV is not installed; running on $(rustc --version 2>/dev/null)" >&2
    echo "         install it with: rustup toolchain install $MSRV" >&2
    echo "         a newer toolchain can accept what $MSRV rejects" >&2
  fi
fi

# `--locked` on every command that resolves. The committed rs/Cargo.lock is
# the resolution this gate tests, and cargo refuses to run where it would
# have to change it: a version bump, or a dependency added, removed or
# moved, without its lock fails here rather than passing on a lock the
# runner rewrote. Moving a dependency to a newer release is a commit of
# rs/Cargo.toml and rs/Cargo.lock together, never a side effect of a run.
"${CARGO[@]}" fmt --check
"${CARGO[@]}" build --locked --all-targets
"${CARGO[@]}" test --locked --all-targets
# `--all-targets` does NOT include doctests -- cargo documents the selector
# as "Test all targets (does not include doctests)" -- so a broken example
# in the crate docs passes a gate that only runs it. Confirmed against this
# crate: `--all-targets` printed no Doc-tests section while `--doc` ran one.
"${CARGO[@]}" test --locked --doc
"${CARGO[@]}" clippy --locked --all-targets --all-features -- -D warnings

# Rustdoc, with its warnings fatal. Neither `build` nor `clippy` resolves
# an intra-doc link, and `test --doc` only RUNS the examples -- a link
# that cannot be resolved is silently rendered as plain text by all of
# them. This crate re-exports `describe`, `model` and `abnf` as functions
# beside modules of the same name, so every `[`describe`]` in the docs
# was ambiguous and dropped; nothing in the gate said so. `--no-deps`
# keeps the engine's own docs, and every other dependency's, out of the
# verdict: the gate judges this crate.
RUSTDOCFLAGS="-D warnings" "${CARGO[@]}" doc --locked --no-deps
