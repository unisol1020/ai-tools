#!/bin/sh
# Runs every */install.sh against a throwaway HOME: install twice, then each --uninstall,
# plus the team installer's upgrade, copy-mode, --check and --retire-grill-block paths.
# `claude`, `codegraph`, `graphify` and `npx` are shimmed to no-ops, so nothing real runs.
set -u
unset AI_TOOLS_COPY

REPO=$(cd "$(dirname "$0")/.." && pwd -P)
TMP=$(mktemp -d "${TMPDIR:-/tmp}/ai-tools-install.XXXXXX")
TMP=$(cd "$TMP" && pwd -P)
trap 'rm -rf "$TMP"' EXIT
H="$TMP/home"; C="$H/.claude"; S="$C/settings.json"; MD="$C/CLAUDE.md"; SHIM="$TMP/shim"
fail=0

ok()   { name=$1; shift; if "$@" >/dev/null 2>&1; then echo "PASS  $name"; else echo "FAIL  $name"; fail=1; fi; }
skip() { echo "SKIP  $1"; }
links_to() { [ -L "$1" ] && [ "$(readlink "$1")" = "$2" ]; }
hook_count() { jq -r --arg s "$1" '[.hooks[]?[]?.hooks[]?.command // ""] | map(select(contains($s))) | length' "$S" 2>/dev/null; }
run_installer() { HOME="$H" CLAUDE_CONFIG_DIR="$C" GIT_CONFIG_GLOBAL="$TMP/gitconfig" PATH="$SHIM:$PATH" bash "$@"; }
install_all() {
  rc=0
  for f in "$REPO"/*/install.sh; do
    t=$(basename "$(dirname "$f")")
    [ "$t" = tests ] && continue
    if run_installer "$f" > "$TMP/log-$t.txt" 2>&1; then echo "PASS  $t/install.sh exits 0 ($1 run)"
    else echo "FAIL  $t/install.sh exits 0 ($1 run)"; sed 's/^/        /' "$TMP/log-$t.txt" | tail -n 15; rc=1; fi
  done
  return $rc
}
kit() { h=$1; shift; env HOME="$h" CLAUDE_CONFIG_DIR="$h/.claude" GIT_CONFIG_GLOBAL="$TMP/gitconfig" PATH="$SHIM:$PATH" "$@"; }
is_copy() { [ ! -L "$1" ] && [ -f "$1" ] && cmp -s "$1" "$2"; }
backups() { ls "$1".bak-* 2>/dev/null | wc -l | tr -d ' '; }
lines() { wc -l < "$1" | tr -d ' '; }
backups_like() { n=0; for b in "$1".bak-*; do cmp -s "$b" "$2" && n=$((n + 1)); done; echo "$n"; }
kit_backups() { ls -d "$1"/.ai-tools/backup/*/"$2" 2>/dev/null | wc -l | tr -d ' '; }
no_twins() { test -z "$(find "$@" -name '*.bak-*' -print 2>/dev/null)"; }
mode() { ls -l "$1" | cut -c 1-10; }
RETIRED_NAMES="architect automation-qa backend-engineer frontend-engineer backend-reviewer frontend-reviewer backend-investigator frontend-investigator"
retired_links() { for a in $RETIRED_NAMES; do [ -L "$1/agents/$a.md" ] && printf ' %s' "$a"; done; }
has_uninstall() { [ -f "$REPO/$1/install.sh" ] && grep -q -- '--uninstall' "$REPO/$1/install.sh"; }

mkdir -p "$SHIM" "$C"
for c in claude codegraph graphify npx; do printf '#!/bin/sh\nexit 0\n' > "$SHIM/$c"; chmod +x "$SHIM/$c"; done
printf '{\n  "model": "sonnet",\n  "ultracode": true,\n  "effortLevel": "xhigh",\n  "hooks": {"Stop": [{"hooks": [{"type": "command", "command": "echo keep-me"}]}]}\n}\n' > "$S"

mkdir -p "$C/skills" "$C/agents"
ln -s "$REPO/qa/skills/playwright-qa" "$C/skills/playwright-qa"

TEAM="$REPO/team/install.sh"
RULE="$REPO/team/rules/ai-tools.md"; WF="$REPO/team/skills/architect/workflows/build-plan.js"
ln -s "$REPO/team/agents/backend-engineer.md" "$C/agents/backend-engineer.md"
ln -s "$REPO/team/agents/architect.md" "$C/agents/architect.md"
echo "my own automation-qa notes" > "$C/agents/automation-qa.md"
echo "my own reviewer agent" > "$C/agents/reviewer.md"
echo "my own scout notes" > "$TMP/my-scout.md"; cp "$TMP/my-scout.md" "$TMP/my-scout.orig"
ln -s "$TMP/my-scout.md" "$C/agents/scout.md"
echo "my own agent" > "$TMP/my-agent.md"
ln -s "$TMP/my-agent.md" "$C/agents/my-agent.md"
ln -s "$TMP/my-agent.md" "$C/agents/frontend-engineer.md"
printf 'A paragraph I wrote by hand.\n\n' > "$TMP/md-foreign"
cat > "$TMP/md-block" <<'BLOCK'
<!-- ai-tools:dispatch:start -->
## Agent dispatch (ai-tools)
- "test this" goes to the qa-run skill
- "plan this" goes to the architect
<!-- ai-tools:dispatch:end -->
BLOCK
printf '\n' > "$TMP/md-gap"
cat > "$TMP/md-grill" <<'GRILL'
## Grill, don't poll (requirements for any plan / feature / non-trivial change)

Gather requirements with the `grill-with-ui` skill, never a batch of polls.

- Seed it with the target solution.
- Fall back to a poll only when no grill skill is installed.

### In T3 Code: grill in T3's question UI

- One round is one question call.
- Close on the agreed end solution.

GRILL
cat > "$TMP/md-comments" <<'COMMENTS'
## Code comments (all projects)

Write almost no comments.
COMMENTS
cat "$TMP/md-foreign" "$TMP/md-block" "$TMP/md-gap" "$TMP/md-grill" "$TMP/md-comments" > "$MD"
chmod 640 "$MD"; cp "$MD" "$TMP/md-seed"
cat "$TMP/md-foreign" "$TMP/md-gap" "$TMP/md-grill" "$TMP/md-comments" > "$TMP/md-after-install"
cat "$TMP/md-foreign" "$TMP/md-gap" "$TMP/md-comments" > "$TMP/md-after-retire"

cp "$S" "$TMP/settings-before-bootstrap"
run_installer "$REPO/bootstrap/install.sh" > "$TMP/bootstrap.txt" || fail=1
ok "default bootstrap preserves all settings" cmp -s "$S" "$TMP/settings-before-bootstrap"
ok "default bootstrap leaves hooks alone" test ! -L "$C/hooks/bootstrap-check.sh"
mkdir -p "$TMP/custom/.claude/skills/bootstrap"
echo custom > "$TMP/custom/.claude/skills/bootstrap/SKILL.md"
if kit "$TMP/custom" bash "$REPO/bootstrap/install.sh" > "$TMP/bootstrap-conflict.txt" 2>&1; then
  echo "FAIL  bootstrap accepted a conflicting skill"
  fail=1
fi
ok "bootstrap keeps a custom skill" grep -qx custom "$TMP/custom/.claude/skills/bootstrap/SKILL.md"

install_all first || fail=1
ok "qa: stale playwright-qa link removed" test ! -L "$C/skills/playwright-qa"
ok "qa: references installed with qa-run" test -f "$C/skills/qa-run/references/native.md"

ok "settings.json parses" jq . "$S"
ok "foreign Stop hook survives install" test "$(hook_count 'echo keep-me')" = 1
ok "model setting survives install" test "$(jq -r .model "$S")" = sonnet

n=0; bad=""
for a in "$REPO"/team/agents/*.md; do
  n=$((n + 1)); links_to "$C/agents/$(basename "$a")" "$a" || bad="$bad $(basename "$a")"
done
ok "team: all $n agents symlinked into the repo${bad:+ (missing:$bad)}" test -z "$bad"
ok "team: dangling links to retired agents cleared" test ! -L "$C/agents/backend-engineer.md" -a ! -L "$C/agents/architect.md"
ok "team: a real file named like a retired agent is intact" test "$(cat "$C/agents/automation-qa.md")" = "my own automation-qa notes"
ok "team: a link to a retired agent's file that I own elsewhere is left in place" links_to "$C/agents/frontend-engineer.md" "$TMP/my-agent.md"
ok "team: a real reviewer.md was moved aside, not deleted" test "$(cat "$C"/.ai-tools/backup/*/agents/reviewer.md 2>/dev/null)" = "my own reviewer agent"
ok "team: no backup is left in a directory Claude Code scans" no_twins "$C/agents" "$C/skills" "$C/rules" "$C/workflows"
ok "team: the backup's full path is printed" grep -qF "kept what was at $C/agents/reviewer.md as $C/.ai-tools/backup/" "$TMP/log-team.txt"
ok "team: my own link at a kit agent name is replaced and reported" grep -qxF "  replaced link $C/agents/scout.md -> $TMP/my-scout.md" "$TMP/log-team.txt"
ok "team: the file that link pointed at is byte-identical" cmp -s "$TMP/my-scout.md" "$TMP/my-scout.orig"
ok "team: my own link at a non-kit name survives install" links_to "$C/agents/my-agent.md" "$TMP/my-agent.md"
ok "team: lane rule installed as a copy of the repo file" is_copy "$C/rules/ai-tools.md" "$RULE"
ok "team: build-plan workflow symlinked" links_to "$C/workflows/build-plan.js" "$WF"
ok "qa: manual-qa agent symlinked" links_to "$C/agents/manual-qa.md" "$REPO/qa/agents/manual-qa.md"
ok "memory: memory-curator agent symlinked" links_to "$C/agents/memory-curator.md" "$REPO/memory/agents/memory-curator.md"

for s in bootstrap/skills/bootstrap qa/skills/qa-run tickets/skills/ticket team/skills/architect \
         morning/skills/morning morning/skills/review-prs memory/skills/evolve worktree-graphs/skills/worktree-graphs; do
  ok "skill $(basename "$s") symlinked" links_to "$C/skills/$(basename "$s")" "$REPO/$s"
done
if [ -d "$REPO/handoff/skills/handoff" ]; then ok "skill handoff symlinked" links_to "$C/skills/handoff" "$REPO/handoff/skills/handoff"
else skip "skill handoff symlinked (handoff/ not in repo)"; fi

for b in worktree-graphs/bin/graphs memory/bin/agent-memory team/bin/crew-cost qa/bin/simlease; do
  ok "bin $(basename "$b") symlinked into ~/.claude/bin" links_to "$C/bin/$(basename "$b")" "$REPO/$b"
  ok "bin $(basename "$b") symlinked into ~/.local/bin" links_to "$H/.local/bin/$(basename "$b")" "$REPO/$b"
done
for h in "$REPO"/handoff/hooks/*.sh; do
  [ -e "$h" ] || { skip "handoff hooks symlinked (handoff/ not in repo)"; break; }
  ok "hook $(basename "$h") symlinked" links_to "$C/hooks/$(basename "$h")" "$h"
done

ok "no bootstrap reminder by default" test "$(hook_count 'bootstrap-check.sh')" = 0
run_installer "$REPO/bootstrap/install.sh" --nudge > "$TMP/bootstrap-opt-in.txt"
run_installer "$REPO/bootstrap/install.sh" --nudge >> "$TMP/bootstrap-opt-in.txt"
ok "explicit bootstrap reminder linked" links_to "$C/hooks/bootstrap-check.sh" "$REPO/bootstrap/hooks/bootstrap-check.sh"
ok "explicit bootstrap reminder registered once" test "$(hook_count 'bootstrap-check.sh')" = 1
ok "graphs ensure hook wired once with matcher startup|resume" \
  test "$(hook_count 'ensure >/dev/null')" = 1 -a "$(jq -r '[.hooks.SessionStart[]? | select(any(.hooks[]?; (.command // "") | contains("graphs"))) | .matcher] | .[0]' "$S")" = 'startup|resume'
ok "no additional unlocked codegraph sync" test "$(hook_count '" sync')" = 0
for ev in session-start subagent-start subagent-stop; do
  ok "agent-memory $ev hook wired once" test "$(hook_count "agent-memory\" $ev")" = 1
done
ok "team: legacy dispatch block removed from CLAUDE.md" test "$(grep -c 'ai-tools:dispatch' "$MD")" = 0
ok "team: hand-written CLAUDE.md text byte-identical to the seed" cmp -s "$MD" "$TMP/md-after-install"
ok "team: CLAUDE.md backed up once, byte-identical to the original" test "$(backups "$MD")" = 1 -a "$(backups_like "$MD" "$TMP/md-seed")" = 1
ok "team: the CLAUDE.md backup path is printed before the edit" awk -v p="backup of $MD: $MD.bak-" 'index($0, p) { b = NR } /removed the legacy/ { r = NR } END { exit !(b && r && b < r) }' "$TMP/log-team.txt"
ok "team: CLAUDE.md keeps its mode" test "$(mode "$MD")" = "-rw-r-----"
g1=$(( $(lines "$TMP/md-foreign") + $(lines "$TMP/md-gap") + 1 )); g2=$(( g1 + $(lines "$TMP/md-grill") - 1 ))
ok "team: install log names the grill section's lines $g1-$g2" grep -q "lines $g1-$g2" "$TMP/log-team.txt"
ok "team: install log points at --retire-grill-block" grep -q -- '--retire-grill-block' "$TMP/log-team.txt"
ok "team --check exits 0" kit "$H" bash "$TEAM" --check
ok "global git excludes gained the project-tier line" grep -qxF '.claude/agent-memory-local/' "$H/.gitignore_global"
ok "real ~/.gitconfig untouched" test ! -e "$H/.gitconfig"

cp "$S" "$TMP/after-first.json"; cp "$MD" "$TMP/after-first.md"
install_all second || fail=1
ok "second run leaves settings.json byte-identical" cmp -s "$S" "$TMP/after-first.json"
ok "second run leaves CLAUDE.md byte-identical" cmp -s "$MD" "$TMP/after-first.md"
ok "second run writes no new backup" test "$(backups "$MD")" = 1 -a "$(kit_backups "$C" agents/reviewer.md)" = 1 -a "$(kit_backups "$C" rules/ai-tools.md)" = 0
ok "config: a plain install keeps an existing ultracode and effortLevel" test "$(jq -c '[.ultracode, .effortLevel]' "$S")" = '[true,"xhigh"]'
run_installer "$REPO/config/install.sh" --force-keys ultracode,effortLevel > "$TMP/log-config-force-keys.txt" 2>&1; rc=$?
ok "config --force-keys exits 0" test "$rc" = 0
ok "config --force-keys takes the preset's ultracode and effortLevel" test "$(jq -c '[.ultracode, .effortLevel]' "$S")" = '[false,"high"]'
ok "config --force-keys prints each forced change" test "$(grep -c -e '^  ~ ultracode: true -> false$' -e '^  ~ effortLevel: "xhigh" -> "high"$' "$TMP/log-config-force-keys.txt")" = 2
ok "config --force-keys leaves model and the foreign Stop hook alone" test "$(jq -r .model "$S")" = sonnet -a "$(hook_count 'echo keep-me')" = 1
run_installer "$REPO/config/install.sh" --bogus > /dev/null 2>&1; rc=$?
ok "config: an unknown flag is refused" test "$rc" = 2
H8="$TMP/home8"; mkdir -p "$H8/.claude"; echo '{"model": "sonnet"}' > "$H8/.claude/settings.json"; cp "$H8/.claude/settings.json" "$TMP/settings-8"
kit "$H8" bash "$REPO/config/install.sh" --force-keys nosuchkey > /dev/null 2>&1; rc=$?
ok "config: a refused --force-keys name exits 1, changes nothing and leaves no backup" test "$rc" = 1 -a "$(backups "$H8/.claude/settings.json")" = 0 -a "$(cmp "$H8/.claude/settings.json" "$TMP/settings-8" 2>&1)" = ""

H2="$TMP/home2"; C2="$H2/.claude"
ok "team copy mode: install exits 0 with no ~/.claude at all" kit "$H2" AI_TOOLS_COPY="rules workflow" bash "$TEAM"
ok "team copy mode: the rule is a copy of the repo file" is_copy "$C2/rules/ai-tools.md" "$RULE"
ok "team copy mode: the workflow is a copy of the repo file" is_copy "$C2/workflows/build-plan.js" "$WF"
ok "team copy mode: --check exits 0" kit "$H2" bash "$TEAM" --check
ok "team: no CLAUDE.md is created when there was none" test ! -e "$C2/CLAUDE.md"
echo "x" >> "$C2/rules/ai-tools.md"
kit "$H2" bash "$TEAM" --check > "$TMP/log-check-drift.txt" 2>&1; rc=$?
ok "team copy mode: --check exits 1 and names the drifted rule" test "$rc" = 1 -a "$(grep -c "^DRIFT $C2/rules/ai-tools.md" "$TMP/log-check-drift.txt")" = 1
ok "team copy mode: a re-install refreshes the drifted copy" kit "$H2" AI_TOOLS_COPY="rules workflow" bash "$TEAM"
edited_rule_backed_up() { { cat "$RULE"; echo x; } | cmp -s - "$C2"/.ai-tools/backup/*/rules/ai-tools.md; }
ok "team copy mode: the edited copy was kept as one backup outside rules/" test "$(kit_backups "$C2" rules/ai-tools.md)" = 1 -a "$(ls "$C2/rules")" = ai-tools.md
ok "team copy mode: that backup is the edited copy, byte for byte" edited_rule_backed_up
ok "team copy mode: --check is clean after the refresh" kit "$H2" bash "$TEAM" --check
ok "team link mode: AI_TOOLS_COPY='' installs" kit "$H2" AI_TOOLS_COPY= bash "$TEAM"
ok "team link mode: the rule links into the repo" links_to "$C2/rules/ai-tools.md" "$RULE"
ok "team link mode: the workflow links into the repo" links_to "$C2/workflows/build-plan.js" "$WF"
ok "team link mode: --check exits 0" kit "$H2" bash "$TEAM" --check
kit "$H2" AI_TOOLS_COPY=rule bash "$TEAM" > /dev/null 2>&1; rc=$?
ok "team: an unknown AI_TOOLS_COPY word is refused" test "$rc" = 2
H10="$TMP/home10"; C10="$H10/.claude"
ok "team: AI_TOOLS_COPY split by a tab installs" kit "$H10" AI_TOOLS_COPY="$(printf 'rules\tworkflow')" bash "$TEAM"
ok "team: AI_TOOLS_COPY split by a tab copies the rule" is_copy "$C10/rules/ai-tools.md" "$RULE"
ok "team: AI_TOOLS_COPY split by a tab copies the workflow" is_copy "$C10/workflows/build-plan.js" "$WF"
mkdir -p "$TMP/cwd-relative"
(cd "$TMP/cwd-relative" && env HOME="$H10" CLAUDE_CONFIG_DIR=rel/.claude GIT_CONFIG_GLOBAL="$TMP/gitconfig" bash "$TEAM") > /dev/null 2>&1; rc=$?
ok "team: a relative CLAUDE_CONFIG_DIR is refused and nothing is created" test "$rc" = 2 -a -z "$(ls -A "$TMP/cwd-relative")"

printf 'Mine.\n\n%s\n- an old bullet\n' '<!-- ai-tools:dispatch:start -->' > "$C2/CLAUDE.md"; cp "$C2/CLAUDE.md" "$TMP/md-unbalanced"
kit "$H2" bash "$TEAM" > "$TMP/log-unbalanced.txt" 2>&1
ok "team: a start marker with no end marker leaves CLAUDE.md byte-identical" cmp -s "$C2/CLAUDE.md" "$TMP/md-unbalanced"
ok "team: the refusal writes no backup and names line 3" test "$(backups "$C2/CLAUDE.md")" = 0 -a "$(grep -c 'line 3' "$TMP/log-unbalanced.txt")" = 1
cat "$TMP/md-block" "$TMP/md-gap" "$TMP/md-block" > "$C2/CLAUDE.md"; printf 'tail without a newline' >> "$C2/CLAUDE.md"
kit "$H2" bash "$TEAM" > /dev/null 2>&1
ok "team: two dispatch blocks are both removed, a missing final newline is kept" test "$(cat "$C2/CLAUDE.md"; echo .)" = "$(printf '\ntail without a newline.')"

attempt() { cp "$C2/CLAUDE.md" "$TMP/md-before"; nb=$(backups "$C2/CLAUDE.md"); kit "$H2" "$@" > "$TMP/log-attempt.txt" 2>&1; rc=$?; }
untouched() { cmp -s "$C2/CLAUDE.md" "$TMP/md-before" && test "$(backups "$C2/CLAUDE.md")" = "$nb"; }
S_MARK='<!-- ai-tools:dispatch:start -->'; E_MARK='<!-- ai-tools:dispatch:end -->'
printf 'Mine.\n%s\n## Agent dispatch (ai-tools)\n%s\n' "$E_MARK" "$S_MARK" > "$C2/CLAUDE.md"
attempt bash "$TEAM"
ok "team: an end marker before a start marker changes nothing" untouched
{ cat "$TMP/md-foreign"; echo '```html'; cat "$TMP/md-block"; echo '```'; echo '~~~'; cat "$TMP/md-block"; echo '~~~'; } > "$C2/CLAUDE.md"
attempt bash "$TEAM"
ok "team: dispatch markers quoted inside a backtick or tilde fence are not a block" untouched
{ cat "$TMP/md-foreign"; echo '```'; cat "$TMP/md-block" "$TMP/md-comments"; } > "$C2/CLAUDE.md"
attempt bash "$TEAM"
ok "team: an unclosed fence before the dispatch markers changes nothing" untouched
ok "team: that refusal says the fence is unbalanced" grep -q 'unbalanced fence' "$TMP/log-attempt.txt"
{ echo "$S_MARK"; echo '## Agent dispatch (ai-tools)'; i=0; while [ $i -lt 300 ]; do echo "- my own line $i"; i=$((i + 1)); done; echo "$E_MARK"; } > "$C2/CLAUDE.md"
attempt bash "$TEAM"
ok "team: markers around 300 lines change nothing" untouched
ok "team: that refusal names the 40-line limit" grep -q 'longer than 40 lines' "$TMP/log-attempt.txt"
printf '%s\n- notes of mine between the markers\n%s\n' "$S_MARK" "$E_MARK" > "$C2/CLAUDE.md"
attempt bash "$TEAM"
ok "team: a marked block without the dispatch heading changes nothing" untouched
{ printf 'caf\351 notes\n\n'; cat "$TMP/md-block"; } > "$C2/CLAUDE.md"; printf 'caf\351 notes\n\n' > "$TMP/md-latin1"
attempt LC_ALL=en_US.UTF-8 bash "$TEAM"
ok "team: a Latin-1 byte in CLAUDE.md does not stop the install" test "$rc" = 0
ok "team: the dispatch block is removed around the Latin-1 byte" cmp -s "$C2/CLAUDE.md" "$TMP/md-latin1"
echo 'Workflows need my explicit opt-in per task.' > "$C2/CLAUDE.md"
attempt bash "$TEAM"
ok "team: the opt-in sentence is offered when CLAUDE.md demands an opt-in" grep -q 'You may append' "$TMP/log-attempt.txt"
sed -n '/You may append/{n;s/^ *//;p;}' "$TMP/log-attempt.txt" >> "$C2/CLAUDE.md"
attempt bash "$TEAM"
ok "team: the opt-in sentence is not offered again once appended" test "$(lines "$C2/CLAUDE.md")" = 2 -a "$(grep -c 'You may append' "$TMP/log-attempt.txt")" = 0

H9="$TMP/home9"; mkdir -p "$H9/.claude" "$TMP/race"; cp "$TMP/md-seed" "$H9/.claude/CLAUDE.md"
REAL_AWK=$(command -v awk)
cat > "$TMP/race/awk" <<RACE
#!/bin/sh
[ -e "$TMP/race/done" ] || { : > "$TMP/race/done"; echo "typed while the installer ran" >> "$H9/.claude/CLAUDE.md"; }
exec "$REAL_AWK" "\$@"
RACE
chmod +x "$TMP/race/awk"
{ cat "$TMP/md-seed"; echo "typed while the installer ran"; } > "$TMP/md-raced"
kit "$H9" PATH="$TMP/race:$SHIM:$PATH" bash "$TEAM" > "$TMP/log-race.txt" 2>&1
ok "team: a CLAUDE.md edited during the install is not overwritten or backed up" test -e "$TMP/race/done" -a "$(backups "$H9/.claude/CLAUDE.md")" = 0 -a "$(cmp "$H9/.claude/CLAUDE.md" "$TMP/md-raced" 2>&1)" = ""
ok "team: that refusal says the file changed" grep -q 'changed while this installer was running' "$TMP/log-race.txt"
ok "team: no temp file is left beside CLAUDE.md" test -z "$(find "$H9/.claude" -name 'CLAUDE.md.*' -print)"

H6="$TMP/home6"; C6="$H6/.claude"; mkdir -p "$C6" "$TMP/dotfiles"
cp "$TMP/md-seed" "$TMP/dotfiles/CLAUDE.md"; ln -s ../../dotfiles/CLAUDE.md "$C6/CLAUDE.md"
ok "team: installs with a CLAUDE.md that is a symlink" kit "$H6" bash "$TEAM"
ok "team: a symlinked CLAUDE.md is still that symlink after install" links_to "$C6/CLAUDE.md" ../../dotfiles/CLAUDE.md
ok "team: the symlink's target has the new content" cmp -s "$TMP/dotfiles/CLAUDE.md" "$TMP/md-after-install"
ok "team: the symlinked CLAUDE.md is backed up beside the link, byte-identical" test "$(backups "$C6/CLAUDE.md")" = 1 -a "$(backups_like "$C6/CLAUDE.md" "$TMP/md-seed")" = 1
ok "team --retire-grill-block works through the symlink" kit "$H6" bash "$TEAM" --retire-grill-block
ok "team: a symlinked CLAUDE.md is still that symlink after --retire-grill-block" links_to "$C6/CLAUDE.md" ../../dotfiles/CLAUDE.md
ok "team: the symlink's target has the retired content and no stray file beside it" test "$(ls "$TMP/dotfiles")" = CLAUDE.md -a "$(cmp "$TMP/dotfiles/CLAUDE.md" "$TMP/md-after-retire" 2>&1)" = ""

H10="$TMP/home10"; C10="$H10/.claude"; mkdir -p "$C10" "$TMP/dotfiles10"
cp "$TMP/md-after-install" "$TMP/dotfiles10/CLAUDE.md"; ln -s ../../dotfiles10/CLAUDE.md "$C10/CLAUDE.md"; chmod 555 "$C10"
kit "$H10" bash "$TEAM" --retire-grill-block > "$TMP/log-readonly.txt" 2>&1; rc=$?
chmod 755 "$C10"
if [ "$(id -u)" = 0 ]; then skip "team: a backup that cannot be written (root ignores a read-only directory)"; else
  ok "team --retire-grill-block changes nothing when its backup cannot be written" test "$rc" != 0 -a "$(backups "$C10/CLAUDE.md")" = 0 -a "$(cmp "$TMP/dotfiles10/CLAUDE.md" "$TMP/md-after-install" 2>&1)" = ""
  ok "team: that refusal says so and claims neither a backup nor a removal" test "$(grep -c 'NOT changing' "$TMP/log-readonly.txt")" = 1 -a "$(grep -c -i -E 'backup of|removed' "$TMP/log-readonly.txt")" = 0
  ok "team: that refusal leaves no temp file beside the target" test "$(ls "$TMP/dotfiles10")" = CLAUDE.md
fi

H11="$TMP/home11"; mkdir -p "$H11/shared" "$TMP/dot11/claude" "$TMP/dot11/shared"; ln -s "$TMP/dot11/claude" "$H11/.claude"
cp "$TMP/md-after-install" "$TMP/dot11/shared/CLAUDE.md"; cp "$TMP/md-after-install" "$H11/shared/CLAUDE.md"
ln -s ../shared/CLAUDE.md "$TMP/dot11/claude/CLAUDE.md"
kit "$H11" bash "$TEAM" --retire-grill-block > /dev/null 2>&1
ok "team --retire-grill-block follows a symlinked config dir to the real CLAUDE.md" cmp -s "$TMP/dot11/shared/CLAUDE.md" "$TMP/md-after-retire"
ok "team: a CLAUDE.md at the same relative path under HOME is left alone" cmp -s "$H11/shared/CLAUDE.md" "$TMP/md-after-install"

ok "team --retire-grill-block exits 0" kit "$H" bash "$TEAM" --retire-grill-block
ok "team --retire-grill-block removes exactly the grill section" cmp -s "$MD" "$TMP/md-after-retire"
ok "team --retire-grill-block writes one more backup, byte-identical to what it edited" test "$(backups "$MD")" = 2 -a "$(backups_like "$MD" "$TMP/md-after-install")" = 1
ok "team --retire-grill-block a second time exits 0" kit "$H" bash "$TEAM" --retire-grill-block
ok "team --retire-grill-block a second time changes nothing" test "$(backups "$MD")" = 2 -a "$(cmp "$MD" "$TMP/md-after-retire" 2>&1)" = ""
{ cat "$TMP/md-foreign"; echo "## Grill, don't poll, my own version"; echo "No skill is named here."; } > "$C2/CLAUDE.md"; cp "$C2/CLAUDE.md" "$TMP/md-edited"
kit "$H2" bash "$TEAM" --retire-grill-block > /dev/null 2>&1; rc=$?
ok "team --retire-grill-block refuses a section that does not name grill-with-ui" test "$rc" = 1 -a "$(cmp "$C2/CLAUDE.md" "$TMP/md-edited" 2>&1)" = ""
{ cat "$TMP/md-foreign" "$TMP/md-grill"; i=0; while [ $i -lt 60 ]; do echo "- a line I added"; i=$((i + 1)); done; } > "$C2/CLAUDE.md"; cp "$C2/CLAUDE.md" "$TMP/md-edited"
kit "$H2" bash "$TEAM" --retire-grill-block > /dev/null 2>&1; rc=$?
ok "team --retire-grill-block refuses a section longer than 60 lines" test "$rc" = 1 -a "$(cmp "$C2/CLAUDE.md" "$TMP/md-edited" 2>&1)" = ""
cat "$TMP/md-foreign" "$TMP/md-grill" > "$C2/CLAUDE.md"
kit "$H2" bash "$TEAM" --retire-grill-block > /dev/null 2>&1
ok "team --retire-grill-block handles a grill section that ends the file" cmp -s "$C2/CLAUDE.md" "$TMP/md-foreign"
{ cat "$TMP/md-foreign" "$TMP/md-grill"; echo '```bash'; echo 'npx some-tool'; echo; cat "$TMP/md-comments"; } > "$C2/CLAUDE.md"
attempt bash "$TEAM" --retire-grill-block
ok "team --retire-grill-block refuses when a fence in the section is never closed" test "$rc" = 1
ok "team --retire-grill-block: that refusal changes nothing" untouched
ok "team --retire-grill-block: that refusal says the fence is unbalanced and to remove the section by hand" test "$(grep -c 'unbalanced fence' "$TMP/log-attempt.txt")" = 1 -a "$(grep -c 'remove the section by hand' "$TMP/log-attempt.txt")" = 1
{ cat "$TMP/md-foreign" "$TMP/md-grill"; echo '~~~md'; echo '## a heading quoted in a tilde fence'; echo '~~~'; echo; cat "$TMP/md-comments"; } > "$C2/CLAUDE.md"
cat "$TMP/md-foreign" "$TMP/md-comments" > "$TMP/md-tilde-after"
attempt bash "$TEAM" --retire-grill-block
ok "team --retire-grill-block reads a ~~~ fence as a fence" cmp -s "$C2/CLAUDE.md" "$TMP/md-tilde-after"
kit "$H2" bash "$TEAM" --bogus > /dev/null 2>&1; rc=$?
ok "team: an unknown flag is refused" test "$rc" = 2

K="$TMP/kit with space"; H4="$TMP/home 4"
mkdir -p "$K" && cp -R "$REPO/team" "$K/team"
ok "team: installs from a checkout path with a space" kit "$H4" bash "$K/team/install.sh"
ok "team: links from the spaced checkout resolve" test "$H4/.claude/agents/engineer.md" -ef "$K/team/agents/engineer.md" -a "$H4/.claude/skills/architect/SKILL.md" -ef "$K/team/skills/architect/SKILL.md"
ok "team: --check works from the spaced checkout" kit "$H4" bash "$K/team/install.sh" --check
ok "team: --uninstall works from the spaced checkout" kit "$H4" bash "$K/team/install.sh" --uninstall
ok "team: the spaced checkout uninstalls cleanly" test ! -e "$H4/.claude/agents/engineer.md" -a ! -e "$H4/.claude/rules/ai-tools.md" -a ! -e "$H4/.claude/workflows/build-plan.js"

KA="$TMP/clone a"; KB="$TMP/clone b"; H5="$TMP/home5"; C5="$H5/.claude"
mkdir -p "$KA" "$KB" && cp -R "$REPO/team" "$KA/team" && cp -R "$REPO/team" "$KB/team"
one_clean_install() { no_twins "$C5" "$H5/.local/bin" && test "$(ls "$C5/skills")" = architect -a ! -e "$C5/.ai-tools/backup"; }
ok "team: installs from a first checkout" kit "$H5" bash "$KA/team/install.sh"
kit "$H5" bash "$KB/team/install.sh" > "$TMP/log-second-clone.txt" 2>&1; rc=$?
ok "team: an install from a second checkout takes the links over" test "$rc" = 0 -a "$(readlink "$C5/agents/engineer.md")" = "$KB/team/agents/engineer.md" -a "$(readlink "$C5/skills/architect")" = "$KB/team/skills/architect"
ok "team: that leaves no .bak twin, no second skill directory and no backup" one_clean_install
ok "team: that prints each link it replaced" grep -qxF "  replaced link $C5/skills/architect -> $KA/team/skills/architect" "$TMP/log-second-clone.txt"
ok "team --check is clean from the second checkout" kit "$H5" bash "$KB/team/install.sh" --check
kit "$H5" bash "$KA/team/install.sh" --check > "$TMP/log-check-links.txt" 2>&1; rc=$?
ok "team --check from the first checkout reports the links that point elsewhere" test "$rc" = 1 -a "$(grep -cxF -e "DRIFT $C5/agents/engineer.md" -e "DRIFT $C5/skills/architect" -e "DRIFT $C5/bin/crew-cost" -e "DRIFT $H5/.local/bin/crew-cost" "$TMP/log-check-links.txt")" = 4
rm "$C5/agents/scout.md" "$C5/skills/architect" "$H5/.local/bin/crew-cost"; ln -s "$TMP" "$C5/skills/architect"
kit "$H5" bash "$KB/team/install.sh" --check > "$TMP/log-check-links.txt" 2>&1; rc=$?
ok "team --check names a missing agent link, a skill link that points elsewhere and a missing crew-cost link" test "$rc" = 1 -a "$(grep -cxF -e "MISSING $C5/agents/scout.md" -e "DRIFT $C5/skills/architect" -e "MISSING $H5/.local/bin/crew-cost" "$TMP/log-check-links.txt")" = 3
ok "team: a re-install repairs those links" kit "$H5" bash "$KB/team/install.sh"
ok "team --check is clean after the repair" kit "$H5" bash "$KB/team/install.sh" --check
echo "- a line from a later git pull" >> "$KB/team/rules/ai-tools.md"
kit "$H5" bash "$KB/team/install.sh" --check > "$TMP/log-check-stale.txt" 2>&1; rc=$?
ok "team --check reports the kit's own stale copy as DRIFT" test "$rc" = 1 -a "$(grep -cxF "DRIFT $C5/rules/ai-tools.md" "$TMP/log-check-stale.txt")" = 1
ok "team: a re-install after a pull exits 0" kit "$H5" bash "$KB/team/install.sh"
ok "team: the kit's own stale copy is refreshed" is_copy "$C5/rules/ai-tools.md" "$KB/team/rules/ai-tools.md"
ok "team: refreshing the kit's own stale copy writes no backup" one_clean_install
echo "- a line from one more git pull" >> "$KB/team/rules/ai-tools.md"
ok "team --uninstall exits 0 with a stale copy installed" kit "$H5" bash "$KB/team/install.sh" --uninstall
ok "team --uninstall removes the kit's own stale copy" test ! -e "$C5/rules/ai-tools.md"
kit "$H5" bash "$KB/team/install.sh" > /dev/null 2>&1
echo "- a rule of my own" >> "$C5/rules/ai-tools.md"; cp "$C5/rules/ai-tools.md" "$TMP/rule-edited"
kit "$H5" bash "$KB/team/install.sh" --uninstall > "$TMP/log-edited-uninstall.txt" 2>&1
ok "team --uninstall leaves an edited rule copy in place, byte-identical" cmp -s "$C5/rules/ai-tools.md" "$TMP/rule-edited"
ok "team --uninstall says the edited rule is still installed and still loaded" grep -q "^  left alone $C5/rules/ai-tools.md: .*still installed and still loaded" "$TMP/log-edited-uninstall.txt"

H7="$TMP/home7"; C7="$H7/.claude"; mkdir -p "$C7/agents" "$TMP/other-clone/team/agents"
echo "an old agent" > "$TMP/other-clone/team/agents/architect.md"
for a in $RETIRED_NAMES; do ln -s "$TMP/other-clone/team/agents/$a.md" "$C7/agents/$a.md"; done
kit "$H7" bash "$TEAM" > "$TMP/log-retired.txt" 2>&1
left=$(retired_links "$C7")
ok "team: install clears the links of all eight retired agents, dangling or into another clone${left:+ (left:$left)}" test -z "$left"
ok "team: install prints each retired link it cleared" test "$(grep -c "^  cleared the retired .* link $C7/agents/" "$TMP/log-retired.txt")" = 8
ok "team: the other clone's file is intact" test "$(cat "$TMP/other-clone/team/agents/architect.md")" = "an old agent"

KQ="$TMP/k \$(touch PWNED) it's"; HQ="$TMP/home q"
mkdir -p "$KQ" "$HQ/.claude" "$TMP/cwd-quoting" && cp -R "$REPO/team" "$KQ/team"
cp "$TMP/md-grill" "$HQ/.claude/CLAUDE.md"
(cd "$TMP/cwd-quoting" && kit "$HQ" PATH=/usr/bin:/bin bash "$KQ/team/install.sh") > "$TMP/log-quoting.txt" 2>&1; rc=$?
ok "team: installs from a checkout path with \$(…) and a quote in it" test "$rc" = 0
echo x >> "$HQ/.claude/rules/ai-tools.md"
(cd "$TMP/cwd-quoting" && kit "$HQ" bash "$KQ/team/install.sh" --check) >> "$TMP/log-quoting.txt" 2>&1
printed_commands_safe() {
  grep -E '^ *(Re-run: )?bash ' "$TMP/log-quoting.txt" | sed -e 's/^ *//' -e 's/^Re-run: //' -e 's/^bash //' > "$TMP/printed"
  test "$(lines "$TMP/printed")" = 4 || return 1
  while IFS= read -r args; do
    got=$(cd "$TMP/cwd-quoting" && "$1" -c "printf '%s\\n' $args" 2>/dev/null | head -n 1)
    case "$got" in "$KQ/team/install.sh"|"$KQ/bootstrap/skills/bootstrap/setup-env.sh") ;; *) return 1 ;; esac
  done < "$TMP/printed"
  test -z "$(ls -A "$TMP/cwd-quoting")"
}
ok "team: the four printed commands name that path literally under sh" printed_commands_safe sh
if command -v dash > /dev/null 2>&1; then ok "team: the four printed commands name that path literally under dash" printed_commands_safe dash
else skip "team: the four printed commands name that path literally under dash (dash not installed)"; fi

ok "second run reports the memory hooks already present" test "$(grep -c 'already present' "$TMP/log-memory.txt")" = 3
ok "second run reports the graphs hook already present" grep -q 'already present' "$TMP/log-worktree-graphs.txt"

for t in memory handoff team; do
  if ! has_uninstall "$t"; then
    [ -f "$REPO/$t/install.sh" ] && skip "$t/install.sh --uninstall (no such flag)" || skip "$t/install.sh --uninstall (not in repo)"
    continue
  fi
  if run_installer "$REPO/$t/install.sh" --uninstall > "$TMP/log-$t-uninstall.txt" 2>&1; then echo "PASS  $t/install.sh --uninstall exits 0"
  else echo "FAIL  $t/install.sh --uninstall exits 0"; sed 's/^/        /' "$TMP/log-$t-uninstall.txt" | tail -n 15; fail=1; fi
  ok "$t uninstall keeps the foreign Stop hook" test "$(hook_count 'echo keep-me')" = 1
  ok "$t uninstall leaves settings.json parseable" jq . "$S"
done
if has_uninstall memory; then
  ok "memory uninstall removes its hooks" test "$(hook_count 'agent-memory')" = 0
  ok "memory uninstall removes its symlinks" test ! -L "$C/bin/agent-memory" -a ! -L "$C/agents/memory-curator.md" -a ! -L "$C/skills/evolve"
  ok "memory uninstall keeps the graphs hook" test "$(hook_count 'ensure >/dev/null')" = 1
fi
if has_uninstall team; then
  ok "team uninstall removes its symlinks" test ! -e "$C/agents/engineer.md" -a ! -L "$C/agents/reviewer.md" -a ! -L "$C/skills/architect" -a ! -L "$C/bin/crew-cost" -a ! -L "$H/.local/bin/crew-cost"
  ok "team uninstall removes the rule and the workflow" test ! -e "$C/rules/ai-tools.md" -a ! -e "$C/workflows/build-plan.js"
  ok "team uninstall keeps manual-qa" test -L "$C/agents/manual-qa.md"
  ok "team uninstall keeps a real file named like a retired agent" test "$(cat "$C/agents/automation-qa.md")" = "my own automation-qa notes"
  ok "team uninstall keeps my own links at a non-kit and at a retired name" test "$(readlink "$C/agents/my-agent.md")" = "$TMP/my-agent.md" -a "$(readlink "$C/agents/frontend-engineer.md")" = "$TMP/my-agent.md"
  ok "team uninstall prints one 'left alone' line for each entry that is not the kit's" test "$(grep -cxF -e "  left alone $C/agents/automation-qa.md" -e "  left alone $C/agents/frontend-engineer.md" "$TMP/log-team-uninstall.txt")" = 2
  ok "team uninstall leaves a CLAUDE.md with no dispatch block alone" cmp -s "$MD" "$TMP/md-after-retire"

  H3="$TMP/home3"; C3="$H3/.claude"
  mkdir -p "$C3/agents" "$C3/bin" "$H3/.local/bin"
  for a in $RETIRED_NAMES; do ln -s "$REPO/team/agents/$a.md" "$C3/agents/$a.md"; done
  ln -s "$REPO/team/bin/crew-cost" "$C3/bin/crew-cost"; ln -s "$REPO/team/bin/crew-cost" "$H3/.local/bin/crew-cost"
  echo "not the kit's" > "$C3/agents/engineer.md"
  cat "$TMP/md-foreign" "$TMP/md-block" > "$C3/CLAUDE.md"
  kit "$H3" bash "$TEAM" --uninstall > "$TMP/log-old-layout.txt" 2>&1; rc=$?
  ok "team old-layout uninstall exits 0 with no install first" test "$rc" = 0
  left=$(retired_links "$C3")
  ok "team old-layout uninstall removes the dangling links of all eight retired agents${left:+ (left:$left)}" test -z "$left" -a ! -L "$C3/bin/crew-cost" -a ! -L "$H3/.local/bin/crew-cost"
  ok "team old-layout uninstall removes the dispatch block and nothing else" test "$(cat "$C3/CLAUDE.md")" = "A paragraph I wrote by hand." -a "$(cat "$C3/agents/engineer.md")" = "not the kit's" -a ! -e "$C3/rules" -a ! -e "$C3/workflows" -a ! -e "$C3/.ai-tools"
  ok "team old-layout uninstall says it left my engineer.md alone" grep -qxF "  left alone $C3/agents/engineer.md" "$TMP/log-old-layout.txt"
fi
if has_uninstall handoff; then
  ok "handoff uninstall removes its hooks" test "$(hook_count 'handoff')" = 0
  ok "handoff uninstall keeps the graphs hook" test "$(hook_count 'ensure >/dev/null')" = 1
fi

exit $fail
