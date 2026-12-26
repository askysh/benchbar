---
title: "How BenchBar works"
description: "The architecture of BenchBar: one CLI core, thin native clients, plan tokens for safe changes, and the verification pipeline."
---

BenchBar is built around one rule: **one CLI core owns all logic and
state, and every UI or agent client drives it over JSON.** The Mac menu
bar app, the Windows tray, the Windows command line shim and the MCP
server never edit a bench, a site or a service file directly.

## System overview

```text
+-------------------+  +-------------------+  +-------------------+
|  BenchBar.app     |  |  BenchBar Tray    |  |  Coding agents    |
|  macOS (Swift 6)  |  |  Windows (C#)     |  |  Claude, Cursor   |
+---------+---------+  +---------+---------+  +---------+---------+
          |                      |                      |
          | --json / --jsonl     | benchbar.exe         | MCP stdio
          |                      v                      v
          |            +-------------------+  +-------------------+
          |            |  Go WSL shim      |  |  benchbar mcp     |
          |            |  (windows/shim)   |  |  (stdlib Python)  |
          |            +---------+---------+  +---------+---------+
          |                      | wsl.exe              | --json / --jsonl
          +----------------------+----------------------+
                                 |
                                 v
          +---------------------------------------------+
          |  benchbar CLI  (Bash 3.2, lib/frappe-local) |
          |  commands, locks, leases, plan tokens, ops  |
          +----------------------+----------------------+
                                 |
             +-------------------+-------------------+
             |                                       |
             v                                       v
+-------------------------+             +-------------------------+
|  macOS platform layer   |             |  Linux / WSL layer      |
|  launchd, Homebrew,     |             |  systemd --user, apt,   |
|  Keychain, pf LAN guard |             |  0600 file, nftables    |
+-------------------------+             +-------------------------+
```

- **CLI core (`benchbar`, `lib/frappe-local/`):** targets macOS
  `/bin/bash` 3.2 with no extra runtime dependencies beyond the tools an
  install already needs. It is moving to Go in stages (see the
  [Roadmap](../../ROADMAP.md)); its commands and JSON stay the same.
- **Native clients (`macos/`, `windows/tray/`):** watch bench state,
  render logs and forms, and run `benchbar ... --json` or `--jsonl` for
  every action.
- **Windows shim (`windows/shim/`):** a small Go binary (`benchbar.exe`)
  that forwards PowerShell commands into WSL and handles Windows setup
  and self-update.
- **MCP server (`lib/frappe-local/mcp.py`):** a stdlib-only Python
  bridge that exposes read tools and plan/apply pairs to coding agents,
  labels bench output as untrusted data, and keeps an audit log.

## Fast reads and cold start

The Mac app and Windows tray poll read commands (`status`, `list`,
`where`, `path`, `commands`) continuously, so the CLI uses three
mechanisms to avoid paying the full startup cost on every poll:

1. **Lean loading (`FL_LEAN=1`):** read commands source only the
   libraries they need instead of parsing all of `lib/frappe-local/`.
2. **Generated command index (`lib/frappe-local/commands-index.sh`):**
   `scripts/commands-index.sh` builds direct lookup variables and a byte
   length for the command catalogue so Bash 3.2 skips scanning the table
   on startup.
3. **Exec and hash budgets:** `tests/test-status-cost.sh` and
   `tests/test-render-cost.sh` count every subprocess and file hash a
   read or lifecycle command triggers and fail CI if a change exceeds
   its budget.

For slow checks, `benchbar doctor` collects shared facts once into a
private folder (`facts.sh`) and runs independent read checks in parallel
process groups, then outputs rows in deterministic order.

## Safe mutations and agent contracts

Commands that change a bench, a site, apps or ports follow the same
pipeline whether a person, a GUI or an agent calls them:

```text
caller
  |
  +--> 1. benchbar <cmd> --dry-run --json
  |         computes plan + keyed, timed token (plan-token.sh)
  |
  +--> 2. Review (terminal prompt, app sheet, or MCP elicitation)
  |
  +--> 3. benchbar <cmd> --apply TOKEN --yes --jsonl
            |
            +-- lease gate (lease.sh)      refuses if leased by another caller
            +-- run lock (lock.sh)         O_EXCL claim (fl_mkdir_excl)
            +-- recompute plan             refuses if state changed since step 1
            +-- op record (ops.sh)         persists progress and result
            +-- history log                records caller, args (scrubbed), exit
            +-- single done line           exit, changed[], warnings[], next_actions[]
```

- **Cooperating leases** prevent two callers (for example a person and a
  coding agent) from restarting or migrating the same bench at once.
  Leases are coordination, not access control.
- **No silent overwrites:** `repair`, `app update`, `site restore` and
  `pull` back up or isolate state before changing anything, and `pull`
  neutralizes copied sites by default.
- **Platform boundaries:** `lib/frappe-local/platform.sh` picks `macos`
  or `linux` once at startup from `OSTYPE` (no `uname` subprocess). On
  Linux it sources `platform-linux.sh` and `systemd.sh` after the base
  libraries to replace platform-specific functions in place.

## Contracts and verification

Every layer shares one schema and runs through tiered CI checks:

- **One JSON schema:** `schema/benchbar.schema.json` is the source of
  truth. `scripts/json-schema-check.py` validates recorded fixtures,
  live mock output, Swift models, C# DTOs and MCP readers against it.
- **Generated docs:** `scripts/docs-reference.py` keeps CLI flag tables,
  environment variables and MCP tool tables in sync with `commands.sh`
  and `mcp.py`.
- **Hermetic mock tests:** `tests/run-tests.sh` runs each test inside a
  throwaway `HOME` with mock tools. Test seams are read only when
  `FL_TESTING=1`. `tests/affected.sh` selects impacted tests on pull
  requests; full matrices run on pushes and nightly.
- **Real hardware checks:** `real-install.yml` and Linux CI install and
  upgrade real benches from the previous release on schedule and before
  shipping, catching OS differences mocks cannot simulate.
- **Supply chain:** releases publish `SHA256SUMS` and GitHub build
  provenance attestations; `install.sh`, `install.ps1` and the Homebrew
  tap verify them.

## Related

- [Compared with other ways to run a bench](alternatives.md)
- [Port blocks](port-blocks.md)
- [How sharing keeps your bench safe](sharing-safety.md)
- [JSON schema overview](../json-schema.md)
- [Roadmap](../../ROADMAP.md)
