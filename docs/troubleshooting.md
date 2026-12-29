# Troubleshooting

[linux-motd](../README.md)

```bash
systemctl list-timers --all 'linux-motd*'
journalctl -u linux-motd-snapshot.service -n 30 --no-pager
sudo systemctl start linux-motd-snapshot.service
/opt/linux-motd/linux-motd.sh --cached
/opt/linux-motd/linux-motd.sh --live
```

[Acceptance checklist](../tests/acceptance.md) · MIT

### Server state and support dates

The background collector reads systemd unit files, loaded services and process names once per software check. PostgreSQL, MySQL, MariaDB, Percona Server, Firebird, Redis and Memcached use this snapshot. Gray entries show the EOL date and day count even outside the warning window, or EOL unknown if no confirmed date exists. DISABLED means automatic startup is disabled but manual or dependency activation is possible. MASKED means systemd blocks activation, including manual starts. Both labels require an inactive server. Enabled but stopped services and failures generate warnings and keep lifecycle checks. Running servers and uncertain states retain normal checks. The service status can lag by one collection interval. PostgreSQL versioned units and executable paths help distinguish branches. Custom names and ambiguous instances may retain EOL checks. PHP, Java and Node.js do not require a service. Memcached has no bundled EOL dates and follows the unknown-date rule.
