#!/usr/bin/env bash
set -u
BASE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P) || exit 1
source "$BASE/common.sh"
load_config "$BASE/config.conf"
if [[ ${1:-} == --login ]]; then
    [[ -n ${SSH_TTY:-} && -n ${SSH_CONNECTION:-} && -t 0 && -t 1 ]] || exit 0
    if (( EUID != 0 )); then
        groups=$(timeout 1s id -Gn 2>/dev/null) || exit 0
        allowed=0
        for group in $ADMIN_GROUPS; do [[ " $groups " == *" $group "* ]] && allowed=1; done
        (( allowed )) || exit 0
    fi
elif [[ $# != 0 ]]; then
    echo 'Usage: linux-motd.sh [--login]' >&2; exit 2
fi

GREEN= YELLOW= RED= DIM= RESET= BLUE=
if (( SHOW_COLORS )) && [[ -t 1 && ${TERM:-dumb} != dumb && ! -v NO_COLOR ]]; then
    GREEN=$'\033[32m'; YELLOW=$'\033[33m'; RED=$'\033[31m'; DIM=$'\033[2m'; RESET=$'\033[0m'; BLUE=$'\033[36m'
fi
FULL='#'; EMPTY='-'
if [[ $(locale charmap 2>/dev/null) == UTF-8 ]]; then FULL='█'; EMPTY='░'; fi
export LC_ALL=C
cols=${COLUMNS:-80}
if [[ -t 1 ]]; then
    size=$(stty size <&1 2>/dev/null) && cols=${size##* }
fi
[[ $cols =~ ^[0-9]{1,4}$ ]] && (( cols > 0 )) || cols=80
width=$BAR_WIDTH
# Reserve shared columns; shrink the bar first, then use an explicit stacked layout.
label_width=18; value_width=24; free_width=19
max_bar=$((cols-label_width-value_width-free_width-9))
if (( max_bar < width )); then width=$max_bar; fi
(( width >= 5 )) || width=5
if (( ! SHOW_BARS )); then width=0; fi
stacked=0
(( cols >= label_width+width+value_width+free_width+9 )) || stacked=1
section() { printf '\n%s%s%s\n' "$BLUE" "$1" "$RESET"; }
line_rule() { local n=$cols line; (( n > 120 )) && n=120; printf -v line '%*s' "$n" ''; printf '%s%s%s\n' "$DIM" "${line// /-}" "$RESET"; }
# Use one common start position for the right-hand fields.
second_col=$((cols/2)); (( second_col > 60 )) && second_col=60
pair() {
    local left=$1 right=$2
    if [[ -z $right ]]; then printf '%s\n' "$left"
    elif (( ${#left}+2 <= second_col && second_col+${#right} <= cols )); then printf '%-*s%s\n' "$second_col" "$left" "$right"
    else printf '%s\n%s\n' "$left" "$right"; fi
}

human() {
    local n=$1 unit=B rem=0 tenth=0 u
    for u in KiB MiB GiB TiB PiB EiB; do
        (( n >= 1024 )) || break
        rem=$((n%1024)); n=$((n/1024)); unit=$u
    done
    tenth=$(( (rem*10+512)/1024 )); if (( tenth == 10 )); then n=$((n+1)); tenth=0; fi
    if [[ $unit == B || $tenth == 0 || $n -ge 100 ]]; then printf '%s %s' "$n" "$unit"; else printf '%s.%s %s' "$n" "$tenth" "$unit"; fi
}
clean() { local s=$1; s=${s//[[:cntrl:]]/?}; s=${s//|/?}; printf '%s' "$s"; }
usage_line() {
    local label=$1 used=$2 total=$3 available=$4 pct=$5 note=${6:-} color=$GREEN filled i bar= rest
    if (( pct >= CRIT_PERCENT )); then color=$RED; elif (( pct >= WARN_PERCENT )); then color=$YELLOW; fi
    if (( SHOW_BARS )); then
        filled=$(( (pct*width+50)/100 )); (( filled > width )) && filled=$width
        for ((i=0;i<filled;i++)); do bar+=$FULL; done
        rest=; for ((i=filled;i<width;i++)); do rest+=$EMPTY; done
        bar="$color$bar$RESET$DIM$rest$RESET "
    fi
    local values freeval
    label=$(clean "$label")
    values="$(human "$used") / $(human "$total")"
    freeval="Free: $(human "$available")"
    if (( ! stacked && ${#label} < label_width && ${#values} < value_width && ${#freeval} < free_width )); then
        printf '%-*s%s%s%3d%%%s  %-*s%s\n' "$label_width" "$label" "$bar" "$color" "$pct" "$RESET" "$value_width" "$values" "$freeval"
    else
        # All values are retained, even for long mount paths or narrow terminals.
        if (( ${#label}+width+7 <= cols )); then printf '%s  %s%s%3d%%%s\n' "$label" "$bar" "$color" "$pct" "$RESET"
        else printf '%s\n  %s%s%3d%%%s\n' "$label" "$bar" "$color" "$pct" "$RESET"; fi
        if (( ${#values}+${#freeval}+4 <= cols )); then printf '  %s  %s\n' "$values" "$freeval"
        else printf '  %s\n  %s\n' "$values" "$freeval"; fi
    fi
    if [[ -n $note ]]; then printf '  %s\n' "$note"; fi
}
warning() { local label=$1 pct=$2 what=$3; if (( pct >= CRIT_PERCENT )); then printf '%sCRITICAL: %s %s %s%%%s\n' "$RED" "$(clean "$label")" "$what" "$pct" "$RESET"; elif (( pct >= WARN_PERCENT )); then printf '%sWARNING: %s %s %s%%%s\n' "$YELLOW" "$(clean "$label")" "$what" "$pct" "$RESET"; fi; }

os=$(awk -F= '$1=="PRETTY_NAME" {v=substr($0,index($0,"=")+1); gsub(/^"|"$/,"",v); print v; exit}' /etc/os-release 2>/dev/null)
[[ -n $os ]] || os=Linux
read -r up _ < /proc/uptime; up=${up%%.*}; days=$((up/86400)); hours=$((up%86400/3600)); minutes=$((up%3600/60))
read -r l1 l5 l15 _ < /proc/loadavg
cores=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo '?')
model=$(awk -F: '/^model name[[:space:]]*:/ {m=$2; exit} /^Hardware[[:space:]]*:/ {h=$2} END {v=(m?m:h); sub(/^[[:space:]]+/,"",v); print v}' /proc/cpuinfo 2>/dev/null)
if [[ -z $model ]]; then model=$(uname -m); fi
version=$(cat "$BASE/VERSION" 2>/dev/null || echo unknown)
printf '\n%sLinux MOTD v%s | %s%s\n' "$BLUE" "$(clean "$version")" "$(clean "$(hostname)")" "$RESET"
if (( SHOW_PROJECT_URL )); then printf '%shttps://github.com/Maxima-Pridex/linux-motd%s\n' "$DIM" "$RESET"; fi
line_rule
clock=; if (( SHOW_SYSTEM_TIME )); then clock="Time: $(date '+%Y-%m-%d %H:%M:%S %Z (%:z)')"; fi
if (( SHOW_CPU_MODEL )); then cpu="CPU: $(clean "$model") ($cores logical CPUs)"; else cpu="CPU: $cores logical CPUs"; fi
# Shift the shared second column right if all long CPU/time fields fit.
if (( ${#cpu}+2 > second_col && ${#cpu}+2+${#clock} <= cols && ${#cpu}+2+32 <= cols )); then second_col=$((${#cpu}+2)); fi
pair "OS: $(clean "$os")" "Kernel: $(uname -r)"
pair "Uptime: ${days}d ${hours}h ${minutes}m" "$clock"
pair "$cpu" "Load: $l1 / $l5 / $l15"
if (( SHOW_IP )); then
    section 'Network interfaces'
    if command -v ip >/dev/null 2>&1; then
        ip -o addr show scope global 2>/dev/null | awk '$2 !~ /^(docker[0-9]*|veth.*|br-[0-9a-f]+|cni[0-9]*|virbr[0-9]*)$/ {printf "  %-15s %s\n",$2,$4}'
    else printf '  ip command unavailable\n'; fi
fi
section Memory
read -r mt ma st sf < <(awk '/^MemTotal:/ {mt=$2} /^MemAvailable:/ {ma=$2} /^SwapTotal:/ {st=$2} /^SwapFree:/ {sf=$2} END {print mt+0,ma+0,st+0,sf+0}' /proc/meminfo)
warns=()
if (( mt > 0 )); then p=$(((mt-ma)*100/mt)); usage_line RAM "$(((mt-ma)*1024))" "$((mt*1024))" "$((ma*1024))" "$p"; (( p >= WARN_PERCENT )) && warns+=("RAM|$p|usage"); fi
# Split active zram swap devices from other swap, not from RAM usage.
zt=0; zu=0; orig=0; physical=0; zstats=0; algorithms=()
if (( SHOW_ZRAM && st > 0 )); then
    while read -r dev typ total used priority; do
        [[ $dev =~ ^/dev/zram[0-9]+$ && $total =~ ^[0-9]+$ && $used =~ ^[0-9]+$ ]] || continue
        zt=$((zt+total)); zu=$((zu+used)); sys=/sys/block/${dev##*/}
        if read -r o c m _ 2>/dev/null < "$sys/mm_stat" && [[ $o =~ ^[0-9]+$ && $m =~ ^[0-9]+$ ]]; then orig=$((orig+o)); physical=$((physical+m)); else zstats=1; fi
        if [[ -r $sys/comp_algorithm ]]; then
            read -r alg < "$sys/comp_algorithm"; if [[ $alg =~ \[([a-zA-Z0-9_-]+)\] ]]; then algorithms+=("${BASH_REMATCH[1]}"); fi
        fi
    done < /proc/swaps
fi
# /proc/meminfo and /proc/swaps can change between reads. Avoid inconsistent subtraction.
if (( zt > st || zu > st-sf || zt-zu > sf || zu > zt )); then zt=0; zu=0; fi
if (( st-zt > 0 )); then
    dt=$((st-zt)); du=$((st-sf-zu)); p=$((du*100/dt)); name=Swap; (( zt > 0 )) && name='Swap (other)'
    usage_line "$name" "$((du*1024))" "$((dt*1024))" "$(((dt-du)*1024))" "$p"; (( p >= WARN_PERCENT )) && warns+=("$name|$p|usage")
elif (( st == 0 )); then printf 'Swap: Not configured\n'; fi
if (( zt > 0 )); then
    p=$((zu*100/zt)); usage_line ZRAM "$((zu*1024))" "$((zt*1024))" "$(((zt-zu)*1024))" "$p"; (( p >= WARN_PERCENT )) && warns+=("ZRAM|$p|usage")
    if (( ! zstats && physical > 0 )); then
        ratio=$(awk -v a="$orig" -v b="$physical" 'BEGIN{printf "%.1f:1",a/b}')
        printf '  ZRAM: %s data in %s RAM (%s)\n' "$(human "$orig")" "$(human "$physical")" "$ratio"
    fi
    if (( ${#algorithms[@]} )); then printf '  Compression: %s\n' "$(printf '%s\n' "${algorithms[@]}" | sort -u | paste -sd, -)"; fi
fi
section Filesystems
read_mounts
now=$(date +%s); shown=0
for i in "${!M_TARGET[@]}"; do
    target=${M_TARGET[i]}; type=${M_TYPE[i]}; mode=${M_MODE[i]}; note=; p=0; inode=-1
    label="$target ($type)"
    if [[ $mode == remote ]]; then
        (( SHOW_NETWORK_FS )) || continue
        key=$(mount_key "$target"); sig=$(mount_sig "$target" "${M_SOURCE[i]}" "$type" "${M_ID[i]}")
        if ! read_cache "$CACHE_ROOT/cache/$key" "$sig"; then
            printf '%s\n  %sPending collection / no cached data%s\n' "$(clean "$label")" "$YELLOW" "$RESET"; shown=1; continue
        fi
        if (( C_OK == 0 )); then
            if [[ $C_STATUS == collecting ]] && (( now-C_ATTEMPT <= 25 )); then
                printf '%s\n  %sPending collection%s\n' "$(clean "$label")" "$YELLOW" "$RESET"
            else
                printf '%s\n  %sUnavailable%s\n' "$(clean "$label")" "$RED" "$RESET"
            fi
            shown=1; continue
        fi
        age=$((now-C_OK)); (( age < 0 )) && age=0
        if [[ $C_STATUS == error ]] || { [[ $C_STATUS == collecting ]] && (( now-C_ATTEMPT > 25 )); } || (( age > NETWORK_INTERVAL*2+30 )); then note=" ${YELLOW}[stale: $((age/60)) min]${RESET}"; else note=" [cached: $((age/60)) min]"; fi
        total=$C_TOTAL; used=$C_USED; avail=$C_AVAIL; p=$C_PCT; inode=$C_INODE
    else
        if ! stats=$(fs_stats "$target"); then printf '%s\n  %sUnavailable%s\n' "$(clean "$label")" "$RED" "$RESET"; shown=1; continue; fi
        read -r total used avail p inode <<< "$stats"
    fi
    usage_line "$label" "$used" "$total" "$avail" "$p" "$note"; shown=1
    if (( p >= WARN_PERCENT )); then warns+=("$(clean "$target")|$p|usage$([[ $mode == remote ]] && printf ' (cached)')"); fi
    if (( inode >= WARN_PERCENT )); then warns+=("$(clean "$target")|$inode|inode usage$([[ $mode == remote ]] && printf ' (cached)')"); fi
done
(( shown )) || printf '  No supported filesystems found.\n'
reboot=Unknown
if (( SHOW_UPDATES )); then
    section 'System updates'
    collected=0; available=Unknown; security=Unknown; checked=Unknown; updated=Unknown
    if [[ -r $CACHE_ROOT/updates.cache ]]; then
        IFS=$'\t' read -r collected available security checked updated reboot < "$CACHE_ROOT/updates.cache" || :
        for k in collected available security checked updated; do [[ ${!k} =~ ^([0-9]{1,12}|Unknown|N/A)$ ]] || printf -v "$k" Unknown; done
    fi
    fmt_date() { if [[ $1 =~ ^[0-9]+$ && $1 != 0 ]]; then date -d "@$1" '+%Y-%m-%d %H:%M' 2>/dev/null || echo Unknown; else printf '%s' "$1"; fi; }
    pair "Available: $available" "Security: $security"
    pair "Last check: $(fmt_date "$checked")" "Last update: $(fmt_date "$updated")"
    if [[ $collected =~ ^[0-9]+$ ]] && (( collected > 0 )); then
        if (( now-collected > UPDATE_CHECK_INTERVAL*2+60 )); then printf '%s  Cached data stale%s\n' "$YELLOW" "$RESET"; fi
    else printf '  Pending collection / no cached data\n'; fi
    if [[ $checked =~ ^[0-9]+$ ]] && (( now-checked > 172800 )); then printf '%s  Package metadata older than 2 days%s\n' "$YELLOW" "$RESET"; fi
fi
alerts=()
if (( SHOW_REBOOT_REQUIRED )) && { [[ -e /run/reboot-required ]] || [[ $reboot == Yes ]]; }; then alerts+=('System reboot required'); fi
failed=()
if (( SHOW_FAILED_SERVICES )) && command -v systemctl >/dev/null; then
    if raw=$(timeout -k 1s 1s systemctl --no-pager --no-legend --plain --type=service --state=failed list-units 2>/dev/null); then
        while read -r unit _; do [[ $unit == *.service ]] && failed+=("$(clean "$unit")"); done <<< "$raw"
    fi
fi
if (( ${#warns[@]} || ${#alerts[@]} || ${#failed[@]} )); then
    section 'System alerts'
    for entry in "${warns[@]}"; do IFS='|' read -r label p what <<< "$entry"; warning "$label" "$p" "$what"; done
    for alert in "${alerts[@]}"; do printf '%sWARNING: %s%s\n' "$YELLOW" "$alert" "$RESET"; done
    for unit in "${failed[@]}"; do printf '%sFAILED: %s%s\n' "$RED" "$unit" "$RESET"; done
fi
line_rule
printf '\n'
