#!/usr/bin/env bash
# Runs every test of this repo. Run it before each commit: ./check.sh
# Nothing here touches the real HOME: each test makes its own throwaway one.
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1
fails=0

# step NAME COMMAND...: run COMMAND, show its output only when it fails
step() {
    local name=$1 out
    shift
    if out=$("$@" 2>&1); then
        printf 'ok    %s\n' "$name"
    else
        printf 'FAIL  %s\n%s\n' "$name" "$out"
        fails=$((fails + 1))
    fi
}

# cargo_step NAME ARGS...: a cargo command in the token-eco crate
cargo_step() {
    local name=$1
    shift
    step "$name" env -C opencode/plugins/token-eco cargo "$@"
}

for file in install.sh check.sh lib/*.sh hooks/*.sh tests/*.sh; do
    [[ -e $file ]] && step "syntax: $file" bash -n "$file"
done
for file in tests/test-*.sh; do step "$file" bash "$file"; done
for file in tests/test-*.mjs; do step "$file" node "$file"; done
cargo_step "token-eco: cargo test" test --locked
cargo_step "token-eco: clippy" clippy --quiet --locked --all-targets -- -D warnings
cargo_step "token-eco: format" fmt --check

if [[ $fails == 0 ]]; then echo "all checks passed"; else
    echo "$fails check(s) failed"
    exit 1
fi
