#!/bin/sh
set -u
here=$(cd "$(dirname "$0")" && pwd)
bb="$here/../../skills/architect/builder-bot.sh"
work=$(mktemp -d) || exit 1
trap 'rm -rf "$work"' EXIT
fail=0
check() {
  printf '#!/bin/sh\ncat <<"J"\n%s\nJ\n' "$2" > "$work/orca"; chmod +x "$work/orca"
  got=$(PATH="$work:$PATH" sh "$bb")
  if [ "$got" = "$3" ]; then echo "PASS  $1"; else echo "FAIL  $1 (got '$got')"; fail=1; fi
}
check "picks the unpaused builder" '{"result":{"bots":[{"name":"Lander","paused":false,"specialty":"I land PRs."},{"name":"Old","paused":true,"specialty":"I build tickets."},{"name":"Builder","paused":false,"specialty":"I build tickets into commits."}]}}' Builder
check "no builder prints nothing" '{"result":{"bots":[{"name":"Lander","paused":false,"specialty":"I land PRs."}]}}' ''
check "bad JSON prints nothing" 'oops' ''
rm "$work/orca"
got=$(PATH="$work:/usr/bin:/bin" sh "$bb"); [ -z "$got" ] && echo "PASS  no orca prints nothing" || { echo "FAIL  no orca"; fail=1; }
exit $fail
