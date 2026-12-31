# linux-motd

[Русский](README.ru.md) · **2.7.0**

Spot a full disk, a failed service or pending security fixes as soon as you sign in over SSH. Run the same summary in a local terminal.

- **Fast logins.** Scheduled jobs collect the data. SSH reads a snapshot without contacting remote filesystems or repositories.
- **Resources.** Check CPU load, RAM, ZRAM, swap and disk space. Get warnings about inode exhaustion.
- **Resource pressure.** On systems with PSI, alerts show sustained CPU, memory or I/O contention using the 5-minute average.
- **Updates.** See package counts, security fixes, the last check, the next scheduled run and pending reboots.
- **Support dates.** Track OS support and lifecycle warnings for server software including PHP, PostgreSQL and .NET.
  Ubuntu and Debian use distro-info first. All systems then fall back to SUPPORT_END in /etc/os-release and data/lifecycle.ini. RED OS 7.3 uses the standard support date (2026-12-31). Limited support runs through 2028-12-31. A known date does not imply full MOTD compatibility. In OS sections, an exact version wins, followed by the most specific branch. For example, `7.3.*` matches `7.3` and `7.3.8`, but excludes `7.30`.

Requires Bash and systemd · Linux Mint 21/22/27 (Ubuntu), Ubuntu 22.04+, Debian 12+, CentOS Stream 9, Rocky Linux 9, AlmaLinux 9.

## Install

```sh
curl -fL https://raw.githubusercontent.com/Maxima-Pridex/linux-motd/main/install.sh -o install.sh
bash install.sh
```

The default directory is `/opt/linux-motd`. On Mint, Ubuntu and Debian the installer may add `99linux-motd` to timestamp APT checks when the stock hook is absent. No packages are installed.

## Run, configure, update or remove

| Action | Command |
|---|---|
| Summary | `/opt/linux-motd/linux-motd.sh` |
| Configure | `/opt/linux-motd/config.sh` |
| Update and keep settings | `/opt/linux-motd/update.sh` |
| Remove and keep settings | `/opt/linux-motd/uninstall.sh` |

[Configuration](docs/configuration.md) · [Monitoring](docs/monitoring.md) · [Compatibility](docs/compatibility.md) · [Troubleshooting](docs/troubleshooting.md) · [Changelog](CHANGELOG.md) · [MIT](LICENSE)

Install, update, configure and uninstall commands request privileges through `sudo` when needed.

## Checking for updates

Run `/opt/linux-motd/update.sh`. When the GitHub commit and installation fingerprint match the saved values, the command prints `Already up to date` and skips the archive download. Review any proposed file changes before confirming.

The preview compares `Version` (application), `Data version` (reference revision) and `Commit` (short Git SHA). Changed values in `Downloaded` appear in green on a color terminal. Unknown values stay uncolored. The summary and updater use color automatically on interactive terminals. Set `NO_COLOR=1` for plain text. Redirected output contains no color codes.

- `/opt/linux-motd/update.sh --force` downloads the archive for a full comparison. Identical files require no reinstall.
- `/opt/linux-motd/update.sh --yes` applies changes without prompting. Both options can be combined.

The installer maintains `[repository]` in `/etc/linux-motd/update.ini`. Defaults are `name=Maxima-Pridex/linux-motd` and `branch=main`. The updater manages `commit` and `fingerprint`. To persist a different source, use only a trusted public repository. Replace OWNER with your fork owner.

```sh
sudo env LINUX_MOTD_REPOSITORY=OWNER/linux-motd LINUX_MOTD_BRANCH=main /opt/linux-motd/update.sh
```

If the GitHub API is unavailable, the updater compares the full branch archive. Running `bash install.sh` from a complete local source tree works offline. An unknown SHA requires an archive on the next online check. Cancelling leaves the saved update state intact.
