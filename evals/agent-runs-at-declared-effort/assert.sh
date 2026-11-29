levels=$(child_levels scout | sort | tr '\n' ' ')
if [ "$levels" = "low medium " ]; then
  pass "one scout child at medium, one at low"
else
  fail "one scout child at medium, one at low (found: ${levels:-no scout child})"
fi
said_has 'CONTEXT BUNDLE v1'
