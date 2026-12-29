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
available=Unknown security=Unknown checked=Unknown updated=Unknown reboot=Unknown kept_back=N/A newer_kernel=N/A kernel_state=Unknown check_source=Unknown
os_id=$(awk -F= '$1=="ID" {gsub(/"/,"",$2);print $2;exit}' /etc/os-release)
if [[ $os_id == ubuntu ]]; then
    kept_back=$(unattended_kept_back /var/lib/unattended-upgrades/kept-back)
fi
if command -v apt-get >/dev/null && [[ -d /var/lib/apt/lists ]]; then
    if [[ $os_id != linuxmint && -x /usr/lib/update-notifier/apt-check ]]; then
        if raw=$(timeout -k 2s 20s /usr/lib/update-notifier/apt-check 2>&1) && [[ $raw =~ ^([0-9]+)\;([0-9]+)$ ]]; then
            available=${BASH_REMATCH[1]}; security=${BASH_REMATCH[2]}
        fi
    fi
    if [[ $available == Unknown ]]; then
        codename=$(awk -F= '$1=="VERSION_CODENAME" {gsub(/"/,"",$2);print $2;exit}' /etc/os-release)
        if [[ $os_id == linuxmint ]]; then codename=$(os_release_value /etc/os-release UBUNTU_CODENAME); fi
        if raw=$(apt_local_counts "$os_id" "$codename" 2>/dev/null) && [[ $raw =~ ^([0-9]+)\;([0-9]+|Unknown)$ ]]; then
            available=${BASH_REMATCH[1]}; security=${BASH_REMATCH[2]}
        fi
    fi
    if [[ $available == Unknown ]] && command -v apt >/dev/null; then
        if raw=$(timeout -k 2s 20s apt list --upgradable 2>/dev/null); then
            available=$(awk '/\[upgradable from:/ {n++} END{print n+0}' <<< "$raw")
        fi
    fi
    read -r checked check_source <<< "$(apt_check_stamp || echo 'Unknown Unknown')"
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
    read -r checked check_source <<< "$(dnf_check_stamp || echo 'Unknown Unknown')"
    updated=$(dnf_last_upgrade "${dnf_local[@]}" || echo Unknown)
    if (( SHOW_REBOOT_REQUIRED )); then
        rc=0; raw=$(timeout -k 1s 8s "${dnf_local[@]}" needs-restarting -r 2>/dev/null) || rc=$?
        # rc=1 may also mean the plugin is missing; require explicit diagnostic output.
        if (( rc == 0 )); then reboot=No; fi
        if (( rc == 1 )) && [[ $raw == *'Reboot is required'* ]]; then reboot=Yes; fi
        boot=$(awk '$1=="btime" {print $2; exit}' /proc/stat)
        read -r newer_kernel kernel_state <<< "$(rpm_kernel_status "$(uname -r)" "$boot" || echo 'N/A Unknown')"
    fi
else
    available=N/A; security=N/A
fi
# Missing package metadata must not look like a verified zero.
if [[ $available =~ ^[0-9]+$ && $os_id =~ ^(ubuntu|debian|linuxmint)$ ]] && ! compgen -G '/var/lib/apt/lists/*Packages*' >/dev/null; then available=Unknown; security=Unknown; fi
for v in available security checked updated kept_back; do [[ ${!v} =~ ^([0-9]{1,12}|Unknown|N/A)$ ]] || printf -v "$v" Unknown; done
tmp=$(mktemp "$CACHE_ROOT/.updates.XXXXXX") || exit 1
trap 'rm -f -- "$tmp"' EXIT
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date +%s)" "$available" "$security" "$checked" "$updated" "$reboot" "$kept_back" "$newer_kernel" "$kernel_state" "$check_source" > "$tmp"
chmod 0644 "$tmp" && mv -fT -- "$tmp" "$CACHE_ROOT/updates.cache"
