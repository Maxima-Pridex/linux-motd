Read [CONTRIBUTING.md](CONTRIBUTING.md) before changing detection, lifecycle data or compatibility checks. Keep release policy in INI files. Run the documented tests before delivery.

Write user documentation for the current release. Describe what to run, expected results and recovery. Keep migration history and obsolete workflows out of usage guides. Cover automatic migration in tests. Follow CONTRIBUTING.md for update changes.

Follow [Versioning](CONTRIBUTING.md#versioning). Use one project release number. For reference changes, increment only the data revision in data/VERSION unless application code also changes. Documentation and tests alone change neither number. Use patch for fixes, minor for features and major for breaking changes or a maintainer-designated milestone. Verify release labels before delivery.
