#!/usr/bin/env bash
# Shared helpers. Source only from a trusted installation directory.
CACHE_ROOT=/run/linux-motd
NETWORK_INTERVAL=300
WARN_PERCENT=80
CRIT_PERCENT=90
BAR_WIDTH=20
SHOW_BARS=0
SHOW_NETWORK_FS=1
SHOW_IP=1
SHOW_CPU_MODEL=1
SHOW_SYSTEM_TIME=1
SHOW_UPDATES=1
SHOW_FAILED_SERVICES=1
SHOW_REBOOT_REQUIRED=1
SHOW_PROJECT_URL=1
SHOW_ZRAM=1
UPDATE_CHECK_INTERVAL=3600

load_config() {
    local file=$1 key val
    [[ -r $file ]] || return 0
    while IFS='=' read -r key val; do
        case $key in
            NETWORK_INTERVAL|UPDATE_CHECK_INTERVAL) [[ $val =~ ^[0-9]{1,5}$ ]] && (( 10#$val >= 30 && 10#$val <= 86400 )) && printf -v "$key" '%d' "$((10#$val))";;
            WARN_PERCENT|CRIT_PERCENT) [[ $val =~ ^[0-9]{1,3}$ ]] && (( 10#$val <= 100 )) && printf -v "$key" '%d' "$((10#$val))";;
            BAR_WIDTH) [[ $val =~ ^[0-9]{1,2}$ ]] && (( 10#$val >= 5 && 10#$val <= 40 )) && BAR_WIDTH=$((10#$val));;
            SHOW_BARS|SHOW_NETWORK_FS|SHOW_IP|SHOW_CPU_MODEL|SHOW_SYSTEM_TIME|SHOW_UPDATES|SHOW_FAILED_SERVICES|SHOW_REBOOT_REQUIRED|SHOW_PROJECT_URL|SHOW_ZRAM) [[ $val == 0 || $val == 1 ]] && printf -v "$key" '%s' "$val";;
        esac
    done < "$file"
    if (( WARN_PERCENT >= CRIT_PERCENT )); then WARN_PERCENT=80; CRIT_PERCENT=90; fi
    return 0
}

# Read only literal os-release values; never execute the file.
os_release_value() {
    awk -v key="$2" 'index($0,key "=")==1 {
        v=substr($0,length(key)+2); sub(/\r$/,"",v)
        if (v ~ /^".*"$/ || v ~ /^\047.*\047$/) v=substr(v,2,length(v)-2)
        value=v
    } END {if (value!="") print value}' "$1" 2>/dev/null
}
os_support_valid_date() {
    [[ $1 =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] &&
        [[ $(date -u -d "$1" +%F 2>/dev/null) == "$1" ]]
}
# Use the distribution's own standard-support data first. Never infer a
# derivative's support dates from ID_LIKE or UBUNTU_CODENAME.
os_support_date() {
    local release=$1 data_dir=$2 ini=$3 id version series value file
    [[ -f $release && -r $release ]] || return 1
    id=$(os_release_value "$release" ID)
    version=$(os_release_value "$release" VERSION_ID)
    series=$(os_release_value "$release" VERSION_CODENAME)
    case $id in
        ubuntu|debian)
            file="$data_dir/$id.csv"
            if [[ -n $series && -f $file && -r $file ]]; then
                value=$(awk -F, -v wanted="$series" '
                    NR==1 {for(i=1;i<=NF;i++){sub(/\r$/,"",$i);if($i=="series") s=i;if($i=="eol") e=i} next}
                    s && e && $s==wanted {v=$e;sub(/\r$/,"",v);print v;exit}
                ' "$file" 2>/dev/null)
                if os_support_valid_date "$value"; then printf '%s\n' "$value"; return 0; fi
            fi
            ;;
    esac
    value=$(os_release_value "$release" SUPPORT_END)
    if os_support_valid_date "$value"; then printf '%s\n' "$value"; return 0; fi
    [[ $id =~ ^[a-zA-Z0-9._-]+$ && $version =~ ^[a-zA-Z0-9._+-]+$ && -f $ini && -r $ini ]] || return 1
    lifecycle_date "$ini" "$id" "$version" os || return 1
}

# Calendar dates, not hours: support includes the entire stated final day.
os_support_label() {
    local end=$1 today=$2 start_epoch end_epoch remaining
    OS_SUPPORT_TEXT=; OS_SUPPORT_LEVEL=
    os_support_valid_date "$end" && os_support_valid_date "$today" || return 1
    start_epoch=$(date -u -d "$today" +%s) || return 1
    end_epoch=$(date -u -d "$end" +%s) || return 1
    remaining=$(((end_epoch-start_epoch)/86400))
    OS_SUPPORT_TEXT="EOL: $end"
    if (( remaining <= 30 )); then OS_SUPPORT_LEVEL=red
    elif (( remaining <= 180 )); then OS_SUPPORT_LEVEL=yellow
    else OS_SUPPORT_LEVEL=green; fi
}

# Local installed-package inventory only. No repository or network queries.
inventory_query() {
    local output rc
    if output=$(LC_ALL=C timeout -k 1s 10s "$@" 2>&1); then
        printf '%s' "$output"
    else
        rc=$?
        (( rc != 124 )) || return 124
        if motd_permission_error "$output"; then return 2; fi
        return 1
    fi
}

lifecycle_inventory() {
    if command -v dpkg-query >/dev/null; then
        local raw
        raw=$(inventory_query dpkg-query -W -f='${db:Status-Status}\t${binary:Package}\t${Version}\n') || return $?
        printf '%s\n' "$raw" | awk -F '\t' '$1=="installed" {print $2 "\t" $3}'
    elif command -v rpm >/dev/null; then
        inventory_query rpm -qa --qf '%{NAME}\t%{VERSION}\n'
    else
        return 1
    fi
}

# Map server/runtime package names to upstream branches; never count libraries,
# development packages or standalone database clients as installed servers.
lifecycle_branches() {
    local file=${1:-${INI:-$(dirname -- "${BASH_SOURCE[0]}")/data/lifecycle.ini}}
    awk -F '\t' '
        {p=tolower($1); sub(/:.*/,"",p); v=$2; sub(/^[0-9]+:/,"",v)
         if(v !~ /^[0-9]+\.[0-9]+/) next
         product=""
         if(p ~ /^(php([0-9]+\.[0-9]+)?(-cli|-fpm)?|libapache2-mod-php([0-9]+\.[0-9]+)?|php[0-9]+-php(-cli|-fpm)?)$/) product="PHP"
         else if(p ~ /^(percona-server-server(-core)?(-[0-9.]+)?|percona-server-mysql-server)$/) product="Percona Server"
         else if(p ~ /^(mariadb-server(-[0-9.]+)?|mariadb-server-core(-[0-9.]+)?)$/) product="MariaDB"
         else if(p ~ /^(mysql-server(-[0-9.]+)?|mysql-community-server|mysql-server-core(-[0-9.]+)?)$/) product="MySQL"
         else if(p ~ /^(postgresql-[0-9]+(\.[0-9]+)?|postgresql([0-9]+)?-server)$/) product="PostgreSQL"
         else if(p ~ /^firebird([0-9]+\.[0-9]+)?(-server|-super|-classic)?$/) product="Firebird"
         else if(p ~ /^(redis-server|redis)$/) product="Redis"
         else if(p=="memcached") product="Memcached"
         else if(p ~ /^nodejs([0-9]+|-([0-9]+))?$/) product="Node.js"
         if(product!="") {
             match(v,/^[0-9]+([.][0-9]+)+/)
             print product "\t" substr(v,1,RLENGTH)
         }
        }' | lifecycle_lookup "$file" inventory | LC_ALL=C sort -u
}

# Read INI as data. Resolve a single date or group an entire inventory in one pass.
lifecycle_lookup() {
    local file=$1 mode=$2
    [[ -r $file && -f $file ]] || return 1
    awk -F '\t' -v mode="$mode" -v section="${3:-}" -v version="${4:-}" '
        function trim(v){sub(/^[[:space:]]+/,"",v);sub(/[[:space:]]+$/,"",v);return v}
        function resolve(sec,v,   k,b) {
            k=sec SUBSEP v
            if (k in data) return v
            b=v
            do {
                k=sec SUBSEP b ".*"
                if (k in data) return b ".*"
            } while (sub(/[.][^.]*$/, "", b))
            return ""
        }
        FILENAME==ARGV[1] {
            line=trim($0)
            if(line=="" || line ~ /^[#;]/) next
            if(line ~ /^\[.*\]$/){current=trim(substr(line,2,length(line)-2));next}
            pos=index(line,"=")
            if(!pos) next
            key=trim(substr(line,1,pos-1))
            val=substr(line,pos+1)
            sub(/[[:space:]]+[#;].*$/,"",val)
            data[current,key]=trim(val)
            next
        }
        mode=="inventory" {
            product=$1; v=$2
            split("software estimate review",types," ")
            matchkey=""
            for (i=1;i<=3;i++) {
                sec=types[i] ":" product
                matchkey=resolve(sec,v)
                if (matchkey!="") break
            }
            if (matchkey!="") {
                branch=matchkey
                sub(/[.]\*$/, "",branch)
                # Do not re-resolve a wildcard as an exact override.
                if (resolve(sec,branch) != matchkey) branch=v
            } else {
                n=split(v,parts,".")
                depth=data["branch-depth",product "." parts[1]]
                if(depth=="") depth=data["branch-depth",product]
                if(depth !~ /^[1-9]$/) depth=2
                branch=parts[1]
                for(i=2;i<=depth && i<=n;i++) branch=branch "." parts[i]
                # Keep an unmatched patch distinct from an exact parent.
                for(i=1;i<=3;i++) if(resolve(types[i] ":" product,branch)!="") branch=v
            }
            print product "\t" branch
        }
        END {
            if(mode=="date") {
                k=resolve(section,version)
                if(k!="") print data[section,k]
            }
        }' "$file" -
}

lifecycle_date() {
    local ini=$1 product=$2 branch=$3 value
    value=$(lifecycle_lookup "$ini" date "${4:-software}:$product" "$branch" </dev/null) || return 1
    [[ -n $value ]] || return 1
    os_support_valid_date "$value" || return 2
    printf '%s\n' "$value"
}

# Estimates can warn, but cannot establish expiry.
software_eol_alert() {
    local ini=$1 product=$2 branch=$3 title=$4 today=$5 end hint
    if end=$(lifecycle_date "$ini" "$product" "$branch"); then
        lifecycle_warning "$title" "$end" "$today"
    elif [[ $? == 2 ]]; then
        printf 'yellow|%s: EOL unknown (invalid date)\n' "$title"
    elif hint=$(lifecycle_date "$ini" "$product" "$branch" estimate); then
        local cutoff
        cutoff=$(date -u -d "$today +180 days" +%F) || return 1
        [[ $hint > $cutoff ]] && return 0
        printf 'yellow|%s: EOL unknown (estimate: %s)\n' "$title" "${hint%-*}"
    elif hint=$(lifecycle_date "$ini" "$product" "$branch" review); then
        [[ $today < $hint ]] && return 0
        printf 'yellow|%s: EOL unknown (review due)\n' "$title"
    else
        printf 'yellow|%s: EOL unknown\n' "$title"
    fi
}

# The date is inclusive; the next calendar day is the first expired day.
lifecycle_warning() {
    local label=$1 end=$2 today=$3 a b days unit=days horizon=${4:-180} critical=${5:-30} color=yellow
    os_support_valid_date "$end" && os_support_valid_date "$today" || return 0
    a=$(date -u -d "$today" +%s) || return 0
    b=$(date -u -d "$end" +%s) || return 0
    days=$(((b-a)/86400))
    (( days == 1 || days == -1 )) && unit=day
    (( days <= critical )) && color=red
    if [[ ${6:-} == dim ]]; then color=dim; fi
    if (( days < 0 )); then
        printf '%s|%s ended %s (%d %s ago)\n' "$color" "$label" "$end" "$((-days))" "$unit"
    elif (( days == 0 )); then
        printf '%s|%s ends today (%s)\n' "$color" "$label" "$end"
    elif [[ $color == dim ]] || (( days <= horizon )); then
        printf '%s|%s ends %s (%d %s left)\n' "$color" "$label" "$end" "$days" "$unit"
    fi
    return 0
}

os_lifecycle_warning() { lifecycle_warning "$1 support" "$2" "$3" 30 -1; }

lifecycle_alerts() {
    local ini=$1 today=$2 os_end=$3 os_name=$4 product branch end inventory
    [[ -z $os_end ]] || os_lifecycle_warning "$os_name" "$os_end" "$today"
    if (( $# >= 5 )); then inventory=$5
    elif inventory=$(lifecycle_inventory); then :
    elif (( $? == 2 )); then printf 'yellow|Software lifecycle: Permission denied\n'; return 0
    else return 0; fi
    while IFS=$'\t' read -r product branch; do
        [[ -n $product && -n $branch ]] || continue
        software_eol_alert "$ini" "$product" "$branch" "$product $branch upstream support" "$today"
    done < <(printf '%s\n' "$inventory" | lifecycle_branches "$ini")
}

# Report guest vCPUs rather than claiming physical guest topology. On bare metal
# count distinct online (socket, core) pairs, not sockets * cores per socket.
# Missing, inconsistent or inaccessible topology is not guessed.
cpu_topology() {
    local count=$1 virt= data= sockets= cores= threads= extra=
    CPU_SOCKETS=1
    CPU_TOPOLOGY="$count logical CPUs"
    [[ $count =~ ^[1-9][0-9]*$ ]] || { CPU_TOPOLOGY='Unknown'; return 0; }
    command -v systemd-detect-virt >/dev/null 2>&1 || return 0
    if systemd-detect-virt --container --quiet 2>/dev/null; then return 0; fi
    if systemd-detect-virt --vm --quiet 2>/dev/null; then
        CPU_TOPOLOGY="$count vCPU"; return 0
    fi
    virt=$(systemd-detect-virt 2>/dev/null) || :
    [[ $virt == none ]] || return 0
    command -v lscpu >/dev/null 2>&1 || return 0
    data=$(LC_ALL=C lscpu -b -p=CPU,SOCKET,CORE 2>/dev/null) || return 0
    read -r sockets cores threads extra < <(awk -F, '
        /^#/ || /^[[:space:]]*$/ {next}
        NF != 3 || $1 !~ /^[0-9]+$/ || $2 !~ /^[0-9]+$/ || $3 !~ /^[0-9]+$/ {bad=1; next}
        seen[$1]++ {bad=1; next}
        {s[$2]=1; c[$2 SUBSEP $3]=1; t++}
        END {if (!bad && t) {for (i in s) ns++; for (i in c) nc++; print ns,nc,t}}
    ' <<< "$data") || return 0
    [[ $sockets =~ ^[1-9][0-9]*$ && $cores =~ ^[1-9][0-9]*$ && $threads == "$count" && -z $extra ]] || return 0
    (( sockets <= cores && cores <= threads )) || return 0
    CPU_SOCKETS=$sockets
    CPU_TOPOLOGY="${cores}C / ${threads}T"
}

# Zero-based start of the common second column. Only consider labels that fit
# together with the required right-hand content; longer labels wrap individually.
layout_column() {
    local width=$1 right=$2 field n best=0
    shift 2
    for field in "$@"; do
        n=$((${#field}+2))
        if (( n <= width-right && n > best )); then best=$n; fi
    done
    if (( best < 11 )); then best=$((width/2)); fi
    printf '%s' "$best"
}

# /proc mountinfo is kernel data: reading it never stats mounted filesystems.
# Parse before any stat; even local mounts below a remote/autofs mount are deferred.
read_mounts() {
    local file=${1:-/proc/self/mountinfo} line i j n target source type mode ancestor raw
    local -a f=() all_target=() all_source=() all_type=() all_id=() all_mode=() all_opts=()
    M_TARGET=(); M_SOURCE=(); M_TYPE=(); M_ID=(); M_MODE=(); M_OPTS=()
    raw=$(motd_capture cat -- "$file") || return $?
    while IFS= read -r line; do
        IFS=' ' read -r -a f <<< "$line"
        n=${#f[@]}; (( n >= 10 )) || continue
        for ((i=6;i<n;i++)); do [[ ${f[i]} == - ]] && break; done
        (( i+3 < n )) || continue
        printf -v target '%b' "${f[4]}"
        printf -v source '%b' "${f[i+2]}"
        type=${f[i+1]}
        case $type in
            autofs|fuse.gvfsd-fuse|fuse.portal) mode=block;;
            fuse) if [[ $target == /tmp/FreeRDP.* ]]; then mode=block; else mode=remote; fi;;
            nfs|nfs4|cifs|smb3|smbfs|davfs|davfs2|fuse.davfs*|fuse.sshfs|sshfs|9p|ceph|glusterfs|fuse.glusterfs|lustre|afs|fuse.rclone|fuse.s3fs|fuse.gcsfuse|virtiofs) mode=remote;;
            ext2|ext3|ext4|xfs|btrfs|zfs|f2fs|jfs|reiserfs|vfat|msdos|exfat|ntfs|ntfs3|udf|iso9660|fuseblk|bcachefs) mode=local;;
            fuse.*) mode=remote;;
            *) mode=skip;;
        esac
        # All entries stay available for ancestor checks, even hidden entries.
        all_target+=("$target"); all_source+=("$source"); all_type+=("$type")
        all_id+=("${f[0]}:${f[2]}:${f[3]}"); all_mode+=("$mode"); all_opts+=("${f[5]},${f[i+3]}")
    done <<< "$raw"
    for i in "${!all_target[@]}"; do
        target=${all_target[i]}; source=${all_source[i]}; type=${all_type[i]}; mode=${all_mode[i]}
        [[ $mode == local || $mode == remote ]] || continue
        case $target in /snap|/snap/*|/var/lib/snapd/snap/*|/var/lib/docker/*|/var/lib/containers/storage/*|/run/docker/*|/run/containerd/*|/var/lib/kubelet/pods/*) continue;; esac
        case $source in /dev/loop*|/dev/ram*) continue;; esac
        # Do not dereference a covered mountpoint or trigger an automount.
        for j in "${!all_target[@]}"; do
            (( i == j )) && continue
            ancestor=${all_target[j]}
            if [[ $target == "$ancestor" ]]; then
                # The last mountinfo entry for a stacked target wins.
                if (( j > i )); then mode=skip; break; fi
                [[ ${all_mode[j]} == remote || ${all_mode[j]} == block ]] && mode=remote
            elif [[ $ancestor == / || $target == "$ancestor/"* ]]; then
                if [[ ${all_mode[j]} == block ]]; then mode=skip; break; fi
                if [[ ${all_mode[j]} == remote ]]; then mode=remote; fi
            fi
        done
        [[ $mode == skip ]] && continue
        # Control characters in mount names are escaped at display time.
        M_TARGET+=("$target"); M_SOURCE+=("$source"); M_TYPE+=("$type"); M_ID+=("${all_id[i]}"); M_MODE+=("$mode"); M_OPTS+=("${all_opts[i]}")
    done
}

mount_key() { local hash; hash=$(printf '%s' "$1" | sha256sum); printf '%s' "${hash%% *}"; }
mount_sig() { local hash; hash=$(printf '%s\0' "$1" "$2" "$3" "$4" | sha256sum); printf '%s' "${hash%% *}"; }

# Return 2 only for explicit permission errors; other failures return 1.
motd_permission_error() {
    case ${1,,} in
        *'permission denied'*|*'operation not permitted'*|*'access denied'*|*'accessdenied'*|*'access is denied'*) return 0;;
        *) return 1;;
    esac
}

motd_capture() {
    local output
    if output=$(LC_ALL=C "$@" 2>&1); then printf '%s' "$output"; return 0; fi
    if motd_permission_error "$output"; then return 2; fi
    return 1
}

# stat -f touches only the explicit path. Percent matches df's available-block basis.
fs_stats() {
    local raw bs blocks free avail inodes ifree total used available pct ipct denom
    raw=$(motd_capture stat -f -c '%S %b %f %a %c %d' -- "$1") || return $?
    read -r bs blocks free avail inodes ifree <<< "$raw"
    local v; for v in "$bs" "$blocks" "$free" "$avail"; do [[ $v =~ ^[0-9]+$ ]] || return 1; done
    (( bs > 0 && blocks >= free && free >= avail )) || return 1
    total=$((bs*blocks)); used=$((bs*(blocks-free))); available=$((bs*avail))
    (( total >= 0 && used >= 0 && available >= 0 )) || return 1
    denom=$((used+available)); pct=0; ipct=-1
    if (( denom > 0 )); then pct=$(( (used*100 + denom-1)/denom )); fi
    if [[ $inodes =~ ^[0-9]{1,18}$ && $ifree =~ ^[0-9]{1,18}$ ]] && (( inodes > 0 && inodes >= ifree )); then ipct=$(( ((inodes-ifree)*100+inodes-1)/inodes )); fi
    printf '%s %s %s %s %s\n' "$total" "$used" "$available" "$pct" "$ipct"
}

# Cache is data, never sourced. A cache entry is scoped to a mount identity.
read_cache() {
    local file=$1 expected=$2 extra raw
    C_SIG= C_OK=0 C_ATTEMPT=0 C_STATUS= C_TOTAL=0 C_USED=0 C_AVAIL=0 C_PCT=0 C_INODE=-1
    raw=$(motd_capture cat -- "$file") || return $?
    read -r C_SIG C_OK C_ATTEMPT C_STATUS C_TOTAL C_USED C_AVAIL C_PCT C_INODE extra <<< "$raw" || return 1
    [[ $C_SIG == "$expected" && -z $extra && $C_STATUS =~ ^(ok|error|collecting)$ ]] || return 1
    local v; for v in "$C_OK" "$C_ATTEMPT" "$C_TOTAL" "$C_USED" "$C_AVAIL" "$C_PCT"; do [[ $v =~ ^(0|[1-9][0-9]{0,18})$ ]] || return 1; done
    [[ $C_INODE =~ ^(-1|0|[1-9][0-9]{0,2})$ ]] || return 1
    (( C_PCT <= 100 && C_INODE <= 100 )) || return 1
}

# Strict validation for the interactive configuration editor. Older files may omit new keys.
validate_config() {
    local line key val warn=80 crit=90 n=0
    local -A seen=()
    while IFS= read -r line || [[ -n $line ]]; do
        ((n+=1)); [[ $line =~ ^[[:space:]]*(#.*)?$ ]] && continue
        key=${line%%=*}; val=${line#*=}
        if [[ $line != *=* || ! $key =~ ^[A-Z_]+$ || ${seen[$key]+x} ]]; then echo "Invalid or duplicate setting at line $n" >&2; return 1; fi
        seen[$key]=1
        case $key in
            NETWORK_INTERVAL|UPDATE_CHECK_INTERVAL) [[ $val =~ ^[0-9]{1,5}$ ]] && ((10#$val>=30 && 10#$val<=86400)) || return 1;;
            WARN_PERCENT|CRIT_PERCENT) [[ $val =~ ^[0-9]{1,3}$ ]] && ((10#$val<=100)) || return 1; if [[ $key == WARN_PERCENT ]]; then warn=$((10#$val)); else crit=$((10#$val)); fi;;
            BAR_WIDTH) [[ $val =~ ^[0-9]{1,2}$ ]] && ((10#$val>=5 && 10#$val<=40)) || return 1;;
            SHOW_BARS|SHOW_NETWORK_FS|SHOW_IP|SHOW_CPU_MODEL|SHOW_SYSTEM_TIME|SHOW_UPDATES|SHOW_FAILED_SERVICES|SHOW_REBOOT_REQUIRED|SHOW_PROJECT_URL|SHOW_ZRAM) [[ $val == 0 || $val == 1 ]] || return 1;;
            # Accepted only for validation of old configurations during upgrade.
            SHOW_COLORS) [[ ${2:-} == upgrade && ( $val == 0 || $val == 1 ) ]] || return 1;;
            ADMIN_GROUPS) [[ $val =~ ^[a-zA-Z0-9_.\ -]+$ ]] || return 1;;
            *) echo "Unknown setting: $key" >&2; return 1;;
        esac
    done < "$1"
    ((warn<crit)) || { echo 'WARN_PERCENT must be less than CRIT_PERCENT.' >&2; return 1; }
}

# Count unattended-upgrades kept-back packages, excluding explicit APT holds.
# Only the background collector calls this helper; never query APT at login.
unattended_kept_back() {
    local file=$1 raw holds
    if [[ ! -e $file && ! -L $file ]]; then printf '0\n'; return; fi
    if [[ ! -f $file || ! -r $file ]] || ! raw=$(cat -- "$file"); then printf 'Unknown\n'; return; fi
    if [[ -z ${raw//[[:space:]]/} ]]; then printf '0\n'; return; fi
    if ! holds=$(timeout -k 1s 5s apt-mark showhold 2>/dev/null); then printf 'Unknown\n'; return; fi
    # Use stdin and an explicit record boundary; no shell expansion of package names.
    printf '%s\n\n%s\n' "$holds" "$raw" | awk '
        BEGIN {phase=0; n=0; bad=0}
        NF==0 {phase=1; next}
        {for(i=1;i<=NF;i++) {
            p=$i
            if(p !~ /^[a-z0-9][a-z0-9+.-]*(:[a-z0-9][a-z0-9-]*)?$/) {bad=1; continue}
            if(!phase) {hold[p]=1; continue}
            base=p; sub(/:.*/,"",base)
            if(!(p in hold) && !(base in hold) && !seen[p]++) n++
        }}
        END {if(bad) print "Unknown"; else print n}'
}

# DNF history list uses an Altered count followed by optional status markers
# (e.g. "92 EE"). The detailed transaction result is authoritative.
# Limit the number of lookups so collection remains within the service timeout.
dnf_last_upgrade() {
    local raw ids id detail stamp attempts=0
    raw=$(timeout -k 1s 8s "$@" history list 2>/dev/null) || return 1
    ids=$(awk -F'|' '{
        id=$1; a=$4; b=$5
        gsub(/[[:space:]]/,"",id); gsub(/[[:space:]]/,"",a)
        if(id ~ /^[0-9]+$/ && (a ~ /(^|,)U(,|$)/ || a=="Upgrade") &&
           b ~ /^[[:space:]]*[0-9]+([[:space:]]+[^[:space:]|]+)*[[:space:]]*$/) print id
    }' <<< "$raw")
    while IFS= read -r id; do
        [[ -n $id ]] || continue
        (( attempts < 3 )) || return 1
        attempts=$((attempts+1))
        detail=$(timeout -k 1s 4s "$@" history info "$id" 2>/dev/null) || return 1
        grep -Eq '^Return-Code[[:space:]]*:[[:space:]]*Success[[:space:]]*$' <<< "$detail" || continue
        stamp=$(awk '/^End time[[:space:]]*:/ {sub(/^[^:]*:[[:space:]]*/, ""); sub(/[[:space:]]*\([0-9]+ seconds?\)[[:space:]]*$/, ""); print; exit}' <<< "$detail")
        [[ -n $stamp ]] || return 1
        date -d "$stamp" +%s 2>/dev/null
        return $?
    done <<< "$ids"
    return 1
}

# Compare standard RPM kernel-core versions of the running kernel's own arch.
# Require the running kernel to belong to this family; skip containers and custom kernels.
# Output version and state; a missing/ambiguous timestamp must not imply a failed boot.
rpm_kernel_status() {
    local running=$1 boot=$2 raw latest arch installed state=Unknown
    [[ $running =~ ^[0-9][a-zA-Z0-9._+-]{0,126}$ ]] || return 1
    if command -v systemd-detect-virt >/dev/null && systemd-detect-virt --container --quiet; then return 1; fi
    arch=${running##*.}
    raw=$(timeout -k 1s 4s rpm -q --qf '%{VERSION}-%{RELEASE}.%{ARCH} %{INSTALLTIME}\n' kernel-core 2>/dev/null) || return 1
    awk -v r="$running" '$1==r {found=1} END{exit !found}' <<< "$raw" || return 1
    latest=$(awk -v arch="$arch" '$1 ~ /^[0-9][a-zA-Z0-9._+-]*$/ {n=split($1,a,"."); if(a[n]==arch)print $1}' <<< "$raw" | LC_ALL=C sort -V | tail -n 1)
    [[ $latest =~ ^[0-9][a-zA-Z0-9._+-]{0,126}$ ]] || return 1
    if [[ $latest == "$running" ]]; then printf 'N/A none\n'; return 0; fi
    installed=$(awk -v r="$latest" '$1==r {if(++n==1)stamp=$2} END{if(n==1)print stamp}' <<< "$raw")
    if [[ $boot =~ ^[1-9][0-9]{0,11}$ && $installed =~ ^[1-9][0-9]{0,11}$ ]]; then
        if (( installed > boot )); then state=pending
        elif (( installed < boot )); then state=not-running; fi
    fi
    printf '%s %s\n' "$latest" "$state"
}


# Both APT stamps record completion signals and survive reboot. Neither
# proves a complete successful refresh of every enabled repository.
apt_check_stamp() {
    local dir=${1:-/var/lib/apt/periodic} name stamp best=0 now
    now=$(date +%s) || return 1
    for name in update-success-stamp update-stamp linux-motd-update-success-stamp; do
        [[ -f $dir/$name && ! -L $dir/$name ]] || continue
        stamp=$(stat -c %Y -- "$dir/$name" 2>/dev/null) || continue
        [[ $stamp =~ ^[1-9][0-9]{0,11}$ ]] && (( stamp <= now && stamp > best )) || continue
        best=$stamp
    done
    (( best > 0 )) || return 1
    printf '%s native\n' "$best"
}

dnf_check_stamp() {
    local file=${1:-/var/cache/dnf/last_makecache} raw stamp now
    now=$(date +%s) || return 1
    # A completion message is emitted after metadata synchronization; skipped
    # repositories are still possible. Do not use the timer's last activation.
    # Filter a bounded journal excerpt ourselves: systemd 252 can return no
    # entries with --grep even when the completion message is present.
    if command -v journalctl >/dev/null && raw=$(timeout -k 1s 5s journalctl -u dnf-makecache.service -n 1000 -o short-unix --no-pager --quiet 2>/dev/null); then
        stamp=$(awk -v now="$now" '
            $1 ~ /^[0-9]+\.[0-9]+$/ && /^[^[:space:]]+[[:space:]]+[^[:space:]]+[[:space:]]+[^[:space:]]+:[[:space:]]+Metadata cache created\.[[:space:]]*$/ {
                sub(/\..*/, "", $1)
                if ($1 > 0 && $1 <= now && $1 > best) best=$1
            }
            END {if (best > 0) print best}
        ' <<< "$raw")
        if [[ $stamp =~ ^[1-9][0-9]{0,11}$ ]] && (( stamp <= now )); then
            printf '%s native\n' "$stamp"; return 0
        fi
    fi
    # DNF4 can set last_makecache before synchronization completes.
    [[ -f $file ]] || return 1
    stamp=$(stat -c %Y -- "$file" 2>/dev/null) || return 1
    [[ $stamp =~ ^[1-9][0-9]{0,11}$ ]] && (( stamp <= now )) || return 1
    printf '%s estimate\n' "$stamp"
}

# Read APT's local policy/cache only. No update, commit or marking packages.
# Count upgradable installed packages; a security version may be superseded
# by a newer version in -updates. Restrict classification to trusted OS pockets.
apt_local_counts() {
    local os=$1 codename=$2 interpreter=${3:-/usr/bin/python3}
    if [[ $os == linuxmint ]]; then os=ubuntu; fi
    [[ $os == ubuntu || $os == debian ]] || return 1
    [[ $codename =~ ^[a-z][a-z0-9-]*$ && -x $interpreter ]] || return 1
    timeout -k 2s 20s "$interpreter" - "$os" "$codename" <<'PYAPT'
import sys
import apt
import apt_pkg
from apt.progress.base import OpProgress
os_id, codename = sys.argv[1:]
if os_id == 'ubuntu':
    pockets = {('Ubuntu', codename + '-security'),
               ('UbuntuESM', codename + '-infra-security'),
               ('UbuntuESMApps', codename + '-apps-security')}
else:
    pockets = {('Debian', codename + '-security'),
               ('Debian-Security', codename + '-security')}
apt_pkg.init_config()
apt_pkg.init_system()
apt_pkg.config.set("Dir::Cache::pkgcache", "")
apt_pkg.config.set("Dir::Cache::srcpkgcache", "")
cache = apt.Cache(memonly=True)
# Security metadata may be absent, especially on minimal or custom images.
# Use the public apt_pkg cache file list to recognize the local security index.
files = apt_pkg.Cache(OpProgress()).file_list
has_security = any((f.origin, getattr(f, 'codename', '')) in pockets or
                   (f.origin, f.archive) in pockets for f in files)
available = security = 0
for pkg in cache:
    if not pkg.is_installed or not pkg.is_upgradable or pkg.candidate is None:
        continue
    available += 1
    for version in pkg.versions:
        if apt_pkg.version_compare(version.version, pkg.installed.version) <= 0:
            continue
        if apt_pkg.version_compare(version.version, pkg.candidate.version) > 0:
            continue
        if any(o.trusted and ((o.origin, o.archive) in pockets or
                              (o.origin, getattr(o, 'codename', '')) in pockets)
               for o in version.origins):
            security += 1
            break
print(f'{available};{security if has_security or available == 0 else "Unknown"}')
PYAPT
}

# Read native update schedules without starting services or refreshing packages.
# All system bus calls are bounded, including when running in containers.
motd_unit_snapshot() {
    LC_ALL=C timeout -k 1s 1s systemctl --no-pager show \
        -p Id -p LoadState -p ActiveState -p SubState -p NextElapseUSecRealtime \
        -p Triggers -p ExecStart -p ExecMainStartTimestamp -- "$@" 2>&1
}

motd_timer_date() {
    local value=$1
    # systemctl already formats realtime timestamps in the server's local zone.
    if [[ $value =~ ([0-9]{4}-[0-9]{2}-[0-9]{2})[[:space:]]([0-9]{2}:[0-9]{2}) ]]; then
        printf '%s %s' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
    else
        printf 'Unknown'
    fi
}

motd_bool() {
    case ${1,,} in 1|yes|true|on|enable|enabled) return 0;; *) return 1;; esac
}

motd_periodic_enabled() {
    [[ $1 == always || $1 =~ ^[0-9]*[1-9][0-9]*$ ]]
}

motd_apt_value() {
    # apt-config dump resolves include order and overrides; never eval its output.
    awk -v key="$1" -v fallback="$2" '
        BEGIN {v=fallback}
        tolower($1)==tolower(key) {v=$0; sub(/^[^[:space:]]+[[:space:]]+"/,"",v); sub(/";[[:space:]]*$/,"",v)}
        END {print v}' <<< "$3"
}

motd_dnf_value() {
    local file=$1 key=$2 fallback=$3
    awk -v key="$key" -v fallback="$fallback" '
        BEGIN {v=fallback; section=""}
        /^[[:space:]]*[#;]/ {next}
        /^[[:space:]]*\[/ {section=$0; sub(/^[[:space:]]*\[/,"",section); sub(/\].*$/,"",section); section=tolower(section); next}
        section=="commands" && index($0,"=") {
            k=substr($0,1,index($0,"=")-1); gsub(/^[[:space:]]+|[[:space:]]+$/,"",k)
            if(tolower(k)==key) {v=substr($0,index($0,"=")+1); sub(/[[:space:]]+[#;].*$/,"",v); gsub(/^[[:space:]]+|[[:space:]]+$/,"",v)}
        }
        END {print v}' "$file" 2>/dev/null
}

motd_apt_service_mode() {
    local args=$1
    if [[ $args =~ argv\[\]=([^\;]+)\; ]]; then args=${BASH_REMATCH[1]}; else printf 'unknown'; return; fi
    # Accept the stock command or the agreed no-argument combined cycle.
    if [[ $args =~ ^/usr/lib/apt/apt\.systemd\.daily[[:space:]]*$ ]]; then printf 'both'
    elif [[ $args =~ ^/usr/lib/apt/apt\.systemd\.daily[[:space:]]+update[[:space:]]*$ ]]; then printf 'check'
    elif [[ $args =~ ^/usr/lib/apt/apt\.systemd\.daily[[:space:]]+install[[:space:]]*$ ]]; then printf 'install'
    else printf 'unknown'; fi
}

motd_apt_reboot_policy() {
    local cfg=$1 when
    if ! motd_bool "$(motd_apt_value Unattended-Upgrade::Automatic-Reboot false "$cfg")"; then
        printf 'No auto reboot'; return
    fi
    when=$(motd_apt_value Unattended-Upgrade::Automatic-Reboot-Time now "$cfg")
    case $when in
        now) printf 'Reboot if required';;
        *) if [[ $when =~ ^([01][0-9]|2[0-3]):[0-5][0-9]$ ]]; then
               printf 'Reboot at %s if required' "$when"
           elif [[ $when =~ ^\+[0-9]{1,5}$ ]]; then
               printf 'Reboot %s min if required' "${when#+}"
           else printf 'Auto reboot time unknown'; fi;;
    esac
}

# systemctl reports timestamps in the local zone. Parse the local calendar
# fields so that date need not recognize a particular timezone abbreviation.
motd_upgrade_state() {
    local state=$1 sub=$2 stamp=$3 now=${4:-} start elapsed
    case $state:$sub in
        failed:*) printf 'Failed'; return 0;;
        activating:start|active:running) ;;
        *) return 1;;
    esac
    printf 'Running'
    if [[ $stamp =~ ([0-9]{4}-[0-9]{2}-[0-9]{2})[[:space:]]([0-9]{2}:[0-9]{2}:[0-9]{2}) ]]; then
        start=$(date -d "${BASH_REMATCH[1]} ${BASH_REMATCH[2]}" +%s 2>/dev/null) || return 0
        [[ -n $now ]] || now=$(date +%s) || return 0
        if (( start > 0 && start <= now )); then
            elapsed=$(( (now-start)/60 ))
            if (( elapsed )); then printf ' (%d min)' "$elapsed"; else printf ' (<1 min)'; fi
        fi
    fi
    return 0
}

motd_update_schedule() {
    local release=${1:-/etc/os-release} mint_flag=${2:-/var/lib/linuxmint/mintupdate-automatic-upgrades-enabled}
    local mint_timer=mintupdate-automation-upgrade.timer mint=0
    local manager cfg raw id= key value unit service mode t check= install= combined=0 policy
    local periodic_check periodic_install active_count=0 unknown=0 timer_failed=0 selected= download apply reboot
    local -a units=() timers=()
    local -A loads=() states=() times=() triggers=() commands=() substates=() started=()
    if command -v apt-config >/dev/null && command -v apt-get >/dev/null; then
        manager=apt
        timers=(apt-daily.timer apt-daily-upgrade.timer)
        units=("${timers[@]}" apt-daily.service apt-daily-upgrade.service)
        if [[ $(os_release_value "$release" ID) == linuxmint && -f $mint_flag ]]; then
            mint=1
            units+=("$mint_timer" mintupdate-automation-upgrade.service)
        fi
    elif command -v dnf >/dev/null; then
        manager=dnf
        timers=(dnf-automatic.timer dnf-automatic-install.timer dnf-automatic-download.timer dnf-automatic-notifyonly.timer)
        units=("${timers[@]}" dnf-automatic.service dnf-automatic-install.service)
    else printf 'Unknown'; return; fi
    if ! command -v systemctl >/dev/null; then printf 'Unknown'; return; fi
    # systemctl may return nonzero for a missing unit while supplying other records.
    if ! raw=$(motd_unit_snapshot "${units[@]}"); then
        if motd_permission_error "$raw"; then printf 'Permission denied'; return; fi
    fi
    # Records can be returned in any property order. Store each complete record.
    local rec_sub= rec_start= rec_load= rec_state= rec_time= rec_trigger= rec_exec=
    while IFS='=' read -r key value; do
        case $key in
            Id) id=$value;; LoadState) rec_load=$value;; ActiveState) rec_state=$value;;
            SubState) rec_sub=$value;; ExecMainStartTimestamp) rec_start=$value;;
            NextElapseUSecRealtime) rec_time=$value;; Triggers) rec_trigger=$value;; ExecStart) rec_exec=$value;;
            '') if [[ -n $id ]]; then
                    substates[$id]=$rec_sub; started[$id]=$rec_start
                    loads[$id]=$rec_load; states[$id]=$rec_state; times[$id]=$rec_time
                    triggers[$id]=$rec_trigger; commands[$id]=$rec_exec
                fi
                id=; rec_sub=; rec_start=; rec_load=; rec_state=; rec_time=; rec_trigger=; rec_exec=;;
        esac
    done <<< "$raw"$'\n'
    # Local helper inputs come from the same bounded systemctl snapshot.
    local runtime=
    # Mint's own scheduler runs independently of APT::Periodic.
    if (( mint )); then
        case ${loads[$mint_timer]:-}:${states[$mint_timer]:-} in
            loaded:active|loaded:activating)
                [[ ${triggers[$mint_timer]:-} == mintupdate-automation-upgrade.service ]] || { printf 'Unknown'; return; }
                service=mintupdate-automation-upgrade.service
                if runtime=$(motd_upgrade_state "${states[$service]:-}" "${substates[$service]:-}" "${started[$service]:-}"); then
                    printf '%s' "$runtime"; return
                fi
                t=$(motd_timer_date "${times[$mint_timer]:-}")
                if [[ $t == Unknown ]]; then printf 'Enabled'; else printf 'Enabled (%s)' "$t"; fi
                return;;
            loaded:failed) printf 'Timer failed'; return;;
            loaded:inactive|masked:*|not-found:*) ;; # Other APT timers may still apply.
            *) printf 'Unknown'; return;;
        esac
    fi
    for unit in "${timers[@]}"; do
        case ${loads[$unit]:-} in
            not-found|masked) continue;; loaded) ;; *) unknown=1; continue;;
        esac
        case ${states[$unit]:-} in
            active|activating) ((active_count+=1)); selected=$unit;;
            inactive) ;; failed) timer_failed=1;; *) unknown=1;;
        esac
    done
    if (( unknown )); then printf 'Unknown'; return; fi
    if (( timer_failed )); then printf 'Timer failed'; return; fi
    if (( active_count == 0 )); then printf 'Disabled'; return; fi
    if [[ $manager == apt ]]; then
        if cfg=$(motd_capture timeout -k 1s 1s apt-config dump); then :
        elif (( $? == 2 )); then printf 'Permission denied'; return
        else printf 'Unknown'; return; fi
        if ! motd_bool "$(motd_apt_value APT::Periodic::Enable 1 "$cfg")"; then printf 'Disabled'; return; fi
        periodic_check=$(motd_apt_value APT::Periodic::Update-Package-Lists 0 "$cfg")
        periodic_install=$(motd_apt_value APT::Periodic::Unattended-Upgrade 0 "$cfg")
        for unit in "${timers[@]}"; do
            [[ ${states[$unit]:-} == active || ${states[$unit]:-} == activating ]] || continue
            service=${unit%.timer}.service
            [[ ${triggers[$unit]:-} == "$service" ]] || { printf 'Unknown'; return; }
            [[ ${loads[$service]:-} == loaded ]] || { printf 'Unknown'; return; }
            mode=$(motd_apt_service_mode "${commands[$service]:-}")
            [[ $mode != unknown ]] || { printf 'Unknown'; return; }
            t=$(motd_timer_date "${times[$unit]:-}")
            if [[ $mode == check || $mode == both ]] && motd_periodic_enabled "$periodic_check"; then
                if [[ -z $check || $check == Unknown || ( $t != Unknown && $t < $check ) ]]; then check=$t; fi
            fi
            if [[ $mode == install || $mode == both ]] && motd_periodic_enabled "$periodic_install"; then
                if runtime=$(motd_upgrade_state "${states[$service]:-}" "${substates[$service]:-}" "${started[$service]:-}"); then
                    printf '%s' "$runtime"; return
                fi
                if [[ -z $install || $install == Unknown || ( $t != Unknown && $t < $install ) ]]; then install=$t; fi
            fi
            if [[ $mode == both ]] && (( active_count == 1 )); then combined=1; fi
        done
        if [[ -n $install ]] && ! command -v unattended-upgrade >/dev/null; then printf 'Install unavailable'; return; fi
        if [[ -n $check && -n $install ]]; then
            if (( combined )); then printf '%s' "$install"
            elif [[ $check != Unknown && $install != Unknown && ${check% *} == "${install% *}" ]]; then
                printf 'Check %s / Install %s' "$check" "${install##* }"
            else printf 'Check %s / Install %s' "$check" "$install"; fi
        elif [[ -n $install ]]; then printf 'Install %s' "$install"
        elif [[ -n $check ]]; then printf 'Check only %s' "$check"; return
        else printf 'Disabled'; return; fi
        # A periodic interval > 1 day is not equivalent to each timer firing.
        if [[ $periodic_check =~ ^[0-9]+$ && $periodic_check != 1 && $periodic_check != 0 ]] ||
           [[ $periodic_install =~ ^[0-9]+$ && $periodic_install != 1 && $periodic_install != 0 ]]; then
            printf ' (interval check)'
        fi
        printf '. %s' "$(motd_apt_reboot_policy "$cfg")"
    else
        # Function-specific DNF timers override the apply/download settings.
        if (( active_count != 1 )); then printf 'Multiple active timers'; return; fi
        [[ ${triggers[$selected]:-} == "${selected%.timer}.service" ]] || { printf 'Unknown'; return; }
        t=$(motd_timer_date "${times[$selected]:-}")
        cfg=${1:-/etc/dnf/automatic.conf}
        if ! raw=$(cat -- "$cfg" 2>&1); then
            if motd_permission_error "$raw"; then printf 'Permission denied'; else printf 'Unknown'; fi
            return
        fi
        apply=$(motd_dnf_value "$cfg" apply_updates no) || { printf 'Unknown'; return; }
        download=$(motd_dnf_value "$cfg" download_updates yes) || { printf 'Unknown'; return; }
        reboot=$(motd_dnf_value "$cfg" reboot never) || { printf 'Unknown'; return; }
        case $selected in
            dnf-automatic-install.timer) apply=yes; download=yes;;
            dnf-automatic-download.timer) apply=no; download=yes;;
            dnf-automatic-notifyonly.timer) apply=no; download=no;;
        esac
        if motd_bool "$apply"; then
            service=${selected%.timer}.service
            if runtime=$(motd_upgrade_state "${states[$service]:-}" "${substates[$service]:-}" "${started[$service]:-}"); then
                printf '%s' "$runtime"; return
            fi
            case ${reboot,,} in
                never) policy='No auto reboot';; when-needed) policy='Reboot if required';;
                when-changed) policy='Reboot after changes';; *) policy='Auto reboot unknown';;
            esac
            printf '%s. %s' "$t" "$policy"
        elif motd_bool "$download"; then printf 'Download only %s' "$t"
        else printf 'Check only %s' "$t"; fi
    fi
}

motd_scheduled_reboot() {
    local raw usec= mode= key value seconds
    # ScheduledShutdown is a (string, uint64 microseconds) property, also on
    # older systemd versions without `shutdown --show`. Never issue a reboot.
    if command -v busctl >/dev/null && raw=$(LC_ALL=C timeout -k 1s 1s busctl --system get-property \
        org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager ScheduledShutdown 2>/dev/null); then
        if [[ $raw =~ ^\(st\)[[:space:]]\"([^\"]*)\"[[:space:]]([0-9]+)$ ]]; then
            mode=${BASH_REMATCH[1]}; usec=${BASH_REMATCH[2]}
        else return 1; fi
    elif [[ -r /run/systemd/shutdown/scheduled ]]; then
        while IFS='=' read -r key value; do
            case $key in MODE) mode=$value;; USEC) usec=$value;; esac
        done < /run/systemd/shutdown/scheduled
    else return 1; fi
    [[ $mode == reboot && $usec =~ ^[1-9][0-9]{6,17}$ ]] || return 1
    seconds=$((10#$usec/1000000))
    date -d "@$seconds" '+%Y-%m-%d %H:%M' 2>/dev/null
}

motd_wrap_line() {
    local width=$1 line=$2 word current= next
    local -a words=()
    read -r -a words <<< "$line"
    for word in "${words[@]}"; do
        next="${current:+$current }$word"
        if [[ -n $current ]] && (( ${#next} > width )); then
            printf '%s\n' "$current"; current="  $word"
        else current=$next; fi
    done
    [[ -z $current ]] || printf '%s\n' "$current"
}

# Read release metadata as data only. Never run a JVM during SSH login.
java_alerts() {
    local ini=$1 today=$2 root=${3:-/usr/lib/jvm} system=${4:-/usr/bin/java}
    local default home file fields version vendor major end label alert
    local -A warned=()
    default=$(readlink -f -- "$system" 2>/dev/null) || default=
    for home in "${default%/bin/java}" "$root"/*; do
        [[ -n $home && -x $home/bin/java ]] || continue
        file=$home/release
        [[ -f $file || $home != */jre ]] || file=${home%/jre}/release
        [[ -f $file && -r $file ]] || continue
        fields=$(awk -F'"' '$1=="JAVA_VERSION=" {v=$2} $1=="IMPLEMENTOR=" {i=$2}
            END {if(v ~ /^[0-9][0-9a-zA-Z._+-]*$/ && length(v)<=25) print v "|" i}' "$file" 2>/dev/null) || continue
        [[ -n $fields ]] || continue
        IFS='|' read -r version vendor <<< "$fields"
        major=${version#1.}; major=${major%%[!0-9]*}
        [[ $major =~ ^[1-9][0-9]?$ ]] || continue
        case $vendor in
            'Red Hat'|'Red Hat, Inc.'|'Red Hat, Inc')
                label=RedHatJava; alert="Java $major Red Hat full support" ;;
            'Eclipse Adoptium')
                label=Temurin; alert="Java $major Temurin support (month-end estimate)" ;;
            *) continue ;;
        esac
        [[ ! ${warned[$label/$major]+set} ]] || continue
        warned[$label/$major]=1
        software_eol_alert "$ini" "$label" "$major" "$alert" "$today"
    done
    return 0
}

# A local subtree with a visible volume root has the same usage counters.
# Do not infer this for subvolumes, remote mounts or project quotas.
mount_parents() {
    local i key dev root
    local -A volumes=()
    M_PARENT=()
    for i in "${!M_TARGET[@]}"; do
        [[ ${M_MODE[i]} == local ]] || continue
        [[ ! ,${M_OPTS[i]:-}, =~ ,(prjquota|pquota), ]] || continue
        case ${M_TYPE[i]} in ext[234]|xfs|f2fs) ;; *) continue;; esac
        [[ ${M_ID[i]} =~ ^[0-9]+:([0-9]+:[0-9]+):(/.*)$ ]] || continue
        dev=${BASH_REMATCH[1]}; root=${BASH_REMATCH[2]}
        key="${M_TYPE[i]}:$dev"
        if [[ $root == / ]]; then
            if [[ ! ${volumes[$key]+set} || ${M_TARGET[i]} == / ]]; then volumes[$key]=$i; fi
        fi
    done
    for i in "${!M_TARGET[@]}"; do
        [[ ${M_MODE[i]} == local && ${M_ID[i]} =~ ^[0-9]+:([0-9]+:[0-9]+):/.+$ ]] || continue
        key="${M_TYPE[i]}:${BASH_REMATCH[1]}"
        [[ ${volumes[$key]+set} ]] || continue
        M_PARENT[i]=${volumes[$key]}
    done
    return 0
}

software_cache_read() {
    local file=$1 now=$2 stamp level message
    [[ -f $file && -r $file ]] || return 0
    {
        read -r stamp || return 0
        [[ $stamp =~ ^[1-9][0-9]{8,10}$ ]] || return 0
        if (( stamp > now+300 || now-stamp > 2*(NETWORK_INTERVAL+3600) )); then
            printf 'yellow|Software checks: stale cache\n'
            return 0
        fi
        while IFS='|' read -r level message; do
            [[ $level == red || $level == yellow || $level == dim ]] || continue
            [[ -n $message && $message != *[[:cntrl:]]* && $message != *'|'* ]] || continue
            printf '%s|%s\n' "$level" "$message"
        done
    } < "$file"
}
