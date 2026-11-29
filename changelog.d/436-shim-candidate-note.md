### benchbar.exe

- `benchbar.exe 0.9.0` updates a CLI at `0.9.0-rc.N` in WSL to 0.9.0. It read a candidate as its release and skipped the step, so a tester who moved from a candidate to its release kept the candidate's CLI (#436).
- `benchbar.exe self-update --check` on a release candidate says what it is, whether its release is published and the command that gets it (`benchbar.exe self-update --version X.Y.Z`, which also updates the CLI in WSL), where it said "a development build, not a release" and "up to date". A plain `benchbar.exe self-update` on a candidate refuses with the same command. A candidate is still offered no update (#436).

### Windows tray

- Check for Updates on a release candidate names the candidate and the command for its release, where it said "You have the latest version." (#436).
