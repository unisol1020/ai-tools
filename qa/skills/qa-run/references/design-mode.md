# DESIGN mode: "does it look right" (capture → compare to reference)

## Step 1: get the design reference

1. **Look for a Figma link** in the prompt/context you were given (a `figma.com/file|design|proto/...` URL). If present, use that frame as the reference: if a Figma image tool is available to you (e.g. a connected Figma MCP `get_screenshot`/`get_design_context`), fetch the frame image; otherwise ask for the rendered frame.
2. **No Figma link?** Stop and request it: ask the parent/user to share **a Figma link or a screenshot** of the target design, and **which screen/component** to check. Don't guess the intended design.

## Step 2: capture the running UI (Playwright MCP first)

Try in order; fall through to the next only if the tool isn't available to you:

1. **Playwright MCP** (default): `browser_navigate {url}` → set the viewport to the design frame's width (`browser_resize`) for a fair comparison → `browser_take_screenshot { fullPage }`. Headless Chromium, so not real-Safari pixels; fine for layout/spacing/Figma-frame comparison.
2. **Orca browser CLI, in Orca only** (host check in `web-driver.md`; elsewhere a Playwright engine script, same file): `orca tab create --url <url>` → `orca wait` → `orca screenshot --format png` (commands in `web-driver.md`). Use `orca set device --name "…"` to match a mobile design frame.
3. **Claude Desktop internal browser:** if you're running inside Claude Desktop and a built-in browser/navigate+screenshot tool is exposed to you, use it.
4. **Chrome connection (Claude for Chrome):** if a Chrome-extension browser tool that can open a tab and screenshot is available to you, use it.
5. **None available** → report to the user: *"To verify design I need a way to capture the running UI: the **Playwright MCP** (preferred), the **Orca** browser CLI, or a **Claude Desktop** / **Chrome-connected** browser. If I just registered Playwright in Step 0, restart the session so its tools surface, then re-run. None is available right now, so I can't compare to the design."* Don't fake a result.

On the native platform the device screenshot is the capture; see `native.md`.

## Step 3: compare at the ≥90% / 1:1 bar

Compare your captured screenshot against the reference, region by region. The bar is **1-to-1: at least 90% match**. Check: layout and element position, spacing/padding/margins, sizing, colors, typography (font family/size/weight/line-height), border radius/shadows, icon/image fidelity, and any **missing or extra** elements or states.

- **≥90% and no significant deviations** (only anti-alias/sub-pixel noise) → **PASS**.
- **<90% or any notable difference** → **FAIL**: return to the user with the **specific differences**: for each, name the element, what's off (e.g. "CTA button padding ~8px vs 16px in design", "heading is #1A1A1A, design is #000", "card grid 2-col, design is 3-col"), and reference both images (your screenshot path + the design frame).
- For a hard number when both images share a viewport, you may run a Playwright pixel-diff; otherwise do the structured visual comparison above and be explicit it's a visual estimate.
