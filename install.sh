#!/usr/bin/env bash
set -euo pipefail
if (( EUID != 0 )); then
    command -v sudo >/dev/null || { echo 'sudo unavailable. Run as root.' >&2; exit 1; }
    if [[ -n ${NO_COLOR:-} ]]; then
        exec sudo -- /usr/bin/env NO_COLOR=1 /bin/bash -- "${BASH_SOURCE[0]}" "$@"
    fi
    exec sudo -- /bin/bash -- "${BASH_SOURCE[0]}" "$@"
fi
export LC_ALL=C
SRC=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
STATE=/etc/linux-motd
PROFILE=/etc/profile.d/linux-motd.sh
SERVICE=/etc/systemd/system/linux-motd.service
TIMER=/etc/systemd/system/linux-motd.timer
LANDSCAPE=/etc/update-motd.d/50-landscape-sysinfo
DEFAULT=/opt/linux-motd
MARKER='# Managed by linux-motd'
FILES=(common.sh collect-software.sh data/lifecycle.ini data/compatibility.ini data/VERSION linux-motd.sh collect-network-fs.sh collect-updates.sh admin-common.sh config.sh uninstall.sh install.sh README.md README.ru.md CHANGELOG.md LICENSE VERSION)
# --local is the private handoff used by pre-0.1.5 installers too.
local_mode=0; assume_yes=0; force=0
for arg in "$@"; do
    case $arg in
        --force) force=1;;
        --local) local_mode=1;;
        -y|--yes) assume_yes=1;;
        *) echo "Usage: ${0##*/} [-y|--yes] [--force]" >&2; exit 2;;
    esac
done
for cmd in systemctl systemd-run flock sha256sum stat realpath install awk timeout; do command -v "$cmd" >/dev/null || { echo "Missing required command: $cmd" >&2; exit 1; }; done
[[ -d /run/systemd/system ]] || { echo 'A running systemd system is required.' >&2; exit 1; }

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
if [[ -e $STATE || -L $STATE ]]; then trusted_path "$STATE" || { echo "Unsafe installer state directory." >&2; exit 1; }; fi
if [[ -f $STATE/install-path && ! -L $STATE/install-path ]]; then
    IFS= read -r DEST < "$STATE/install-path"
    trusted_path "$DEST" || { echo 'Stored installation path is unsafe.' >&2; exit 1; }
else
    [[ ! -e $STATE/install-path && ! -L $STATE/install-path ]] || { echo "Unsafe installer state file." >&2; exit 1; }
    DEST=
fi
# Update state is data, never shell input.
check_state_file() {
    local perms
    [[ -e $1 || -L $1 ]] || return 0
    [[ -f $1 && ! -L $1 && $(stat -c '%u:%h' -- "$1") == 0:1 ]] || return 1
    perms=$(stat -c %a -- "$1") || return 1
    (( (8#$perms & 0022) == 0 ))
}

read_update_state() {
    local line key value section= seen=' '
    saved_repo= saved_branch= saved_commit= saved_hash=
    check_state_file "$STATE/update.ini" && check_state_file "$STATE/repository" || return 1
    if [[ -f $STATE/update.ini ]]; then
        while IFS= read -r line || [[ -n $line ]]; do
            line=${line%$'\r'}
            case $line in
                ''|'#'*|';'*) continue ;;
                '[repository]') section=repository; continue ;;
            esac
            [[ $section == repository && $line == *=* ]] || return 1
            key=${line%%=*}; value=${line#*=}
            [[ $seen != *" $key "* ]] || return 1
            seen+="$key "
            case $key in
                name) saved_repo=$value ;;
                branch) saved_branch=$value ;;
                commit) saved_commit=$value ;;
                fingerprint) saved_hash=$value ;;
                *) return 1 ;;
            esac
        done < "$STATE/update.ini"
        [[ -n $saved_repo && -n $saved_branch ]] || return 1
    elif [[ -f $STATE/repository ]]; then
        saved_repo=$(cat "$STATE/repository") || return 1
        [[ -n $saved_repo ]] || return 1
    fi
    REPOSITORY=${LINUX_MOTD_REPOSITORY:-${saved_repo:-Maxima-Pridex/linux-motd}}
    BRANCH=${LINUX_MOTD_BRANCH:-${saved_branch:-main}}
    [[ $REPOSITORY =~ ^[A-Za-z0-9][A-Za-z0-9._-]*/[A-Za-z0-9][A-Za-z0-9._-]*$ && ${REPOSITORY##*/} != *.git ]] || return 1
    [[ $BRANCH =~ ^[A-Za-z0-9_][A-Za-z0-9._/-]*$ && $BRANCH != *..* && $BRANCH != *//* && $BRANCH != */ && $BRANCH != *. && $BRANCH != *.lock ]] || return 1
    commit=
    if (( local_mode )); then commit=${LINUX_MOTD_FETCHED_SHA:-}; fi
    [[ -z $commit || $commit =~ ^[0-9a-f]{40}$ ]]
}

installation_hash() {
    local f
    local -a paths=()
    for f in "${FILES[@]}" config.conf; do
        [[ $f != install.sh ]] || f=update.sh
        paths+=("$DEST/$f")
    done
    paths+=("$PROFILE" "$SERVICE" "$TIMER" /etc/systemd/system/linux-motd-snapshot.{service,timer})
    for f in "${paths[@]}"; do [[ -f $f && ! -L $f ]] || return 1; done
    for f in /etc/systemd/system/linux-motd-updates.{service,timer} /etc/apt/apt.conf.d/99linux-motd; do
        [[ ! -L $f ]] || return 1
        if [[ -f $f ]]; then paths+=("$f"); fi
    done
    {
        printf '%s\n' "$REPOSITORY" "$BRANCH" "$commit"
        for f in /etc/update-motd.d/{00-header,10-help-text,50-motd-news,91-release-upgrade,92-unattended-upgrades} /etc/default/motd-news /etc/apt/apt.conf.d/20update-notifier "$DEST"/{install.sh,lifecycle.ini,os-support.ini}; do
            if [[ -e $f || -L $f ]]; then stat -c '%n:%a:%y:%z' -- "$f" || return 1; fi
        done
        stat -c '%u:%g:%a:%h' -- "${paths[@]}" || return 1
        sha256sum -- "${paths[@]}" || return 1
    } | sha256sum | awk '{print $1}'
}

save_update_state() {
    local hash= temp
    if [[ -n $commit ]]; then hash=$(installation_hash) || hash=; fi
    temp=$(mktemp "$STATE/.update.ini.XXXXXX") || return 1
    printf '[repository]\nname=%s\nbranch=%s\ncommit=%s\nfingerprint=%s\n' \
        "$REPOSITORY" "$BRANCH" "$commit" "$hash" >"$temp" &&
        chmod 0644 "$temp" && mv -fT -- "$temp" "$STATE/update.ini" || {
            rm -f -- "$temp"
            return 1
        }
    rm -f -- "$STATE/repository"
}

resolve_commit() {
    local sha
    sha=$(curl --disable --fail --silent --show-error --proto '=https' --connect-timeout 4 --max-time 10 \
        -H 'Accept: application/vnd.github.sha' -H 'Cache-Control: no-cache' \
        "https://api.github.com/repos/$REPOSITORY/commits/${BRANCH//\//%2F}") || return 1
    [[ $sha =~ ^[0-9a-f]{40}$ ]] || return 1
    printf '%s' "$sha"
}

can_skip_archive() {
    local hash
    [[ $force == 0 && -n $DEST && -n $commit && $commit == "$saved_commit" &&
       $REPOSITORY == "$saved_repo" && $BRANCH == "$saved_branch" &&
       $saved_hash =~ ^[0-9a-f]{64}$ && ! -e $STATE/repository ]] || return 1
    trusted_path "$DEST/data" || return 1
    hash=$(installation_hash) || return 1
    [[ $hash == "$saved_hash" ]]
}

read_update_state || { echo "Invalid or unsafe update state or repository settings." >&2; exit 1; }
for f in "$PROFILE" "$SERVICE" "$TIMER" /etc/systemd/system/linux-motd-snapshot.{service,timer} /etc/systemd/system/linux-motd-updates.service /etc/systemd/system/linux-motd-updates.timer; do managed_or_absent "$f" || { echo "Refusing to overwrite an unmanaged file: $f" >&2; exit 1; }; done
# Avoid two login hooks/timers and conflicting ownership of Ubuntu's MOTD.
# Preview installations under the former name must be uninstalled first.
if [[ ${1:-} != --uninstall && ( -e /etc/system-info/install-path || -e /etc/profile.d/system-info.sh || -e /etc/systemd/system/system-info.timer ) ]]; then
    echo 'Legacy linux-system-info installation detected. Uninstall it using its original install.sh --uninstall first; retain config.conf for reuse.' >&2
    exit 1
fi
# A standalone installer or the installed copy fetches the selected GitHub archive.
# An extracted source tree is installed locally, including offline upgrades.
# The downloaded installer runs in --local mode, so it can migrate its own files
# without recursively downloading itself. The parent owns temporary cleanup.
if (( ! local_mode )); then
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
        mkdir -p "$source_dir/data"
        echo "Checking $REPOSITORY ($BRANCH)..."
        if commit=$(resolve_commit); then
            if can_skip_archive; then
                echo "Already up to date (${commit:0:12})."
                exit 0
            fi
            URL=https://github.com/$REPOSITORY/archive/$commit.tar.gz
            suffix=$commit
        else
            echo "Commit lookup unavailable. Checking full branch archive." >&2
            commit=
            URL=https://github.com/$REPOSITORY/archive/refs/heads/$BRANCH.tar.gz
            suffix=${BRANCH//\//-}
        fi
        echo "Downloading $URL"
        curl --disable --fail --location --silent --show-error --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 120 --retry 2 --retry-max-time 150 -H 'Cache-Control: no-cache' -o "$archive" "$URL" || { echo 'Download failed; installation unchanged.' >&2; exit 1; }
        tar -tzf "$archive" > "$WORK/members"
        prefix=${REPOSITORY##*/}-$suffix/
        # Read only safe top-level and data entries as bytes, never extract archive paths,
        # symlinks, hardlinks or special files into the filesystem. Future root
        # files are available to the freshly downloaded installer automatically.
        declare -A seen=()
        while IFS= read -r member; do
            [[ $member == "$prefix"* ]] || continue
            name=${member#"$prefix"}
            [[ $name =~ ^(data/)?[A-Za-z0-9_][A-Za-z0-9._-]*$ ]] || continue
            [[ ! ${seen[$name]+x} ]] || { echo "Duplicate archive member: $name" >&2; exit 1; }
            seen[$name]=1
            tar -xOzf "$archive" -- "$member" > "$source_dir/$name"
        done < "$WORK/members"
        # Only the downloaded installer knows the new managed file inventory.
        # Do not validate or compare against the old FILES list here: files can
        # be introduced or retired in later versions.
        [[ -s $source_dir/install.sh ]] || { echo 'Missing downloaded installer.' >&2; exit 1; }
        bash -n "$source_dir/install.sh"
        printf '\nPreparing update with the downloaded installer.\n'
        umask 022
        handoff=(--local)
        if (( assume_yes )); then handoff+=(-y); fi
        LINUX_MOTD_REPOSITORY=$REPOSITORY LINUX_MOTD_BRANCH=$BRANCH LINUX_MOTD_FETCHED_SHA=$commit bash "$source_dir/install.sh" "${handoff[@]}"
        exit 0
    fi
fi
if [[ -z $DEST ]]; then
    if (( assume_yes )); then requested=$DEFAULT
    else
        read -r -p "Installation directory [$DEFAULT]: " requested
        requested=${requested:-$DEFAULT}
    fi
    [[ $requested == /* ]] || { echo 'Use an absolute directory path.' >&2; exit 1; }
    DEST=$(realpath -m -- "$requested")
    trusted_path "$DEST" || { echo 'Use a root-owned, non-group/world-writable directory and safe path characters (letters, digits, spaces, . _ - /).' >&2; exit 1; }
    # Never replace files in a nonempty unrelated directory.
    if [[ -d $DEST && $DEST != "$SRC" ]]; then
        [[ -z $(find "$DEST" -mindepth 1 -maxdepth 1 ! -name config.conf -print -quit) ]] || { echo "Choose an empty dedicated directory: $DEST" >&2; exit 1; }
        [[ ! -L $DEST/config.conf ]] || { echo "Unsafe config.conf" >&2; exit 1; }
    fi
else echo "Using saved installation directory: $DEST"; fi
# Older online installers handed off a flat source/ beside their private archive.
if (( local_mode )) && [[ ! -e $SRC/data && ! -L $SRC/data && $SRC == */source && -f $SRC/../source.tar.gz ]]; then
    parent=${SRC%/*}
    [[ $(stat -c '%u:%a' "$parent") == 0:700 && ! -L $parent/source.tar.gz ]] || exit 1
    prefix=${REPOSITORY##*/}-main
    tar -xOzf "$parent/source.tar.gz" -- "$prefix/install.sh" | cmp - "$SRC/install.sh"
    mkdir "$SRC/data"
    for f in lifecycle.ini compatibility.ini VERSION; do
        tar -xOzf "$parent/source.tar.gz" -- "$prefix/data/$f" > "$SRC/data/$f"
    done
fi
[[ -d $SRC/data && ! -L $SRC/data ]] || { echo 'Missing or unsafe data directory.' >&2; exit 1; }
trusted_path "$DEST/data" || exit 1
[[ ! -d $DEST/lifecycle.ini || -L $DEST/lifecycle.ini ]] || exit 1
grep -Fxq 'SCHEMA_VERSION=1' "$SRC/data/VERSION" || exit 1
grep -Eq '^VERSION=[0-9]{4}\.[0-9]{2}\.[0-9]{2}\.[0-9]+$' "$SRC/data/VERSION" || exit 1
min_version=$(sed -n 's/^MIN_MOTD_VERSION=//p' "$SRC/data/VERSION")
[[ $min_version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] && printf '%s\n' "$min_version" "$(cat "$SRC/VERSION")" | sort -VC || exit 1
[[ -s $SRC/data/lifecycle.ini && -s $SRC/data/compatibility.ini ]] || exit 1
for f in "${FILES[@]}" config.conf; do [[ -f $SRC/$f && ! -L $SRC/$f ]] || { echo "Missing source file: $f" >&2; exit 1; }; done
for f in "${FILES[@]}"; do [[ $f != *.sh ]] || bash -n "$SRC/$f"; done
# Retire the old data file; never follow a link or remove a directory.
if [[ -d $DEST/os-support.ini && ! -L $DEST/os-support.ini ]]; then
    echo 'Unsafe legacy os-support.ini directory' >&2; exit 1
fi
# Validate the existing configuration before replacing any installed code.
if [[ -e $DEST/config.conf || -L $DEST/config.conf ]]; then
    [[ -f $DEST/config.conf && ! -L $DEST/config.conf && $(stat -c '%u:%h' -- "$DEST/config.conf") == 0:1 ]] || { echo 'Unsafe config.conf' >&2; exit 1; }
    cfg=$DEST/config.conf
else cfg=$SRC/config.conf; fi
( source "$SRC/common.sh"; validate_config "$cfg" upgrade; load_config "$cfg" )
for f in "${FILES[@]}" update.sh; do
    [[ ! -L $DEST/$f && ( ! -e $DEST/$f || -f $DEST/$f ) ]] || { echo "Unsafe target: $DEST/$f" >&2; exit 1; }
done
# The 1.0 layout deliberately disables legacy bars once, with approval.
# Subsequent versions preserve an administrator's explicit choice.
migrate_bars=0
migrate_admin_groups=0
migrate_colors=0
if grep -q '^SHOW_COLORS=' "$cfg"; then migrate_colors=1; fi
if [[ -f $DEST/config.conf ]] && grep -q '^ADMIN_GROUPS=' "$DEST/config.conf"; then migrate_admin_groups=1; fi
if [[ -f $DEST/VERSION && -f $DEST/config.conf && $(cat "$DEST/VERSION") == 0.* ]] && grep -Fxq 'SHOW_BARS=1' "$DEST/config.conf"; then migrate_bars=1; fi
# Update preview. Compare full IDs before shortening them for display.
preview_version() {
    local file=$1 value=
    if [[ -f $file && ! -L $file ]]; then
        if [[ $2 == data ]]; then
            value=$(sed -n 's/^VERSION=//p' "$file" 2>/dev/null) || value=
        else
            value=$(head -n 1 "$file" 2>/dev/null) || value=
        fi
    fi
    [[ $value =~ ^[0-9]+([.][0-9]+)+$ ]] || value=unknown
    printf '%s' "$value"
}

update_preview() {
    local first= last= i width prefix suffix n=12
    local -a labels=(Version 'Data version' Commit) widths=(13 19 12)
    local -a old new
    old=("$(preview_version "$DEST/VERSION" app)" "$(preview_version "$DEST/data/VERSION" data)" "$saved_commit")
    new=("$(preview_version "$SRC/VERSION" app)" "$(preview_version "$SRC/data/VERSION" data)" "$commit")
    [[ ${old[2]} =~ ^[0-9a-f]{40}$ ]] || old[2]=unknown
    [[ ${new[2]} =~ ^[0-9a-f]{40}$ ]] || new[2]=unknown
    while [[ ${old[2]} != "${new[2]}" && ${old[2]:0:n} == "${new[2]:0:n}" ]]; do ((n+=1)); done
    old[2]=${old[2]:0:n}
    new[2]=${new[2]:0:n}
    if [[ -t 1 && ${TERM:-dumb} != dumb && -z ${NO_COLOR:-} ]]; then
        first=$'\033[1;32m'
        last=$'\033[0m'
    fi
    printf '\n===== AVAILABLE UPDATE =====\n'
    for i in 0 1; do
        width=${widths[i]}
        if (( ${#old[i]}+3 > width )); then width=$((${#old[i]}+3)); fi
        if (( ${#new[i]}+3 > width )); then width=$((${#new[i]}+3)); fi
        widths[i]=$width
    done
    local fmt='%-13s%-*s%-*s%s\n'
    printf "$fmt" '' "${widths[0]}" "${labels[0]}" "${widths[1]}" "${labels[1]}" "${labels[2]}"
    printf "$fmt" Installed: "${widths[0]}" "${old[0]}" "${widths[1]}" "${old[1]}" "${old[2]}"
    printf '%-13s' Downloaded:
    for i in 0 1 2; do
        prefix= suffix=
        if [[ ${old[i]} != unknown && ${new[i]} != unknown && ${old[i]} != "${new[i]}" ]]; then
            prefix=$first suffix=$last
        fi
        printf '%s%s%s' "$prefix" "${new[i]}" "$suffix"
        if (( i < 2 )); then printf '%*s' "$((widths[i]-${#new[i]}))" ''; fi
    done
    printf '\n'
}
# End update preview

# Plan using THIS (fresh) installer's complete inventory, after validation and
# before touching any installed file. This also covers offline source updates.
if [[ -f $STATE/install-path ]]; then
    update_preview
    # Group file changes by status, then sort names case-insensitively.
    changed=0
    added_files=(); changed_files=(); removed_files=(); unchanged_files=()
    for f in "${FILES[@]}"; do
        target=$f
        if [[ $f == install.sh ]]; then target=update.sh; fi
        if [[ ! -f $DEST/$target ]]; then added_files+=("$target"); changed=1
        elif ! cmp -s -- "$SRC/$f" "$DEST/$target" || [[ $target == *.sh && ! -x $DEST/$target ]]; then
            changed_files+=("$target"); changed=1
        else unchanged_files+=("$target"); fi
    done
    if [[ -f $DEST/install.sh ]]; then removed_files+=(install.sh); changed=1; fi
    if [[ -e $DEST/lifecycle.ini || -L $DEST/lifecycle.ini ]]; then removed_files+=(lifecycle.ini); changed=1; fi
    if [[ -e $DEST/os-support.ini || -L $DEST/os-support.ini ]]; then removed_files+=(os-support.ini); changed=1; fi
    if (( migrate_bars )); then changed_files+=('config.conf: SHOW_BARS=1 -> 0 (new compact layout; can be re-enabled)'); fi
    if (( migrate_colors )); then changed_files+=('config.conf: automatic terminal colors'); changed=1; fi
    if (( migrate_admin_groups )); then changed_files+=('config.conf: remove ADMIN_GROUPS (all interactive SSH users)'); changed=1; fi
    hook_plan=$( source "$SRC/common.sh"; source "$SRC/admin-common.sh"; load_config "$cfg"; motd_apt_hook_plan "$SHOW_UPDATES" )
    hook_path=/etc/apt/apt.conf.d/99linux-motd
    case $hook_plan in
        add) added_files+=("$hook_path"); changed=1;;
        change) changed_files+=("$hook_path"); changed=1;;
        unchanged) unchanged_files+=("$hook_path");;
        remove) removed_files+=("$hook_path"); changed=1;;
        unsafe) echo "Skipping unsafe APT hook or stamp: $hook_path" >&2;;
    esac
    if (( ${#added_files[@]} )); then printf '  ADDED      %s\n' "${added_files[@]}" | sort -f; fi
    if (( ${#changed_files[@]} )); then printf '  CHANGED    %s\n' "${changed_files[@]}" | sort -f; fi
    if (( ${#removed_files[@]} )); then printf '  REMOVED    %s\n' "${removed_files[@]}" | sort -f; fi
    if (( ${#unchanged_files[@]} )); then printf '  UNCHANGED  %s\n' "${unchanged_files[@]}" | sort -f; fi
    # Missing integration files or new configuration keys require repair even
    # when all managed program files are identical.
    if [[ ! -f $DEST/config.conf ]]; then changed=1; fi
    for f in "$PROFILE" "$SERVICE" "$TIMER" /etc/systemd/system/linux-motd-snapshot.{service,timer}; do
        [[ -f $f ]] || changed=1
    done
    if ( source "$SRC/common.sh"; load_config "$cfg"; (( SHOW_UPDATES )) ); then
        for f in /etc/systemd/system/linux-motd-updates.service /etc/systemd/system/linux-motd-updates.timer; do
            [[ -f $f ]] || changed=1
        done
    fi
    if [[ -f $DEST/config.conf ]]; then
        for key in SHOW_SYSTEM_TIME SHOW_UPDATES SHOW_FAILED_SERVICES SHOW_REBOOT_REQUIRED SHOW_PROJECT_URL SHOW_ZRAM UPDATE_CHECK_INTERVAL; do
            grep -q "^${key}=" "$DEST/config.conf" || changed=1
        done
    fi
    [[ $saved_repo == "$REPOSITORY" && ${saved_branch:-main} == "$BRANCH" ]] || changed=1
    # Reapply integration if a managed legacy link still needs migration.
    if [[ -f $STATE/landscape-link && -L $LANDSCAPE.linux-motd-disabled ]]; then
        printf '  MIGRATE    Ubuntu landscape backup link\n'; changed=1
    fi
    for name in 90-updates-available 98-reboot-required 92-unattended-upgrades; do
        if [[ -f $STATE/$name.link && -L /etc/update-motd.d/.$name.linux-motd-disabled ]]; then
            printf '  MIGRATE    Ubuntu %s backup link\n' "$name"; changed=1
        fi
    done
    # Reapply only known Ubuntu presentation hooks if a package has re-enabled them.
    if grep -Eq '^ID="?ubuntu"?$' /etc/os-release; then
        for name in 00-header 10-help-text 91-release-upgrade; do
            path=/etc/update-motd.d/$name
            if [[ -L $path || -x $path ]]; then
                printf '  DISABLE    Ubuntu %s hook (restore on uninstall)\n' "$name"; changed=1
            fi
        done
        if ( source "$SRC/admin-common.sh"; news_repair_needed ); then
            printf '  REPAIR     Ubuntu MOTD news (native configuration and executable hook)\n'; changed=1
        fi
    fi
    if grep -Eq '^ID="?ubuntu"?$' /etc/os-release && ( source "$SRC/common.sh"; load_config "$cfg"; (( SHOW_UPDATES )) ); then
        path=/etc/update-motd.d/92-unattended-upgrades
        if [[ -L $path || -x $path ]]; then
            printf '  DISABLE    Ubuntu 92-unattended-upgrades hook (restore on uninstall)\n'; changed=1
        fi
    fi
    if (( ! changed )); then
        save_update_state
        echo 'Already up to date. No program files changed.'; exit 0
    fi
    printf 'Configuration and installation directory will be retained.\n'
    if (( assume_yes )); then
        echo 'Applying the planned update (-y/--yes).'
    else
        read -r -p 'Apply the planned update? [Y/n]: ' answer || exit 1
        answer=${answer:-y}
        [[ $answer =~ ^([yY]|[yY][eE][sS])$ ]] || { echo 'Cancelled.'; exit 0; }
    fi
fi
[[ -d $DEST ]] || install -d -m 0755 "$DEST"
[[ -d $STATE ]] || install -d -m 0755 "$STATE"
trusted_path "$STATE" || { echo "Unsafe installer state directory." >&2; exit 1; }
trusted_path "$DEST" || exit 1
install -d -m 0755 "$DEST/data"
for f in "${FILES[@]}"; do
    if [[ $f == *.sh ]]; then mode=0755; else mode=0644; fi
    target=$f
    if [[ $f == install.sh ]]; then target=update.sh; fi
    if [[ $SRC != "$DEST" || $target != "$f" ]]; then
        tmp=$(mktemp "$DEST/.install.XXXXXX"); install -m "$mode" "$SRC/$f" "$tmp"; mv -fT -- "$tmp" "$DEST/$target"
    else chmod "$mode" "$DEST/$f"; chown root:root "$DEST/$f"; fi
done
rm -f -- "$DEST/os-support.ini" "$DEST/lifecycle.ini"
if [[ ! -e $DEST/config.conf ]]; then install -m 0644 "$SRC/config.conf" "$DEST/config.conf"; fi
[[ -f $DEST/config.conf && ! -L $DEST/config.conf ]] || { echo 'Unsafe config.conf'; exit 1; }
chown root:root "$DEST/config.conf"; chmod 0644 "$DEST/config.conf"
if [[ $SRC != "$DEST" ]] || (( migrate_admin_groups || migrate_colors )); then
    tmp=$(mktemp "$DEST/.config.XXXXXX")
    sed_args=()
    if (( migrate_colors )); then sed_args+=(-e '/^SHOW_COLORS=/d'); fi
    if (( migrate_bars )); then sed_args+=(-e 's/^SHOW_BARS=1$/SHOW_BARS=0/'); fi
    if (( migrate_admin_groups )); then
        sed_args+=(-e '/^ADMIN_GROUPS=/d' -e '/^# Space-separated local\/domain groups allowed to see the automatic SSH summary\.$/d' -e '/^# root is always allowed\.$/d')
    fi
    if (( ${#sed_args[@]} )); then sed "${sed_args[@]}" "$DEST/config.conf" > "$tmp"; else cat "$DEST/config.conf" > "$tmp"; fi
    for key in SHOW_SYSTEM_TIME SHOW_UPDATES SHOW_FAILED_SERVICES SHOW_REBOOT_REQUIRED SHOW_PROJECT_URL SHOW_ZRAM UPDATE_CHECK_INTERVAL; do
        if ! grep -q "^${key}=" "$DEST/config.conf"; then printf '\n'; grep -m1 "^${key}=" "$SRC/config.conf"; fi
    done >> "$tmp"
    chmod 0644 "$tmp"; mv -fT -- "$tmp" "$DEST/config.conf"
fi
source "$DEST/common.sh"
source "$DEST/admin-common.sh"
load_config "$DEST/config.conf"
printf '%s\n' "$DEST" | write_managed "$STATE/install-path"
timeout -k 2 45 bash "$DEST/collect-software.sh" --force || echo "Software inventory pending." >&2
apply_configuration
# The optional BitrixVM menu change defaults to No even with --yes.
if (( assume_yes )); then bitrix_disable_offer </dev/null
else bitrix_disable_offer; fi
[[ -x $DEST/update.sh ]] || exit 1
rm -f -- "$DEST/install.sh"
save_update_state
printf '\nInstalled: %s\nManual run: %s/linux-motd.sh\nUpdate: %s/update.sh\nConfig: %s/config.sh\nUninstall: %s/uninstall.sh\n' "$DEST" "$DEST" "$DEST" "$DEST" "$DEST"
