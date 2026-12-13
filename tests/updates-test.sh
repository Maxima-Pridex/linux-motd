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
chmod +x "$work/bin/uname"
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
