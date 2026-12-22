# ai-tools

Small, optional tools for Claude Code, Codex and other coding clients. Keep the project's commands and invariants in its own instructions. Let the client handle planning, delegation, permissions and compaction. Bring in project history only when it can answer a specific question.

## Local setup

Run from the root of a trusted checkout on macOS or Linux with Git and Python 3.11 or newer. Preview the paths first.

```sh
python3 -IB bin/install-local.py
python3 -IB bin/install-local.py --apply
python3 -IB bin/install-local.py --check
```

This creates a private snapshot under `~/.local/ai-tools/releases`. Skills, Claude roles and the CLI link through `~/.local/ai-tools/current`. Start a new client session after installing. Run the same commands to update after reviewing a change. Removing a temporary worktree leaves the installed snapshot usable.

- Six [skills](skills) go into `~/.agents/skills` and `~/.claude/skills`.
- Three [roles](roles) go into `~/.claude/agents` and `~/.codex/agents`. Codex gets regular TOML files generated from the same role text. The client chooses the model and effort.
- [ai-knowledge](bin/knowledge.py) goes into `~/.local/bin`. It only does a lookup when called. Add that directory to your PATH if needed.

For custom profiles, set absolute `CLAUDE_CONFIG_DIR` and `CODEX_HOME` paths consistently for preview, install, check and removal. Codex skills in `~/.agents`, the current snapshot and the CLI are shared by the OS user. If several profiles already link to the same skills and agents directories, install once through the owning profile. The installer refuses to write through linked directories.

Installation leaves client settings, trust, global prompts, hooks, MCP registrations and existing memories alone. It does not create access to a model or a hosted chat product. Other clients can use the Markdown files, the CLI or the project MCP server below.

## What to use

| Need | Tool |
| --- | --- |
| Decide between designs or plan a migration | [architect](skills/architect/SKILL.md) |
| Verify a running web, mobile or API flow | [qa-run](skills/qa-run/SKILL.md) |
| Check a diff or PR without posting | [review-prs](skills/review-prs/SKILL.md) |
| Draft a ticket, then file it when requested | [ticket](skills/ticket/SKILL.md) |
| Get a read-only briefing for one workspace | [morning](skills/morning/SKILL.md) |
| Continue a branch in another session or client | [handoff](skills/handoff/SKILL.md), explicitly invoked |

For routine work, edit and test directly. For a consequential change, a fresh reviewer can check assumptions. Use `reviewer`, `security-reviewer` or `manual-qa` when the client supports them. These are instructions for a role. Keep access controls in the client and enforce required checks in CI.

For a second opinion across providers, give both the same requirements and sanitized evidence. Ask each for a view independently. Exchange the strongest objection once, then use a reproducible test or the owner's decision to settle it. Keep private context within the authorized account.

## Project history and code maps

[Configure project knowledge](docs/knowledge.md) only for repositories that need it. A personal project gets one MemPalace wing. A work project can read the team's Caddie service. An unregistered checkout gets neither.

```sh
ai-knowledge status
ai-knowledge search 'why are retries capped'
ai-knowledge call caddie_graph_status
```

Use the published map only where configured. Check its commit against the current branch. Local symbols and tests settle what the current code does. Use an existing CodeGraph index when available. Create new indexes or run Graphify only when requested.

## Upgrading an older setup

If Codex lists a role but reports `agent type is currently not available` on launch, run the preview above. Codex 0.179.0 refuses to follow role file symlinks at launch. `--apply` converts the kit's own links to regular files. Each generated file has a checksum so updates stop if you edited it. Run the update for each separate Codex home.

The installer stops on conflicting files. With `--replace-kit /absolute/path/to/old/checkout` it may replace exact links to the old skills and roles. Preview with this flag, then repeat with `--apply`. Back up your existing instructions, settings and links first.

Check the old Claude lane rule, workflow, startup reminders, graph creation, automatic recall, transcript capture and agent memory separately. Remove only entries you recognize and keep unrelated hooks, shared profiles and account restrictions intact. Disable duplicate global memory servers after verifying your project bindings. Avoid running every component installer together.

To remove kit links and unmodified Codex roles, run `python3 -IB bin/install-local.py --uninstall`. This includes the shared CLI and Codex skill links. It preserves edited roles, replacement files, snapshots, project configuration and data. Remove any client references to the helper separately. Restore displaced legacy links from your backup if needed.

The earlier Claude-specific packages remain available individually. Their installers can change settings, add background hooks or replace files. Inspect them before use.

[Bootstrap](bootstrap/README.md) · [Team](team/README.md) · [QA](qa/README.md) · [Tickets](tickets/README.md) · [Morning](morning/README.md) · [Handoff](handoff/README.md) · [Agent memory](memory/README.md) · [Worktree graphs](worktree-graphs/README.md)

## Verification

Run `sh bin/check` with Python 3.11+, Git, jq, Bash and Node on PATH. The offline suite uses disposable homes and fixtures. With installed client CLIs, `python3 -IB tests/client-discovery.py` also checks Claude component format and Codex skill and role visibility in a clean home. Neither test runs a paid model turn. See [evaluation guidance](evals/README.md) for comparing task outcomes.
