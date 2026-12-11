#!/usr/bin/env bash
set -u
export LC_ALL=C
BASE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P) || exit 1
source "$BASE/common.sh"
load_config "$BASE/config.conf"
(( EUID == 0 )) || { echo 'This collector requires root.' >&2; exit 1; }

write_cache() {
    local key=$1 tmp; shift
    tmp=$(mktemp "$CACHE_ROOT/cache/.${key}.XXXXXX") || return 1
    printf '%s %s %s %s %s %s %s %s %s\n' "$@" > "$tmp" && chmod 0644 "$tmp" && mv -fT -- "$tmp" "$CACHE_ROOT/cache/$key" || { rm -f -- "$tmp"; return 1; }
}

worker() {
    local key=$1 i target= sig= check stats now ok status total used avail pct inode tmp
    [[ $key =~ ^[0-9a-f]{64}$ ]] || return 2
    # The lock fd is inherited by stat, so even a D-state child holds the lock.
    exec 9>"$CACHE_ROOT/locks/$key.lock" || return 1
    flock -n 9 || return 0
    read_mounts
    for i in "${!M_TARGET[@]}"; do
        [[ ${M_MODE[i]} == remote ]] || continue
        [[ $(mount_key "${M_TARGET[i]}") == "$key" ]] || continue
        target=${M_TARGET[i]}; sig=$(mount_sig "$target" "${M_SOURCE[i]}" "${M_TYPE[i]}" "${M_ID[i]}"); break
    done
    [[ -n $sig ]] || return 0
    now=$(date +%s)
    if read_cache "$CACHE_ROOT/cache/$key" "$sig"; then
        write_cache "$key" "$sig" "$C_OK" "$now" collecting "$C_TOTAL" "$C_USED" "$C_AVAIL" "$C_PCT" "$C_INODE" || return 1
    else
        write_cache "$key" "$sig" 0 "$now" collecting 0 0 0 0 -1 || return 1
    fi
    if stats=$(fs_stats "$target"); then
        read -r total used avail pct inode <<< "$stats"; status=ok
    else
        status=error; total=0; used=0; avail=0; pct=0; inode=-1
    fi
    now=$(date +%s); ok=0
    # Do not publish information for a mount that disappeared or changed identity.
    read_mounts; check=
    for i in "${!M_TARGET[@]}"; do
        [[ ${M_TARGET[i]} == "$target" && ${M_MODE[i]} == remote ]] || continue
        check=$(mount_sig "$target" "${M_SOURCE[i]}" "${M_TYPE[i]}" "${M_ID[i]}"); break
    done
    [[ $check == "$sig" ]] || return 0
    if [[ $status == ok ]]; then ok=$now
    elif read_cache "$CACHE_ROOT/cache/$key" "$sig"; then
        ok=$C_OK; total=$C_TOTAL; used=$C_USED; avail=$C_AVAIL; pct=$C_PCT; inode=$C_INODE
    fi
    write_cache "$key" "$sig" "$ok" "$now" "$status" "$total" "$used" "$avail" "$pct" "$inode"
}

if [[ ${1:-} == --worker ]]; then
    [[ $# == 2 ]] || exit 2
    worker "$2"; exit $?
fi
[[ $# == 0 ]] || exit 2
(( SHOW_NETWORK_FS )) || exit 0
install -d -m 0755 "$CACHE_ROOT" "$CACHE_ROOT/cache" || exit 1
install -d -m 0700 "$CACHE_ROOT/locks" || exit 1
read_mounts
for i in "${!M_TARGET[@]}"; do
    [[ ${M_MODE[i]} == remote ]] || continue
    key=$(mount_key "${M_TARGET[i]}")
    unit="system-info-fs-${key}.service"
    # Each mount has an independent transient unit, with a stable unit name.
    # --collect removes finished units; a blocked mount cannot delay another.
    if ! systemd-run --quiet --no-block --collect --unit="$unit" \
        --property=Type=oneshot --property=TimeoutStartSec=15s \
        --property=TimeoutStopSec=5s --property=KillMode=control-group \
        /bin/bash "$BASE/collect-network-fs.sh" --worker "$key"; then
        # Existing active/stopping units are expected for a stuck filesystem.
        systemctl is-active --quiet "$unit" || echo "Could not start worker: $unit" >&2
    fi
done
