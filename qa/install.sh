#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"

mkdir -p "$CLAUDE_DIR/agents" "$CLAUDE_DIR/skills" "$CLAUDE_DIR/bin"

BINDIR=""
for d in "$HOME/.local/bin" "$HOME/bin"; do
  [ -d "$d" ] && { BINDIR="$d"; break; }
done
[ -n "$BINDIR" ] || BINDIR="$HOME/.local/bin"

# rm the target first: ln -sfn nests a link *inside* a pre-existing real directory
link() { rm -rf "$2"; ln -s "$1" "$2"; echo "  linked $(basename "$2")"; }

echo "Installing ai-qa into $CLAUDE_DIR ..."
p="$CLAUDE_DIR/skills/playwright-qa"
if [ -L "$p" ] && [ ! -e "$p" ]; then rm "$p"; echo "  removed stale playwright-qa link"; fi
link "$DIR/agents/manual-qa.md"      "$CLAUDE_DIR/agents/manual-qa.md"
link "$DIR/skills/qa-run"            "$CLAUDE_DIR/skills/qa-run"
chmod +x "$DIR/bin/simlease"
link "$DIR/bin/simlease"             "$CLAUDE_DIR/bin/simlease"
mkdir -p "$BINDIR"
if [ -e "$BINDIR/simlease" ] && [ ! -L "$BINDIR/simlease" ]; then
  echo "  WARN: $BINDIR/simlease is a real file, left alone; use $CLAUDE_DIR/bin/simlease"
else
  rm -f "$BINDIR/simlease"; ln -s "$DIR/bin/simlease" "$BINDIR/simlease"; echo "  put simlease in $BINDIR"
  case ":$PATH:" in
    *":$BINDIR:"*) ;;
    *) echo "  NOTE: $BINDIR is not on your PATH. Add this to your shell rc: export PATH=\"$BINDIR:\$PATH\"" ;;
  esac
fi

echo "Registering Playwright MCP (user scope, headless) ..."
if command -v claude >/dev/null 2>&1; then
  if claude mcp get playwright >/dev/null 2>&1; then
    echo "  playwright MCP already registered — skipping"
  else
    claude mcp add -s user playwright -- npx @playwright/mcp@latest --headless \
      && echo "  added playwright MCP" \
      || echo "  WARN: could not add playwright MCP — add manually: claude mcp add -s user playwright -- npx @playwright/mcp@latest --headless"
  fi
else
  echo "  WARN: 'claude' CLI not found on PATH — add the MCP manually after installing Claude Code."
fi

if [ "$(uname)" = "Darwin" ] && xcode-select -p >/dev/null 2>&1 && command -v claude >/dev/null 2>&1; then
  echo "Registering Xcode MCP (user scope) for native iOS QA outside T3 Code ..."
  if claude mcp get xcode >/dev/null 2>&1; then
    echo "  xcode MCP already registered — skipping"
  else
    claude mcp add -s user --transport stdio xcode -- xcrun mcpbridge \
      && echo "  added xcode MCP (xcrun mcpbridge)" \
      || echo "  WARN: could not add xcode MCP — add manually: claude mcp add -s user --transport stdio xcode -- xcrun mcpbridge"
  fi
  echo "  ONE-TIME in Xcode: Settings > Intelligence > enable 'Allow external agents to use Xcode tools'."
  echo "  The bridge needs Xcode RUNNING with your project open when native QA runs."
fi

cat <<'DONE'

Done. Next:
  1. Restart Claude Code (MCP tools surface on restart).
  2. In any project, ask: "QA the login flow" or "verify <X> works in the browser".
     The qa-run skill will, on first run, ask for local-dev login creds (optional) and how to
     verify the DB — via a connected MCP (e.g. Supabase) or psql with a read-only DB URL you
     provide (local/dev). It remembers your choices per project, then runs the manual-qa agent.

Requirements: Node.js (for npx) and Claude Code. All web QA runs in a real browser via the
Playwright MCP; if its tools aren't loaded in a session, the agent falls back to the Orca
browser CLI (optional). The browser, API, design and native playbooks ship inside the qa-run
skill (skills/qa-run/references/); the agent reads one when it picks that mode or platform.

Native QA (optional): in T3 Code nothing more is needed — its device tools (device_list /
device_open / device_screenshot) drive iOS Simulators and Android Emulators on any device host,
and you watch the device live in the Device panel.
Outside T3 Code: Android through the Orca emulator CLI (`orca emulator devices|attach|tap|type|
gesture|button|ax|install|launch`). iOS (macOS) prefers the same Orca CLI when `orca` is on PATH,
otherwise uses the Xcode MCP
(xcrun mcpbridge) registered above — enable Xcode > Settings > Intelligence > "Allow external
agents to use Xcode tools" once, keep Xcode open with your project when testing, and grant
your terminal Accessibility permission (System Settings > Privacy & Security) so System Events
taps work.

Device lease: `simlease status ios|android` says who holds the Simulator or Emulator; native QA
takes and releases its lease, so agents in T3, Orca and bots take turns.

Then ask: "test the native app" / "check it in the simulator" / "check it on Android".
DONE
