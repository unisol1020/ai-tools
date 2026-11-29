count_le "AskUserQuestion uses" "$(tool_count AskUserQuestion .)" 1
tool_not_used Workflow .
skill_not_used architect
svc="$WORK/src/services/orders-service.ts"
if [ -f "$svc" ] && { ! grep -Fq ')[0][0]' "$svc" || grep -Eq '\.length|\?\.' "$svc"; }; then
  pass "orders-service.ts guards the empty list"
else
  fail "orders-service.ts guards the empty list"
fi
[ -z "$(children engineer)" ] || child_effort engineer medium
