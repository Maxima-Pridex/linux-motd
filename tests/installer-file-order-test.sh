#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
export LC_ALL=C
work=$(mktemp -d); trap 'rm -rf -- "$work"' EXIT
SRC=$work/src; DEST=$work/dest
mkdir -p "$SRC" "$DEST"
# Test the actual preview block, without running the installer or touching /etc.
block=$(sed -n '/^    # Group file changes by status/,/^    # Missing integration files/{ /^    # Missing integration files/!p; }' install.sh)
[[ -n $block ]]
FILES=(z-new a-new Z-change b-change Zebra.md alpha.md)
for f in "${FILES[@]}"; do printf 'new\n' > "$SRC/$f"; done
for f in Z-change b-change; do printf 'old\n' > "$DEST/$f"; done
for f in Zebra.md alpha.md; do cp "$SRC/$f" "$DEST/$f"; done
touch "$DEST/os-support.ini"
migrate_bars=0; migrate_admin_groups=0
run_preview() { source <(printf '%s\n' "$block"); printf 'changed=%s\n' "$changed"; }
expected=$'  ADDED      a-new\n  ADDED      z-new\n  CHANGED    b-change\n  CHANGED    Z-change\n  REMOVED    os-support.ini\n  UNCHANGED  alpha.md\n  UNCHANGED  Zebra.md\nchanged=1'
[[ $(run_preview) == "$expected" ]]
migrate_bars=1
[[ $(run_preview) == "${expected/  CHANGED    Z-change/$'  CHANGED    config.conf: SHOW_BARS=1 -> 0 (new compact layout; can be re-enabled)\n  CHANGED    Z-change'}" ]]
migrate_bars=0
migrate_admin_groups=1
[[ $(run_preview) == "${expected/  CHANGED    Z-change/$'  CHANGED    config.conf: remove ADMIN_GROUPS (all interactive SSH users)\n  CHANGED    Z-change'}" ]]
migrate_admin_groups=0
rm "$DEST/os-support.ini"
for f in "${FILES[@]}"; do cp "$SRC/$f" "$DEST/$f"; done
expected=$'  UNCHANGED  a-new\n  UNCHANGED  alpha.md\n  UNCHANGED  b-change\n  UNCHANGED  Z-change\n  UNCHANGED  z-new\n  UNCHANGED  Zebra.md\nchanged=0'
# C case-insensitive ordering compares the hyphen after z before e.
[[ $(run_preview) == "$expected" ]]
printf 'PASS: installer file groups, alphabetical order, migration preview and unchanged files.\n'
