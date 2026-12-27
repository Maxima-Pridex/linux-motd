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
[[ $(check "$pg") == 'dim|PostgreSQL 13 (disabled)' ]]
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
[[ $(check $'postgresql13-server\t13.8\npostgresql-16\t16.1') == 'dim|PostgreSQL 13 (disabled)' ]]
files='postgresql@13-main.service disabled enabled'
units='postgresql.service loaded active exited'
[[ $(check "$pg") == 'dim|PostgreSQL 13 (disabled)' ]]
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
printf '1700000000\ndim|PostgreSQL 13 (disabled)\n' > "$tmp/cache"
[[ $(software_cache_read "$tmp/cache" 1700000001) == 'dim|PostgreSQL 13 (disabled)' ]]
echo 'Server state tests passed'
