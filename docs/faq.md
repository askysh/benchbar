---
title: "FAQ"
description: "Short answers to common questions: Docker, existing benches, sudo, what uninstall removes, ports, reboots, a slow Mac and where the logs are."
---

Each answer links to the page that has the detail.

## Do I need Docker?

No. BenchBar runs a bench natively, with Python, Node, MariaDB and Redis
installed on your machine. See
[BenchBar compared with other ways to run a bench](concepts/alternatives.md).

## Can I use a bench I already have?

Yes. `benchbar adopt PATH` registers it. It writes only the service
files and never runs `migrate`, `build` or `update`. See the
[Quick start](quick-start.md).

## Why does BenchBar ask for sudo?

On macOS, `sudo` is used only for the `/etc/hosts` line of a site and the
patched wkhtmltopdf package. On Linux it is used for apt, the wkhtmltopdf
package and the MariaDB admin step. The command asks once, before it
starts, and says why. See [Install](install.md).

## Does BenchBar delete my benches?

No. `benchbar` never deletes a whole bench. `benchbar site drop` and
`benchbar pull --replace` back up the database first. Uninstalling
removes BenchBar and keeps your benches. See [Uninstall](uninstall.md).

## What happens to my bench after a reboot?

A bench that was running comes back. It restarts after a crash and pauses
with a notification when it keeps crashing. See
[Benches and sites](guides/benches-and-sites.md).

## My Mac is slow after installing BenchBar

A bench that starts at login, with MariaDB and Redis, uses about 1 to 1.5 GB
of RAM all day, also when you do not use it. On a Mac with 8 GB that is a
large part of the memory, and the Mac gets slow, with `python` high in
Activity Monitor. Check what runs:

```bash
benchbar status          # state, and the memory it uses now
benchbar status --json   # the same, as "memory" (bytes)
benchbar doctor          # warns "Low RAM at login" on 8 GB or less
```

To stop it:

- **The bench.** `benchdown` stops it now. `benchbar autostart off` keeps it
  from starting at login; `benchup` starts it when you want it. A new
  install on a Mac with 8 GB of RAM or less already has autostart off. Turn
  it on with `benchbar install --autostart on` or `benchbar autostart on`.
- **MariaDB.** The install starts Homebrew's MariaDB at login, because
  `benchup` and every site need it. `brew services stop mariadb@10.11`
  stops it until you start a bench again; `benchup` starts what it needs.
  Do this only when no other tool on the Mac uses that MariaDB.
- **Memory pressure.** Quit a program you do not use and look at the
  Memory Pressure graph in Activity Monitor: green is fine, yellow or red
  means the Mac is swapping.
- **`trustd` or `syspolicyd` at a high CPU** just after a large install is
  usually the system checking the many new files once. It settles in a few
  minutes and is not the bench.

If you chose to keep the bench running at login, `benchbar doctor --ack
low_ram_autostart` silences the warning. See the check in
[Doctor checks](reference/doctor/service-checks.md#low_ram_autostart) and the
[`autostart` command](reference/cli/other.md#autostart).

## Port 8000 is busy. What now?

Each bench has its own [port block](concepts/port-blocks.md). `benchbar
ports plan` shows the allocation without changing anything.

## Where are the logs?

`benchbar logs` shows the bench logs. The logs of every `benchbar` run
and its backups are in the [state folder](glossary.md#state-folder).
For Homebrew and the one line installer on a Mac, that is
`~/.local/state/benchbar`. On Linux it is `$XDG_STATE_HOME/benchbar` when that variable is set, else the same `~/.local/state/benchbar`. In a
git checkout it is the `.benchbar/` folder of the checkout. See
[Troubleshooting](troubleshooting.md).

## How do I update?

See [Update and migrate](upgrade.md). On Windows, see
[Update](windows.md#update).

## Can a coding agent work on my bench?

Yes, through MCP or the CLI. Repairs and installs stay with you. See
[Coding agents and MCP](guides/agents.md).

## What do the words mean?

See the [Glossary](glossary.md).
