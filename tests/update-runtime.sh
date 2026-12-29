#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source ./common.sh
d=$(mktemp -d)
trap 'rm -rf -- "$d"' EXIT
trap 'echo "Failure at line $LINENO" >&2' ERR
export TZ=Europe/Moscow
stamp='Tue 2026-12-29 21:29:58 MSK'
[[ $(motd_upgrade_state activating start "$stamp" 1798569697) == 'Running (11 min)' ]]
[[ $(motd_upgrade_state active running "$stamp" 1798568999) == 'Running (<1 min)' ]]
[[ $(motd_upgrade_state active running "$stamp" 1) == Running ]]
if motd_upgrade_state active exited "$stamp"; then exit 1; fi
echo ID=linuxmint > "$d/os"
touch "$d/enabled"
printf '[commands]\napply_updates=yes\n' > "$d/dnf.conf"
command() {
    if [[ $1 == -v ]]; then
        case $2 in
            apt-config|apt-get) [[ $manager_test != dnf ]]; return;;
            dnf|systemctl|unattended-upgrade) return 0;;
        esac
    fi
    builtin command "$@"
}
motd_capture() { echo 'APT::Periodic::Unattended-Upgrade "1";'; }
motd_unit_snapshot() {
    local name
    for name in "$@"; do
        printf 'Id=%s\nLoadState=loaded\n' "$name"
        case $name in
            "$target.timer") printf 'ActiveState=active\nTriggers=%s.service\n' "$target";;
            "$target.service")
                printf 'ActiveState=%s\nSubState=start\nExecMainStartTimestamp=%s\n' "$result" "$(date -d '11 minutes ago' '+%F %T')"
                echo 'ExecStart={ argv[]=/usr/lib/apt/apt.systemd.daily install ; }';;
            *) echo ActiveState=inactive;;
        esac
        echo
    done
}
for manager_test in mint apt dnf; do
    case $manager_test in
        mint) target=mintupdate-automation-upgrade; args=("$d/os" "$d/enabled");;
        apt) target=apt-daily-upgrade; args=("$d/os" "$d/absent");;
        dnf) target=dnf-automatic-install; args=("$d/dnf.conf");;
    esac
    result=activating
    [[ $(motd_update_schedule "${args[@]}") == 'Running (11 min)' ]]
    result=failed
    [[ $(motd_update_schedule "${args[@]}") == Failed ]]
    echo "OK $manager_test running and failed"
done
target=dnf-automatic-download
result=activating
[[ $(motd_update_schedule "$d/dnf.conf") == 'Download only Unknown' ]]
echo 'OK download-only timer'
