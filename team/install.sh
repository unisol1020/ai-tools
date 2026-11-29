#!/usr/bin/env bash
# ai-team installer — puts the lane rule, the architect skill, the build-plan workflow and the
# engineer / reviewer / security-reviewer / scout agents into ~/.claude for every local project.
# Re-runnable; links mean `git pull` updates them. A file installed as a copy needs a re-run.
# A link at a kit path is replaced; a real file or directory there is moved to
# ~/.claude/.ai-tools/backup/<stamp>/ first. CLAUDE.md is backed up beside itself before any edit.
#
# Flags:
#   --uninstall            remove what this installer put there, and the legacy dispatch block
#   --check                report whether every installed link and copy matches this checkout
#   --retire-grill-block   remove the hand-pasted "## Grill, don't poll" section from CLAUDE.md
# Env:
#   AI_TOOLS_COPY          "rules", "workflow", both or "": which of the two is copied, not linked
#
# NOT installed here (they live with their own tools, on purpose):
#   • manual-qa  → in qa/    (install qa/)
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
case "$CLAUDE_DIR" in
  /*) ;;
  *) echo "CLAUDE_CONFIG_DIR must be an absolute path, got '$CLAUDE_DIR'" >&2; exit 2 ;;
esac
STATE="$CLAUDE_DIR/.ai-tools"
md="$CLAUDE_DIR/CLAUDE.md"; start='<!-- ai-tools:dispatch:start -->'; end='<!-- ai-tools:dispatch:end -->'

BINDIR=""
for d in "$HOME/.local/bin" "$HOME/bin"; do
  [ -d "$d" ] && { BINDIR="$d"; break; }
done
[ -n "$BINDIR" ] || BINDIR="$HOME/.local/bin"

RETIRED="architect automation-qa backend-engineer frontend-engineer backend-reviewer frontend-reviewer backend-investigator frontend-investigator"
DISPATCH_HEADING="## Agent dispatch (ai-tools)"
DISPATCH_MAX_LINES=40
GRILL_HEADING="## Grill, don't poll"
GRILL_MAX_LINES=60
OPT_IN_SENTENCE="Approving a plan's build on the architect's approval card is that opt-in for the kit's build-plan workflow."
STAMP="$(date +%Y%m%d-%H%M%S)"
RULE_SRC="$DIR/rules/ai-tools.md";                          RULE_DST="$CLAUDE_DIR/rules/ai-tools.md"
WORKFLOW_SRC="$DIR/skills/architect/workflows/build-plan.js"; WORKFLOW_DST="$CLAUDE_DIR/workflows/build-plan.js"

# a symlinked rule file did not load in a T3 Code thread, so the rule is copied unless told otherwise
DEFAULT_COPY="rules"
COPY=" "
for w in ${AI_TOOLS_COPY-$DEFAULT_COPY}; do
  case "$w" in
    rules|workflow) COPY="$COPY$w " ;;
    *) echo "AI_TOOLS_COPY accepts only 'rules' and 'workflow', got '$w'" >&2; exit 2 ;;
  esac
done

sq() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

backup_path() {
  local rel b n=0
  case "$1" in "$CLAUDE_DIR"/*) rel="${1#"$CLAUDE_DIR"/}" ;; *) rel="${1#/}" ;; esac
  b="$STATE/backup/$STAMP/$rel"
  while [ -e "$b" ] || [ -L "$b" ]; do n=$((n + 1)); b="$STATE/backup/$STAMP-$n/$rel"; done
  printf '%s\n' "$b"
}

set_aside() {
  local path="$1" replacement="${2:-}" old b
  if [ -L "$path" ]; then
    old="$(readlink "$path")"
    rm -f "$path"
    [ "$old" = "$replacement" ] || echo "  replaced link $path -> $old"
  elif [ -e "$path" ]; then
    b="$(backup_path "$path")"
    mkdir -p "$(dirname "$b")"
    mv "$path" "$b"
    echo "  kept what was at $path as $b"
  fi
}

# rm the target first: ln -sfn nests a link *inside* a pre-existing real directory
link() { set_aside "$2" "$1"; ln -s "$1" "$2"; echo "  linked $(basename "$2")"; }

links_here() { [ -L "$1" ] && [ "$1" -ef "$2" ]; }

same_copy() { [ ! -L "$2" ] && [ -f "$2" ] && cmp -s "$1" "$2"; }

checksum() {
  if command -v shasum >/dev/null 2>&1; then shasum -a 256 < "$1"
  elif command -v sha256sum >/dev/null 2>&1; then sha256sum < "$1"
  else cksum < "$1"
  fi
}

own_copy() {
  local rec="$STATE/copy-$1.sum"
  [ ! -L "$2" ] && [ -f "$2" ] && [ -f "$rec" ] && [ "$(checksum "$2")" = "$(cat "$rec")" ]
}

place() {
  local kind="$1" src="$2" dst="$3" rec="$STATE/copy-$1.sum"
  case "$COPY" in
    *" $kind "*)
      if same_copy "$src" "$dst"; then
        echo "  copy of $(basename "$dst") is current"
      else
        if own_copy "$kind" "$dst"; then rm -f "$dst"; else set_aside "$dst"; fi
        cp "$src" "$dst"
        echo "  copied $(basename "$dst") (a copy: re-run this installer after a git pull)"
      fi
      mkdir -p "$STATE"
      checksum "$dst" > "$rec" ;;
    *)
      if own_copy "$kind" "$dst" || same_copy "$src" "$dst"; then rm -f "$dst"; fi
      rm -f "$rec"
      link "$src" "$dst" ;;
  esac
}

clear_retired() {
  local report="$1" n p t
  for n in $RETIRED; do
    p="$CLAUDE_DIR/agents/$n.md"
    if [ -L "$p" ]; then
      t="$(readlink "$p")"
      case "$t" in */team/agents/"$n".md) rm -f "$p" ;; esac
      [ -e "$p" ] || rm -f "$p"
      if [ ! -L "$p" ]; then echo "  cleared the retired $n link $p -> $t"; continue; fi
    fi
    if [ "$report" = report ] && [ -e "$p" ]; then echo "  left alone $p"; fi
  done
}

drop_link() {
  if links_here "$1" "$2"; then rm -f "$1"; echo "  removed $1"
  elif [ -e "$1" ] || [ -L "$1" ]; then echo "  left alone $1"
  fi
}

drop_placed() {
  local kind="$1" src="$2" dst="$3"
  if links_here "$dst" "$src" || own_copy "$kind" "$dst" || same_copy "$src" "$dst"; then
    rm -f "$dst"; echo "  removed $dst"
  elif [ -f "$dst" ] && [ ! -L "$dst" ]; then
    echo "  left alone $dst: it does not match the copy this installer wrote, so it is still installed and still loaded. Remove it by hand."
    return 0
  elif [ -e "$dst" ] || [ -L "$dst" ]; then
    echo "  left alone $dst"
    return 0
  fi
  rm -f "$STATE/copy-$kind.sum"
}

MD_REAL=""; MD_SNAP=""; MD_NEW=""; MD_TMP=""; MD_CUR=""; MD_BACKUP=""
cleanup() {
  local f
  for f in "$MD_SNAP" "$MD_NEW" "$MD_TMP"; do
    [ -z "$f" ] || rm -f "$f"
  done
}
trap cleanup EXIT
trap 'exit 130' HUP INT TERM

resolve() {
  local p="$1" t n=0
  while [ -L "$p" ]; do
    n=$((n + 1)); [ "$n" -le 40 ] || return 1
    t="$(readlink "$p")"
    case "$t" in /*) p="$t" ;; *) p="$(dirname "$p")/$t" ;; esac
  done
  # -P: a logical cd would fold "link/.." away before the link is followed
  t="$(cd -P "$(dirname "$p")" && pwd -P)" || return 1
  printf '%s\n' "$t/$(basename "$p")"
}

md_open() {
  [ -f "$md" ] && [ -r "$md" ] || return 1
  [ -z "$MD_SNAP" ] || return 0
  MD_REAL="$(resolve "$md")" || return 1
  MD_SNAP="$(mktemp "${TMPDIR:-/tmp}/ai-tools-md.XXXXXX")" || { MD_SNAP=""; return 1; }
  MD_NEW="$(mktemp "${TMPDIR:-/tmp}/ai-tools-md.XXXXXX")" || { rm -f "$MD_SNAP"; MD_SNAP=""; MD_NEW=""; return 1; }
  if ! { cp -p "$MD_REAL" "$MD_SNAP" && cmp -s "$MD_REAL" "$MD_SNAP"; }; then
    rm -f "$MD_SNAP" "$MD_NEW"; MD_SNAP=""; MD_NEW=""
    return 1
  fi
  MD_CUR="$MD_SNAP"
}

md_writable() { [ -w "$MD_REAL" ] && [ -w "$(dirname "$MD_REAL")" ]; }

md_ends_with_newline() { [ -z "$(tail -c1 "$MD_CUR")" ]; }

free_backup_path() {
  local b="$1.bak-$STAMP" n=0
  while [ -e "$b" ] || [ -L "$b" ]; do n=$((n + 1)); b="$1.bak-$STAMP-$n"; done
  printf '%s\n' "$b"
}

md_abort() {
  [ -z "$MD_TMP" ] || rm -f "$MD_TMP"
  MD_TMP=""
  echo "  NOT changing $md: $1"
  return 1
}

md_commit() {
  MD_TMP="$(mktemp "$MD_REAL.ai-tools.XXXXXX")" || { MD_TMP=""; md_abort "no file can be written beside it."; return 1; }
  if ! { cp -p "$MD_SNAP" "$MD_TMP" && cat "$MD_NEW" > "$MD_TMP" && cmp -s "$MD_NEW" "$MD_TMP"; }; then
    md_abort "the new content could not be written."; return 1
  fi
  if ! cmp -s "$MD_SNAP" "$MD_REAL"; then
    md_abort "it changed while this installer was running. Run this again."; return 1
  fi
  MD_BACKUP="$(free_backup_path "$md")"
  if ! { cp -p "$MD_SNAP" "$MD_BACKUP" && cmp -s "$MD_SNAP" "$MD_BACKUP"; }; then
    rm -f "$MD_BACKUP"
    md_abort "its backup could not be written to $MD_BACKUP."; return 1
  fi
  echo "  backup of $md: $MD_BACKUP"
  # mv onto the resolved path: CLAUDE.md is often a symlink into a dotfiles repo and must stay one
  if ! mv -f "$MD_TMP" "$MD_REAL"; then
    md_abort "the write failed. Nothing was lost: the backup is $MD_BACKUP."; return 1
  fi
  MD_TMP=""
  MD_CUR="$MD_NEW"
}

FENCE='
  function fenced() {
    if (fence == "") {
      if ($0 ~ /^```/) fence = "`"
      else if ($0 ~ /^~~~/) fence = "~"
      else return 0
      fence_at = NR
      return 1
    }
    if ((fence == "`" && $0 ~ /^```/) || (fence == "~" && $0 ~ /^~~~/)) fence = ""
    return 1
  }'

remove_dispatch_block() {
  md_open || return 0
  local state nl=1
  md_ends_with_newline || nl=0
  state="$(AI_TOOLS_OUT="$MD_NEW" LC_ALL=C awk -v s="$start" -v e="$end" -v h="$DISPATCH_HEADING" \
    -v max="$DISPATCH_MAX_LINES" -v nl="$nl" "$FENCE"'
    function refuse(kind, n) { if (why == "") { why = kind; at = n } }
    { line[NR] = $0 }
    index($0, s) == 1 || index($0, e) == 1 { markers = 1 }
    fenced() { next }
    index($0, s) == 1 { if (open) refuse("pair", open); open = NR; heading = 0; next }
    index($0, e) == 1 {
      if (!open) refuse("pair", NR)
      else if (NR - open + 1 > max || !heading) refuse("guard", open)
      else for (i = open; i <= NR; i++) drop[i] = 1
      open = 0; blocks++; next
    }
    open && $0 == h { heading = 1 }
    END {
      if (!markers) { print "none"; exit }
      if (fence != "") { print "fence " fence_at; exit }
      if (open) refuse("pair", open)
      if (why != "") { print why " " at; exit }
      if (!blocks) { print "none"; exit }
      for (i = 1; i <= NR; i++)
        if (!(i in drop)) printf "%s%s", line[i], ((i == NR && !nl) ? "" : "\n") > ENVIRON["AI_TOOLS_OUT"]
      print "ok"
    }' "$MD_CUR")"
  case "$state" in
    none) ;;
    ok)
      if ! md_writable; then echo "  NOT changing $md: it is not writable. The legacy ai-tools:dispatch block is still in it."; return 0; fi
      if md_commit; then echo "  removed the legacy agent-dispatch block from $md"; fi ;;
    fence\ *)
      echo "  NOT changing $md: the code fence opened on line ${state#fence } is never closed (unbalanced fence),"
      echo "  so a real ai-tools:dispatch block cannot be told from a quoted one. Remove the block by hand." ;;
    guard\ *)
      echo "  NOT changing $md: the ai-tools:dispatch block at line ${state#guard } is longer than $DISPATCH_MAX_LINES lines"
      echo "  or has no \"$DISPATCH_HEADING\" line, so it is not the block this installer wrote. Remove it by hand." ;;
    *)
      echo "  NOT changing $md: the ai-tools:dispatch markers do not pair up (line ${state#pair })."
      echo "  Delete the old block by hand, or fix its markers and run this again." ;;
  esac
}

grill_range() {
  LC_ALL=C awk -v h="$GRILL_HEADING" -v marker="${start%%:start*}" "$FENCE"'
    index($0, h) == 1 { seen = 1 }
    fenced() { next }
    !first && index($0, h) == 1 { first = NR; next }
    first && !last && (/^##? / || index($0, marker) == 1) { last = NR - 1 }
    END {
      if (fence != "") { if (seen) print "unbalanced", fence_at; exit }
      if (first) print first, (last ? last : NR)
    }' "$MD_CUR"
}

report_grill_section() {
  md_open || return 0
  local range; range="$(grill_range)"
  case "$range" in
    "") ;;
    unbalanced\ *)
      echo "  $md still has an old \"$GRILL_HEADING\" heading, and the code fence opened on line ${range#* } is never closed."
      echo "  The section contradicts the single approval card. Remove it by hand." ;;
    *)
      echo "  $md still has the old \"$GRILL_HEADING\" section (lines ${range% *}-${range#* })."
      echo "  It contradicts the single approval card. Remove it with:"
      echo "    bash $(sq "$DIR/install.sh") --retire-grill-block" ;;
  esac
}

report_workflow_opt_in() {
  md_open || return 0
  LC_ALL=C grep -qF 'explicit opt-in per task' "$MD_CUR" || return 0
  if LC_ALL=C grep -qF "$OPT_IN_SENTENCE" "$MD_CUR"; then return 0; fi
  echo "  Optional: $md asks for an explicit opt-in per task before a workflow. You may append:"
  echo "    $OPT_IN_SENTENCE"
}

retire_grill_block() {
  if ! [ -f "$md" ]; then echo "No $md: nothing to retire."; return 0; fi
  if ! md_open || ! md_writable; then echo "Cannot read and write $md: nothing changed." >&2; return 1; fi
  local range first last nl=1
  range="$(grill_range)"
  case "$range" in
    "") echo "No \"$GRILL_HEADING\" section in $md: nothing to retire."; return 0 ;;
    unbalanced\ *)
      echo "Refusing: the code fence opened on line ${range#* } of $md is never closed (unbalanced fence)," >&2
      echo "so the end of the \"$GRILL_HEADING\" section cannot be found. Nothing changed; remove the section by hand." >&2
      return 1 ;;
  esac
  first="${range% *}"; last="${range#* }"
  if [ $((last - first + 1)) -gt "$GRILL_MAX_LINES" ] ||
     ! LC_ALL=C awk -v a="$first" -v b="$last" 'NR >= a && NR <= b && /grill-with-ui/ { found = 1 } END { exit !found }' "$MD_CUR"; then
    echo "Refusing: lines $first-$last of $md do not look like the kit's grill section" >&2
    echo "(it must mention grill-with-ui and be at most $GRILL_MAX_LINES lines). Nothing changed; edit it by hand." >&2
    return 1
  fi
  md_ends_with_newline || nl=0
  LC_ALL=C awk -v a="$first" -v b="$last" -v nl="$nl" '
    NR < a || NR > b { if (kept) print prev; prev = $0; kept = 1 }
    END { if (kept) printf "%s%s", prev, ((NR > b && !nl) ? "" : "\n") }' "$MD_CUR" > "$MD_NEW"
  md_commit || return 1
  echo "Removed the \"$GRILL_HEADING\" section (lines $first-$last, $((last - first + 1)) lines) from $md."
}

check_link() {
  if links_here "$2" "$1"; then echo "OK $2"; return 0; fi
  if [ -e "$2" ] || [ -L "$2" ]; then echo "DRIFT $2"; else echo "MISSING $2"; fi
  return 1
}

check_placed() {
  local src="$1" dst="$2"
  if links_here "$dst" "$src" || same_copy "$src" "$dst"; then echo "OK $dst"; return 0; fi
  echo "DRIFT $dst"; return 1
}

check_install() {
  local rc=0 a
  for a in "$DIR"/agents/*.md; do check_link "$a" "$CLAUDE_DIR/agents/$(basename "$a")" || rc=1; done
  check_link "$DIR/skills/architect" "$CLAUDE_DIR/skills/architect" || rc=1
  check_placed "$RULE_SRC" "$RULE_DST" || rc=1
  check_placed "$WORKFLOW_SRC" "$WORKFLOW_DST" || rc=1
  check_link "$DIR/bin/crew-cost" "$CLAUDE_DIR/bin/crew-cost" || rc=1
  check_link "$DIR/bin/crew-cost" "$BINDIR/crew-cost" || rc=1
  [ "$rc" = 0 ] || echo "Re-run: bash $(sq "$DIR/install.sh")"
  return "$rc"
}

uninstall() {
  local a
  echo "Uninstalling ai-team from $CLAUDE_DIR ..."
  for a in "$DIR"/agents/*.md; do drop_link "$CLAUDE_DIR/agents/$(basename "$a")" "$a"; done
  clear_retired report
  drop_link "$CLAUDE_DIR/skills/architect" "$DIR/skills/architect"
  drop_placed rules "$RULE_SRC" "$RULE_DST"
  drop_placed workflow "$WORKFLOW_SRC" "$WORKFLOW_DST"
  drop_link "$CLAUDE_DIR/bin/crew-cost" "$DIR/bin/crew-cost"
  drop_link "$BINDIR/crew-cost" "$DIR/bin/crew-cost"
  rmdir "$STATE" 2>/dev/null || true
  remove_dispatch_block
  echo "Done. manual-qa belongs to qa/ and was left alone."
}

case "${1:-}" in
  "") ;;
  --uninstall) uninstall; exit 0 ;;
  --check) check_install; exit $? ;;
  --retire-grill-block) retire_grill_block; exit $? ;;
  *) echo "unknown argument '$1' (use --uninstall, --check or --retire-grill-block)" >&2; exit 2 ;;
esac

mkdir -p "$CLAUDE_DIR"/{agents,bin,skills,rules,workflows}

echo "Installing ai-team into $CLAUDE_DIR ..."
clear_retired quiet

for a in "$DIR"/agents/*.md; do
  link "$a" "$CLAUDE_DIR/agents/$(basename "$a")"
done
link "$DIR/skills/architect" "$CLAUDE_DIR/skills/architect"
place rules "$RULE_SRC" "$RULE_DST"
place workflow "$WORKFLOW_SRC" "$WORKFLOW_DST"

chmod +x "$DIR/bin/crew-cost"
link "$DIR/bin/crew-cost" "$CLAUDE_DIR/bin/crew-cost"

mkdir -p "$BINDIR"
set_aside "$BINDIR/crew-cost" "$DIR/bin/crew-cost"
ln -s "$DIR/bin/crew-cost" "$BINDIR/crew-cost"
echo "  put crew-cost in $BINDIR"
case ":$PATH:" in
  *":$BINDIR:"*) ;;
  *) echo "  NOTE: $BINDIR is not on your PATH. Add this to your shell rc:"
     echo "        export PATH=$(sq "$BINDIR"):\"\$PATH\""
     echo "        (until then, use the full path: $BINDIR/crew-cost)" ;;
esac

remove_dispatch_block
report_grill_section
report_workflow_opt_in

# The agents reach for these before they read anything. Missing ones aren't fatal —
# the agent just falls back to reading files, which is slower and costs more tokens.
# Report only; installing is the bootstrap installer's job.
have() { command -v "$1" >/dev/null 2>&1; }
echo
echo "Toolchain the crew uses to avoid reading files:"
MISSING=0
check() { if have "$1" || { [ "$1" = ast-grep ] && have sg; }; then echo "  ✓ $1 — $2"; else echo "  ✗ $1 — $2"; MISSING=1; fi; }
check rg        "ripgrep; one search instead of one Read"
check ast-grep  "structural search for symbols, routes and call sites"
check codegraph "symbols + callers + call paths in one call"
check graphify  "relations that cross files and apps"
check mempalace "cross-session memory, so nothing is re-derived next session"
if [ "$MISSING" = 1 ]; then
  echo "  → install every missing one in a single idempotent pass:"
  echo "      bash $(sq "$(dirname "$DIR")/bootstrap/skills/bootstrap/setup-env.sh")"
  echo "    (that script installs only what's absent, and is safe to re-run)"
fi

cat <<DONE

Done. Next:
  1. Restart Claude Code (and any open T3 Code thread) so the rule, the skill and the agents load.
  2. Say what you need. The lane rule in $RULE_DST picks how much process it gets:
       a clear change                          → Direct: done in the main thread, checks run, no agents
       a bounded change, one real decision     → Brief: one paragraph you can veto, then engineer + reviewer
       open decisions, or a risk surface       → Plan: the architect skill plans, you approve one card,
                                                 the build-plan workflow builds and returns evidence
       "test this / check it works"            → qa-run skill → manual-qa (install qa/)
       "write tests"  → engineer               "review this" → reviewer (+ security-reviewer on a risk surface)
  3. After a session, run \`crew-cost\` in the repo to see what each agent type cost in tokens
     (counts, no prices; \`crew-cost <transcript.jsonl>\` for another session, --json for machines).

Installed: the agents in team/agents/, the architect skill, the lane rule and /build-plan.
Links follow a git pull; a copied file does not. After a pull run this; it prints DRIFT for a
stale copy, and re-running the installer refreshes it:
  bash $(sq "$DIR/install.sh") --check

Optional, not bundled: outside T3 Code the architect asks its questions through the grill-with-ui
skill (browser cards) or grill-me (terminal) when one is installed, else through plain question cards.

Requirements: Claude Code. No MCP is required; every agent uses what is connected and skips the rest.
DONE
