#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
source ./admin-common.sh
work=$(mktemp -d); trap 'rm -rf -- "$work"' EXIT
STATE=$work/state; mkdir "$STATE" "$work/hooks"
LANDSCAPE=$work/hooks/50-landscape-sysinfo
legacy=$LANDSCAPE.linux-motd-disabled
backup=$legacy~
printf '#!/bin/sh\nexit 0\n' > "$work/target"; chmod 755 "$work/target"
# Fresh symlink, including relative targets; preserve the target on uninstall.
ln -s ../target "$LANDSCAPE"
stock_landscape disable
[[ -L $backup && ! -L $LANDSCAPE && $(readlink "$backup") == ../target ]]
if command -v run-parts >/dev/null; then
    [[ -z $(run-parts --test "$work/hooks") ]]
    if run-parts --lsbsysinit --test "$work/hooks" >/dev/null 2>&1; then
        [[ -z $(run-parts --lsbsysinit --test "$work/hooks") ]]
    fi
fi
stock_landscape disable
stock_landscape restore
[[ -L $LANDSCAPE && $(readlink "$LANDSCAPE") == ../target && ! -e $STATE/landscape-link ]]
# Legacy update, package recreation, repeat, then uninstall.
mv "$LANDSCAPE" "$legacy"; printf '1\n' > "$STATE/landscape-link"
ln -s ../target "$LANDSCAPE"
stock_landscape disable
[[ ! -L $legacy && ! -L $LANDSCAPE && -L $backup ]]
if command -v run-parts >/dev/null && run-parts --lsbsysinit --test "$work/hooks" >/dev/null 2>&1; then
    [[ -z $(run-parts --lsbsysinit --test "$work/hooks") ]]
fi
stock_landscape disable; stock_landscape restore
[[ -L $LANDSCAPE && ! -L $backup && ! -e $STATE/landscape-link ]]
# Conflicting package link is never overwritten; saved state retained.
stock_landscape disable; ln -s /bin/false "$LANDSCAPE"
stock_landscape disable 2>/dev/null; stock_landscape restore 2>/dev/null
[[ $(readlink "$LANDSCAPE") == /bin/false && -L $backup && -f $STATE/landscape-link ]]
rm "$LANDSCAPE"; stock_landscape restore; rm "$LANDSCAPE"
# Regular-file disable/restore, with original mode.
printf '#!/bin/sh\nexit 0\n' > "$LANDSCAPE"; chmod 751 "$LANDSCAPE"
stock_landscape disable; [[ ! -x $LANDSCAPE ]]; stock_landscape disable
stock_landscape restore; [[ $(stat -c %a "$LANDSCAPE") == 751 && ! -e $STATE/landscape-mode ]]
# Also migrate older hidden backup names for the other stock notices.
path=$work/hooks/90-updates-available; old=$work/hooks/.90-updates-available.linux-motd-disabled
ln -s ../target "$old"; printf '1\n' > "$STATE/90-updates-available.link"
stock_hook disable "$path" "$STATE/90-updates-available.mode" "$STATE/90-updates-available.link" "$old"
[[ ! -L $old && -L $path.linux-motd-disabled~ ]]
stock_hook restore "$path" "$STATE/90-updates-available.mode" "$STATE/90-updates-available.link" "$old"
[[ -L $path && $(readlink "$path") == ../target ]]
printf 'PASS: stock MOTD fresh disable, legacy migration, repeated application, conflict preservation, restoration and run-parts exclusion.\n'
# Real pseudoterminal, not just exported COLUMNS. Use the actual script.
if command -v script >/dev/null; then
    script -qec 'stty rows 50 cols 209; unset COLUMNS; NO_COLOR=1 bash ./linux-motd.sh' /dev/null > "$work/wide"
    grep -q '^CPU:.*Load:' "$work/wide"
    grep -q '^OS:.*Kernel:' "$work/wide"
    script -qec 'stty rows 50 cols 40; unset COLUMNS; NO_COLOR=1 bash ./linux-motd.sh' /dev/null > "$work/narrow"
    ! grep -q '^CPU:.*Load:' "$work/narrow"
    printf 'PASS: actual PTY width (40/209), without exported COLUMNS.\n'
else
    printf 'SKIP: PTY test (script command unavailable).\n'
fi
# Evaluate the actual ZRAM detail block with deterministic /proc-like values.
source <(sed -n '/^human() {/,/^clean() /{ /^clean() /!p; }' linux-motd.sh)
usage_line() { rendered_detail=$7; }
WARN_PERCENT=80; warns=(); zt=1024; zstats=0; algorithms=(lzo-rle)
block=$(sed -n '/^if (( zt > 0 )); then$/,/^memory_count=/{ /^memory_count=/!p; }' linux-motd.sh)
zu=0; orig=4096; physical=12288; eval "$block"$'\n:'
[[ $rendered_detail == '(lzo-rle, RAM: 12 KiB)' ]]
zu=1; orig=4096; physical=2048; eval "$block"$'\n:'
[[ $rendered_detail == '(lzo-rle, Ratio: 2.0, RAM: 2 KiB)' ]]
printf 'PASS: empty ZRAM suppresses ratio; nonempty ZRAM retains ratio even at rounded 0%%.\n'
# Ubuntu presentation hooks: exercise the actual group helper without touching /etc.
MOTD_HOOK_DIR=$work/presentation; mkdir "$MOTD_HOOK_DIR"
for name in 00-header 10-help-text 50-motd-news 91-release-upgrade 92-unattended-upgrades 95-hwe-eol; do
    printf '#!/bin/sh\nexit 0\n' > "$MOTD_HOOK_DIR/$name"
    chmod 751 "$MOTD_HOOK_DIR/$name"
done
# Pre-disabled hooks must stay disabled after uninstall; symlink target untouched.
chmod 640 "$MOTD_HOOK_DIR/10-help-text"
rm "$MOTD_HOOK_DIR/50-motd-news"; ln -s ../target "$MOTD_HOOK_DIR/50-motd-news"
stock_presentation disable; stock_presentation disable
[[ ! -x $MOTD_HOOK_DIR/00-header && ! -x $MOTD_HOOK_DIR/10-help-text && ! -e $MOTD_HOOK_DIR/50-motd-news ]]
[[ -x $work/target && ! -e $STATE/10-help-text.mode && ! -x $MOTD_HOOK_DIR/91-release-upgrade ]]
if command -v run-parts >/dev/null; then
    expected=$(printf '%s\n' "$MOTD_HOOK_DIR/92-unattended-upgrades" "$MOTD_HOOK_DIR/95-hwe-eol")
    [[ $(run-parts --test "$MOTD_HOOK_DIR") == "$expected" ]]
    if run-parts --lsbsysinit --test "$MOTD_HOOK_DIR" >/dev/null 2>&1; then
        [[ $(run-parts --lsbsysinit --test "$MOTD_HOOK_DIR") == "$expected" ]]
    fi
fi
# Package re-enables a file: reapply without changing the saved original mode.
chmod 755 "$MOTD_HOOK_DIR/00-header"; stock_presentation disable
[[ ! -x $MOTD_HOOK_DIR/00-header && $(cat "$STATE/00-header.mode") == 751 ]]
stock_presentation restore; stock_presentation restore
[[ $(stat -c %a "$MOTD_HOOK_DIR/00-header") == 751 ]]
[[ $(stat -c %a "$MOTD_HOOK_DIR/10-help-text") == 640 ]]
[[ $(readlink "$MOTD_HOOK_DIR/50-motd-news") == ../target ]]
[[ $(stat -c %a "$MOTD_HOOK_DIR/91-release-upgrade") == 751 && $(stat -c %a "$MOTD_HOOK_DIR/92-unattended-upgrades") == 751 && $(stat -c %a "$MOTD_HOOK_DIR/95-hwe-eol") == 751 ]]
printf 'PASS: Ubuntu presentation disable/restore, prior disabled state, package re-enable, and preservation of notices.\n'
# Execute exactly the confirmation block from install.sh with controlled input.
prompt=$(sed -n '/read -r -p '\''Apply the planned update?/,/echo '\''Cancelled.'\''; exit 0; }/p' install.sh)
[[ -n $prompt ]]
for answer in '' y Y yes YES; do
    [[ $(printf '%s\n' "$answer" | bash -c "$prompt"$'\nprintf accepted') == accepted ]]
done
for answer in n N no invalid; do
    [[ $(printf '%s\n' "$answer" | bash -c "$prompt"$'\nprintf accepted') == Cancelled. ]]
done
if bash -c "$prompt"$'\nprintf accepted' </dev/null; then exit 1; fi
printf 'PASS: update Enter/Yes accepts, No/invalid/EOF cancels.\n'
