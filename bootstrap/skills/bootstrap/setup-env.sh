#!/usr/bin/env bash
set -uo pipefail
have() { command -v "$1" >/dev/null 2>&1; }
note() { printf '  %s\n' "$*"; }

echo "Setting up the ai-tools stack (installs only what's missing) ..."

if have jq; then note "✓ jq already installed"
elif have brew; then note "installing jq…"; brew install jq >/dev/null 2>&1 && note "✓ jq"
elif have apt-get; then sudo apt-get install -y jq >/dev/null 2>&1 && note "✓ jq"
else note "✗ jq missing — the optional bootstrap reminder needs it"; fi

if have rg; then note "✓ ripgrep already installed"
elif have brew; then note "installing ripgrep…"; brew install ripgrep >/dev/null && note "✓ ripgrep"
elif have apt-get; then sudo apt-get install -y ripgrep >/dev/null 2>&1 && note "✓ ripgrep"
elif have cargo; then cargo install ripgrep --locked >/dev/null 2>&1 && note "✓ ripgrep"
else note "✗ ripgrep missing — install Homebrew or your distro's ripgrep package"; fi

if have ast-grep || have sg; then note "✓ ast-grep already installed"
else
  note "installing ast-grep…"
  if   have brew;  then brew install ast-grep >/dev/null 2>&1
  elif have npm;   then npm i -g @ast-grep/cli >/dev/null 2>&1
  elif have cargo; then cargo install ast-grep --locked >/dev/null 2>&1
  fi
  { have ast-grep || have sg; } && note "✓ ast-grep installed" \
    || note "✗ ast-grep missing — brew install ast-grep (or npm i -g @ast-grep/cli)"
fi

if have codegraph; then note "✓ codegraph already installed ($(codegraph --version 2>/dev/null))"
else
  note "installing @colbymchenry/codegraph…"
  if   have volta; then volta install @colbymchenry/codegraph >/dev/null 2>&1
  elif have npm;   then npm  i -g     @colbymchenry/codegraph >/dev/null 2>&1
  else note "✗ codegraph needs node/npm (or volta) — install Node first"; fi
  have codegraph && note "✓ codegraph installed" || note "✗ codegraph install failed — run: npm i -g @colbymchenry/codegraph"
fi

if have graphify; then note "✓ graphify already installed ($(graphify --version 2>/dev/null))"
else
  note "installing graphifyy (Python)…"
  if   have uv;   then uv tool install graphifyy >/dev/null 2>&1
  elif have pipx; then pipx install graphifyy >/dev/null 2>&1
  elif have brew; then brew install uv >/dev/null 2>&1 && uv tool install graphifyy >/dev/null 2>&1
  else note "✗ graphify needs uv or pipx (Python 3.10+) — 'brew install uv', then re-run"; fi
  have graphify && note "✓ graphify installed" \
    || note "… graphify not on PATH — add ~/.local/bin (try 'uv tool update-shell'), reopen shell, re-run"
fi

if have mempalace; then
  note "✓ mempalace $(mempalace --version 2>/dev/null | awk '{print $NF}')"
else
  if have uv; then uv tool install mempalace >/dev/null 2>&1
  elif have pipx; then pipx install mempalace >/dev/null 2>&1
  elif have brew; then brew install uv >/dev/null 2>&1 && uv tool install mempalace >/dev/null 2>&1
  else note "✗ mempalace needs uv or pipx (Python 3.10+) — 'brew install uv', then re-run"; fi
  have mempalace && note "✓ mempalace installed" \
    || note "… mempalace not on PATH — add ~/.local/bin (try 'uv tool update-shell'), reopen shell, re-run"
fi
echo
echo "Toolchain status:"
for t in jq rg ast-grep codegraph graphify mempalace; do
  if have "$t" || { [ "$t" = ast-grep ] && have sg; }; then note "✓ $t"; else note "✗ $t — MISSING, the agents will fall back to reading files (slower + more tokens)"; fi
done
echo "Setup leaves plugins, hooks, indexes and MCP registration to the client owner."
