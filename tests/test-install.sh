#!/usr/bin/env bash
# Tests of the default install, from a clone and from npx's cache. Run: bash tests/test-install.sh
# shellcheck disable=SC2016,SC2034,SC2154 # check runs its conditions, out and rc come from helpers.sh
set -uo pipefail
# shellcheck source=tests/helpers.sh
source "$(dirname "$0")/helpers.sh"

# Dry run, by variable and by option: says what it would do, writes nothing.
for how in DRY_RUN=1 --dry-run; do
    h=$(fresh_home "dry$how")
    before=$(snapshot "$h")
    install_from "$cache" "$h" "$how" --agents "$repo/AGENTS.example.md" --yes
    check "dry run ($how): exits 0" '[[ $rc == 0 ]]'
    check "dry run ($how): touches nothing, --yes or not" '[[ $(snapshot "$h") == "$before" ]]'
    check "dry run ($how): says what it would link" 'grep -q "^+ ln -s" <<<"$out"'
done

# Without a terminal and without --yes, the plan is shown and nothing changes.
h=$(fresh_home ask)
before=$(snapshot "$h")
install_from "$cache" "$h"
check "no terminal, no --yes: fails and says why" '[[ $rc != 0 ]] && grep -q -- "--yes" <<<"$out"'
check "no terminal, no --yes: shows the plan" 'grep -q "^+ ln -s" <<<"$out"'
check "no terminal, no --yes: touches nothing" '[[ $(snapshot "$h") == "$before" ]]'
printf -v command '%q ' env -i HOME="$h" PATH="$basics:$fakes" CHROMIUM=/no-chromium "$cache/install.sh"
script -qec "$command" /dev/null <<<n >/dev/null
check "at a terminal, answering n touches nothing" '[[ $(snapshot "$h") == "$before" ]]'
script -qec "$command" /dev/null <<<y >/dev/null
check "at a terminal, answering y installs" '[[ -L $h/.config/opencode/skills/commit-style ]]'
install_from "$cache" "$h" --frobnicate
check "an unknown option is refused by name" '[[ $rc != 0 ]] && grep -q -- "--frobnicate" <<<"$out"'

# From a clone: links and settings point into the clone, so an edit works at once.
h=$(fresh_home clone)
install_from "$clone" "$h" --yes
check "clone: exits 0" '[[ $rc == 0 ]]'
check "clone: skill links to the clone" '[[ $(readlink "$h/.config/opencode/skills/commit-style") == "$clone/skills/commit-style" ]]'
check "clone: bili-xhs links to the clone" '[[ $(readlink "$h/.config/opencode/skills/bili-xhs") == "$clone/skills/bili-xhs" ]]'
for skill in grill-me grilling; do
    check "clone: $skill links to the clone" '[[ $(readlink "$h/.config/opencode/skills/$skill") == "$clone/skills/$skill" ]]'
done
check "grill-me calls a skill that is installed" '[[ -r $h/.config/opencode/skills/$(sed -n "s/^Call the Skill tool with \"\(.*\)\"\.$/\1/p" "$repo/skills/grill-me/SKILL.md")/SKILL.md ]]'
check "clone: commit hook registered once" '[[ $(count_hook "$(settings "$h")" "$clone/hooks/commit-rules.sh") == 1 ]]'
check "clone: plugins load from the clone" '[[ $(count_plugin "$(oc "$h")" "$clone/opencode/plugins/token-eco") == 1 ]]'
check "clone: nothing is copied" '[[ ! -e $h/.local/share/klock-harness ]]'
check "the plan shows the values it adds" 'grep -q "+ mcp.servers.context7.url = " <<<"$out"'
check "other settings and hooks kept" '[[ $(jq -r ".model, .hooks.Stop[0].hooks[0].command" "$(settings "$h")" | xargs) == "keep-me other" ]]'
check "the plan does not print settings it leaves alone" '! grep -q keep-me <<<"$out"'
check "old settings kept as .pre-harness" '[[ $(jq -c .hooks.PreToolUse "$(settings "$h").pre-harness") == null ]]'

# From npx's cache: the files are copied, and nothing refers to the cache.
h=$(fresh_home cache)
install_from "$cache" "$h" --yes
copy=$h/.local/share/klock-harness
check "cache: exits 0" '[[ $rc == 0 ]]'
check "cache: no link into the cache" '! find "$h" -type l -printf "%l\n" | grep -qF "$cache"'
check "cache: no setting names the cache" '! grep -rqF "$cache" "$h"'
check "cache: skill resolves in the copy" '[[ $(readlink -f "$h/.config/opencode/skills/commit-style/SKILL.md") == "$copy/skills/commit-style/SKILL.md" ]]'
check "cache: every plugin path exists" 'jq -r ".plugins[] | select(startswith(\"/\"))" "$(oc "$h")" | while read -r p; do [[ -r $p/index.js ]] || exit 1; done'
check "cache: the registered hook can run" '[[ -x $(jq -r ".hooks.PreToolUse[0].hooks[0].command" "$(settings "$h")") ]]'
before=$(snapshot "$h")
install_from "$cache" "$h" --yes
check "second run changes nothing, file times included" '[[ $rc == 0 && $(snapshot "$h") == "$before" ]]'
check "second run says so" 'grep -q "Nothing to change" <<<"$out" && ! grep -q "^+ " <<<"$out"'
install_from "$copy" "$h" --yes
check "the copy can run its own installer" '[[ $rc == 0 && $(snapshot "$h") == "$before" ]]'
h=$(fresh_home xdg)
install_from "$cache" "$h" XDG_DATA_HOME="$h/data" XDG_CONFIG_HOME="$h/conf" --yes
check "XDG folders are respected" '[[ -r $h/data/klock-harness/install.sh && -r $h/conf/opencode/opencode.json && ! -e $h/.local ]]'
h=$(fresh_home "with space")
install_from "$cache" "$h" --yes
check "a HOME with a space: Claude's shell can run the hook" 'echo "{}" | bash -c "$(jq -r ".hooks.PreToolUse[0].hooks[0].command" "$(settings "$h")")"'

# A new version replaces the copy; token-eco's program is kept only while its source is the same.
h=$(fresh_home upgrade)
install_from "$cache" "$h" --yes
copy=$h/.local/share/klock-harness eco=token-eco
mkdir "$copy/$eco/bin" && echo program >"$copy/$eco/bin/token-eco"
install_from "$cache" "$h" --yes
check "upgrade: a built program is not a difference" 'grep -q "Nothing to change" <<<"$out"'
newer=$tmp/newer/klock-harness
copy_repo "$newer"
echo "# new" >>"$newer/hooks/commit-rules.sh" && rm "$newer/check.sh"
install_from "$newer" "$h" --yes
check "upgrade: new files copied, removed ones gone" 'grep -q "^# new" "$copy/hooks/commit-rules.sh" && [[ ! -e $copy/check.sh ]]'
check "upgrade: program kept, its source did not change" '[[ $(cat "$copy/$eco/bin/token-eco") == program ]]'
echo "// new" >>"$newer/$eco/src/main.rs"
install_from "$newer" "$h" --yes
check "upgrade: program dropped when its source changed" '[[ ! -e $copy/$eco/bin/token-eco ]]'
check "upgrade: no leftover folders" '[[ $(ls "$h/.local/share") == klock-harness ]]'
h=$(fresh_home foreign)
mkdir -p "$h/.local/share/klock-harness" && echo mine >"$h/.local/share/klock-harness/file"
install_from "$cache" "$h" --yes
check "a folder of the same name that is not ours is not replaced" '[[ $rc != 0 && $(cat "$h/.local/share/klock-harness/file") == mine ]]'

# In a clone, a program older than its source is dropped, so the plugin builds it again.
h=$(fresh_home stale)
mkdir "$clone/$eco/bin" && echo program >"$clone/$eco/bin/token-eco"
install_from "$clone" "$h" --yes
check "clone: a program newer than its source stays" '[[ -e $clone/$eco/bin/token-eco ]]'
touch -d '+1 minute' "$clone/$eco/src/main.rs"
install_from "$clone" "$h" --yes
check "clone: an outdated program is removed" '[[ ! -e $clone/$eco/bin/token-eco ]]'

# Settings files in unusual states.
h=$tmp/homes/bare && mkdir -p "$h"
install_from "$cache" "$h" --yes
check "an empty HOME works" '[[ $rc == 0 && $(jq ".plugins | length" "$(oc "$h")") -gt 0 ]]'
h=$(fresh_home emptyfile) && : >"$(oc "$h")"
install_from "$cache" "$h" --yes
check "an empty opencode.json is filled" '[[ $(jq ".plugins | length" "$(oc "$h")") -gt 0 ]]'
h=$(fresh_home broken) && echo '{"a": 1,' >"$(oc "$h")"
before=$(snapshot "$h")
install_from "$cache" "$h" --yes
check "invalid JSON stops the install before any change" '[[ $rc != 0 && $(snapshot "$h") == "$before" ]]'
h=$(fresh_home jsonc) && printf '// mine\n{}\n' >"$h/.config/opencode/opencode.jsonc"
before=$(snapshot "$h")
install_from "$cache" "$h" --yes
check "a hand-written opencode.jsonc stops the install" '[[ $rc != 0 && $(snapshot "$h") == "$before" ]] && grep -q opencode.jsonc <<<"$out"'
h=$(fresh_home linked) && mkdir "$h/dots" && mv "$(settings "$h")" "$h/dots/s.json" && chmod 600 "$h/dots/s.json"
ln -s "$h/dots/s.json" "$(settings "$h")"
install_from "$cache" "$h" --yes
check "a linked settings file stays a link, written where it points" '[[ -L $(settings "$h") && $(jq -r ".hooks.PreToolUse | length" "$h/dots/s.json") == 1 ]]'
check "a private settings file stays private" '[[ $(stat -c %a "$h/dots/s.json") == 600 ]]'
finish
