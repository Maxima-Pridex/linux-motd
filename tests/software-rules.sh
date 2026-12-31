#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
source ./collect-software.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp "$RULES" "$tmp/compat.ini"
cp "$INI" "$tmp/dates.ini"
RULES=$tmp/compat.ini
INI=$tmp/dates.ini
expect() {
    local want=$1 got
    shift
    got=$("$@") || { echo "Failed: $*" >&2; exit 1; }
    [[ $want == "$got" ]] || { echo "$*: expected '$want', got '$got'" >&2; exit 1; }
}
cat >>"$INI" <<'DATA'

[software:PHP]
99.*=2030-01-01
99.2.*=2031-01-01
99.2.1=2032-01-01
99.2=2033-01-01
99.3.*=2031-02-29
DATA
expect 2032-01-01 lifecycle_date "$INI" PHP 99.2.1
expect 2033-01-01 lifecycle_date "$INI" PHP 99.2
expect 2031-01-01 lifecycle_date "$INI" PHP 99.2.4
expect 2030-01-01 lifecycle_date "$INI" PHP 99.20.4
if lifecycle_date "$INI" PHP 99.3.1; then exit 1; else [[ $? == 2 ]]; fi
expect 2029-04-30 lifecycle_date "$INI" 'Percona Server' 8.4.11 estimate
expect 2027-06-26 lifecycle_date "$INI" Memcached 1.6.2 review
expect 2028-11-14 lifecycle_date "$INI" DotNet 10.0.12
expect 2027-12-31 lifecycle_date "$INI" RedHatJava 17 || exit 1
expect $'PHP\t8.4' lifecycle_branches <<< $'php8.4-cli\t2:8.4.1-ubuntu1\nphp-fpm\t8.4.2\nphp-mysql\t8.4.2'
expect $'PHP\t99.2.4' lifecycle_branches <<< $'php\t99.2.4'
expect $'PostgreSQL\t15' lifecycle_branches <<< $'postgresql-15\t15.3'
expect $'PostgreSQL\t9.6' lifecycle_branches <<< $'postgresql-9.6\t9.6.12'
expect $'PostgreSQL\t9.3' lifecycle_branches <<< $'postgresql-9.3\t9.3.1'
expect $'Node.js\t99' lifecycle_branches <<< $'nodejs\t99.0.1'
expect $'Redis\t7.2' lifecycle_branches <<< $'redis-server:amd64\t5:7.2.17'
expect $'Percona Server\t8.4' lifecycle_branches <<< $'percona-server-server\t8.4.11-12'
expect '' lifecycle_branches <<< $'postgresql-client-16\t16.1'
cat >>"$RULES" <<'DATA'

[Nextcloud.99]
PHP=9.0
[Bitrix.98]
PHP=>=9.0
[BookStack.97.12]
PHP=>=9.0
[Duplicati.NET99]
example=>=8
DATA
today=2026-12-30
os=example
release=7
expect 'red|Duplicati (.NET 99) requires example >=8 (running 7)' duplicati_compat 99.0
expect '' duplicati_compat 99.1
os=Ubuntu
release=20.04
expect 'red|Duplicati (.NET 10) requires Ubuntu >=22.04 (running 20.04)' duplicati_compat 10.0
echo -e 'ID=example\nID_LIKE=ubuntu\nVERSION_ID="7.1"' > "$tmp/os"
expect 'example 7.1' os_pair "$tmp/os"
echo -e 'ID=ubuntu\nVERSION_ID=22.04' > "$tmp/os"
expect 'Ubuntu 22.04' os_pair "$tmp/os"
touch "$tmp/occ"
echo "\$OC_VersionString = '99.1.2';" >"$tmp/version.php"
expect Nextcloud.99 web_marker "$tmp"
mkdir -p "$tmp/b/bitrix/modules/main/install" "$tmp/web/app"
echo "'VERSION' => '98.1.4'" >"$tmp/b/bitrix/modules/main/install/version.php"
expect Bitrix.98 web_marker "$tmp/b"
touch "$tmp/web/artisan"
echo 'bookstackapp/bookstack' >"$tmp/web/composer.json"
echo v97.12.3 >"$tmp/web/version"
expect BookStack.97.12 web_marker "$tmp/web"
expect BookStack.26.12 app_section BookStack 26.12.1
expect BookStack.26 app_section BookStack 26.11.1
expect '' app_section BookStack 96.11.1
echo 'Software rule tests passed'
