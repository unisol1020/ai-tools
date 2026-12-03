# Pages the architect draws

Read this only when you are about to write a page. Every page starts as a copy of the skeleton `assets/page.html` (the skill gives the `cp` line) and is filled with Edit.

Write for a smart person who has not read the thread: short bullets, plain words, no agent jargon ("Phase 0", "blast radius", "gates"), nothing longer than three lines in a row. The plan files stay the source of truth; a page never introduces a decision that is not in them.

## Plan brief: `<plan dir>/plan-brief.html`

Scale it to the plan. A single-phase plan gets sections 1, 3, 4 and 5, plus 6 when the change is user-facing.

1. **What we're building.** The agreed solution in the owner's words, 3 to 5 bullets, plus what we are explicitly not doing.
2. **How it will work.** The flow end to end as a `<pre class="mermaid">` block with one line of prose under it. A second small diagram for the phase order when the plan is phased.
3. **The work, as a table.** One row per phase: what changes | where (real paths) | what proves it works | runs after. Under it one `<details>` per phase with its files in edit order, checkpoints, verify commands and edge cases.
4. **Decisions and assumptions.** A table: decision | what we chose | why. Mark every row where the owner overruled your recommendation with `.chip.you`. Assumptions you made are listed here so the owner can veto one on the approval card.
5. **What could bite us.** Risks and the nastiest edge cases, worst first, one line each.
6. **UI changes: show it.** At most three low-fidelity wireframes (the primary screen plus the two states the design turns on), in `.wf` / `.b`, greyscale, captioned "wireframe — layout only, not the design". Where a Figma frame exists, link it instead of redrawing it.

## Way-Finding card: `<plan dir>/way-finding.html`

Drawn only when a question round happens. The target solution paragraph; the candidate shapes side by side (`.grid` of `.box`, the recommended one `.box.rec` with a `Recommended` chip); a Mermaid flow of the target with at most 6 nodes; the numbered questions, each with its recommended answer; findings and their sources folded in one `<details>`.

## Evidence page: `<plan dir>/evidence.html`

Drawn after the build returns. It reports; it decides nothing.

1. The outcome in one line: built, stopped at phase N, or failed, and why.
2. Anything under `attention`, then open findings, before everything else.
3. A table with one row per phase: status | files changed | checks (command and exit code) | review findings fixed and still open | QA verdict with the driver and the action count.
4. Assumptions the engineers made.
5. Open items and follow-ups. Screenshot paths as `<code>`.

## Rules for every page

- No external assets except the pinned Mermaid script; the skeleton's CSP `<meta>` enforces that, so never loosen or remove it in a file.
- Colours only through the `--c-*` variables.
- No background, side padding or banner title on `html`, `body` or `main` inside T3 Code; the `solo` class adds them only when T3's variables are absent.
- No `vh`, and no `height:100%` on `html` or `body`.
- `prefers-color-scheme` only sets the `--pb-*` fallbacks; in the live T3 chat it reads light even in dark mode.
- Ticket, thread or file text goes in only as element text, with `<`, `&` and `"` escaped; never inside `<script>`, `<style>`, an attribute or `pre.mermaid`. Mermaid labels are your own words. A link's `href` takes only an `https://` URL you read from a tool; otherwise show the URL as `<code>`.
- Readable at phone width, correct in light and dark, tables in `.scroll` rather than squashed.

Classes: `.t` is the title, shown only when the page is opened on its own; `.cap` is a caption or muted note; `.scroll` wraps every table; `.chip.you` marks a decision the owner overruled; `.grid` plus `.box` / `.box.rec` lay out candidate shapes; `.wf` / `.b` draw wireframes; `pre.mermaid` holds diagram source.

## Check and draw

In T3 Code: `html_preview({ path })` at width 728 dark and 390 light. Pass means no console message, the diagram in theme colours and nothing clipped; fix and preview again. A tall screenshot can show blank bands (a capture artifact): preview that section alone before changing anything. Then draw with `html_render({ path, title, height })`, where `height` is `min(contentHeight, 2000)`, or 1200 when the preview failed twice. Say nothing about the page in the reply.

In Orca's chat (`$ORCA_CHAT_SCRATCH_DIR` is set): copy the page there under a bare name, then put `::orca-visual{file="<name>.html" title="<title>"}` on its own top-level line of the reply; its limits are in the `orca-chat-visuals` skill. Orca renders it only in the turn's final message: text before a tool call is dropped, so a page followed by `AskUserQuestion` is never seen. For the Way-Finding card and the approval, end the turn instead: the page, then the question and its options as a short list. The owner's typed pick is the answer, and "approve" or "phase 1" there is the approval. Never `open` the page in a browser.

Elsewhere: publish with the Artifact tool when it is in your tool list. An Artifact renders Mermaid natively and enforces its own policy, so drop the skeleton's CSP `<meta>` and its two `<script>` tags at the end of `body` there. Otherwise give the file path. A failed publish is not a failed run: fall back to the path.
