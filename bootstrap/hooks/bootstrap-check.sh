#!/usr/bin/env bash
reg="$HOME/.claude/.bootstrapped-projects"

d="${CLAUDE_PROJECT_DIR:-}"
if [ -z "$d" ]; then
  input="$(cat 2>/dev/null)"
  d="$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)"
fi
[ -z "$d" ] && d="$PWD"

is_project=0
[ -d "$d/.git" ] && is_project=1
for f in package.json Cargo.toml go.mod pyproject.toml pom.xml build.gradle Gemfile composer.json deno.json; do
  [ -f "$d/$f" ] && is_project=1
done
[ "$is_project" -eq 0 ] && exit 0

if [ -f "$reg" ] && grep -qxF "$d" "$reg" 2>/dev/null; then
  exit 0
fi

common="$(git -C "$d" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
if [ -n "$common" ] && [ -f "$reg" ] && grep -qxF "$(dirname "$common")" "$reg" 2>/dev/null; then
  exit 0
fi

msg="Optional /bootstrap setup is available for this checkout. Only run it when requested."
jq -cn --arg c "$msg" '{hookSpecificOutput:{hookEventName:"SessionStart",additionalContext:$c}}'
