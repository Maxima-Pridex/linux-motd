#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
source ./common.sh
work=$(mktemp -d)
trap 'chmod -R u+rwx "$work"; rm -rf -- "$work"' EXIT

expect_status() {
    local expected=$1 actual=0; shift
    "$@" >/dev/null || actual=$?
    [[ $actual == "$expected" ]]
}
expect_status 2 motd_capture bash -c 'echo "Permission denied" >&2; exit 1'
expect_status 2 motd_capture bash -c 'echo "Operation not permitted" >&2; exit 1'
expect_status 1 motd_capture bash -c 'echo "No such file or directory" >&2; exit 1'
expect_status 0 motd_capture bash -c 'echo "Permission denied"'
expect_status 1 fs_stats "$work/missing"
expect_status 1 read_cache "$work/missing" ignored
if (( EUID != 0 )); then
    mkdir -p "$work/private/mount"
    chmod 000 "$work/private"
    expect_status 2 fs_stats "$work/private/mount"
    expect_status 2 read_cache "$work/private/cache" ignored
fi

# Validate the actual migration against an existing customized configuration.
SRC=$work/src; DEST=$work/dest
mkdir "$SRC" "$DEST"
cp config.conf "$SRC/config.conf"
cp config.conf "$DEST/config.conf"
printf '\n# Space-separated local/domain groups allowed to see the automatic SSH summary.\n# root is always allowed.\nADMIN_GROUPS=mtg-admins\n# keep this comment\n' >> "$DEST/config.conf"
sed -i 's/WARN_PERCENT=80/WARN_PERCENT=75/' "$DEST/config.conf"
validate_config "$DEST/config.conf"
migrate_bars=0; migrate_admin_groups=1
block=$(sed -n '/^if \[\[ \$SRC != "\$DEST" \]\] || (( migrate_admin_groups )); then$/,/^source "\$DEST\/common.sh"/{ /^source "\$DEST\/common.sh"/!p; }' install.sh)
[[ -n $block ]]
source <(printf '%s\n' "$block")
! grep -q '^ADMIN_GROUPS=' "$DEST/config.conf"
grep -Fxq 'WARN_PERCENT=75' "$DEST/config.conf"
grep -Fxq '# keep this comment' "$DEST/config.conf"
validate_config "$DEST/config.conf"

# Use a real PTY and the actual program; use a legacy config that would
# previously have blocked the current non-root user.
cp common.sh linux-motd.sh lifecycle.ini VERSION "$work/"
cp config.conf "$work/config.conf"
printf 'ADMIN_GROUPS=nonexistent-group\n' >> "$work/config.conf"
if command -v script >/dev/null; then
    (cd "$work"; SSH_TTY=/dev/pts/test SSH_CONNECTION='127.0.0.1 12345 127.0.0.1 22' NO_COLOR=1 \
        script -qec 'stty cols 120; bash ./linux-motd.sh --login' /dev/null) > "$work/output"
    grep -Fq "Linux MOTD v$(cat VERSION)" "$work/output"
    # Non-SSH or non-PTY invocations still produce no automatic output.
    [[ -z $(SSH_TTY=/dev/pts/test SSH_CONNECTION=test bash "$work/linux-motd.sh" --login) ]]
    [[ -z $(cd "$work"; env -u SSH_TTY -u SSH_CONNECTION script -qec 'bash ./linux-motd.sh --login' /dev/null) ]]
fi
mkdir "$work/bin"
cat > "$work/bin/stat" <<'MOCK'
#!/bin/bash
if [[ ${1:-} == -f ]]; then
    printf 'stat: Permission denied\n' >&2
    exit 1
fi
exec /usr/bin/stat "$@"
MOCK
chmod +x "$work/bin/stat"
PATH="$work/bin:$PATH" COLUMNS=120 bash "$work/linux-motd.sh" > "$work/denied-output"
grep -Fq 'Permission denied' "$work/denied-output"
grep -Fq 'System updates' "$work/denied-output"
printf 'PASS: all-user PTY output, noninteractive guards, config migration and permission classification.\n'
