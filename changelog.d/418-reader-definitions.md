### For contributors

- `schema/benchbar.schema.json` defines more of the documents the Mac app and
  the Windows tray read, so the tests check their fields against what the CLI
  prints: `history`, `lease list`, `stats`, `commands`, `run`, `op`, `pull`, the
  site snapshots, and the plans and results of `site add`, `drop`, `restore`,
  `rollback` and `move` (#418).
