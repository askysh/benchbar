### For contributors

- `schema/benchbar.schema.json` defines more of the documents the Mac app and
  the Windows tray read, so the tests check their fields against what the CLI
  prints: `history`, `lease list`, `stats`, `commands`, `run` and `op` (#418).
