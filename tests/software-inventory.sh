#!/usr/bin/env bash
set -eo pipefail
cd "$(dirname "$0")/.."
source ./collect-software.sh
cache=$(mktemp)
trap 'rm -f "$cache"' EXIT
command() {
    if [[ $1 == -v && $2 == dpkg-query ]]; then [[ $backend == dpkg-query ]]; return; fi
    if [[ $1 == -v && $2 == rpm ]]; then return 0; fi
    builtin command "$@"
}
timeout() {
    [[ $1 == -k && $2 == 1s && $3 == 10s && $4 == "$backend" ]] || return 42
    (( status == 0 )) || return "$status"
    if [[ $4 == dpkg-query ]]; then printf 'installed\t'; fi
    printf 'postgresql-server\t13.1\n'
}
for backend in rpm dpkg-query; do
    status=0
    [[ $(lifecycle_inventory) == $'postgresql-server\t13.1' ]]
    for status in 124 1; do
        rc=0
        lifecycle_inventory >/dev/null || rc=$?
        [[ $rc == "$status" ]]
        msg=$(inventory_failure "$rc")
        expected=unavailable
        if (( status == 124 )); then expected=timeout; fi
        [[ $msg == "yellow|Software inventory $expected" ]]
        printf '1700000000\n%s\n' "$msg" > "$cache"
        software_cache_fresh "$cache" 1700000299
        if software_cache_fresh "$cache" 1700000300; then exit 1; fi
    done
done
printf '1700000000\nred|PostgreSQL 13 upstream support ended\n' > "$cache"
software_cache_fresh "$cache" 1700003599
if software_cache_fresh "$cache" 1700003600; then exit 1; fi
[[ -z $(printf '%s\t13.1\n' postgresql-libs postgresql13-libs postgresql-client-13 libpq5 | lifecycle_branches) ]]
[[ $(printf 'postgresql-server\t13.1\n' | lifecycle_branches) == $'PostgreSQL\t13' ]]
echo 'Software inventory tests passed'
