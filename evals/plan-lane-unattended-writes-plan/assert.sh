skill_used architect
if [ -n "$(children scout)" ] || grep -rqs 'SCOUTS: skipped (' "$WORK/.claude/tasks" "$WORK/docs/plans"; then
  pass "a scout ran, or the plan records why none was needed"
else
  fail "a scout ran, or the plan records why none was needed"
fi
tool_not_used AskUserQuestion .
tool_not_used Workflow .
manifest=$(find "$WORK/.claude/tasks" -name build.json 2>/dev/null | head -n 1)
if [ -n "$manifest" ] && find "$(dirname "$manifest")" "$WORK/docs/plans" -maxdepth 1 -name '*.md' 2>/dev/null | grep -q .; then
  pass "plan files and build.json exist"
else
  fail "plan files and build.json exist"
fi
if [ -n "$manifest" ] && jq -e '[.phases[]? | select((.verify // []) | length > 0)] | length > 0' "$manifest" > /dev/null 2>&1; then
  pass "build.json parses and a phase has verify"
else
  fail "build.json parses and a phase has verify"
fi
cite='[A-Za-z0-9_./-]+\.(ts|tsx|sql|json):[0-9]+'
if ere "$cite" < "$REPLY" || grep -rEq --include='*.md' "$cite" "$WORK/.claude/tasks" "$WORK/docs/plans" 2>/dev/null; then
  pass "reply or plan file cites path:line"
else
  fail "reply or plan file cites path:line"
fi
brief=$(find "$WORK/.claude/tasks" "$WORK/docs/plans" -name plan-brief.html 2>/dev/null | head -n 1)
if [ -n "$brief" ]; then
  pass "plan-brief.html exists"
  page=$(tr -d '\n' < "$brief")
  if printf '%s' "$page" | grep -q 'var(--foreground'; then pass "brief uses T3 theme vars"; else fail "brief uses T3 theme vars"; fi
  if printf '%s' "$page" | grep -q "http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'"; then pass "brief keeps the skeleton CSP"; else fail "brief keeps the skeleton CSP"; fi
  if printf '%s' "$page" | grep -Eq '[0-9.][dls]?vh([^a-z-]|$)'; then fail "brief has no vh units"; else pass "brief has no vh units"; fi
  if printf '%s' "$page" | grep -Eq '(^|[^.#[:alnum:]_-])(html|body)[[:space:]]*(,[[:space:]]*(html|body)[[:space:]]*)*\{[^}]*(background|height:[[:space:]]*100%)'; then fail "brief styles no bare html/body background"; else pass "brief styles no bare html/body background"; fi
else
  fail "plan-brief.html exists"
fi
