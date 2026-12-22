"""Optional offline checks with the installed client binaries in a disposable home."""

import json
from pathlib import Path
import re
import select
import shutil
import subprocess
import sys
import tempfile


KIT = Path(__file__).resolve().parents[1]


def request(server, method, params, identifier=None):
    message = dict(method=method, params=params)
    if identifier is not None:
        message["id"] = identifier
    server.stdin.write(json.dumps(message).encode() + b"\n")
    if identifier is None:
        return
    while select.select([server.stdout], [], [], 12)[0]:
        response = json.loads(server.stdout.readline())
        if response.get("id") == identifier:
            if "error" in response:
                raise RuntimeError(response["error"])
            return response["result"]
    raise TimeoutError(method)


def codex_checks(codex, home, root, env):
    with subprocess.Popen([codex, "app-server"], cwd=root, env=env, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, bufsize=0) as server:
        try:
            request(server, "initialize", {"clientInfo": {"name": "offline", "version": "1"}}, 1)
            request(server, "initialized", {})
            result = request(server, "skills/list", {"cwds": [str(root)], "forceReload": True}, 2)
            skills = result["data"][0]
            assert not skills["errors"], skills["errors"]
            current = (home / ".local/ai-tools/current").resolve()
            found = {item["name"] for item in skills["skills"] if item["enabled"] and
                     Path(item["path"]).resolve().is_relative_to(current)}
            assert found == {p.parent.name for p in (KIT / "skills").glob("*/SKILL.md")}, found
            print("Codex discovered", sorted(found))
        finally:
            server.terminate()
    (root / "AGENTS.md").write_text("Example project instructions.")
    result = subprocess.run([codex, "debug", "prompt-input", "Local discovery probe"], cwd=root,
                            env=env, text=True, capture_output=True, timeout=20, check=True)
    prompt = result.stdout
    assert "Example project instructions." in prompt
    for role in (KIT / "roles").glob("*.md"):
        installed = home / ".codex/agents" / role.with_suffix(".toml").name
        assert installed.is_file() and not installed.is_symlink(), installed
        description = role.read_text().split("description: ", 1)[1].splitlines()[0]
        assert description in prompt, role.name
    offered = set(re.findall(r"[-] ([\w-]+): \(file: [^)]*/SKILL\.md\)", prompt))
    assert found & offered == found - {"handoff"}, offered
    print("Codex offered three regular role files and kept handoff explicit. No agents launched.")


def main():
    with tempfile.TemporaryDirectory() as tmp:
        home = Path(tmp).resolve() / "home"
        root = Path(tmp).resolve() / "project"
        home.mkdir()
        root.mkdir()
        env = dict(HOME=str(home), TMPDIR=tmp, PATH="/usr/bin:/bin", CODEX_HOME=str(home / ".codex"),
                   CLAUDE_CONFIG_DIR=str(home / ".claude"), CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC="1",
                   HTTPS_PROXY="http://127.0.0.1:1", HTTP_PROXY="http://127.0.0.1:1")
        subprocess.run(["git", "init", "-q"], cwd=root, env=env, check=True)
        subprocess.run([sys.executable, "-IB", KIT / "bin/install-local.py", "--apply"],
                       cwd=root, env=env, check=True)
        codex = shutil.which("codex")
        claude = shutil.which("claude")
        if not (codex or claude):
            raise SystemExit("Install at least one client for this optional check.")
        if codex:
            codex_checks(codex, home, root, env)
        else:
            print("SKIP Codex CLI unavailable")
        if claude:
            components = Path(tmp) / "probe/.claude"
            for name in ("skills", "agents"):
                shutil.copytree(home / ".claude" / name, components / name)
            subprocess.run([claude, "plugin", "validate", "--strict", components],
                           cwd=root, env=env, timeout=20, check=True)
            print("Claude validation is a format check only.")
        else:
            print("SKIP Claude CLI unavailable")


if __name__ == "__main__":
    main()
