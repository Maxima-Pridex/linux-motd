#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export DEST=$tmp/old SRC=$tmp/new
mkdir -p "$DEST/data" "$SRC/data"
sed -n '/^# Update preview\./,/^# End update preview/p' install.sh >"$tmp/show"
echo 'update_preview' >> "$tmp/show"
export TERM=xterm NO_COLOR=
export saved_commit=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
export commit=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
printf '2.7.0\n' | tee "$DEST/VERSION" > "$SRC/VERSION"
echo VERSION=2026.12.31.1 > "$DEST/data/VERSION"
echo VERSION=2026.12.31.2 > "$SRC/data/VERSION"
preview() { script -qec 'bash -eu "$SRC/../show"' /dev/null | tr -d '\r'; }
green=$'\033[1;32m'
reset=$'\033[0m'
plain=$(bash -eu "$tmp/show")
echo "$plain"
[[ $plain != *$'\033'* && $plain == *'Data version'* ]]
out=$(preview)
[[ $out == *"Downloaded:  2.7.0"*"${green}2026.12.31.2${reset}"*"${green}bbbbbbbbbbbb${reset}" ]]
[[ ${out%Downloaded:*} != *$'\033'* ]]
[[ $(NO_COLOR=1 preview) == "$plain" ]]
[[ $(TERM=dumb preview) == "$plain" ]]
cp "$DEST/data/VERSION" "$SRC/data/VERSION"
commit=$saved_commit
[[ $(preview) != *$'\033'* ]]
echo 2.6.0 > "$DEST/VERSION"
[[ $(preview) == *"${green}2.7.0${reset}"* ]]
commit=aaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbbb
[[ $(preview) == *"${green}aaaaaaaaaaaab${reset}" ]]
saved_commit=
rm "$DEST/data/VERSION"
out=$(preview)
[[ $out == *unknown* && $out != *"${green}2026"* && $out != *"${green}aaaa"* ]]
echo 'Update preview tests passed'
