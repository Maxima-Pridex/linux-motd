#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
SRC=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
STATE=/etc/system-info
PROFILE=/etc/profile.d/system-info.sh
SERVICE=/etc/systemd/system/system-info.service
TIMER=/etc/systemd/system/system-info.timer
LANDSCAPE=/etc/update-motd.d/50-landscape-sysinfo
LANDSCAPE_LINK_BACKUP=$LANDSCAPE.system-info-disabled
DEFAULT=/usr/scripts/system-info
MARKER='# Managed by linux-system-info'
FILES=(common.sh system-info.sh collect-network-fs.sh install.sh README.md README.ru.md LICENSE VERSION)
[[ $EUID == 0 ]] || { echo 'Run this installer as root (sudo).'; exit 1; }
[[ $# -le 1 ]] || { echo 'Usage: install.sh [--uninstall]'; exit 2; }
case ${1:-} in ''|--uninstall) ;; *) echo 'Usage: install.sh [--uninstall]'; exit 2;; esac
for cmd in systemctl systemd-run flock sha256sum stat realpath install awk timeout; do command -v "$cmd" >/dev/null || { echo "Missing required command: $cmd" >&2; exit 1; }; done
[[ -d /run/systemd/system ]] || { echo 'A running systemd system is required.' >&2; exit 1; }

# Only root-controlled paths may contain code executed by root/profile.d.
trusted_path() {
    local p=$1 owner mode
    [[ $p == /* && $p != / && $p =~ ^/[a-zA-Z0-9._/\ -]+$ ]] || return 1
    while :; do
        if [[ -e $p || -L $p ]]; then
            [[ -d $p && ! -L $p ]] || return 1
            read -r owner mode < <(stat -c '%u %a' -- "$p")
            [[ $owner == 0 ]] && (( (8#$mode & 0022) == 0 )) || return 1
        fi
        [[ $p == / ]] && break
        p=${p%/*}; [[ -n $p ]] || p=/
    done
}
managed_or_absent() { [[ ! -e $1 && ! -L $1 ]] || { [[ -f $1 && ! -L $1 ]] && grep -Fxq "$MARKER" "$1"; }; }
write_managed() { local dest=$1 temp; temp=$(mktemp "${dest}.XXXXXX"); cat > "$temp"; chmod 0644 "$temp"; mv -fT -- "$temp" "$dest"; }
if [[ -e $STATE || -L $STATE ]]; then trusted_path "$STATE" || { echo "Unsafe installer state directory." >&2; exit 1; }; fi
if [[ -f $STATE/install-path && ! -L $STATE/install-path ]]; then
    IFS= read -r DEST < "$STATE/install-path"
    trusted_path "$DEST" || { echo 'Stored installation path is unsafe.' >&2; exit 1; }
else
    [[ ! -e $STATE/install-path && ! -L $STATE/install-path ]] || { echo "Unsafe installer state file." >&2; exit 1; }
    DEST=
fi
for f in "$PROFILE" "$SERVICE" "$TIMER"; do managed_or_absent "$f" || { echo "Refusing to overwrite an unmanaged file: $f" >&2; exit 1; }; done
if [[ ${1:-} == --uninstall ]]; then
    [[ -n $DEST ]] || { echo 'Not installed.'; exit 0; }
    systemctl disable --now system-info.timer || true
    systemctl stop --no-block system-info.service 'system-info-fs-*.service' || true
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
    rm -rf -- /run/system-info/cache
    for f in "${FILES[@]}"; do rm -f -- "$DEST/$f"; done
    rm -f -- "$STATE/install-path" "$STATE/landscape-mode" "$STATE/landscape-link"
    rmdir "$STATE" 2>/dev/null || true
    echo "Uninstalled. Configuration retained at $DEST/config.conf."
    exit 0
fi
if [[ -z $DEST ]]; then
    read -r -p "Installation directory [$DEFAULT]: " requested
    requested=${requested:-$DEFAULT}
    [[ $requested == /* ]] || { echo 'Use an absolute directory path.' >&2; exit 1; }
    DEST=$(realpath -m -- "$requested")
    trusted_path "$DEST" || { echo 'Use a root-owned, non-group/world-writable directory and safe path characters (letters, digits, spaces, . _ - /).' >&2; exit 1; }
    # Never replace files in a nonempty unrelated directory.
    if [[ -d $DEST && $DEST != "$SRC" ]]; then
        [[ -z $(find "$DEST" -mindepth 1 -maxdepth 1 ! -name config.conf -print -quit) ]] || { echo "Choose an empty dedicated directory: $DEST" >&2; exit 1; }
        [[ ! -L $DEST/config.conf ]] || { echo "Unsafe config.conf" >&2; exit 1; }
    fi
else echo "Using saved installation directory: $DEST"; fi
for f in "${FILES[@]}" config.conf; do [[ -f $SRC/$f && ! -L $SRC/$f ]] || { echo "Missing source file: $f" >&2; exit 1; }; done
for f in common.sh system-info.sh collect-network-fs.sh install.sh; do bash -n "$SRC/$f"; done
[[ -d $DEST ]] || install -d -m 0755 "$DEST"
[[ -d $STATE ]] || install -d -m 0755 "$STATE"
trusted_path "$STATE" || { echo "Unsafe installer state directory." >&2; exit 1; }
trusted_path "$DEST" || exit 1
for f in "${FILES[@]}"; do
    if [[ $f == *.sh ]]; then mode=0755; else mode=0644; fi
    if [[ $SRC != "$DEST" ]]; then
        tmp=$(mktemp "$DEST/.install.XXXXXX"); install -m "$mode" "$SRC/$f" "$tmp"; mv -fT -- "$tmp" "$DEST/$f"
    else chmod "$mode" "$DEST/$f"; chown root:root "$DEST/$f"; fi
done
if [[ ! -e $DEST/config.conf ]]; then install -m 0644 "$SRC/config.conf" "$DEST/config.conf"; fi
[[ -f $DEST/config.conf && ! -L $DEST/config.conf ]] || { echo 'Unsafe config.conf'; exit 1; }
chown root:root "$DEST/config.conf"; chmod 0644 "$DEST/config.conf"
source "$DEST/common.sh"
load_config "$DEST/config.conf"
printf '%s\n' "$DEST" | write_managed "$STATE/install-path"
# POSIX profile hook; no output from noninteractive shells, non-SSH, or remote commands.
write_managed "$PROFILE" <<PROFILE_EOF
$MARKER
case \$- in
    *i*)
        case \$0 in
            -*)
                if [ -n "\${SSH_TTY:-}" ] && [ -n "\${SSH_CONNECTION:-}" ] && [ -t 0 ] && [ -t 1 ] && [ -z "\${SYSTEM_INFO_SHOWN:-}" ]; then
                    SYSTEM_INFO_SHOWN=1
                    export SYSTEM_INFO_SHOWN
                    /bin/bash '$DEST/system-info.sh' --login || :
                fi
                ;;
        esac
        ;;
esac
PROFILE_EOF
write_managed "$SERVICE" <<SERVICE_EOF
$MARKER
[Unit]
Description=Dispatch Linux system-info network filesystem collectors
[Service]
Type=oneshot
ExecStart=/bin/bash "$DEST/collect-network-fs.sh"
TimeoutStartSec=60s
SERVICE_EOF
write_managed "$TIMER" <<TIMER_EOF
$MARKER
[Unit]
Description=Refresh Linux system-info network filesystem cache
[Timer]
OnBootSec=30s
OnUnitInactiveSec=${NETWORK_INTERVAL}s
AccuracySec=1s
Unit=system-info.service
[Install]
WantedBy=timers.target
TIMER_EOF
# Suppress only the Ubuntu system summary; retain other stock MOTD messages.
if [[ -L $LANDSCAPE ]]; then
    if [[ ! -e $LANDSCAPE_LINK_BACKUP && ! -L $LANDSCAPE_LINK_BACKUP ]]; then
        printf '1\n' | write_managed "$STATE/landscape-link"
        mv -T -- "$LANDSCAPE" "$LANDSCAPE_LINK_BACKUP"
    elif [[ -f $STATE/landscape-link && -L $LANDSCAPE_LINK_BACKUP && $(readlink "$LANDSCAPE") == "$(readlink "$LANDSCAPE_LINK_BACKUP")" ]]; then
        rm -- "$LANDSCAPE"
    else
        echo "Stock MOTD symlink could not be disabled safely: $LANDSCAPE" >&2
    fi
elif [[ -f $LANDSCAPE ]]; then
    if [[ ! -e $STATE/landscape-mode ]]; then stat -c '%a' "$LANDSCAPE" | write_managed "$STATE/landscape-mode"; fi
    chmod a-x "$LANDSCAPE"
fi
systemctl daemon-reload
systemctl enable --now system-info.timer
systemctl restart system-info.timer
systemctl start --no-block system-info.service
printf '\nInstalled: %s\nManual run: %s/system-info.sh\nUpdate: run install.sh from the new archive.\nUninstall: %s/install.sh --uninstall\n' "$DEST" "$DEST" "$DEST"
