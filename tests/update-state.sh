#!/usr/bin/env bash
# Run only the updater helpers and download block in a temporary fixture.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
STATE=$tmp/state
DEST=$tmp/install
SRC=$DEST
mkdir -p "$STATE" "$DEST/data"
PROFILE=$tmp/profile SERVICE=$tmp/service TIMER=$tmp/timer
FILES=(install.sh data/VERSION)
local_mode=0 force=0 assume_yes=1
unset LINUX_MOTD_REPOSITORY LINUX_MOTD_BRANCH LINUX_MOTD_FETCHED_SHA
sed -n '/^check_state_file() {/,/^read_update_state || /{ /^read_update_state || /!p; }' install.sh |
    sed "s@/etc/@$tmp/etc/@g; s/== 0:1/== $UID:1/" > "$tmp/helpers"
source "$tmp/helpers"
trusted_path() { [[ $1 == "$DEST/data" ]]; }
mkdir -p "$tmp/etc/systemd/system"
touch "$DEST/update.sh" "$DEST/data/VERSION" "$DEST/config.conf" "$PROFILE" "$SERVICE" "$TIMER" "$tmp"/etc/systemd/system/linux-motd-snapshot.{service,timer}
echo owner/test > "$STATE/repository"
read_update_state
[[ $REPOSITORY == owner/test && $BRANCH == main && -z $commit ]]
sha=0123456789abcdef0123456789abcdef01234567
commit=$sha
save_update_state
[[ ! -e $STATE/repository ]]
read_update_state
commit=$sha
can_skip_archive
reject() { if "$@"; then echo "Unexpected success: $*" >&2; exit 1; fi; }
force=1
reject can_skip_archive
force=0
echo modified > "$DEST/update.sh"
reject can_skip_archive
: > "$DEST/update.sh"
can_skip_archive
BRANCH=dev
reject can_skip_archive
BRANCH=main
mv "$STATE/update.ini" "$tmp/saved"
ln -s "$tmp/saved" "$STATE/update.ini"
reject read_update_state
rm "$STATE/update.ini"
echo '[repository]' > "$STATE/update.ini"
echo 'name=$(false)' >> "$STATE/update.ini"
echo 'branch=main' >> "$STATE/update.ini"
reject read_update_state
cp "$tmp/saved" "$STATE/update.ini"
read_update_state
sed -n '/^if (( ! local_mode )); then/,/^fi$/p' install.sh > "$tmp/download"
# A stub downloaded installer records handoff parameters without installing.
mkdir "$tmp/fixture"
cat > "$tmp/fixture/install.sh" <<'STUB'
printf '%s %s %s %s\n' "$LINUX_MOTD_REPOSITORY" "$LINUX_MOTD_BRANCH" "$LINUX_MOTD_FETCHED_SHA" "$*" > "$RECORD"
STUB
export RECORD=$tmp/record
curl() {
    local url=${!#} suffix out
    case "$url" in
        https://api.github.com/*) printf '%s' "$response"; return 0 ;;
        https://github.com/owner/test/archive/*) ;;
        *) return 1 ;;
    esac
    echo "$url" >> "$tmp/requests"
    if [[ ${fail:-} == yes ]]; then return 1; fi
    while [[ $1 != -o ]]; do shift; done
    out=$2
    suffix=${url##*/}; suffix=${suffix%.tar.gz}
    tar -czf "$out" -C "$tmp" --transform="s/^fixture/test-$suffix/" fixture
}
run_check() ( source "$tmp/download" )
response=$sha
run_check
[[ ! -f $tmp/requests ]]
response=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
run_check
grep -Fxq "owner/test main $response --local -y" "$RECORD"
grep -Fxq "https://github.com/owner/test/archive/$response.tar.gz" "$tmp/requests"
response=malformed
run_check
grep -Fxq 'https://github.com/owner/test/archive/refs/heads/main.tar.gz' "$tmp/requests"
grep -Fxq 'owner/test main  --local -y' "$RECORD"
fail=yes
reject run_check
cmp "$tmp/saved" "$STATE/update.ini"
# Exercise the installer confirmation gate with a declined update.
sed -n '/Configuration and installation directory will be retained/,/^    fi$/p' install.sh > "$tmp/confirm"
grep -q Cancelled "$tmp/confirm"
assume_yes=0
( source "$tmp/confirm"; exit 91 ) <<< n
cmp "$tmp/saved" "$STATE/update.ini"
echo "Update state tests passed"
