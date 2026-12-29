#!/usr/bin/env bash
# Tests for hooks/commit-rules.sh. Run: bash tests/test-commit-rules.sh
here=$(cd "$(dirname "$0")" && pwd)
hook="$here/../hooks/commit-rules.sh"
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
printf 'RULES-MARKER\n' > "$tmp/SKILL.md"
export COMMIT_RULES_FILE="$tmp/SKILL.md" COMMIT_RULES_STATE="$tmp/state"
fails=0

# decide <session> <command>: prints the permission decision the hook gives
decide() {
  local out
  out=$(jq -n --arg s "$1" --arg c "$2" \
    '{session_id: $s, tool_name: "Bash", tool_input: {command: $c}}' | "$hook")
  if [ -z "$out" ]; then echo allow; else printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision'; fi
}

# expect <name> <allow|deny> <session> <command>
expect() {
  local got
  got=$(decide "$3" "$4")
  if [ "$got" = "$2" ]; then echo "ok    $1"; else echo "FAIL  $1: want $2, got $got"; fails=$((fails + 1)); fi
}

expect "first git commit is denied once" deny s1 'git commit -m "fix(x): y"'
expect "second commit in the same session passes" allow s1 'git commit -m "fix(x): y"'
expect "a new session is denied again" deny s2 'git commit -m "z"'
expect "git -C form is a commit" deny s3 'git -C repo commit -m z'
expect "git -c option form is a commit" deny s4 'git -c core.autocrlf=false commit -m z'
expect "chained commit is a commit" deny s5 'cd repo && git commit -am z'
expect "git log mentioning commit is ignored" allow s6 'git log --grep commit'
expect "commit-tree is ignored" allow s6 'git commit-tree HEAD'
expect "other commands are ignored" allow s6 'ls -la'
expect "attribution trailer is denied" deny s7 'git commit -m "x" -m "Co-Authored-By: a <b@c>"'
expect "attribution trailer is still denied on retry" deny s7 'git commit -m "x" -m "Co-Authored-By: a <b@c>"'
expect "identity override is denied" deny s8 'git -c user.name=x commit -m z'
expect "identity override is still denied on retry" deny s8 'git -c user.name=x commit -m z'

expect "git push is denied for a review" deny p1 'git push origin beta'
expect "the same push passes after the review" allow p1 'git push origin beta'
expect "the next push is reviewed again" deny p1 'git push origin beta'
expect "another push does not use up that review" deny p1 'git push origin main'
expect "git -C form is a push" deny p2 'git -C repo push'
expect "a push followed by ; is a push" deny p3 'git push; git status'
expect "git stash push is ignored" allow p4 'git stash push'
expect "a push chained to a commit gets the commit rules" deny p5 'git commit -m z && git push'
expect "and then the review" deny p5 'git commit -m z && git push'
expect "and then runs" allow p5 'git commit -m z && git push'
decide p6 'git push' >/dev/null
find "$tmp/state" -name 'p6*' -exec touch -t 202001010000 {} +
expect "an old review does not count" deny p6 'git push'

reason=$(jq -n '{session_id: "s10", tool_name: "Bash", tool_input: {command: "git commit -m z"}}' | "$hook" | jq -r '.hookSpecificOutput.permissionDecisionReason' 2>/dev/null)
case "$reason" in
  *RULES-MARKER*) echo "ok    deny reason carries the rules" ;;
  *) echo "FAIL  deny reason lacks the rules"; fails=$((fails + 1)) ;;
esac

own=$(jq -n '{session_id: "s11", tool_input: {command: "git commit -m z"}}' | env -u COMMIT_RULES_FILE -u COMMIT_RULES_STATE HOME="$tmp/home" XDG_STATE_HOME= "$hook" | jq -r '.hookSpecificOutput.permissionDecisionReason')
if [[ $own == *"name: commit-style"* && ! -e $tmp/home/.claude ]]; then echo "ok    the rules are this repo's own, and ~/.claude is not used"; else echo "FAIL  the rules are not this repo's own, or ~/.claude is used"; fails=$((fails + 1)); fi

missing=$(COMMIT_RULES_FILE="$tmp/none" decide s9 'git commit -m z')
if [ "$missing" = allow ]; then echo "ok    missing rules file fails open"; else echo "FAIL  missing rules file: got $missing"; fails=$((fails + 1)); fi

out=$(printf 'not json' | "$hook"); rc=$?
if [ "$rc" -eq 0 ] && [ -z "$out" ]; then echo "ok    malformed stdin fails open"; else echo "FAIL  malformed stdin: rc=$rc out=$out"; fails=$((fails + 1)); fi

# The example rules name the skill where the installer links it.
pointer=$(grep -o '\$HOME/[^` ]*SKILL\.md' "$here/../AGENTS.example.md" | head -1)
if [ -n "$pointer" ] && [ -r "$here/../${pointer#\$HOME/.config/opencode/}" ]; then echo "ok    AGENTS.example.md skill pointer resolves"; else echo "FAIL  AGENTS.example.md skill pointer does not resolve: ${pointer:-none}"; fails=$((fails + 1)); fi

if [ "$fails" -eq 0 ]; then echo "all tests passed"; else echo "$fails test(s) failed"; exit 1; fi
