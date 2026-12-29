#!/usr/bin/env bash
# Installs this AI coding setup into $HOME, for OpenCode and Claude Code.
# It shows every change first and asks before making it. `--help` lists the options.
# Safe to run again: what is already in place is left alone.
#
# A git clone is used in place, so an edit takes effect at once. Any other copy (npx's
# cache, an unpacked tarball) can vanish, so its files are copied to a folder that stays.
set -euo pipefail

HERE=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)
CLAUDE_DIR=$HOME/.claude
OPENCODE_DIR=${XDG_CONFIG_HOME:-$HOME/.config}/opencode
COPY_DIR=${XDG_DATA_HOME:-$HOME/.local/share}/klock-harness
if [[ -e $HERE/.git ]]; then ROOT=$HERE; else ROOT=$COPY_DIR; fi

DRY_RUN=${DRY_RUN:-0}
RULES_FILE=${KLOCK_HARNESS_AGENTS:-}
YES=0
WITH_TOOLS=0
WITH_TAILSCALE=0

# shellcheck source=lib/files.sh
source "$HERE/lib/files.sh"
# shellcheck source=lib/config.sh
source "$HERE/lib/config.sh"
# shellcheck source=lib/tools.sh
source "$HERE/lib/tools.sh"

usage() {
    cat <<'USAGE'
Usage: klock-harness [options]

Installs rules, skills (commit-style, bili-xhs, grill-me with its grilling), a commit
hook, OpenCode plugins and MCP servers. Shows what will change and asks before changing it.

  -y, --yes          do not ask (needed when there is no terminal)
  -n, --dry-run      only show what would change (same as DRY_RUN=1)
      --agents FILE  use FILE as the global rules of both agents, by link
                     (same as KLOCK_HARNESS_AGENTS=FILE)
      --tools        also install the third-party tools: ai-memory, rtk, graphify,
                     anydoc, markitdown, playwright-cli, context-mode, and the
                     security-audit skill
      --tailscale    move OpenCode's server to this machine's Tailscale address
  -h, --help         show this text
USAGE
}

parse_options() {
    while [[ $# -gt 0 ]]; do
        case $1 in
        -y | --yes) YES=1 ;;
        -n | --dry-run) DRY_RUN=1 ;;
        --agents)
            [[ -n ${2:-} ]] || die "--agents needs the path of a rules file"
            RULES_FILE=$2
            shift
            ;;
        --agents=*) RULES_FILE=${1#*=} ;;
        --tools) WITH_TOOLS=1 ;;
        --tailscale) WITH_TAILSCALE=1 ;;
        -h | --help)
            usage
            exit 0
            ;;
        *) die "unknown option '$1'; --help lists the options" ;;
        esac
        shift
    done
}

# check_input: stop before anything changes when a needed program or file is missing.
check_input() {
    has jq || die "jq is needed to edit the JSON settings; install it with your package manager"
    if [[ -e $OPENCODE_DIR/opencode.jsonc && ! -e $OPENCODE_DIR/opencode.json ]]; then
        die "$OPENCODE_DIR/opencode.jsonc exists; move its settings to opencode.json (plain JSON) and run again"
    fi
    if [[ -z $RULES_FILE ]]; then return 0; fi
    [[ -f $RULES_FILE && -r $RULES_FILE ]] || die "the rules file '$RULES_FILE' is not a readable file"
    RULES_FILE=$(cd "$(dirname "$RULES_FILE")" && pwd)/$(basename "$RULES_FILE")
}

# all_steps: the whole install. With DRY_RUN=1 each step prints its change instead.
# Before the tools: the rules, because `graphify install` adds a section to CLAUDE.md, which
# in an empty HOME would pass for rules already in place; and opencode.json, so that
# `opencode plugin add` finds it there. After them: what depends on which tools are there.
all_steps() {
    place_files
    link_rules
    local skill
    for skill in commit-style bili-xhs grill-me grilling; do
        link "$ROOT/skills/$skill" "$OPENCODE_DIR/skills/$skill"
    done
    opencode_settings
    install_tools
    configure_claude
    opencode_plugins
    if [[ $WITH_TAILSCALE == 1 ]]; then opencode_on_tailnet; fi
}

# confirm: true when the user, or --yes, accepts the plan just shown.
confirm() {
    if [[ $YES == 1 ]]; then return 0; fi
    [[ -t 0 ]] || die "nothing changed: there is no terminal to ask on; run again with --yes to accept"
    local answer
    read -r -p "Make these changes? [y/N] " answer
    [[ $answer == [yY]* ]]
}

main() {
    parse_options "$@"
    check_input
    local plan
    # shellcheck disable=SC2030,SC2031 # dry only inside $(...), on purpose
    plan=$(DRY_RUN=1 && all_steps) || exit 1
    say "klock-harness $(package_version), files in $ROOT"
    if [[ -n $plan ]]; then printf '%s\n' "$plan"; fi
    if ! grep -q '^+ ' <<<"$plan"; then
        say "Nothing to change"
        return 0
    fi
    if [[ $DRY_RUN == 1 ]]; then return 0; fi
    confirm || die "nothing changed"
    all_steps
    if [[ $TOOL_FAILURES != 0 ]]; then die "the setup is in place, but $TOOL_FAILURES tool step(s) failed; see the warnings above"; fi
    say "Done. OpenCode picks the changes up by itself; restart Claude Code"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then main "$@"; fi
