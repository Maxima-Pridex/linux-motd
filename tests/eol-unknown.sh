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
[[ $(alerts $'percona-server-server\t8.4.11') == yellow*2029-04* ]]
[[ $(alerts $'percona-server-server\t9.7.1') == yellow*2031-04* ]]
[[ $(alerts $'percona-server-server\t8.0.46') == red* ]]
sed '/^\[software:Percona Server\]/a 8.4=2026-12-29' "$ini" >"$tmp/test"
ini=$tmp/test
[[ $(alerts $'percona-server-server\t8.4.11') == red* ]]
sed -i 's/2026-12-29/2026-02-31/' "$ini"
[[ $(alerts $'percona-server-server\t8.4.11') == yellow*unknown* ]]
echo PASS
