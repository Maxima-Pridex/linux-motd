#!/usr/bin/env bash
set -eo pipefail
cd "$(dirname "$0")/.."
source ./common.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
ini=data/lifecycle.ini
for pair in 8.10:2029-03-01 9.9:2032-05-31 10.2:2035-05-31; do
    printf 'ID=almalinux\nVERSION_ID="%s"\n' "${pair%:*}" >"$tmp/os"
    [[ $(os_support_date "$tmp/os" "$tmp" "$ini") == "${pair#*:}" ]]
done
echo SUPPORT_END=2034-01-01 >>"$tmp/os"
[[ $(os_support_date "$tmp/os" "$tmp" "$ini") == 2034-01-01 ]]
alerts() { lifecycle_alerts "$ini" 2026-12-26 '' '' "$1"; }
[[ -z $(alerts $'php\t8.5.0') ]]
[[ $(alerts $'php\t8.2.1') == red* ]]
[[ $(alerts $'php\t8.9.0\nphp-cli\t8.9.0') == 'yellow|PHP 8.9 upstream support: EOL unknown' ]]
[[ -z $(alerts $'percona-server-server\t8.4.11') ]]
[[ -z $(alerts $'percona-server-server\t9.7.1') ]]
[[ $(alerts $'percona-server-server\t8.0.46') == red* ]]
sed '/^\[software:Percona Server\]/a 8.4=2026-12-29' "$ini" >"$tmp/test"
ini=$tmp/test
[[ $(alerts $'percona-server-server\t8.4.11') == red* ]]
sed -i 's/2026-12-29/2026-02-31/' "$ini"
[[ $(alerts $'percona-server-server\t8.4.11') == yellow*unknown* ]]
ini=data/lifecycle.ini
check_date() { lifecycle_alerts "$ini" "$1" '' '' "$2"; }
ps=$'percona-server-server\t8.4.11'
redis=$'redis-server\t8.12.0'
[[ -z $(check_date 2028-10-31 "$ps") ]]
[[ $(check_date 2028-11-01 "$ps") == yellow*2029-04* ]]
[[ $(check_date 2030-01-01 "$ps") == yellow* ]]
[[ -z $(alerts "$redis") ]]
[[ $(check_date 2027-03-01 "$redis") == yellow*review* ]]
[[ $(alerts $'redis-server\t8.99.0') == yellow*unknown* ]]
echo PASS
