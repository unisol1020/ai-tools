#!/usr/bin/env bash
set -euo pipefail
umask 077
settings="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json"
python3 - "$settings" "$(dirname "${BASH_SOURCE[0]}")/mempalace-hook.sh" <<'PY'
from pathlib import Path
import json
import os
import shutil
import sys
import subprocess
import tempfile

path = Path(sys.argv[1])
if path.is_symlink():
    sys.exit("Refusing to replace linked settings")
before = path.read_bytes() if path.exists() else None
settings = json.loads(before if before is not None else b"{}")
hooks = settings.setdefault("hooks", {})
skill = '${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills/bootstrap'
hook = f'bash "{skill}/mempalace-hook.sh"'
wanted = {
    "SessionStart": (f'bash "{skill}/mempalace-session-start.sh"', 30),
    "Stop": (f"{hook} hook stop", 30),
    "SessionEnd": (f"{hook} hook session-end", 30),
    "PreCompact": (f"{hook} hook precompact", 30),
    "UserPromptSubmit": (f"{hook} recall", 10),
}
legacy = {
    "bash mempalace-session-start.sh",
    '[ -x "$HOME/.local/bin/mempalace" ] && "$HOME/.local/bin/mempalace" hook run --hook stop --harness claude-code || printf \'{}\\n\'',
}
owned = legacy | {cmd for cmd, _ in wanted.values()}
owned.update(cmd.replace(skill, "$HOME/.claude/skills/bootstrap") for cmd, _ in wanted.values())
for event in wanted:
    for group in hooks.get(event, []):
        for item in group.get("hooks", []):
            command = item.get("command", "")
            if "mempalace" in command.lower() and command not in owned:
                print("Custom MemPalace hooks detected. Leaving all settings unchanged.")
                sys.exit(0)
for event, (command, timeout) in wanted.items():
    kept = []
    for group in hooks.get(event, []):
        old = group.get("hooks", [])
        rest = [item for item in old if item.get("command") not in owned]
        if rest or not old:
            kept.append({**group, "hooks": rest})
    hooks[event] = kept + [{"hooks": [{"type": "command", "command": command, "timeout": timeout}]}]
if before and settings == json.loads(before):
    sys.exit(0)
path.parent.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory(dir=path.parent) as tmp:
    pending = Path(tmp) / "new"
    pending.write_text(json.dumps(settings, indent=2, ensure_ascii=False) + "\n")
    if (path.read_bytes() if path.exists() else None) != before:
        sys.exit("Settings changed while preparing hooks")
    if before is not None:
        with tempfile.NamedTemporaryFile(dir=path.parent, prefix=path.name + ".bak-", delete=False) as copy:
            copy.write(before)
        shutil.copymode(path, pending)
    os.replace(pending, path)
subprocess.run(["bash", sys.argv[2], "cap-mines"], stdin=subprocess.DEVNULL, check=True)
PY
