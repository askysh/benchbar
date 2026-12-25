<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/app-icon-dark.png">
    <img src="docs/images/app-icon-light.png" width="128" alt="The BenchBar icon: a park bench on the run">
  </picture>
</p>

<h1 align="center">BenchBar</h1>

<p align="center">Local Frappe and ERPNext benches on macOS, Linux and Windows (WSL): a CLI that runs them in the background, with a menu bar app on the Mac and a tray app on Windows to watch them.</p>

<p align="center">
  <a href="https://github.com/askysh/benchbar/releases/latest"><img src="https://img.shields.io/github/v/release/askysh/benchbar" alt="Latest release"></a>
  <a href="https://github.com/askysh/benchbar/actions/workflows/ci.yml"><img src="https://github.com/askysh/benchbar/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <img src="https://img.shields.io/badge/platforms-macOS%20%7C%20Linux%20%7C%20Windows%20(WSL)-lightgrey" alt="Runs on macOS 14 or later (Apple Silicon), Ubuntu 24.04 and Windows with WSL">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/askysh/benchbar" alt="License: MIT"></a>
  <a href="https://benchbar.akashmishra.com"><img src="https://img.shields.io/badge/docs-benchbar.akashmishra.com-blue" alt="Documentation"></a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/popover-dark.png">
    <img src="docs/images/popover-light.png" width="340" alt="The BenchBar popover: a running bench with Start, Stop, Restart, its sites and a health summary">
  </picture>
</p>

## Why

BenchBar runs a [bench](docs/glossary.md#bench) natively, with Python, Node, MariaDB and Redis from
Homebrew and no Docker or VM in between, so file watching, `bench build`
and a debugger run directly on the host and the setup matches what
most Frappe developers run on Linux (see the
[Roadmap](ROADMAP.md) for the planned native-versus-container benchmark;
this page makes no unmeasured speed claim). Each bench (the folder that holds
a Frappe installation and its sites) runs as a launchd agent, the macOS
way of running a program in the background: it keeps running after you close Terminal, comes back after a reboot when it
was running, restarts after a crash and pauses with a notification when
it keeps crashing. When something breaks, `benchbar doctor` names the
exact fix for every problem it finds, and `benchbar repair` applies only
those fixes, in order, with a backup before each change.

## Install

```bash
brew install askysh/tap/benchbar askysh/tap/benchbar-app
```

That installs the CLI (the `benchbar` formula) and the menu bar app (the
`benchbar-app` cask). Type both names: Homebrew trusts a third party tap
only for the names you type. The app needs Apple Silicon and macOS
Sonoma or later; on an Intel Mac, `brew install askysh/tap/benchbar`
installs the CLI alone (written for Intel, not checked on real hardware). The app carries its own copy of the CLI, and
Homebrew's `benchbar` hands off to it, so one update of the app (Update
Now in the app, or `brew upgrade`) updates both. Without the app, `brew
upgrade askysh/tap/benchbar` updates the CLI.

The one line installer is the alternative. It checks macOS, the Command
Line Tools and Homebrew, puts the CLI in `~/.local/bin` and the app in
`~/Applications`, and never runs `sudo`:

```bash
curl --proto '=https' --tlsv1.2 -fsSL https://raw.githubusercontent.com/askysh/benchbar/main/install.sh | bash
```

Or download the DMG from the
[releases page](https://github.com/askysh/benchbar/releases): since 0.6.1
the app is signed with a Developer ID and notarized by Apple, so it opens
like any other download. The app runs the CLI inside it; for `benchbar`
in Terminal, add the CLI with Homebrew or the one line installer. Or
build from source: `git clone`
this repository and run `./benchbar install`; the app needs Xcode 26.

**Linux.** From 0.8 the same CLI runs on Linux (Ubuntu 24.04; `install`
stops on another system), with each bench under
`systemd --user`. Run the one line installer, open a new terminal and run
`benchbar install`. See
[Install](https://benchbar.akashmishra.com/install/#linux).

```bash
curl --proto '=https' --tlsv1.2 -fsSL https://raw.githubusercontent.com/askysh/benchbar/main/install.sh | bash
```

**Windows (a beta).** The benches run in WSL, `benchbar.exe` runs the
CLI from PowerShell, and BenchBar Tray shows the benches in the
notification area in place of the menu bar app. Install both with one
line in PowerShell. The tray's first run wizard then sets up WSL, the
Linux distro and the bench:

```powershell
irm https://raw.githubusercontent.com/askysh/benchbar/main/install.ps1 | iex
```

The Windows programs are not signed, and 0.9.0 has no signed or Store
route. On our Windows 11 test PC the line above showed no SmartScreen
warning, but Smart App Control blocks unsigned programs: when it is on,
the installer stops first and says what to do. The command line inside
WSL still works then. What that means in practice is in
[Smart App Control](https://benchbar.akashmishra.com/windows/#smart-app-control).
Every release has SHA256SUMS, and the Windows zips have build provenance
you can verify. To remove BenchBar again, run the installer
with `-Uninstall`. For a bug, use **Report a Bug** in the tray: it writes
a redacted zip and opens the bug form. See
[Windows](https://benchbar.akashmishra.com/windows/).

## Quick start

```bash
benchbar adopt ~/frappe-bench     # a bench you already have: shows the plan, then asks
benchbar install                  # or a new bench, site and service from scratch
source ~/.zshrc && benchup        # start it in the background and wait for the site
open http://macdev:8000           # log in as Administrator
```

Run either `adopt` or `install`, not both. `~/frappe-bench` is an
example: give `adopt` your bench's folder. `adopt` writes only the
service files and never runs `migrate`, `build` or `update`. `install`
asks for the bench folder (default `~/frappe-bench`), the site name
(default `macdev`) and the site's Administrator password, and keeps a
generated MariaDB root password in your Keychain; it asks for `sudo`
once, for the wkhtmltopdf package and the `/etc/hosts` line. `benchup`
ends with `bench is up:` and the site's address; with another site name,
open that one instead of `macdev`. After that you can close Terminal: `benchdown` stops the bench, `benchrestart`
restarts it after Python changes, `benchlogs` follows its log and
`benchwatch` rebuilds assets while you edit them.

The runner in the menu bar sleeps while the bench is stopped, runs while
it is up and stumbles when it crashes. Click it for the popover: start,
stop, restart, open the site or the logs, and a read only doctor. ⌘M
opens the BenchBar window, with a page per bench for its sites, apps and
health. The app never writes to a bench itself; every button runs
`benchbar ... --json` and reads the answer.

You can also skip Terminal. On a Mac with no bench, the BenchBar window
opens on a short wizard: it checks your Mac, creates a bench from a
profile (or finds the one you have), and shows each step as it runs.
macOS asks for your password in its own dialog for the two steps that
need it. A four step walkthrough of the app follows, and every page says
what it is for and what to do next.

## Features

The full list by platform, with the version of each feature, is on the [Features page](https://benchbar.akashmishra.com/features/). The main ones:

- **One command installs everything:** Homebrew formulae, a MariaDB root password in your Keychain, wkhtmltopdf, a bench and a site.
- **Runs in the background:** one launchd agent per bench, restarted after a crash, paused after three crashes in ten minutes.
- **Doctor and repair:** read only checks that name the fix, then only the flagged fixes, with a backup before each change.
- **A menu bar app:** a runner that shows the state, start and stop, logs, doctor, and a window for each bench's sites, apps and health.
- **A new bench without Terminal:** a first run wizard in the app checks the Mac, installs a bench from a profile and adopts the ones you have.
- **Linux and Windows:** the same CLI on Ubuntu 24.04 with `systemd --user`, and on Windows through WSL with `benchbar.exe` and a tray app (a beta).
- **Several benches side by side:** a v15 and a v16 bench, each with its own ports, sites and scheduler, on one MariaDB.
- **Apps from anywhere:** the app registry or any GitHub repository, private ones too, with a changelog before every update.
- **Made for teams:** team profiles, the `benchbar.toml` lockfile, and `benchbar pull` for a local copy of production.
- **Newer, and experiments:** Open as another user, Quick Switch and rooms on your Wi-Fi. Rooms and Quick Switch are Labs: off until you turn them on.
- **For coding agents:** `benchbar mcp` lets Claude Code, Cursor and other agents read and drive your benches. Every command has `--help`, and `--for-agent` makes it print JSON and ask nothing.


## Documentation

The manual lives at
[benchbar.akashmishra.com](https://benchbar.akashmishra.com). Start with
[Install](https://benchbar.akashmishra.com/install/) for the requirements,
Homebrew, every installer flag and the DMG download. Read
[The menu bar app](https://benchbar.akashmishra.com/app/) for the popover,
the BenchBar window and the keyboard shortcuts. Keep
[Doctor and repair](https://benchbar.akashmishra.com/guides/doctor-and-repair/)
at hand: it lists every check with what it looks at and how it is fixed.
[Teams](https://benchbar.akashmishra.com/guides/teams/) covers team
profiles, the lockfile and pulling a copy of production. Every command
has a reference page, and the JSON the app reads is a documented API.
For how the CLI, native apps, Go shim and MCP server fit together, read
[How BenchBar works](https://benchbar.akashmishra.com/concepts/architecture/).
The same pages are plain markdown in [docs/](docs/), so they read fine on
GitHub too, and `benchbar docs` opens them from the terminal.

## Troubleshooting

`benchbar doctor` names the fix for every problem it finds, and the
[Troubleshooting](https://benchbar.akashmishra.com/troubleshooting/) page
lists the common ones. If your Mac is slow after the install, read
[My Mac is slow after installing BenchBar](https://benchbar.akashmishra.com/faq/#my-mac-is-slow-after-installing-benchbar):
a bench that starts at login uses 1 to 1.5 GB of RAM, and
`benchbar autostart off` stops that.

## What's new and what is next

The latest release is 0.9.1.
[What's new](https://benchbar.akashmishra.com/whats-new/) says what changed
in each release and what to do when you update. The [ROADMAP](ROADMAP.md)
says what comes next, and the [CHANGELOG](CHANGELOG.md) is the full log.

## Contributing

Issues and pull requests are welcome: read [CONTRIBUTING.md](CONTRIBUTING.md) first.
For a bug, attach the zip from `benchbar report`; it has no secrets, paths or names. On Windows, use Report a Bug in the tray instead.

## Security

Report a vulnerability privately through [GitHub security advisories](https://github.com/askysh/benchbar/security/advisories/new); [SECURITY.md](SECURITY.md) says what counts.

## License

MIT, see [LICENSE](LICENSE). Frappe and ERPNext are trademarks of Frappe
Technologies; BenchBar is not affiliated with or endorsed by them.
