#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
# Load only the production BitrixVM functions; never touch /root or systemd.
tmp=$(mktemp -d); trap 'rm -rf -- "$tmp"' EXIT
STATE=$tmp/state; mkdir "$STATE"
source <(sed -n '/^# BEGIN BitrixVM integration/,/^# END BitrixVM integration/p' admin-common.sh)
BITRIX_PROFILE=$tmp/bash_profile; BITRIX_MENU=$tmp/menu.sh
BITRIX_STATE=$STATE/bitrix-menu-original
touch "$BITRIX_MENU"
cat > "$tmp/original" <<'PROFILE'
# .bash_profile
if [ -f ~/.bashrc ]; then
    . ~/.bashrc
fi
#menu
  ~/menu.sh  
export BITRIX_VA_VER=9.0.10
PROFILE
cp "$tmp/original" "$BITRIX_PROFILE"; chmod 640 "$BITRIX_PROFILE"
# Explicit refusal and default refusal must be no-ops.
bitrix_disable_offer <<< n > "$tmp/out"
cmp "$tmp/original" "$BITRIX_PROFILE"; [[ ! -e $BITRIX_STATE ]]
bitrix_disable_offer <<< '' > "$tmp/out"
cmp "$tmp/original" "$BITRIX_PROFILE"; [[ ! -e $BITRIX_STATE ]]
# Accept, preserve file metadata and exact whitespace.
bitrix_disable_offer <<< y > "$tmp/out"
grep -Fxq "$BITRIX_PREFIX  ~/menu.sh  " "$BITRIX_PROFILE"
[[ $(stat -c '%a' "$BITRIX_PROFILE") == 640 && -f $BITRIX_STATE ]]
[[ -z $(bitrix_active_lines) ]]
cp "$BITRIX_PROFILE" "$tmp/disabled"
bitrix_disable_offer < /dev/null > "$tmp/out"; [[ ! -s $tmp/out ]]
cmp "$tmp/disabled" "$BITRIX_PROFILE"
# Other manual changes are preserved on uninstall.
printf '\n# Other admin edit\n' >> "$BITRIX_PROFILE"
cp "$tmp/original" "$tmp/expected"; printf '\n# Other admin edit\n' >> "$tmp/expected"
bitrix_restore > "$tmp/out"
cmp "$tmp/expected" "$BITRIX_PROFILE"; [[ ! -e $BITRIX_STATE ]]
[[ $(stat -c '%a' "$BITRIX_PROFILE") == 640 ]]
# Already disabled by the administrator: no prompt and no restoration.
sed 's@  ~/menu.sh  @# ~/menu.sh@' "$tmp/original" > "$BITRIX_PROFILE"
cp "$BITRIX_PROFILE" "$tmp/expected"
bitrix_disable_offer < /dev/null > "$tmp/out"; [[ ! -s $tmp/out ]]
bitrix_restore; cmp "$tmp/expected" "$BITRIX_PROFILE"
# Restore refuses to overwrite a manually modified marker.
cp "$tmp/original" "$BITRIX_PROFILE"; bitrix_disable_offer <<< y > "$tmp/out"
sed -i 's/disabled BitrixVM menu/disabled manually/' "$BITRIX_PROFILE"
cp "$BITRIX_PROFILE" "$tmp/expected"
bitrix_restore > "$tmp/out" 2>&1; grep -q WARNING "$tmp/out"
cmp "$tmp/expected" "$BITRIX_PROFILE"; [[ -f $BITRIX_STATE ]]; rm "$BITRIX_STATE"
# Multiple candidate lines and unsafe profile files must not be modified.
cat "$tmp/original" "$tmp/original" > "$BITRIX_PROFILE"
cp "$BITRIX_PROFILE" "$tmp/expected"
bitrix_disable_offer <<< y > "$tmp/out" 2>&1; grep -q WARNING "$tmp/out"
cmp "$tmp/expected" "$BITRIX_PROFILE"
rm "$BITRIX_PROFILE"; ln -s "$tmp/original" "$BITRIX_PROFILE"
bitrix_disable_offer <<< y > "$tmp/out" 2>&1; grep -q WARNING "$tmp/out"
[[ -L $BITRIX_PROFILE && ! -e $BITRIX_STATE ]]
rm "$BITRIX_PROFILE"; cp "$tmp/original" "$BITRIX_PROFILE"
chmod 666 "$BITRIX_PROFILE"
bitrix_disable_offer <<< y > "$tmp/out" 2>&1; grep -q WARNING "$tmp/out"
cmp "$tmp/original" "$BITRIX_PROFILE"
# Missing menu script (ordinary Linux server) is silent.
chmod 640 "$BITRIX_PROFILE"; rm "$BITRIX_MENU"
bitrix_disable_offer < /dev/null > "$tmp/out"; [[ ! -s $tmp/out ]]
printf 'PASS: BitrixVM menu detection, refusal, opt-in disable, repeat, restore, manual edits, ambiguous/unsafe profile, missing menu.\n'
