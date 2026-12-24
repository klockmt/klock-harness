# shellcheck shell=bash
# shellcheck disable=SC2034 # used by the test files
# Shared by the installer tests. Each test file gets a throwaway folder ($tmp), and the
# installer runs with an empty environment, a HOME in there and a PATH that has only basic
# programs and the fakes: it can never reach a real agent, package manager or server.
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(cd "$(mktemp -d)" && pwd -P) || exit 1
trap 'rm -rf "$tmp"' EXIT
fails=0

ok() { echo "ok    $1"; }
fail() {
    echo "FAIL  $1"
    fails=$((fails + 1))
}
check() { if eval "$2"; then ok "$1"; else fail "$1"; fi; } # check NAME CONDITION
finish() {
    if [[ $fails == 0 ]]; then echo "all tests passed"; else
        echo "$fails test(s) failed"
        exit 1
    fi
}

basics=$tmp/basics
mkdir -p "$basics"
for program in bash env cat jq mkdir mv cp ln rm readlink dirname basename diff grep sed sort find head chmod mktemp; do
    ln -s "$(command -v "$program")" "$basics/$program"
done

# copy_repo DEST: this repo's files, as the working tree has them, without git's folder
copy_repo() {
    mkdir -p "$1"
    tar -C "$repo" --exclude=./.git --exclude=target --exclude=bin -cf - . | tar -C "$1" -xf -
}
clone=$tmp/src/klock-harness                              # runs in place, like a git clone
cache=$tmp/npx-cache/_npx/1a2b/node_modules/klock-harness # what npx leaves, and may delete
copy_repo "$clone" && mkdir "$clone/.git"
copy_repo "$cache"

# fresh_home NAME: an empty HOME with a settings.json that has keys of its own
fresh_home() {
    local h=$tmp/homes/$1
    mkdir -p "$h/.claude" "$h/.config/opencode"
    printf '{"model": "keep-me", "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "other"}]}]}}\n' >"$h/.claude/settings.json"
    printf '%s' "$h"
}

# fake NAME [BODY]: a program on the installer's PATH that logs its call to $calls, then
# runs BODY. unfake_all removes them all.
fakes=$tmp/fakes calls=$tmp/calls
mkdir -p "$fakes"
fake() {
    printf '#!/usr/bin/env bash\necho "%s $*" >>"%s"\n%s\n' "$1" "$calls" "${2:-}" >"$fakes/$1"
    chmod +x "$fakes/$1"
}
unfake_all() { rm -rf "$fakes" "$calls" && mkdir -p "$fakes"; }

# install_from DIR HOME [VAR=VALUE...] [OPTION...]: run DIR's installer; sets $out and $rc
install_from() {
    local dir=$1 h=$2 vars=()
    shift 2
    while [[ ${1:-} == *=* && $1 != -* ]]; do
        vars+=("$1")
        shift
    done
    out=$(env -i HOME="$h" PATH="$basics:$fakes" CHROMIUM=/no-chromium "${vars[@]}" "$dir/install.sh" "$@" 2>&1 </dev/null)
    rc=$?
}

# snapshot DIR: every path with its type, time, link target and content
snapshot() { (cd "$1" && find . -printf '%p %y %m %T@ %l\n' | sort && find . -type f -exec md5sum {} + | sort); }
settings() { printf '%s' "$1/.claude/settings.json"; }
oc() { printf '%s' "$1/.config/opencode/opencode.json"; }
cli() { printf '%s' "$1/.config/opencode/cli.json"; }
# count_hook FILE COMMAND: how many Bash hooks run COMMAND
count_hook() { jq --arg c "$2" '[.hooks.PreToolUse[]? | select(.matcher == "Bash") | .hooks[] | select(.command == $c)] | length' "$1"; }
# count_plugin FILE ENTRY: how many times ENTRY is in the plugin list
count_plugin() { jq --arg p "$2" '[.plugins[] | select(. == $p)] | length' "$1"; }
