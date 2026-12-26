### For contributors

- Every model of the Mac app, the Windows tray and the MCP server that reads
  the CLI's JSON is checked against `schema/benchbar.schema.json` now. New are
  the documents of `open`, `users`, `site open-as`, of the commands that share
  a profile (`export`, `import`, `check`, `subscribe`, `update`, `remove`), of
  `share`, the host's and a guest's, of `bench forget`, `remove`, `scratch` and
  `gc`, and of `db orphans` (#418).
