#!/usr/bin/env bash
set -euo pipefail
if (( EUID != 0 )); then
    command -v sudo >/dev/null || { echo 'sudo unavailable. Run as root.' >&2; exit 1; }
    exec sudo -- /bin/bash -- "${BASH_SOURCE[0]}" "$@"
fi
BASE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
[[ $# == 0 ]] || exit 2
source "$BASE/admin-common.sh"
admin_init
read -r -p 'Uninstall linux-motd? [y/N]: ' answer
[[ $answer =~ ^([yY]|[yY][eE][sS])$ ]] || exit 0
    [[ -n $DEST ]] || { echo 'Not installed.'; exit 0; }
    trusted_path "$DEST/data" || exit 1
    motd_sync_apt_hook 0
    bitrix_restore
    stock_extra restore 90-updates-available
    stock_extra restore 98-reboot-required
    stock_extra restore 92-unattended-upgrades
    if [[ -f $SNAP_TIMER ]]; then systemctl disable --now linux-motd-snapshot.timer; fi
    if [[ -f $SNAP_SERVICE ]]; then systemctl stop linux-motd-snapshot.service; fi
    rm -f -- "$SNAP_TIMER" "$SNAP_SERVICE" /run/linux-motd/summary.cache
    if [[ -f $UP_TIMER ]]; then systemctl disable --now linux-motd-updates.timer; fi
    if [[ -f $UP_SERVICE ]]; then systemctl stop --no-block linux-motd-updates.service; fi
    rm -f -- "$UP_TIMER" "$UP_SERVICE" /run/linux-motd/updates.cache
    systemctl disable --now linux-motd.timer || true
    systemctl stop linux-motd.service || true
    systemctl stop --no-block 'linux-motd-fs-*.service' || true
    rm -f -- "$PROFILE" "$SERVICE" "$TIMER"
    stock_landscape restore
    stock_presentation restore
    systemctl daemon-reload
    # Do not unlink locks: a D-state worker may still hold one. They vanish on reboot.
    rm -rf -- /run/linux-motd/cache
    for f in "${FILES[@]}"; do rm -f -- "$DEST/$f"; done
    rmdir "$DEST/data" 2>/dev/null || true
    rm -f -- /run/linux-motd/software.cache
    rm -f -- "$STATE/install-path" "$STATE/repository" "$STATE/update.ini"
    rmdir "$STATE" 2>/dev/null || true
    rm -f -- "$DEST/os-support.ini"
    echo "Uninstalled. Configuration retained at $DEST/config.conf."
    exit 0
