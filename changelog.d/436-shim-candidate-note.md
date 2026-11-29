### benchbar.exe

- `benchbar.exe self-update --check` on a release candidate says what it is, whether its release is published and the command that gets it (`benchbar.exe self-update --version X.Y.Z`, which also updates the CLI in WSL), where it said "a development build, not a release" and "up to date". A plain `benchbar.exe self-update` on a candidate refuses with the same command. A candidate is still offered no update (#436).
