#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
SRC=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
STATE=/etc/linux-motd
PROFILE=/etc/profile.d/linux-motd.sh
SERVICE=/etc/systemd/system/linux-motd.service
TIMER=/etc/systemd/system/linux-motd.timer
LANDSCAPE=/etc/update-motd.d/50-landscape-sysinfo
LANDSCAPE_LINK_BACKUP=$LANDSCAPE.linux-motd-disabled
DEFAULT=/usr/scripts/linux-motd
MARKER='# Managed by linux-motd'
FILES=(common.sh linux-motd.sh collect-network-fs.sh install.sh README.md README.ru.md LICENSE VERSION)
[[ $EUID == 0 ]] || { echo 'Run this installer as root (sudo).'; exit 1; }
[[ $# -le 1 ]] || { echo 'Usage: install.sh [--local|--uninstall]'; exit 2; }
case ${1:-} in ''|--local|--uninstall) ;; *) echo 'Usage: install.sh [--local|--uninstall]'; exit 2;; esac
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
# The repository is saved separately from runtime settings. An explicit override
# supports renamed repositories and private mirrors with a public GitHub URL.
REPOSITORY=${LINUX_MOTD_REPOSITORY:-}
if [[ -z $REPOSITORY && -e $STATE/repository ]]; then
    [[ -f $STATE/repository && ! -L $STATE/repository && $(stat -c %u -- "$STATE/repository") == 0 ]] || { echo 'Unsafe repository state.' >&2; exit 1; }
    IFS= read -r REPOSITORY < "$STATE/repository"
fi
REPOSITORY=${REPOSITORY:-Maxima-Pridex/linux-motd}
[[ $REPOSITORY =~ ^[A-Za-z0-9][A-Za-z0-9._-]*/[A-Za-z0-9][A-Za-z0-9._-]*$ && ${REPOSITORY##*/} != *.git ]] || { echo 'Invalid GitHub repository (expected owner/name).' >&2; exit 1; }
for f in "$PROFILE" "$SERVICE" "$TIMER"; do managed_or_absent "$f" || { echo "Refusing to overwrite an unmanaged file: $f" >&2; exit 1; }; done
# Avoid two login hooks/timers and conflicting ownership of Ubuntu's MOTD.
# Preview installations under the former name must be uninstalled first.
if [[ ${1:-} != --uninstall && ( -e /etc/system-info/install-path || -e /etc/profile.d/system-info.sh || -e /etc/systemd/system/system-info.timer ) ]]; then
    echo 'Legacy linux-system-info installation detected. Uninstall it using its original install.sh --uninstall first; retain config.conf for reuse.' >&2
    exit 1
fi
if [[ ${1:-} == --uninstall ]]; then
    [[ -n $DEST ]] || { echo 'Not installed.'; exit 0; }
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
fi
# A standalone installer or the installed copy fetches the latest main archive.
# An extracted source tree is installed locally, including offline upgrades.
# The downloaded installer runs in --local mode, so it can migrate its own files
# without recursively downloading itself. The parent owns temporary cleanup.
if [[ ${1:-} != --local ]]; then
    complete=1
    for f in "${FILES[@]}" config.conf; do
        [[ -f $SRC/$f && ! -L $SRC/$f ]] || complete=0
    done
    if [[ $complete == 0 || ( -n $DEST && $SRC == "$DEST" ) ]]; then
        for cmd in curl tar; do command -v "$cmd" >/dev/null || { echo "Missing required command for GitHub download: $cmd" >&2; exit 1; }; done
        umask 077
        WORK=$(mktemp -d)
        trap 'rm -rf -- "$WORK"' EXIT
        trap 'exit 130' INT
        trap 'exit 143' TERM
        archive=$WORK/source.tar.gz
        source_dir=$WORK/source
        mkdir "$source_dir"
        URL=https://github.com/$REPOSITORY/archive/refs/heads/main.tar.gz
        echo "Downloading $URL"
        curl --disable --fail --location --silent --show-error --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 120 --retry 2 --retry-max-time 150 -H 'Cache-Control: no-cache' -o "$archive" "$URL" || { echo 'Download failed; installation unchanged.' >&2; exit 1; }
        tar -tzf "$archive" > "$WORK/members"
        prefix=${REPOSITORY##*/}-main/
        # Read only safe top-level entries as bytes, never extract archive paths,
        # symlinks, hardlinks or special files into the filesystem. Future root
        # files are available to the freshly downloaded installer automatically.
        declare -A seen=()
        while IFS= read -r member; do
            [[ $member == "$prefix"* ]] || continue
            name=${member#"$prefix"}
            [[ $name =~ ^[A-Za-z0-9_][A-Za-z0-9._-]*$ ]] || continue
            [[ ! ${seen[$name]+x} ]] || { echo "Duplicate archive member: $name" >&2; exit 1; }
            seen[$name]=1
            tar -xOzf "$archive" -- "$member" > "$source_dir/$name"
        done < "$WORK/members"
        for f in "${FILES[@]}" config.conf; do
            [[ -s $source_dir/$f ]] || { echo "Missing/empty downloaded file: $f" >&2; exit 1; }
        done
        for f in common.sh linux-motd.sh collect-network-fs.sh install.sh; do bash -n "$source_dir/$f"; done
        if [[ -n $DEST ]]; then
            printf '\n===== AVAILABLE UPDATE =====\nInstalled: %s\nDownloaded: %s\n' "$(cat "$DEST/VERSION" 2>/dev/null || echo unknown)" "$(cat "$source_dir/VERSION")"
            changed=0
            # Compare the installer too, even if VERSION was not bumped.
            for f in "${FILES[@]}"; do
                if [[ ! -f $DEST/$f ]]; then printf '  ADDED      %s\n' "$f"; changed=1
                elif ! cmp -s -- "$source_dir/$f" "$DEST/$f"; then printf '  CHANGED    %s\n' "$f"; changed=1
                else printf '  UNCHANGED  %s\n' "$f"; fi
            done
            if (( ! changed )) && [[ -f $DEST/config.conf && -f $PROFILE && -f $SERVICE && -f $TIMER && -f $STATE/repository && $(cat "$STATE/repository") == "$REPOSITORY" ]]; then
                echo 'Already up to date. No files changed.'; exit 0
            fi
            printf 'Configuration and installation directory will be retained.\n'
            read -r -p 'Apply the planned update? [y/N]: ' answer || exit 1
            [[ $answer =~ ^([yY]|[yY][eE][sS])$ ]] || { echo 'Cancelled.'; exit 0; }
        fi
        umask 022
        LINUX_MOTD_REPOSITORY=$REPOSITORY bash "$source_dir/install.sh" --local
        exit 0
    fi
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
for f in common.sh linux-motd.sh collect-network-fs.sh install.sh; do bash -n "$SRC/$f"; done
# Validate the existing configuration before replacing any installed code.
if [[ -e $DEST/config.conf || -L $DEST/config.conf ]]; then
    [[ -f $DEST/config.conf && ! -L $DEST/config.conf && $(stat -c '%u:%h' -- "$DEST/config.conf") == 0:1 ]] || { echo 'Unsafe config.conf' >&2; exit 1; }
    cfg=$DEST/config.conf
else cfg=$SRC/config.conf; fi
( source "$SRC/common.sh"; load_config "$cfg" )
for f in "${FILES[@]}"; do
    [[ ! -L $DEST/$f && ( ! -e $DEST/$f || -f $DEST/$f ) ]] || { echo "Unsafe target: $DEST/$f" >&2; exit 1; }
done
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
printf '%s\n' "$REPOSITORY" | write_managed "$STATE/repository"
# POSIX profile hook; no output from noninteractive shells, non-SSH, or remote commands.
write_managed "$PROFILE" <<PROFILE_EOF
$MARKER
case \$- in
    *i*)
        case \$0 in
            -*)
                if [ -n "\${SSH_TTY:-}" ] && [ -n "\${SSH_CONNECTION:-}" ] && [ -t 0 ] && [ -t 1 ] && [ -z "\${LINUX_MOTD_SHOWN:-}" ]; then
                    LINUX_MOTD_SHOWN=1
                    export LINUX_MOTD_SHOWN
                    /bin/bash '$DEST/linux-motd.sh' --login || :
                fi
                ;;
        esac
        ;;
esac
PROFILE_EOF
write_managed "$SERVICE" <<SERVICE_EOF
$MARKER
[Unit]
Description=Dispatch linux-motd network filesystem collectors
[Service]
Type=oneshot
ExecStart=/bin/bash "$DEST/collect-network-fs.sh"
TimeoutStartSec=60s
SERVICE_EOF
write_managed "$TIMER" <<TIMER_EOF
$MARKER
[Unit]
Description=Refresh linux-motd network filesystem cache
[Timer]
OnBootSec=30s
OnUnitInactiveSec=${NETWORK_INTERVAL}s
AccuracySec=1s
Unit=linux-motd.service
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
systemctl enable --now linux-motd.timer
systemctl restart linux-motd.timer
systemctl start --no-block linux-motd.service
printf '\nInstalled: %s\nManual run: %s/linux-motd.sh\nUpdate: sudo bash %s/install.sh\nLocal reconfigure: sudo bash %s/install.sh --local\nUninstall: sudo bash %s/install.sh --uninstall\n' "$DEST" "$DEST" "$DEST" "$DEST" "$DEST"
