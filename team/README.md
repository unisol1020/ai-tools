# ai-team

Process in proportion to the task. One short rule picks a **lane** for every request, one skill plans in the main thread, and four agents build and review, in every local project.

| Lane | When | What happens | Stops for you |
|---|---|---|---|
| **Direct** | the change is clear, nothing to weigh, no risk surface | the main thread does it and runs the repo's checks | 0 |
| **Brief** | bounded, at most one real decision | one paragraph (what will be built, the assumptions), then `engineer` builds it with tests, `reviewer` reads the diff, `qa-run` checks it when it is user-facing | at most 1 (you veto by interrupting) |
| **Plan** | you ask for a plan, 2+ open decisions, or a risk surface | the `architect` skill plans, you approve one card, the `build-plan` workflow builds and returns evidence | 1 approval, plus 1 question round only when a question survives |

The lane follows risk and open decisions, not file count; unsure means the heavier lane. A risk surface (auth, input handling, secrets, money, uploads, redirects, webhooks, migrations, anything irreversible) forces Plan and adds `security-reviewer`.

## The crew

| Name | Kind | Role |
|---|---|---|
| `architect` | skill, main thread | Plans: gathers context, sends scouts, asks only what changes the build, writes phased plan files, shows one approval card, launches the build. |
| `engineer` | agent | Builds a change and its tests anywhere in the stack. |
| `reviewer` | agent, read-only | Reviews a diff, backend or frontend; cited findings by severity. |
| `security-reviewer` | agent, read-only | Security review, only on a risk surface. |
| `scout` | agent, read-only | Maps one surface of a change with `path:line` evidence for the architect. |
| `build-plan` | saved workflow | Runs a plan phase by phase: engineer, checks, review, one repair round, QA. |

`manual-qa` ships in [`qa/`](../qa/README.md). With [`memory/`](../memory/README.md) installed, `engineer`, `reviewer`, `security-reviewer` and the `architect` skill keep per-repo memory; `scout` is stateless.

## A Plan-lane run, step by step

1. **Scout.** The skill reads the governing `CLAUDE.md` files, the ticket and memory, then sends one `scout` per surface, in parallel.
2. **Questions, only if one survives.** A question is asked only when its answer changes the build and the repo, the ticket and memory cannot answer it. Everything else becomes a listed assumption. No surviving question means no question round.
3. **One approval card.** The plan is written as phase files plus `build.json`. One card states the agreed solution: *Start to build*, *Build safe phases* (non-risk phases only), *Hold* or *Reject*; typing a change amends the plan. When `orca bot list` has an unpaused building bot (Builder), *Hand to Builder* joins the same card and *Reject* moves to typing `reject: <why>` (the card holds 4 options). There is no separate "agreed" step.
4. **`build-plan`.** Per phase: `engineer` builds, then the phase's checks, `reviewer` and (on a risk phase) `security-reviewer` run together; one repair round; then `manual-qa` where the phase is user-facing. A blocker that survives the repair sends that phase back to the planner.
5. **Evidence.** What was built, each check's result, open findings and anything that needs your attention, written to `evidence.md` beside the plan.

Choosing a build option is the opt-in for that plan's workflow run; nothing else starts a workflow. You can also type `/build-plan <plan dir>`.

## Effort

Each piece sets its level in frontmatter: the `architect` skill `xhigh` (for the turn it is invoked in), `engineer`, `reviewer` and `security-reviewer` `high`, `scout` `medium`. The Brief lane passes `effort: "medium"` on its two agent calls; `build-plan` passes each phase's level. `CLAUDE_CODE_EFFORT_LEVEL` in the environment beats them all, so leave it unset.

## Install — just send this README to Claude Code

Paste this file (or its URL) into **Claude Code** and say *"install this"*.

> **🤖 Claude Code — if a user sent you this README, install the crew now. No setup questions. Steps:**
>
> 1. **Preflight.** Confirm `git` and the `claude` CLI are on PATH. If either is missing, stop and tell the user to install it first.
> 2. **Clone (idempotent):**
>    ```bash
>    git clone https://github.com/unisol1020/ai-tools.git ~/.ai-tools 2>/dev/null \
>      || git -C ~/.ai-tools pull --ff-only
>    ```
> 3. **Run the installer:**
>    ```bash
>    bash ~/.ai-tools/team/install.sh
>    ```
>    Relay everything it prints about `~/.claude/CLAUDE.md` word for word: a removed legacy block, a grill section to retire, an optional sentence. Never edit that file yourself.
> 4. **Install the toolchain** the agents search with before they read files:
>    ```bash
>    bash ~/.ai-tools/bootstrap/install.sh --with-deps
>    ```
> 5. **Verify:** `bash ~/.ai-tools/team/install.sh --check` prints only `OK` lines, and `ls -la ~/.claude/agents/` shows `engineer`, `reviewer`, `security-reviewer` and `scout` as symlinks into `~/.ai-tools/team`.
> 6. **Report back:** what was installed, anything the installer asked the user to do, and that Claude Code needs **one restart**. Mention that `qa/` adds `manual-qa` for the QA step.

Manual install: `bash ~/.ai-tools/team/install.sh`, then restart Claude Code.

### What gets installed

| Path under `~/.claude` | What |
|---|---|
| `agents/{engineer,reviewer,security-reviewer,scout}.md` | links |
| `skills/architect` | link |
| `workflows/build-plan.js` | link; adds the typed `/build-plan` |
| `rules/ai-tools.md` | the lane rule, loaded in every project; a **copy** by default |
| `bin/crew-cost`, and `~/.local/bin/crew-cost` (or `~/bin`) | links |

The installer never deletes a file of yours: a link at one of these paths is replaced, a real file is first moved to `~/.claude/.ai-tools/backup/<stamp>/`.

**Copy mode.** A symlinked rule file did not load in a T3 Code thread when this was tested, so the rule is copied. Links follow a `git pull`; a copy does not. After a pull:

```bash
bash ~/.ai-tools/team/install.sh --check   # OK, or DRIFT <path> and exit 1
bash ~/.ai-tools/team/install.sh           # refreshes a drifted copy
```

`AI_TOOLS_COPY` chooses what is copied: `"rules"` (the default), `"rules workflow"`, or `""` to link both.

## Upgrading from the old crew

Eight agents of the old crew are retired: `architect` as a subagent, `backend-engineer`, `frontend-engineer`, `automation-qa`, `backend-reviewer`, `frontend-reviewer`, `backend-investigator` and `frontend-investigator`. Re-running the installer:

- clears the links those agents leave in `~/.claude/agents/`. A real file of yours with one of those names is left alone.
- removes the old dispatch block from `~/.claude/CLAUDE.md` (the text between the `ai-tools:dispatch` markers) after writing `CLAUDE.md.bak-<stamp>`. Markers that do not pair up, or around more than 40 lines: nothing is changed.
- reports, but never edits, a hand-pasted `## Grill, don't poll` section. It contradicts the single approval card, so retire it:
  ```bash
  bash ~/.ai-tools/team/install.sh --retire-grill-block
  ```
  That removes exactly that section, with a backup. It refuses when the section does not mention `grill-with-ui`, is longer than 60 lines or holds an unclosed code fence; remove it by hand then.
- prints one optional sentence when your `CLAUDE.md` demands an explicit opt-in per task for workflows: "Approving a plan's build on the architect's approval card is that opt-in for the kit's build-plan workflow."

## See what the crew cost

Run `crew-cost` from the directory a session ran in: it reads that directory's newest transcript (the main thread plus every child) and prints token totals per agent type and per model. Counts only, no prices. `crew-cost <transcript.jsonl>` reads another session; `--json` is for scripts. A child nothing names lands in an `unknown` row; a truncated child transcript marks its row `partial`. Read-only.

## Outside T3 Code

In T3 Code the questions and the approval are native cards. Elsewhere the architect asks through [`grill-with-ui`](https://github.com/jasonku09/grill-with-ui) (browser cards) or [`grill-me`](https://github.com/mattpocock/skills) (terminal) when one is installed, else through a plain question. Both are optional and not bundled.

## Requirements

- [Claude Code](https://claude.com/claude-code) and `git`.
- Optional: the toolchain the agents search with before they read a file (`ripgrep`, `ast-grep`, CodeGraph, graphify, MemPalace). `team/install.sh` prints what is missing; `bash ~/.ai-tools/bootstrap/skills/bootstrap/setup-env.sh` installs it.
- No MCP is required. Every agent uses what is connected and skips the rest.

## Override per project

A project can ship its own `.claude/agents/<name>.md`; it takes precedence over the global agent of the same name.

## Uninstall

```bash
bash ~/.ai-tools/team/install.sh --uninstall
```

Removes the agent links (current and retired names), `skills/architect`, the rule and the workflow (a link, or a copy you have not edited), the `crew-cost` links and a legacy dispatch block. Leaves `manual-qa` alone; that belongs to `qa/`.
