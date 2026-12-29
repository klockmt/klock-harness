#!/usr/bin/env bash
# End to end: pack the npm package, run it with npx from a throwaway cache, delete that cache
# and check that the setup still works. No network. Run: bash tests/test-package.sh
# shellcheck disable=SC2016,SC2034,SC2154 # check runs its conditions, out and rc come from helpers.sh
set -uo pipefail
# shellcheck source=tests/helpers.sh
source "$(dirname "$0")/helpers.sh"
h=$(fresh_home npx)
export npm_config_cache=$tmp/npm-cache npm_config_update_notifier=false npm_config_offline=true

tarball=$tmp/$(cd "$repo" && npm pack --silent --pack-destination "$tmp")
files=$(tar -tf "$tarball" | sed 's#^package/##' | sort)
check "the tarball exists" '[[ -s $tarball ]]'
check "packed: installer, libraries, rules, hook, skill, plugins" 'for f in install.sh lib/files.sh lib/config.sh lib/tools.sh AGENTS.example.md hooks/commit-rules.sh skills/commit-style/SKILL.md skills/bili-xhs/{SKILL.md,bili.sh} skills/{grill-me,grilling}/{SKILL.md,LICENSE} claude/settings.json opencode/opencode.json opencode/plugins/{commit-rules,compact-cap,compact-idle,token-eco}/index.js opencode/plugins/token-eco/build.js token-eco/{Cargo.toml,Cargo.lock,LICENSE,src/main.rs} LICENSE README.md; do grep -qxF "$f" <<<"$files" || { echo "missing: $f"; exit 1; }; done'
check "not packed: docs, tests, build output, check script" '! grep -E "(^|/)(docs|tests?|target|bin)/|check\.sh|\.crates" <<<"$files"'

run_npx() {
    out=$(cd "$tmp" && env HOME="$h" PATH="$PATH" XDG_CONFIG_HOME= XDG_DATA_HOME= KLOCK_HARNESS_AGENTS= DRY_RUN=0 \
        npx --yes --package "$tarball" klock-harness "$@" 2>&1 </dev/null)
    rc=$?
}
before=$(cd "$h" && find . -not -path './.npm*' | sort)
run_npx --dry-run
check "npx: dry run exits 0 and changes nothing" '[[ $rc == 0 && $(cd "$h" && find . -not -path "./.npm*" | sort) == "$before" ]]'
run_npx --yes
check "npx: installs" '[[ $rc == 0 ]]' && [[ $rc == 0 ]] || echo "$out"
run_npx --yes
check "npx: second run has nothing to change" '[[ $rc == 0 ]] && grep -q "Nothing to change" <<<"$out"'

rm -rf "$npm_config_cache" "$tarball"
check "without the cache: no broken link" '[[ -z $(find "$h" -xtype l) ]]'
hook=$(jq -r '.hooks.PreToolUse[].hooks[].command | select(endswith("commit-rules.sh"))' "$(settings "$h")")
check "without the cache: the hook denies a first commit with the rules" 'jq -n "{session_id: \"s\", tool_input: {command: \"git commit -m x\"}}" | HOME=$h COMMIT_RULES_STATE= bash -c "$hook" | jq -e ".hookSpecificOutput.permissionDecision == \"deny\"" >/dev/null'
check "without the cache: every plugin loads and has an id" 'jq -r ".plugins[] | select(startswith(\"/\"))" "$(oc "$h")" | while read -r p; do HOME=$h node -e "import(process.argv[1]).then((m) => process.exit(m.default.id.startsWith(\"klock-harness.\") ? 0 : 1))" "$p/index.js" || exit 1; done'
finish
