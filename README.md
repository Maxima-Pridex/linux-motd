# linux-motd

[Русская документация](README.ru.md)

Lightweight Linux resource summary for interactive SSH logins.
No external APIs at login, extra packages, or permanently running collector process.

**Version 2.0.2 — interactive SSH summary for all users, ZRAM, update schedules and OS/software EOL alerts.** Targets Ubuntu 22.04+, CentOS Stream 9,
Debian 12+, Rocky Linux 9 and AlmaLinux 9 with Bash and systemd. Tested in a
Debian container and with simulated mounts/installer; live SSH/systemd and
network filesystem failure tests on target servers are still required.

```text
Linux MOTD v2.0.2  portal  https://github.com/Maxima-Pridex/linux-motd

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
The saved path and configuration are retained, except that upgrading from 0.x to 1.0.0 switches `SHOW_BARS=1` to `0` once, explicitly listed in the approved update plan. Re-enable bars using `config.sh` if desired. Download or validation failures
occur before installation changes.

For unattended installation or updates, pass `-y` (or `--yes`):

```sh
sudo bash /opt/linux-motd/install.sh -y
```

The flag is forwarded to the downloaded installer. The update plan is still
printed, but confirmation is skipped; on a fresh install it selects
`/opt/linux-motd`. The saved installation path and configuration are retained on update.
The bundled lifecycle data is replaced on update. The optional BitrixVM menu change keeps its default
No; safety checks are unchanged. To move from a version that does not recognize
`-y`, either update interactively once or download the fresh standalone installer
and run it with `-y`.

When upgrading from 0.1.5 or earlier, the old installer may show its incomplete
preview first. To avoid a second confirmation, use the standalone download
command above once instead; the saved installation directory is reused.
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
If a package upgrade recreated a conflicting landscape symlink, the installer
warns and preserves the saved symlink instead of overwriting an unrelated file.
Managed legacy backup links are migrated automatically to a name ending in `~`,
which is ignored by both normal and LSB run-parts.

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

## Operation

- Automatic output is limited to interactive SSH login shells that source
  `/etc/profile.d`, for all users. The summary runs with the logged-in user's
  permissions; no sudo is needed. Explicit access errors are labeled
  `Permission denied` (or `Denied` in compact fields). No PAM or SSH configuration is
  modified. Other shells (e.g. fish) are not supported for automatic output.
- Ubuntu's standard `50-landscape-sysinfo` hook is disabled system-wide while
  installed. On Ubuntu, `00-header`, `10-help-text` and `91-release-upgrade` are also
  disabled by removing execute permission (or saving a symlink under an ignored
  name). Ubuntu MOTD news is disabled using `ENABLED=0` in `/etc/default/motd-news`;
  its executable and timer remain intact. Upgrades restore the original mode or
  link saved by older linux-motd versions and clear a legacy 203/EXEC failure
  after restoring the executable. Uninstall restores the original ENABLED line
  only if the managed line is unchanged; unusual configurations are left untouched. Known update and
  reboot notices are suppressed only when corresponding linux-motd features
  support them; the Ubuntu unattended-upgrades kept-back notice is replaced by
  a filtered System alerts warning when update collection is enabled. End-of-support
  and other notices remain. Release availability can still be checked manually. These hook changes affect all users, including non-admins; uninstall
  restores only saved original states. Package upgrades may re-enable hooks;
  rerunning the installer repairs the three presentation hooks, migrates legacy news hook state and repairs the replaced
  unattended-upgrades hook after approval.
- CPU, memory, uptime, load, global non-container IPs, local filesystem stats
  and Ubuntu reboot-required marker are obtained at invocation. Inode usage is
  shown as a warning when a threshold is reached. Filesystem usage is calculated
  with the same available-block basis as `df`; reserved blocks are not counted
  as free. Unconfigured swap is labeled as such.
- Mount discovery reads `/proc/self/mountinfo`, without traversing directories.
  Common local filesystem types are recognized; common remote types and generic
  FUSE are collected in the background. Pseudo filesystems, overlay, loop,
  snap and typical container internals are excluded. Unmounted autofs targets
  are not triggered; nested mounts beneath an indirect autofs parent are
  intentionally omitted. Unknown types are omitted. Global IPv4 and IPv6 addresses
  are shown, excluding typical virtual container interfaces.
- `linux-motd.timer` runs a dispatcher about 30 seconds after boot and every
  300 seconds after each dispatcher run. Installation requests an immediate
  first collection. A separate transient systemd service and lock per remote
  mount isolate failures; the worker's start timeout is 15 seconds. The login
  script never explicitly queries detected remote mounts. The cache is atomic,
  validated, tied to mount identity, and stored in `/run/linux-motd/cache`.
  It is rebuilt after reboot. Missing, stale, and failed values are labeled.
- A kernel D-state process cannot always be terminated. The per-mount lock
  prevents overlapping queries to the same target while such a process remains.
  A different mount can still be collected. The worker does not make arbitrary
  external requests; a filesystem's own statfs may contact its configured server.

## Configuration

Run `sudo bash /opt/linux-motd/config.sh` to edit `config.conf` in the installation directory, validate the edited copy and apply settings. `0` and `1` toggle features.
Defaults: warning 80%, critical 90%, 20-character bars, network interval 300s,
colors, IP, CPU model and network filesystems enabled; bars disabled (`SHOW_BARS=0`).
Since 1.4.0, the obsolete `ADMIN_GROUPS` setting is removed during upgrades. The configuration editor reapplies timers when interval or integration settings change. `SHOW_NETWORK_FS=0`
causes the dispatcher to exit without collecting.

### Bind mounts and software checks

Local ext2/3/4, XFS and F2FS subtree mounts appear below the visible volume root with `(bind)` when the device numbers match. Capacity and inode alerts appear once. Remote mounts, Btrfs subvolumes, mounts without a visible root and detected project quotas stay separate.

Only problems appear in `System alerts`. The existing `linux-motd.timer` runs `collect-software.sh` on startup and on the first tick after an hour has elapsed. A longer `NETWORK_INTERVAL` can delay that tick. Installation forces a refresh. The timestamp and alerts are cached in `/run/linux-motd/software.cache`. To refresh manually, run `sudo bash /opt/linux-motd/collect-software.sh --force`.

`data/lifecycle.ini` and `data/compatibility.ini` ship with program updates. `data/VERSION` records the dataset version, schema and minimum program version. Upgrading from 1.5.0 removes the old top-level `lifecycle.ini`. Include the whole data directory in offline copies. There is no separate download yet.

Checks are local. They never run applications, read database credentials or query a database.

- Jenkins uses its active systemd service and the actual Java executable of its main process. The Ubuntu 22.04 cutoff comes from the Jenkins OS monitor. Java retirement concerns current Jenkins releases. Build toolchains are excluded.
- Nextcloud 33, Bitrix main 26 and BookStack 26 require a PHP or Apache process with a recognizable working directory and version marker. Database checks require a live local socket visible via `ss` and an identifiable server package. Percona uses the MySQL minimum for Bitrix. Idle, remote or ambiguous dependencies may go undetected.
- Duplicati uses the loaded system .NET library for runtime EOL. For .NET 10, minimum OS versions cover Ubuntu, Debian, CentOS and RHEL. Bundled runtimes can use Duplicati.Server.deps.json for OS checks and do not inherit system runtime EOL.

### OS support dates

The OS name is followed by `EOL: YYYY-MM-DD` (End of Life), indicating the standard support end date when available. The same label is used after support ends. Ubuntu and Debian use the `eol` column in their native `/usr/share/distro-info/` CSV files; other native dates can be read from `SUPPORT_END` in `/etc/os-release`. If neither yields a valid date, the installation directory's `data/lifecycle.ini` supplies a fallback by exact `os:ID` section and `VERSION_ID` key. The bundled file is replaced on update and removed on uninstall. Dates are not downloaded during login, extended support is not queried, and derivatives do not inherit dates from their base distribution. An unavailable or invalid date is omitted. Colors are green for more than 180 days, yellow for 31–180 days and red for 30 days or less (including expired support). Generic `SUPPORT_END` has the meaning assigned by the distribution itself.

### Lifecycle alerts

OS and installed software warnings start 30 days before the last supported day. Application compatibility warnings start 180 days before it. The next day is critical. Checks cover DEB/RPM packages for PHP, MySQL, Percona Server, MariaDB, PostgreSQL, Firebird, Redis and Node.js. Java release files under /usr/lib/jvm and beside the resolved /usr/bin/java provide Red Hat full support dates without ELS and Temurin month-end estimates. Unknown dates and minimum commitments are omitted. Distribution backports, subscriptions and containers are outside scope.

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


New settings: `SHOW_SYSTEM_TIME`, `SHOW_UPDATES`, `SHOW_FAILED_SERVICES`,
`SHOW_REBOOT_REQUIRED`, `SHOW_PROJECT_URL`, `SHOW_ZRAM` (all default 1), and
`UPDATE_CHECK_INTERVAL=3600`. Missing new settings are added on upgrade without
replacing existing values. `config.sh` uses VISUAL or EDITOR as an executable
name, falling back to nano or vi. Invalid edits are rejected.

## Diagnostics and limitations

```sh
systemctl status linux-motd.timer linux-motd-updates.timer
journalctl -u linux-motd-updates.service -n 50 --no-pager
systemctl list-timers linux-motd.timer
journalctl -u linux-motd.service -n 50 --no-pager
systemctl list-units 'linux-motd-fs-*'
systemctl start --no-block linux-motd.service
```

A live mount change between reading mountinfo and collecting local stats cannot
be made race-free in a shell script. Local storage failure or remote-backed
block devices (e.g. iSCSI presenting as ext4) can still block a local `stat`.
Unknown local filesystem types are intentionally omitted. A strict guarantee
against every storage-related login delay would require caching local stats too.
NSS group resolution is limited to one second in the usual case, but kernel
or NSS failures may behave differently. SSH server/PAM and OS delays unrelated
to this tool are outside its scope. Cached network capacity can be inaccurate
if the filesystem driver reports synthetic capacity (some WebDAV servers do).

Before production rollout, run `bash tests/self-test.sh` in the source tree and
perform live tests listed in `tests/acceptance.md` on both target distributions.

MIT license.


**Earlier preview:** If `linux-system-info` was installed, uninstall it using its original `install.sh --uninstall` first. Its `config.conf` is retained; copy it into the new dedicated installation directory before installing if you need the old settings.
