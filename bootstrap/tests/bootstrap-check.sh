#!/bin/sh
# SessionStart bootstrap nudge: worktrees inherit their main checkout, and the registry is always $HOME/.claude. Needs git, jq.
set -u
REPO=$(cd "$(dirname "$0")/../.." && pwd -P)
HOOK="$REPO/bootstrap/hooks/bootstrap-check.sh"
TMP=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/bs-check.XXXXXX")" && pwd -P); trap 'rm -rf "$TMP"' EXIT
fail=0
ok() { name=$1; shift; if "$@" >/dev/null 2>&1; then echo "PASS  $name"; else echo "FAIL  $name"; fail=1; fi; }

git init -q "$TMP/main" && git -C "$TMP/main" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
git -C "$TMP/main" worktree add -q "$TMP/wt/feature-x" && echo "{}" > "$TMP/wt/feature-x/package.json"
git init -q "$TMP/other"
mkdir -p "$TMP/home/.claude" "$TMP/orca-profile" && echo "$TMP/main" > "$TMP/home/.claude/.bootstrapped-projects"

nudge() { echo "{\"cwd\":\"$1\"}" | env -u CLAUDE_PROJECT_DIR HOME="$TMP/home" CLAUDE_CONFIG_DIR="$TMP/orca-profile" bash "$HOOK"; }
ok "registered main is silent"          [ -z "$(nudge "$TMP/main")" ]
ok "worktree of registered main silent" [ -z "$(nudge "$TMP/wt/feature-x")" ]
ok "unregistered repo is nudged"        [ -n "$(nudge "$TMP/other" | jq -r '.hookSpecificOutput.additionalContext // empty')" ]

exit $fail
