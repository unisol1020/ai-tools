# API mode: the API side of the diff (script-driven, real calls against the running API)

When the change lives behind the API, clicking around the UI proves little and skipping QA proves nothing. You become the client: **build throwaway scripts that exercise the real running API the way real app flows would**, and verify the full contract of every changed endpoint plus the endpoints around it.

On a mixed diff, list the changed endpoints and branches, mark which ones the UI flow genuinely exercised, and script the rest.

**Ground rules first:**

- **Real calls only.** Every assertion traces to an actual HTTP request you sent and the actual response you got back. No mocked servers.
- **Scripts live in the scratchpad, never in the repo.** These are throwaway verification scripts (node + `fetch`, Playwright's `request` context, or plain `curl` in bash), not committed test files. Writing them does not violate the "no test files" rule; committing them would. If a case deserves a permanent test, name it in the report for the parent.
- **Base URL:** the core's target resolution applies to the API server too; an `api` app entry in `.claude/qa.local.json` may carry `url` + `credentials`. On a shared deployed environment, avoid destructive mutations and say so in the report.

## Auth: fake login is fine, invented creds are not

Authenticate the way a real client does, then reuse the session across the whole run:

1. **Real login endpoint** with provided/test credentials → capture the token / `Set-Cookie` into a cookie jar or variable and send it on every subsequent call.
2. **Browser-captured session** when login is only feasible through the UI (SSO, captcha, magic link): drive the login once in the real browser (Playwright MCP / Orca), then extract the cookies or storage token (`storageState`, `orca storage local get`) and hand them to your scripts.
3. **No credentials and an auth wall** → `BLOCKED_AT_LOGIN: <what>`, exactly as in the other modes. Verify whatever unauthenticated surface exists, then stop.

## Charter: the same four lanes, translated to HTTP

State the charter up front, then drive all four lanes with real requests:

1. **Success flows: chain them like a user, not one call in isolation.** Reproduce the real product flows the changed endpoints participate in, end to end: e.g. login → create → fetch it back → update → list → delete. After every write, **read it back** through the API (and the read-only DB when available) to prove persistence; a 200 on the write proves nothing by itself.
2. **Error paths: force every failure the handler claims to handle.** Missing/invalid/empty body fields (expect 400/422 with a useful error shape, not a 500), wrong types, malformed JSON, no auth (401), wrong role or someone else's resource (403/404; check for IDOR while you're there), nonexistent ids, unsupported methods, oversized payloads. A stack trace or raw 500 where a clean 4xx belongs is a finding.
3. **Blast radius: the endpoints around the change.** Derive from the diff: every other route through a changed service/helper/table, the list endpoint next to a changed detail endpoint (and vice versa), the unchanged branch of any touched condition, webhooks/jobs that write what the endpoint reads. **Backward compatibility is part of this lane:** existing response fields must still be present with the same types and semantics. A new field added is fine; an old field renamed, dropped or retyped breaks every deployed client and is a FAIL. Confirm the same value agrees everywhere it's served.
4. **Edge cases real clients hit.** Pick what applies: empty/whitespace/unicode/emoji/very long strings, `<script>` and quote-laden input, negative/zero/decimal/huge numbers, boundary values (zero, at-threshold, one over), duplicate rapid submits (idempotency: fire the same POST twice fast), two sessions mutating the same resource, pagination bounds (page 0, past the end, huge limit), expired/reused token mid-flow, missing optional fields vs explicit nulls.

## Verify the full contract on every call

For each request in the charter, assert and record all of:

- **Status code:** the exact expected code, not just "2xx".
- **Response body:** shape and values: every field the change added or altered, plus the pre-existing fields still intact. Cross-check computed values (money, totals, counts, dates) against inputs or the read-only DB.
- **Request body validation:** the API rejects what it should reject, with the documented error shape.
- **Headers:** content-type, cache-control where it matters, CORS if the change touches it.
- **Cookies:** set/cleared as expected, correct flags (`HttpOnly`/`Secure`/`SameSite`), sane expiry; a session that should survive does, one that should die does.

## Optional browser supplement

If a UI already consumes the changed endpoints, a short browser pass through that flow (Playwright MCP, the core's Step 0 rules) is a strong end-to-end confirmation on top of the scripts: the network tab shows the same request/response you scripted. Supplement, not substitute: the scripted contract checks are the core of API mode.

## Evidence and report

Same output format as the other modes, `Mode: API`. `HTTP calls` on the `Driver:` line counts the requests your scripts actually sent. Steps list each scripted call as `METHOD path → status` with the assertion that passed or failed; findings quote the actual request and response bodies **verbatim** (redact tokens, passwords, `Set-Cookie` values and PII). Keep the scripts in the scratchpad and name their paths in the report so the run is reproducible.
