# Live acceptance checklist (not yet executed)

Use a disposable Ubuntu 22.04+ VM and CentOS Stream 9 VM. Keep an existing SSH
session open throughout login tests.

For automatic-update display, compare the next activation with
`systemctl list-timers --all 'apt-daily*' 'dnf-automatic*'` and the effective
APT/DNF configuration. Check separate APT timers, a combined no-argument APT
cycle, the DNF install and download/notify modes, and disabled timers.
On disposable VMs only, schedule a reboot far enough in the future with
`shutdown -r +30`, verify the scheduled warning in root and administrator
sessions, cancel with `shutdown -c`, and verify the warning disappears. Check
that an unscheduled reboot-required warning still works. Do not test by
scheduling a reboot on a production server.

1. Install from a temporary source tree. Press Enter for the default path on one
   VM (expected `/opt/linux-motd`), use a custom root-owned path on the other. Check the saved install path,
   timer enablement, and manual summary. Verify installed units using
   `systemd-analyze verify /etc/systemd/system/linux-motd.{service,timer}`.
2. Reinstall from a separate extracted archive. Verify no prompt if unchanged; approve/cancel changed files, no duplicate
   profile hook, same path, unchanged custom config and permissions.
   Also test standalone GitHub installation, installed-copy update (approve/cancel),
   unchanged source, offline source-tree install, and a failed download. Confirm config
   and path remain unchanged and no GitHub request occurs on SSH login.
3. SSH as root, a sudo/wheel user, and an ordinary user. Verify exactly one
   summary for every user. Verify denied filesystem or service data is labeled without aborting the summary. Verify `ssh host true`,
   `ssh -t host true`, SCP, SFTP and Ansible command output remain unchanged.
   Check that stock sysinfo, header, help links, news and release-upgrade advertisements do not appear; unattended-upgrades kept-back warnings appear in System alerts (excluding explicit APT holds); end-of-support notices remain.
4. Compare local disk values with `df -B1`, RAM with `free -b`, and IPs with
   `ip -o addr`. Verify color thresholds, ASCII/UTF-8 and narrow terminal.
   Verify the full URL fits on the title line when possible, shared second column,
   inline CPU/Load, ZRAM details and long mount paths on wider terminals, and
   graceful wrapping on narrower terminals. Check CPU topology on bare metal
   and vCPU reporting inside a VM. Upgrade v1.0.0, v1.0.1 or v1.0.2 to v1.0.5 with custom settings. Verify actual
   SSH terminal width (without exporting COLUMNS), legacy link migration,
   both run-parts modes, and empty ZRAM without a compression ratio.
5. Mount WebDAV, CIFS and NFS test shares. Verify cache appears, disappears from
   display on unmount, and is recreated after remount. Test paths with spaces.
6. In a disposable environment, interrupt one remote filesystem while leaving
   others healthy. Verify SSH summary stays responsive; failed data becomes
   stale/unavailable, healthy mount cache updates, and there is no growing set
   of blocked workers for the same target. Reconnect and verify recovery.
7. Reboot. Verify no cached pre-reboot values, timer enabled, first automatic
   collection, and subsequent updates. Verify no network requirement for boot.
8. On BitrixVM, verify that an already commented `# ~/menu.sh` line and an
   ordinary Linux installation cause no additional prompt. With the standard
   active `#menu` / `~/menu.sh` block, test default refusal, explicit approval,
   repeated installation, manual `/root/menu.sh`, and restoration on uninstall.
   Verify unrelated edits to `/root/.bash_profile` survive and a modified marker
   is not overwritten. Check owner, mode and SELinux context on the live VM.
9. Run config.sh; change the update interval, verify the timer; cancel or enter an invalid value and verify that configuration is unchanged. Check package cache on Ubuntu and CentOS, ZRAM and mixed swap against /proc/swaps, and verify no repository refresh occurs. Test updating from 0.1.4 and 0.1.5; verify the explicit one-time SHOW_BARS migration and preserve all other settings. for a single complete preview, use the fresh standalone installer once. Verify future updates list new files before confirmation.
10. On Ubuntu upgrade from 1.0.5 with a failed motd-news.service (203/EXEC). Verify original executable mode/link restored, ENABLED=0, timer unchanged, old failed state cleared, and a manual `systemctl start motd-news.service` completes without news output. Uninstall restores the original ENABLED setting and leaves unrelated edits untouched. Verify Ubuntu kept-back counts with no holds, mixed holds, all held, missing list and failed hold query. Check the stock 92-unattended-upgrades hook is restored with SHOW_UPDATES=0 and on uninstall. Check update prompt: Enter accepts; n and EOF cancel without changes. Re-enable a presentation hook and verify same-version update offers repair. Uninstall using uninstall.sh (Enter cancels). Verify timer/profile removed, Ubuntu stock hook restored, config
   retained, normal SSH and file transfers work. Reinstall if needed.

Measure login summary runtime with `time /opt/linux-motd/linux-motd.sh`
on both VMs, with healthy and unavailable network mounts. Target <1 second on
healthy servers. Record observed timings and any deviations.

- On DNF hosts, verify a successful automatic transaction with `EE` in the Altered column reports its end time as Last update. Verify an older running standard kernel-core with a newer installed version produces a pending-reboot warning if installed since boot, or a not-running-after-reboot warning if installed before boot. Verify the warning clears after booting the latest kernel; verify ordinary reboot advice without a newer kernel and the neutral fallback when timing is unknown.
- Compare Last check on DNF against the latest `Metadata cache created.` message from dnf-makecache.service; verify the approximate (`~`) fallback when the journal has no completion message but last_makecache exists. On Ubuntu 26.04 without update-notifier-common, compare with update-stamp (no `~`) and local Python APT counts, including a security version superseded by a newer candidate. Verify cache regeneration after reboot, missing/future timestamps, and no repository requests. For legacy MOTD News migration on a minimal Ubuntu image without /etc/default/motd-news, verify only an informational message and executable hook restoration; no configuration file is created.

- On CentOS Stream 9/systemd 252, verify `Last check` has no `~` when a valid `Metadata cache created.` record exists within the last 1000 dnf-makecache.service journal entries, even when `journalctl --grep` returns no entries. Verify later skipped timer runs do not replace the completion date; unavailable journals still use the approximate stamp.

- On Ubuntu 22.04, 24.04 and 26.04, verify that the newest valid `update-success-stamp` or `update-stamp` is displayed without `~`, even when only one exists. Reject future timestamps; leave DNF approximation behavior unchanged.
