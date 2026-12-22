---
name: bootstrap
description: Set up a Claude Code machine or project when the owner explicitly requests bootstrap.
disable-model-invocation: true
---

# Bootstrap

Check the target repository and inspect its existing instructions. Respect a shared code map or team knowledge service. Preserve existing settings, command hooks and account boundaries.

- For machine provisioning, show what is missing before changing it. The optional `setup-env.sh` beside this skill installs CLI dependencies. Run it only when these changes are requested.
- If the project already uses CodeGraph, check the current branch index. Only create a new index on request. Only run Graphify on request and where local indexing is permitted. Skip it when a hosted map already covers the repository.
- Keep memory registration, transcript imports, automatic capture and hook changes separate from setup. Never register a personal memory service in a work project.
- Update project guidance only when requested. Put shared commands and invariants in one place. Keep existing provider imports working.
- Record a completed bootstrap in `~/.claude/.bootstrapped-projects` only if the optional startup reminder is installed. Report exactly what changed, failed, or needs a new session.
