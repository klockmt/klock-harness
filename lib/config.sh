# shellcheck shell=bash
# shellcheck disable=SC2016 # the $names in single quotes are jq's
# Rules and settings steps of install.sh, for Claude Code and OpenCode.
# Reads HERE, ROOT, RULES_FILE, CLAUDE_DIR and OPENCODE_DIR from it.

# Pinned: a new release is picked by changing the line here, never installed on its own.
USAGE_PLUGIN="opencode-cc-usage@0.2.0"
COMMS_PLUGIN="opencode-session-comms@0.2.1"

CHROMIUM=${CHROMIUM:-/usr/bin/chromium} # tests point it elsewhere

# Entries of an older location: a repo folder named harness, or klock-harness and the like.
# ~/.config/opencode/plugins/NAME does not match: that is a plugin of the user's own.
OLD_PLUGINS='harness[^/]*/opencode/plugins'

# link_rules: both agents read one rules file: the one named with --agents, else the one
# already in place for either agent, else a copy of the example, which is then the user's.
link_rules() {
    local claude=$CLAUDE_DIR/CLAUDE.md opencode=$OPENCODE_DIR/AGENTS.md
    if [[ -n $RULES_FILE ]]; then
        link "$RULES_FILE" "$claude"
        link "$RULES_FILE" "$opencode"
        return 0
    fi
    if [[ -e $claude && -e $opencode ]]; then return 0; fi
    if [[ -e $claude ]]; then
        link "$claude" "$opencode"
        return 0
    fi
    if [[ ! -e $opencode ]]; then copy_example_rules "$opencode"; fi
    link "$opencode" "$claude"
}

copy_example_rules() {
    set_aside "$1"
    if [[ ! -d $(dirname "$1") ]]; then run mkdir -p "$(dirname "$1")"; fi
    run cp "$HERE/AGENTS.example.md" "$1"
}

# bash_hook COMMAND STALE_REGEX: COMMAND runs before every Bash call in Claude Code.
# Other settings and hooks are kept; a hook matching STALE_REGEX that is not COMMAND
# (the same hook from an older location) is dropped.
bash_hook() {
    merge_json "$CLAUDE_DIR/settings.json" "register the hook $1" --arg c "$1" --arg s "$2" '
        def stale: (.command // "") as $x | ($x | test($s)) and $x != $c;
        .hooks.PreToolUse = [ (.hooks.PreToolUse // [])[]
                              | .hooks |= map(select(stale | not))
                              | select(.hooks | length > 0) ]
        | if any(.hooks.PreToolUse[]; .matcher == "Bash" and any(.hooks[]; .command == $c)) then .
          else .hooks.PreToolUse += [ {matcher: "Bash", hooks: [{type: "command", command: $c}]} ] end'
}

# configure_claude: the commit rules hook always; rtk's command rewrite, the browser
# variables and memory off only when rtk, Chromium and ai-memory are there.
configure_claude() {
    local settings=$CLAUDE_DIR/settings.json hook
    printf -v hook '%q' "$ROOT/hooks/commit-rules.sh" # Claude runs it through a shell
    bash_hook "$hook" 'harness[^/]*/hooks/commit-rules\.sh$'
    if will_have rtk; then bash_hook "rtk hook claude" 'rtk hook claude$'; fi
    if [[ -x $CHROMIUM ]]; then
        merge_json "$settings" "point playwright-cli at the system Chromium, headless" \
            --arg chromium "$CHROMIUM" --slurpfile f "$HERE/claude/settings.json" \
            '. * $f[0] | .env.PLAYWRIGHT_MCP_EXECUTABLE_PATH = $chromium'
    fi
    # ai-memory is the one memory between sessions, but never leave Claude without any.
    if will_have ai-memory; then
        merge_json "$settings" "turn off Claude's auto memory (ai-memory replaces it)" '.autoMemoryEnabled = false'
    fi
}

# jq: put_plugin(ENTRY; STALE_REGEX) lists ENTRY in .plugins once and drops other entries
# matching STALE_REGEX (the same plugin from an older location, or another version).
# put_last also moves ENTRY to the end of the list.
PUT_PLUGIN='def without(f): .plugins = [ (.plugins // [])[] | select((type == "string" and f) | not) ];
    def put_plugin($p; $stale): without(test($stale) and . != $p)
        | if any(.plugins[]; . == $p) then . else .plugins += [$p] end;
    def put_last($p; $stale): without(test($stale) or . == $p) | .plugins += [$p];'

# opencode_settings: the MCP servers and skill permissions of
# opencode/opencode.json. Lists are added to, never replaced: the user's entries stay first.
# The skills folder of older versions goes: what it holds, synced from claude.ai, wins over
# ~/.config/opencode/skills, and it had an old copy of a skill of this repo.
# The permissions hide skills synced from claude.ai that need Claude-only tools.
# The playwright MCP server of older versions goes: playwright-cli replaced it.
opencode_settings() {
    merge_json "$OPENCODE_DIR/opencode.json" "add MCP servers and skill permissions" \
        --slurpfile f "$HERE/opencode/opencode.json" '
        $f[0] as $frag
        | def union($k): .[$k] = reduce $frag[$k][] as $x (.[$k] // [];
                      if any(.[]; . == $x) then . else . + [$x] end);
        . * ($frag | del(.permissions))
        | union("permissions")
        | if .skills then .skills -= ["~/.claude/plugins/synced"] else . end
        | if .mcp.servers.playwright.command == ["npx", "-y", "@playwright/mcp@latest"]
          then del(.mcp.servers.playwright) else . end'
}

# opencode_plugins: compact-cap makes sessions compact at 400k tokens; OpenCode's own cap
# for Claude models (near 367k) goes off for it. compact-idle compacts before a long pause. token-eco goes last: context-mode moves
# big results to its index, and a note added before that would go with them.
# opencode-cc-usage (Claude plan usage in the footer) has only a TUI part, and OpenCode keeps
# TUI-only plugins in cli.json.
opencode_plugins() {
    merge_json "$OPENCODE_DIR/opencode.json" "add the commit-rules, session-comms, compact-cap, compact-idle and token-eco plugins" \
        --arg here "$ROOT/opencode/plugins" --arg old "$OLD_PLUGINS" --arg comms "$COMMS_PLUGIN" "$PUT_PLUGIN"'
        put_plugin("\($here)/commit-rules"; "\($old)/commit-rules$")
        | put_plugin($comms; "^opencode-session-comms(@|$)")
        | put_plugin("\($here)/compact-cap"; "\($old)/compact-cap$")
        | put_plugin("\($here)/compact-idle"; "\($old)/compact-idle$")
        | put_plugin("-opencode.provider.claude-context-caps"; "^-opencode[.]provider[.]claude-context-caps$")
        | put_last("\($here)/token-eco"; "^token-eco(@|$)|\($old)/token-eco$")'
    merge_json "$OPENCODE_DIR/cli.json" "add the opencode-cc-usage plugin" \
        --arg p "$USAGE_PLUGIN" --arg old "$OLD_PLUGINS" "$PUT_PLUGIN"'
        put_plugin($p; "^opencode-cc-usage(@|$)|\($old)/claude-usage$")'
}

# opencode_on_tailnet: OpenCode's server listens only on this machine's Tailscale address,
# so a phone reaches it at home and away (pair it with /web in OpenCode), while the LAN and
# the internet cannot.
opencode_on_tailnet() {
    if ! has opencode || ! has tailscale; then
        note "--tailscale needs opencode and tailscale installed; skipped"
        return 0
    fi
    local ip
    if ! ip=$(tailscale ip -4 2>/dev/null | head -n1) || [[ -z $ip ]]; then
        note "Tailscale is not logged in: OpenCode's server stays where it is"
        return 0
    fi
    if [[ $(opencode service get hostname 2>/dev/null) == "$ip" ]]; then return 0; fi
    # Setting the hostname stops the server; the restart brings it up on the new address.
    run opencode service set hostname "$ip"
    run opencode service restart
}
