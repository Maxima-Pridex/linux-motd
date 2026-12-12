# Changelog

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
