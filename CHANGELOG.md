# Changelog

## 2.7.0

- Select terminal colors automatically and honor `NO_COLOR` for summaries and updates.
- Show Version, Data version and Commit side by side. Highlight changed values in the downloaded row.
- Check the GitHub commit and installed files before downloading an archive. Use `update.sh --force` for a full comparison.

## 2.6.0

- Share exact and wildcard lifecycle matching across operating systems and software.
- Resolve web app branches, Duplicati runtime requirements and OS labels from compatibility data.
- Document extension rules in CONTRIBUTING.md and test data-only additions.

## 2.5.2

- Resolve OS lifecycle dates by exact version and then the most specific branch in lifecycle.ini. Include Rocky Linux and RED OS dates and correct AlmaLinux 8 EOL.

## 2.5.1

- Add a dedicated update command and automatic privilege elevation for administrative commands.

## 2.5.0

- Show PSI alerts in System alerts using the five-minute average (some avg300). Warning and critical thresholds are 20% and 50% for CPU, 2% and 10% for memory, and 10% and 30% for I/O.
- Skip unavailable PSI metrics silently. Cached logins use the existing snapshot and require no kernel changes.

## 2.4.1

- Report running automatic upgrade services with elapsed minutes, and failed services, for Mint, APT and DNF.
- Include the managed APT hook in the standard update plan. Replace local edits to 99linux-motd on update and retain config.conf.

## 2.4.0

- Add Linux Mint 21, 22 and 27 lifecycle dates, Mint Update scheduling and Ubuntu security pocket detection using UBUNTU_CODENAME.
- Track APT checks on Ubuntu, Debian and Mint using a managed success hook when the distribution hook is absent. Preserve local changes.
- Skip GVFS, document portals and temporary FreeRDP mounts. Keep other FUSE filesystems visible.
- Split English and Russian usage guides into short READMEs and detailed reference pages.

## 2.4.0

- Add Linux Mint 21, 22 and 27 lifecycle dates, Mint Update scheduling and Ubuntu security pocket detection using UBUNTU_CODENAME.
- Track APT checks on Ubuntu, Debian and Mint using a managed success hook when the distribution hook is absent. Preserve local changes.
- Skip GVFS, document portals and temporary FreeRDP mounts. Keep other FUSE filesystems visible.
- Split English and Russian usage guides into short READMEs and detailed reference pages.

## 2.3.2

- Review Memcached 1.6 on 2027-06-26. This is not an EOL date.

## 2.3.1

- Show inactive DISABLED and MASKED servers in gray with support dates and day counts regardless of the alert window.
- Keep normal lifecycle alerts for running servers and failed units.

## 2.3.0

- Reclassify the service-aware EOL checks introduced in 2.2.3 as a minor release. No functional changes.

## 2.2.3

- Check server packages against systemd and running processes in the background.
- Show inactive disabled servers in gray. Keep EOL checks for running, failed, enabled or uncertain services.
- Recognize Memcached, Percona server core and versioned PostgreSQL instances. Add server state tests.

## 2.2.2

- Allow 10 seconds for RPM and dpkg-query inventory. Report timeout separately from other failures.
- Retry failed inventory on the first timer tick after 5 minutes. Keep the hourly interval after success.

## 2.2.1

- Suppress distant EOL estimates and schedule a Redis 8.12 lifecycle review.
- Keep unknown branches visible and reserve CRITICAL for confirmed dates.

## 2.2.0

- Warn about missing or invalid OS and software EOL dates.
- Add AlmaLinux major version fallback and separate Percona planning estimates.

## 2.1.1

- Show the current server time and uptime when rendering cached data.
- Report stale cache age and future timestamps in System alerts.

## 2.1.0

- Collect local metrics in a systemd timer and atomically cache data for all users.
- Render at the actual terminal width without probing the system during SSH login.
- Flag stale or missing snapshots and provide explicit cached and live diagnostics.
- Align dated software and compatibility alerts at 180 and 30 days.
- Simplify both READMEs and remove obsolete migration guidance.

## 2.0.2

- Warn at 90% ZRAM usage and escalate at 95% only without another swap device.
- Report critical combined swap usage at 90% when less than 10% RAM is available on mixed setups.
- Use the same severity for resource colors and alerts.

## 2.0.1

- Show OS support alerts only in the final 30 days and after expiry. Keep the 180-day OS label color threshold and application compatibility warnings.

## 2.0.0

- Show software problems only. Cache local runtime and compatibility checks outside SSH login using the existing systemd timer.
- Warn 180 days before OS or compatibility deadlines and 30 days before software EOL.
- Group local bind mounts below their source volume and avoid duplicate usage alerts.
- Move lifecycle and compatibility rules into a versioned data directory. Upgrade the legacy flat installer and support offline archives.

## 1.5.0

- Show Java versions and the system default without starting Java. Report build-specific support information and warn for known Red Hat and Temurin deadlines.

## 1.4.0

- Show the summary for all interactive SSH users, without group checks or elevated privileges. Remove the obsolete ADMIN_GROUPS setting on upgrade.
- Distinguish explicit permission failures from missing or unavailable data.

## 1.3.3

- Group installer file changes as ADDED, CHANGED, REMOVED, UNCHANGED; sort each group alphabetically (case-insensitively).

## 1.3.2

- Label non-ZRAM swap as `Swap` also when ZRAM is active; keep calculations and resource order unchanged.

## 1.3.1

- Explain the exact unsafe installation or administration path component, its ownership or permissions, without relaxing path checks.
- Display memory resources in RAM, ZRAM, other swap order.
- Group alerts as CRITICAL, FAILED, WARNING; show system alerts before software lifecycle alerts within each severity, and sort software and failed service names alphabetically.

## 1.3.0

- Add OS and upstream software lifecycle alerts: yellow within 30 days, red after the last supported day.
- Detect installed DEB/RPM software branches without repository lookups; omit unknown dates and deduplicate branches.
- Replace `os-support.ini` with bundled `lifecycle.ini`, refreshed on update and removed on uninstall.

## 1.2.1

- Add `-y` / `--yes` for noninteractive installation and updates; forward it to the downloaded installer, keep the update plan and all safety checks, and retain the default No for the optional BitrixVM menu change.
- Cover installer arguments, forwarding, directory selection and confirmation in regression tests.

## 1.2.0

- Display the standard OS support end date inline as `EOL: YYYY-MM-DD`, using native data first and an editable, preserved INI fallback for CentOS Stream.
- Color the date by calendar days remaining; omit unknown dates without network requests or new dependencies.

## 1.1.0

- Add a compact automatic-update schedule and configured reboot policy to System updates. Recognize separate and combined APT cycles and the standard DNF Automatic timer modes.
- Report a reboot actually scheduled through systemd-logind; preserve the warning for a newer kernel that did not boot. Keep update configuration and package caches unchanged.
- Add schedule, reboot-state and narrow-terminal regression tests; document timer and detection limitations.

## 1.0.9

- Treat both valid APT update stamps as primary completion timestamps, including minimal installations without update-notifier-common. Select the newest valid stamp without an approximation prefix; keep DNF fallback behavior unchanged.
- Clarify timestamp semantics and limitations in both READMEs; extend regression tests.

## 1.0.8

- Find DNF makecache completion timestamps by locally filtering a bounded journal excerpt, avoiding systemd 252 journalctl --grep false negatives.
- Document fallback and unavailable update values as diagnostic hints, not package manager failures; add regression coverage.

## 1.0.7

- Use native APT check timestamps and DNF makecache completion logs, with explicitly approximate fallback stamps.
- Count local security updates on minimal Ubuntu and Debian when python3-apt is already installed.
- Treat a missing Ubuntu MOTD news configuration as informational during legacy hook migration.

## 1.0.6

- Disable Ubuntu MOTD news through its native ENABLED setting instead of removing executable permissions. Preserve timers, restore legacy hook state and clear its old 203/EXEC failure. Restore the original configuration line on uninstall only if the managed line is unchanged.

## 1.0.5

- Recognize DNF automatic upgrade transactions with status markers in the Altered column; verify success and use the transaction end time.
- Warn when a newer standard RPM kernel-core is installed for the running kernel family, independently of needs-restarting; distinguish a pending reboot from an older kernel still running after reboot, and ordinary reboot advice without a newer kernel when verified. Keep package queries in the background and accept older update cache formats.

## 1.0.4

- Report unattended-upgrades kept-back packages in System alerts using the background update cache; exclude explicit APT holds and distinguish unknown results.
- Reversibly suppress the redundant Ubuntu 92-unattended-upgrades hook while update collection is enabled; repair re-enabled hooks and restore on uninstall or disabling updates.

## 1.0.3

- Suppress Ubuntu header, help links, MOTD news and release-upgrade advertisements with reversible hook changes; retain other system notices.
- Default to Yes for a planned update (Enter), but cancel on EOF or an explicit non-Yes answer; uninstall and BitrixVM prompts remain opt-in.
- Detect re-enabled Ubuntu presentation hooks even when program files are unchanged.

## 1.0.2
- Read terminal width from the actual output TTY at SSH login; retain the COLUMNS fallback.
- Exclude saved Ubuntu MOTD links from both run-parts modes; migrate managed legacy links and restore them on uninstall.
- Hide ZRAM compression ratio when no swap pages are used; retain physical RAM information.

## 1.0.1
- Remove the title separator and keep the full project URL inline when it fits.
- Share a dynamically sized second column across system, resource and update rows; include full CPU, ZRAM and mount labels when space permits.
- Show online physical CPU topology as `20C / 28T`, prefix multiple sockets, and report guest vCPUs without guessing physical topology.
- Preserve settings, collectors and installer behavior.

## 1.0.0
- Compact shared-column resource table, optional bars disabled by default.
- Inline project URL, compact network addresses, no separator rules.
- Inline ZRAM compression details where width permits; local disks before remote disks.
- Show cached network values without a redundant label when fresh; retain stale/error warnings.
- Color package update counts and resource thresholds.
- Migrate enabled bars to the new default once on upgrade from 0.x, after approval.

- Hand off to the downloaded installer before planning and confirmation.
- Show newly introduced managed files before updating; validate the fresh inventory.
- Apply the same preview and confirmation to offline source updates.

## 0.1.5
- Align paired fields and resource columns; adapt to narrow terminals.
- Show version, project URL, local time, network interfaces before memory.
- Separate active ZRAM from other swap and show compression details.
- Add offline, cached package update information and system alerts.
- Add config.sh and uninstall.sh, with shared administrative functions.
- Preserve existing paths, configuration and BitrixVM integration on upgrade.
- Keep internal installer handoff compatible with v0.1.4.
