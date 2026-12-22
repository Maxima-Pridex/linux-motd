#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
source ./common.sh
export LC_ALL=C
# Exercise exact definitions without running the installer or collecting host data.
for file in install.sh admin-common.sh; do
    (
        source <(sed -n '/^trusted_path() {/,/^}/p' "$file")
        mock_owner=1000; mock_mode=755
        stat() {
            if [[ $4 == /usr ]]; then
                case $2 in '%u %a') printf '%s %s\n' "$mock_owner" "$mock_mode";; '%U:%G') printf 'oracul:oracul\n';; esac
            else
                printf '0 755\n'
            fi
        }
        if out=$(trusted_path /usr/local/linux-motd 2>&1); then exit 1; fi
        [[ $out == *'/usr is not owned by root (owner: oracul:oracul, UID: 1000, mode: 755)'* ]]
        mock_owner=0; mock_mode=775
        if out=$(trusted_path /usr/local/linux-motd 2>&1); then exit 1; fi
        [[ $out == *'/usr is group/world-writable (mode: 775)'* ]]
        mock_mode=757
        if out=$(trusted_path /usr/local/linux-motd 2>&1); then exit 1; fi
        [[ $out == *'/usr is group/world-writable (mode: 757)'* ]]
        mock_mode=755
        trusted_path /usr/local/linux-motd
        if out=$(trusted_path relative 2>&1); then exit 1; fi
        [[ $out == *'Unsafe path: relative'* ]]
    )
done
source <(sed -n '/^section() {/,/^os=/{ /^os=/!p; }' linux-motd.sh)
GREEN= YELLOW= RED= DIM= RESET= BLUE=
cols=100
WARN_PERCENT=80; CRIT_PERCENT=90
warns=('RAM|82|usage' '/mnt/m|95|usage (cached)')
alerts=('System reboot required')
os_eol_alerts=('red|Ubuntu support ended')
eol_alerts=('yellow|Redis support ends soon' 'red|PostgreSQL support ended' 'yellow|PHP support ends soon' 'red|MariaDB support ended' 'red|Node.js support ended')
failed=('zeta.service' 'alpha.service')
actual=$(render_alerts)
expected=$'\nSystem alerts\nCRITICAL: /mnt/m usage (cached) 95%\nCRITICAL: Ubuntu support ended\nCRITICAL: MariaDB support ended\nCRITICAL: Node.js support ended\nCRITICAL: PostgreSQL support ended\nFAILED: alpha.service\nFAILED: zeta.service\nWARNING: RAM usage 82%\nWARNING: System reboot required\nWARNING: PHP support ends soon\nWARNING: Redis support ends soon'
[[ $actual == "$expected" ]]
# Severity and order must not depend on ANSI colors.
RED=$'\033[31m'; YELLOW=$'\033[33m'; BLUE=$'\033[36m'; RESET=$'\033[0m'
[[ $(render_alerts | sed $'s/\033\\[[0-9;]*m//g') == "$expected" ]]
RED= YELLOW= BLUE= RESET=
# OS warning must precede alphabetically earlier software warnings too.
os_eol_alerts=('yellow|Ubuntu support ends soon')
warns=(); alerts=(); failed=(); eol_alerts=('yellow|Firebird support ends soon')
[[ $(render_alerts) == $'\nSystem alerts\nWARNING: Ubuntu support ends soon\nWARNING: Firebird support ends soon' ]]
warns=(); alerts=(); os_eol_alerts=(); eol_alerts=(); failed=()
[[ $(render_alerts) == $'\nSystem alerts' ]]
# Exercise actual memory rendering for both, ZRAM-only, disk-only and no swap.
for scenario in both zram disk none; do
    (
        warns=()
        usage_line RAM 1000 2000 1000 50
        case $scenario in
            both) st=1000; sf=50; zt=500; zu=475; expected='RAM ZRAM Swap' ;;
            zram) st=500; sf=25; zt=500; zu=475; expected='RAM ZRAM' ;;
            disk) st=500; sf=25; zt=0; zu=0; expected='RAM Swap' ;;
            none) st=0; sf=0; zt=0; zu=0; expected='RAM Swap' ;;
        esac
        orig=0; physical=0; zstats=0; zram_ram_denied=0; zram_alg_denied=0; swap_denied=0; algorithms=()
        source <(sed -n '/^if (( zt > 0 )); then$/,/^memory_count=/p' linux-motd.sh)
        [[ ${labels[*]} == "$expected" && $memory_count == ${#labels[@]} ]]
        if [[ $scenario == none ]]; then [[ ${statuses[1]} == 'Not configured' ]]; fi
    )
done
printf 'PASS: trusted path diagnostics, memory order and severity grouping.\n'
