# Compatibility

[linux-motd](../README.md)

## Linux Mint and APT

Mint 21.x, 22.x and 27.x use the final day of each published support month. Ubuntu support dates do not carry over. Only package classification uses the Ubuntu base codename from `UBUNTU_CODENAME`. This mapping excludes LMDE.

With `SHOW_UPDATES=1` on Ubuntu, Debian and Mint, the installer checks dpkg ownership of `15update-stamp`, its contents and the effective command in `apt-config dump`. It adds `/etc/apt/apt.conf.d/99linux-motd` if the stock hook from `update-notifier-common` is absent. Other hooks do not qualify. A removed or disabled registered stock file is respected.

Reapplying the installation after the stock hook appears, disabling package monitoring or uninstalling removes the managed hook and its empty stamp. Updates overwrite local edits to the reserved file `99linux-motd`. Keep custom APT rules in a separate file. The installer retains `config.conf`.

### OS support dates

The OS name is followed by `EOL: YYYY-MM-DD` (End of Life), indicating the standard support end date when available. The same label is used after support ends. Ubuntu and Debian use the `eol` column in their native `/usr/share/distro-info/` CSV files; other native dates can be read from `SUPPORT_END` in `/etc/os-release`. If neither yields a valid date, the installation directory's `data/lifecycle.ini` supplies a fallback by exact `os:ID` section and `VERSION_ID` key. The bundled file is replaced on update and removed on uninstall. Dates are not downloaded during login, extended support is not queried, and derivatives do not inherit dates from their base distribution. An unavailable or invalid date is omitted. Colors are green for more than 180 days, yellow for 31–180 days and red for 30 days or less (including expired support). Generic `SUPPORT_END` has the meaning assigned by the distribution itself.

### Lifecycle alerts

All dated software and compatibility checks use WARNING for 31–180 days remaining and CRITICAL for 30 days or less, including expired dates. Listening addresses do not affect severity. OS alerts start at 30 days and become critical after the last supported day. Checks cover DEB/RPM packages for PHP, MySQL, Percona Server, MariaDB, PostgreSQL, Firebird, Redis, Memcached and Node.js. Java release files under /usr/lib/jvm and beside the resolved /usr/bin/java provide Red Hat full support dates without ELS and Temurin month-end estimates. Missing or invalid EOL dates for the OS and recognized software branches trigger WARNING. AlmaLinux uses the major version for fallback. Percona estimates warn only within 180 days or afterward. Memcached 1.6 warns only from its review date (2027-06-26). Redis 8.12 has a review date of 2027-03-01 while EOL is pending. Neither type triggers CRITICAL. Distribution backports, subscriptions and containers are outside scope.
