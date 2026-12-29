# Configuration

[linux-motd](../README.md)

Run `sudo bash /opt/linux-motd/config.sh` to edit `config.conf` in the installation directory, validate the edited copy and apply settings. `0` and `1` toggle features.
Defaults: warning 80%, critical 90%, 20-character bars, network interval 300s,
colors, IP, CPU model and network filesystems enabled; bars disabled (`SHOW_BARS=0`).
Use `SHOW_NETWORK_FS=0` to skip remote filesystem collection.

Settings: `SHOW_SYSTEM_TIME`, `SHOW_UPDATES`, `SHOW_FAILED_SERVICES`,
`SHOW_REBOOT_REQUIRED`, `SHOW_PROJECT_URL`, `SHOW_ZRAM` (all default 1), and
`UPDATE_CHECK_INTERVAL=3600`. Missing new settings are added on upgrade without
replacing existing values. `config.sh` uses VISUAL or EDITOR as an executable
name, falling back to nano or vi. Invalid edits are rejected.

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
