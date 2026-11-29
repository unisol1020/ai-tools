#!/usr/bin/env bash
# config installer — merges the shared preferences preset into ~/.claude/settings.json.
# Only the keys in settings.preset.json are touched; hooks, model and statusLine are left alone.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
SETTINGS="$CLAUDE_DIR/settings.json"

usage() { echo "usage: install.sh [--force] [--force-keys <k1,k2>]" >&2; exit 2; }
force=0; force_keys=""
while [ $# -gt 0 ]; do
  case $1 in
    --force) force=1;;
    --force-keys) [ $# -ge 2 ] || usage; force_keys=$2; shift;;
    --force-keys=*) force_keys=${1#--force-keys=};;
    *) usage;;
  esac
  shift
done

python3 - "$SETTINGS" "$DIR/settings.preset.json" "$force" "$force_keys" "$SETTINGS.bak-$(date +%Y%m%d-%H%M%S)" <<'PY'
import json, os, shutil, sys
settings, preset_path, force, backup = sys.argv[1], sys.argv[2], sys.argv[3] == "1", sys.argv[5]
force_keys = {k.strip() for k in sys.argv[4].split(",") if k.strip()}
with open(preset_path) as f:
    preset = json.load(f)

unknown = sorted(force_keys - set(preset))
if unknown:
    sys.exit("install.sh: --force-keys names a key the preset does not set: %s" % ", ".join(unknown))

os.makedirs(os.path.dirname(settings), exist_ok=True)
if not os.path.isfile(settings):
    with open(settings, "w") as f:
        f.write("{}\n")
shutil.copy2(settings, backup)
with open(settings) as f:
    data = json.load(f)

def merge(dst, src, path=""):
    for k, v in src.items():
        here = "%s.%s" % (path, k) if path else k
        if not path and k in force_keys:
            if k not in dst:
                print("  + %s = %s" % (here, json.dumps(v)))
            elif dst[k] != v:
                print("  ~ %s: %s -> %s" % (here, json.dumps(dst[k]), json.dumps(v)))
            dst[k] = v
        elif isinstance(v, dict) and isinstance(dst.get(k), dict):
            merge(dst[k], v, here)
        elif isinstance(v, list) and isinstance(dst.get(k), list):
            added = [x for x in v if x not in dst[k]]
            if added:
                dst[k] += added
                print("  + %s (%d new)" % (here, len(added)))
        elif k not in dst:
            dst[k] = v
            print("  + %s = %s" % (here, json.dumps(v)))
        elif dst[k] != v:
            if force:
                print("  ~ %s: %s -> %s" % (here, json.dumps(dst[k]), json.dumps(v)))
                dst[k] = v
            else:
                print("  = %s kept as %s (preset wanted %s)"
                      % (here, json.dumps(dst[k]), json.dumps(v)))

merge(data, preset)
with open(settings, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
PY

echo
echo "Done. Restart Claude Code once so plugins and permissions take effect."
echo "Re-run with --force to let the preset overwrite values you have already set,"
echo "or with --force-keys <k1,k2> to let it win for those top-level keys only."
