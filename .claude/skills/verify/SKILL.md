---
name: verify
description: Verify a change to this kit before committing it. Runs bin/check, the offline gate for every installer, script, test and prompt budget.
---

Run `bin/check` from the repo root. The last line must be `all checks passed`.

On a `FAIL` row, read the indented output under it, fix the cause, and run `bin/check` again.

`evals/` spends tokens and is not part of this gate; run it only when asked.
