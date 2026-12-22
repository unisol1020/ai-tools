#!/usr/bin/env bash
set -euo pipefail
umask 077

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
WITH_DEPS=0
NUDGE=0
for arg in "$@"; do
  case "$arg" in
    --with-deps) WITH_DEPS=1 ;;
    --nudge) NUDGE=1 ;;
    *) echo "Usage: bash bootstrap/install.sh [--with-deps] [--nudge]" >&2; exit 2 ;;
  esac
done

check_link() {
  if [ -L "$2" ] && [ "$(readlink "$2")" = "$1" ]; then return; fi
  if [ -e "$2" ] || [ -L "$2" ]; then
    echo "Keeping existing file at $2. Resolve the conflict before installing." >&2
    exit 1
  fi
}

skill="$CLAUDE_DIR/skills/bootstrap"
hook="$CLAUDE_DIR/hooks/bootstrap-check.sh"
settings="$CLAUDE_DIR/settings.json"
check_link "$DIR/skills/bootstrap" "$skill"
if [ "$NUDGE" = 1 ]; then
  command -v jq >/dev/null || { echo "The optional reminder requires jq." >&2; exit 1; }
  check_link "$DIR/hooks/bootstrap-check.sh" "$hook"
  if [ -L "$settings" ]; then echo "Refusing to replace linked settings." >&2; exit 1; fi
  if [ -e "$settings" ]; then jq -e 'type == "object"' "$settings" >/dev/null; fi
fi

mkdir -p "$CLAUDE_DIR/skills"
[ -L "$skill" ] || ln -s "$DIR/skills/bootstrap" "$skill"
if [ "$NUDGE" = 1 ]; then
  mkdir -p "$CLAUDE_DIR/hooks"
  [ -L "$hook" ] || ln -s "$DIR/hooks/bootstrap-check.sh" "$hook"
  command='bash "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/hooks/bootstrap-check.sh"'
  tmp=$(mktemp -d "$CLAUDE_DIR/.bootstrap.XXXXXX")
  trap 'rm -rf "$tmp"' EXIT
  if [ -f "$settings" ]; then cp -p "$settings" "$tmp/original"; else echo '{}' > "$tmp/original"; fi
  if ! jq -e 'any(.hooks.SessionStart[]?.hooks[]?.command | strings; contains("bootstrap-check.sh"))' "$tmp/original" >/dev/null; then
    jq --arg cmd "$command" '.hooks.SessionStart += [{hooks:[{type:"command", command:$cmd, timeout:10}]}]' "$tmp/original" > "$tmp/new"
    if [ -e "$settings" ]; then
      cmp -s "$settings" "$tmp/original" || { echo "Settings changed during setup." >&2; exit 1; }
      cp -p "$settings" "$(mktemp "$settings.bak-XXXXXX")"
    fi
    mv "$tmp/new" "$settings"
  fi
fi
if [ "$WITH_DEPS" = 1 ]; then bash "$DIR/skills/bootstrap/setup-env.sh"; fi
echo 'Restart Claude Code to use /bootstrap. Memory connections and capture are separate opt-ins.'
