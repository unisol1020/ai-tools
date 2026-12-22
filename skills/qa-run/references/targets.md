# Existing QA targets

Prefer a target explicitly supplied for this task, including its workspace, port and device binding. Identify the app inside a monorepo. A different running checkout can give a false pass.

For local compatibility, check the app entry in the worktree's `.claude/qa.local.json` before the main checkout's copy. Find the latter through Git's common directory. Read only the fields needed and never dump the file. Respect declined login or database access. Use an authorized credential mechanism only. Never copy secrets to a prompt, report, plan, test file or new store.

In unattended mode, report an unavailable target or a login barrier and continue with reachable checks. In resolve-only mode return the app, platform, mode, sanitized URL or host and device identifiers, and database availability. Do not launch an app or run the checks.
