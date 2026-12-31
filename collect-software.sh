#!/usr/bin/env bash
# Local-only checks. Never execute applications or source their metadata.
set -uo pipefail
export LC_ALL=C
BASE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P) || exit 1
source "$BASE/common.sh"
RULES=$BASE/data/compatibility.ini
INI=$BASE/data/lifecycle.ini
PROC=/proc

rule() {
    awk -v section="[$1]" -v key="$2=" '
        /^\[/ {active=($0==section);next}
        active && index($0,key)==1 {print substr($0,length(key)+1);exit}' "$RULES"
}

compat() {
    local section=$1 app=$2 dep=$3 version=$4 today=$5 spec end
    [[ $version =~ ^[0-9]+([.][0-9]+)*$ ]] || return 0
    end=$(rule "$section" "$dep.$version") || return 1
    if [[ $end == retired ]]; then return 0; fi
    if [[ -n $end ]]; then
        lifecycle_warning "$app support for $dep $version" "$end" "$today" 180
        return
    fi
    spec=$(rule "$section" "$dep") || return 1
    if [[ $spec =~ ^\>\=([0-9.]+)$ ]]; then
        printf '%s\n' "${BASH_REMATCH[1]}" "$version" | sort -VC && return 0
    elif [[ $spec =~ ^[0-9.]+(,[0-9.]+)*$ ]]; then
        [[ ,$spec, == *",$version,"* ]] && return 0
    else return 0; fi
    printf 'red|%s requires %s %s (running %s)\n' "$app" "$dep" "$spec" "$version"
}

os_pair() {
    local file=${1:-/etc/os-release} id v label
    id=$(os_release_value "$file" ID)
    v=$(os_release_value "$file" VERSION_ID)
    [[ $id =~ ^[a-z0-9._-]+$ && $v =~ ^[0-9]+([.][0-9]+)*$ ]] || return 1
    label=$(rule os-names "$id") || return 1
    [[ -n $label ]] || label=$id
    [[ $label =~ ^[A-Za-z0-9._-]+$ ]] || return 1
    printf '%s %s\n' "$label" "$v"
}

# A section describes a whole branch. Never cross into another major release.
app_section() {
    local product=$1 v=$2
    [[ $v =~ ^[0-9]+([.][0-9]+)*$ ]] || return 0
    awk -v p="$product" -v v="$v" '
        /^\[/ {sub(/[[:space:]]+$/, ""); sections[$0]=1}
        END {
            do {
                name=p "." v
                if (("[" name "]") in sections) {print name; exit}
            } while (sub(/[.][^.]+$/, "",v))
        }' "$RULES"
}

main_pid() {
    local id
    id=$(timeout 3 systemctl show -p MainPID --value "$1.service" 2>/dev/null) || return 1
    [[ $id =~ ^[1-9][0-9]*$ && $PROC/$id/root -ef / ]] || return 1
    printf '%s\n' "$id"
}

jenkins_checks() {
    local pid exe major home
    pid=$(main_pid jenkins) || return 0
    compat Jenkins Jenkins "$os" "$release" "$today"
    exe=$(readlink "$PROC/$pid/exe") || return 0
    [[ $exe == */bin/java ]] || return 0
    home=${exe%/bin/java}
    if [[ $home =~ /java-([0-9]+)-openjdk ]]; then major=${BASH_REMATCH[1]}
    elif [[ -f $home/release ]]; then
        major=$(awk -F'"' '$1=="JAVA_VERSION=" {sub(/^1\./,"",$2);split($2,v,".");print v[1];exit}' "$home/release")
    else return 0; fi
    [[ $major =~ ^[0-9]{1,2}$ ]] || return 0
    compat Jenkins Jenkins Java "$major" "$today"
    if [[ $(rule Jenkins "Java.$major") == retired ]]; then printf 'red|Current Jenkins releases no longer support Java %s\n' "$major"; fi
}

duplicati_checks() {
    local pid path runtime end child
    pid=$(main_pid duplicati) || return 0
    path=$(awk '$NF~/\/libcoreclr.so$/ {print $NF;exit}' "$PROC/$pid/maps") || return 0
    # Some packages run a supervisor as MainPID and the server as its child.
    if [[ -z $path && -r $PROC/$pid/task/$pid/children ]]; then
        for child in $(cat "$PROC/$pid/task/$pid/children"); do
            [[ $child =~ ^[0-9]+$ && $PROC/$child/root -ef / ]] || continue
            [[ $(readlink "$PROC/$child/exe") == */Duplicati.Server ]] || continue
            path=$(awk '$NF~/\/libcoreclr.so$/ {print $NF;exit}' "$PROC/$child/maps")
            [[ -z $path ]] || break
        done
    fi
    if [[ $path =~ /shared/Microsoft.NETCore.App/([0-9]+\.[0-9]+)\.[0-9]+/libcoreclr.so$ ]]; then
        runtime=${BASH_REMATCH[1]}
        software_eol_alert "$INI" DotNet "$runtime" "Duplicati system .NET $runtime support" "$today"
    elif [[ $path == */libcoreclr.so && -f ${path%/*}/Duplicati.Server.deps.json ]]; then
        runtime=$(awk -F'Microsoft.NETCore.App.Runtime.[^/]+/' 'NF>1 {split($2,a,"."); print a[1]"."a[2];exit}' "${path%/*}/Duplicati.Server.deps.json")
    else return 0; fi
    duplicati_compat "$runtime"
}

duplicati_compat() {
    local runtime=$1 branch
    [[ $runtime =~ ^[0-9]+[.][0-9]+$ ]] || return 0
    branch=${runtime%.0}
    compat "Duplicati.NET$branch" "Duplicati (.NET $branch)" "$os" "$release" "$today"
}

# Use version markers, never config.php, .settings.php or .env.
web_marker() {
    local dir=$1 v file
    if [[ -f $dir/occ && -f $dir/version.php ]]; then
        v=$(head -c 8192 "$dir/version.php" | sed -nE 's/^[[:space:]]*\$OC_VersionString[[:space:]]*=[^0-9]*([0-9]+(\.[0-9]+)+).*/\1/p')
        app_section Nextcloud "$v"
    elif [[ -f $dir/bitrix/modules/main/install/version.php ]]; then
        file=$dir/bitrix/modules/main/install/version.php
        v=$(head -c 4096 "$file" | sed -nE 's/.*["\x27]VERSION["\x27][[:space:]]*=>[^0-9]*([0-9]+(\.[0-9]+)+).*/\1/p')
        app_section Bitrix "$v"
    elif [[ -f $dir/artisan && -f $dir/version && -d $dir/app && -f $dir/composer.json ]]; then
        head -c 4096 "$dir/composer.json" | grep -qi 'bookstackapp/bookstack' || return 0
        v=$(head -c 64 "$dir/version")
        v=${v#v}
        [[ $v =~ ^[0-9]+[.]([1-9]|1[0-2])([.][0-9]+)*$ ]] && app_section BookStack "$v"
    fi
    return 0
}

# Pair both ends of a live local TCP or Unix socket. A package on its own
# is never evidence that an application uses that database.
peer_pids() {
    awk -v pid="$1" '
        {if ($1=="ESTAB") {a=4;b=5} else if ($1=="u_str" && $2=="ESTAB"){a=6;b=8} else next
         if(!match($0,/pid=[0-9]+/)) next
         p=substr($0,RSTART+4,RLENGTH-4)
         if(p==pid) want[$b SUBSEP $a]=1
         else if($0~/\("(mysqld|mariadbd|postgres)"/) peer[$a SUBSEP $b]=p}
        END {for(k in want) if(k in peer)print peer[k]}' <<< "$sockets"
}

executable_branch() {
    local exe=$1 pkg
    if command -v dpkg-query >/dev/null; then
        pkg=$(timeout 3 dpkg-query -S -- "$exe" 2>/dev/null) || return 0
        pkg=${pkg%%:*}
        [[ $pkg =~ ^[a-z0-9.+-]+$ ]] || return 0
        timeout 3 dpkg-query -W -f='${Package}\t${Version}\n' "$pkg" 2>/dev/null
    elif command -v rpm >/dev/null; then
        timeout 3 rpm -qf --qf '%{NAME}\t%{VERSION}\n' "$exe" 2>/dev/null
    fi | awk -F'\t' '{sub(/^postgresql([0-9]+)?$/,"postgresql-server",$1);sub(/^percona-server-server-core/,"percona-server-server",$1); print $1 "\t" $2}' | lifecycle_branches
}

web_checks() {
    local pid cwd exe php sec app db peer branch sockets= captured=0
    local -A checked=() owners=()
    while read -r pid; do
        [[ $pid =~ ^[1-9][0-9]*$ && $PROC/$pid/root -ef / ]] || continue
        cwd=$(readlink "$PROC/$pid/cwd") || continue
        [[ $cwd == /* && $cwd != / && $cwd != *'/../'* ]] || continue
        exe=$(readlink "$PROC/$pid/exe") || continue
        sec=$(web_marker "${cwd%/public}") || continue
        [[ -n $sec ]] || continue
        if [[ $exe =~ /php(-fpm)?([0-9]+\.[0-9]+)$ ]]; then php=${BASH_REMATCH[2]}
        elif [[ $exe == */apache2 || $exe == */httpd ]]; then
            php=$(sed -nE 's|.*/libphp([0-9]+\.[0-9]+)\.so$|\1|p' "$PROC/$pid/maps" | sort -u)
        elif [[ $exe == */php-fpm || $exe == */php ]]; then
            if [[ ! ${owners[$exe]+x} ]]; then owners[$exe]=$(executable_branch "$exe"); fi
            php=$(printf '%s\n' "${owners[$exe]}" | awk '$1=="PHP"{print $2}')
        else continue; fi
        [[ $php =~ ^[0-9]+\.[0-9]+$ ]] || continue
        app="${sec%%.*} ${sec#*.}"
        if [[ ! ${checked[$sec/$php]+x} ]]; then
            compat "$sec" "$app" PHP "$php" "$today"
            checked[$sec/$php]=1
        fi
        if (( ! captured )); then
            captured=1
            sockets=$(timeout 3 ss -Hntp 2>/dev/null || :; timeout 3 ss -Hnxp 2>/dev/null || :)
        fi
        while read -r peer; do
            [[ $peer =~ ^[1-9][0-9]*$ && $PROC/$peer/root -ef / ]] || continue
            exe=$(readlink "$PROC/$peer/exe") || continue
            [[ $exe =~ /(mysqld|mariadbd|postgres)$ ]] || continue
            if [[ ! ${owners[$exe]+x} ]]; then owners[$exe]=$(executable_branch "$exe"); fi
            IFS=$'\t' read -r db branch <<< "${owners[$exe]}"
            [[ -n $branch ]] || continue
            [[ $db != 'Percona Server' ]] || db=Percona
            compat "$sec" "$app" "$db" "$branch" "$today"
        done < <(peer_pids "$pid")
    done < <(ps -eo pid=,comm= | awk '$2~/^(php([0-9.]+)?|php-fpm[0-9.]*|httpd|apache2)$/ {print $1}')
}

# Snapshot once per inventory, never during login. Unit files include unloaded
# disabled services; list-units also includes instantiated and transient units.
server_snapshot() {
    local processes pid exe version
    local -a opts=(--no-pager --no-legend --plain --type=service)
    unit_files=$(timeout -k 1s 3s systemctl "${opts[@]}" list-unit-files) || return 1
    unit_states=$(timeout -k 1s 3s systemctl "${opts[@]}" list-units --all) || return 1
    processes=$(timeout -k 1s 2s ps -eo pid=,ppid=,comm=) || return 1
    [[ -n $unit_files && -n $unit_states && -n $processes ]] || return 1
    daemons=$(awk '{print $3}' <<< "$processes")
    # Only resolve postmasters, not each backend. An unversioned executable
    # protects every branch from an unsafe disabled classification.
    while read -r pid; do
        [[ $pid =~ ^[0-9]+$ ]] || continue
        exe=$(readlink "$PROC/$pid/exe") || exe=
        version=any
        if [[ $exe =~ /(pgsql-|postgresql/)([0-9]+([.][0-9]+)?)/bin/(postgres|postmaster)$ ]]; then
            version=${BASH_REMATCH[2]}
        fi
        daemons+=$'\n'"pg:$version"
    done < <(awk '$3~/^(postgres|postmaster)$/ {parent[$1]=$2}
        END {for (p in parent) if (!(parent[p] in parent)) print p}' <<< "$processes")
}

server_state() {
    local product=$1 branch=$2
    awk -v product="$product" -v branch="$branch" -v multi="$multi_pg" '
    function matches(n, v) {
        sub(/[.]service$/, "", n)
        if (n ~ /@$/) return 0
        if (product=="PostgreSQL") {
            if (n=="postgresql" || n=="postgres") return !multi
            if (n !~ /^postgresql[-@][0-9]/) return 0
            v=n; sub(/^postgresql[-@]/,"",v); sub(/[-@].*/,"",v)
            return ("v" v == "v" branch)
        }
        sub(/@.*/, "", n)
        if (product=="Redis") return n~/^(redis|redis-server|redis[0-9]+|redis[0-9]+-redis)$/
        if (product=="Memcached") return n=="memcached"
        if (product=="Firebird") return n~/^firebird([0-9.]+)?(-superclassic|-superserver|-classic)?$/
        if (product=="MariaDB") return n~/^(mariadb|mysql|mysqld)$/
        return n~/^(mysql|mysqld|percona|percona-server|mysql-server)$/
    }
    /^#files$/ {mode=1;next}
    /^#units$/ {mode=2;next}
    /^#ps$/ {mode=3;next}
    multi && product=="PostgreSQL" && $1~/^(postgresql|postgres)[.]service$/ {
        if (mode==2 && $3=="failed") failed=1
        if (mode==2 && $3=="active" && $4!="exited") running=1
    }
    mode==1 && matches($1) && $2!="alias" {file[$1]=$2; names[$1]=1}
    mode==2 && matches($1) {
        if ($2=="not-found" && $3=="inactive") next
        if (product=="PostgreSQL" && $1=="postgresql.service" && $3=="active" && $4=="exited") {
            delete names[$1]; next
        }
        names[$1]=1; state[$1]=$3
        if ($2=="masked" && $3=="inactive") file[$1]="masked"
        else if ($2!="loaded" && $3!="failed" && $3!="active") state[$1]="unknown"
    }
    mode==3 {
        if (product=="PostgreSQL" && ($1=="pg:any" || $1=="pg:" branch)) running=1
        if (product=="Redis" && $1~/^(redis-server|redis-server-[0-9]+)$/) running=1
        if (product=="Memcached" && $1=="memcached") running=1
        if (product=="Firebird" && $1~/^(firebird|fbserver|fb_smp_server|fb_inet_server|fbguard)$/) running=1
        if (product~/^(MariaDB|MySQL|Percona Server)$/ && $1~/^(mysqld|mariadbd|mysqld-debug)$/) running=1
    }
    END {
        for (n in names) {
            if (state[n]=="failed") failed=1
            else if (state[n]=="active") running=1
            else if (state[n]!="" && state[n]!="inactive") unknown=1
            else if (file[n]~/^enabled(-runtime)?$/) {
                enabled=1
                if (n ~ /@/) instance=1
            }
            else if (file[n]=="disabled") disabled=1
            else if (file[n]~/^masked(-runtime)?$/) masked=1
            else unknown=1
        }
        if (failed) print "failed"
        else if (running && !instance) print "running"
        else if (enabled) print "stopped"
        else if (disabled && !unknown) print "disabled"
        else if (masked && !unknown) print "masked"
        else print "unknown"
    }' <<< "#files
$unit_files
#units
$unit_states
#ps
$daemons"
}

installed_alerts() {
    local ini=$1 today=$2 inventory=$3 branches product branch state title end
    local unit_files= unit_states= daemons= ready=0 multi_pg=0
    branches=$(lifecycle_branches "$ini" <<< "$inventory")
    if grep -qE '^(PostgreSQL|MySQL|MariaDB|Percona Server|Redis|Firebird|Memcached)[[:space:]]' <<< "$branches"; then
        if server_snapshot; then ready=1; fi
        if (( $(grep -c '^PostgreSQL' <<< "$branches") > 1 )); then multi_pg=1; fi
    fi
    while IFS=$'\t' read -r product branch; do
        [[ -n $product && -n $branch ]] || continue
        state=unknown
        case $product in
            PostgreSQL|MySQL|MariaDB|'Percona Server'|Redis|Firebird|Memcached)
                if (( ready )); then state=$(server_state "$product" "$branch") || state=unknown; fi ;;
        esac
        case $state in
            disabled|masked)
                title="${state^^}: $product $branch upstream support"
                if end=$(lifecycle_date "$ini" "$product" "$branch"); then
                    lifecycle_warning "$title" "$end" "$today" 180 30 dim
                else
                    echo "dim|$title: EOL unknown"
                fi
                continue ;;
            stopped) echo "yellow|$product $branch service is enabled but not running" ;;
            failed) echo "yellow|$product $branch service failed" ;;
        esac
        software_eol_alert "$ini" "$product" "$branch" "$product $branch upstream support" "$today"
    done <<< "$branches"
}

inventory_failure() {
    case "$1" in
        124) echo 'yellow|Software inventory timeout' ;;
        *) echo 'yellow|Software inventory unavailable' ;;
    esac
}

software_cache_fresh() {
    local file=$1 now=$2 stamp ttl=3600
    read -r stamp < "$file" || return 1
    [[ $stamp =~ ^[0-9]{10}$ ]] || return 1
    if grep -Fxq -e 'yellow|Software inventory timeout' -e 'yellow|Software inventory unavailable' "$file"; then
        ttl=300
    fi
    (( now >= 10#$stamp && now - 10#$stamp < ttl ))
}

collect() {
    local today os= release= inventory
    today=$(date +%F)
    read -r os release < <(os_pair) || :
    if inventory=$(lifecycle_inventory); then :
    else
        inventory_failure "$?"
        inventory=
    fi
    installed_alerts "$INI" "$today" "$inventory"
    java_alerts "$INI" "$today"
    jenkins_checks
    duplicati_checks
    web_checks
    return 0
}

main() {
    (( EUID == 0 )) || return 1
    umask 022
    install -d -m 0755 "$CACHE_ROOT" || return 1
    exec 9>"$CACHE_ROOT/software.lock" || return 1
    flock -w 8 9 || return 1
    local now file=$CACHE_ROOT/software.cache tmp
    now=$(date +%s)
    if [[ ${1:-} != --force && -f $file ]]; then
        if software_cache_fresh "$file" "$now"; then return 0; fi
    fi
    tmp=$(mktemp "$CACHE_ROOT/.software.XXXXXX") || return 1
    trap 'rm -f -- "$tmp"; trap - RETURN' RETURN
    [[ -s $INI && -s $RULES ]] || return 1
    printf '%s\n' "$now" > "$tmp" && collect 2>/dev/null | sort -u >> "$tmp" &&
        chmod 0644 "$tmp" && mv -fT -- "$tmp" "$file"
}
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then main "$@"; fi
