#!/usr/bin/env bash
set -u
(( $# <= 1 )) || exit 2
run_mode=${1:-}
if [[ $run_mode == --login ]]; then
    [[ -n ${SSH_TTY:-} && -n ${SSH_CONNECTION:-} && -t 0 && -t 1 ]] || exit 0
fi
cols=${COLUMNS:-80}
if [[ -t 1 ]]; then
    size=$(stty size 2>/dev/null <&3) && [[ ${size##* } =~ ^[1-9][0-9]{0,3}$ ]] && cols=${size##* }
fi 3<&1
[[ $cols =~ ^[0-9]{1,4}$ ]] && (( cols > 0 )) || cols=80

# A checkout can still be previewed without installing systemd units.
if [[ -z $run_mode && -r /etc/linux-motd/install-path ]]; then
    IFS= read -r installed < /etc/linux-motd/install-path || installed=
    [[ ${BASH_SOURCE[0]} -ef $installed/linux-motd.sh ]] && run_mode=--cached
fi
case $run_mode in
    --cached|--login|''|--refresh|--live) ;;
    *) echo 'Usage: linux-motd.sh [--cached|--live|--refresh|--login]' >&2; exit 2 ;;
esac
BASE=${BASH_SOURCE[0]%/*}
[[ $BASE != "${BASH_SOURCE[0]}" ]] || BASE=.
source "$BASE/common.sh" || exit 1
load_config "$BASE/config.conf"
GRAY= GREEN= YELLOW= RED= DIM= RESET= BLUE=
if (( SHOW_COLORS )) && [[ -t 1 && ${TERM:-dumb} != dumb && ! -v NO_COLOR ]]; then
    GRAY=$'\033[90m'; GREEN=$'\033[32m'; YELLOW=$'\033[33m'; RED=$'\033[31m'; DIM=$'\033[2m'; RESET=$'\033[0m'; BLUE=$'\033[36m'
fi
FULL='#'; EMPTY='-'
case ${LC_ALL:-${LC_CTYPE:-${LANG:-}}} in
    *[Uu][Tt][Ff]-8*|*[Uu][Tt][Ff]8*) FULL='█'; EMPTY='░' ;;
esac
export LC_ALL=C
# Only symbolic status values cross the cache boundary.
if [[ $run_mode == --refresh ]]; then
    GREEN=green YELLOW=yellow RED=red DIM=dim
fi
section() { printf '\n%s%s%s\n' "$BLUE" "$1" "$RESET"; }
second_col=0
pair() {
    local left=$1 right=$2 painted=${3:-$2} painted_left=${4:-$1}
    if [[ -z $right ]]; then printf '%s\n' "$painted_left"
    elif (( ${#left}+2 <= second_col && second_col+${#right} <= cols )); then printf '%s%*s%s\n' "$painted_left" "$((second_col-${#left}))" '' "$painted"
    else printf '%s\n%s\n' "$painted_left" "$painted"; fi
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
# Collect rows before rendering, so memory and all filesystems share widths.
labels=(); uses=(); useds=(); totals=(); frees=(); notes=(); details=(); statuses=(); statuscolors=()
usage_line() {
    labels+=("$(clean "$1")"); uses+=("$5"); useds+=("$(human "$2")"); totals+=("$(human "$3")"); frees+=("$(human "$4")"); notes+=("${6:-}"); details+=("${7:-}"); statuses+=(""); statuscolors+=("")
}
status_row() { labels+=("$(clean "$1")"); uses+=(""); useds+=(""); totals+=(""); frees+=(""); notes+=(""); details+=(""); statuses+=("$2"); statuscolors+=("$3"); }
# ZRAM is the preferred swap tier, so filling it alone is not critical.
resource_level() {
    local label=$1 pct=$2
    level=normal
    if [[ $label == ZRAM ]]; then
        if (( pct >= 95 && zt == st )); then
            level=critical
        elif (( pct >= 90 )); then
            level=warning
        fi
    elif [[ $label == 'Total swap' ]] || (( pct >= CRIT_PERCENT )); then
        level=critical
    elif (( pct >= WARN_PERCENT )); then
        level=warning
    fi
}
usage_color() {
    local level
    resource_level "$1" "$2"
    case $level in
        critical) color=$RED ;;
        warning) color=$YELLOW ;;
        *) color=$GREEN ;;
    esac
}
print_path() {
    local line=$1
    while (( cols > 2 && ${#line}>cols )); do
        printf '%s\n' "${line:0:cols}"
        line="  ${line:cols}"
    done
    printf '%s\n' "$line"
}
render_binds() {
    local parent=${bind_rows[$1]:-} b arrow='->' line
    [[ -n $parent ]] || return 0
    [[ $FULL != '#' ]] && arrow='↳'
    for b in "${!M_PARENT[@]}"; do
        [[ ${M_PARENT[b]} == "$parent" ]] || continue
        line="  $arrow $(clean "${M_TARGET[b]}") (bind)"
        print_path "$line"
    done
}
render_resources() {
    local i label detail pct color bar filled j empty used total free note
    local uw=4 tw=5 fw=4 gap=2 bw=0 need=0
    for i in "${!labels[@]}"; do
        (( ${#useds[i]} > uw )) && uw=${#useds[i]}
        (( ${#totals[i]} > tw )) && tw=${#totals[i]}
        (( ${#frees[i]} > fw )) && fw=${#frees[i]}
    done
    # Prefer the shared second column. Reduce spaces first, then optional bars.
    (( second_col+4+uw+tw+fw+3*gap <= cols )) || gap=1
    if (( SHOW_BARS )); then
        bw=$((cols-second_col-4-uw-tw-fw-4*gap)); (( bw > BAR_WIDTH )) && bw=$BAR_WIDTH
        (( bw >= 5 )) || bw=0
    fi
    need=$((second_col+4+uw+tw+fw+3*gap+(bw>0?bw+gap:0)))
    printf '\n'
    if (( need <= cols && second_col >= 11 )); then
        printf '%s%-*s%-4s' "$BLUE" "$second_col" Resources Use
        (( bw )) && printf '%*s%-*s' "$gap" '' "$bw" Bar
        printf '%*s%-*s%*s%-*s%*s%-*s%s\n' "$gap" '' "$uw" Used "$gap" '' "$tw" Total "$gap" '' "$fw" Free "$RESET"
    else printf '%sResources%s\n' "$BLUE" "$RESET"; fi
    for i in "${!labels[@]}"; do
        (( i == memory_count && i > 0 )) && printf '\n'
        label=${labels[i]}; detail=${details[i]}; note=${notes[i]}; pct=${uses[i]}; bar=; empty=
        if [[ -n ${statuses[i]} ]]; then
            if (( ${#label}+2 <= second_col && second_col+${#statuses[i]} <= cols )); then printf '%-*s%s%s%s\n' "$second_col" "$label" "${statuscolors[i]}" "${statuses[i]}" "$RESET"
            else print_path "$label"; printf '  %s%s%s\n' "${statuscolors[i]}" "${statuses[i]}" "$RESET"; fi
            render_binds "$i"
            continue
        fi
        usage_color "$label" "$pct"; used=${useds[i]}; total=${totals[i]}; free=${frees[i]}
        if (( bw )); then
            filled=$(( (pct*bw+50)/100 )); (( filled > bw )) && filled=$bw
            for ((j=0;j<filled;j++)); do bar+=$FULL; done
            for ((j=filled;j<bw;j++)); do empty+=$EMPTY; done
        fi
        if (( need <= cols && second_col >= 11 )); then
            if [[ -n $detail && $((${#label}+1+${#detail}+2)) -le $second_col ]]; then
                printf '%s %s%s%s%*s' "$label" "$DIM" "$detail" "$RESET" "$((second_col-${#label}-1-${#detail}))" ''; detail=
            elif (( ${#label}+2 <= second_col )); then printf '%-*s' "$second_col" "$label"
            else print_path "$label"; printf '%*s' "$second_col" ''; fi
            printf '%s%-4s%s' "$color" "$pct%" "$RESET"
            (( bw )) && printf '%*s%s%s%s%s%s%s' "$gap" '' "$color" "$bar" "$RESET" "$DIM" "$empty" "$RESET"
            printf '%*s%-*s%*s%-*s%*s%-*s\n' "$gap" '' "$uw" "$used" "$gap" '' "$tw" "$total" "$gap" '' "$fw" "$free"
        else
            if (( ${#label}+2+${#pct}+1 <= cols )); then
                printf '%s  %s%s%%%s\n' "$label" "$color" "$pct" "$RESET"
            else print_path "$label"; printf '  %s%s%%%s\n' "$color" "$pct" "$RESET"; fi
            if (( ${#used}+${#total}+${#free}+12 <= cols )); then printf '  %s / %s  Free: %s\n' "$used" "$total" "$free"
            else printf '  Used: %s\n  Total: %s\n  Free: %s\n' "$used" "$total" "$free"; fi
        fi
        [[ -z $detail ]] || printf '  %s%s%s\n' "$DIM" "$detail" "$RESET"
        [[ -z $note ]] || printf '  %s%s%s\n' "$YELLOW" "$note" "$RESET"
        render_binds "$i"
    done
}
# Collect PSI only while building a snapshot or a live preview.
# Compare hundredths and truncate to one decimal to avoid crossing a threshold.
collect_pressure_alerts() {
    local resource label warning critical kind short medium long rest value amount severity
    for resource in cpu memory io; do
        case $resource in
            cpu)    label=CPU;    warning=20; critical=50 ;;
            memory) label=Memory; warning=2;  critical=10 ;;
            io)     label=I/O;    warning=10; critical=30 ;;
        esac
        if ! read -r kind short medium long rest 2>/dev/null < "/proc/pressure/$resource"; then
            continue
        fi
        [[ $kind == some && $long =~ ^avg300=([0-9]{1,3})[.]([0-9]{2})$ ]] || continue
        amount=$((10#${BASH_REMATCH[1]} * 100 + 10#${BASH_REMATCH[2]}))
        (( amount >= warning * 100 && amount <= 10000 )) || continue
        severity=yellow
        if (( amount >= critical * 100 )); then severity=red; fi
        printf -v value '%d.%d' "$((amount / 100))" "$((amount / 10 % 10))"
        system_alerts+=("$severity|$label pressure $value% over the last 5 minutes")
    done
}

render_alerts() {
    local severity entry label p what level message alert unit color prefix
    section 'System alerts'
    # CRITICAL, FAILED, WARNING; system messages precede software lifecycle alerts.
    for severity in red yellow; do
        if [[ $severity == yellow ]]; then
            for unit in "${failed[@]}"; do
                [[ -n $unit ]] || continue
                printf '%sFAILED: %s%s\n' "$RED" "$unit" "$RESET"
            done
        fi
        for entry in "${warns[@]}"; do
            IFS='|' read -r label p what <<< "$entry"
            resource_level "$label" "$p"
            case $severity:$level in
                red:critical) color=$RED; prefix=CRITICAL ;;
                yellow:warning) color=$YELLOW; prefix=WARNING ;;
                *) continue ;;
            esac
            printf '%s%s: %s %s %s%%%s\n' "$color" "$prefix" "$(clean "$label")" "$what" "$p" "$RESET"
        done
        if [[ $severity == yellow ]]; then
            for alert in "${alerts[@]}"; do
                printf '%s%s%s\n' "$YELLOW" "$(motd_wrap_line "$cols" "WARNING: $alert")" "$RESET"
            done
        fi
        case $severity in red) color=$RED; prefix=CRITICAL;; yellow) color=$YELLOW; prefix=WARNING;; esac
        # System alerts include OS lifecycle and PSI. Sort software by product name, not severity or date.
        for entry in "${system_alerts[@]}" "${eol_alerts[@]}"; do
            IFS='|' read -r level message <<< "$entry"
            [[ $level == "$severity" ]] || continue
            printf '%s%s%s\n' "$color" "$(motd_wrap_line "$cols" "$prefix: $message")" "$RESET"
        done
    done
    for entry in "${eol_alerts[@]}"; do
        IFS='|' read -r level message <<< "$entry"
        [[ $level == dim ]] || continue
        printf '%s%s%s\n' "$GRAY" "$(motd_wrap_line "$cols" "$message")" "$RESET"
    done
    return 0
}

# These two values should match the instant of display, even on a stale cache.
display_time() {
    local up offset
    clock=
    if (( SHOW_SYSTEM_TIME )); then
        printf -v clock 'Time: %(%Y-%m-%d %H:%M:%S %Z)T' "$current"
        printf -v offset '%(%z)T' "$current"
        [[ $offset =~ ^[+-][0-9]{4}$ ]] && clock+=" (${offset:0:3}:${offset:3})"
    fi
    if read -r up _ 2>/dev/null < /proc/uptime && [[ ${up%%.*} =~ ^[0-9]+$ ]]; then
        up=${up%%.*}
        uptime="Uptime: $((up/86400))d $((up%86400/3600))h $((up%3600/60))m"
    fi
}

render_layout() {
    local current
    printf -v current '%(%s)T' -1
    display_time
    local cols=$1
    # Fit the largest useful left label, including full ZRAM descriptions, while
    # reserving the actual right fields and the minimum resource-table spacing.
    right_need=0
    for field in "$kernel" "$clock" "$load"; do
        (( ${#field} > right_need )) && right_need=${#field}
    done
    update_labels=()
    if (( SHOW_UPDATES )); then
        # Bound the formatted dates and validated 12-digit update counts.
        for field in 'Last update: 0000-00-00 00:00' 'Security: 000000000000'; do
            (( ${#field} > right_need )) && right_need=${#field}
        done
        update_labels=('Last check: ~0000-00-00 00:00' 'Available: 000000000000')
    fi
    uw=4; tw=5; fw=4
    for i in "${!labels[@]}"; do
        (( ${#useds[i]} > uw )) && uw=${#useds[i]}
        (( ${#totals[i]} > tw )) && tw=${#totals[i]}
        (( ${#frees[i]} > fw )) && fw=${#frees[i]}
        (( ${#statuses[i]} > right_need )) && right_need=${#statuses[i]}
    done
    need=$((4+uw+tw+fw+3)); (( need > right_need )) && right_need=$need
    # Keep room for the minimum visible bar when explicitly enabled and feasible.
    if (( SHOW_BARS && cols >= 11+need+6 && need+6 > right_need )); then right_need=$((need+6)); fi
    layout_labels=()
    for i in "${!labels[@]}"; do
        [[ -z ${details[i]} ]] || layout_labels+=("${labels[i]} ${details[i]}")
    done
    second_col=$(layout_column "$cols" "$right_need" Resources "$osline" "$uptime" "$cpu" "${labels[@]}" "${layout_labels[@]}" "${update_labels[@]}")
    printf '\n%s%s%s' "$BLUE" "$title" "$RESET"
    if (( SHOW_PROJECT_URL )); then if (( ${#title}+2+${#url} <= cols )); then printf '  %s%s%s' "$DIM" "$url" "$RESET"; else printf '\n%s%s%s' "$DIM" "$url" "$RESET"; fi; fi
    printf '\n\n'
    pair "$os_full" "$kernel" "$kernel" "$os_painted"; pair "$uptime" "$clock"; pair "$cpu" "$load"
    if (( SHOW_IP )); then
        network=Network:\ ; sep=; found=0
        if (( have_ip )); then
            while IFS= read -r item; do
                [[ -n $item ]] || continue; found=1
                item=$(clean "$item")
                if (( ${#network}+${#sep}+${#item} > cols && ${#network} > 9 )); then printf '%s\n' "$network"; network="         $item"; else network+="$sep$item"; fi; sep=', '
            done <<< "$addresses"
            (( found )) || network+='No global addresses'
        else network+='ip command unavailable'; fi
        printf '%s\n' "$network"
    fi
    render_resources
    (( shown )) || printf '  No supported filesystems found.\n'
    if (( SHOW_UPDATES )); then
        section 'System updates'
        left="Available: $available"; right="Security: $security"
        if (( ${#left}+2 <= second_col && second_col+${#right} <= cols )); then
            printf 'Available: %s%s%s%*sSecurity: %s%s%s\n' "$ac" "$available" "$RESET" "$((second_col-${#left}))" '' "$sc" "$security" "$RESET"
        else printf 'Available: %s%s%s\nSecurity: %s%s%s\n' "$ac" "$available" "$RESET" "$sc" "$security" "$RESET"; fi
        pair "Last check: $check_display" "Last update: $last_update"
        case $schedule in
            Running*) printf '%s%s%s\n' "$BLUE" "$(motd_wrap_line "$cols" "Auto update: $schedule")" "$RESET";;
            Failed) printf '%s%s%s\n' "$RED" "$(motd_wrap_line "$cols" "Auto update: $schedule")" "$RESET";;
            *) motd_wrap_line "$cols" "Auto update: $schedule";;
        esac
        if (( cache_denied )); then printf '%s  Permission denied (update cache)%s\n' "$YELLOW" "$RESET"
        elif [[ $collected =~ ^[0-9]+$ ]] && (( collected > 0 )); then
            if (( now-collected > UPDATE_CHECK_INTERVAL*2+60 )); then printf '%s  Cached data stale%s\n' "$YELLOW" "$RESET"; fi
        else printf '  Pending collection / no cached data\n'; fi
        if [[ $checked =~ ^[0-9]+$ ]] && (( now-checked > 172800 )); then printf '%s  Last package check older than 2 days%s\n' "$YELLOW" "$RESET"; fi
    fi
    if (( ${#warns[@]} || ${#alerts[@]} || ${#failed[@]} || ${#system_alerts[@]} || ${#eol_alerts[@]} )); then
        render_alerts
    fi
    printf '\n'
}

# NUL-delimited values in fixed order. Only names from these lists are
# assigned. Never source the cache or interpret its contents as shell code.
snapshot=$CACHE_ROOT/summary.cache
fields=(now title url osline OS_SUPPORT_LEVEL OS_SUPPORT_TEXT kernel uptime clock cpu load
    have_ip addresses shown memory_count zt st available security ac sc check_display
    last_update schedule collected checked cache_denied)
lists=(labels uses useds totals frees notes details statuses statuscolors
    warns alerts failed system_alerts eol_alerts row_parents bind_parents bind_paths)

save_snapshot() {
    local key i tmp
    row_parents=(); bind_parents=(); bind_paths=()
    for i in "${!labels[@]}"; do row_parents+=("${bind_rows[i]:-}"); done
    for i in "${!M_PARENT[@]}"; do
        bind_parents+=("${M_PARENT[i]}"); bind_paths+=("$(clean "${M_TARGET[i]}")")
    done
    install -d -m 0755 "$CACHE_ROOT" || return 1
    tmp=$(mktemp "$CACHE_ROOT/.summary.XXXXXXXX") || return 1
    trap 'rm -f -- "$tmp"; trap - RETURN' RETURN
    {
        printf 'MOTD1\0' || return 1
        for key in "${fields[@]}"; do printf '%s\0' "${!key-}" || return 1; done
        for key in "${lists[@]}"; do
            local -n items=$key
            printf '%s\0' "${#items[@]}" || return 1
            if (( ${#items[@]} )); then printf '%s\0' "${items[@]}" || return 1; fi
        done
        printf 'END\0' || return 1
    } > "$tmp" || return 1
    chmod 0644 "$tmp" && mv -fT -- "$tmp" "$snapshot"
}

restore_snapshot() {
    local key n pos=1 value i
    local -a data
    [[ -r $snapshot ]] && mapfile -d '' -t data < "$snapshot" || return 1
    [[ ${data[0]-} == MOTD1 ]] || return 1
    for key in "${fields[@]}"; do
        printf -v "$key" '%s' "${data[pos]-}"
        ((pos++))
    done
    for key in "${lists[@]}"; do
        n=${data[pos]-}; ((pos++))
        [[ $n =~ ^(0|[1-9][0-9]{0,5})$ ]] && (( pos+n < ${#data[@]} )) || return 1
        local -n items=$key
        items=("${data[@]:pos:n}")
        ((pos+=n))
    done
    [[ ${data[pos]-} == END && $now =~ ^[1-9][0-9]{8,10}$ ]] || return 1
    (( pos+1 == ${#data[@]} )) || return 1
    for value in "$have_ip" "$shown" "$memory_count" "$zt" "$st" "${cache_denied:-0}" "${uses[@]}"; do
        [[ -z $value || $value =~ ^(0|[1-9][0-9]{0,17})$ ]] || return 1
    done
    for key in uses useds totals frees notes details statuses statuscolors row_parents; do
        local -n column=$key
        (( ${#column[@]} == ${#labels[@]} )) || return 1
    done
    (( ${#bind_paths[@]} == ${#bind_parents[@]} )) || return 1
    bind_rows=("${row_parents[@]}"); M_PARENT=("${bind_parents[@]}"); M_TARGET=("${bind_paths[@]}")
    for key in ac sc OS_SUPPORT_LEVEL "${!statuscolors[@]}"; do
        if [[ $key == [0-9]* ]]; then key="statuscolors[$key]"; fi
        case ${!key-} in
            red) value=$RED ;; yellow) value=$YELLOW ;; green) value=$GREEN ;; dim) value=$DIM ;; *) value= ;;
        esac
        printf -v "$key" '%s' "$value"
    done
    os_full=$osline; os_painted=$osline
    if [[ -n $OS_SUPPORT_TEXT ]]; then
        os_full+="  $OS_SUPPORT_TEXT"; os_painted+="  $OS_SUPPORT_LEVEL$OS_SUPPORT_TEXT$RESET"
    fi
    return 0
}

if [[ $run_mode == --login || $run_mode == --cached ]]; then
    if ! restore_snapshot; then
        printf 'Linux MOTD: snapshot pending or unavailable\n'
        exit 1
    fi
    printf -v current '%(%s)T' -1
    age=$((current-now))
    if (( age > 150 )); then
        alerts+=("System information cache is $((age/60)) min $((age%60)) sec old")
    elif (( age < 0 )); then
        alerts+=("System information cache timestamp is in the future")
    fi
    render_layout "$cols"
    exit $?
fi

os=$(awk -F= '$1=="PRETTY_NAME" {v=substr($0,index($0,"=")+1); gsub(/^"|"$/,"",v); print v; exit}' /etc/os-release 2>/dev/null)
[[ -n $os ]] || os=Linux
read -r l1 l5 l15 _ < /proc/loadavg
cores=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo '?')
model=$(awk -F: '/^model name[[:space:]]*:/ {m=$2; exit} /^Hardware[[:space:]]*:/ {h=$2} END {v=(m?m:h); sub(/^[[:space:]]+/,"",v); print v}' /proc/cpuinfo 2>/dev/null)
if [[ -z $model ]]; then model=$(uname -m); fi
version=$(cat "$BASE/VERSION" 2>/dev/null || echo unknown)
title="Linux MOTD v$(clean "$version")  $(clean "$(hostname)")"
url=https://github.com/Maxima-Pridex/linux-motd
cpu_topology "$cores"
if (( SHOW_CPU_MODEL )); then
    prefix=; (( CPU_SOCKETS > 1 )) && prefix="${CPU_SOCKETS}x "
    cpu="CPU: $prefix$(clean "$model") ($CPU_TOPOLOGY)"
else cpu="CPU: $CPU_TOPOLOGY"; fi
osline="OS: $(clean "$os")"; kernel="Kernel: $(uname -r)"; uptime="Uptime: Unknown"; clock=; load="Load: $l1 / $l5 / $l15"
os_full=$osline; os_painted=$osline
if support_end=$(os_support_date /etc/os-release /usr/share/distro-info "$BASE/data/lifecycle.ini") &&
    os_support_label "$support_end" "$(date +%F)"; then
    case $OS_SUPPORT_LEVEL in red) support_color=$RED;; yellow) support_color=$YELLOW;; *) support_color=$GREEN;; esac
    os_full+="  $OS_SUPPORT_TEXT"; os_painted+="  $support_color$OS_SUPPORT_TEXT$RESET"
fi
mt=0; ma=0; st=0; sf=0; mem_denied=0
if raw=$(motd_capture awk '/^MemTotal:/ {mt=$2} /^MemAvailable:/ {ma=$2} /^SwapTotal:/ {st=$2} /^SwapFree:/ {sf=$2} END {print mt+0,ma+0,st+0,sf+0}' /proc/meminfo); then
    read -r mt ma st sf <<< "$raw"
elif (( $? == 2 )); then mem_denied=1; fi
warns=()
if (( mem_denied )); then status_row RAM 'Permission denied' "$YELLOW"
elif (( mt > 0 )); then p=$(((mt-ma)*100/mt)); usage_line RAM "$(((mt-ma)*1024))" "$((mt*1024))" "$((ma*1024))" "$p"; (( p >= WARN_PERCENT )) && warns+=("RAM|$p|usage"); fi
# Split active zram swap devices from other swap, not from RAM usage.
zt=0; zu=0; orig=0; physical=0; zstats=0; algorithms=()
swap_denied=$mem_denied; zram_ram_denied=0; zram_alg_denied=0
if (( SHOW_ZRAM && st > 0 )); then
    if swaps=$(motd_capture cat /proc/swaps); then
    while read -r dev typ total used priority; do
        [[ $dev =~ ^/dev/zram[0-9]+$ && $total =~ ^[0-9]+$ && $used =~ ^[0-9]+$ ]] || continue
        zt=$((zt+total)); zu=$((zu+used)); sys=/sys/block/${dev##*/}
        if raw=$(motd_capture cat "$sys/mm_stat"); then
            read -r o c m _ <<< "$raw"
            if [[ $o =~ ^[0-9]+$ && $m =~ ^[0-9]+$ ]]; then orig=$((orig+o)); physical=$((physical+m)); else zstats=1; fi
        else
            (( $? != 2 )) || zram_ram_denied=1
            zstats=1
        fi
        if alg=$(motd_capture cat "$sys/comp_algorithm"); then
            if [[ $alg =~ \[([a-zA-Z0-9_-]+)\] ]]; then algorithms+=("${BASH_REMATCH[1]}"); fi
        elif (( $? == 2 )); then zram_alg_denied=1; fi
    done <<< "$swaps"
    elif (( $? == 2 )); then swap_denied=1; fi
fi
# /proc/meminfo and /proc/swaps can change between reads. Avoid inconsistent subtraction.
if (( zt > st || zu > st-sf || zt-zu > sf || zu > zt )); then zt=0; zu=0; fi
if (( zt > 0 )); then
    p=$((zu*100/zt)); detail_parts=()
    if (( zram_alg_denied )); then detail_parts+=("Algorithm: Denied")
    elif (( ${#algorithms[@]} )); then detail_parts+=("$(printf '%s\n' "${algorithms[@]}" | sort -u | paste -sd/ -)"); fi
    if (( zram_ram_denied )); then detail_parts+=("RAM: Denied")
    elif (( ! zstats && physical > 0 )); then
        if (( zu > 0 )); then
            ratio=$(awk -v a="$orig" -v b="$physical" 'BEGIN{printf "%.1f",a/b}')
            detail_parts+=("Ratio: $ratio")
        fi
        detail_parts+=("RAM: $(human "$physical")")
    fi
    detail=; for part in "${detail_parts[@]}"; do detail+="${detail:+, }$part"; done
    [[ -z $detail ]] || detail="($detail)"
    usage_line ZRAM "$((zu*1024))" "$((zt*1024))" "$(((zt-zu)*1024))" "$p" '' "$detail"
    (( p >= 90 )) && warns+=("ZRAM|$p|usage")
    # Keep combined pressure visible even if neither tier alone is critical.
    if (( st > zt && mt > 0 && ma*10 < mt && sf*10 <= st )); then
        warns+=("Total swap|$(((st-sf)*100/st))|usage")
    fi
fi
if (( swap_denied )); then status_row Swap 'Permission denied' "$YELLOW"
elif (( st-zt > 0 )); then
    dt=$((st-zt)); du=$((st-sf-zu)); p=$((du*100/dt)); name=Swap
    usage_line "$name" "$((du*1024))" "$((dt*1024))" "$(((dt-du)*1024))" "$p"; (( p >= WARN_PERCENT )) && warns+=("$name|$p|usage")
elif (( st == 0 )); then status_row Swap 'Not configured' "$DIM"; fi
memory_count=${#labels[@]}
now=$(date +%s); shown=0
if read_mounts; then :
elif (( $? == 2 )); then status_row Filesystems 'Permission denied' "$YELLOW"; shown=1
fi
mount_parents
bind_rows=()
for mode_order in local remote; do
for i in "${!M_TARGET[@]}"; do
    [[ ${M_MODE[i]} == "$mode_order" ]] || continue
    [[ ! ${M_PARENT[i]+set} ]] || continue
    bind_rows[${#labels[@]}]=$i
    target=${M_TARGET[i]}; type=${M_TYPE[i]}; mode=${M_MODE[i]}; note=; p=0; inode=-1
    display_type=$type
    case $type in davfs|davfs2|fuse.davfs*) display_type=WebDAV;; cifs|smb3|smbfs) display_type=CIFS;; nfs|nfs4) display_type=${type^^};; esac
    label="$target ($display_type)"
    if [[ $mode == remote ]]; then
        (( SHOW_NETWORK_FS )) || continue
        key=$(mount_key "$target"); sig=$(mount_sig "$target" "${M_SOURCE[i]}" "$type" "${M_ID[i]}")
        if read_cache "$CACHE_ROOT/cache/$key" "$sig"; then :
        elif (( $? == 2 )); then
            status_row "$label" "Permission denied" "$YELLOW"; shown=1; continue
        else
            status_row "$label" "Pending collection" "$YELLOW"; shown=1; continue
        fi
        if (( C_OK == 0 )); then
            if [[ $C_STATUS == collecting ]] && (( now-C_ATTEMPT <= 25 )); then
                status_row "$label" "Pending collection" "$YELLOW"
            else
                status_row "$label" "Unavailable" "$RED"
            fi
            shown=1; continue
        fi
        age=$((now-C_OK)); (( age < 0 )) && age=0
        if [[ $C_STATUS == error ]] || { [[ $C_STATUS == collecting ]] && (( now-C_ATTEMPT > 25 )); } || (( age > NETWORK_INTERVAL*2+30 )); then note=" [stale: $((age/60)) min]"; else note=; fi
        total=$C_TOTAL; used=$C_USED; avail=$C_AVAIL; p=$C_PCT; inode=$C_INODE
    else
        if stats=$(fs_stats "$target"); then :
        elif (( $? == 2 )); then status_row "$label" "Permission denied" "$YELLOW"; shown=1; continue
        else status_row "$label" "Unavailable" "$RED"; shown=1; continue; fi
        read -r total used avail p inode <<< "$stats"
    fi
    usage_line "$label" "$used" "$total" "$avail" "$p" "$note"; shown=1
    if (( p >= WARN_PERCENT )); then warns+=("$(clean "$target")|$p|usage$([[ $mode == remote ]] && printf ' (cached)')"); fi
    if (( inode >= WARN_PERCENT )); then warns+=("$(clean "$target")|$inode|inode usage$([[ $mode == remote ]] && printf ' (cached)')"); fi
done
done
have_ip=0
if (( SHOW_IP )) && command -v ip >/dev/null 2>&1; then
    have_ip=1
    addresses=$(ip -o addr show scope global 2>/dev/null | awk '$2 !~ /^(docker[0-9]*|veth.*|br-[0-9a-f]+|cni[0-9]*|virbr[0-9]*)$/ {print $2, $4}')
fi
lifecycle_today=$(date +%F)
reboot=Unknown; kept_back=N/A; newer_kernel=N/A; kernel_state=Unknown
if (( SHOW_UPDATES )); then
    collected=0; available=Unknown; security=Unknown; checked=Unknown; updated=Unknown; check_source=Unknown
    cache_denied=0
    if raw=$(motd_capture cat -- "$CACHE_ROOT/updates.cache"); then
        IFS=$'\t' read -r collected available security checked updated reboot kept_back newer_kernel kernel_state check_source <<< "$raw" || :
        for k in collected available security checked updated kept_back; do [[ ${!k} =~ ^([0-9]{1,12}|Unknown|N/A)$ ]] || printf -v "$k" Unknown; done
    elif (( $? == 2 )); then
        cache_denied=1; available=Denied; security=Denied; checked=Denied; updated=Denied
    fi
    fmt_date() { if [[ $1 =~ ^[0-9]+$ && $1 != 0 ]]; then date -d "@$1" '+%Y-%m-%d %H:%M' 2>/dev/null || echo Unknown; else printf '%s' "$1"; fi; }
    count_color() { case $1 in 0) printf '%s' "$GREEN";; Unknown|N/A) printf '%s' "$DIM";; Denied) printf '%s' "$YELLOW";; *) printf '%s' "$2";; esac; }
    ac=$(count_color "$available" "$YELLOW"); sc=$(count_color "$security" "$RED")
    check_display=$(fmt_date "$checked")
    if [[ $check_source == estimate && $checked =~ ^[1-9][0-9]{0,11}$ ]]; then check_display="~$check_display"; fi
    last_update=$(fmt_date "$updated")
    schedule=$(motd_update_schedule)
fi
alerts=()
if (( SHOW_UPDATES )); then
    if [[ $kept_back =~ ^[0-9]{1,12}$ ]] && (( 10#$kept_back > 0 )); then
        alerts+=("$kept_back updates held back by unattended-upgrades")
    elif [[ $kept_back == Unknown ]] && grep -Eq '^ID="?ubuntu"?$' /etc/os-release; then
        alerts+=('Unattended-upgrades held-back status unknown')
    fi
fi
if (( SHOW_REBOOT_REQUIRED )); then
    scheduled_reboot=$(motd_scheduled_reboot) || scheduled_reboot=
    if [[ -n $scheduled_reboot ]]; then alerts+=("System reboot scheduled for $scheduled_reboot"); fi
    if [[ $newer_kernel =~ ^[0-9][a-zA-Z0-9._+-]{0,126}$ && $newer_kernel != "$(uname -r)" ]]; then
        case $kernel_state in
            pending) [[ -n $scheduled_reboot ]] || alerts+=("System reboot required with new kernel: $newer_kernel");;
            not-running) alerts+=("Newer kernel not running after reboot: $newer_kernel");;
            *) [[ -n $scheduled_reboot ]] || alerts+=("Newer kernel installed but not running: $newer_kernel");;
        esac
    elif [[ -z $scheduled_reboot ]] && { [[ -e /run/reboot-required ]] || [[ $reboot == Yes ]]; }; then
        if [[ $newer_kernel == N/A && $kernel_state == none ]]; then
            alerts+=('System reboot required without a new kernel')
        else
            alerts+=('System reboot required')
        fi
    fi
fi
failed=()
if (( SHOW_FAILED_SERVICES )) && command -v systemctl >/dev/null; then
    if raw=$(motd_capture timeout -k 1s 1s systemctl --no-pager --no-legend --plain --type=service --state=failed list-units); then
        while read -r unit _; do [[ $unit == *.service ]] && failed+=("$(clean "$unit")"); done <<< "$raw"
    elif (( $? == 2 )); then alerts+=('Failed services: Permission denied')
    fi
fi
system_alerts=(); eol_alerts=()
if [[ -n ${support_end:-} ]]; then
    mapfile -t system_alerts < <(os_lifecycle_warning "$(clean "$os")" "$support_end" "$lifecycle_today")
else
    system_alerts=("yellow|$(clean "$os") support: EOL unknown")
fi
collect_pressure_alerts
mapfile -t eol_alerts < <(software_cache_read "$CACHE_ROOT/software.cache" "$now")

if (( ${#failed[@]} )); then
    mapfile -t failed < <(printf '%s\n' "${failed[@]}" | sort -f)
fi
if (( ${#eol_alerts[@]} )); then
    mapfile -t eol_alerts < <(printf '%s\n' "${eol_alerts[@]}" | sort -f -t '|' -k2)
fi
if [[ $run_mode == --refresh ]]; then
    save_snapshot
else
    render_layout "$cols"
fi
