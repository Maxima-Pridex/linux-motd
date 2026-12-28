# linux-motd

[Русская документация](README.ru.md)

Lightweight Linux resource summary for interactive SSH logins.
No external APIs at login, extra packages, or permanently running collector process.

**Version 2.3.2** · Ubuntu 22.04+, Debian 12+, CentOS Stream 9, Rocky Linux 9 and AlmaLinux 9 with Bash and systemd.

```text
Linux MOTD v2.3.2  portal  https://github.com/Maxima-Pridex/linux-motd

OS: CentOS Stream 9                       Kernel: 5.14.0
Uptime: 12d 4h 15m                        Time: 2026-12-12 13:15:00 MSK
CPU: Intel Xeon (4C / 8T)                 Load: 0.24 / 0.31 / 0.28
Network: eth0 10.0.10.50/24

Resources                                 Use   Used     Total    Free
RAM                                       38%   6.1 GiB  16 GiB   9.9 GiB
Swap                                      3%    100 MiB  4 GiB    3.9 GiB
ZRAM (lzo-rle, Ratio: 3.0, RAM: 2 GiB)    75%   6 GiB    8 GiB    2 GiB

/ (xfs)                                   43%   43 GiB   100 GiB  57 GiB
/cloud (WebDAV)                           65%   146 GiB  225 GiB  79 GiB

System updates
Available: 12                             Security: N/A
Last check: Unknown                       Last update: 2026-12-08 21:45
Auto update: 2026-12-13 03:00. Reboot if required
```

Illustrative data; actual layout depends on terminal width and mount names.
System, resource and update rows share a dynamically sized second column. Long
CPU, ZRAM and mount labels stay inline where possible and wrap when needed.
CPU topology is shown as online cores/threads (e.g. `20C / 28T`) on detected
bare metal, with a socket-count prefix for multiple sockets; guests show vCPUs.
Containers or unavailable/inconsistent topology fall back to logical CPU count.
Colors are used only on a terminal; `NO_COLOR` disables them. Non-UTF-8 locales
use ASCII bars if enabled. Warning and critical thresholds default to 80% and 90%.

## Install / update / remove

Download the standalone installer (review it before running as root):

```sh
curl -fL https://raw.githubusercontent.com/Maxima-Pridex/linux-motd/main/install.sh -o install.sh
sudo bash install.sh
```

Alternatively, extract a source archive, enter `linux-motd`, run:

```sh
sudo bash install.sh
```

Only the first installation asks for a dedicated absolute path (default:
`/opt/linux-motd`). The path is persisted in
`/etc/linux-motd/install-path`. Existing installation settings are retained on
update; changing the default does not relocate an existing installation. The installer requires a running systemd and standard GNU utilities
(Bash, coreutils, util-linux, awk); `ip` is optional for IP output. It does not
install packages. The destination and its ancestors must be root-owned and not
writable by group/others. Paths may contain ASCII letters, numbers, spaces,
periods, underscores, hyphens and slashes. Use a separate directory accessible to all intended users (e.g. not under `/root`).
On BitrixVM with an active standard login menu, an additional optional prompt
is shown (see below).

Manual run, using the default location:

```sh
/opt/linux-motd/linux-motd.sh
```

To update, run the installed copy:

```sh
sudo bash /opt/linux-motd/install.sh
```

It downloads the current `main` archive into a private temporary directory and
hands control to the downloaded installer. The new installer validates its own
managed files and Bash syntax, lists added, changed and unchanged files, and asks
for confirmation before updating (`[Y/n]`: Enter accepts; `n` cancels). If unchanged, it exits without reinstalling unless integration needs repair.
The installer preserves the path and configuration. It downloads and validates the source before applying changes.

For unattended installation or updates, pass `-y` (or `--yes`):

```sh
sudo bash /opt/linux-motd/install.sh -y
```

The flag is forwarded to the downloaded installer. The update plan is still
printed, but confirmation is skipped; on a fresh install it selects
`/opt/linux-motd`. The saved installation path and configuration are retained on update.
The bundled lifecycle data is replaced on update. The optional BitrixVM menu change keeps its default
No. The installer keeps its safety checks.

GitHub access requires `curl` and `tar`; no internet access is needed for
login or periodic filesystem collection. The source defaults to
`Maxima-Pridex/linux-motd`; to use another GitHub owner/repository,
run `sudo env LINUX_MOTD_REPOSITORY=owner/name bash install.sh`. The chosen
repository is saved in `/etc/linux-motd/repository`.

For offline installation, run `install.sh` from a complete extracted source tree outside the installed directory. To edit, validate and apply settings, or uninstall:

```sh
sudo bash /opt/linux-motd/config.sh
sudo bash /opt/linux-motd/uninstall.sh
```

Uninstall asks for explicit confirmation (`[y/N]`), disables the timers, removes the managed units and profile hook,
restores the original Ubuntu MOTD hooks it disabled where applicable, and retains
`config.conf`. It does not remove other files or the installation directory.

### BitrixVM login menu

If `/root/menu.sh` exists and `/root/.bash_profile` contains the standard
`#menu` block followed by an active `~/menu.sh` or `/root/menu.sh` line,
the installer offers to disable its automatic startup. Default: No.
Already commented menu calls and ordinary Linux hosts require no extra input.
The script itself remains available for manual use (`/root/menu.sh`).

Only the recognized line is commented, with a linux-motd marker. The original
line is saved in `/etc/linux-motd/bitrix-menu-original`. On uninstall it is
restored only if the marked block still matches and no other recognized active
menu call exists. Unrelated profile edits are preserved; unsafe or ambiguous
profiles are not modified. If restoration is unsafe or the block was edited,
a warning is printed and the saved state is retained for manual review.
Other third-party login menus are not modified.

## SSH and background collection

The profile hook runs once per interactive SSH login for users whose shell reads `/etc/profile.d`. SCP, SFTP and remote commands receive no summary. The installed script also reads the snapshot when launched manually. Use `--live` for local diagnostics. The network filesystem, software and package collectors keep their own caches in both modes.

- The root service `linux-motd-snapshot.service` collects local metrics, addresses, service states and schedules. Its timer runs shortly after boot and 60 seconds after each completed collection. It atomically replaces `/run/linux-motd/summary.cache`. The data is readable by all local users.
- The terminal chooses the layout, colors, bars and wrapping at display time. Time and uptime are read at display time. Cache age appears in System alerts only after 150 seconds. Missing or invalid data triggers a short notice. Login never starts a collection.
- `linux-motd.timer` handles remote filesystem workers every 300 seconds by default. Software checks run about hourly. The package timer is independent.
- On Ubuntu the installer suppresses duplicate Landscape, header, help, news and release-upgrade output. It preserves the original settings for removal. Package hooks follow the update settings.

## Configuration

Run `sudo bash /opt/linux-motd/config.sh` to edit `config.conf` in the installation directory, validate the edited copy and apply settings. `0` and `1` toggle features.
Defaults: warning 80%, critical 90%, 20-character bars, network interval 300s,
colors, IP, CPU model and network filesystems enabled; bars disabled (`SHOW_BARS=0`).
Use `SHOW_NETWORK_FS=0` to skip remote filesystem collection.

### Bind mounts and software checks

Local ext2/3/4, XFS and F2FS subtree mounts appear below the visible volume root with `(bind)` when the device numbers match. Capacity and inode alerts appear once. Remote mounts, Btrfs subvolumes, mounts without a visible root and detected project quotas stay separate.

Only problems appear in `System alerts`. The existing `linux-motd.timer` runs `collect-software.sh` on startup and on the first tick after an hour has elapsed. RPM and dpkg-query have 10 seconds to list packages. After Software inventory timeout or Software inventory unavailable, the next tick at least 300 seconds after the previous attempt retries the check. A longer `NETWORK_INTERVAL` can delay that tick. Installation forces a refresh. The timestamp and alerts are cached in `/run/linux-motd/software.cache`. To refresh manually, run `sudo bash /opt/linux-motd/collect-software.sh --force`.

`data/lifecycle.ini` and `data/compatibility.ini` ship with program updates. `data/VERSION` records the dataset version, schema and minimum program version. Include the whole data directory in offline copies. There is no separate download yet.

Checks are local. They never run applications, read database credentials or query a database.

- Jenkins uses its active systemd service and the actual Java executable of its main process. The Ubuntu 22.04 cutoff comes from the Jenkins OS monitor. Java retirement concerns current Jenkins releases. Build toolchains are excluded.
- Nextcloud 33, Bitrix main 26 and BookStack 26 require a PHP or Apache process with a recognizable working directory and version marker. Database checks require a live local socket visible via `ss` and an identifiable server package. Percona uses the MySQL minimum for Bitrix. Idle, remote or ambiguous dependencies may go undetected.
- Duplicati uses the loaded system .NET library for runtime EOL. For .NET 10, minimum OS versions cover Ubuntu, Debian, CentOS and RHEL. Bundled runtimes can use Duplicati.Server.deps.json for OS checks and do not inherit system runtime EOL.

### OS support dates

The OS name is followed by `EOL: YYYY-MM-DD` (End of Life), indicating the standard support end date when available. The same label is used after support ends. Ubuntu and Debian use the `eol` column in their native `/usr/share/distro-info/` CSV files; other native dates can be read from `SUPPORT_END` in `/etc/os-release`. If neither yields a valid date, the installation directory's `data/lifecycle.ini` supplies a fallback by exact `os:ID` section and `VERSION_ID` key. The bundled file is replaced on update and removed on uninstall. Dates are not downloaded during login, extended support is not queried, and derivatives do not inherit dates from their base distribution. An unavailable or invalid date is omitted. Colors are green for more than 180 days, yellow for 31–180 days and red for 30 days or less (including expired support). Generic `SUPPORT_END` has the meaning assigned by the distribution itself.

### Lifecycle alerts

All dated software and compatibility checks use WARNING for 31–180 days remaining and CRITICAL for 30 days or less, including expired dates. Listening addresses do not affect severity. OS alerts start at 30 days and become critical after the last supported day. Checks cover DEB/RPM packages for PHP, MySQL, Percona Server, MariaDB, PostgreSQL, Firebird, Redis, Memcached and Node.js. Java release files under /usr/lib/jvm and beside the resolved /usr/bin/java provide Red Hat full support dates without ELS and Temurin month-end estimates. Missing or invalid EOL dates for the OS and recognized software branches trigger WARNING. AlmaLinux uses the major version for fallback. Percona estimates warn only within 180 days or afterward. Memcached 1.6 warns only from its review date (2027-06-26). Redis 8.12 has a review date of 2027-03-01 while EOL is pending. Neither type triggers CRITICAL. Distribution backports, subscriptions and containers are outside scope.

### Package information and ZRAM

The separate `linux-motd-updates.timer` inspects existing package metadata every
3600 seconds by default. It runs in a private network namespace, does not refresh
repositories or install packages, and writes `/run/linux-motd/updates.cache`.
Ubuntu uses `apt-check` where available. Minimal Ubuntu and Debian use local
`python3-apt` when already installed, counting upgradable installed packages and
trusted OS security pockets, including older security versions superseded by a
newer candidate. APT list is the final fallback without security classification.
DNF uses cache-only queries. CentOS Stream security counts
are N/A. Other DNF distributions may provide security advisory counts if their
repositories support them. Last check uses the newest valid APT `update-success-stamp` or `update-stamp`, both primary sources. The former is written by a success hook when installed; the latter is written after a successful periodic `apt-get update`. Manual checks may not update the periodic stamp. DNF
uses the latest `Metadata cache created.` message within the last 1000 entries
of the dnf-makecache.service journal, filtered locally rather than relying on
journalctl --grep, or the native last_makecache timestamp when no valid
completion message is found. A `~` prefix marks
a fallback DNF `last_makecache` timestamp, not a confirmed completion. Even native completion signals do not guarantee every
repository succeeded; no new refresh is performed. Last update
uses completed upgrade transactions from available APT logs or DNF history.
DNF transaction status markers (including EE) do not exclude a successful
automatic upgrade; detailed history confirms success and supplies its end time.
Cache-only results may be stale even after collection. A last check older than
two days is flagged where a timestamp is available. Missing or unsupported
information is not represented as a verified zero.

`Auto update` displays the next native systemd timer activation and the configured
reboot policy. For APT it reads effective `apt-config dump` settings and the
standard `apt-daily` / `apt-daily-upgrade` service commands, including a combined
`apt.systemd.daily` cycle without arguments. For DNF it reads the standard
`dnf-automatic*` timer modes and `/etc/dnf/automatic.conf` (`[commands]`).
Separate APT check/install dates are shown explicitly when they differ. A timer
activation is not a guarantee of installation: APT intervals, random delays,
network availability and other conditions may affect execution. Custom jobs,
DNF5, and custom DNF service command/config overrides are not interpreted.
`Unknown` indicates that native schedule data is unavailable or unsupported.

A separate `System reboot scheduled for ...` warning appears only when an actual
reboot is visible via systemd-logind (with a read-only scheduled-shutdown file
fallback if the bus query is unavailable). Configured automatic reboot alone
is not a scheduled reboot. Poweroff is not reported as reboot. The absence of a
warning is not proof that no other mechanism has scheduled one. The update
schedule and reboot warning respect `SHOW_UPDATES` and `SHOW_REBOOT_REQUIRED`,
respectively. No system update, reboot, service or timer configuration is changed.

Interpret update information as follows:

| Display | Meaning |
| --- | --- |
| Date without `~` | Timestamp from a primary source |
| Date with `~` | Approximate timestamp from a fallback source |
| `Unknown` | Information could not be determined reliably |
| `N/A` | Metric is not applicable or supported for this OS |

During troubleshooting, check whether a primary source exists and is being
parsed correctly whenever `~` or an unexpected `Unknown` is displayed. A
fallback must not conceal a collector bug. These values alone do not indicate
a package manager failure: DNF journals may be unavailable, rotated or outside
the bounded search. Minimal Ubuntu can use `update-stamp` without `~`.
Native completion timestamps are not proof that every repository succeeded.
No package is installed by linux-motd. Ubuntu reboot marker is checked directly; DNF reboot advice depends
on the installed needs-restarting plugin and cached collector result. With
reboot alerts enabled, a separate warning identifies a newer installed standard
RPM kernel-core of the same architecture when the running kernel is also in
that package family, even if needs-restarting does not request a reboot.
The collector compares the kernel package installation time with the current
boot time: it distinguishes a reboot pending with a new kernel from a newer
kernel not running after reboot. When no newer kernel is installed and reboot
advice is positive, it reports a reboot required without a new kernel.
If timing is unknown, it reports only that the newer kernel is not running;
if kernel detection is unsupported, ordinary reboot advice remains unchanged.
An older kernel after reboot does not establish that a boot attempt failed.
The check does not change the bootloader or infer versions for custom kernels
or containers.
On Ubuntu the collector counts unique packages in `/var/lib/unattended-upgrades/kept-back`,
excluding explicit `apt-mark showhold` entries. Remaining packages are reported as
held back, not necessarily failed. An unreadable list or failed hold query is
reported as unknown. The count is cached; old cache formats are refreshed by the
collector. The stock hook is restored when update collection is disabled or on uninstall.
No APT holds are changed by linux-motd.

Active ZRAM swap is separated from other swap using `/proc/swaps`; physical
RAM allocated to ZRAM and compression details are read from sysfs when available.
ZRAM physical usage is already part of RAM usage, not additional RAM.

ZRAM has fixed thresholds. At 90% it turns yellow (WARNING). At 95% it turns
red (CRITICAL) only if no other swap is active. When both tiers are active,
combined swap usage of at least 90% with less than 10% RAM available triggers
a separate CRITICAL alert for Total swap. RAM and other swap retain their
configured thresholds. With SHOW_ZRAM=0 the combined Swap row uses the standard thresholds.


Settings: `SHOW_SYSTEM_TIME`, `SHOW_UPDATES`, `SHOW_FAILED_SERVICES`,
`SHOW_REBOOT_REQUIRED`, `SHOW_PROJECT_URL`, `SHOW_ZRAM` (all default 1), and
`UPDATE_CHECK_INTERVAL=3600`. Missing new settings are added on upgrade without
replacing existing values. `config.sh` uses VISUAL or EDITOR as an executable
name, falling back to nano or vi. Invalid edits are rejected.

## Diagnostics

```bash
systemctl list-timers --all 'linux-motd*'
journalctl -u linux-motd-snapshot.service -n 30 --no-pager
sudo systemctl start linux-motd-snapshot.service
/opt/linux-motd/linux-motd.sh --cached
/opt/linux-motd/linux-motd.sh --live
```

[Acceptance checklist](tests/acceptance.md) · MIT

### Server state and support dates

The background collector reads systemd unit files, loaded services and process names once per software check. PostgreSQL, MySQL, MariaDB, Percona Server, Firebird, Redis and Memcached use this snapshot. Gray entries show the EOL date and day count even outside the warning window, or EOL unknown if no confirmed date exists. DISABLED means automatic startup is disabled but manual or dependency activation is possible. MASKED means systemd blocks activation, including manual starts. Both labels require an inactive server. Enabled but stopped services and failures generate warnings and keep lifecycle checks. Running servers and uncertain states retain normal checks. The service status can lag by one collection interval. PostgreSQL versioned units and executable paths help distinguish branches. Custom names and ambiguous instances may retain EOL checks. PHP, Java and Node.js do not require a service. Memcached has no bundled EOL dates and follows the unknown-date rule.
