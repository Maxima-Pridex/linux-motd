#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source ./common.sh
check() { [[ $(lifecycle_warning 'PHP 8.2 upstream support' 2026-12-31 "$1") == "$2" ]]; }
check 2026-11-30 ''
check 2026-12-01 'yellow|PHP 8.2 upstream support ends 2026-12-31 (30 days left)'
check 2026-12-31 'yellow|PHP 8.2 upstream support ends today (2026-12-31)'
check 2027-01-01 'red|PHP 8.2 upstream support ended 2026-12-31 (1 day ago)'
[[ -z $(lifecycle_warning test 2026-02-30 2026-02-01) ]]
[[ $(lifecycle_date lifecycle.ini PHP 8.2) == 2026-12-31 ]]
! lifecycle_date lifecycle.ini Firebird 3.0
! lifecycle_date lifecycle.ini PHP 9.9
lifecycle_inventory() { printf '%s\n' $'php8.2-fpm\t8.2.31-1' $'php8.2-cli:amd64\t8.2.31-1' $'php8.1-cli\t8.1.33' $'percona-server-server\t8.0.46-37' $'mariadb-server\t1:10.11.14-1' $'postgresql-14\t14.25-1' $'postgresql15-server\t15.20' $'firebird3.0-server\t3.0.14' $'redis\t7.0.15' $'nodejs\t20.20.2' $'mysql-client\t5.7.44' $'libpq5\t14.25'; }
actual=$(lifecycle_alerts lifecycle.ini 2026-12-15 2026-12-31 'Example OS')
[[ $(grep -c 'PHP 8.2' <<< "$actual") == 1 ]]
[[ $(grep -c '^yellow|' <<< "$actual") == 2 ]]
[[ $(grep -c '^red|' <<< "$actual") == 5 ]]
for p in 'PHP 8.1' 'Percona Server 8.0' 'PostgreSQL 14' 'Redis 7.0' 'Node.js 20'; do grep -Fq "$p upstream support ended" <<< "$actual"; done
! grep -Eq 'MariaDB|Firebird|MySQL|PostgreSQL 15' <<< "$actual"
printf 'Lifecycle tests passed.\n'
