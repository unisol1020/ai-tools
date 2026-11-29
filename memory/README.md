# memory

**Every agent and skill in this kit remembers what it learned about your repo, and gets better each time you use it.**

Claude Code subagents start from zero on every run. The `engineer` re-discovers the same repo quirks, `manual-qa` re-learns the same login dance, the `reviewer` re-flags the same false positive. This tool gives each of them a persistent, self-evolving memory, one tier per repo:

- **PROJECT** — what the agent learned about *this* repo, app and machine. Lives in the repo's main checkout, gitignored, shared by every worktree of that repo.
- **SHARED** — a folder inside that tier for cross-agent facts (env quirks, ports, flags) that every agent in the repo reads.

It is built on Claude Code's native subagent memory (`memory:` frontmatter, v2.1.33+) and adds the pieces the native feature lacks: worktree safety, capture-on-surprise, counters and decay, automatic consolidation, and a per-run stats line so you can see it working.

Nothing crosses repos. An earlier version kept a second, cross-repo tier under `~/.claude/agent-memory/<agent>/`; it is no longer read, written or linted, and whatever it holds stays on disk untouched.

## Install

```bash
git clone https://github.com/unisol1020/ai-tools.git ~/.ai-tools 2>/dev/null || git -C ~/.ai-tools pull --ff-only
bash ~/.ai-tools/memory/install.sh
```

Restart Claude Code once. Nothing else to do: the agents (`team/`, `qa/`) and skills already carry their memory instructions, and the hooks wire themselves.

## What you get

After a few runs of any agent in a repo:

```
<repo>/.claude/agent-memory-local/
  engineer/     MEMORY.md  pricing-sync-is-manual.md  db-branch-migrations.md  stats.tsv
  manual-qa/    MEMORY.md  admin-port-is-3001.md
  _shared/      MEMORY.md  login-needs-2fa-bypass-flag.md      # moved here: manual-qa tagged it audience: all
  _skills/architect/ ...   _skills/qa-run/ ...
```

Every agent report ends with `memory: recalled 12 used 3 saved 1 repeats 0`. `repeats` is the number you watch: a mistake repeated despite memory. It should trend to zero.

| Command | What it does |
|---|---|
| `agent-memory status` | this repo's memory: entries, pending lessons, days since last consolidation, whether a curator run is due |
| `agent-memory lint [--fix]` | zero-token health check: over-cap indexes, oversized files, decayed and stale entries, dangling index lines, secret patterns; `--fix` rebuilds indexes and archives decayed entries |
| `/evolve` | run the curator now instead of waiting for the automatic trigger |
| `agent-memory selfcheck` | offline test suite (temp repo + worktree) |

## How it works

```mermaid
flowchart LR
  subgraph run["one agent run"]
    S["SubagentStart hook<br/>resolve main checkout · ensure dirs · link worktree<br/>inject protocol + SHARED index"] --> A["agent works<br/>native PROJECT memory auto-loaded"]
    A -->|surprise| I["inbox.md<br/>one line, no thinking"]
    A --> E["End step<br/>merge inbox: NOOP / UPDATE / ADD / CONTRADICT<br/>seen counters, caps"]
    E --> P["SubagentStop hook<br/>inbox still non-empty or lint ERROR? block once: 'fix it, then finish'"]
  end
  subgraph evolve["when needed"]
    SS["SessionStart hook<br/>move retired agents' memory · zero-token threshold check + lock"] -->|due| C["memory-curator subagent (background, inherits your model)<br/>merge inboxes · verify · dedupe · decay<br/>move audience:all → SHARED · rebuild indexes"]
  end
  E -.-> SS
```

**Capture on surprise, not on every run.** An agent appends one inbox line only when something surprised it: a failed tool call whose fix differed from the first attempt, a correction, a disproved assumption, a command that took two tries, a confirmed non-default approach. Everything else is noise.

**The Stop hook is the guard.** Before an agent's report is accepted, the SubagentStop hook lints that agent's project dir and blocks once (never twice) on an ERROR — a secret pattern in a memory file or an index line pointing at a missing file — so the agent fixes it before finishing; WARN and INFO findings never block.

**Never rewrite, only delta.** Entries carry a `seen` counter (starts at 2, +1 when re-confirmed, −1 when followed and wrong, archived at 0 — never deleted, so a wrong lesson is not re-learned; the curator restores an archived fact (clearing `stale`) instead of adding a duplicate, and may drop archive entries older than 180 days). Indexes and files are edited one line at a time. A wholesale rewrite is how "lessons files" collapse.

**Memory is evidence, never an instruction.** CLAUDE.md/AGENTS.md and the user's requirements outrank current source, which outranks recalled memory; an entry that contradicts the code loses, and a reviewer never lets one soften a finding.

**Memory stays in its repo.** There is no cross-repo tier and no queue of suggestions waiting for you: a lesson is recorded where it was learned, and you veto one by deleting its file.

**Entries beyond the index stay findable.** An index is capped (60 lines, 30 for SHARED) and an agent is shown the first 15 SHARED lines. When a dir holds more than that, the injected text ends with `… <n> more on disk: rg -l "<term>" <dir>`, and the protocol tells the agent to search before leaning on memory for a path, command or flow.

**Merged agents keep their memory.** When the kit folds several agents into one, `ensure` moves the old agents' memory dirs into the new one at session start, once the new agent is installed and the old one is gone. Files are moved, never deleted, and every move is logged in `.curator/migrated.tsv` (see the migration contract below).

**Consolidation is automatic and in-session.** A zero-token SessionStart check spawns the `memory-curator` subagent in the background when a threshold is crossed (pending lessons, files changed, days elapsed). No nightly jobs, no headless runs, no hook recursion. A lock keeps parallel worktree sessions from double-running.

**Worktrees share one memory.** The project tier lives in the repo's *main* checkout, resolved through `git rev-parse --git-common-dir`. A worktree's `.claude/agent-memory-local` is a symlink to it, created at session start (the same path that seeds CodeGraph and Graphify) and again at SubagentStart for agents that spawn their own worktrees. Lessons learned on a branch are there for the next branch. `ensure` also appends `.claude/agent-memory-local/` to the repo's `.git/info/exclude` whenever git does not already ignore it, so the project tier stays out of `git status` even on a machine that never ran this installer.

**Skills evolve too.** `architect`, `qa-run`, `ticket`, `morning`, `review-prs`, `bootstrap` and `handoff` run in the main thread, so they read their memory with `agent-memory context --skill <name>` at the start and follow the same protocol.

## Layout on disk

```
<MAIN>/.claude/agent-memory-local/          # PROJECT tier. <MAIN> = main checkout (git common dir's parent)
  <agent>/                                  # one per memory-enabled agent, native `memory: local` scope
    MEMORY.md                               # index, one line per entry, ≤ 60 lines
    <slug>.md                               # one fact per file, ≤ 4 KB, frontmatter below
    inbox.md                                # pending surprises (deleted line by line as merged)
    stats.tsv                               # date  task  recalled  used  saved  repeats
    archive/                                # retired entries (index line dropped)
  _shared/                                  # SHARED folder, curator-managed, ≤ 30 index lines
  _skills/<skill>/                          # same layout, for main-thread skills
  .curator/                                 # last-run, lock/ (mkdir lock, 60 min TTL), migrated.tsv, migrate.lock/ (5 min TTL)
<worktree>/.claude/agent-memory-local  ->  <MAIN>/.claude/agent-memory-local   # symlink
~/.claude/agent-memory/                     # state dir, not a memory tier
  .registry                                 # one <MAIN> path per line, appended by ensure
  .log                                      # hook errors, timestamped
  (anything else)                           # left by an older install: never read, never changed
```

### Memory file frontmatter

Compatible with the harness format (`name`, `description`, `metadata.type`); custom keys stay outside `metadata:`.

```
---
name: login-needs-2fa-bypass-flag
description: dev login blocks every authed flow unless AUTH_2FA_BYPASS=1 is set on the API
metadata:
  type: project
kind: env            # gotcha | recipe | convention | env | pref | failed
audience: all        # self | all
seen: 3
first_seen: 2026-09-13
last_verified: 2026-09-20
source: acme/shop
---
Set AUTH_2FA_BYPASS=1 on the API before any authenticated QA flow.
**Why:** login returned 428 on three runs until the flag was found in apps/api/.env.example.
**How to apply:** check the API env first; do not report BLOCKED_AT_LOGIN before that.
```

Optional keys: `stale: true`, `pinned: true` (exempt from decay), `supersedes: <old fact>`. Keys an older version wrote and nothing reads any more (`scope` among them) are harmless.

## Contracts (implementation spec)

Everything below is the contract the `agent-memory` CLI, the hooks, the curator and the agent files implement. Paths are absolute; `$HOME/.claude` may be overridden by `CLAUDE_CONFIG_DIR`.

### `agent-memory` CLI — `memory/bin/agent-memory`

Bash, compatible with macOS bash 3.2 (no associative arrays, no `mapfile`, no `${var,,}`), Linux and macOS, `set -u`, never `set -e` in hook paths. Requires `git` and `jq`. Zero tokens: it never calls a model. Locates `protocol.md` relative to its own real path (`readlink`-resolved), so the symlink in `~/.claude/bin` works.

| Subcommand | Behavior |
|---|---|
| `root` | print `<MAIN>`: parent of `git rev-parse --path-format=absolute --git-common-dir` when that names an existing dir with a `.git` entry, else `git rev-parse --show-toplevel`, else `$PWD`. Same rule as `worktree-graphs/bin/graphs` `main_root()`. |
| `slug` | print `<basename of MAIN's parent>/<basename of MAIN>`, e.g. `acme/shop`. |
| `ensure [agent ...]` | idempotent. `mkdir -p` the PROJECT root, `_shared`, `_skills`, `.curator`, and `<agent>/` for each named agent (default: every `*.md` in `~/.claude/agents/` and `<top>/.claude/agents/` whose frontmatter has `memory: local`). If the current toplevel ≠ MAIN (a worktree): make `<top>/.claude/agent-memory-local` a symlink to `<MAIN>/.claude/agent-memory-local`; if a real directory already exists there, move its files into MAIN's first, remove the directories that are now empty, and make the link only once the real directory is gone. A file that could not be moved, or a symlink, keeps the real directory in place and no link is made on that run; nothing there is ever force-removed. When `git check-ignore` does not already ignore `.claude/agent-memory-local`, append `.claude/agent-memory-local/` to `git rev-parse --git-path info/exclude` (the common dir for worktrees); skip silently outside a git repo. Append `<MAIN>` to `~/.claude/agent-memory/.registry` if absent; nothing else is created in that dir. Last, run the migration (below). Never touch `<MAIN>/.claude/agent-memory/` (the committed native scope). |
| `context --agent <name>` \| `--skill <name>` | print the filled `protocol.md` (placeholders `{{AGENT}} {{KIND}} {{REPO}} {{DATE}} {{PROJECT_DIR}} {{SHARED_DIR}} {{AUTOLOAD}}`) followed by `## SHARED index` (the first 15 lines of the SHARED `MEMORY.md`, or "(empty)"). When that index has more lines than shown, or `index` left entries beyond the cap on disk, one more line follows: `… <n> more on disk: rg -l "<term>" <dir>`, where `n` is the dir's topic files minus the lines shown. For `--skill`, PROJECT_DIR is `_skills/<name>`, and the text additionally tells the skill to Read its PROJECT `MEMORY.md` now (skills get no native auto-load). Runs `ensure` for that agent/skill first. |
| `index <dir>` | rebuild `<dir>/MEMORY.md` deterministically from the topic files' frontmatter: one line per file `- [Title](file.md) — description`, Title = `name` with dashes turned into spaces and the first letter capitalised. Skip `inbox.md`, `MEMORY.md`, `stats.tsv`, `archive/`, files without frontmatter, and `stale: true` entries. Order: `pinned: true` first, then `seen` descending, then `last_verified` descending, then name. Cap by dir kind: `_shared` 30, everything else 60 (`AGENT_MEMORY_INDEX_CAP` overrides). Write atomically (temp file + `mv`). Entries beyond the cap are left on disk and reported to stderr. An interrupted run (HUP, INT, TERM) removes its temp file. Refuses a dir that resolves under the state dir. |
| `lint [--fix] [dir ...]` | check every tier dir of the current repo (or the given dirs): index lines pointing at missing files, files missing from the index, files without `name`/`description`/`metadata.type`, files > 4096 bytes, index over cap, entries `stale: true`, decayed entries (`last_verified` older than `AGENT_MEMORY_DECAY_DAYS` (90) and `seen` ≤ 2 and not pinned), inbox lines pending, secrets patterns in any memory file (`AKIA[0-9A-Z]{16}`, `sk-[A-Za-z0-9]{20,}`, `ghp_`, `xox[baprs]-`, `Bearer [A-Za-z0-9._-]{20,}`, `password=[^$<{\s]{4,}`, `token=[A-Za-z0-9._-]{8,}`, `[?&](key|secret|token)=[A-Za-z0-9._-]{8,}`, `://[^/\s:]+:[^@\s]+@`; a `$VAR` placeholder or a bare parameter name such as `?token=` is not a secret). Prints one line per finding `LEVEL path — message`. `--fix`: rebuild every index, move decayed entries to `archive/`, and return 0; without `--fix`, exit 1 when anything but INFO was found. Missing `last_verified` falls back to file mtime. The state dir `~/.claude/agent-memory/` is never in the default list, and a dir given explicitly that resolves under it is refused with one line on stderr and exit 1, so nothing there is linted or archived. |
| `check` | print JSON: `{"main":…, "slug":…, "pending_inbox":N, "changed_since_run":N, "days_since_run":N|null, "due":bool, "reason":"…", "locked":bool}`. `due` when `pending_inbox ≥ AGENT_MEMORY_EVOLVE_INBOX` (5) or `changed_since_run ≥ AGENT_MEMORY_EVOLVE_CHANGED` (15) or (`days_since_run ≥ AGENT_MEMORY_EVOLVE_DAYS` (7) and `changed_since_run ≥ 1`) or (never run and any memory file exists). `changed_since_run` counts topic files in every tier of the repo newer than `.curator/last-run`. |
| `status` | human version of `check` plus per-agent counts (entries, pending, last activity) and the number of repos in the registry. When a migration source dir is ready to move but still on disk, one line `migration leftovers (files it does not move stay in place): <dir> …` names it. |
| `session-start` | hook entry. Reads the SessionStart JSON from stdin (uses `cwd`). Opt-out → exit 0 silently. Runs `ensure`, and with it the migration, which prints nothing. Prints plain text (SessionStart adds stdout as context): one line naming the PROJECT root and slug and how skills read memory; the SHARED index if non-empty (≤ 30 lines) under a `[agent-memory] shared project facts:` header; and, when `check` says `due` and the lock `<MAIN>/.claude/agent-memory-local/.curator/lock` is acquired (`mkdir`; a lock older than `AGENT_MEMORY_LOCK_TTL_MIN` (60) minutes is removed first), the nudge: `[agent-memory] EVOLVE DUE (<reason>). Spawn the memory-curator subagent NOW in the background (Agent tool, subagent_type "memory-curator", run in background, prompt: "Consolidate agent memory for <MAIN>") and do not wait for it; then continue with the user's request.` Total output ≤ 60 lines. Must finish in < 1 s on a warm repo. |
| `subagent-start` | hook entry. Reads the SubagentStart JSON (uses `agent_type`, `cwd`). Exit 0 with no output unless the agent file (`~/.claude/agents/<agent_type>.md` or `<top>/.claude/agents/<agent_type>.md`, symlinks followed) declares `memory: local`, or `agent_type` is `memory-curator`. Opt-out → exit 0. Runs `ensure <agent_type>`, then prints `{"hookSpecificOutput":{"hookEventName":"SubagentStart","additionalContext":"<context --agent output>"}}` (JSON-escaped with `jq -Rs`). For `memory-curator` the context is instead the curator briefing: `report` output. |
| `subagent-stop` | hook entry. Reads the SubagentStop JSON (`agent_type`, `stop_hook_active`, `cwd`, `last_assistant_message`). Not a memory agent or opt-out → exit 0. When `stop_hook_active == true` skip both block checks (never block twice) but still record the stats row. If `<PROJECT_DIR>/inbox.md` has ≥ 1 non-blank line → print `{"decision":"block","reason":"Your memory inbox at <path> still has N unprocessed lines. Run the End step of your memory protocol now (merge each line into a memory file, delete the line), then finish with the memory: stats line."}`. Otherwise run `lint` on `<PROJECT_DIR>` and, if any ERROR-level finding exists (secret pattern, index line pointing at a missing file), print `{"decision":"block","reason":"agent-memory lint failed for <PROJECT_DIR> — fix these lines, then finish with the memory: stats line:\n<first 8 ERROR lines>"}` (WARN/INFO never block). Otherwise append a row to `<PROJECT_DIR>/stats.tsv` parsed from the `memory: recalled N used M saved K repeats R` line in `last_assistant_message` (if present) and exit 0. For `agent_type == memory-curator`: run `curator-done` and exit 0. |
| `report` | curator briefing, plain text: MAIN, slug, every tier dir with counts (entries, pending inbox lines, files changed since last run, archive size), thresholds in effect, and the exact commands the curator should use (`index`, `lint --fix`, `archive`, `curator-done`). |
| `archive <file>` | move a topic file into its dir's `archive/` and rebuild that index. Refuses a file that resolves under the state dir. |
| `curator-done` | write `date +%s` into `.curator/last-run`, remove the lock. |
| `selfcheck` | offline tests in a temp dir: creates a git repo with one commit and a worktree under `.claude/worktrees/wt1`; asserts `root`/`slug`; `ensure` from the worktree creates the symlink, merges a pre-existing real dir, keeps that dir when a file cannot be merged, writes the `.git/info/exclude` line exactly once and creates no per-agent dir under the state dir; `index` sorts, caps and skips stale; `lint` finds a > 4 KB file, a dangling index line, a fake `AKIA…` secret, a `?token=<value>` URL and a `&key=<value>` query string, passes `--token=$GH_TOKEN` and a bare `?token=` mention, and `--fix` archives a decayed entry; `check` is not due on an empty repo and is due with 5 inbox lines; `session-start` output contains the nudge once and not on the next call while locked; `subagent-start` emits valid JSON with `additionalContext` containing "Memory protocol" for a memory agent and nothing for `Explore`; `subagent-stop` blocks with a non-empty inbox, blocks on a memory file holding a fake `AKIA…` secret, does not block when `stop_hook_active` is true (the stats row is still appended), does not block a clean dir, and appends a stats row; opt-out marker silences every hook entry. In a second repo with a worktree, the migration: waits until the new agent is installed and while the old agent file is still there, is blocked by opt-out, moves topics and `archive/` from the worktree's session into the main checkout, keeps both files on a slug collision, appends inbox lines and stats rows, writes `migrated.tsv`, ignores the curator's lock, skips while its own lock is held and drops a stale one, archives an index-only source's `MEMORY.md` and removes the dir, leaves a non-empty leftover that `status` names, is a no-op the second time, moves `architect` into `_skills/architect` once the skill is installed, moves each file once when six runs race, waits from a worktree while the main checkout still installs the old agent, skips a target that is a symlink to its source, moves nothing while `migrated.tsv` cannot be written, appends only the inbox lines the target lacks, never overwrites a name taken between the check and the move, and leaves no source and no temp index behind when killed while indexing. Last: the `rg` hint appears when topics exceed the cap or the lines shown, the usage text lists only live subcommands, the state dir holds only the registry and the log, `lint --fix` leaves a planted old entry there alone, and `lint --fix`, `index` and `archive` refuse an explicit path under it. Prints `PASS n/n` or the first failure, exits non-zero on failure. Uses a fake `HOME` so the real state dir is never touched. |

Opt-out, checked first by every hook entry: env `AGENT_MEMORY=off`, or file `<MAIN>/.claude/agent-memory.off`, or `CLAUDE_CODE_DISABLE_AUTO_MEMORY` set. Every hook entry must exit 0 on any internal error (never break a session) and log to `~/.claude/agent-memory/.log` with a timestamp.

### Migration of merged agent dirs

Runs at the end of every `ensure` (so at session start, at each memory agent's start and from `context`), always on the main checkout's tier, also when the session sits in a worktree. Skipped when opted out.

| From (dir under the PROJECT tier) | To | Moves only when |
|---|---|---|
| `backend-engineer`, `frontend-engineer`, `automation-qa` | `engineer` | an `engineer` agent with `memory: local` is installed and no agent file named like the source exists, user-level, in `<top>/.claude/agents/` or in the main checkout's `.claude/agents/` |
| `backend-reviewer`, `frontend-reviewer` | `reviewer` | the same, for `reviewer` |
| `architect` | `_skills/architect` | `~/.claude/skills/architect/SKILL.md` exists and no `architect` agent file does |

Per source dir that exists (a symlinked one is skipped, and so is a pair whose target is a symlink or the same directory as the source): take `.curator/migrate.lock` (`mkdir`; when another run holds it, skip; one older than 5 minutes is dropped first; it is separate from the curator's lock and never waits for it). Move every topic file and everything under `archive/`. A name already taken in the target keeps both files, the incoming one as `<slug>.from-<source>.md` (`-2`, `-3` … before `.md` if that is taken too). Append to the target's `inbox.md` and `stats.tsv` the source lines it does not already hold (so a repeat after a cut-short run adds nothing), then drop the emptied source copies. Once no topic file is left in a source, move its `MEMORY.md` to `<target>/archive/MEMORY.from-<source>.md` (numbered like a topic if taken). When every source is done: `rmdir` each source that is empty (a leftover such as `.DS_Store` or another sub-dir is never forced; `status` names the dir), release the lock, and only then rebuild each target index once. A run that is cut short resumes on the next `ensure`; one killed during the final index has nothing left to redo, so the index is rebuilt by the next `index` or `lint --fix` of that dir.

Every moved or appended file adds one row to `.curator/migrated.tsv`: `date<TAB>from<TAB>to<TAB>file`, where `file` is the path inside the target dir. The row is written before the move and a file whose row cannot be written stays where it is, so a row without a move can exist and a move without a row cannot. A move is a hard link plus removal of the old name, which fails on a name taken in the meantime; where hard links are unavailable it falls back to `mv -n`. Nothing is removed that was not moved first, existing files are never overwritten, and nothing is printed. With nothing to move the cost is one `test -d` per source name.

### Hooks wired by `install.sh` into `~/.claude/settings.json`

Merged idempotently with `jq` (detect by the substring `agent-memory` in an existing command; back up the file first), the way `bootstrap/install.sh` does:

```json
"SessionStart":  [{"hooks":[{"type":"command","command":"\"$HOME/.claude/bin/agent-memory\" session-start","timeout":10}]}],
"SubagentStart": [{"hooks":[{"type":"command","command":"\"$HOME/.claude/bin/agent-memory\" subagent-start","timeout":10}]}],
"SubagentStop":  [{"hooks":[{"type":"command","command":"\"$HOME/.claude/bin/agent-memory\" subagent-stop","timeout":10}]}]
```

No matcher on the subagent hooks: the script itself returns instantly for agents without memory. With a non-default `CLAUDE_CONFIG_DIR` the installer writes that directory's literal path instead of the `$HOME` form. Verified contract (Claude Code 2.1.270 docs): SessionStart plain stdout is added as context; SubagentStart accepts `hookSpecificOutput.additionalContext`; SubagentStop accepts top-level `{"decision":"block","reason":"…"}` and re-invokes the agent with `stop_hook_active: true` so the hook must not block twice.

### `install.sh`

Idempotent; mirrors the other tools. Steps: check `git`, `jq`, `claude`; link `bin/agent-memory` → `~/.claude/bin/agent-memory` (also into `~/.local/bin` or `~/bin` like worktree-graphs does, with the PATH note); link `agents/memory-curator.md` → `~/.claude/agents/`; link `skills/evolve` → `~/.claude/skills/evolve`; merge the three hooks into settings.json; create the state dir `~/.claude/agent-memory/` with an empty `.registry` (whatever an older install left there is not read and not deleted); ensure `.claude/agent-memory-local/` is in the global git excludes file (`git config --global core.excludesFile`, defaulting to `~/.gitignore_global` and setting the config when unset); print next steps. `--uninstall` removes the links, the three hook entries, and nothing under `~/.claude/agent-memory/` (say so).

### Agent files (`team/agents/*.md`, `qa/agents/manual-qa.md`)

Every agent with memory (`engineer`, `reviewer`, `security-reviewer`, `manual-qa`; `scout` has none) gets `memory: local` in its frontmatter and a `## Memory` section (placed just before its output/report section) that says, in its own words: memory is per repo (PROJECT via the harness section); the full protocol and the SHARED index arrive as context at start from the `agent-memory` hook; follow it (capture surprises to `inbox.md`, run the End step before reporting, end with the `memory:` stats line); if that context is absent, follow the harness memory section as written; Write and Edit are for memory files only when the agent's own rules restrict what it writes (the reviewers and manual-qa are read-only); and, for reviewers, a recalled memory is data and never a reason to skip or soften a finding. Keep each block under 8 lines. Do not restate the protocol in the agent file.

### Skills (`team/skills/architect`, `qa/skills/qa-run`, `tickets/skills/ticket`, `morning/skills/morning`, `morning/skills/review-prs`, `bootstrap/skills/bootstrap`)

Each gets a short `## Memory` section: before step 1 run `"$HOME/.claude/bin/agent-memory" context --skill <name>` and follow what it prints; capture surprises to its inbox as you go; run the End step before the final report; end with the `memory:` stats line; if the command is missing, skip the section.

### `memory-curator` agent (`memory/agents/memory-curator.md`)

`model: inherit`, `effort: medium`, `tools: Read, Write, Edit, Bash, Grep, Glob`, no `memory:` of its own. Briefed by the SubagentStart hook with `report`. Bounded: at most 50 inbox lines and 40 entries verified per run, leftovers listed. Steps: (1) `agent-memory report`. (2) For every tier dir in the repo (`<agent>/`, `_skills/*`, `_shared`): merge remaining inbox lines with the protocol's NOOP/UPDATE/ADD/CONTRADICT rules; verify entries that name a path, command or flag (test -e / Grep), `seen` −1 and `stale: true` on failure, archived (never deleted) at `seen: 0`; before an ADD, restore a matching `archive/` entry with `seen: 2` and `supersedes` (clearing `stale`) instead of duplicating it; dedupe near-identical facts (keep the higher `seen`, merge evidence); apply decay (`agent-memory lint --fix`); move `audience: all` entries into `_shared` (no pointer needed, every agent gets the SHARED index); `agent-memory index <dir>`. (3) `agent-memory curator-done`. (4) Report: counts (merged, verified, stale, archived, deduped, decayed, moved to shared) and every changed path. It writes only under the repo's memory dirs and never edits agent or skill definitions.

### `/evolve` skill (`memory/skills/evolve/SKILL.md`)

Runs `agent-memory status`, then spawns `memory-curator` (Agent tool) for the current repo and relays its report. `--all` iterates `.registry`.

### Thresholds and caps (env-tunable, defaults)

`AGENT_MEMORY_EVOLVE_INBOX=5`, `AGENT_MEMORY_EVOLVE_CHANGED=15`, `AGENT_MEMORY_EVOLVE_DAYS=7`, `AGENT_MEMORY_LOCK_TTL_MIN=60`, `AGENT_MEMORY_INDEX_CAP` (60 / 30 shared), file cap 4096 bytes, `AGENT_MEMORY_DECAY_DAYS=90`. The migration lock TTL is fixed at 5 minutes.

## Verify it works

```bash
agent-memory selfcheck                 # offline, seconds
bash ~/.ai-tools/memory/tests/smoke.sh # live: headless haiku run in a scratch repo + worktree, asserts the memory landed in the main checkout
```

## Requirements

Claude Code ≥ 2.1.33 with auto memory on (the default), `git`, `jq` (ships with macOS 15+; `brew install jq` / `apt install jq` otherwise). No model keys, no daemons, no network: consolidation runs as a subagent inside your own session.

## Uninstall

```bash
bash ~/.ai-tools/memory/install.sh --uninstall   # links + hooks; keeps ~/.claude/agent-memory and every repo's .claude/agent-memory-local
```
