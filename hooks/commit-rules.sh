#!/usr/bin/env bash
# PreToolUse hook for Bash. Before a git commit it denies once per session,
# with the commit rules as the reason, so the model rewrites the message and
# runs it again. Attribution trailers and identity overrides are always denied.
# Before every git push it denies once, so the commits get reviewed first.
# Any error allows the command: a hook must never block work by mistake.
# shortcut: marker files are never cleaned up; add a sweep if the state dir grows.
rules="${COMMIT_RULES_FILE:-$(dirname "${BASH_SOURCE[0]}")/../skills/commit-style/SKILL.md}"
state="${COMMIT_RULES_STATE:-${XDG_STATE_HOME:-$HOME/.local/state}/klock-harness/commit-rules}"
git_call='(^|[^[:alnum:]_-])git( +-[cC] +[^ ]+| +--(git-dir|work-tree)[= ][^ ]+)* +'

input=$(cat)
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty' 2>/dev/null) || exit 0
sid=$(printf '%s' "$input" | jq -r '.session_id // "none"' 2>/dev/null | tr -cd 'A-Za-z0-9_-')

deny() {
  jq -n --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
  exit 0
}

# set_mark FILE: remember a refusal; without the marker the retry would be refused forever
set_mark() { mkdir -p "$state" 2>/dev/null && : > "$1" 2>/dev/null; }

check_commit() {
  local mark="$state/$sid"
  if printf '%s' "$cmd" | grep -Eqi 'co-authored-by|claude-session|generated with claude|--author|--reset-author|-c user\.|GIT_(AUTHOR|COMMITTER)_'; then
    deny "Commit blocked: the command has an attribution trailer or an identity override. Remove it. Author and committer come from git config. Then run the commit again."
  fi
  [ -r "$rules" ] && [ ! -e "$mark" ] || return 0
  set_mark "$mark" || return 0
  deny "$(printf 'Read these commit rules, rewrite the commit to follow them, then run the commit again.\n\n'; cat "$rules")"
}

push_review='Push held for a review of its commits. In the repo being pushed:
1. If this command also commits, run the commit on its own first.
2. List what would go out: git log --stat <remote>/<branch>..<branch>, or for a new branch git log --stat <branch> --not --remotes. Read the diffs too.
3. Check each commit: one change; message by the commit-style rules; author is the user, no AI credit; no secrets, personal data or stray files; the repo check passes.
4. Check that nothing meant for this push is still uncommitted.
If something is wrong, do not push: tell the user, and ask before rewriting a commit. If all is well, run this exact command again within 30 minutes.'

# check_push: the review counts for one run of the same command, for 30 minutes.
# It does not look at the repo: the command may cd elsewhere before it pushes.
check_push() {
  local mark
  mark="$state/$sid.push.$(printf '%s' "$cmd" | cksum | cut -d' ' -f1)"
  if [ -n "$(find "$mark" -mmin -30 2>/dev/null)" ]; then
    rm -f "$mark"
    return 0
  fi
  set_mark "$mark" || return 0
  deny "$push_review"
}

printf '%s' "$cmd" | grep -Eq "${git_call}commit( |\$)" && check_commit
printf '%s' "$cmd" | grep -Eq "${git_call}push([^[:alnum:]_-]|\$)" && check_push
exit 0
