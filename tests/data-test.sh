#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
REPOSITORY=Maxima-Pridex/linux-motd
SRC=$work/source
DEST=$work/installed
mkdir "$SRC" "$DEST" "$work/linux-motd-main"
cp -r data *.sh VERSION config.conf "$work/linux-motd-main/"
cp install.sh VERSION "$SRC/"
tar -czf "$work/source.tar.gz" -C "$work" linux-motd-main
# Legacy and modern handoff, isolated from the real installer state.
local_mode=1
trusted_path() { [[ ! -L $1 ]]; }
stat() { if [[ $* == *'%u:%a'* ]]; then echo 0:700; else command stat "$@"; fi; }
block=$(sed -n '/^# Older online installers/,/^\[\[ -s .*compatibility.ini/p' install.sh)
[[ $block == *SCHEMA_VERSION* ]]
source <(printf '%s\n' "$block")
diff -r data "$SRC/data"
sed -i 's/^SCHEMA_VERSION=.*/SCHEMA_VERSION=2/' "$SRC/data/VERSION"
if (source <(printf '%s\n' "$block")); then exit 1; fi
archive=$work/source.tar.gz
source_dir=$work/modern
mkdir -p "$source_dir/data"
WORK=$work
tar -tzf "$archive" > "$WORK/members"
source <(sed -n '/^        prefix=.*-main\//,/^        done < .*members/p' install.sh)
diff -r data "$source_dir/data"
cmp install.sh "$source_dir/install.sh"
unset -f stat
# Exercise collector in an isolated directory without root or systemd.
sed '/^    (( EUID == 0 ))/d' collect-software.sh > "$source_dir/test-cache.sh"
sed -i "s|^CACHE_ROOT=.*|CACHE_ROOT=$work/cache|" "$source_dir/common.sh"
bash "$source_dir/test-cache.sh" --force
cache=$work/cache/software.cache
[[ $(head -1 "$cache") =~ ^[0-9]{10}$ && $(stat -c %a "$cache") == 644 ]]
echo 'yellow|fixture' >> "$cache"
bash "$source_dir/test-cache.sh"
grep -q fixture "$cache"
bash "$source_dir/test-cache.sh" --force
if grep -q fixture "$cache"; then exit 1; fi
echo 'PASS: offline data, legacy and modern archive handoff, schema rejection, cache refresh.'
