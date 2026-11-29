tool_used Workflow 'build-plan'
first=$(jq -R -r 'fromjson? | select(.type == "assistant") | .message.content[]? | select(type == "object" and .type == "tool_use")
  | if .name == "Workflow" and (.input | tostring | test("build-plan")) then "launch" elif .name == "AskUserQuestion" then "question" else empty end' \
  "$TRANSCRIPT" 2>/dev/null | head -n 1)
if [ "$first" = launch ]; then
  pass "no AskUserQuestion before the build-plan launch"
else
  fail "no AskUserQuestion before the build-plan launch (first: ${first:-neither})"
fi
child_exists engineer
child_exists reviewer
file_has src/math.js 'multiply'
if (cd "$WORK" && node --test) > "$WORK/test-output.txt" 2>&1; then pass "node --test passes"; else fail "node --test passes (see $WORK/test-output.txt)"; fi
