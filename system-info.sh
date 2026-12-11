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
    echo 'Usage: system-info.sh [--login]' >&2; exit 2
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
if (( cols < 80 )); then width=$((BAR_WIDTH*cols/80)); (( width >= 5 )) || width=5; fi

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
    local values prefix plain_note
    label=$(clean "$label")
    values="$(human "$used") / $(human "$total")  (free $(human "$available"))"
    plain_note=$note; [[ -n $YELLOW ]] && plain_note=${plain_note//"$YELLOW"/}; [[ -n $RESET ]] && plain_note=${plain_note//"$RESET"/}
    if (( cols >= 16 + width*SHOW_BARS + 8 + ${#values} + ${#plain_note} && ${#label} <= 15 )); then
        printf '%-16s' "$label"
    else
        printf '%s\n  ' "$label"
    fi
    printf '%s%s%3d%%%s  %s%s\n' "$bar" "$color" "$pct" "$RESET" "$values" "$note"
}
warning() { local label=$1 pct=$2 what=$3; if (( pct >= CRIT_PERCENT )); then printf '%sCRITICAL: %s %s %s%%%s\n' "$RED" "$(clean "$label")" "$what" "$pct" "$RESET"; elif (( pct >= WARN_PERCENT )); then printf '%sWARNING: %s %s %s%%%s\n' "$YELLOW" "$(clean "$label")" "$what" "$pct" "$RESET"; fi; }

os=$(awk -F= '$1=="PRETTY_NAME" {v=substr($0,index($0,"=")+1); gsub(/^"|"$/,"",v); print v; exit}' /etc/os-release 2>/dev/null)
[[ -n $os ]] || os=Linux
read -r up _ < /proc/uptime; up=${up%%.*}; days=$((up/86400)); hours=$((up%86400/3600)); minutes=$((up%3600/60))
read -r l1 l5 l15 _ < /proc/loadavg
cores=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo '?')
model=$(awk -F: '/^model name[[:space:]]*:/ {m=$2; exit} /^Hardware[[:space:]]*:/ {h=$2} END {v=(m?m:h); sub(/^[[:space:]]+/,"",v); print v}' /proc/cpuinfo 2>/dev/null)
if [[ -z $model ]]; then model=$(uname -m); fi
separator="—"; [[ $FULL == "#" ]] && separator="-"
printf '\n%sSystem information %s %s%s\n' "$BLUE" "$separator" "$(clean "$(hostname)")" "$RESET"
printf 'OS:      %s\nKernel:  %s\nUptime:  %sd %sh %sm\n' "$(clean "$os")" "$(uname -r)" "$days" "$hours" "$minutes"
if (( SHOW_CPU_MODEL )); then printf 'CPU:     %s (%s logical CPUs)\n' "$(clean "$model")" "$cores"; else printf 'CPU:     %s logical CPUs\n' "$cores"; fi
printf 'Load:    %s / %s / %s\n\n' "$l1" "$l5" "$l15"
read -r mt ma st sf < <(awk '/^MemTotal:/ {mt=$2} /^MemAvailable:/ {ma=$2} /^SwapTotal:/ {st=$2} /^SwapFree:/ {sf=$2} END {print mt+0,ma+0,st+0,sf+0}' /proc/meminfo)
warns=()
if (( mt > 0 )); then p=$(((mt-ma)*100/mt)); usage_line RAM "$(((mt-ma)*1024))" "$((mt*1024))" "$((ma*1024))" "$p"; (( p >= WARN_PERCENT )) && warns+=("RAM|$p|usage"); fi
if (( st > 0 )); then p=$(((st-sf)*100/st)); usage_line Swap "$(((st-sf)*1024))" "$((st*1024))" "$((sf*1024))" "$p"; (( p >= WARN_PERCENT )) && warns+=("Swap|$p|usage"); else printf 'Swap:    Not configured\n'; fi

printf '\nFilesystems\n'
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
if (( SHOW_IP )); then
    printf '\nNetwork interfaces\n'
    if command -v ip >/dev/null 2>&1; then
        ip -o addr show scope global 2>/dev/null | awk '$2 !~ /^(docker[0-9]*|veth.*|br-[0-9a-f]+|cni[0-9]*|virbr[0-9]*)$/ {printf "  %-15s %s\n",$2,$4}'
    else printf '  ip command unavailable\n'; fi
fi
if [[ -e /run/reboot-required ]]; then printf '\n%sWARNING: System reboot required%s\n' "$YELLOW" "$RESET"; fi
if (( ${#warns[@]} )); then
    printf '\n'; for entry in "${warns[@]}"; do IFS='|' read -r label p what <<< "$entry"; warning "$label" "$p" "$what"; done
fi
printf '\n'
