# shellcheck shell=bash
# Third-party tools step of install.sh, only with --tools. Each tool that is missing is
# installed, then connected to the agents; what is already there is left alone.
# A step that fails warns and lets the others go on.
# Reads DRY_RUN, WITH_TOOLS, CHROMIUM, CLAUDE_DIR and OPENCODE_DIR from it.

TOOL_FAILURES=0
PLANNED_TOOLS=" " # tools the plan would install, which later steps of the plan count on

# try COMMAND...: a step that may fail.
try() {
    if [[ $DRY_RUN == 1 ]]; then
        run "$@"
    elif ! "$@"; then
        warn "failed: $*"
        TOOL_FAILURES=$((TOOL_FAILURES + 1))
    fi
}

# will_have TOOL: TOOL is installed, or this plan installs it.
will_have() { has "$1" || [[ $PLANNED_TOOLS == *" $1 "* ]]; }

# install_tool TOOL COMMAND...: get TOOL with COMMAND.
install_tool() {
    local tool=$1
    shift
    if [[ $DRY_RUN == 1 ]]; then PLANNED_TOOLS+="$tool "; fi
    try "$@"
}

# aur_tool TOOL PACKAGE URL: from the AUR on Arch; elsewhere, say where to get it.
aur_tool() {
    if has "$1"; then return 0; fi
    if ! has pacman; then
        note "$1 is not installed. Its package here is Arch-only (AUR $2); see $3, then run this again"
    elif has paru; then
        install_tool "$1" paru -S --needed "$2"
    elif has yay; then
        install_tool "$1" yay -S --needed "$2"
    else
        note "$1 is not installed. Build the AUR package $2 (no paru or yay found), then run this again"
    fi
}

npm_tool() { # npm_tool TOOL PACKAGE
    if has "$1"; then return 0; fi
    if ! has npm; then
        note "$1 is not installed. It needs npm: npm install -g --prefix ~/.local $2"
        return 0
    fi
    install_tool "$1" npm install -g --prefix "$HOME/.local" "$2"
}

uv_tool() { # uv_tool TOOL SPEC
    if has "$1"; then return 0; fi
    if ! has uv; then
        note "$1 is not installed. It needs uv (https://docs.astral.sh/uv): uv tool install '$2'"
        return 0
    fi
    install_tool "$1" uv tool install "$2"
}

# claude_plugin NAME REPO: a Claude Code plugin from the marketplace REPO of the same name.
claude_plugin() {
    has claude || return 0
    if jq -e --arg p "$1@$1" '.plugins | has($p)' "$CLAUDE_DIR/plugins/installed_plugins.json" >/dev/null 2>&1; then return 0; fi
    try claude plugin marketplace add "$2"
    try claude plugin install "$1@$1"
}

connect_context_mode() {
    claude_plugin context-mode mksglu/context-mode
    has opencode || return 0
    if jq -e 'any(.plugins[]?; (.package? // .) | tostring | test("^context-mode(@|$)"))' "$OPENCODE_DIR/opencode.json" >/dev/null 2>&1; then return 0; fi
    try opencode plugin add context-mode
}

# connect_ai_memory: OpenCode's background service takes ai-memory's port (49374) by
# default, so it moves before ai-memory starts.
connect_ai_memory() {
    will_have ai-memory || return 0
    claude_plugin ai-memory akitaonrails/ai-memory
    has opencode || return 0
    if [[ -e $OPENCODE_DIR/plugins/ai-memory-opencode2.ts ]]; then return 0; fi
    if [[ $(opencode service get port 2>/dev/null) != 4096 ]]; then try opencode service set port 4096; fi
    try ai-memory setup --agent open-code --yes
}

# connect_skills: skills in ~/.claude/skills, which both agents read, and rtk's OpenCode
# plugin (its Claude Code hook is one of the settings).
connect_skills() {
    if will_have graphify && [[ ! -e $CLAUDE_DIR/skills/graphify ]]; then try graphify install; fi
    if will_have playwright-cli && [[ ! -e $CLAUDE_DIR/skills/playwright-cli ]]; then
        try playwright-cli install --skills claude --global
    fi
    if will_have rtk && has opencode && [[ ! -e $OPENCODE_DIR/plugins/rtk.ts ]]; then
        # rtk init stops to ask about telemetry, with yes preselected. Answer no, unless the user already chose.
        if ! rtk telemetry status 2>/dev/null | grep 'consent:' | grep -qv 'never asked'; then try rtk telemetry disable; fi
        try rtk init -g --hook-only --opencode --no-patch
    fi
}

# fetch_skill NAME URL COMMIT: skills/NAME of a git repository, as a copy. It is moved into
# place whole, so a failed download never passes for an installed skill.
fetch_skill() {
    local name=$1 url=$2 commit=$3 work failed=0
    mkdir -p "$CLAUDE_DIR/skills"
    work=$(mktemp -d "$CLAUDE_DIR/.$name.XXXXXX") || return 1
    git -C "$work" init -q &&
        git -C "$work" fetch -q --depth 1 "$url" "$commit" &&
        git -C "$work" checkout -q FETCH_HEAD &&
        mv "$work/skills/$name" "$CLAUDE_DIR/skills/$name" || failed=1
    rm -rf "$work"
    return "$failed"
}

# connect_audit_skill: Cloudflare's security-audit. A copy, not a link into a clone: its
# files must not change during an audit. It brings scripts, so read them before moving the
# commit; the project has no tags.
connect_audit_skill() {
    if [[ -e $CLAUDE_DIR/skills/security-audit ]]; then return 0; fi
    if ! has git; then
        note "the security-audit skill needs git. Install it, then run this again"
        return 0
    fi
    try fetch_skill security-audit https://github.com/cloudflare/security-audit-skill ff8913ca900023b4b50b7d0db54fb9c321d7d29f
}

# note_missing_programs: say which connections are skipped, and why. The agents and the
# browser come from the system's packages, so they are not installed here.
note_missing_programs() {
    has claude || note "claude is not installed: its ai-memory and context-mode plugins are skipped. Install Claude Code, then run this again"
    has opencode || note "opencode is not installed: its context-mode, rtk and ai-memory plugins, and ai-memory's service, are skipped. Install OpenCode, then run this again"
    if [[ ! -x $CHROMIUM ]]; then
        note "$CHROMIUM is not there: playwright-cli has no browser. Install Chromium, then run this again"
    elif has opencode && [[ ${PLAYWRIGHT_MCP_EXECUTABLE_PATH:-} != "$CHROMIUM" ]]; then
        note "OpenCode runs playwright-cli with your shell's environment: export PLAYWRIGHT_MCP_EXECUTABLE_PATH=$CHROMIUM there"
    fi
}

# backup_settings: the tools below edit these files too, so the backups come first.
backup_settings() {
    if [[ $DRY_RUN == 1 ]]; then return 0; fi
    local file
    for file in "$CLAUDE_DIR/settings.json" "$OPENCODE_DIR/opencode.json" "$OPENCODE_DIR/cli.json"; do
        backup_once "$file"
    done
}

install_tools() {
    if [[ $WITH_TOOLS != 1 ]]; then return 0; fi
    case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *)
        note "$HOME/.local/bin is not in your PATH; add it to use the tools installed there"
        export PATH="$HOME/.local/bin:$PATH"
        ;;
    esac
    note_missing_programs
    backup_settings
    aur_tool rtk rtk-bin https://github.com/rtk-ai/rtk
    aur_tool ai-memory ai-memory-bin https://github.com/akitaonrails/ai-memory
    npm_tool anydoc @firecrawl/anydoc
    npm_tool playwright-cli @playwright/cli
    uv_tool graphify graphifyy
    # Document extras only: [all] adds audio transcription, which uploads audio to Google.
    uv_tool markitdown 'markitdown[pdf,docx,pptx,xlsx,xls,outlook]'
    connect_skills
    connect_audit_skill
    connect_context_mode
    connect_ai_memory
}
