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
WARN_PERCENT=80; warns=(); zt=1024; zstats=0; zram_ram_denied=0; zram_alg_denied=0; swap_denied=0; algorithms=(lzo-rle)
block=$(sed -n '/^if (( zt > 0 )); then$/,/^memory_count=/{ /^memory_count=/!p; }' linux-motd.sh)
st=$zt; sf=$zt; zu=0; orig=4096; physical=12288; eval "$block"$'\n:'
[[ $rendered_detail == '(lzo-rle, RAM: 12 KiB)' ]]
zu=1; sf=$((zt-zu)); orig=4096; physical=2048; eval "$block"$'\n:'
[[ $rendered_detail == '(lzo-rle, Ratio: 2.0, RAM: 2 KiB)' ]]
printf 'PASS: empty ZRAM suppresses ratio; nonempty ZRAM retains ratio even at rounded 0%%.\n'
# Ubuntu presentation hooks: exercise the actual group helper without touching /etc.
MOTD_HOOK_DIR=$work/presentation; mkdir "$MOTD_HOOK_DIR"
NEWS_CONFIG=$work/motd-news
printf 'ENABLED=1 # original comment\nURLS="https://example.invalid"\nWAIT=5\n' > "$NEWS_CONFIG"
cp "$NEWS_CONFIG" "$work/news-original"
# Mock systemctl to avoid touching any host services.
systemctl() {
    case $1 in
        is-failed) [[ ${news_failed:-0} == 1 ]];;
        show) printf '%s\n' "${news_status:-203}";;
        reset-failed) printf '%s\n' "$*" >> "$work/news-actions"; news_failed=0;;
        *) return 1;;
    esac
}
for name in 00-header 10-help-text 50-motd-news 91-release-upgrade 92-unattended-upgrades 95-hwe-eol; do
    printf '#!/bin/sh\nexit 0\n' > "$MOTD_HOOK_DIR/$name"
    chmod 751 "$MOTD_HOOK_DIR/$name"
done
# Pre-disabled hooks must stay disabled after uninstall; symlink target untouched.
chmod 640 "$MOTD_HOOK_DIR/10-help-text"
rm "$MOTD_HOOK_DIR/50-motd-news"; ln -s ../target "$MOTD_HOOK_DIR/50-motd-news"
stock_presentation disable; stock_presentation disable
[[ ! -x $MOTD_HOOK_DIR/00-header && ! -x $MOTD_HOOK_DIR/10-help-text && -x $MOTD_HOOK_DIR/50-motd-news ]]
grep -Fxq "$NEWS_MARKER" "$NEWS_CONFIG"
[[ -x $work/target && ! -e $STATE/10-help-text.mode && ! -x $MOTD_HOOK_DIR/91-release-upgrade ]]
if command -v run-parts >/dev/null; then
    expected=$(printf '%s\n' "$MOTD_HOOK_DIR/50-motd-news" "$MOTD_HOOK_DIR/92-unattended-upgrades" "$MOTD_HOOK_DIR/95-hwe-eol")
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
cmp "$NEWS_CONFIG" "$work/news-original"
# Upgrade from <=1.0.5, regular hook with saved mode.
rm "$MOTD_HOOK_DIR/50-motd-news"
cp "$work/target" "$MOTD_HOOK_DIR/50-motd-news"
chmod 751 "$MOTD_HOOK_DIR/50-motd-news"
stock_extra disable 50-motd-news
news_failed=1; news_status=203
news_repair_needed
stock_news disable
[[ $(stat -c %a "$MOTD_HOOK_DIR/50-motd-news") == 751 && ! -e $STATE/50-motd-news.mode ]]
grep -Fxq "$NEWS_MARKER" "$NEWS_CONFIG"
grep -Fxq 'reset-failed motd-news.service' "$work/news-actions"
! news_repair_needed
stock_news disable; stock_news restore
cmp "$NEWS_CONFIG" "$work/news-original"
# Legacy symlink migration and preservation of an unrelated failure.
rm "$MOTD_HOOK_DIR/50-motd-news"
ln -s ../target "$MOTD_HOOK_DIR/50-motd-news"
stock_extra disable 50-motd-news
news_failed=1; news_status=1
before=$(wc -l < "$work/news-actions")
stock_news disable
[[ -L $MOTD_HOOK_DIR/50-motd-news && $(readlink "$MOTD_HOOK_DIR/50-motd-news") == ../target ]]
[[ $news_failed == 1 && $(wc -l < "$work/news-actions") == "$before" ]]
stock_news restore
cmp "$NEWS_CONFIG" "$work/news-original"
# Preserve previously disabled settings, custom changes, ambiguous config.
printf 'ENABLED=0 # local decision\n' > "$NEWS_CONFIG"
stock_news disable; stock_news restore
grep -Fxq 'ENABLED=0 # local decision' "$NEWS_CONFIG"
[[ ! -e $STATE/motd-news-enabled-original ]]
cp "$work/news-original" "$NEWS_CONFIG"
stock_news disable
sed -i 's/WAIT=5/WAIT=10/' "$NEWS_CONFIG"
stock_news restore
grep -Fxq 'WAIT=10' "$NEWS_CONFIG"
grep -Fxq 'ENABLED=1 # original comment' "$NEWS_CONFIG"
stock_news disable
printf 'ENABLED=1 # admin changed\n' > "$NEWS_CONFIG"
stock_news restore 2>/dev/null
grep -Fxq 'ENABLED=1 # admin changed' "$NEWS_CONFIG"
[[ -f $STATE/motd-news-enabled-original ]]
rm "$STATE/motd-news-enabled-original"
printf 'ENABLED=1\nENABLED=0\n' > "$NEWS_CONFIG"
stock_news disable 2>/dev/null
[[ ! -e $STATE/motd-news-enabled-original ]]
# Minimal Ubuntu images may not have a news configuration at all.
rm -f "$NEWS_CONFIG"
stock_extra disable 50-motd-news
news_failed=1; news_status=203
stock_news disable > "$work/news-info" 2> "$work/news-stderr"
grep -Fq 'INFO: Ubuntu MOTD news configuration absent' "$work/news-info"
[[ ! -s $work/news-stderr && ! -e $NEWS_CONFIG && -x $MOTD_HOOK_DIR/50-motd-news && $news_failed == 0 ]]
stock_news restore
[[ ! -e $NEWS_CONFIG ]]
printf 'PASS: native Ubuntu news setting, legacy hook repair, specific failed-state reset, original settings and manual edits preserved.\n'
unset -f systemctl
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
# The unattended-upgrades hook is reversible, and prior disabled state is retained.
path=$MOTD_HOOK_DIR/92-unattended-upgrades
stock_extra disable 92-unattended-upgrades; stock_extra disable 92-unattended-upgrades
[[ ! -x $path && $(cat "$STATE/92-unattended-upgrades.mode") == 751 ]]
stock_extra restore 92-unattended-upgrades
[[ $(stat -c %a "$path") == 751 && ! -e $STATE/92-unattended-upgrades.mode ]]
chmod 640 "$path"; stock_extra disable 92-unattended-upgrades; stock_extra restore 92-unattended-upgrades
[[ $(stat -c %a "$path") == 640 && ! -e $STATE/92-unattended-upgrades.mode ]]
# Test the exact collector helper, using the same whitespace-delimited format as Ubuntu.
source ./common.sh
mkdir "$work/bin"
cat > "$work/bin/apt-mark" <<'MOCK'
#!/bin/sh
[ "$1" = showhold ] || exit 2
[ "${HOLD_FAIL:-0}" = 0 ] || exit 1
printf '%s\n' "${MOCK_HOLDS:-}"
MOCK
chmod 755 "$work/bin/apt-mark"
export PATH="$work/bin:$PATH"
file=$work/kept-back
[[ $(unattended_kept_back "$file") == 0 ]]
printf ' \n\t\n' > "$file"; [[ $(unattended_kept_back "$file") == 0 ]]
printf 'ubuntu-advantage-tools ubuntu-pro-client ubuntu-pro-client-l10n\n' > "$file"
export MOCK_HOLDS=$'ubuntu-advantage-tools\nubuntu-pro-client\nubuntu-pro-client-l10n'
[[ $(unattended_kept_back "$file") == 0 ]]
printf 'ubuntu-advantage-tools ubuntu-pro-client ubuntu-pro-client-l10n tmux tmux libfoo:amd64\n' > "$file"
[[ $(unattended_kept_back "$file") == 2 ]]
export MOCK_HOLDS=$'ubuntu-pro-client\nlibfoo:amd64'
[[ $(unattended_kept_back "$file") == 3 ]]
export MOCK_HOLDS=''; [[ $(unattended_kept_back "$file") == 5 ]]
export HOLD_FAIL=1; [[ $(unattended_kept_back "$file") == Unknown ]]; unset HOLD_FAIL
printf 'invalid!\n' > "$file"; [[ $(unattended_kept_back "$file") == Unknown ]]
# Actual login renderer, with an isolated temporary cache (no writes to /run).
mkdir "$work/render" "$work/render-cache"
cp common.sh config.conf linux-motd.sh VERSION "$work/render/"
sed -i "s|^CACHE_ROOT=.*|CACHE_ROOT=$work/render-cache|" "$work/render/common.sh"
cache=$work/render-cache/updates.cache
for value in 0 3 N/A; do
    printf '%s\t34\t8\tUnknown\tUnknown\tNo\t%s\n' "$(date +%s)" "$value" > "$cache"
    COLUMNS=120 bash "$work/render/linux-motd.sh" > "$work/result"
    if [[ $value == 3 ]]; then grep -Fxq 'WARNING: 3 updates held back by unattended-upgrades' "$work/result"; else ! grep -q 'updates held back by unattended-upgrades' "$work/result"; fi
done
printf '%s\t34\t8\tUnknown\tUnknown\tNo\n' "$(date +%s)" > "$cache"
COLUMNS=120 bash "$work/render/linux-motd.sh" > "$work/result"
! grep -q 'updates held back by unattended-upgrades' "$work/result"
printf 'PASS: unattended-upgrades hook restoration, held-back filtering, failure handling, old-cache compatibility, and actual alert rendering.\n'
