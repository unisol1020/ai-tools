---
name: qa-run
description: Orchestrate a manual-QA pass (functional or design) on the running app in ANY project — a WEB app in a browser or a NATIVE app on an iOS Simulator or Android Emulator (T3 Code device tools in T3 Code, the Orca emulator in Orca, iOS via Xcode elsewhere). Detects whether the project is a single app or a monorepo, remembers a dev URL and login credentials PER APP, plus an optional read-only DB, asking only for what isn't saved yet. Then scopes the run to the app(s) being tested and invokes the manual-qa agent. Use when the user asks to "QA this", "verify the app works", "test the flow", "check if X works / looks right in the browser", "test the native app / in the simulator / on Android", or invokes /qa-run. Runs in the MAIN thread (it needs to ask the user questions); it sets up context, then delegates the click-through to the manual-qa subagent. Also supports an unattended task mode where a parent injects a per-task URL/port (or a T3 hostId + device id / Simulator UDID) + worktree and no questions are asked.
---

# qa-run — per-project QA orchestrator

You (the **main thread**) run this skill to QA a running app — **web** (browser) or **native** (iOS Simulator by default, Android Emulator in T3 Code or Orca). The manual-qa subagent cannot prompt the user, so YOU gather per-project setup here, persist it, then spawn `manual-qa` with the resolved context. Re-run any time — saved answers are skipped.

## Config file (per project, gitignored)

State lives in `<project-root>/.claude/qa.local.json`. URLs and credentials are **per app** (a monorepo has several); the DB is project-level.

```json
{
  "version": 1,
  "apps": [
    { "name": "web-a", "url": "http://localhost:3000",
      "credentials": { "status": "set", "loginUrl": "http://localhost:3000/login", "username": "...", "password": "..." } },
    { "name": "web-b", "url": "http://localhost:3001", "credentials": { "status": "declined" } },
    { "name": "mobile", "platform": "native", "credentials": { "status": "set", "username": "...", "password": "..." } }
  ],
  "db": { "status": "set|declined|no-mcp", "access": "mcp|psql", "tool": "mcp__<server>__<readonly_sql_tool> | psql", "url": "...", "env": "local|dev|prod" }
}
```

`status` is the memory: `set` = use it · `declined` = user said no, **never ask again** · `no-mcp` = no DB MCP connected. Missing entry/field = ask. A single-app project just has one entry in `apps`. `platform` defaults to `"web"`; `"native"` marks an app whose target is a device (iOS Simulator by default, Android Emulator in T3 Code or Orca), so it carries no `url` and the URL gate is skipped for it forever.

## Task mode (unattended — driven by the loop engine)

When a **parent orchestrator** invokes you for an unattended task run, it passes a resolved context and you **do not prompt the user**. The context: `{ taskId, worktree, app, url, dbUrl? }` where `url` is the task's **isolated app port** from the env manifest (e.g. `http://localhost:54123`), not the project's normal dev URL.

In task mode:
- **Use the passed `url`** as the target — skip the URL gate entirely (don't ask, don't probe the default port). A **native** task passes a device instead of a `url` — in T3 Code a `hostId` + device `id` (hand them to `manual-qa` and tell it to use `device_open`), outside T3 a Simulator UDID (`SIM_UDID`) + Xcode project/scheme; pass those straight through to `manual-qa` and run it in NATIVE platform mode. In T3 Code, if the parent passes only a UDID, resolve it with `device_list` to its `hostId` + `id` and pass those with the `device_open` instruction — never hand `manual-qa` a UDID to drive in T3.
- **Creds are per app, reused across tasks.** Read the app's `credentials` from the **main repo's** `.claude/qa.local.json` (`git rev-parse --git-common-dir` → the shared repo, since this file is gitignored and won't exist in a fresh worktree checkout); a `<worktree>/.claude/qa.local.json` overrides if present. `set` → log in with them; `declined`/missing → run unauthenticated and let manual-qa emit `BLOCKED_AT_LOGIN` if it hits a wall (the loop surfaces that to the user; you never invent creds).
- **DB:** if a `dbUrl` was passed, use it read-only for the cross-check; otherwise honor the project's `db` config. Don't ask.
- Then go straight to step 8 (invoke `manual-qa`) with that context, and step 11 (report the verdict back to the loop).

## Resolve-only mode (a planner needs the QA target before it asks for approval)

When the caller says `resolve only`, run steps 1-7 (config, gitignore safety, shape, scope, URL gate, credentials gate, DB gate), asking the user only for what isn't saved, then **stop**: no `manual-qa`, no report. Print the resolved context as JSON, one object per in-scope app:

```json
{ "app": "web-a", "platform": "web", "url": "http://localhost:3000", "mode": "functional", "dbStatus": "set" }
```

`platform` is `web`, `ios` or `android`; `mode` is `functional`, `design` or `api`; `dbStatus` is `set`, `declined`, `no-mcp` or `unset`. A native app in T3 Code carries `"hostId"` and `"deviceId"` in place of `"url"`. Never print a credential: they stay in `.claude/qa.local.json`, where `manual-qa` reads them. Infer `mode` as step 8 does. Outside T3 Code a native app carries no target. Print the `memory:` line after the JSON. The planner puts this object into `build.json` as a phase's `qa`.

The interactive steps below apply to **human-initiated** runs (someone asks you to QA something directly) and to resolve-only mode.

## Memory

Before step 1 (in task mode, before the jump to step 8) run `"${CLAUDE_CONFIG_DIR:-$HOME/.claude}/bin/agent-memory" context --skill qa-run` and follow what it prints — it carries this skill's memory protocol and the indexes to Read.
Capture surprises to the inbox it names as you go, run its End step before the final report, and end the report with the `memory:` stats line.
If the command is missing, skip this section.

## Steps

1. **Resolve project + config.** `root = $(git rev-parse --show-toplevel 2>/dev/null || pwd)`. Config = `$root/.claude/qa.local.json` (`Read` if present).

2. **Gitignore safety FIRST (before writing any secret).** Ensure `/.claude/qa.local.json` is in `$root/.gitignore`; append it if missing. This file holds local-dev credentials — never commit it. If you can't guarantee it's ignored, don't write creds; ask the user to use an env var instead.

3. **Detect project shape (only matters on first setup).** Monorepo if any of: root `package.json` has `workspaces`, or there's `pnpm-workspace.yaml` / `turbo.json` / `nx.json`, or multiple `apps/*/package.json`. Collect candidate apps from `apps/*` (and `packages/*` if they're runnable) and guess each dev URL from its `package.json` dev script (`--port`) or framework default. Otherwise it's a single app (name = repo dir).

4. **Scope this run.** Decide which app(s) this QA/design pass targets, and on which **platform**:
   - From the user's ask ("test **web-a** login", "check **web-b**") or from `git diff --name-only` (which `apps/*` changed).
   - If still ambiguous and there are multiple apps → **AskUserQuestion**: "Which app is in scope for this run?" (list detected apps + "all").
   - **Platform: web (default) or native.** Native if the user said "native" / "iOS" / "Android" / "simulator" / "emulator" / "the app on the phone", or the app's saved `platform` is `"native"`, or the change lives in native/React-Native/Expo/`ios/`/`android/` code that no browser can exercise. A booted device (`device_list` in T3 Code; `orca emulator devices --json` or `xcrun simctl list devices booted` outside it) is a strong native signal; a running dev server is a web signal. State the platform you picked, and for native whether it's iOS (default) or Android. First time an app resolves to native, save `"platform": "native"` on its entry.
   - **Native driver.** In T3 Code the device tools drive iOS and Android: call `device_list`, pick the single latest iPhone unless the user named a device (an Android Emulator for an Android run) and keep its `hostId` + `id` for step 8; `manual-qa` opens it, you don't. In Orca (no T3 tools, `$ORCA_AGENT_SESSION_ID` set) the Orca emulator drives iOS and Android. Elsewhere native is iOS only. The user runs both apps side by side: detect the host from those signals, never from the worktree path or `command -v orca`. The driver ladder, its setup and what to do when no driver works are in `references/native.md`.

5. **URL gate (per in-scope WEB app), local first.** Skip it for a native app: its target is a device (an Expo app tested in a browser is a *web* run and does need a URL). For each web app in scope whose `url` isn't saved:
   - **Probe before asking.** The app's expected dev port(s) — its `package.json` dev script (`--port`), the framework default, or `3000 3001 8081 5173 4321 19006` — with `curl -sI` / `lsof -i -P | grep LISTEN`. A local server already serving the app → use it, save it, skip the prompt.
   - Nothing local running → **AskUserQuestion**: "What URL should I use for **<app>**?", pre-filled with the detected port. On a monorepo first run, offer to capture URLs for **all** detected apps at once. Write each into `apps[].url`. If the server is down, ask whether to start it (background it, wait for the port).
   - **A non-local URL (preview, dev, staging, prod) is a last resort and the user's risk.** Warn once before using it: QA drives a real browser against a live, possibly shared environment, so it can submit forms, trigger writes, send emails and hit real services. Proceed only on explicit confirmation, then save the URL as given. Don't refuse it.

6. **Credentials gate (per in-scope app).** For each in-scope app:
   - `credentials.status: "set"` → use them.
   - `"declined"` → proceed without login (authenticated flows can't be exercised).
   - missing → **AskUserQuestion**: "manual-qa can log into **<app>** to verify authenticated flows. Provide credentials?" → **Provide** (then ask `loginUrl | username | password`, write `status:set`) / **Decline (don't ask again for this app)** (write `status:declined`). Push for local-dev creds; if the app's URL is non-localhost, the same "all risk on the user" warning from the URL gate covers the creds you're about to use against that live environment.

7. **DB gate (project-level).** If `db.status` is set/declined → honor it. Otherwise detect a DB MCP (`claude mcp list` → match, case-insensitive, `db|database|postgres|supabase|sql|dbhub|mysql|mongo|sqlite|mariadb|cockroach|neon|planetscale|prisma`):
   - **MCP found (e.g. Supabase)** → **AskUserQuestion** "Use **<server>** to read this project's DB during QA? Provide a read-only DB URL." → Provide (write `status:set`, `access:"mcp"`, `tool`, `url`) / Decline (`status:declined`, never ask again).
   - **No MCP found** → **AskUserQuestion** "No DB MCP connected. How should I verify DB writes?" with options:
     - **Install a DB MCP** (Supabase, Postgres, etc.) → point the user at the install, skip the DB step this run, leave `db` unset (or write `no-mcp`) so it re-asks once the MCP is connected.
     - **Use `psql` with a DB URL I provide** → ask for the URL, write `status:set`, `access:"psql"`, `tool:"psql"`, `url`. All queries run read-only via `psql "<url>" -c "…"`.
     - **Decline (don't ask again)** → `status:declined`.
   - **The DB URL must be a local or dev database.** Say this explicitly when asking. If the user hands over a **production** URL, warn once that QA will read prod and that they're accepting the risk; proceed only on explicit confirmation, record `env:"prod"`, and never run anything but read-only queries.

8. **Invoke `manual-qa`** (Agent tool), once per in-scope app, with a self-contained prompt that passes the resolved context: the **app**; the **platform** (web, iOS or Android, and why you picked it); the **host** (T3 Code, Orca or a plain terminal); the **mode** (functional, design or API, inferred from the ask); the app's **url** (web) or, for native **in T3 Code**, the `hostId` + device `id` from step 4 with the instruction to use `device_open` — never write ssh/simctl/adb steps for the device into the brief; for native, whichever you know of its bundle/package id, the Metro port of a running dev build, and (outside T3) the Xcode project/workspace + scheme and booted simulator UDID/name; whether a **login** is saved (`status:set` → tell it to read the credentials from `.claude/qa.local.json` and log in through the UI first; the prompt itself never carries them); for design, the Figma link found in the conversation or a request to the user for a Figma link / screenshot; and whether DB verification is available. Pass no effort: the agent declares its own (`high`).

9. **Handle a login or device block.** If manual-qa returns `BLOCKED_AT_LOGIN: <what>` (needed auth, none provided), **ping the user**: "manual-qa is blocked at login for **<app>** — provide credentials now? (saved to this project)". Yes → collect, store `status:set`, re-invoke. No → report what was/wasn't verifiable. If it reports a device error or that it stopped the native part (e.g. `DEVICE_IN_USE`), quote the error to the user verbatim; re-invoke only if the user explicitly authorises taking the device or driving it over ssh, and quote that authorisation in the brief. Never `device_close` another session's device.

10. **DB cross-check** (only if `db.status:"set"`): after manual-qa confirms a UI write, run the configured read-only SQL — via the DB MCP (`access:"mcp"`) or `psql "<url>" -c "…"` (`access:"psql"`) — to confirm the row changed; fold into the report. Read-only — never mutate. If `env:"prod"`, double down: SELECT only.

11. **Report.** Relay manual-qa's `Driver:` line verbatim with its verdict (PASS/FAIL/PARTIAL) + findings/differences + anything unverified, plus the DB confirmation if run, and relay manual-qa's `memory:` stats line verbatim — it is the run's memory evidence, separate from this skill's own line. A PASS whose `Driver:` line is missing, or shows zero UI actions (web or native) or zero HTTP calls (API mode), is not a pass: report it as unverified. For multiple in-scope apps, one section per app.

## Rules

- **Never commit credentials.** Gitignore the config before writing; never paste passwords into chat/reports (redact).
- **Target URL: localhost by default, non-localhost at the user's own risk.** Default to and prefer a local URL. Any non-localhost target (staging/preview/prod) is allowed only after an explicit one-time warning that QA will exercise a live, possibly shared environment and **all risk is on the user**, plus their confirmation. Don't refuse it.
- **DB URL: local/dev by default.** Push the user toward a local or dev DB. A prod URL is allowed only after an explicit risk warning + confirmation (record `env:"prod"`), and even then queries stay strictly read-only.
- **Respect saved choices forever** — `declined` / `no-mcp` are standing per-app/per-project decisions; don't re-ask. The user changes their mind by editing `.claude/qa.local.json`.
- **Ask only for what's missing.** Saved URL → don't re-ask. New app in scope with no saved URL/creds → ask just for that app.
- **You ask; the agent acts.** All AskUserQuestion prompts happen here in the main thread.
- A project may ship its own `.claude/agents/manual-qa.md` to override the global agent — that's expected.
