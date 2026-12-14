#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
source ./common.sh
export LC_ALL=C TZ=Europe/Moscow
work=$(mktemp -d); trap 'rm -rf -- "$work"' EXIT
export FIXTURE="$work"
mkdir "$work/bin"
export PATH="$work/bin:$PATH"
cat > "$work/bin/dnf" <<'MOCK'
#!/usr/bin/env bash
while [[ ${1:-} != history && $# -gt 0 ]]; do shift; done
case ${2:-} in
    list) cat "$FIXTURE/history";;
    info) cat "$FIXTURE/info-$3";;
    *) exit 2;;
esac
MOCK
cat > "$work/bin/rpm" <<'MOCK'
#!/usr/bin/env bash
[[ ${*: -1} == kernel-core ]] || exit 2
cat "$FIXTURE/kernels"
MOCK
cat > "$work/bin/systemd-detect-virt" <<'MOCK'
#!/usr/bin/env bash
exit "${MOCK_CONTAINER:-1}"
MOCK
chmod +x "$work/bin/"*
cat > "$work/history" <<'HISTORY'
ID | Command line | Date and time | Action(s) | Altered
119 | | 2026-12-13 05:30 | C, E, I, U | 88 EE
118 | install -y dnf-automatic | 2026-12-12 19:24 | I, U | 5
117 | upgrade nginx | 2026-11-24 21:10 | Upgrade | 1
HISTORY
cat > "$work/info-119" <<'INFO'
Transaction ID : 119
Begin time     : Sun 13 Dec 2026 05:30:26 AM MSK
End time       : Sun 13 Dec 2026 05:33:13 AM MSK (167 seconds)
Return-Code    : Success
Command Line   :
INFO
cat > "$work/info-118" <<'INFO'
Transaction ID : 118
End time       : Sat 12 Dec 2026 07:24:59 PM MSK (9 seconds)
Return-Code    : Success
INFO
[[ $(dnf_last_upgrade dnf -C -q) == $(date -d '2026-12-13 05:33:13' +%s) ]]
# Site's successful automatic transaction has the same marker and empty command.
sed 's/119/95/g; s/05:30/04:30/g; s/88 EE/92 EE/g' "$work/history" > "$work/history-site"
sed 's/119/95/g; s/05:30/04:30/g; s/05:33:13/04:33:34/g' "$work/info-119" > "$work/info-95"
mv "$work/history" "$work/history-portal"; mv "$work/history-site" "$work/history"
[[ $(dnf_last_upgrade dnf -C -q) == $(date -d '2026-12-13 04:33:34' +%s) ]]
mv "$work/history-portal" "$work/history"
# Failed transactions with upgrade actions must not be used.
sed -i 's/Success/Failure/' "$work/info-119"
[[ $(dnf_last_upgrade dnf -C -q) == $(date -d '2026-12-12 19:24:59' +%s) ]]
# A missing detailed result must not be presented as a verified old timestamp.
rm "$work/info-119"
if dnf_last_upgrade dnf -C -q; then exit 1; fi
printf '120 | install foo | 2026-12-13 06:00 | Install | 1\n' > "$work/history"
if dnf_last_upgrade dnf; then exit 1; fi
cat > "$work/kernels" <<'KERNELS'
5.14.0-539.el9.x86_64 1000
5.14.0-765.el9.x86_64 2000
5.14.0-772.el9.x86_64 3000
5.14.0-999.el9.aarch64 4000
KERNELS
k=5.14.0-772.el9.x86_64
old=5.14.0-539.el9.x86_64
[[ $(rpm_kernel_status "$old" 2500) == "$k pending" ]]
[[ $(rpm_kernel_status "$old" 3500) == "$k not-running" ]]
[[ $(rpm_kernel_status "$old" 3000) == "$k Unknown" ]]
[[ $(rpm_kernel_status "$old" Unknown) == "$k Unknown" ]]
[[ $(rpm_kernel_status "$k" 3500) == 'N/A none' ]]
if rpm_kernel_status 6.12.0-custom.x86_64 3500; then exit 1; fi
if MOCK_CONTAINER=0 rpm_kernel_status "$old" 3500; then exit 1; fi
sed -i 's/772.el9.x86_64 3000/772.el9.x86_64 (none)/' "$work/kernels"
[[ $(rpm_kernel_status "$old" 3500) == "$k Unknown" ]]
rm "$work/kernels"
if rpm_kernel_status "$old" 3500; then exit 1; fi
printf 'PASS: DNF automatic history, failed/missing transactions, installed kernel and boot time comparison.\n'
# Actual login renderer with an isolated cache, including old cache formats.
mkdir "$work/render" "$work/cache"
cp common.sh config.conf linux-motd.sh VERSION "$work/render/"
sed -i "s|^CACHE_ROOT=.*|CACHE_ROOT=$work/cache|" "$work/render/common.sh"
cache=$work/cache/updates.cache
stamp=$(date -d '2026-12-13 05:33:13' +%s)
# Use a deterministic running kernel and disable the host's reboot marker in fixtures.
sed -i 's|/run/reboot-required|/nonexistent-motd-test-reboot-required|g' "$work/render/linux-motd.sh"
cat > "$work/bin/uname" <<'MOCK'
#!/usr/bin/env bash
if [[ ${1:-} == -r ]]; then echo 5.14.0-539.el9.x86_64; else exec /usr/bin/uname "$@"; fi
MOCK
cat > "$work/bin/busctl" <<'MOCK'
#!/usr/bin/env bash
printf '%s\n' "${MOCK_SCHEDULED_SHUTDOWN:-(st) \"\" 0}"
MOCK
chmod +x "$work/bin/uname" "$work/bin/busctl"
render() {
    printf '%s\t0\tN/A\tUnknown\t%s\t%s\tN/A\t%s\t%s\n' "$(date +%s)" "$stamp" "$1" "$2" "$3" > "$cache"
    COLUMNS=120 bash "$work/render/linux-motd.sh" > "$work/result"
    grep -Fq 'Last update: 2026-12-13 05:33' "$work/result"
}
for reboot in Yes No; do
    render "$reboot" "$k" pending
    grep -Fxq "WARNING: System reboot required with new kernel: $k" "$work/result"
    [[ $(grep -Ec '^WARNING: (System reboot required|Newer kernel)' "$work/result") == 1 ]]
    render "$reboot" "$k" not-running
    grep -Fxq "WARNING: Newer kernel not running after reboot: $k" "$work/result"
    [[ $(grep -Ec '^WARNING: (System reboot required|Newer kernel)' "$work/result") == 1 ]]
    render "$reboot" "$k" Unknown
    grep -Fxq "WARNING: Newer kernel installed but not running: $k" "$work/result"
done
render Yes N/A none
grep -Fxq 'WARNING: System reboot required without a new kernel' "$work/result"
render No N/A none
! grep -Eq '^WARNING: (System reboot required|Newer kernel)' "$work/result"
render Yes N/A Unknown
grep -Fxq 'WARNING: System reboot required' "$work/result"
export MOCK_SCHEDULED_SHUTDOWN="(st) \"reboot\" $(date -d '2026-12-15 04:00:00' +%s)000000"
render Yes N/A Unknown
grep -Fxq 'WARNING: System reboot scheduled for 2026-12-15 04:00' "$work/result"
! grep -Fxq 'WARNING: System reboot required' "$work/result"
render Yes "$k" pending
! grep -q '^WARNING: System reboot required' "$work/result"
unset MOCK_SCHEDULED_SHUTDOWN
render Yes 'invalid value' pending
grep -Fxq 'WARNING: System reboot required' "$work/result"
render No "$old" not-running
! grep -Eq '^WARNING: (System reboot required|Newer kernel)' "$work/result"
# Previous eight-field cache keeps neutral advice; seven-field cache keeps generic advice.
printf '%s\t0\tN/A\tUnknown\t%s\tNo\tN/A\t%s\n' "$(date +%s)" "$stamp" "$k" > "$cache"
COLUMNS=120 bash "$work/render/linux-motd.sh" > "$work/result"
grep -Fxq "WARNING: Newer kernel installed but not running: $k" "$work/result"
printf '%s\t0\tN/A\tUnknown\t%s\tYes\tN/A\n' "$(date +%s)" "$stamp" > "$cache"
COLUMNS=120 bash "$work/render/linux-motd.sh" > "$work/result"
grep -Fxq 'WARNING: System reboot required' "$work/result"
sed -i 's/^SHOW_REBOOT_REQUIRED=1$/SHOW_REBOOT_REQUIRED=0/' "$work/render/config.conf"
render Yes "$k" pending
! grep -Eq '^WARNING: (System reboot required|Newer kernel)' "$work/result"
printf 'PASS: DNF timestamp, all reboot states, old caches and disabled alerts.\n'

# Native dates: missing, future, most recent, and completed journal vs estimate.
mkdir "$work/stamps"
now=$(date +%s); t1=$((now-300)); t2=$((now-100))
if apt_check_stamp "$work/stamps"; then exit 1; fi
touch -d "@$t1" "$work/stamps/update-stamp"
[[ $(apt_check_stamp "$work/stamps") == "$t1 native" ]]
touch -d "@$t2" "$work/stamps/update-success-stamp"
[[ $(apt_check_stamp "$work/stamps") == "$t2 native" ]]
# Both files exist: prefer the newest periodic stamp (cloud scenario).
touch -d "@$t1" "$work/stamps/update-success-stamp"
touch -d "@$t2" "$work/stamps/update-stamp"
[[ $(apt_check_stamp "$work/stamps") == "$t2 native" ]]
# Success hook alone (manual update or no periodic stamp).
rm "$work/stamps/update-stamp"
[[ $(apt_check_stamp "$work/stamps") == "$t1 native" ]]
touch -d "@$t1" "$work/stamps/update-stamp"
touch -d "@$((now+100))" "$work/stamps/update-success-stamp"
[[ $(apt_check_stamp "$work/stamps") == "$t1 native" ]]
# Neither stamp is valid: fail rather than report a future date.
touch -d "@$((now+100))" "$work/stamps/update-stamp"
if apt_check_stamp "$work/stamps"; then exit 1; fi
cat > "$work/bin/journalctl" <<'MOCK'
#!/bin/bash
# Reproduce systemd 252: --grep returns no entries despite matching messages.
for arg in "$@"; do
    [[ $arg != --grep* ]] || exit 1
done
[[ " $* " == *" -n 1000 "* && " $* " == *" -o short-unix "* ]] || exit 2
printf '%s\n' "${MOCK_JOURNAL:-}"
exit "${MOCK_JOURNAL_RC:-0}"
MOCK
chmod +x "$work/bin/journalctl"
touch -d "@$t2" "$work/stamps/last_makecache"
[[ $(MOCK_JOURNAL="$t1.456789 host dnf[123]: Metadata cache created." dnf_check_stamp "$work/stamps/last_makecache") == "$t1 native" ]]
# Realistic mixed journal: only the latest valid completion counts, not
# later skipped runs, systemd success messages or similar error messages.
entries=$(printf '%s\n' \
    "$t1.111111 host dnf[12061]: Metadata cache created." \
    "$t2.418041 host dnf[12061]: Metadata cache created." \
    "$((t2+1)).100000 host systemd[1]: Finished dnf makecache." \
    "$((t2+2)).100000 host dnf[13240]: Metadata cache refreshed recently." \
    "$((t2+3)).100000 host dnf[13241]: ERROR: Metadata cache created. Failed." \
    "$((t2+4)).100000 host dnf[13241]: ERROR: Metadata cache created." \
    "$((now+100)).100000 host dnf[13242]: Metadata cache created." \
    "invalid host dnf[13243]: Metadata cache created.")
[[ $(MOCK_JOURNAL="$entries" dnf_check_stamp "$work/stamps/last_makecache") == "$t2 native" ]]
[[ $(MOCK_JOURNAL="$entries" dnf_check_stamp "$work/stamps/missing") == "$t2 native" ]]
[[ $(MOCK_JOURNAL="$t1.100000 host dnf[123]: Metadata cache refreshed recently." dnf_check_stamp "$work/stamps/last_makecache") == "$t2 estimate" ]]
[[ $(MOCK_JOURNAL="$entries" MOCK_JOURNAL_RC=1 dnf_check_stamp "$work/stamps/last_makecache") == "$t2 estimate" ]]
[[ $(dnf_check_stamp "$work/stamps/last_makecache") == "$t2 estimate" ]]
if dnf_check_stamp "$work/stamps/missing"; then exit 1; fi
# Primary APT completion date must render without an approximation prefix.
printf '%s\t0\t0\t%s\t%s\tNo\tN/A\tN/A\tnone\tnative\n' "$now" "$t1" "$stamp" > "$cache"
COLUMNS=120 bash "$work/render/linux-motd.sh" > "$work/result"
grep -Fq "Last check: $(date -d "@$t1" '+%Y-%m-%d %H:%M')" "$work/result"
# Rendering an approximate date must remain compatible with the existing cache.
printf '%s\t0\tN/A\t%s\t%s\tNo\tN/A\tN/A\tnone\testimate\n' "$now" "$t1" "$stamp" > "$cache"
COLUMNS=120 bash "$work/render/linux-motd.sh" > "$work/result"
grep -Fq "Last check: ~$(date -d "@$t1" '+%Y-%m-%d %H:%M')" "$work/result"
printf 'PASS: native APT dates, DNF completion/fallback, and approximate cache display.\n'
mkdir -p "$work/py/apt/progress"
cat > "$work/py/apt_pkg.py" <<'PY'
from types import SimpleNamespace as S
import os
class Config:
    def set(self, *args): pass
config = Config()
def init_config(): pass
def init_system(): pass
def version_compare(a,b): return (int(a)>int(b))-(int(a)<int(b))
class Cache:
    def __init__(self, *args):
        self.file_list = [] if os.getenv('NO_SEC') else [S(origin='Ubuntu', archive='resolute-security', codename='resolute')]
PY
cat > "$work/py/apt/__init__.py" <<'PY'
from types import SimpleNamespace as S
import os
secure = S(trusted=True, origin='Ubuntu', archive='resolute-security')
normal = S(trusted=True, origin='Ubuntu', archive='resolute-updates')
unsafe = S(trusted=False, origin='Ubuntu', archive='resolute-security')
def v(n, *o): return S(version=str(n), origins=o)
def p(versions, installed=1, candidate=3):
    return S(is_installed=True, is_upgradable=True, installed=v(installed), candidate=v(candidate), versions=versions)
class Cache:
    def __init__(self, memonly=False): assert memonly
    def __iter__(self):
        if os.getenv('NO_UPDATES'): return iter([])
        return iter([p([v(3,normal),v(2,secure)]), p([v(3,normal),v(2,unsafe)]), p([v(3,normal),v(1,secure)]), p([v(3,normal),v(4,secure)])])
PY
printf 'class OpProgress: pass\n' > "$work/py/apt/progress/base.py"
touch "$work/py/apt/progress/__init__.py"
[[ $(PYTHONPATH="$work/py" apt_local_counts ubuntu resolute) == '4;1' ]]
[[ $(NO_SEC=1 PYTHONPATH="$work/py" apt_local_counts ubuntu resolute) == '4;Unknown' ]]
[[ $(NO_UPDATES=1 PYTHONPATH="$work/py" apt_local_counts ubuntu resolute) == '0;0' ]]
if apt_local_counts ubuntu resolute "$work/no-python"; then exit 1; fi
printf 'PASS: local Python APT fallback, superseded security updates, trusted origin, absent indexes and zero updates.\n'
