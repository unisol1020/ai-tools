# Optional Claude Code bootstrap

Use the [portable installer](../README.md) for shared skills and roles. This component is for people who also want an explicit Claude Code `/bootstrap` command.

## Install

```sh
bash bootstrap/install.sh
```

This links the skill into `$CLAUDE_CONFIG_DIR/skills` or `~/.claude/skills`. Keep the checkout in place. The command stops if the destination belongs to another installation. Restart Claude Code and run `/bootstrap` only in projects you intend to set up.

Two optional flags change what the installer does.

- `--nudge` adds a startup reminder for unfamiliar projects and backs up the previous settings if they change. It requires jq. Completed project paths are recorded in `~/.claude/.bootstrapped-projects`. The reminder never starts setup.
- `--with-deps` runs [setup-env.sh](skills/bootstrap/setup-env.sh). It can install system packages and global CLI tools including jq, ripgrep, ast-grep, CodeGraph, Graphify and MemPalace. Inspect it before using it. It leaves client plugin activation, MCP registration, indexing and memory capture to you.

Without flags, the installer writes no client settings and adds no hooks. Reinstalling does not remove existing hooks. To remove the skill, unlink only the link to this checkout. If you enabled the reminder, remove just its command from the SessionStart hook and verify the link target before unlinking the reminder script. Keep unrelated commands in the same group.

## Code maps

Use CodeGraph in an already indexed checkout. Indexing new projects and setting up Graphify or Git hooks are separate operations. If a team maintains a published map, check the source branch and commit before using it to explain the current checkout. Leave hosted indexing and publishing to the team.

## Project history

Start with [project knowledge](../docs/knowledge.md). Use short searches when history matters. Never route a team repository through a personal store. Provider-native memory settings are separate.

The following legacy tools are outside the normal install.

| Tool under `skills/bootstrap/` | Effect |
| --- | --- |
| `mempalace-wire-hooks.sh` | Installs Claude hooks for startup, recall and capture. It skips settings with recognized custom MemPalace wrappers and backs up changes. It may set the local embedding thread limit if unset. |
| `mempalace-rules.sh` | Writes a marked project history section to the Claude user instructions. |
| `mempalace-migrate.sh` | Exports old claude-mem records and can mine them. It does not configure capture. |
| `mempalace-hook.sh reorg` | Reorganizes existing drawers using historical directory names. It can change or drop data. |

The hooks require both the legacy wiring step and an explicit `"capture": true` on a registered personal project. Omitting that flag leaves automatic capture and recall off. They skip ambiguous, excluded and team directories. Capture also skips transcripts with missing project evidence, malformed lines or conflicting working directories. A working directory cannot prove which files or services an agent accessed. Leave automatic capture off for sessions that may contain private or mixed data.

Migration and reorganization predate the project bindings. Never assume they separate accounts or distinguish same-named repositories. Review exports offline, back up the store and test on a copy before importing anything. The migration options `--fresh`, `--remove-claude-mem`, `--purge-claude-mem` and `--with-cloud` can move a database, stop a worker, delete data or enable third-party cloud storage. None is needed for the portable setup.
