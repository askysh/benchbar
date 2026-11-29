### Command line

- A snapshot that no rollback made has `rollback_of` null in `site snapshot --json` and `site snapshots --json`, where it was the word "null" (#440).
- The header box of `site rollback` says rollback, not restore. The help says that a file the site gained after the snapshot stays: a rollback puts back the snapshot's files and deletes nothing (#440).
- `benchbar self-update --check` on a release candidate says it is one, newer than the latest release, and that its release is offered once it is out, where it said "BenchBar is up to date (0.8.3)" (#440).

### Docs

- The upgrade page says that an agent without a runner is a failure in 0.9, and why a plan for one bench can name another bench's agent (#440).
