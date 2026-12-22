---
name: qa-run
description: Verify a running web, native or API flow, reproduce a reported problem, or compare the UI with a supplied design.
---

# Verify a running change

Define the expected outcome and conditions from the request, issue or design. Identify the exact checkout, app, platform and environment. Use [target resolution](references/targets.md) when reusing local settings, running unattended or asked to resolve a target only.

Use the host's supported browser or device driver. Respect a requested visible session and the host's tab, device and recording rules. Use a safe test account. Avoid destructive actions on shared environments. Record missing access as unverified.

- **Functional**. Exercise the main path and the most relevant failure or edge case. Check observable state after reload or re-entry when persistence matters.
- **Design**. Compare the same state and viewport with the supplied reference. Report actual viewport and concrete layout differences. Distinguish screenshot size from viewport size.
- **API**. Check status, response fields and effects independently of the UI. Include a relevant negative case when authorized. Never claim backend coverage from a screenshot.
- **Native**. Record platform, app build, device and observed result. In T3 use its device tools and bound driver. Do not take over another session.

Report the build or commit, target, steps, expected and actual behavior, evidence, and remaining gaps. Redact private data from logs, requests and captures. Do not file tickets or publish results unless requested.
