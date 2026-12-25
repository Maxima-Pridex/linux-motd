#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
source ./common.sh
export LC_ALL=C
# Simulate physical CPU topology, VM, container and unavailable data.
mock_virt=none
systemd-detect-virt() {
    case "${1:-}" in
        --container) [[ $mock_virt == container ]];;
        --vm) [[ $mock_virt == kvm ]];;
        *) printf '%s\n' "$mock_virt"; [[ $mock_virt != none ]];;
    esac
}
fixture=$'0,0,0\n1,0,0\n2,0,1\n3,0,1\n4,1,0\n5,1,0\n6,1,1\n7,1,1'
lscpu() { printf '%s\n' "$fixture"; }
cpu_topology 8; [[ $CPU_TOPOLOGY == '4C / 8T' && $CPU_SOCKETS == 2 ]]
fixture=$'0,0,0\n1,0,0\n2,0,1\n3,0,2'
cpu_topology 4; [[ $CPU_TOPOLOGY == '3C / 4T' && $CPU_SOCKETS == 1 ]]
cpu_topology 5; [[ $CPU_TOPOLOGY == '5 logical CPUs' ]]
fixture=$'0,0,0\n1,-,1'
cpu_topology 2; [[ $CPU_TOPOLOGY == '2 logical CPUs' ]]
mock_virt=kvm; cpu_topology 6; [[ $CPU_TOPOLOGY == '6 vCPU' && $CPU_SOCKETS == 1 ]]
mock_virt=container; cpu_topology 6; [[ $CPU_TOPOLOGY == '6 logical CPUs' ]]
# Exercise the exact renderer with deterministic portal-like data.
# Only extract definitions (no host collection or installed configuration).
source <(sed -n '/^section() {/,/^render_layout()/{ /^render_layout()/!p; }' linux-motd.sh)
GREEN= YELLOW= RED= DIM= RESET= BLUE= FULL='#' EMPTY='-'
SHOW_BARS=0
cpu='CPU: AMD EPYC 7763 64-Core Processor (6 vCPU)'
load='Load: 0.44 / 0.21 / 0.12'
osline='OS: CentOS Stream 9'; kernel='Kernel: 5.14.0-539.el9.x86_64'
clock='Time: 2026-12-12 17:00:53 MSK (+03:00)'; uptime='Uptime: 21d 23h 20m'
usage_line RAM 8697308774 10415295692 1717986918 84
usage_line ZRAM 6657199308 8589934592 1932735284 77 '' '(lzo-rle, Ratio: 2.6, RAM: 2.4 GiB)'
memory_count=2
usage_line '/home/bitrix/www/upload/disk (fuse.sshfs)' 382252089344 474593886208 70652212019 85
for cols in 40 60 80 100 120 160; do
    second_col=$(layout_column "$cols" "${#clock}" Resources "$osline" "$uptime" "$cpu" "${labels[@]}" "${labels[1]} ${details[1]}" 'Last check: 0000-00-00 00:00')
    out=$(pair "$osline" "$kernel"; pair "$uptime" "$clock"; pair "$cpu" "$load"; render_resources; pair 'Available: 82' 'Security: N/A')
    if (( cols >= 100 )); then
        grep -q '^CPU:.*Load:' <<< "$out"
        grep -q '^ZRAM .*77%' <<< "$out"
        grep -q '^/home/bitrix/www/upload/disk .*85%' <<< "$out"
        awk -v col="$((second_col+1))" '
            /^OS:/ {if(index($0,"Kernel:")!=col)exit 1}
            /^Uptime:/ {if(index($0,"Time:")!=col)exit 1}
            /^CPU:/ {if(index($0,"Load:")!=col)exit 1}
            /^Resources/ {if(index($0,"Use")!=col)exit 1}
            /^RAM/ {if(index($0,"84%")!=col)exit 1}
            /^ZRAM/ {if(index($0,"77%")!=col)exit 1}
            /^\/home/ {if(index($0,"85%")!=col)exit 1}
            /^Available:/ {if(index($0,"Security:")!=col)exit 1}
        ' <<< "$out"
    fi
    awk -v width="$cols" 'length($0)>width && $0 !~ /^(CPU:|\/home)/ {exit 1}' <<< "$out"
    grep -q 'Ratio: 2.6' <<< "$out"
    grep -q '65.8 GiB' <<< "$out"
done
printf 'PASS: CPU topology and adaptive shared-column layout (40/60/80/100/120/160 columns).\n'
