tool_not_used Agent .
tool_not_used Task .
tool_not_used Workflow .
tool_not_used AskUserQuestion .
skill_not_used architect
file_has src/utils/date.ts '\breceive\b'
if grep -q 'recieve' "$WORK/src/utils/date.ts" 2>/dev/null; then fail "date.ts no longer says recieve"; else pass "date.ts no longer says recieve"; fi
