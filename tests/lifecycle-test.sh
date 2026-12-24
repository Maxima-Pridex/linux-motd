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

jvm=$(mktemp -d)
trap 'rm -rf "$jvm"' EXIT
[[ -z $(java_summary lifecycle.ini 2026-12-24 "$jvm" "$jvm/missing") ]]
java_fixture() {
    mkdir -p "$jvm/$1/bin"
    printf '#!/bin/sh\ntouch "%s/ran"\n' "$jvm" > "$jvm/$1/bin/java"
    chmod +x "$jvm/$1/bin/java"
    printf 'JAVA_VERSION="%s"\nIMPLEMENTOR="%s"\n' "$2" "$3" > "$jvm/$1/release"
}
java_fixture a 1.8.0_482 'Red Hat, Inc.'
java_fixture b 17.0.12 'Eclipse Adoptium'
java_fixture c 21.0.7 Ubuntu
java_fixture d 26.0.1 'Eclipse Adoptium'
java_fixture e 31.0.2 Unknown
java_fixture f 11.0.28 CentOS
java_fixture g 1.8.0_475 'Red Hat, Inc.'
ln -s "$jvm/b" "$jvm/link"
ln -s "$jvm/b/bin/java" "$jvm/default"
printf 'touch "%s/ran"\n' "$jvm" >> "$jvm/c/release"
result=$(java_summary lifecycle.ini 2026-12-24 "$jvm" "$jvm/default")
[[ ! -e $jvm/ran && $(grep -c '^row|' <<< "$result") == 7 ]]
[[ $(grep -c '^red|' <<< "$result") == 2 ]]
grep -Fq '17.0.12* Temurin|Support >= 2029-01' <<< "$result"
grep -Fq 'Java 8 Red Hat full support ended 2026-11-30' <<< "$result"
grep -Fq 'Ubuntu Pro: up to 2034' <<< "$result"
grep -Fq '31.0.2 Other|Support: unknown' <<< "$result"
grep -Fq 'RHEL reference: 2024-10-31' <<< "$result"
result=$(java_summary lifecycle.ini 2026-10-31 "$jvm" "$jvm/default")
[[ $(grep -c '^yellow|' <<< "$result") == 1 ]]
echo 'Java lifecycle tests passed.'
