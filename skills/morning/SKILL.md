---
name: morning
description: Prepare a read-only morning briefing of pending reviews, assigned tickets, and relevant messages for one workspace.
---

# Morning briefing

Use the requested workspace and its authorized sources. Respect saved repo and channel preferences, including existing `~/.claude/morning.local.json` where applicable. Do not assume the same identity across connectors. Keep personal and work briefings separate.

Check open reviews awaiting the user, assigned issues, direct messages, mentions and unresolved threads. Exclude already approved changes unless new commits need attention. Group repeated signals by the underlying task. Verify current state and links. Report inaccessible or incomplete sources separately from empty ones.

Lead with decisions, blockers and time-sensitive requests. Then list the most useful next actions, with a link, owner and relevant deadline. Keep the briefing short. Leave comments, messages, approvals and tracker changes for an explicit request.
