#!/usr/bin/env bash
# Shared helpers. Source only from a trusted installation directory.
CACHE_ROOT=/run/linux-motd
NETWORK_INTERVAL=300
WARN_PERCENT=80
CRIT_PERCENT=90
BAR_WIDTH=20
SHOW_BARS=0
SHOW_COLORS=1
SHOW_NETWORK_FS=1
SHOW_IP=1
SHOW_CPU_MODEL=1
ADMIN_GROUPS='sudo wheel'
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
            SHOW_BARS|SHOW_COLORS|SHOW_NETWORK_FS|SHOW_IP|SHOW_CPU_MODEL|SHOW_SYSTEM_TIME|SHOW_UPDATES|SHOW_FAILED_SERVICES|SHOW_REBOOT_REQUIRED|SHOW_PROJECT_URL|SHOW_ZRAM) [[ $val == 0 || $val == 1 ]] && printf -v "$key" '%s' "$val";;
            ADMIN_GROUPS) [[ $val =~ ^[a-zA-Z0-9_.\ -]+$ ]] && ADMIN_GROUPS=$val;;
        esac
    done < "$file"
    if (( WARN_PERCENT >= CRIT_PERCENT )); then WARN_PERCENT=80; CRIT_PERCENT=90; fi
    return 0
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
    local file=${1:-/proc/self/mountinfo} line i j n target source type mode ancestor
    local -a f=() all_target=() all_source=() all_type=() all_id=() all_mode=()
    M_TARGET=(); M_SOURCE=(); M_TYPE=(); M_ID=(); M_MODE=()
    while IFS= read -r line; do
        IFS=' ' read -r -a f <<< "$line"
        n=${#f[@]}; (( n >= 10 )) || continue
        for ((i=6;i<n;i++)); do [[ ${f[i]} == - ]] && break; done
        (( i+3 < n )) || continue
        printf -v target '%b' "${f[4]}"
        printf -v source '%b' "${f[i+2]}"
        type=${f[i+1]}
        case $type in
            autofs) mode=block;;
            nfs|nfs4|cifs|smb3|smbfs|davfs|davfs2|fuse.davfs*|fuse.sshfs|sshfs|9p|ceph|glusterfs|fuse.glusterfs|lustre|afs|fuse.rclone|fuse.s3fs|fuse.gcsfuse|virtiofs) mode=remote;;
            ext2|ext3|ext4|xfs|btrfs|zfs|f2fs|jfs|reiserfs|vfat|msdos|exfat|ntfs|ntfs3|udf|iso9660|fuseblk|bcachefs) mode=local;;
            fuse|fuse.*) mode=remote;;
            *) mode=skip;;
        esac
        # All entries stay available for ancestor checks, even hidden entries.
        all_target+=("$target"); all_source+=("$source"); all_type+=("$type")
        all_id+=("${f[0]}:${f[2]}:${f[3]}"); all_mode+=("$mode")
    done < "$file"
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
        M_TARGET+=("$target"); M_SOURCE+=("$source"); M_TYPE+=("$type"); M_ID+=("${all_id[i]}"); M_MODE+=("$mode")
    done
}

mount_key() { local hash; hash=$(printf '%s' "$1" | sha256sum); printf '%s' "${hash%% *}"; }
mount_sig() { local hash; hash=$(printf '%s\0' "$1" "$2" "$3" "$4" | sha256sum); printf '%s' "${hash%% *}"; }

# stat -f touches only the explicit path. Percent matches df's available-block basis.
fs_stats() {
    local raw bs blocks free avail inodes ifree total used available pct ipct denom
    raw=$(LC_ALL=C stat -f -c '%S %b %f %a %c %d' -- "$1" 2>/dev/null) || return 1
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
    local file=$1 expected=$2 extra
    C_SIG= C_OK=0 C_ATTEMPT=0 C_STATUS= C_TOTAL=0 C_USED=0 C_AVAIL=0 C_PCT=0 C_INODE=-1
    [[ -r $file ]] || return 1
    read -r C_SIG C_OK C_ATTEMPT C_STATUS C_TOTAL C_USED C_AVAIL C_PCT C_INODE extra < "$file" || return 1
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
            SHOW_BARS|SHOW_COLORS|SHOW_NETWORK_FS|SHOW_IP|SHOW_CPU_MODEL|SHOW_SYSTEM_TIME|SHOW_UPDATES|SHOW_FAILED_SERVICES|SHOW_REBOOT_REQUIRED|SHOW_PROJECT_URL|SHOW_ZRAM) [[ $val == 0 || $val == 1 ]] || return 1;;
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


# Native stamps survive reboot. A fallback is explicitly an estimate, not proof
# of a complete successful refresh of every enabled repository.
apt_check_stamp() {
    local dir=${1:-/var/lib/apt/periodic} name stamp best=0 source=Unknown now
    now=$(date +%s) || return 1
    for name in update-success-stamp update-stamp; do
        [[ -f $dir/$name ]] || continue
        stamp=$(stat -c %Y -- "$dir/$name" 2>/dev/null) || continue
        [[ $stamp =~ ^[1-9][0-9]{0,11}$ ]] && (( stamp <= now && stamp > best )) || continue
        best=$stamp
        if [[ $name == update-success-stamp ]]; then source=native; else source=estimate; fi
    done
    (( best > 0 )) || return 1
    printf '%s %s\n' "$best" "$source"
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
