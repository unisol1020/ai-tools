#!/usr/bin/env python3
"""Install optional skills and review roles from a stable snapshot."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import tempfile


ROOT = Path(__file__).resolve().parents[1]
HOME = Path.home()
BASE = HOME / ".local/ai-tools"
CURRENT = BASE / "current"
SKILLS = {"architect": "team", "handoff": "handoff", "morning": "morning",
          "qa-run": "qa", "review-prs": "morning", "ticket": "tickets"}
ROLES = {"manual-qa": "qa", "reviewer": "team", "security-reviewer": "team"}


def role_toml(content):
    _, header, prompt = content.decode().split("---\n", 2)
    fields = dict(line.split(": ", 1) for line in header.splitlines())
    fields["developer_instructions"] = prompt.strip()
    return "".join(f"{key} = {json.dumps(value)}\n" for key, value in fields.items()).encode()


def files():
    for name in SKILLS:
        source = ROOT / "skills" / name
        if source.is_symlink() or not (source / "SKILL.md").is_file():
            raise SystemExit(f"Missing or linked skill {name}")
        for path in sorted(source.rglob("*")):
            if path.is_file() and path.suffix in {".md", ".yaml"}:
                if path.resolve() != path:
                    raise SystemExit(f"Unexpected linked skill file {path}")
                yield path.relative_to(ROOT), path.read_bytes()
    handoff = (ROOT / "skills/handoff/SKILL.md").read_bytes()
    yield Path("claude/handoff/SKILL.md"), handoff.replace(b"---\n", b"---\ndisable-model-invocation: true\n", 1)
    for name in ROLES:
        role = (ROOT / "roles" / (name + ".md")).read_bytes()
        yield Path("roles") / (name + ".md"), role
        yield Path("codex") / (name + ".toml"), role_toml(role)
    yield Path("knowledge.py"), (ROOT / "bin/knowledge.py").read_bytes()


def profile(variable, default):
    path = Path(os.environ.get(variable) or HOME / default).expanduser()
    if not path.is_absolute() or ".." in path.parts:
        raise SystemExit(f"{variable} must be an absolute path")
    return path


def links():
    claude = profile("CLAUDE_CONFIG_DIR", ".claude")
    for name, old in SKILLS.items():
        yield HOME / ".agents/skills" / name, CURRENT / "skills" / name, None
        folder = "claude" if name == "handoff" else "skills"
        yield claude / "skills" / name, CURRENT / folder / name, Path(old) / "skills" / name
    for name, old in ROLES.items():
        yield claude / f"agents/{name}.md", CURRENT / f"roles/{name}.md", Path(old) / f"agents/{name}.md"
    yield HOME / ".local/bin/ai-knowledge", CURRENT / "knowledge.py", None


def codex_roles():
    directory = profile("CODEX_HOME", ".codex") / "agents"
    for name in ROLES:
        yield directory / f"{name}.toml"


def managed_role(path, body):
    digest = hashlib.sha256(body).hexdigest()
    return f"# Managed by ai-tools: {path.name} sha256={digest}\n".encode() + body


def owns_role(path):
    if path.is_symlink():
        return path.readlink() == CURRENT / "codex" / path.name
    if not path.is_file():
        return False
    try:
        content = path.read_bytes()
    except PermissionError:
        return False
    return content == managed_role(path, content.partition(b"\n")[2])


def preflight(path):
    for directory in path.parents:
        if directory == HOME:
            return
        if directory.is_symlink() or (directory.exists() and not directory.is_dir()):
            raise SystemExit(f"Unsafe installation directory {directory}")


def install_entry(path, target):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=path.parent) as tmp:
        pending = Path(tmp) / "entry"
        if isinstance(target, bytes):
            pending.write_bytes(target)
        else:
            pending.symlink_to(target)
        os.replace(pending, path)


def uninstall():
    pending = []
    for path, target, _ in links():
        preflight(path)
        if path.is_symlink() and path.readlink() == target:
            pending.append(path)
    for path in codex_roles():
        preflight(path)
        if owns_role(path):
            pending.append(path)
    for path in pending:
        path.unlink()
    print(f"Removed {len(pending)} kit entries. Kept snapshots and project configuration.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--apply", action="store_true")
    mode.add_argument("--check", action="store_true")
    mode.add_argument("--uninstall", action="store_true", help="Remove kit links and unmodified Codex roles")
    parser.add_argument("--replace-kit", type=Path, help="Allow replacing exact links to this old kit")
    args = parser.parse_args()
    if args.uninstall:
        uninstall()
        return
    prior = args.replace_kit.resolve(strict=True) if args.replace_kit else None
    payload = dict(files())
    digest = hashlib.sha256()
    for path, data in payload.items():
        digest.update(str(path).encode() + b"\0" + data + b"\0")
    release = BASE / "releases" / digest.hexdigest()[:16]
    preflight(release)
    if release.is_symlink():
        raise SystemExit(f"Linked release directory {release}")
    if release.exists():
        actual = {f.relative_to(release) for f in release.rglob("*") if f.is_symlink() or not f.is_dir()}
        if actual != payload.keys() or not os.access(release / "knowledge.py", os.X_OK):
            raise SystemExit(f"Modified snapshot {release}")
        for path, data in payload.items():
            dest = release / path
            if dest.resolve() != dest or not dest.is_file() or dest.read_bytes() != data:
                raise SystemExit(f"Modified snapshot {dest}")
    if CURRENT.is_symlink():
        if CURRENT.readlink().parent != release.parent:
            raise SystemExit(f"Unknown link {CURRENT}")
    elif CURRENT.exists():
        raise SystemExit(f"Conflict at {CURRENT}")
    pending = []
    for path, target, old in links():
        preflight(path)
        if path.is_symlink() and path.readlink() == target:
            continue
        if path.exists() or path.is_symlink():
            if not (prior and old and path.is_symlink() and path.readlink() == prior / old):
                raise SystemExit(f"Conflict at {path}")
        pending.append((path, target))
    # Codex discovers symlinks but refuses to follow them when launching a role.
    for path in codex_roles():
        preflight(path)
        content = managed_role(path, payload[Path("codex") / path.name])
        if path.is_symlink() or path.exists():
            if not owns_role(path):
                raise SystemExit(f"Conflict at {path}")
            if not path.is_symlink() and path.read_bytes() == content:
                continue
        pending.append((path, content))
    current = CURRENT.is_symlink() and CURRENT.readlink() == release and release.exists()
    print(f"Snapshot {release.name} ({'current' if current else 'new'}), {len(pending)} paths to update")
    if args.check:
        raise SystemExit(0 if current and not pending else 1)
    if not args.apply:
        for path, target in pending:
            print(f"  {path} (regular file)" if isinstance(target, bytes) else f"  {path} -> {target}")
        return
    if not release.exists():
        release.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=release.parent) as tmp:
            directory = Path(tmp) / "snapshot"
            for path, data in payload.items():
                dest = directory / path
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(data)
            (directory / "knowledge.py").chmod(0o700)
            directory.rename(release)
    if not current:
        install_entry(CURRENT, release)
    for path, target in pending:
        install_entry(path, target)


if __name__ == "__main__":
    os.umask(0o077)
    main()
