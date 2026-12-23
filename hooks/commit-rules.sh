#!/usr/bin/env bash
# PreToolUse hook for Bash. Before a git commit it denies once per session,
# with the commit rules as the reason, so the model rewrites the message and
# runs it again. Attribution trailers and identity overrides are always denied.
# Any error allows the command: a hook must never block work by mistake.
# shortcut: one marker file per session, never cleaned up; add a sweep if the state dir grows.
rules="${COMMIT_RULES_FILE:-$HOME/.claude/skills/commit-style/SKILL.md}"
state="${CLAUDE_STATE_DIR:-$HOME/.claude/state/commit-rules}"

input=$(cat)
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2>/dev/null) || exit 0
printf '%s' "$cmd" | grep -Eq '(^|[^[:alnum:]_-])git( +-[cC] +[^ ]+| +--(git-dir|work-tree)[= ][^ ]+)* +commit( |$)' || exit 0

deny() {
  jq -n --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
  exit 0
}

if printf '%s' "$cmd" | grep -Eqi 'co-authored-by|claude-session|generated with claude|--author|--reset-author|-c user\.|GIT_(AUTHOR|COMMITTER)_'; then
  deny "Commit blocked: the command has an attribution trailer or an identity override. Remove it. Author and committer come from git config. Then run the commit again."
fi

[ -r "$rules" ] || exit 0
sid=$(printf '%s' "$input" | jq -r '.session_id // "none"' 2>/dev/null | tr -cd 'A-Za-z0-9_-')
mark="$state/$sid"
[ -e "$mark" ] && exit 0
mkdir -p "$state" 2>/dev/null && : > "$mark" 2>/dev/null || exit 0
deny "$(printf 'Read these commit rules, rewrite the commit to follow them, then run the commit again.\n\n'; cat "$rules")"
