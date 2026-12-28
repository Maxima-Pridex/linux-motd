#!/usr/bin/env bash
set -eo pipefail
cd "$(dirname "$0")/.."
source ./collect-software.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
PROC=$tmp
mkdir "$tmp/22"
ln -s /usr/lib/postgresql/16/bin/postgres "$tmp/22/exe"
files='postgresql.service disabled disabled'
units='other.service loaded active running'
procs='1 0 systemd'
timeout() {
    case " $* " in
        *' list-unit-files '*) echo "$files" ;;
        *' list-units '*) echo "$units" ;;
        *' ps '*) echo "$procs" ;;
        *) return 1 ;;
    esac
}
pg=$'postgresql-server\t13.8'
check() { installed_alerts "$INI" 2026-12-27 "$1"; }
[[ $(check "$pg") == 'dim|DISABLED: PostgreSQL 13 upstream support ended 2025-11-13 (409 days ago)' ]]
[[ -z $(check $'postgresql\t13.8\npostgresql-client-13\t13.8\nlibpq\t13.8\nmysql-client\t8.0\nredis-tools\t6.2\nphp-pgsql\t8.2\nlibmemcached\t1.6') ]]
[[ $(check $'php-cli\t8.2') == red* ]]
units='postgresql.service loaded active running'
[[ $(check "$pg") == red* ]]
units='postgresql.service loaded failed failed'
out=$(check "$pg")
[[ $out == *'service failed'* && $out == *'red|'* ]]
units='postgresql.service loaded inactive dead'
files='postgresql.service enabled disabled'
out=$(check "$pg")
[[ $out == *'enabled but not running'* && $out == *'red|'* ]]
files='postgresql.service disabled enabled'
procs='11 1 postgres'
[[ $(check "$pg") == red* ]]
procs='22 1 postgres'
files=$'postgresql-13.service disabled enabled\npostgresql@16-main.service disabled enabled'
units=$'postgresql.service loaded active exited\npostgresql@16-main.service loaded active running'
[[ $(check $'postgresql13-server\t13.8\npostgresql-16\t16.1') == 'dim|DISABLED: PostgreSQL 13 upstream support ended 2025-11-13 (409 days ago)' ]]
files='postgresql@13-main.service disabled enabled'
units='postgresql.service loaded active exited'
[[ $(check "$pg") == 'dim|DISABLED: PostgreSQL 13 upstream support ended 2025-11-13 (409 days ago)' ]]
files='other.service disabled disabled'
procs='1 0 systemd'
[[ $(check "$pg") == red* ]]
units=''
files='postgresql.service disabled enabled'
[[ $(check "$pg") == red* ]]
units='other.service loaded active running'
for item in 'mysql-server mysqld' 'percona-server-server mysql' 'MariaDB-server mariadb' 'firebird3.0-server firebird3.0' 'redis-server redis' 'memcached memcached'; do
    files="${item#* }.service disabled enabled"
    [[ $(check "${item% *}"$'\t1.2') == dim* ]]
done
files='redis-server.service disabled enabled'
procs='10 1 redis-server'
[[ $(check $'redis\t1.2') == yellow* ]]
printf '1700000000\ndim|DISABLED: PostgreSQL 13 upstream support ended 2025-11-13 (409 days ago)\n' > "$tmp/cache"
[[ $(software_cache_read "$tmp/cache" 1700000001) == 'dim|DISABLED: PostgreSQL 13 upstream support ended 2025-11-13 (409 days ago)' ]]
files='postgresql.service masked enabled'
units='postgresql.service masked inactive dead'
procs='1 0 systemd'
[[ $(check "$pg") == 'dim|MASKED: PostgreSQL 13 upstream support ended 2025-11-13 (409 days ago)' ]]
[[ $(check $'postgresql-server\t15.1') == 'dim|MASKED: PostgreSQL 15 upstream support ends 2027-11-11 (319 days left)' ]]
for day in 12 13 14; do
    case $day in
        12) expected='ends 2025-11-13 (1 day left)' ;;
        13) expected='ends today (2025-11-13)' ;;
        14) expected='ended 2025-11-13 (1 day ago)' ;;
    esac
    [[ $(installed_alerts "$INI" "2025-11-$day" "$pg") == "dim|MASKED: PostgreSQL 13 upstream support $expected" ]]
done
procs='11 1 postgres'
[[ $(check "$pg") == red* ]]
procs='1 0 systemd'
units='postgresql.service masked active running'
[[ $(check "$pg") == red* ]]
units='postgresql.service masked failed failed'
out=$(check "$pg")
[[ $out == *'service failed'* && $out == *'red|'* && $out != *'dim|'* ]]
units='other.service loaded active running'
files='memcached.service masked-runtime enabled'
[[ $(check $'memcached\t1.6') == 'dim|MASKED: Memcached 1.6 upstream support: EOL unknown' ]]
files='memcached.service enabled enabled'
units='memcached.service loaded active running'
mc=$'memcached\t1.6.40-1ubuntu0.3'
[[ -z $(installed_alerts "$INI" 2027-06-25 "$mc") ]]
for day in 26 27; do
    [[ $(installed_alerts "$INI" "2027-06-$day" "$mc") == 'yellow|Memcached 1.6 upstream support: EOL unknown (review due)' ]]
done
[[ $(check $'memcached\t1.60.0') == 'yellow|Memcached 1.60 upstream support: EOL unknown' ]]
echo 'Server state tests passed'
