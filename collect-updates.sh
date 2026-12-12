#!/usr/bin/env bash
# Inspect existing local package metadata only. Never refresh repositories.
set -u
export LC_ALL=C
BASE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P) || exit 1
source "$BASE/common.sh"
load_config "$BASE/config.conf"
(( EUID == 0 )) || exit 1
(( SHOW_UPDATES )) || exit 0
umask 022
install -d -m 0755 "$CACHE_ROOT" || exit 1
available=Unknown security=Unknown checked=Unknown updated=Unknown reboot=Unknown kept_back=N/A
os_id=$(awk -F= '$1=="ID" {gsub(/"/,"",$2);print $2;exit}' /etc/os-release)
if [[ $os_id == ubuntu ]]; then
    kept_back=$(unattended_kept_back /var/lib/unattended-upgrades/kept-back)
fi
if command -v apt-get >/dev/null && [[ -d /var/lib/apt/lists ]]; then
    if [[ -x /usr/lib/update-notifier/apt-check ]]; then
        if raw=$(timeout -k 2s 20s /usr/lib/update-notifier/apt-check 2>&1) && [[ $raw =~ ^([0-9]+)\;([0-9]+)$ ]]; then
            available=${BASH_REMATCH[1]}; security=${BASH_REMATCH[2]}
        fi
    elif command -v apt >/dev/null; then
        if raw=$(timeout -k 2s 20s apt list --upgradable 2>/dev/null); then
            available=$(awk '/\[upgradable from:/ {n++} END{print n+0}' <<< "$raw")
        fi
    fi
    # No success stamp means we cannot establish the last successful refresh.
    if [[ -f /var/lib/apt/periodic/update-success-stamp ]]; then
        checked=$(stat -c %Y /var/lib/apt/periodic/update-success-stamp 2>/dev/null || echo Unknown)
    fi
    # Only completed transactions containing Upgrade entries, including rotated logs.
    if command -v zcat >/dev/null; then
        shopt -s nullglob
        logs=(/var/log/apt/history.log /var/log/apt/history.log.*)
        if (( ${#logs[@]} )); then
            stamp=$(zcat -f -- "${logs[@]}" 2>/dev/null | awk '/^Start-Date:/ {up=0;bad=0} /^Upgrade:/ {up=1} /^Error:/ {bad=1} /^End-Date:/ {if(up && !bad){s=$0; sub(/^End-Date:[[:space:]]*/,"",s);gsub(/ +/," ",s);if(s>last)last=s}up=0} END{print last}')
            if [[ -n $stamp ]]; then updated=$(date -d "$stamp" +%s 2>/dev/null || echo Unknown); fi
        fi
    fi
elif command -v dnf >/dev/null; then
    dnf_local=(dnf -C -q --setopt=skip_if_unavailable=False)
    if raw=$(timeout -k 2s 20s "${dnf_local[@]}" repoquery --upgrades --qf '%{name}.%{arch}' 2>/dev/null); then
        available=$(awk 'NF && !seen[$0]++ {n++} END{print n+0}' <<< "$raw")
        if [[ $os_id == centos ]] && grep -qi 'Stream' /etc/os-release; then security=N/A
        elif [[ $os_id =~ ^(rhel|rocky|almalinux|fedora|ol)$ ]]; then
            if sec=$(timeout -k 2s 20s "${dnf_local[@]}" repoquery --upgrades --security --qf '%{name}.%{arch}' 2>/dev/null); then
                security=$(awk 'NF && !seen[$0]++ {n++} END{print n+0}' <<< "$sec")
            fi
        fi
    fi
    [[ $os_id != centos ]] || { if grep -qi Stream /etc/os-release; then security=N/A; fi; }
    # DNF has no portable successful-refresh stamp; do not pretend cache mtimes prove success.
    if raw=$(timeout -k 2s 10s "${dnf_local[@]}" history list 2>/dev/null); then
        stamp=$(awk -F'|' '{a=$4; b=$5; gsub(/[[:space:]]/,"",a); if((a ~ /(^|,)U(,|$)/ || a=="Upgrade") && b ~ /^[[:space:]]*[0-9]+[[:space:]]*$/){s=$3;gsub(/^[[:space:]]+|[[:space:]]+$/,"",s); print s;exit}}' <<< "$raw")
        if [[ -n $stamp ]]; then updated=$(date -d "$stamp" +%s 2>/dev/null || echo Unknown); fi
    fi
    if (( SHOW_REBOOT_REQUIRED )); then
        rc=0; timeout -k 2s 10s "${dnf_local[@]}" needs-restarting -r >/dev/null 2>&1 || rc=$?
        # rc=1 may also mean the plugin is missing; require explicit successful diagnostic output.
        if (( rc == 0 )); then reboot=No; fi
        if (( rc == 1 )); then
            rc=0; raw=$(timeout -k 2s 10s "${dnf_local[@]}" needs-restarting -r 2>/dev/null) || rc=$?
            if (( rc == 1 )) && [[ $raw == *'Reboot is required'* ]]; then reboot=Yes; fi
        fi
    fi
else
    available=N/A; security=N/A
fi
# Missing package metadata must not look like a verified zero.
if [[ $available =~ ^[0-9]+$ && $os_id =~ ^(ubuntu|debian|linuxmint)$ ]] && ! compgen -G '/var/lib/apt/lists/*Packages*' >/dev/null; then available=Unknown; security=Unknown; fi
for v in available security checked updated kept_back; do [[ ${!v} =~ ^([0-9]{1,12}|Unknown|N/A)$ ]] || printf -v "$v" Unknown; done
tmp=$(mktemp "$CACHE_ROOT/.updates.XXXXXX") || exit 1
trap 'rm -f -- "$tmp"' EXIT
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date +%s)" "$available" "$security" "$checked" "$updated" "$reboot" "$kept_back" > "$tmp"
chmod 0644 "$tmp" && mv -fT -- "$tmp" "$CACHE_ROOT/updates.cache"
