### Mac app

- The plan of an app add opens for an app of the bench that has no git
  remote, and for a CLI older than 0.8 (#418).

### For contributors

- `schema/benchbar.schema.json` defines the plans of `app add` and
  `app update`, and the schema test fails for a Mac app field that cannot be
  empty where the CLI may print `null` (#418).
