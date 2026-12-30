#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
source ./common.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat >"$tmp/test.ini" <<'INI'
[os:sample]
7.3.8=2029-01-01
7.3.*=2030-01-01
7.*=2031-01-01
8=2032-01-01
8.*=2033-01-01
9.1=2034-01-01
INI
printf 'series,eol\nnoble,2029-05-31\n' >"$tmp/ubuntu.csv"
check_date() {
    local actual
    printf 'ID="%s"\nVERSION_ID="%s"\nVERSION_CODENAME=noble\nSUPPORT_END=%s\n' "$1" "$2" "${5:-}" >"$tmp/release"
    actual=$(os_support_date "$tmp/release" "$tmp" "${4:-data/lifecycle.ini}" || echo unknown)
    [[ $actual == "$3" ]] || { echo "$1 $2 expected $3, got $actual"; exit 1; }
}
check_date sample 7.3.8 2029-01-01 "$tmp/test.ini"
check_date sample 7.3.9 2030-01-01 "$tmp/test.ini"
check_date sample 7.3 2030-01-01 "$tmp/test.ini"
check_date sample 7.30 2031-01-01 "$tmp/test.ini"
check_date sample 8 2032-01-01 "$tmp/test.ini"
check_date sample 8.0 2033-01-01 "$tmp/test.ini"
check_date sample 9.10 unknown "$tmp/test.ini"
check_date sample 9.1.1 unknown "$tmp/test.ini"
check_date sample 7.3 2040-01-01 "$tmp/test.ini" 2040-01-01
check_date ubuntu 24.04 2029-05-31 "$tmp/test.ini" 2040-01-01
check_date redos 7.3.8 2026-12-31
check_date redos 7.4 unknown
check_date redos 8.0.3 2029-12-31
check_date rocky 9.10 2032-05-31
check_date almalinux 8.10 2029-05-31
check_date linuxmint 27 2031-04-30
check_date centos 10 2030-05-31
check_date other 8 unknown
echo "OS lifecycle tests passed"
