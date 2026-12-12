#!/usr/bin/env bash
set -euo pipefail
BASE=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
[[ $# == 0 ]] || exit 2
source "$BASE/admin-common.sh"
admin_init
read -r -p 'Uninstall linux-motd? [y/N]: ' answer
[[ $answer =~ ^([yY]|[yY][eE][sS])$ ]] || exit 0
    [[ -n $DEST ]] || { echo 'Not installed.'; exit 0; }
    bitrix_restore
    stock_extra restore 90-updates-available
    stock_extra restore 98-reboot-required
    if [[ -f $UP_TIMER ]]; then systemctl disable --now linux-motd-updates.timer; fi
    if [[ -f $UP_SERVICE ]]; then systemctl stop --no-block linux-motd-updates.service; fi
    rm -f -- "$UP_TIMER" "$UP_SERVICE" /run/linux-motd/updates.cache
    systemctl disable --now linux-motd.timer || true
    systemctl stop --no-block linux-motd.service 'linux-motd-fs-*.service' || true
    rm -f -- "$PROFILE" "$SERVICE" "$TIMER"
    if [[ -f $STATE/landscape-mode && -f $LANDSCAPE && ! -L $LANDSCAPE ]]; then
        read -r mode < "$STATE/landscape-mode"; [[ $mode =~ ^[0-7]{3,4}$ ]] && chmod "$mode" "$LANDSCAPE"
    fi
    if [[ -f $STATE/landscape-link ]]; then
        if [[ -L $LANDSCAPE_LINK_BACKUP && ! -e $LANDSCAPE && ! -L $LANDSCAPE ]]; then
            mv -T -- "$LANDSCAPE_LINK_BACKUP" "$LANDSCAPE"
        elif [[ -L $LANDSCAPE_LINK_BACKUP ]]; then
            echo "Stock MOTD path already exists; saved symlink retained: $LANDSCAPE_LINK_BACKUP" >&2
        fi
    fi
    systemctl daemon-reload
    # Do not unlink locks: a D-state worker may still hold one. They vanish on reboot.
    rm -rf -- /run/linux-motd/cache
    for f in "${FILES[@]}"; do rm -f -- "$DEST/$f"; done
    rm -f -- "$STATE/install-path" "$STATE/landscape-mode" "$STATE/landscape-link" "$STATE/repository"
    rmdir "$STATE" 2>/dev/null || true
    echo "Uninstalled. Configuration retained at $DEST/config.conf."
    exit 0
