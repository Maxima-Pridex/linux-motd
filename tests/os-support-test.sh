#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source ./common.sh
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
mkdir "$tmp/data"
release=$tmp/os-release
ini=$tmp/lifecycle.ini
cp data/lifecycle.ini "$ini"
check() {
    local expected=$1 actual
    actual=$(os_support_date "$release" "$tmp/data" "$ini") || actual=
    [[ $actual == "$expected" ]] || { printf 'Expected %s, got %s\n' "$expected" "$actual" >&2; exit 1; }
}
printf 'ID=ubuntu\nVERSION_ID=22.04\nVERSION_CODENAME=jammy\nSUPPORT_END=2032-04-21\n' > "$release"
printf 'eol,series,eol-esm,version\n2027-06-01,jammy,2032-04-21,22.04 LTS\n' > "$tmp/data/ubuntu.csv"
check 2027-06-01
printf 'ID=debian\nVERSION_ID=12\nVERSION_CODENAME=bookworm\n' > "$release"
printf 'series,eol,eol-lts\nbookworm,2026-06-10,2028-06-30\n' > "$tmp/data/debian.csv"
check 2026-06-10
printf 'ID="centos"\nVERSION_ID="9"\n' > "$release"
check 2027-05-31
printf 'ID=centos\nVERSION_ID=10\n' > "$release"
check 2030-05-31
printf 'SUPPORT_END="2031-02-28"\n' >> "$release"
check 2031-02-28
printf 'ID=linuxmint\nVERSION_ID=22\nUBUNTU_CODENAME=jammy\nID_LIKE="ubuntu debian"\n' > "$release"
check ''
printf 'ID=centos\nVERSION_ID=9\nSUPPORT_END=2027-02-30\n' > "$release"
check 2027-05-31
printf '[os:centos]\r\n 9 = 2028-02-29 ; comment\r\n' > "$ini"
check 2028-02-29
printf '[os:centos]\n9=2027-02-29\n' > "$ini"
check ''
printf '[os:centos]\n9=$(touch %s/executed)\n' "$tmp" > "$ini"
check ''
[[ ! -e $tmp/executed ]]
rm "$ini"
check ''
for item in '2027-07-01 2027-01-01 green' '2027-06-30 2027-01-01 yellow' '2027-06-30 2027-05-30 yellow' '2027-06-30 2027-05-31 red' '2027-06-30 2027-06-30 red' '2027-06-30 2027-07-01 red'; do
    read -r end today level <<< "$item"
    os_support_label "$end" "$today"
    [[ $OS_SUPPORT_LEVEL == "$level" ]]
    [[ $OS_SUPPORT_TEXT == "EOL: $end" ]]
done
# Exercise the exact rendering path without collecting live host data.
source <(sed -n '/^pair() {/,/^}/p' linux-motd.sh)
render_os() {
    source <(sed -n '/^os_full=\$osline; os_painted=\$osline/,/^fi$/p' linux-motd.sh | sed 's@/etc/os-release /usr/share/distro-info "$BASE/data/lifecycle.ini"@"$release" "$tmp/data" "$ini"@')
}
# Fixed clock and fallback date make the color test deterministic.
date() { if [[ $* == +%F ]]; then printf '%s\n' 2027-01-01; else command date "$@"; fi; }
printf 'ID=centos\nVERSION_ID=9\n' > "$release"
printf '[os:centos]\n9=2027-05-31\n' > "$ini"
osline='OS: CentOS Stream 9'; kernel='Kernel: test'
GREEN=$'\033[32m'; YELLOW=$'\033[33m'; RED=$'\033[31m'; RESET=$'\033[0m'
render_os
[[ $os_full == 'OS: CentOS Stream 9  EOL: 2027-05-31' ]]
[[ $os_painted == "$osline  ${YELLOW}EOL: 2027-05-31${RESET}" ]]
cols=80; second_col=45
out=$(pair "$os_full" "$kernel" "$kernel" "$os_painted")
[[ $out == "$os_painted$(printf '%*s' "$((second_col-${#os_full}))" '')$kernel" ]]
cols=40; second_col=20
[[ $(pair "$os_full" "$kernel" "$kernel" "$os_painted") == "$os_painted"$'\n'"$kernel" ]]
rm "$ini"
render_os
[[ $os_full == "$osline" && $os_painted == "$osline" ]]
unset -f date
printf 'OS support tests passed.\n'
