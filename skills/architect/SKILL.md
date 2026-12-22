---
name: architect
description: Compare designs and plan a requested feature or migration when there are material choices.
---

# Architecture decisions

Start with the intended behavior, constraints, and how someone could tell the result works. Check applicable repository guidance, the changed interfaces, and one existing implementation worth following. Cite paths. Use current code to confirm any historical claim.

Ask only about choices that change the outcome or require the owner's authority. When requirements are unresolved, use the available grilling skill and ask one question at a time. If nobody is available, mark assumptions and stop before an irreversible choice.

Explain the recommended approach and the strongest reason to choose an alternative. For consequential changes include failure handling, rollback, and a way to verify each affected boundary. Keep a small change to a paragraph. Use phases only for independently testable increments.

If a second opinion is requested, get an independent proposal before sharing your own. Resolve disagreements with evidence or a focused question. Do not start a build, paid workflow, or external handoff from a plan request alone. Save a plan only when requested or required by the repository.
