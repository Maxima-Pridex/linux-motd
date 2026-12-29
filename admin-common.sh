#!/usr/bin/env bash
# Root-only administration helpers.
STATE=/etc/linux-motd
PROFILE=/etc/profile.d/linux-motd.sh
SERVICE=/etc/systemd/system/linux-motd.service
TIMER=/etc/systemd/system/linux-motd.timer
MOTD_HOOK_DIR=/etc/update-motd.d
LANDSCAPE=$MOTD_HOOK_DIR/50-landscape-sysinfo
DEFAULT=/opt/linux-motd
MARKER='# Managed by linux-motd'
FILES=(common.sh collect-software.sh data/lifecycle.ini data/compatibility.ini data/VERSION linux-motd.sh collect-network-fs.sh collect-updates.sh admin-common.sh config.sh uninstall.sh install.sh README.md README.ru.md CHANGELOG.md LICENSE VERSION)
# Only root-controlled paths may contain code executed by root/profile.d.
trusted_path() {
    local p=$1 owner mode
    if ! [[ $p == /* && $p != / && $p =~ ^/[a-zA-Z0-9._/\ -]+$ ]]; then
        printf 'Unsafe path: %q (expected an absolute, non-root path with safe characters).\n' "$p" >&2
        return 1
    fi
    while :; do
        if [[ -e $p || -L $p ]]; then
            if [[ -L $p ]]; then
                printf 'Unsafe path: %s is a symbolic link.\n' "$p" >&2
                return 1
            fi
            if [[ ! -d $p ]]; then
                printf 'Unsafe path: %s is not a directory.\n' "$p" >&2
                return 1
            fi
            if ! read -r owner mode < <(stat -c '%u %a' -- "$p"); then
                printf 'Unsafe path: cannot read ownership and permissions of %s.\n' "$p" >&2
                return 1
            fi
            if [[ $owner != 0 ]]; then
                printf 'Unsafe path: %s is not owned by root (owner: %s, UID: %s, mode: %s).\n' "$p" "$(stat -c '%U:%G' -- "$p" 2>/dev/null || echo unknown)" "$owner" "$mode" >&2
                return 1
            fi
            if (( (8#$mode & 0022) != 0 )); then
                printf 'Unsafe path: %s is group/world-writable (mode: %s).\n' "$p" "$mode" >&2
                return 1
            fi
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

SNAP_SERVICE=/etc/systemd/system/linux-motd-snapshot.service
SNAP_TIMER=/etc/systemd/system/linux-motd-snapshot.timer
UP_SERVICE=/etc/systemd/system/linux-motd-updates.service
UP_TIMER=/etc/systemd/system/linux-motd-updates.timer
# Keep backup links in the same directory (relative targets remain valid),
# with a suffix ignored by both normal and --lsbsysinit run-parts.
# Only migrate legacy links when our saved state proves ownership.
stock_hook() {
    local action=$1 path=$2 saved=$3 link=$4 legacy=$5 mode backup=$2.linux-motd-disabled~
    if [[ -f $link && -L $legacy ]]; then
        if [[ ! -e $backup && ! -L $backup ]]; then
            mv -T -- "$legacy" "$backup" || return 1
        else
            echo "Conflicting stock MOTD backups retained: $legacy and $backup" >&2
            return 0
        fi
    fi
    if [[ $action == disable ]]; then
        if [[ -L $path ]]; then
            if [[ ! -e $backup && ! -L $backup && ! -e $saved && ! -e $link ]]; then
                printf '1\n' | write_managed "$link"; mv -T -- "$path" "$backup"
            elif [[ -f $link && -L $backup && $(readlink "$path") == "$(readlink "$backup")" ]]; then
                rm -- "$path"
            else
                echo "Stock MOTD symlink could not be disabled safely: $path" >&2
            fi
        elif [[ -f $path && ! -L $path && -x $path ]]; then
            if [[ ! -e $saved && ! -e $link ]]; then
                stat -c '%a' "$path" | write_managed "$saved"; chmod a-x "$path"
            elif [[ -f $saved && ! -e $link ]]; then
                chmod a-x "$path"
            else
                echo "Stock MOTD file could not be disabled safely: $path" >&2
            fi
        fi
    elif [[ -f $saved ]]; then
        if [[ -f $path && ! -L $path && ! -x $path ]]; then
            read -r mode < "$saved"
            if [[ $mode =~ ^[0-7]{3,4}$ ]]; then chmod "$mode" "$path"; rm -f -- "$saved"; fi
        else
            echo "Stock MOTD mode state retained for manual review: $saved" >&2
        fi
    elif [[ -f $link ]]; then
        if [[ -L $backup && ! -e $path && ! -L $path ]]; then
            mv -T -- "$backup" "$path"; rm -f -- "$link"
        else
            echo "Stock MOTD path conflict or missing backup; state retained: $link" >&2
        fi
    fi
}
stock_extra() {
    local action=$1 name=$2 path=$MOTD_HOOK_DIR/$2
    stock_hook "$action" "$path" "$STATE/$name.mode" "$STATE/$name.link" "$MOTD_HOOK_DIR/.$name.linux-motd-disabled"
}
# Ubuntu's timer executes 50-motd-news directly. Keep the executable intact;
# disable news through its native configuration, without touching its timer.
NEWS_CONFIG=/etc/default/motd-news
NEWS_MARKER='ENABLED=0 # linux-motd: disabled Ubuntu MOTD news'
news_assignment() {
    # Only a single, simple ENABLED assignment is supported; never source it.
    awk '/^[[:blank:]]*ENABLED[[:blank:]]*=/ {n++; line=$0} END {if(n==1 && line ~ /^[[:blank:]]*ENABLED=[01]([[:blank:]]*(#.*)?)$/) print line; else exit 1}' "$NEWS_CONFIG"
}
news_replace() {
    local old=$1 new=$2 tmp hash
    bitrix_safe_file "$NEWS_CONFIG" || return 1
    hash=$(bitrix_hash "$NEWS_CONFIG") || return 1
    [[ $(news_assignment) == "$old" ]] || return 1
    tmp=$(mktemp "${NEWS_CONFIG}.linux-motd.XXXXXX") || return 1
    if ! cp -a -- "$NEWS_CONFIG" "$tmp" || ! NEWS_OLD="$old" NEWS_NEW="$new" awk '$0==ENVIRON["NEWS_OLD"] {print ENVIRON["NEWS_NEW"]; next} {print}' "$NEWS_CONFIG" > "$tmp" ||
       ! bitrix_safe_file "$NEWS_CONFIG" || [[ $(bitrix_hash "$NEWS_CONFIG") != "$hash" ]] || ! mv -fT -- "$tmp" "$NEWS_CONFIG"; then
        rm -f -- "$tmp"; return 1
    fi
}
news_repair_needed() {
    [[ -e $STATE/50-motd-news.mode || -e $STATE/50-motd-news.link ]] && return 0
    [[ ! -e $STATE/motd-news-enabled-original && ! -L $STATE/motd-news-enabled-original ]] || return 1
    bitrix_safe_file "$NEWS_CONFIG" && [[ $(news_assignment) =~ ^[[:blank:]]*ENABLED=1([[:blank:]]|$) ]]
}
stock_news() {
    local action=$1 saved=$STATE/motd-news-enabled-original line original tmp legacy=0 status
    [[ -e $STATE/50-motd-news.mode || -e $STATE/50-motd-news.link ]] && legacy=1
    if [[ $action == disable ]]; then
        if [[ -e $NEWS_CONFIG || -L $NEWS_CONFIG ]]; then
            if ! bitrix_safe_file "$NEWS_CONFIG" || ! line=$(news_assignment); then
                echo 'WARNING: Unsupported or unsafe Ubuntu MOTD news configuration; left unchanged.' >&2
            elif [[ -e $saved || -L $saved ]]; then
                if [[ $line != "$NEWS_MARKER" ]]; then
                    echo "WARNING: Ubuntu MOTD news setting changed manually; saved state retained: $saved" >&2
                fi
            elif [[ $line =~ ^[[:blank:]]*ENABLED=1([[:blank:]]|$) ]]; then
                tmp=$(mktemp "$STATE/.motd-news.XXXXXX") || return 1
                if ! printf '%s\n' "$line" > "$tmp" || ! mv -nT -- "$tmp" "$saved" || [[ -e $tmp ]]; then
                    rm -f -- "$tmp"; return 1
                fi
                if ! news_replace "$line" "$NEWS_MARKER"; then
                    rm -f -- "$saved"; echo 'WARNING: Could not disable Ubuntu MOTD news safely.' >&2
                fi
            fi
        elif (( legacy )); then
            echo 'INFO: Ubuntu MOTD news configuration absent; restoring the executable hook only.'
        fi
        # Migrate installations <= 1.0.5 even if the configuration is unusual.
        stock_extra restore 50-motd-news || return 1
        # Clear only the old execution failure after restoring the executable.
        if (( legacy )) && [[ -x $MOTD_HOOK_DIR/50-motd-news ]] && systemctl is-failed --quiet motd-news.service; then
            status=$(systemctl show -p ExecMainStatus --value motd-news.service 2>/dev/null) || status=
            if [[ $status == 203 ]]; then systemctl reset-failed motd-news.service || return 1; fi
        fi
    elif [[ $action == restore ]]; then
        stock_extra restore 50-motd-news || return 1
        if [[ -e $saved || -L $saved ]]; then
            if bitrix_safe_file "$saved" && bitrix_safe_file "$NEWS_CONFIG" &&
               IFS= read -r original < "$saved" && [[ $original =~ ^[[:blank:]]*ENABLED=1([[:blank:]]*(#.*)?)$ ]] &&
               news_replace "$NEWS_MARKER" "$original"; then
                rm -f -- "$saved"
            else
                echo "WARNING: Ubuntu MOTD news configuration changed or unsafe; saved state retained: $saved" >&2
            fi
        fi
    fi
    return 0
}
# Presentation-only hooks: leave end-of-support, security and other notices intact.
stock_presentation() {
    local action=$1 name
    for name in 00-header 10-help-text 91-release-upgrade; do
        stock_extra "$action" "$name" || return 1
    done
    stock_news "$action"
}
stock_landscape() {
    stock_hook "$1" "$LANDSCAPE" "$STATE/landscape-mode" "$STATE/landscape-link" "$LANDSCAPE.linux-motd-disabled"
}
admin_init() {
    (( EUID == 0 )) || { echo 'Run as root.' >&2; return 1; }
    [[ -d /run/systemd/system ]] || { echo 'A running systemd system is required.' >&2; return 1; }
    trusted_path "$STATE" && [[ -f $STATE/install-path && ! -L $STATE/install-path ]] || { echo 'Installation not found.' >&2; return 1; }
    IFS= read -r DEST < "$STATE/install-path"
    trusted_path "$DEST" && [[ $BASE == "$DEST" ]] || { echo 'Unsafe or incorrect installation path.' >&2; return 1; }
    for f in "$PROFILE" "$SERVICE" "$TIMER" "$UP_SERVICE" "$UP_TIMER" "$SNAP_SERVICE" "$SNAP_TIMER"; do managed_or_absent "$f" || { echo "Unmanaged file: $f" >&2; return 1; }; done
}
apply_update_configuration() {
    motd_sync_apt_hook "$SHOW_UPDATES"
    if (( SHOW_UPDATES )); then
        write_managed "$UP_SERVICE" <<EOF
$MARKER
[Unit]
Description=Collect local package update information for linux-motd
[Service]
Type=oneshot
ExecStart=/bin/bash "$DEST/collect-updates.sh"
TimeoutStartSec=90s
PrivateNetwork=yes
EOF
        write_managed "$UP_TIMER" <<EOF
$MARKER
[Unit]
Description=Refresh linux-motd package information cache
[Timer]
OnBootSec=45s
OnUnitInactiveSec=${UPDATE_CHECK_INTERVAL}s
Unit=linux-motd-updates.service
[Install]
WantedBy=timers.target
EOF
        systemctl daemon-reload
        systemctl enable --now linux-motd-updates.timer
        systemctl restart linux-motd-updates.timer
        systemctl start --no-block linux-motd-updates.service
        # Keep Ubuntu stock update notice if apt-check is missing.
        if [[ -x /usr/lib/update-notifier/apt-check ]]; then stock_extra disable 90-updates-available; else stock_extra restore 90-updates-available; fi
    else
        if [[ -f $UP_TIMER ]]; then systemctl disable --now linux-motd-updates.timer; fi
        if [[ -f $UP_SERVICE ]]; then systemctl stop --no-block linux-motd-updates.service; fi
        stock_extra restore 90-updates-available
    fi
    # Replace the Ubuntu kept-back notice only while our update collector is enabled.
    if (( SHOW_UPDATES )) && grep -Eq '^ID="?ubuntu"?$' /etc/os-release; then
        stock_extra disable 92-unattended-upgrades
    else
        stock_extra restore 92-unattended-upgrades
    fi
    if (( SHOW_REBOOT_REQUIRED )) && [[ -f /etc/debian_version ]]; then stock_extra disable 98-reboot-required; else stock_extra restore 98-reboot-required; fi
}

apply_configuration() {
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
Description=Collect linux-motd network and software information
[Service]
Type=oneshot
ExecStart=-/usr/bin/timeout -k 2 45 /bin/bash "$DEST/collect-software.sh"
ExecStart=/bin/bash "$DEST/collect-network-fs.sh"
TimeoutStartSec=110s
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
write_managed "$SNAP_SERVICE" <<EOF
$MARKER
[Unit]
Description=Build the Linux MOTD login snapshot
[Service]
Type=oneshot
ExecStart=/bin/bash "$DEST/linux-motd.sh" --refresh
TimeoutStartSec=30s
EOF
write_managed "$SNAP_TIMER" <<EOF
$MARKER
[Unit]
Description=Refresh the Linux MOTD login snapshot
[Timer]
OnBootSec=5s
OnUnitInactiveSec=60s
AccuracySec=1s
[Install]
WantedBy=timers.target
EOF
# Suppress duplicate system summary and Ubuntu presentation-only messages.
stock_landscape disable
if grep -Eq '^ID="?ubuntu"?$' /etc/os-release; then stock_presentation disable; fi
systemctl daemon-reload
systemctl enable --now linux-motd.timer
systemctl restart linux-motd.timer
systemctl start --no-block linux-motd.service

apply_update_configuration
systemctl start linux-motd-snapshot.service
systemctl enable --now linux-motd-snapshot.timer
}

# Keep the hook self-contained. APT never calls a script from the installation tree.
MOTD_APT_DIR=/etc/apt/apt.conf.d
MOTD_STAMP_DIR=/var/lib/apt/periodic
motd_apt_hook_text() {
    cat <<'END_HOOK'
// Managed by linux-motd
APT::Update::Post-Invoke-Success {
    "/usr/bin/touch /var/lib/apt/periodic/linux-motd-update-success-stamp 2>/dev/null || true";
};
END_HOOK
}

motd_native_stamp_status() {
    local file=$MOTD_APT_DIR/15update-stamp status cfg cmd
    status=$(dpkg-query -W -f='${db:Status-Status}' update-notifier-common 2>/dev/null) || status=
    if [[ $status != installed ]]; then echo absent; return; fi
    # A missing or disabled package conffile may be an administrator's decision.
    if ! dpkg-query -S "$file" 2>/dev/null | grep -Fxq "update-notifier-common: $file"; then
        echo absent; return
    fi
    if [[ -f $file && ! -L $file ]] && cfg=$(apt-config dump); then
        while IFS= read -r cmd; do
            [[ $cmd =~ ^(/usr/bin/|/bin/)?touch[[:space:]]+/var/lib/apt/periodic/update-success-stamp([[:space:]]|$) ]] || continue
            if grep -Fq "APT::Update::Post-Invoke-Success:: \"$cmd\";" <<< "$cfg"; then
                echo active; return
            fi
        done < <(sed -nE '/^[[:space:]]*(APT::Update::Post-Invoke-Success[[:space:]]*\{[[:space:]]*)?"/s/^[^"]*"([^"]*)".*/\1/p' "$file")
    fi
    echo disabled
}

motd_apt_hook_plan() {
    local enabled=$1 file=$MOTD_APT_DIR/99linux-motd stamp=$MOTD_STAMP_DIR/linux-motd-update-success-stamp
    local owned=0 native_status id status=unchanged
    if [[ -e $file || -L $file ]]; then
        if [[ ! -f $file || -L $file ]]; then echo unsafe; return; fi
        if ! cmp -s "$file" <(motd_apt_hook_text); then status=change; fi
        owned=1
    fi
    if (( enabled )); then
        id=$(os_release_value /etc/os-release ID)
        case $id in ubuntu|debian|linuxmint) ;; *) echo none; return;; esac
        if ! command -v apt-config >/dev/null || ! command -v dpkg-query >/dev/null || [[ ! -d $MOTD_APT_DIR ]]; then echo none; return; fi
        native_status=$(motd_native_stamp_status)
        if [[ $native_status == absent ]]; then
            if [[ -L $stamp || ( -e $stamp && ( ! -f $stamp || -s $stamp ) ) ]]; then echo unsafe
            elif (( owned )); then echo "$status"
            else echo add; fi
            return
        fi
    fi
    if (( owned )); then echo remove; else echo none; fi
}

motd_sync_apt_hook() {
    local action file=$MOTD_APT_DIR/99linux-motd stamp=$MOTD_STAMP_DIR/linux-motd-update-success-stamp tmp
    action=$(motd_apt_hook_plan "$1")
    case $action in
        none|unchanged) return 0;;
        unsafe) echo "Skipping unsafe APT hook or stamp: $file" >&2; return 0;;
        add|change|remove) trusted_path "$MOTD_APT_DIR" && trusted_path "$MOTD_STAMP_DIR" || return 1;;
        *) return 1;;
    esac
    if [[ $action == add || $action == change ]]; then
        [[ -d $MOTD_STAMP_DIR ]] || install -d -m 0755 "$MOTD_STAMP_DIR"
        tmp=$(mktemp "$MOTD_APT_DIR/.linux-motd.XXXXXX")
        if ! motd_apt_hook_text > "$tmp" || ! chmod 0644 "$tmp"; then
            rm -f -- "$tmp"; return 1
        fi
        if [[ $action == change ]]; then
            mv -fT -- "$tmp" "$file" || { rm -f -- "$tmp"; return 1; }
        elif ! ln -T "$tmp" "$file"; then
            rm -f -- "$tmp"; return 1
        fi
        rm -f -- "$tmp"
        echo "Installed $file"
    else
        rm -f -- "$file"
        if [[ -f $stamp && ! -L $stamp && ! -s $stamp ]]; then rm -f -- "$stamp"; fi
        echo "Removed $file"
    fi
}
