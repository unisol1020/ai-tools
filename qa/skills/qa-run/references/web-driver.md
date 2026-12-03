# Web driver: the Playwright MCP, a visible browser, the fallbacks

Read this when the user wants to watch the run, when the `mcp__playwright__*` tools are missing this run, or when the check needs more of the browser than the core loop.

## Which app is running you

The user runs T3 Code and Orca side by side, so the host picks the visible and fallback browser:

- **T3 Code:** `mcp__t3-code__*` tools are in your list (usually deferred).
- **Orca:** no T3 tools and `$ORCA_AGENT_SESSION_ID` is set.
- **Neither:** a plain terminal.

Neither the worktree path (an Orca chat can sit in a `~/.t3/worktrees` checkout) nor `command -v orca` tells you the host. The `orca` CLI can be on PATH everywhere, and outside Orca its browser tab opens in a window the user isn't watching.

## The Playwright MCP

- **Server:** `@playwright/mcp@latest --headless`, stdio, user scope, so its tools exist in every project. Register it with `claude mcp add -s user playwright -- npx @playwright/mcp@latest --headless` (the same command `qa/install.sh` runs; `claude mcp get playwright` tells you whether it is already registered).
- **Tools:** `mcp__playwright__browser_*`. They may be deferred: load the schemas with `ToolSearch` (e.g. `select:mcp__playwright__browser_navigate,mcp__playwright__browser_snapshot,mcp__playwright__browser_click,mcp__playwright__browser_type`). If they don't appear at all, the MCP was just added and surfaces after one restart of Claude Code.
- **First run** downloads Chromium once (~100MB), so expect a short delay on the first `browser_navigate`. Pre-install it with `npx playwright install chromium` when you need a browser in a hurry.

## The loop

`navigate → snapshot → act (by ref) → re-snapshot / assert`.

1. `browser_navigate { url }`: go to the page.
2. `browser_snapshot`: the accessibility tree; each interactive element has a **ref** (e.g. `textbox "Email" [ref=e5]`).
3. Act: `browser_click { ref, element }`, `browser_type { ref, element, text, submit? }`, `browser_fill_form { fields }`, `browser_select_option`, `browser_press_key`, `browser_hover`.
4. Wait on a real signal: `browser_wait_for { text | textGone | time }` (actions auto-wait; use this for navigations and async UI).
5. Assert: re-`browser_snapshot`, or `browser_evaluate { function }` for DOM/URL/values; `browser_console_messages` + `browser_network_requests` for errors and API calls.
6. Evidence: `browser_take_screenshot`; capture console and network output verbatim.

Selectors: target the app's existing **roles / labels / testIDs** rather than brittle CSS.

## Network, emulation, auth reuse, trace

- **Network control:** intercept, mock or abort requests to force error states, assert which requests fired, replay HAR.
- **Emulation:** `browser_resize` / device profiles for mobile breakpoints; geolocation, offline, locale, color-scheme.
- **Auth reuse:** sign in once, save `storageState` (cookies + localStorage), reuse it across runs. SPA tokens may live in localStorage, not cookies.
- **Trace:** produce a trace.zip as QA evidence (`npx playwright show-trace`); `npx playwright codegen <url>` records clicks into a script you can hand to whoever writes the permanent test.

## A visible browser when the user asks to watch

The Playwright MCP is registered with `--headless` on purpose: QA is faster that way and no window steals focus from whatever the user is doing. Keep that default.

But headless means the user sees nothing, and sometimes that is exactly what they want: *"so I can see"*, *"show me"*, *"open a real browser"*, *"I want to watch"*, *"where is the browser"*, *"let me see how you test"*. **Treat that as a hard requirement, not a preference.** Sending a screenshot afterwards is not the same thing, and "the MCP is headless, sorry" is not an acceptable answer.

You cannot make the already-running MCP headed: a stdio MCP server keeps the flags it booted with, and re-registering only affects the **next** session. So do not edit `~/.claude.json` mid-run and do not promise a restart will fix it. Instead:

0. **In Orca:** drive the Orca browser (`orca tab create --url <url>`, then the commands below). It opens inside the Orca window the user is already watching, so stop here. In T3 Code or a plain terminal, go on to step 1.
1. **Make sure a browser binary exists:** `npx playwright install chromium` (idempotent, a no-op once installed). A missing binary is the usual reason a headed run dies instantly.
2. **Drive the headed browser yourself from a throwaway script** in the scratchpad (never in the repo, never a committed test): `chromium.launch({ headless: false, slowMo: 250 })`, or `launchPersistentContext(userDataDir, { headless: false })` when the login session has to survive across several script runs. Resolve `playwright` from the project's `node_modules`; most repos already have it. `slowMo` matters: without it the run is over before the user's eyes track it. Log a line per step so the terminal narrates what the window is doing.
3. **Or use a real-browser MCP if one is connected**, e.g. MCPSafari drives the user's own Safari window. It needs its extension clicked once per session; if it answers "No extension connected", ask the user to click it instead of silently falling back.

Keep the MCP for everything unattended. Say which route you used. Never describe a run as visible when it was headless.

## The MCP tools are missing this run

MCP tools only surface after a session restart, so if you just registered the server and its tools still aren't in your list, keep driving a real browser by the next available route, in this order:

1. **In Orca: the Orca browser CLI**, a real browser with a full control surface (below). Skip it in T3 Code and in a plain terminal.
2. **The Playwright engine directly:** a throwaway node script in the scratchpad (never in the repo, never a committed test) that `require()`s `playwright` and captures console + `pageerror`, screenshots, `page.route()` for forced errors, viewports, and `storageState` for login.

Say in the report which route you used and that a restart will surface the MCP. Never downgrade to "I inspected the code instead".

## Orca browser CLI

`orca` drives a real browser from the shell with roughly the same surface as the Playwright MCP, so a missing MCP is never a reason to skip browser QA:

- **Open / navigate:** `orca tab create --url <url>`, `orca goto --url <url>`, `orca tab list|current|switch|close`, `orca back`, `orca forward`, `orca reload`
- **See:** `orca snapshot` (accessibility tree with element refs like `@e1`, the same navigate→snapshot→act→assert loop), `orca screenshot --format png`, `orca get --element @e1 --what text|value|url|title`, `orca is --element @e1 --what visible|enabled|checked`, `orca find --locator role|text|label --value <v>`
- **Act:** `orca click|dblclick|hover|focus|clear|check|uncheck --element @e1`, `orca fill --element @e1 --value <v>`, `orca type --input <text>`, `orca select --element @e1 --value <v>`, `orca keypress --key Enter`, `orca scroll --direction down --amount 400`, `orca drag --from @e1 --to @e2`, `orca upload --element @e1 --files <path>`
- **Force conditions:** `orca set offline --state on`, `orca set device --name "iPhone 12"`, `orca set headers --headers '{"k":"v"}'`, `orca set media --color-scheme dark`, `orca set credentials --user <u> --pass <p>`
- **Auth / state:** `orca storage local set --key <k> --value <v>` (and `local get|clear`, `session get|set|clear`), the clean way to seed a token when a suite has no password
- **Misc:** `orca eval --expression <js>`, `orca wait --timeout <ms>`, `orca dialog accept|dismiss`, `orca clipboard read|write`, `orca exec --command "..."` for anything not wrapped above

Profiles (`orca tab profile create|set|clone|list`) give isolated sessions: use them for a second concurrent user instead of clearing the first one's storage.
