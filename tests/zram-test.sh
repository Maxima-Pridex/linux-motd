#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
source ./common.sh
load_config ./config.conf
source <(sed -n '/^section() {/,/^render_layout()/{ /^render_layout()/!p; }' linux-motd.sh)
block=$(sed -n '/^if (( zt > 0 )); then$/,/^memory_count=/{ /^memory_count=/!p; }' linux-motd.sh)
zt=100; mt=100; algorithms=(); zram_ram_denied=0; zram_alg_denied=0
zstats=0; physical=0; orig=0; swap_denied=0
GREEN=green; YELLOW=yellow; RED=red; RESET=; BLUE=; cols=120
failed=(); alerts=(); os_eol_alerts=(); eol_alerts=()
check_zram() {
    local zu=$1 st=$2 sf=$3 ma=$4 expected=$5 combined=$6 out color
    warns=(); labels=()
    eval "$block"$'\n:'
    usage_color ZRAM "$zu"
    [[ $color == "$expected" ]]
    out=$(render_alerts)
    case $expected in
        red) [[ $out == *"CRITICAL: ZRAM usage $zu%"* ]] ;;
        yellow) [[ $out == *"WARNING: ZRAM usage $zu%"* ]] ;;
        green) [[ $out != *'ZRAM usage'* ]] ;;
    esac
    if (( combined )); then
        [[ $out == *'CRITICAL: Total swap usage 90%'* ]]
    else
        [[ $out != *'Total swap usage'* ]]
    fi
}
check_zram 89 200 111 20 green 0
check_zram 90 200 110 20 yellow 0
check_zram 94 100 6 20 yellow 0
check_zram 95 100 5 20 red 0
check_zram 95 200 105 20 yellow 0
check_zram 100 200 80 16 yellow 0
check_zram 100 200 20 10 yellow 0
check_zram 100 200 20 9 yellow 1
check_zram 100 200 21 9 yellow 0
usage_color Swap 90
[[ $color == red ]]
echo 'PASS: ZRAM thresholds, mixed swap, available RAM, colors and alert text.'
