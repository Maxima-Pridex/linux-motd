# Extending linux-motd

## When a new release appears

For an existing product with unchanged detection, update the INI files only. Keep hosts, individual installations and local workarounds out of the project. Bash discovers facts such as a package name, a runtime version or a live connection. Data determines the support window and compatible releases.

### Lifecycle dates

Edit `data/lifecycle.ini`. Add a vendor source, the scope of support and the inclusive final date. Example with fictional dates:

```ini
[software:Example]
7.*=2030-01-31
7.3.*=2031-01-31
7.3.8=2031-02-28
```

Exact keys win, then the longest matching dotted branch. Here 7.3 and 7.3.9 use the second rule. 7.30 uses the first. Use the same syntax in `[os:<ID>]`, `[estimate:<product>]` and `[review:<product>]`. Estimates and review reminders never establish expiry. Leave unsupported guesses out. Preserve distro-info and SUPPORT_END precedence and never inherit dates from ID_LIKE.

For package inventory, known branches group by the matching rule. For unlisted releases, `[branch-depth]` controls the display depth (default 2). A product.major key overrides the product default. Detection limits precision, e.g. a Java major cannot establish an exact patch version.

### Compatibility

Edit `data/compatibility.ini`. Use one complete section per application branch. Web apps select the most specific dotted section and do not merge with parents. For example, [BookStack.26.12] overrides [BookStack.26]. Dependencies accept an explicit comma-separated list or a minimum such as PHP=>=8.3. Check a confirmed runtime before applying requirements. For Duplicati, .NET 11.0 maps to [Duplicati.NET11] and 11.1 to [Duplicati.NET11.1]. Only add rules after checking upstream documentation.

OS dependencies use the literal os-release ID unless [os-names] maps it to a display name. Preserve VERSION_ID exactly. A missing rule must never generate an incompatibility warning.

## Changes to detection

Add code for a new discovery mechanism or product layout only when needed. Parse local metadata as data. Do not execute discovered programs, source metadata, read secrets or make network calls during login. Preserve the distinction between installed, active and disabled services. Include a fixture that adds a future release through INI alone and a negative case for an unknown release.

## Before submitting

Run from the project root without root privileges:

```bash
bash -n common.sh
bash -n collect-software.sh
bash tests/os-lifecycle.sh
bash tests/software-rules.sh
git diff --check
```

Keep the reader and data format compatible. Change SCHEMA_VERSION or MIN_MOTD_VERSION only when format compatibility requires it. Coordinate those changes with installer validation.

## Update contract

Keep update state separate from runtime preferences. Read it as literal data. Bind a known commit to the downloaded archive and repository. Save state atomically after a successful install or a verified no-change comparison. Preserve the last successful state on failure or cancellation. Invalidate the fast path when managed files change. Keep local installs offline and test GitHub failures without credentials or network access.

Run `bash tests/update-state.sh` and check syntax with `bash -n install.sh` and `bash -n uninstall.sh`. Update both user guides with current commands and expected behavior. Keep historical details in the change log when needed.

## Versioning

Use one project release number in VERSION, written as MAJOR.MINOR.PATCH. Choose the highest applicable level since the last published release and reset lower numbers to zero.

- **Major** for incompatible changes to supported interfaces or an exceptional new capability that the maintainer explicitly designates as a milestone. Document any compatibility impact.
- **Minor** for other new features, including new flags and automatic update optimizations.
- **Patch** for backward-compatible fixes that restore intended behavior.

For example, adding a new update mode to 2.6.0 gives 2.7.0. Correcting a defect in that mode gives 2.7.1.

Keep the project version unchanged for data-only changes. When reference rules change, set VERSION in data/VERSION to YYYY.MM.DD.N using the release date and a daily sequence starting at 1. Increment N for each additional revision that day. Documentation and tests alone change neither version. The updater checks the Git commit SHA independently of the release number. Only managed files are installed.

Group all changes for the same unpublished release under one version. A follow-up commit is fine. Never renumber a published release. Before shipping, verify that VERSION, both README version labels and the first release heading in CHANGELOG.md agree.

Run `bash tests/update-preview.sh` to check version columns and terminal colors.
Run `bash tests/color-config.sh` to verify configuration migration.
