# NATIVE platform: driving an iOS Simulator or Android Emulator (either mode)

Runs the same FUNCTIONAL charter / DESIGN comparison, but against a device instead of a browser. iOS is the default; Android needs T3 Code or Orca.

## Device lease (`simlease`)

T3 sessions, Orca worktrees and bots share the same Simulator or Emulator. When `command -v simlease` succeeds, take turns through it; when it is missing, skip this section.

- **Your ids:** `<id>` is your session or thread id (the task id in task mode); on the Orca rungs use your worktree id instead (`orca worktree current --json` → `result.worktree.id`), so your own Orca helper never counts against you. Pass `--owns <other-id>` to `status` and `acquire` for any other holder the status lists that is yours, such as your T3 `t3-…` agent-device session when you know it.
- **Before driving:** `simlease status <ios|android> --holder <id> --json` (add `--device <udid|serial>` when more than one is booted). `free` → go on. Any other verdict (`busy`, `abandoned`, `frozen`) with another holder → wait: re-check every 2 minutes for at most 20 minutes, then stop the native part and report it UNVERIFIED-busy with the holders and the reason from the status.
- **Exit 2, or `frozen` with no other holder:** stop the native part and report it UNVERIFIED, with simlease's message as the reason.
- **On start, before `device_open`, `<ad> open` or `orca emulator attach`:** `simlease acquire <platform> --holder <id> --json`. Exit 3 means someone else got it first: go back to waiting.
- **While driving:** `simlease heartbeat <platform> --holder <id>` at least every 5 minutes. A lease with no heartbeat for 10 minutes goes stale.
- **At the end, pass or fail:** `simlease release <platform> --holder <id>`, before `device_close` or `orca emulator kill`.
- **Never `free` or `notice` from a QA run.** Taking a device from another holder is for the caller that owns that policy, not for QA.

## Probe: which driver this session has

The host decides, and it is detected as in `web-driver.md` ("Which app is running you"), never from the worktree path:

- **In T3 Code** (`mcp__t3-code__device_*` in your tool list, usually deferred) → the **T3 device tools**, for iOS and Android alike. Nothing else to probe.
- **In Orca** (no T3 tools, `$ORCA_AGENT_SESSION_ID` set) → the **Orca emulator** (rung 2), for iOS and Android alike; the device shows in Orca's emulator pane. If it fails, iOS walks down rungs 3–5; Android has no other rung, so report it and test the web build.
- **Neither, Android** → unavailable: say so and test the web build.
- **Neither, iOS** → the fallback ladder below (prefer **Orca emulator**, else **Xcode MCP**). Probe in order:
  - **Orca:** `command -v orca` and `orca emulator --help` succeeds (or `orca emulator list --json` / `devices --json` returns devices).
  - **Xcode MCP:** `mcp__xcode__*` in your tool list, or `claude mcp get xcode` succeeds.
  - **No usable rung (2–5)** → register the Xcode MCP for future runs (`claude mcp add -s user --transport stdio xcode -- xcrun mcpbridge`) if missing, then test the WEB build this run and say in the report that native needs T3 Code, Orca (`orca` CLI with emulator control) or the Xcode MCP (surfaces after restart) plus one-time Xcode setup (see Prerequisites).

When the platform was inferred rather than asked for: a parent-passed `hostId` + device id is a native signal, and so is a booted device with the app installed (`device_list` in T3; `xcrun simctl list devices booted` or `orca emulator devices --json` with `state: booted` outside it); a running dev server is a web signal.

## Pick the driver: stop at the first rung that works

Try them in order and **say in the report which rung you used and, outside T3, why the ones above it failed**. A rung failing is information the user wants, not something to hide.

1. **T3 Code device tools (primary, whenever `mcp__t3-code__device_*` exist):** iOS Simulators and Android Emulators on every device host (local, or an SSH device host such as a remote Mac), shown live in the user's Device panel. In T3 this is the only UI driver: if it fails, report it and stop the native part (see the T3 path); never walk down to rungs 2–5.

**Fallback, only outside T3 Code (no `mcp__t3-code__device_*` tools), macOS; iOS only except rung 2 in Orca:**

2. **Orca emulator:** `command -v orca` and `orca emulator --help` works. Device-level control: list/attach/tap/type/gesture/button/ax. On iOS still use `xcrun simctl` (and the Xcode MCP) for **build / install / launch** (`xcrun simctl launch <UDID> <bundle-id>` / `install` / `openurl`). On Android (Orca only) Orca does it all: `orca emulator install <apk> --json`, `orca emulator launch <package> --json`, `orca emulator logcat --json`.
3. **Xcode DeviceInteraction session (Xcode 26+):** when Orca is missing or `orca emulator` errors. Apple's own bridge boots the device, builds, installs, runs, and synthesizes input, handing back a UI hierarchy with every action. Needs the Xcode MCP connected.
4. **`orca computer` (OS level):** when the Xcode bridge is unavailable or its tool ids don't resolve. The Simulator is just a macOS window, so computer-use can drive it: `get-app-state` returns an accessibility snapshot with element indices and you click those indices; no coordinate arithmetic.
5. **simctl + System Events (last resort):** screenshot, map device points to screen coordinates by hand, click via AppleScript. Brittle: breaks when the window moves, and needs Accessibility permission.

No usable rung outside T3 → register the Xcode MCP if it's missing, fall back to the WEB build this run, and say native was unverified. Never report a native PASS you drove no pixels for.

## Prerequisites (verify, don't assume)

**In T3 Code (rung 1)**
1. **A device:** the `hostId` + device id the parent passed (then skip `device_list`), else `device_list` → the single latest iPhone unless the user named a device (an Android Emulator for an Android run).
2. **The app installed**, and Metro up for a dev build; builds, installs and Metro may use `simctl` / `adb` / ssh or `<ad> install <app> <path>`.

**Outside T3 Code, shared**
1. **A booted simulator**: `orca emulator devices --json` (look for `state: "booted"`) or `xcrun simctl list devices booted`. Boot if needed: `orca emulator attach "<name>" --json` and/or `xcrun simctl boot "<name>"; open -a Simulator`.

**Outside T3 Code, Android (Orca, rung 2)**
1. **A booted emulator**: `orca emulator devices --json` (`backend: "android"`, `state: "booted"`); otherwise `orca emulator attach <avd> --json` boots the AVD. `adb` lives in the Android SDK (`$ANDROID_HOME/platform-tools`, on macOS `~/Library/Android/sdk/platform-tools`) and is often not on PATH.

**When using Orca (rung 2)**
2. Orca on PATH with emulator support (`orca emulator list --json` or `devices --json`). Attach the target device for the worktree if not already active, after `simlease acquire`: `orca emulator attach "<name-or-id>" --json`.

**When falling back to rung 3 (Xcode DeviceInteraction), or for builds**
3. **Xcode MCP registered**: `claude mcp get xcode` (else `claude mcp add -s user --transport stdio xcode -- xcrun mcpbridge`).
4. **Xcode running with the project open**; the bridge only works then. Check `mcp__xcode__XcodeListWorkspaces`; if no Xcode or no project: find the workspace (`**/*.xcworkspace` beats `*.xcodeproj`, skip node_modules/Pods) and `open -a Xcode <workspace>`, wait ~15s.
5. **"Allow external agents to use Xcode tools"** enabled in Xcode ▸ Settings ▸ Intelligence (one-time; if tools/list hangs, this is off: tell the user to enable it).
6. **Accessibility** for your terminal only if you must use System Events clicks (the Orca path does not need this for taps).

## Build / run the app

Prefer what's already running (the dev's metro/Expo session; don't kill it). Otherwise `mcp__xcode__BuildProject` + `mcp__xcode__GetBuildLog` for failures; RN/Expo apps may instead need the project's own run script. **In T3**: install with `simctl` / `adb install` or `<ad> install <app> <path>`, then launch and deep-link only through the agent-device command: `<ad> open <bundle-or-package-id> [--relaunch] [--metro-port <p>]`, `<ad> open <id> <deep-link-url>`. **Outside T3**: install/launch on the sim with `xcrun simctl install booted <.app>` / `xcrun simctl launch <UDID|booted> <bundle-id>`; deep links via `xcrun simctl openurl booted <url>`.

## See the screen → act → verify: **T3 Code device path** (rung 1, primary)

T3 Code hands every agent its own device rules at start ("T3 Code devices"): load the tools, `device_open`, every UI action through the `agent-device` command it returns, what `simctl` / `adb` / ssh stay fine for, what to do when a tool fails. Follow those. `<ad>` below is that command. This kit adds:

- **Open early**: the first use builds an XCTest runner (a couple of minutes, not a hang), so fire `device_open` right after `simlease acquire`, before you finish reading the charter.
- **Launch**: `<ad> apps` lists ids; `<ad> open <id> --relaunch` for a clean start, `--metro-port <p>` for a dev build, `<ad> open <id> <deep-link-url>` for a deep link.
- **See**: `<ad> snapshot -i` gives the accessibility tree with `@eN` refs; that snapshot is your hierarchy. Take one after every meaningful action; never chain blind taps.
- **Act**: `<ad> press @eN --settle`, `<ad> fill @eN "text" --settle`, `<ad> alert accept`, `<ad> settings appearance dark`. Refs beat coordinates.
- **Evidence**: `<ad> screenshot <scratchpad>/x.png --pixel-density 3` (iOS Simulator; omit the flag on Android); `<ad> record start --scope device <scratchpad>/run.mp4` … `<ad> record stop`.
- **Logs**: `xcrun simctl spawn <UDID|booted> log stream …` (iOS) or `adb logcat` (Android).
- **DESIGN mode**: the `<ad> screenshot` image IS the capture; compare at the ≥90% / 1:1 bar.
- **Still failing after following the error's advice once** (e.g. `DEVICE_IN_USE` by another session) → you are a subagent: report it to the parent and stop the native part, unless the brief quotes the user's explicit permission to take the device or drive it over ssh.
- **Close it**: `device_close` when the run ends, pass or fail (shut the device down only if asked), and stop any Metro/servers you started.

## See the screen → act → verify: **Orca emulator path** (rung 2, outside T3)

Coords are **normalized 0..1**. Prefer AX frames over guessing.

- **See**: `orca emulator ax --json` (retry on `ax_unavailable`; AX can warm up after launch). Also `xcrun simctl io booted screenshot <scratchpad>/sim.png` (Android: `adb exec-out screencap -p > <scratchpad>/emu.png`) → Read the image after every meaningful action; never chain blind taps.
- **Tap**: `orca emulator tap <x> <y> --json` (center of the AX `frame`: `x + width/2`, `y + height/2`).
- **Type**: focus the field (tap it), then `orca emulator type "text" --json` (US ASCII only).
- **Home / hardware**: `orca emulator button home --json` (also `side_button`, etc.).
- **Swipe / gesture**: `orca emulator gesture '[{"type":"begin","x":0.9,"y":0.4},{"type":"move","x":0.5,"y":0.4},{"type":"end","x":0.05,"y":0.4}]' --json`; each point needs `type` of `begin` | `move` | `end`.
- **Navigate**: prefer in-app controls + deep links; use home/gestures when the flow needs them.
- **Logs**: `xcrun simctl spawn booted log stream --predicate 'processImagePath CONTAINS "<AppName>"' --timeout 5s` (Android: `orca emulator logcat --json`).
- **DESIGN mode**: the simctl / adb (or Orca stream) screenshot IS the capture; compare at the ≥90% / 1:1 bar.
- **Close it**: `orca emulator kill --json` when the run ends, pass or fail. It leaves the device booted; a helper left running holds the device until Orca quits.

## See the screen → act → verify: **Xcode DeviceInteraction path** (rung 3)

Apple's bridge, Xcode 26+. Sessions are expensive to hold open: start one, reuse it, close it.

- **Start it early**: `mcp__xcode__DeviceInteractionStartWorkspaceSession` when you need to build/install the app, or `mcp__xcode__DeviceInteractionStartSession` when the app is already installed and you only need to drive it. Booting a device takes time and Apple says to fire this in parallel with other work; do it before you finish reading the charter. Keep the returned session key.
- **Install + run**: `mcp__xcode__DeviceInteractionInstallAndRun` with that key. Re-run it after any code change, device switch, or a disconnected debug session; otherwise you are testing a stale build and the logs go missing.
- **See and act in one call**: `mcp__xcode__DeviceInteractionSynthesize` with `interactionCommand` (`t <x> <y>` to tap; also swipe, type, hardware buttons, orientation). It returns a screenshot **and a UI hierarchy dump**. Apple's rule, and yours: **take positions from the most recent hierarchy, never from a screenshot alone.**
- **Logs**: `mcp__xcode__GetConsoleOutput`; filter at the source with `pattern` (regex), `oslogSeverity: ["error","fault"]` and `tailLimit`.
- **Close it**: `mcp__xcode__DeviceInteractionEndSession` when the run ends, pass or fail.
- Tool ids shift between Xcode releases. If one here doesn't resolve, `ToolSearch` for `xcode` and use what is actually registered; a renamed tool is not a broken bridge.

## See the screen → act → verify: **`orca computer` path** (rung 4)

The Simulator is a normal macOS window, so OS-level computer-use drives it when neither device-level path is available. Every command takes `--json`; add `--no-screenshot` when you don't need the image back.

- **Find it**: `orca computer list-apps --json`, then `orca computer list-windows --app Simulator --json`.
- **See**: `orca computer get-app-state --app Simulator --json`: a compact accessibility snapshot where every element carries an **element index**. That snapshot is your hierarchy; work from it, not from the picture.
- **Tap**: `orca computer click --app Simulator --element-index <n> --json`; no scaling maths, no window-frame arithmetic. Fall back to `--x <x> --y <y>` only for something the snapshot gives no index for.
- **Type**: `orca computer type-text --app Simulator --text "…" --json`; `paste-text` for long or non-ASCII strings; `set-value` for a settable field.
- **Keys, scroll, drag**: `press-key`, `hotkey`, `scroll`, `drag`, same `--app` targeting. `perform-secondary-action` for an advertised AX action (long-press equivalents).
- **First run on a machine**: `orca computer capabilities` says what the provider supports and `orca computer permissions` opens the setup. No permission → report that, don't fake a pass.

## See the screen → act → verify: **simctl / System Events path** (rung 5, last resort)

Only when rungs 2–4 are all unavailable; this is the brittle one:

- **See**: `xcrun simctl io booted screenshot <scratchpad>/sim.png` → Read the image. Snapshot after EVERY action.
- **Tap**: map device points to screen coordinates, then click via System Events:
  1. Device screen frame: the `group` child of the Simulator window whose aspect matches the device (e.g. `osascript`: position/size of groups of window 1 of process "Simulator"), e.g. pos {40,118} size {595,1294}.
  2. Scale = frameWidth ÷ device logical width (screenshot px ÷ 3 for @3x). Target pt (x,y) → click at `{frameX + x·scale, frameY + y·scale}`.
  3. `osascript -e 'tell application "Simulator" to activate' -e 'tell application "System Events" to tell process "Simulator" to click at {X, Y}'`.
- **Type**: focus the field (tap it), then System Events `keystroke "text"` into the frontmost Simulator; hardware keyboard must be connected (Simulator default).
- **Navigate**: back = the app's on-screen back button (tap it); system gestures are unreliable; prefer in-app controls and deep links.
- **Logs**: same `simctl spawn log stream` (prefer `GetConsoleOutput` from rung 3 when the bridge is up; it filters server-side); `mcp__xcode__XcodeRefreshCodeIssuesInFile` for build-time issues.
- **DESIGN mode on native**: the simctl screenshot IS the capture; compare it to the Figma frame at the same ≥90% / 1:1 bar.

## What Bash may touch outside T3 Code

`xcrun simctl` (screenshot/boot/install/launch/openurl/log), `adb` against the emulator (pull a screencap, install, logcat), `simlease` (status/acquire/heartbeat/release only), `open -a Xcode/Simulator`, `orca emulator …`, `orca computer …` against the Simulator window (rung 4), and (rung 5 only) `osascript` clicks/keystrokes into the **Simulator process only**. Never script any other app.

## Caveats

In T3, snapshots, screenshots and input fail until `<ad> open <id>` has run. Outside T3: Orca AX may 503 briefly after app launch; retry. An Xcode DeviceInteraction session left open costs money, so end it. System Events clicks depend on the Simulator window not moving and on Accessibility permission (no permission → report it, don't pretend). Work down the rungs in order: a snapshot ref beats an element index beats normalized coords beats hand-mapped screen coordinates, every time.
