#!/usr/bin/env bash
# Tests of --tools with fake package managers and agents. Run: bash tests/test-tools.sh
# shellcheck disable=SC2016,SC2034,SC2154 # check runs its conditions, out and rc come from helpers.sh
set -uo pipefail
# shellcheck source=tests/helpers.sh
source "$(dirname "$0")/helpers.sh"
called() { grep -qxF -- "$1" "$calls"; }

# The fakes leave behind what the real programs leave, so a second run can see it.
new_tool='new_tool() { printf "#!/usr/bin/env bash\necho \"$1 \$*\" >>'"$calls"'\n%s\n" "${2:-}" >"$3/$1"; chmod +x "$3/$1"; }; bin=$HOME/.local/bin; mkdir -p "$bin"'
fake_agents() {
    fake opencode 'conf=$HOME/.config/opencode/opencode.json
        [[ $* != "plugin add context-mode" ]] || { jq ".plugins += [\"context-mode\"]" "$conf" >"$conf.n" && mv "$conf.n" "$conf"; }'
    fake claude 'f=$HOME/.claude/plugins/installed_plugins.json
        [[ "$1 $2" == "plugin install" ]] || exit 0
        mkdir -p "${f%/*}"; [[ -e $f ]] || echo "{\"plugins\": {}}" >"$f"
        jq --arg p "$3" ".plugins[\$p] = []" "$f" >"$f.n" && mv "$f.n" "$f"'
}
fake_managers() {
    fake pacman
    fake paru "$new_tool"'
        case $3 in
        rtk-bin) new_tool rtk "mkdir -p \$HOME/.config/opencode/plugins; : >\$HOME/.config/opencode/plugins/rtk.ts" '"$fakes"' ;;
        ai-memory-bin) new_tool ai-memory "mkdir -p \$HOME/.config/opencode/plugins; : >\$HOME/.config/opencode/plugins/ai-memory-opencode2.ts" '"$fakes"' ;;
        esac'
    fake npm "$new_tool"'
        case $5 in
        @playwright/cli) new_tool playwright-cli "mkdir -p \$HOME/.claude/skills/playwright-cli" "$bin" ;;
        *) new_tool anydoc "" "$bin" ;;
        esac'
    fake uv "$new_tool"'
        case $3 in
        graphifyy) new_tool graphify "mkdir -p \$HOME/.claude/skills/graphify; echo \"# graphify\" >>\$HOME/.claude/CLAUDE.md" "$bin" ;;
        *) new_tool markitdown "" "$bin" ;;
        esac'
    fake git '[[ $3 != checkout ]] || { mkdir -p "$2/skills/security-audit" && echo audit >"$2/skills/security-audit/SKILL.md"; }'
}

# Without the option, no tool is installed or connected, whatever is on the machine.
h=$(fresh_home none)
fake_managers && fake_agents
install_from "$cache" "$h" --yes
check "without --tools nothing is installed" '[[ $rc == 0 && ! -e $calls ]]'

# Dry run lists the commands and runs none of them.
h=$(fresh_home dry)
before=$(snapshot "$h")
install_from "$cache" "$h" --tools --dry-run
check "dry run lists the tools" 'for t in "paru -S --needed rtk-bin" "paru -S --needed ai-memory-bin" @firecrawl/anydoc @playwright/cli graphifyy "markitdown[pdf" "opencode plugin add context-mode"; do grep -qF -- "$t" <<<"$out" || exit 1; done'
check "dry run counts on the tools it would install" 'grep -q "register the hook rtk" <<<"$out" && grep -q "auto memory" <<<"$out" && grep -q "^+ graphify install" <<<"$out"'
check "dry run installs nothing" '[[ $(snapshot "$h") == "$before" ]] && ! grep -v "service get" "$calls"'

# rtk is there and the user already chose about its telemetry: the choice stays.
for choice in yes no; do
    h=$(fresh_home "rtk-$choice")
    rm -f "$calls"
    fake rtk '[[ $* != "telemetry status" ]] || echo "  consent:       '"$choice"'"'
    install_from "$cache" "$h" --tools --yes
    check "rtk telemetry: an earlier $choice is kept" 'called "rtk init -g --hook-only --opencode --no-patch" && ! called "rtk telemetry disable"'
done
rm -f "$fakes/rtk" "$fakes/ai-memory" # the runs above installed it

# Arch, with everything missing.
h=$(fresh_home arch)
echo '{"theme": "first"}' >"$(oc "$h")"
plan=$(
    install_from "$cache" "$h" --tools --dry-run
    grep '^+ ' <<<"$out"
)
rm -f "$calls"
install_from "$cache" "$h" --tools --yes
check "arch: exits 0" '[[ $rc == 0 ]]'
check "arch: AUR tools come from paru" 'called "paru -S --needed rtk-bin" && called "paru -S --needed ai-memory-bin"'
check "arch: npm tools go to ~/.local" 'called "npm install -g --prefix $h/.local @firecrawl/anydoc" && called "npm install -g --prefix $h/.local @playwright/cli"'
check "arch: markitdown without its audio extra" 'called "uv tool install markitdown[pdf,docx,pptx,xlsx,xls,outlook]"'
check "arch: tools connected to the agents" 'called "graphify install" && called "playwright-cli install --skills claude --global" && called "rtk init -g --hook-only --opencode --no-patch" && called "ai-memory setup --agent open-code --yes"'
check "arch: the security-audit skill is a copy, from one fixed commit" '[[ -f $h/.claude/skills/security-audit/SKILL.md && ! -L $h/.claude/skills/security-audit ]] && grep -qE "^git .* fetch .*https://github.com/cloudflare/security-audit-skill [0-9a-f]{40}$" "$calls" && grep -q "^+ .*cloudflare/security-audit-skill" <<<"$plan"'
check "arch: the skill's download leaves nothing behind" '[[ -z $(find "$h/.claude" -name ".security-audit*") ]]'
check "arch: OpenCode leaves ai-memory its port before ai-memory starts" '[[ $(grep -n "service set port 4096" "$calls" | cut -d: -f1) -lt $(grep -n "ai-memory setup" "$calls" | cut -d: -f1) ]]'
check "arch: Claude plugins installed" 'called "claude plugin install context-mode@context-mode" && called "claude plugin install ai-memory@ai-memory"'
check "arch: rtk hook and memory setting follow in the same run" '[[ $(count_hook "$(settings "$h")" "rtk hook claude") == 1 && $(jq .autoMemoryEnabled "$(settings "$h")") == false ]]'
check "arch: context-mode before token-eco, which stays last" '[[ $(jq -r ".plugins | index(\"context-mode\") != null and (last | endswith(\"/token-eco\"))" "$(oc "$h")") == true ]]'
check "arch: the backup is from before the tools edited the file" '[[ $(jq -c . "$(oc "$h").pre-harness") == "{\"theme\":\"first\"}" ]]'
check "arch: example rules installed although graphify writes to CLAUDE.md" 'grep -q "Working rules" "$h/.config/opencode/AGENTS.md" && grep -q "# graphify" "$h/.config/opencode/AGENTS.md"'
check "arch: every command run was in the plan" 'grep -vE "service get|telemetry status|^git " "$calls" | while read -r line; do grep -qF -- "+ $line" <<<"$plan" || { echo "not planned: $line"; exit 1; }; done'
line_of() { grep -nxF -- "$1" "$calls" | cut -d: -f1; }
check "arch: rtk's telemetry is answered no before rtk init asks" 'called "rtk telemetry disable" && [[ $(line_of "rtk telemetry disable") -lt $(line_of "rtk init -g --hook-only --opencode --no-patch") ]]'
before=$(snapshot "$h") && rm -f "$calls"
install_from "$cache" "$h" --tools --yes
check "second run with --tools changes nothing" '[[ $rc == 0 && $(snapshot "$h") == "$before" ]] && ! grep -vq "service get" "$calls" 2>/dev/null'

# Tools added after a first plain install: context-mode must still come before token-eco.
unfake_all && fake_managers && fake_agents
h=$(fresh_home later)
install_from "$cache" "$h" --yes && install_from "$cache" "$h" --tools --yes
check "--tools on a later run keeps token-eco last" '[[ $(jq -r ".plugins[-1]" "$(oc "$h")") == */token-eco ]]'

# Other systems: the AUR tools are explained, the rest is installed.
unfake_all && fake_managers && fake_agents && rm "$fakes/pacman" "$fakes/paru"
h=$(fresh_home other)
install_from "$cache" "$h" --tools --yes
check "not Arch: exits 0" '[[ $rc == 0 ]]'
check "not Arch: says where to get rtk and ai-memory" 'grep -q "github.com/rtk-ai/rtk" <<<"$out" && grep -q "github.com/akitaonrails/ai-memory" <<<"$out"'
check "not Arch: the notes are shown once" '[[ $(grep -c "github.com/rtk-ai/rtk" <<<"$out") == 1 ]]'
check "not Arch: the other tools are installed" '[[ -x $h/.local/bin/anydoc && -x $h/.local/bin/graphify ]]'
check "not Arch: missing tools are not connected" '! grep -q "ai-memory\|^rtk" "$calls" && [[ $(count_hook "$(settings "$h")" "rtk hook claude") == 0 ]]'
fake pacman
h=$(fresh_home nohelper)
install_from "$cache" "$h" --tools --yes
check "Arch without paru or yay: names the package" '[[ $rc == 0 ]] && grep -q "AUR package rtk-bin" <<<"$out"'
unfake_all
h=$(fresh_home nothing)
install_from "$cache" "$h" --tools --yes
check "no npm, no uv: exits 0 and says what is needed" '[[ $rc == 0 ]] && grep -q "needs npm" <<<"$out" && grep -q "needs uv" <<<"$out"'
check "no git: says the security-audit skill needs it" 'grep -q "security-audit.*needs git" <<<"$out"'
check "no agents: says which connections were skipped" 'grep -q "claude is not installed" <<<"$out" && grep -q "opencode is not installed" <<<"$out"'
check "no Chromium: says playwright-cli has no browser" 'grep -q "/no-chromium is not there" <<<"$out"'
fake_agents && fake chromium
install_from "$cache" "$h" CHROMIUM="$fakes/chromium" --tools --dry-run
check "Chromium not set for OpenCode's shell: names the variable" 'grep -qF "PLAYWRIGHT_MCP_EXECUTABLE_PATH=$fakes/chromium" <<<"$out"'
check "agents and Chromium there: nothing reported missing" '! grep -q "claude is not\|opencode is not\|chromium is not" <<<"$out"'
install_from "$cache" "$h" CHROMIUM="$fakes/chromium" PLAYWRIGHT_MCP_EXECUTABLE_PATH="$fakes/chromium" --tools --dry-run
check "Chromium set for OpenCode's shell: no note" '! grep -q "note: OpenCode runs" <<<"$out"'

# A tool that fails to install does not stop the rest, but the run does not claim success.
unfake_all && fake_managers && fake_agents && fake npm 'exit 1'
h=$(fresh_home failing)
install_from "$cache" "$h" --tools --yes
check "a failed tool is reported and the exit code says so" '[[ $rc != 0 ]] && grep -q "failed: npm install" <<<"$out" && ! grep -q "Done" <<<"$out"'
check "a failed tool does not stop the setup" '[[ -L $h/.config/opencode/skills/commit-style && $(jq -r ".plugins[-1]" "$(oc "$h")") == */token-eco && -x $h/.local/bin/graphify ]]'
unfake_all && fake_managers && fake_agents && fake git '[[ $3 != fetch ]]'
h=$(fresh_home offline)
install_from "$cache" "$h" --tools --yes
check "a failed skill download is reported and leaves no half skill" '[[ $rc != 0 && -z $(find "$h/.claude" -name "*security-audit*") ]] && grep -q "failed: .*security-audit" <<<"$out"'
finish
