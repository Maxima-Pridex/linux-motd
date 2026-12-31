#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source common.sh
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
SRC=$PWD
DEST=$tmp
cfg=$DEST/config.conf
migrate_admin_groups=0
migrate_bars=0
validate_config config.conf
! grep -q '^SHOW_COLORS=' config.conf || exit 1
sed -n '/^migrate_colors=0$/,/^if grep -q .*SHOW_COLORS=/p' install.sh > "$tmp/check"
sed -n '/^if .*SRC.*DEST.*migrate_colors.*then$/,/^fi$/p' install.sh > "$tmp/migrate"
for flag in 0 1; do
    sed 's/^SHOW_BARS=0/SHOW_BARS=1/' config.conf > "$tmp/expected"
    { echo "SHOW_COLORS=$flag"; cat "$tmp/expected"; } > "$cfg"
    validate_config "$cfg" upgrade
    if validate_config "$cfg"; then exit 1; fi
    source "$tmp/check"
    [[ $migrate_colors == 1 ]]
    ( source "$tmp/migrate" )
    cmp "$cfg" "$tmp/expected"
    validate_config "$cfg"
    source "$tmp/check"
    [[ $migrate_colors == 0 ]]
done
echo 'Color configuration tests passed'
