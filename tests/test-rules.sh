#!/usr/bin/env bash
# Tests of the global rules: private file, rules already there, example. Run: bash tests/test-rules.sh
# shellcheck disable=SC2016,SC2034,SC2154 # check runs its conditions, out and rc come from helpers.sh
set -uo pipefail
# shellcheck source=tests/helpers.sh
source "$(dirname "$0")/helpers.sh"
claude_rules() { printf '%s' "$1/.claude/CLAUDE.md"; }
oc_rules() { printf '%s' "$1/.config/opencode/AGENTS.md"; }
private=$tmp/private/AGENTS.md
mkdir -p "$tmp/private" && echo "private rules" >"$private"

# Told where the private file is: the rules link to it, and Claude Code's stay as they are.
h=$(fresh_home flag)
install_from "$cache" "$h" --yes --agents "$private"
check "--agents: links to the private file" '[[ $(readlink "$(oc_rules "$h")") == "$private" && ! -e $(claude_rules "$h") ]]'
before=$(snapshot "$h")
install_from "$cache" "$h" --yes
check "a later run without --agents keeps the private link" '[[ $(snapshot "$h") == "$before" ]]'
h=$(fresh_home variable)
install_from "$cache" "$h" KLOCK_HARNESS_AGENTS="$private" --yes
check "KLOCK_HARNESS_AGENTS does the same" '[[ $(readlink "$(oc_rules "$h")") == "$private" ]]'
h=$(fresh_home relative)
(cd "$tmp/private" && env -i HOME="$h" PATH="$basics" "$cache/install.sh" --yes --agents=AGENTS.md >/dev/null 2>&1)
check "a relative path becomes an absolute link" '[[ $(readlink "$(oc_rules "$h")") == "$private" ]]'
h=$(fresh_home missing)
before=$(snapshot "$h")
install_from "$cache" "$h" --yes --agents "$tmp/private/none.md"
check "a missing private file stops the install before any change" '[[ $rc != 0 && $(snapshot "$h") == "$before" ]] && grep -q none.md <<<"$out"'

# Real files in the way are kept once.
h=$(fresh_home existing)
echo old >"$(oc_rules "$h")"
install_from "$cache" "$h" --yes
check "rules already there are left alone without --agents" '[[ $(cat "$(oc_rules "$h")") == old && ! -L $(oc_rules "$h") ]]'
install_from "$cache" "$h" --yes --agents "$private"
check "--agents: old rules kept as .pre-harness" '[[ $(cat "$(oc_rules "$h").pre-harness") == old ]]'
rm "$(oc_rules "$h")" && echo "newer" >"$(oc_rules "$h")"
before=$(snapshot "$h")
install_from "$cache" "$h" --yes --agents "$private"
check "a backup is never overwritten" '[[ $rc != 0 && $(snapshot "$h") == "$before" ]] && grep -q "by hand" <<<"$out"'
h=$(fresh_home inplace)
echo mine >"$(oc_rules "$h")"
install_from "$cache" "$h" --yes --agents "$(oc_rules "$h")"
check "--agents naming the file already in place does not link it to itself" '[[ $rc == 0 && $(cat "$(oc_rules "$h")") == mine && ! -L $(oc_rules "$h") ]]'

# Rules for Claude Code only: OpenCode gets the same ones, not the example.
h=$(fresh_home claude-only) && echo mine >"$(claude_rules "$h")"
install_from "$cache" "$h" --yes
check "only CLAUDE.md there: OpenCode links to it" '[[ $(cat "$(oc_rules "$h")") == mine && -L $(oc_rules "$h") ]]'

# No rules at all: a copy of the example, which belongs to the user from then on.
h=$(fresh_home example)
install_from "$cache" "$h" --yes
check "no rules: the example is copied, not linked" '[[ ! -L $(oc_rules "$h") ]] && diff "$(oc_rules "$h")" "$repo/AGENTS.example.md"'
echo "- my own rule" >>"$(oc_rules "$h")"
install_from "$cache" "$h" --yes
check "edits to the copied example survive another run" 'grep -q "my own rule" "$(oc_rules "$h")"'
install_from "$cache" "$h" --yes --agents "$private"
check "moving from the example to private rules keeps the edited example" 'grep -q "my own rule" "$(oc_rules "$h").pre-harness" && [[ $(cat "$(oc_rules "$h")") == "private rules" ]]'

# Links of the old dotfiles repo, alive or broken, are replaced without using the one backup.
h=$(fresh_home old-links)
old=$tmp/dotfiles/harness && mkdir -p "$old/skills/commit-style" && echo old >"$old/AGENTS.md"
mkdir "$h/.config/opencode/skills" && ln -s "$old/skills/commit-style" "$h/.config/opencode/skills/commit-style"
ln -s "$old/AGENTS.md" "$(oc_rules "$h")"
install_from "$cache" "$h" --yes
check "old dotfiles rules still there are kept without --agents" '[[ $(cat "$(oc_rules "$h")") == old ]]'
check "old skill link moved to the new place" '[[ $(readlink "$h/.config/opencode/skills/commit-style") == "$h/.local/share/klock-harness/skills/commit-style" ]]'
echo "backup from years ago" >"$(oc_rules "$h").pre-harness"
install_from "$cache" "$h" --yes --agents "$private"
check "old link replaced, an existing backup untouched" '[[ $rc == 0 && $(readlink "$(oc_rules "$h")") == "$private" && $(cat "$(oc_rules "$h").pre-harness") == "backup from years ago" ]]'
h=$(fresh_home broken-links)
ln -s /gone/harness/AGENTS.md "$(oc_rules "$h")"
install_from "$cache" "$h" --yes
check "broken old links give way to the example" '[[ $rc == 0 ]] && diff "$(oc_rules "$h")" "$repo/AGENTS.example.md" && [[ ! -L $(oc_rules "$h") ]]'
finish
