#!/usr/bin/env bash
# No root, external repositories, systemd or writes to system directories.
set -euo pipefail
cd "$(dirname "$0")/.."
source ./common.sh
source ./admin-common.sh
d=$(mktemp -d)
trap 'rm -rf -- "$d"' EXIT
trap 'echo "Failed at line $LINENO" >&2' ERR
for pair in 21.3:2027 22.2:2029 27:2031; do
    printf 'ID=linuxmint\nVERSION_ID="%s"\nUBUNTU_CODENAME=resolute\n' "${pair%:*}" > "$d/os"
    [[ $(os_support_date "$d/os" "$d" data/lifecycle.ini) == "${pair#*:}-04-30" ]]
done
cat > "$d/mounts" <<'MOUNTS'
1 0 8:1 / / rw - ext4 /dev/sda rw
2 1 0:2 / /run/user/1000/gvfs rw - fuse.gvfsd-fuse gvfsd-fuse rw
3 1 0:3 / /run/user/1000/doc rw - fuse.portal portal rw
4 1 0:4 / /tmp/FreeRDP.2731.0xabc rw - fuse /dev/fuse rw
5 1 0:5 / /mnt/disk rw - fuse /dev/fuse rw
6 1 0:6 / /mnt/ssh rw - fuse.sshfs remote rw
7 4 8:2 / /tmp/FreeRDP.2731.0xabc/child rw - ext4 /dev/sdb rw
MOUNTS
read_mounts "$d/mounts"
[[ ${M_TARGET[*]} == '/ /mnt/disk /mnt/ssh' ]]
echo 'OK Mint lifecycle and desktop mounts'

touch "$d/enabled"
motd_unit_snapshot() {
    printf 'Id=mintupdate-automation-upgrade.timer\nActiveState=%s\nLoadState=loaded\nTriggers=mintupdate-automation-upgrade.service\nNextElapseUSecRealtime=Tue 2026-12-29 21:29:55 MSK\n\n' "$state"
    printf 'Id=%s\nLoadState=loaded\nActiveState=inactive\n\n' apt-daily.timer apt-daily-upgrade.timer
}
state=active
[[ $(motd_update_schedule "$d/os" "$d/enabled") == 'Enabled (2026-12-29 21:29)' ]]
[[ $(motd_update_schedule "$d/os" "$d/no-flag") == Disabled ]]
state=failed
[[ $(motd_update_schedule "$d/os" "$d/enabled") == 'Timer failed' ]]
state=inactive
[[ $(motd_update_schedule "$d/os" "$d/enabled") == Disabled ]]
echo 'OK Mint flag, next run, failure and inactive timer'

MOTD_APT_DIR=$d/hooks
MOTD_STAMP_DIR=$d/periodic
mkdir "$MOTD_APT_DIR" "$MOTD_STAMP_DIR"
hook=$MOTD_APT_DIR/99linux-motd
native=$MOTD_APT_DIR/15update-stamp
stamp=$MOTD_STAMP_DIR/linux-motd-update-success-stamp
trusted_path() { [[ $1 == "$d/"* ]]; }
os_release_value() { echo "$os"; }
dpkg-query() {
    [[ $pkg == installed ]] || return 1
    if [[ $1 == -W ]]; then echo installed; else echo "update-notifier-common: $native"; fi
}
printf 'Dir::Etc::Parts "%s";\nDir::Etc::main "/dev/null";\n' "$MOTD_APT_DIR" > "$d/apt.conf"
export APT_CONFIG="$d/apt.conf"
pkg=missing
os=rocky
[[ $(motd_apt_hook_plan 1) == none ]]
for os in ubuntu debian linuxmint; do [[ $(motd_apt_hook_plan 1) == add ]]; done
echo 'APT::Update::Post-Invoke-Success {"touch /var/lib/apt/periodic/update-success-stamp 2>/dev/null || true";};' > "$native"
motd_sync_apt_hook 1
[[ $(motd_apt_hook_plan 1) == unchanged ]]
apt-config dump | grep 'linux-motd-update-success-stamp'
touch -d @1000 "$MOTD_STAMP_DIR/update-stamp"
touch -d @2000 "$stamp"
[[ $(apt_check_stamp "$MOTD_STAMP_DIR") == '2000 native' ]]
touch -d 'tomorrow' "$stamp"
[[ $(apt_check_stamp "$MOTD_STAMP_DIR") == '1000 native' ]]
pkg=installed
[[ $(motd_native_stamp_status) == active ]]
motd_sync_apt_hook 1
[[ ! -e $hook && ! -e $stamp && -f $native ]]
[[ $(motd_apt_hook_plan 1) == none ]]
: > "$native"
[[ $(motd_native_stamp_status) == disabled && $(motd_apt_hook_plan 1) == none ]]
pkg=missing
motd_sync_apt_hook 1
echo '// customized' >> "$hook"
[[ $(motd_apt_hook_plan 1) == change ]]
motd_sync_apt_hook 1
cmp "$hook" <(motd_apt_hook_text)
echo "// customized" >> "$hook"
motd_sync_apt_hook 0
[[ ! -e $hook ]]
echo 'OK APT hook installation, timestamps, migration, local edits and removal'
ln -s "$native" "$hook"
[[ $(motd_apt_hook_plan 1) == unsafe ]]
[[ $(motd_apt_hook_plan 0) == unsafe ]]
echo "OK symlink protection"
