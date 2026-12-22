#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
source ./common.sh
export LC_ALL=C TZ=Europe/Moscow
work=$(mktemp -d); trap 'rm -rf -- "$work"' EXIT
# Mock only read-only queries. No real service, package, or reboot changes.
MOCK_MANAGER=apt
command() {
    if [[ ${1:-} == -v ]]; then
        case ${2:-} in
            apt-get|apt-config|unattended-upgrade) [[ $MOCK_MANAGER == apt ]]; return;;
            dnf) [[ $MOCK_MANAGER == dnf ]]; return;;
            systemctl|busctl) return 0;;
        esac
    fi
    builtin command "$@"
}
motd_unit_snapshot() { cat "$work/units"; }
timeout() {
    case " $* " in
        *' apt-config dump '*) cat "$work/apt";;
        *' busctl '*) printf '%s\n' "${shutdown_property:-(st) \"\" 0}";;
        *) return 1;;
    esac
}
assert_equal() {
    if [[ $1 != "$2" ]]; then printf 'FAIL: expected <%s>, got <%s>\n' "$2" "$1" >&2; exit 1; fi
    ((checks+=1))
}
checks=0
unit() {
    printf 'Id=%s\nLoadState=%s\nActiveState=%s\nNextElapseUSecRealtime=%s\nTriggers=%s\nExecStart=%s\n\n' "$1" "${5:-loaded}" "$2" "$3" "${1%.timer}.service" "${4:-}"
}
apt_units() {
    local check=$1 install=$2 mode=$3 date=${4:-Tue 2026-12-15 06:44:07 MSK}
    {
        unit apt-daily.timer "$check" 'Tue 2026-12-15 01:09:07 MSK'
        unit apt-daily-upgrade.timer "$install" "$date"
        unit apt-daily.service inactive '' '{ path=/usr/lib/apt/apt.systemd.daily ; argv[]=/usr/lib/apt/apt.systemd.daily update ; ignore_errors=no ; }'
        unit apt-daily-upgrade.service inactive '' "{ path=/usr/lib/apt/apt.systemd.daily ; argv[]=/usr/lib/apt/apt.systemd.daily${mode:+ $mode} ; ignore_errors=no ; }"
    } > "$work/units"
}
cat > "$work/apt" <<'APT'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT
apt_units active active install
assert_equal "$(motd_update_schedule)" 'Check 2026-12-15 01:09 / Install 06:44. No auto reboot'
cat >> "$work/apt" <<'APT'
Unattended-Upgrade::Automatic-Reboot "true";
Unattended-Upgrade::Automatic-Reboot-Time "04:00";
APT
assert_equal "$(motd_update_schedule)" 'Check 2026-12-15 01:09 / Install 06:44. Reboot at 04:00 if required'
apt_units active active install 'Wed 2026-12-16 06:44:07 MSK'
assert_equal "$(motd_update_schedule)" 'Check 2026-12-15 01:09 / Install 2026-12-16 06:44. Reboot at 04:00 if required'
apt_units inactive active '' 'Tue 2026-12-15 02:00:00 MSK'
sed -i 's/"04:00"/"now"/' "$work/apt"
assert_equal "$(motd_update_schedule)" '2026-12-15 02:00. Reboot if required'
apt_units active inactive install
assert_equal "$(motd_update_schedule)" 'Check only 2026-12-15 01:09'
apt_units inactive active install
assert_equal "$(motd_update_schedule)" 'Install 2026-12-15 06:44. Reboot if required'
apt_units inactive inactive install
assert_equal "$(motd_update_schedule)" 'Disabled'
apt_units failed inactive install
assert_equal "$(motd_update_schedule)" 'Timer failed'
apt_units inactive active '' 'n/a'
assert_equal "$(motd_update_schedule)" 'Unknown. Reboot if required'
apt_units active active custom
assert_equal "$(motd_update_schedule)" 'Unknown'
apt_units active active install
printf 'APT::Periodic::Enable "0";\n' >> "$work/apt"
assert_equal "$(motd_update_schedule)" 'Disabled'
sed -i '/Periodic::Enable/d; s/Unattended-Upgrade "1"/Unattended-Upgrade "0"/' "$work/apt"
assert_equal "$(motd_update_schedule)" 'Check only 2026-12-15 01:09'
sed -i 's/Unattended-Upgrade "0"/Unattended-Upgrade "3"/' "$work/apt"
assert_equal "$(motd_update_schedule)" 'Check 2026-12-15 01:09 / Install 06:44 (interval check). Reboot if required'
: > "$work/units"
assert_equal "$(motd_update_schedule)" 'Unknown'

MOCK_MANAGER=dnf
dnf_units() {
    local active=$1 timer state
    for timer in dnf-automatic.timer dnf-automatic-install.timer dnf-automatic-download.timer dnf-automatic-notifyonly.timer; do
        state=inactive; [[ $timer != "$active" ]] || state=active
        unit "$timer" "$state" 'Tue 2026-12-15 03:00:00 MSK'
    done > "$work/units"
}
cat > "$work/dnf" <<'DNF'
[commands]
apply_updates = yes
download_updates = yes
reboot = when-needed
[emitters]
reboot = never
DNF
dnf_units dnf-automatic.timer
assert_equal "$(motd_update_schedule "$work/dnf")" '2026-12-15 03:00. Reboot if required'
sed -i 's/when-needed/when-changed/' "$work/dnf"
assert_equal "$(motd_update_schedule "$work/dnf")" '2026-12-15 03:00. Reboot after changes'
sed -i 's/when-changed/never/; s/apply_updates = yes/apply_updates = no/' "$work/dnf"
assert_equal "$(motd_update_schedule "$work/dnf")" 'Download only 2026-12-15 03:00'
dnf_units dnf-automatic-install.timer
assert_equal "$(motd_update_schedule "$work/dnf")" '2026-12-15 03:00. No auto reboot'
dnf_units dnf-automatic-download.timer
assert_equal "$(motd_update_schedule "$work/dnf")" 'Download only 2026-12-15 03:00'
dnf_units dnf-automatic-notifyonly.timer
assert_equal "$(motd_update_schedule "$work/dnf")" 'Check only 2026-12-15 03:00'
dnf_units none
assert_equal "$(motd_update_schedule "$work/dnf")" 'Disabled'
dnf_units dnf-automatic-install.timer
sed -i '/Id=dnf-automatic.timer/,/^$/s/ActiveState=inactive/ActiveState=active/' "$work/units"
assert_equal "$(motd_update_schedule "$work/dnf")" 'Multiple active timers'
dnf_units dnf-automatic.timer
assert_equal "$(motd_update_schedule "$work/missing")" 'Unknown'
if (( EUID != 0 )); then
    chmod 000 "$work/dnf"
    assert_equal "$(motd_update_schedule "$work/dnf")" 'Permission denied'
    chmod 600 "$work/dnf"
fi
(
    motd_unit_snapshot() { printf 'Failed to connect to bus: Permission denied\n'; return 1; }
    assert_equal "$(motd_update_schedule)" 'Permission denied'
)

# Actual scheduled shutdown data is distinct from automatic reboot policy.
usec="$(date -d '2026-12-15 04:00:00' +%s)000000"
shutdown_property="(st) \"reboot\" $usec"
assert_equal "$(motd_scheduled_reboot)" '2026-12-15 04:00'
for shutdown_property in "(st) \"poweroff\" $usec" '(st) "" 0' '(st) "reboot" 0' 'malformed' '(st) "reboot" 18446744073709551615'; do
    if motd_scheduled_reboot; then printf 'FAIL: unexpected scheduled reboot\n' >&2; exit 1; fi
    ((checks+=1))
done
line='Auto update: Check 2026-12-15 01:09 / Install 06:44. Reboot at 04:00 if required'
assert_equal "$(motd_wrap_line 120 "$line")" "$line"
motd_wrap_line 40 "$line" | awk 'length($0)>40 {exit 1}'
((checks+=1))
printf 'PASS: %s update schedule, reboot and narrow-layout assertions.\n' "$checks"
