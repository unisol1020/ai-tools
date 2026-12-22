import os
from pathlib import Path
import subprocess
import sys
import tempfile
import tomllib
import unittest


KIT = Path(__file__).resolve().parents[1]
SKILLS = {"architect", "handoff", "qa-run", "review-prs", "ticket", "morning"}
ROLES = {"manual-qa", "reviewer", "security-reviewer"}


class InstallTests(unittest.TestCase):
    def setUp(self):
        self.home = Path(self.enterContext(tempfile.TemporaryDirectory())).resolve() / "throwaway home"
        self.home.mkdir()

    def install(self, *args, success=True, **profile):
        result = subprocess.run([sys.executable, "-IB", KIT / "bin/install-local.py", *args],
                                env={"HOME": str(self.home), "PATH": "/usr/bin:/bin", **profile}, cwd=self.home,
                                text=True, capture_output=True, timeout=10)
        self.assertEqual(result.returncode == 0, success, result.stdout + result.stderr)
        return result

    def test_preview_install_and_repeat(self):
        self.install()
        self.assertEqual(list(self.home.iterdir()), [])
        self.install("--check", success=False)
        self.install("--apply")
        self.install("--check")
        before = {p: p.lstat().st_mtime_ns for p in self.home.rglob("*")}
        self.install("--apply")
        self.assertEqual(before, {p: p.lstat().st_mtime_ns for p in self.home.rglob("*")})
        for path in [".claude/skills", ".agents/skills"]:
            self.assertEqual({p.name for p in (self.home / path).iterdir()}, SKILLS)
            for name in SKILLS:
                file = self.home / path / name / "SKILL.md"
                self.assertTrue(file.resolve().is_relative_to(self.home))
                self.assertIn(f"name: {name}\n", file.read_text())
                self.assertEqual("disable-model-invocation: true" in file.read_text(),
                                 name == "handoff" and path.startswith(".claude"))
        self.assertIn("allow_implicit_invocation: false",
                      (self.home / ".agents/skills/handoff/agents/openai.yaml").read_text())
        self.assertTrue((self.home / ".agents/skills/qa-run/references/targets.md").is_file())
        for name in ROLES:
            role = tomllib.loads((self.home / f".codex/agents/{name}.toml").read_text())
            self.assertEqual(set(role), {"name", "description", "developer_instructions"})
            self.assertEqual(role["name"], name)
            source = (self.home / f".claude/agents/{name}.md").read_text()
            self.assertEqual(role["developer_instructions"], source.split("---\n", 2)[2].strip())
        self.assertTrue(os.access(self.home / ".local/bin/ai-knowledge", os.X_OK))
        self.assertFalse((self.home / ".claude/settings.json").exists())
        self.assertFalse((self.home / ".codex/config.toml").exists())
        self.assertFalse((self.home / ".claude/rules").exists())

    def test_unrelated_user_files_stop_every_change(self):
        file = self.home / ".codex/agents/reviewer.toml"
        file.parent.mkdir(parents=True)
        file.write_text("custom")
        self.install("--apply", "--replace-kit", KIT, success=False)
        self.assertFalse((self.home / ".local/ai-tools").exists())
        self.assertFalse((self.home / ".agents").exists())
        self.assertEqual(file.read_text(), "custom")

    def test_custom_profiles_are_used_consistently(self):
        self.install("--apply", CLAUDE_CONFIG_DIR="../outside", success=False)
        alt = {"CLAUDE_CONFIG_DIR": str(self.home / ".claude-alt"), "CODEX_HOME": str(self.home / ".codex-alt")}
        self.install("--apply", **alt)
        self.install("--check", **alt)
        self.install("--check", success=False)
        self.assertTrue((self.home / ".claude-alt/skills/ticket/SKILL.md").is_file())
        self.assertTrue((self.home / ".codex-alt/agents/reviewer.toml").is_file())
        self.assertFalse((self.home / ".claude").exists())
        self.assertFalse((self.home / ".codex").exists())
        self.install("--uninstall", **alt)
        self.assertFalse((self.home / ".claude-alt/skills/ticket").is_symlink())

    def test_linked_directory_is_refused(self):
        dest = self.home / "outside"
        dest.mkdir()
        (self.home / ".claude").symlink_to(dest)
        self.install("--apply", success=False)
        self.assertFalse(any(dest.iterdir()))

    def test_only_exact_legacy_links_can_change(self):
        link = self.home / ".claude/skills/architect"
        link.parent.mkdir(parents=True)
        link.symlink_to(KIT / "team/skills/architect")
        self.install("--apply", success=False)
        self.install("--apply", "--replace-kit", self.home, success=False)
        self.install("--apply", "--replace-kit", KIT)
        self.assertTrue(link.resolve().is_relative_to(self.home))
        self.assertFalse((self.home / ".claude/workflows").exists())

    def test_drifted_snapshot_blocks_repair(self):
        self.install("--apply")
        file = self.home / ".claude/skills/ticket/SKILL.md"
        file.write_text("local customization")
        self.install("--check", success=False)
        self.install("--apply", success=False)
        self.assertEqual(file.read_text(), "local customization")

    def test_injected_skill_material_is_not_reused(self):
        self.install("--apply")
        (self.home / ".claude/skills/ticket/extra.md").write_text("unreviewed")
        self.install("--check", success=False)
        self.install("--apply", success=False)

    def test_uninstall_preserves_custom_replacements_and_config(self):
        self.install("--apply")
        replaced = self.home / ".claude/agents/reviewer.md"
        replaced.unlink()
        replaced.write_text("custom")
        config = self.home / ".local/ai-tools/projects.json"
        config.write_text("{}")
        self.install("--uninstall")
        self.install("--uninstall")
        self.assertEqual(replaced.read_text(), "custom")
        self.assertEqual(config.read_text(), "{}")
        self.assertFalse((self.home / ".local/bin/ai-knowledge").is_symlink())
        self.assertFalse((self.home / ".agents/skills/architect").is_symlink())


if __name__ == "__main__":
    unittest.main()
