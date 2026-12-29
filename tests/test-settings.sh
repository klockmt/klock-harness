#!/usr/bin/env bash
# Tests of the settings: merges, entries of older locations, optional parts. Run: bash tests/test-settings.sh
# shellcheck disable=SC2016,SC2034,SC2154 # check runs its conditions, out and rc come from helpers.sh
set -uo pipefail
# shellcheck source=tests/helpers.sh
source "$(dirname "$0")/helpers.sh"
plugins=$clone/opencode/plugins

# Everything the old dotfiles installer wrote, next to entries of the user's own.
h=$(fresh_home old)
old=/old/place/harness
cat >"$(oc "$h")" <<JSON
{"theme": "keep-me",
 "plugins": ["mine", "$old/opencode/plugins/commit-rules", "opencode-session-comms@0.1.0", "$old/opencode/plugins/compact-cap",
  "-opencode.provider.claude-context-caps", "token-eco@0.1.1", "$old/opencode/plugins/token-eco", "context-mode",
  "/home/me/.config/opencode/plugins/commit-rules", {"package": "with-options", "options": {"a": 1}}],
 "mcp": {"servers": {"mine": {"type": "remote", "url": "https://example.invalid/mcp"},
  "playwright": {"type": "local", "command": ["npx", "-y", "@playwright/mcp@latest"]}}},
 "skills": ["~/my-skills", "~/.claude/plugins/synced"], "permissions": [{"action": "skill", "resource": "mine-*", "effect": "ask"}]}
JSON
printf '{"highlights": false, "plugins": ["other-tui", "%s/opencode/plugins/claude-usage", "opencode-cc-usage@0.0.1", "opencode-cc-usage-fork"]}\n' "$old" >"$(cli "$h")"
install_from "$clone" "$h" --yes
check "migration: exits 0" '[[ $rc == 0 ]]'
check "migration: nothing points at the old location" '! grep -q /old/place "$(oc "$h")" "$(cli "$h")"'
expected=$(jq -cn --arg p "$plugins" '["mine", "-opencode.provider.claude-context-caps", "context-mode", "/home/me/.config/opencode/plugins/commit-rules",
    {"package": "with-options", "options": {"a": 1}}, "\($p)/commit-rules", "opencode-session-comms@0.2.1", "\($p)/compact-cap", "\($p)/compact-idle", "\($p)/token-eco"]')
check "migration: plugin list has the new entries once, the user's own kept, token-eco last" '[[ $(jq -c .plugins "$(oc "$h")") == "$expected" ]]'
check "migration: usage plugin pinned in cli.json, forks and settings kept" '[[ $(jq -c "[.plugins, .highlights]" "$(cli "$h")") == "[[\"other-tui\",\"opencode-cc-usage-fork\",\"opencode-cc-usage@0.2.0\"],false]" ]]'
check "MCP servers added, own server kept, old playwright server gone" '[[ $(jq -c ".mcp.servers | keys" "$(oc "$h")") == "[\"context7\",\"exa\",\"mine\",\"parallel-search\"]" ]]'
check "permissions go after the user's own" '[[ $(jq -r ".permissions[0].resource" "$(oc "$h")") == "mine-*" ]]'
# A folder named under skills wins over ~/.config/opencode/skills: an old synced commit-style once did.
check "the folder of synced plugins is not named, the user's own is" '[[ $(jq -c .skills "$(oc "$h")") == "[\"~/my-skills\"]" ]]'
check "Claude-only skills hidden" '[[ $(jq -c "[.permissions[] | select(.effect == \"deny\") | .resource] | sort" "$(oc "$h")") == "[\"built-in-browser\",\"chrome-browser\",\"computer-use\",\"docs\",\"google-workspace\"]" ]]'
check "other settings kept" '[[ $(jq -r .theme "$(oc "$h")") == keep-me ]]'
check "the first version is kept as .pre-harness" 'grep -q "token-eco@0.1.1" "$(oc "$h").pre-harness"'
before=$(snapshot "$h")
install_from "$clone" "$h" --yes
check "migration: second run changes nothing" '[[ $(snapshot "$h") == "$before" ]]'

# Moving between a clone, another clone and the copy leaves one set of entries.
install_from "$cache" "$h" --yes
check "clone to copy: no entry left of the clone" '! grep -q "$clone" "$(oc "$h")"'
copy_repo "$tmp/src/klock-harness-beta" && mkdir "$tmp/src/klock-harness-beta/.git"
install_from "$tmp/src/klock-harness-beta" "$h" --yes
install_from "$clone" "$h" --yes
check "between clones: one commit plugin, next to the user's own" '[[ $(jq "[.plugins[] | strings | select(endswith(\"/commit-rules\"))] | length" "$(oc "$h")") == 2 ]]'
jq '.plugins += ["late-plugin"]' "$(oc "$h")" >"$h/o" && mv "$h/o" "$(oc "$h")"
install_from "$clone" "$h" --yes
check "token-eco goes back to the end after a plugin was added" '[[ $(jq -r ".plugins[-1]" "$(oc "$h")") == "$plugins/token-eco" ]]'

# OpenCode's server moves to the Tailscale address only when asked.
# OPENCODE=1 is what OpenCode sets in its own shells; it once hid the opencode program.
fake_server() { fake opencode "case \"\$*\" in 'service get hostname') cat $tmp/host 2>/dev/null ;; 'service set hostname '*) echo \"\$4\" >$tmp/host ;; esac"; }
fake_server && fake tailscale 'echo 100.64.0.1'
h=$(fresh_home tailnet)
install_from "$clone" "$h" --yes
check "tailnet: untouched without --tailscale" '[[ ! -e $calls ]]'
install_from "$clone" "$h" OPENCODE=1 --yes --tailscale --dry-run
check "tailnet: dry run only says so" 'grep -q "^+ opencode service set hostname 100.64.0.1" <<<"$out" && [[ ! -e $tmp/host ]]'
install_from "$clone" "$h" OPENCODE=1 --yes --tailscale
check "tailnet: server set to the address and restarted" '[[ $(cat "$tmp/host") == 100.64.0.1 ]] && grep -qx "opencode service restart" "$calls"'
: >"$calls"
install_from "$clone" "$h" --yes --tailscale
check "tailnet: second run neither sets nor restarts" '! grep -q "set\|restart" "$calls"'
rm "$tmp/host" && fake tailscale 'exit 1'
install_from "$clone" "$h" --yes --tailscale
check "tailnet: logged out, the server stays where it is" '[[ $rc == 0 && ! -e $tmp/host ]] && grep -q "not logged in" <<<"$out"'
unfake_all
install_from "$clone" "$h" --yes --tailscale
check "tailnet: without the programs it says so and goes on" '[[ $rc == 0 ]] && grep -q "needs opencode and tailscale" <<<"$out"'
finish
