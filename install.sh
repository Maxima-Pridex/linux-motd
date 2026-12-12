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
DEFAULT=/opt/linux-motd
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
# BEGIN BitrixVM integration (also exercised against temporary test fixtures).
BITRIX_PROFILE=/root/.bash_profile
BITRIX_MENU=/root/menu.sh
BITRIX_STATE=$STATE/bitrix-menu-original
BITRIX_PREFIX='# linux-motd: disabled BitrixVM menu: '
bitrix_safe_file() {
    local owner mode links
    [[ -f $1 && ! -L $1 ]] || return 1
    read -r owner mode links < <(stat -c '%u %a %h' -- "$1") || return 1
    [[ $owner == "$EUID" && $links == 1 ]] && (( (8#$mode & 0022) == 0 ))
}
# Recognize only the standard BitrixVM #menu block, not arbitrary shell code.
bitrix_active_lines() {
    awk 'prev ~ /^[[:blank:]]*#menu[[:blank:]]*$/ && $0 ~ /^[[:blank:]]*(~\/menu\.sh|\/root\/menu\.sh)[[:blank:]]*$/ {print NR} {prev=$0}' "$BITRIX_PROFILE"
}
bitrix_marked_lines() {
    awk -v line="$1" 'prev ~ /^[[:blank:]]*#menu[[:blank:]]*$/ && $0 == line {print NR} {prev=$0}' "$BITRIX_PROFILE"
}
bitrix_hash() { sha256sum -- "$1" | cut -d ' ' -f 1; }
# Replace exactly one line, keep the rest byte-for-byte, preserve metadata
# (including SELinux context), validate the shell syntax, and check for edits.
bitrix_replace_line() {
    local number=$1 action=$2 expected=$3 tmp
    bitrix_safe_file "$BITRIX_PROFILE" || return 1
    [[ $(bitrix_hash "$BITRIX_PROFILE") == "$expected" ]] || return 1
    tmp=$(mktemp "${BITRIX_PROFILE}.linux-motd.XXXXXX") || return 1
    if ! cp -a -- "$BITRIX_PROFILE" "$tmp"; then rm -f -- "$tmp"; return 1; fi
    case $action in
        disable) sed "${number}s/^/$BITRIX_PREFIX/" "$BITRIX_PROFILE" > "$tmp" || { rm -f -- "$tmp"; return 1; };;
        restore) sed "${number}s/^$BITRIX_PREFIX//" "$BITRIX_PROFILE" > "$tmp" || { rm -f -- "$tmp"; return 1; };;
        *) rm -f -- "$tmp"; return 1;;
    esac
    if ! bash -n "$tmp" || ! bitrix_safe_file "$BITRIX_PROFILE" || [[ $(bitrix_hash "$BITRIX_PROFILE") != "$expected" ]] || ! mv -fT -- "$tmp" "$BITRIX_PROFILE"; then
        rm -f -- "$tmp"; return 1
    fi
}
bitrix_disable_offer() {
    local number original answer expected saved
    [[ -f $BITRIX_MENU && -f $BITRIX_PROFILE ]] || return 0
    if ! bitrix_safe_file "$BITRIX_PROFILE"; then
        echo 'WARNING: Unsafe BitrixVM login profile; menu left unchanged.' >&2; return 0
    fi
    expected=$(bitrix_hash "$BITRIX_PROFILE") || return 1
    number=$(bitrix_active_lines) || return 1
    [[ -n $number ]] || return 0
    if [[ ! $number =~ ^[0-9]+$ ]]; then
        echo 'WARNING: Multiple BitrixVM menu calls; profile left unchanged.' >&2; return 0
    fi
    if [[ -e $BITRIX_STATE || -L $BITRIX_STATE ]]; then
        echo 'WARNING: A saved BitrixVM menu change already exists; active menu left unchanged.' >&2; return 0
    fi
    original=$(sed -n "${number}p" "$BITRIX_PROFILE") || return 1
    printf '\nBitrixVM automatic login menu detected.\n'
    read -r -p 'Disable BitrixVM automatic menu startup? [y/N]: ' answer || answer=
    [[ $answer =~ ^([yY]|[yY][eE][sS])$ ]] || { echo 'BitrixVM menu left unchanged.'; return 0; }
    # Save the original line before modifying the profile. A failed/interrupted
    # change cannot cause restoration of an unrelated line.
    saved=$(mktemp "$STATE/.bitrix-menu.XXXXXX") || return 1
    if ! printf '%s\n' "$original" > "$saved" || ! mv -nT -- "$saved" "$BITRIX_STATE" || [[ -e $saved ]]; then
        rm -f -- "$saved"; echo 'WARNING: Could not save menu state; profile left unchanged.' >&2; return 0
    fi
    if bitrix_replace_line "$number" disable "$expected"; then
        echo 'BitrixVM automatic menu disabled. Manual run: /root/menu.sh'
    else
        rm -f -- "$BITRIX_STATE"
        echo 'WARNING: Could not safely disable BitrixVM menu; profile left unchanged.' >&2
    fi
}
bitrix_restore() {
    local original number expected
    [[ -e $BITRIX_STATE || -L $BITRIX_STATE ]] || return 0
    if ! bitrix_safe_file "$BITRIX_STATE"; then
        echo 'WARNING: Unsafe saved BitrixVM menu state; profile left unchanged.' >&2; return 0
    fi
    IFS= read -r original < "$BITRIX_STATE" || return 1
    if [[ ! $original =~ ^[[:blank:]]*(~/menu\.sh|/root/menu\.sh)[[:blank:]]*$ ]] || ! bitrix_safe_file "$BITRIX_PROFILE"; then
        echo "WARNING: Cannot safely restore BitrixVM menu; saved state retained: $BITRIX_STATE" >&2; return 0
    fi
    expected=$(bitrix_hash "$BITRIX_PROFILE") || return 1
    number=$(bitrix_marked_lines "$BITRIX_PREFIX$original") || return 1
    if [[ ! $number =~ ^[0-9]+$ ]] || [[ -n $(bitrix_active_lines) ]]; then
        echo "WARNING: BitrixVM menu block changed manually; profile left unchanged. Saved state: $BITRIX_STATE" >&2; return 0
    fi
    if bitrix_replace_line "$number" restore "$expected"; then
        rm -f -- "$BITRIX_STATE"
        echo 'BitrixVM automatic menu restored.'
    else
        echo "WARNING: Could not safely restore BitrixVM menu; saved state retained: $BITRIX_STATE" >&2
    fi
}
# END BitrixVM integration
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
    bitrix_restore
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
bitrix_disable_offer
printf '\nInstalled: %s\nManual run: %s/linux-motd.sh\nUpdate: sudo bash %s/install.sh\nLocal reconfigure: sudo bash %s/install.sh --local\nUninstall: sudo bash %s/install.sh --uninstall\n' "$DEST" "$DEST" "$DEST" "$DEST" "$DEST"
