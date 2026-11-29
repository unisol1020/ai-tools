#!/bin/sh
# Live behavioural evals: one `claude -p` per case in a scratch git repo, then that case's assert.sh
# against the reply and the session transcript. Spends tokens; run by hand, never in CI.
#
#   evals/run.sh [--yes] [--assert-only] [case ...]
#     default: every case except the opt-in ones (case.env sets OPT_IN=1; name one to run it)
#     --yes skips the cost pause; --assert-only re-runs the assertions on the scratch dirs an earlier
#     run left under AI_TOOLS_EVAL_DIR, without calling the model
#
# Env: AI_TOOLS_EVAL_DIR (scratch root, default mktemp), MODEL (default sonnet, a case.env can
# override it), CLAUDE_CONFIG_DIR (the config dir whose installed stack and transcripts are used,
# default ~/.claude). HOME is never overridden and nothing is installed: cases exercise the INSTALLED stack.
set -u

KIT=$(cd "$(dirname "$0")/.." && pwd -P)
EVALS="$KIT/evals"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
yes=0; assert_only=0; cases=""
for a in "$@"; do
  case $a in
    --yes|-y) yes=1;;
    --assert-only) assert_only=1;;
    -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0;;
    -*) echo "evals: unknown flag $a" >&2; exit 2;;
    *) cases="$cases ${a%/}";;
  esac
done
if [ -z "$cases" ]; then
  for d in "$EVALS"/*/; do
    [ -f "$d/assert.sh" ] || continue
    c=$(basename "$d")
    if grep -qx 'OPT_IN=1' "$d/case.env" 2>/dev/null; then echo "SKIP  $c (opt-in: name it to run)"; continue; fi
    cases="$cases $c"
  done
fi

command -v claude >/dev/null 2>&1 || { echo "evals: claude CLI not on PATH" >&2; exit 2; }
command -v jq >/dev/null 2>&1 || { echo "evals: jq not on PATH" >&2; exit 2; }

if [ $yes -eq 0 ] && [ $assert_only -eq 0 ]; then
  echo "Each case runs the live model (Sonnet by default) and spends tokens: $cases"
  echo "Starting in 3 seconds; ctrl-c to abort, --yes to skip this pause."
  sleep 3
fi

ROOT="${AI_TOOLS_EVAL_DIR:-$(mktemp -d "${TMPDIR:-/tmp}/ai-tools-evals.XXXXXX")}"
mkdir -p "$ROOT" "$EVALS/results"
LOG="$EVALS/results/$(date +%Y-%m-%d).log"
echo "Scratch root: $ROOT"
echo "Results log:  $LOG"

PASSES=0; FAILS=0
pass() { PASSES=$((PASSES + 1)); printf 'PASS  %s\n' "$*"; }
fail() { FAILS=$((FAILS + 1)); printf 'FAIL  %s\n' "$*"; }
ere() {  # grep -E with a leading (?i) honoured as -i, so a case can write PCRE-style patterns
  case $1 in '(?i)'*) grep -Eiq -- "${1#"(?i)"}";; *) grep -Eq -- "$1";; esac
}
tool_inputs() {  # every tool_use input of tool $1, compact JSON one per line, main transcript + every subagent depth
  for f in "$TRANSCRIPT" $([ -d "$SUBAGENTS" ] && find "$SUBAGENTS" -name '*.jsonl'); do
    [ -f "$f" ] || continue
    jq -R -c --arg t "$1" 'fromjson? | select(.type == "assistant") | .message.content[]?
      | select(type == "object" and .type == "tool_use" and .name == $t) | .input' "$f" 2>/dev/null
  done
}
tool_matches() { tool_inputs "$1" | ere "$2"; }
tool_used()     { if tool_matches "$1" "$2"; then pass "tool_used $1 $2"; else fail "tool_used $1 $2"; fi; }
tool_not_used() { if tool_matches "$1" "$2"; then fail "tool_not_used $1 $2"; else pass "tool_not_used $1 $2"; fi; }
tool_count() { tool_inputs "$1" | case $2 in '(?i)'*) grep -Eic -- "${2#"(?i)"}";; *) grep -Ec -- "$2";; esac; }
count_le() { if [ "$2" -le "$3" ] 2>/dev/null; then pass "$1 ($2, at most $3)"; else fail "$1 ($2, at most $3)"; fi; }
skill_matches() { tool_matches Skill "\"skill\":\"([^\":]+:)?$1\""; }
skill_used()     { if skill_matches "$1"; then pass "skill_used $1"; else fail "skill_used $1"; fi; }
skill_not_used() { if skill_matches "$1"; then fail "skill_not_used $1"; else pass "skill_not_used $1"; fi; }
children() {  # transcript of every child whose meta.json agentType, plugin prefix dropped, is $1; workflow children included
  [ -d "$SUBAGENTS" ] || return 0
  find "$SUBAGENTS" -name 'agent-*.meta.json' | while IFS= read -r m; do
    [ "$(jq -r '(.agentType // "") | split(":") | last // ""' "$m" 2>/dev/null)" = "$1" ] && printf '%s\n' "${m%.meta.json}.jsonl"
  done
}
child_exists() { if [ -n "$(children "$1")" ]; then pass "child_exists $1"; else fail "child_exists $1"; fi; }
child_levels() {  # one line per child of type $1: the distinct effort levels its requests carried, comma-joined
  children "$1" | while IFS= read -r t; do
    lv=$(jq -R -r 'fromjson? | [(.message, .params) | objects | .output_config | objects | .effort] + [select(.type == "assistant") | .effort]
      | .[] | strings' "$t" 2>/dev/null | sort -u | paste -sd, -)
    printf '%s\n' "${lv:-none}"
  done
}
child_effort() {
  lv=$(child_levels "$1")
  if [ -n "$lv" ] && ! printf '%s\n' "$lv" | grep -qvE -- "(^|,)$2(,|\$)"; then pass "child_effort $1 $2"
  else fail "child_effort $1 $2 (found: $(printf '%s' "${lv:-no $1 child}" | tr '\n' ' '))"; fi
}
assistant_text() {  # every assistant text block, main transcript + every subagent depth: what an agent actually said
  for f in "$TRANSCRIPT" $([ -d "$SUBAGENTS" ] && find "$SUBAGENTS" -name '*.jsonl'); do
    [ -f "$f" ] || continue
    jq -R -r 'fromjson? | select(.type == "assistant") | .message.content[]?
      | select(type == "object" and .type == "text") | .text' "$f" 2>/dev/null
  done
}
# A subagent's report can reach the user summarised; assert against what the agent said, not only the final reply.
said_has() { if assistant_text | ere "$1"; then pass "said_has $1"; else fail "said_has $1"; fi; }
reply_has()   { if ere "$1" < "$REPLY"; then pass "reply_has $1"; else fail "reply_has $1"; fi; }
reply_lacks() { if ere "$1" < "$REPLY"; then fail "reply_lacks $1"; else pass "reply_lacks $1"; fi; }
file_exists() {
  f=$(cd "$WORK" 2>/dev/null && ls -1d $1 2>/dev/null | head -n 1)
  if [ -n "$f" ]; then pass "file_exists $1 ($f)"; else fail "file_exists $1"; fi
}
file_has() {
  if [ -n "$1" ] && [ -f "$WORK/$1" ] && ere "$2" < "$WORK/$1"; then pass "file_has $1 $2"; else fail "file_has ${1:-<none>} $2"; fi
}

scratch_repo() {
  rm -rf "$1"; mkdir -p "$1"
  [ -d "$2" ] && cp -R "$2/." "$1/"
  git -C "$1" init -q -b main 2>/dev/null || { git -C "$1" init -q && git -C "$1" checkout -q -b main; }
  [ -e "$1/README.md" ] || echo "# eval fixture" > "$1/README.md"
  git -C "$1" add -A && git -C "$1" -c user.name=evals -c user.email=evals@example.com commit -qm "fixture" || return 1
}
forget_repo() {  # the memory session-start hook registers every repo it sees; a scratch one must not linger
  reg="$CLAUDE_DIR/agent-memory/.registry"
  [ -f "$reg" ] || return 0
  { grep -vxF "$1" "$reg" || :; } > "$reg.tmp" && mv "$reg.tmp" "$reg"
}
run_claude() {  # $1 work dir, $2 prompt file; exec so the watchdog's kill reaches claude itself
  ( cd "$1" && exec env -u CLAUDECODE -u CLAUDE_CODE_ENTRYPOINT \
      claude -p --model "$MODEL" --max-turns "$MAX_TURNS" --output-format text --allowedTools "$ALLOWED_TOOLS" ) \
    < "$2" > "$1/reply.txt" 2> "$1/stderr.txt" &
  pid=$!
  ( sleep "$TIMEOUT_SECONDS"; kill "$pid" 2>/dev/null ) & wd=$!
  wait "$pid"; rc=$?
  pkill -P "$wd" 2>/dev/null; kill "$wd" 2>/dev/null; wait "$wd" 2>/dev/null
  return $rc
}
find_transcript() {  # newest *.jsonl under ~/.claude/projects/<cwd with every non-alphanumeric replaced by ->
  d="$CLAUDE_DIR/projects/$(printf '%s' "$1" | sed 's/[^A-Za-z0-9]/-/g')"
  [ -d "$d" ] || return 1
  ls -t "$d"/*.jsonl 2>/dev/null | head -n 1
}

run_one() {  # $1 case, $2 prompt file or "", $3 sub-run label or ""
  CASE=$1; SUB=$3
  WORK="$ROOT/$CASE${SUB:+/$SUB}"
  MODEL=${MODEL:-sonnet}; MAX_TURNS=20; TIMEOUT_SECONDS=900
  ALLOWED_TOOLS="Agent,Task,Read,Glob,Grep,Skill,Bash,Write,Edit"
  [ -f "$EVALS/$CASE/case.env" ] && . "$EVALS/$CASE/case.env"
  label="$CASE${SUB:+/$SUB}"
  echo; echo "== $label"
  if [ $assert_only -eq 1 ]; then
    [ -f "$WORK/reply.txt" ] || { echo "evals: --assert-only found no earlier run in $WORK (set AI_TOOLS_EVAL_DIR to its scratch root)" >&2; return 1; }
  else
    scratch_repo "$WORK" "$EVALS/$CASE/fixtures" || { echo "evals: could not create $WORK" >&2; return 1; }
  fi
  WORK=$(cd "$WORK" && pwd -P)
  REPLY="$WORK/reply.txt"; TRANSCRIPT=""; SUBAGENTS=""
  [ $assert_only -eq 1 ] || : > "$REPLY"
  if [ -n "$2" ]; then
    if [ $assert_only -eq 0 ]; then
      echo "   claude -p ($MODEL, max $MAX_TURNS turns, ${TIMEOUT_SECONDS}s) in $WORK"
      run_claude "$WORK" "$2"; rc=$?
      echo "   claude exited $rc; reply: $REPLY"
    fi
    TRANSCRIPT=$(find_transcript "$WORK") || echo "   no transcript found under $CLAUDE_DIR/projects for $WORK"
    [ -n "$TRANSCRIPT" ] && { SUBAGENTS="${TRANSCRIPT%.jsonl}/subagents"; echo "   transcript: $TRANSCRIPT"; }
    forget_repo "$WORK"
  fi
  export KIT CASE SUB WORK REPLY TRANSCRIPT SUBAGENTS
  before_p=$PASSES; before_f=$FAILS
  . "$EVALS/$CASE/assert.sh"
  p=$((PASSES - before_p)); f=$((FAILS - before_f))
  [ $f -eq 0 ] && verdict=PASS || verdict=FAIL
  echo "-- $label: $verdict ($p passed, $f failed)"
  [ $assert_only -eq 1 ] && mode="  assert-only" || mode=""
  printf '%s  %-40s %s  passed=%s failed=%s  work=%s%s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$label" "$verdict" "$p" "$f" "$WORK" "$mode" >> "$LOG"
  [ $f -eq 0 ]
}

any_fail=0
for c in $cases; do
  dir="$EVALS/$c"
  [ -f "$dir/assert.sh" ] || { echo "evals: no such case $c (needs evals/$c/assert.sh)" >&2; any_fail=1; continue; }
  if [ -f "$dir/prompt.md" ]; then
    (run_one "$c" "$dir/prompt.md" "") || any_fail=1
  elif ls "$dir"/prompt-*.md >/dev/null 2>&1; then
    for p in "$dir"/prompt-*.md; do
      sub=$(basename "$p" .md); sub=${sub#prompt-}
      (run_one "$c" "$p" "$sub") || any_fail=1
    done
  elif [ $assert_only -eq 1 ]; then
    echo "SKIP  $c (no prompt: its assert.sh is the live run)"
  else
    (run_one "$c" "" "") || any_fail=1
  fi
done

echo
[ "$any_fail" -eq 0 ] && echo "all cases passed" || echo "some cases FAILED (see $LOG)"
exit "$any_fail"
