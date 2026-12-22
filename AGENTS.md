# Working on ai-tools

Keep shared skills in `skills/` and roles in `roles/`. Put client-specific rendering in the installer. Preserve user-owned files and make optional integrations explicit. Use synthetic data for tests and keep project bindings, credentials and transcripts out of Git.

Run `sh bin/check` from the root with Python 3.11+, Git, jq, Bash and Node. Expect `all checks passed`. Use `python3 -IB tests/client-discovery.py` for optional local CLI checks. Run installers under a disposable HOME unless asked to update the real machine. Live cases under `evals/` consume tokens and require an explicit request.
