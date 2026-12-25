#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source ./collect-software.sh
set -e
w=$(mktemp -d)
trap 'rm -rf "$w"' EXIT
today=2026-12-24
[[ -z $(compat Jenkins Jenkins Java 21 "$today") ]]
[[ $(compat Jenkins Jenkins Java 21 2027-04-03) == yellow*180* ]]
[[ $(compat Jenkins Jenkins Java 21 2027-10-01) == red* ]]
[[ $(compat Jenkins Jenkins Ubuntu 22.04 "$today") == yellow*98* ]]
[[ -z $(compat Jenkins Jenkins Ubuntu 24.04 "$today") ]]
[[ -z $(compat Nextcloud.33 Nextcloud PHP 8.5 "$today") ]]
[[ $(compat Nextcloud.33 Nextcloud PHP 8.1 "$today") == red* ]]
[[ $(compat Nextcloud.33 Nextcloud PHP 8.6 "$today") == red* ]]
[[ -z $(compat Nextcloud.33 Nextcloud PostgreSQL 18 "$today") ]]
[[ $(compat Nextcloud.33 Nextcloud MariaDB 10.9 "$today") == red* ]]
[[ -z $(compat BookStack.26 BookStack MariaDB 10.11 "$today") ]]
[[ $(compat BookStack.26.12 BookStack PHP 8.2 "$today") == red* ]]
[[ $(compat Bitrix.26 Bitrix Percona 5.7 "$today") == red* ]]
[[ $(compat Duplicati.NET10 Duplicati Ubuntu 20.04 "$today") == red* ]]
[[ -z $(compat Unknown Unknown PHP 7.0 "$today") ]]
os_alert() { lifecycle_alerts "$INI" "$1" 2027-06-01 Ubuntu ''; }
[[ -z $(os_alert "$today") ]]
[[ -z $(os_alert 2027-05-01) ]]
[[ $(os_alert 2027-05-02) == yellow*30* ]]
[[ $(os_alert 2027-06-01) == yellow*'ends today'* ]]
[[ $(os_alert 2027-06-02) == red*'1 day ago'* ]]
os_support_label 2027-06-01 2027-05-01
[[ $OS_SUPPORT_LEVEL == yellow ]]
os_support_label 2027-06-01 2027-05-02
[[ $OS_SUPPORT_LEVEL == red ]]
[[ $(lifecycle_warning PHP 2027-06-01 "$today") == yellow*159* ]]
mkdir -p "$w/nc" "$w/bs/app" "$w/bx/bitrix/modules/main/install"
touch "$w/nc/occ" "$w/bs/artisan"
echo "\$OC_VersionString = '33.0.10';" > "$w/nc/version.php"
echo 'v26.12.1' > "$w/bs/version"
echo '{"name":"bookstackapp/bookstack"}' > "$w/bs/composer.json"
echo '"VERSION" => "26.1500.0",' > "$w/bx/bitrix/modules/main/install/version.php"
[[ $(web_marker "$w/nc") == Nextcloud.33 ]]
[[ $(web_marker "$w/bs") == BookStack.26.12 ]]
[[ $(web_marker "$w/bx") == Bitrix.26 ]]
sockets='ESTAB 0 0 127.0.0.1:123 127.0.0.1:3306 users:(("php",pid=111,fd=3))
ESTAB 0 0 127.0.0.1:3306 127.0.0.1:123 users:(("mysqld",pid=222,fd=4))
u_str ESTAB 0 0 * 411 /run/db 412 users:(("php",pid=112,fd=4))
u_str ESTAB 0 0 /run/db 412 * 411 users:(("postgres",pid=223,fd=4))'
[[ $(peer_pids 111) == 222 && $(peer_pids 112) == 223 && -z $(peer_pids 113) ]]
PROC=$w/proc
mkdir -p "$PROC/101" "$PROC/102"
ln -s /usr/lib/jvm/java-21-openjdk-amd64/bin/java "$PROC/101/exe"
echo 'a b c d e /usr/share/dotnet/shared/Microsoft.NETCore.App/8.0.5/libcoreclr.so' > "$PROC/102/maps"
main_pid() { if [[ $1 == jenkins ]]; then echo 101; else echo 102; fi; }
os=Ubuntu; release=22.04
[[ $(jenkins_checks) == 'yellow|Jenkins support for Ubuntu 22.04 ends 2027-04-01 (98 days left)' ]]
[[ $(duplicati_checks) == red*8.0* ]]
echo 'a b c d e /opt/duplicati/libcoreclr.so' > "$PROC/102/maps"
[[ -z $(duplicati_checks) ]]
cat > "$w/mountinfo" <<'MOUNTS'
116 113 253:0 /home/user/log /mnt/releases$/svn_log_changes.log rw shared:1 - ext4 /dev/mapper/root rw
30 1 253:0 / / rw shared:1 - ext4 /dev/mapper/root rw
110 30 8:2 / /boot rw - ext4 /dev/sda2 rw
113 30 8:17 / /mnt/releases$ rw - ext4 /dev/sdb1 rw
115 30 8:17 /dir /alias\040folder rw - ext4 /dev/sdb1 rw
117 30 8:18 /alone /single rw - ext4 /dev/sdc1 rw
118 30 8:19 / /other rw - btrfs /dev/sdd1 rw
119 30 8:19 /vol /subvol rw - btrfs /dev/sdd1 rw
MOUNTS
read_mounts "$w/mountinfo"
mount_parents
[[ ${#M_PARENT[@]} == 2 && ${M_PARENT[0]} == 1 && ${M_PARENT[4]} == 3 ]]
cp linux-motd.sh config.conf common.sh VERSION "$w/"
sed -i "s|^CACHE_ROOT=.*|CACHE_ROOT=$w|;s|/proc/self/mountinfo|$w/mountinfo|" "$w/common.sh"
cat >> "$w/common.sh" <<'MOCK'
fs_stats() {
    if [[ $1 == / || $1 == *log ]]; then echo '1000 820 180 82 1'
    else echo '1000 100 900 10 1'; fi
}
lifecycle_inventory() { echo login >> "$BASE/forbidden"; }
java_alerts() { echo login >> "$BASE/forbidden"; }
MOCK
{ date +%s; jenkins_checks; } > "$w/software.cache"
bash "$w/linux-motd.sh" --refresh
NO_COLOR=1 COLUMNS=120 bash "$w/linux-motd.sh" --cached > "$w/output"
[[ ! -e $w/forbidden ]]
grep -Fq 'WARNING: / usage 82%' "$w/output"
grep -Fq 'WARNING: Jenkins support for Ubuntu 22.04' "$w/output"
grep -Fq '/alias folder (bind)' "$w/output"
grep -Fq '/single (ext4)' "$w/output"
grep -Fq '/subvol (btrfs)' "$w/output"
[[ $(grep -Fc '/mnt/releases$/svn_log_changes.log' "$w/output") == 1 ]]
grep -A1 '^/ (ext4)' "$w/output" | grep -Fq '/mnt/releases$/svn_log_changes.log (bind)'
! grep -Eq '^Java:|^Software$|Ubuntu Pro' "$w/output"
echo 'PASS: software compatibility, runtime, cache, SSH isolation and bind mounts.'
