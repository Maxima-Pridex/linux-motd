#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
for f in *.sh; do bash -n "$f"; done
grep -Fxq 'DEFAULT=/opt/linux-motd' install.sh
source ./common.sh
validate_config ./config.conf
load_config ./config.conf
[[ $NETWORK_INTERVAL == 300 && $SHOW_BARS == 0 ]]
tmp=$(mktemp -d); trap 'rm -rf -- "$tmp"' EXIT
cat > "$tmp/mountinfo" <<'MOUNTS'
20 1 8:1 / / rw - ext4 /dev/sda1 rw
21 20 8:2 / /data rw - xfs /dev/sdb1 rw
22 20 0:40 / /cloud\040files rw - fuse.davfs https://example.invalid/webdav rw
23 20 0:41 / /backup rw - cifs //server/share rw
24 20 0:42 / /nfs rw - nfs4 server:/export rw
25 20 0:43 / /auto rw - autofs systemd-1 rw
26 25 8:3 / /auto/hidden rw - ext4 /dev/sdc1 rw
27 22 8:4 / /cloud\040files/local rw - xfs /dev/sdd1 rw
28 20 0:44 / /var/lib/docker/overlay2/abc rw - overlay overlay rw
29 20 7:0 / /snap/pkg/1 ro - squashfs /dev/loop0 ro
30 20 0:45 / /run rw - tmpfs tmpfs rw
31 20 0:46 / /opaque rw - fuse generic rw
MOUNTS
read_mounts "$tmp/mountinfo"
[[ ${#M_TARGET[@]} == 7 ]]
[[ ${M_TARGET[2]} == '/cloud files' && ${M_MODE[2]} == remote ]]
[[ ${M_TYPE[3]} == cifs && ${M_TYPE[4]} == nfs4 ]]
[[ ${M_MODE[5]} == remote && ${M_MODE[6]} == remote ]]
[[ ${M_MODE[0]} == local && ${M_MODE[1]} == local ]]
sig=$(mount_sig '/cloud files' https://example.invalid/webdav fuse.davfs '22:0:40:/')
key=$(mount_key '/cloud files')
[[ $key =~ ^[0-9a-f]{64}$ && $sig =~ ^[0-9a-f]{64}$ ]]
printf '%s 100 101 ok 1000 800 200 80 10\n' "$sig" > "$tmp/cache"
read_cache "$tmp/cache" "$sig"; [[ $C_PCT == 80 && $C_OK == 100 ]]
! read_cache "$tmp/cache" wrong
printf '%s 0 101 collecting 0 0 0 0 -1\n' "$sig" > "$tmp/cache"
read_cache "$tmp/cache" "$sig"; [[ $C_STATUS == collecting ]]
printf '%s 0 101 ok 0 0 0 999 -1\n' "$sig" > "$tmp/cache"
! read_cache "$tmp/cache" "$sig"
read -r total used avail pct inode < <(fs_stats /)
(( total > 0 && used >= 0 && avail >= 0 && pct <= 100 ))
LC_ALL=C ./linux-motd.sh > "$tmp/output"
grep -Fq "Linux MOTD v$(cat VERSION)" "$tmp/output"; grep -q '^RAM' "$tmp/output"
[[ -z $(./linux-motd.sh --login) ]]
for columns in 40 60 80 100 120 160; do
    COLUMNS=$columns LC_ALL=C bash ./linux-motd.sh > "$tmp/output"
    grep -q 'Free' "$tmp/output"
    grep -q 'System updates' "$tmp/output"
    grep -q '^Network:' "$tmp/output"
    ! grep -E '^Linux MOTD .* \| ' "$tmp/output"
    ! grep -Eq '^[[:space:]]*-{8,}$|^[[:space:]]*RAM.*[█░#]{3,}' "$tmp/output"
    if (( columns >= 80 )); then
        awk '/^OS:.*Kernel:/ {k=index($0,"Kernel:")} /^Resources.*Use/ {u=index($0,"Use")} /^Available:.*Security:/ {s=index($0,"Security:")} END {if(k && u && k!=u || k && s && k!=s)exit 1}' "$tmp/output"
    fi
    awk -v width="$columns" 'length($0)>width {if ($0 !~ /^(CPU:|https:|Linux MOTD)/) exit 1}' "$tmp/output"
done
printf 'WARN_PERCENT=99\nCRIT_PERCENT=90\n' > "$tmp/invalid"
if validate_config "$tmp/invalid" 2>/dev/null; then exit 1; fi
printf 'SHOW_UPDATES=2\n' > "$tmp/invalid"
if validate_config "$tmp/invalid" 2>/dev/null; then exit 1; fi
printf 'PASS: syntax, config, mount filtering, remote classification, cache validation, filesystem stats, manual output, noninteractive login guard.\n'
bash tests/bitrix-menu-test.sh
bash tests/layout-test.sh

bash tests/motd-integration-test.sh

bash tests/updates-test.sh

bash tests/schedule-test.sh
bash tests/os-support-test.sh
bash tests/lifecycle-test.sh
bash tests/installer-yes-test.sh

bash tests/all-users-test.sh
bash tests/software-test.sh
bash tests/data-test.sh
bash tests/zram-test.sh
