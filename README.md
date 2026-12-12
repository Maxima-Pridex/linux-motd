# linux-motd

[Русская документация](README.ru.md)

Lightweight Linux resource summary for interactive SSH administrator logins.
No external APIs at login, extra packages, or permanently running collector process.

**Version 0.1.4 — preview with optional BitrixVM login menu integration.** Targets Ubuntu 22.04+, CentOS Stream 9,
Debian 12+, Rocky Linux 9 and AlmaLinux 9 with Bash and systemd. Tested in a
Debian container and with simulated mounts/installer; live SSH/systemd and
network filesystem failure tests on target servers are still required.

```text
System information — portal
OS:      CentOS Stream 9
Kernel:  5.14.0
Uptime:  12d 4h 15m
CPU:     Intel Xeon (8 logical CPUs)
Load:    0.24 / 0.31 / 0.28

RAM             ████████░░░░░░░░░░░░  38%  6.1 GiB / 16 GiB  (free 9.9 GiB)
Swap            █░░░░░░░░░░░░░░░░░░░   3%  0.1 GiB / 4 GiB  (free 3.9 GiB)

Filesystems
/ (xfs)         █████████░░░░░░░░░░░  43%  43 GiB / 100 GiB  (free 57 GiB)
/data (xfs)     █████████████████░░░  87%  435 GiB / 500 GiB  (free 65 GiB)
/cloud (fuse)
  █████████████░░░░░░░  65%  146 GiB / 225 GiB  (free 79 GiB) [cached: 2 min]

Network interfaces
  eth0            10.0.10.50/24

WARNING: /data usage 87%
```

Illustrative data; actual layout depends on terminal width and mount names.
Colors are used only on a terminal; `NO_COLOR` disables them. Non-UTF-8 locales
use ASCII bars. Warning and critical thresholds default to 80% and 90%.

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
periods, underscores, hyphens and slashes. Use a separate directory accessible to the intended
administrator accounts (e.g. not under `/root` for non-root administrators).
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

It downloads the current `main` archive into a private temporary directory,
validates the required files and Bash syntax, compares program files, and asks
for confirmation before updating. If unchanged, it exits without reinstalling.
The downloaded installer applies the changes; `config.conf` and the saved path
are retained. Download or validation failures occur before installation changes.
GitHub access requires `curl` and `tar`; no internet access is needed for
login or periodic filesystem collection. The source defaults to
`Maxima-Pridex/linux-motd`; to use another GitHub owner/repository,
run `sudo env LINUX_MOTD_REPOSITORY=owner/name bash install.sh`. The chosen
repository is saved in `/etc/linux-motd/repository`.

For offline installation or to reapply local settings, run `install.sh --local`
from a complete source tree or the installed directory. To uninstall:

```sh
sudo bash /opt/linux-motd/install.sh --uninstall
```

Uninstall disables the timer, removes the managed units and profile hook,
restores the original Ubuntu landscape summary where applicable, and retains
`config.conf`. It does not remove other files or the installation directory.
If a package upgrade recreated a conflicting landscape symlink, the installer
warns and preserves the saved symlink instead of overwriting an unrelated file.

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
To reconsider a previously declined prompt, run the installed installer with
`--local`. Other third-party login menus are not modified.

## Operation

- Automatic output is limited to interactive SSH login shells that source
  `/etc/profile.d`, for root or members of `sudo` or `wheel` (configurable).
  Manual execution is allowed for other users. No PAM or SSH configuration is
  modified. Other shells (e.g. fish) are not supported for automatic output.
- Ubuntu's standard `50-landscape-sysinfo` hook is disabled system-wide while
  installed; other MOTD messages are left unchanged. This means non-admins no
  longer see that particular stock summary. Package upgrades may restore the
  original hook; rerun the installed installer with `--local` if duplicate output appears.
- CPU, memory, uptime, load, global non-container IPs, local filesystem stats
  and Ubuntu reboot-required marker are obtained at invocation. Inode usage is
  shown as a warning when a threshold is reached. Filesystem usage is calculated
  with the same available-block basis as `df`; reserved blocks are not counted
  as free. Swap is omitted as a bar when not configured.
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

Edit `config.conf` in the installation directory. `0` and `1` toggle features.
Defaults: warning 80%, critical 90%, 20-character bars, network interval 300s,
colors, bars, IP, CPU model and network filesystems enabled. `ADMIN_GROUPS` is a
space-separated list of group names without spaces. Rerun the installer after
changing `NETWORK_INTERVAL` with `--local` to regenerate the systemd timer. `SHOW_NETWORK_FS=0`
causes the dispatcher to exit without collecting.

## Diagnostics and limitations

```sh
systemctl status linux-motd.timer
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
