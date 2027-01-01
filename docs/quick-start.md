---
title: "Quick start"
description: "Register a bench you already have with benchbar adopt, or install a new bench and site with benchbar install, then start it."
---

Pick your system. Each block gives what you need, the install command
and the address of your site.

## Your system

**macOS.**

- You need macOS 14 or later on Apple Silicon, Homebrew, the Xcode
  Command Line Tools and about 5 GB of free disk. The wizard checks all
  of them.
- Install with `brew install askysh/tap/benchbar askysh/tap/benchbar-app`.
  Other ways are on the [Install](install.md) page.
- The default site is `macdev`. Open `http://macdev:8000`.

**Linux (Ubuntu 24.04 or 26.04).**

- You need an x86_64 or arm64 PC with systemd, a user that can run `sudo`
  (not root) and about 5 GB of free disk. Run
  `benchbar doctor --prerequisites` first: it checks what it can and
  changes nothing.
- Install with the one line installer, then open a new terminal. It
  installs the command line tool only. See
  [Install: Linux](install.md#linux).

  ```bash
  curl --proto '=https' --tlsv1.2 -fsSL https://raw.githubusercontent.com/askysh/benchbar/main/install.sh | bash
  ```

- On Ubuntu 26.04 add `--profile v16-lts` to `benchbar install`: its
  MariaDB is newer than the v15 profile accepts.
- The default site is `linuxdev.localhost`. Open
  `http://linuxdev.localhost:8000`. The helpers (`benchup`) are in
  `~/.bashrc`: run `source ~/.bashrc` once.

**Windows (beta, with WSL).**

- You need Windows 10 22H2 or Windows 11. The tray app sets up WSL and
  Ubuntu for you.
- Install with the one line in PowerShell. See
  [Install: Windows](install.md#windows) and
  [Windows](windows.md#first-run).
- The site is `linuxdev.localhost`, as on Linux. Open
  `http://linuxdev.localhost:8000` in a Windows browser.

The steps below use the macOS commands. On Linux and in WSL, use
`~/.bashrc` where they say `~/.zshrc`, and the site above in place of
`macdev`. If an install stops, see [First run problems](first-run-problems.md).

A few words first (the [Glossary](glossary.md) has the rest). A **bench** is the folder that holds a Frappe
installation: the apps in `apps/`, a Python environment in `env/` and
the sites in `sites/`. A **site** is one Frappe instance in that bench,
with its own database and its own address, such as `http://macdev:8000`.
benchbar runs each bench as a **launchd agent** on macOS, or a
`systemd --user` unit on Linux. Both keep a program running in the
background.

## Without Terminal

Open BenchBar. On a Mac with no bench, its window opens on a short
wizard that does the steps below for you:

![The first run wizard's Welcome page](images/wizard-welcome.png)

1. **Check Your Mac** lists what is missing, with a button for the
   Command Line Tools and the Homebrew command to copy.
2. **New Bench** asks for the folder, the profile (v15-lts, v16-lts or a
   team profile), the app bundle, the site name and the Administrator
   password, and **Review** shows the plan before anything changes.
3. **Install** shows each step as it runs. macOS asks for your password
   in its own dialog for the wkhtmltopdf package and the `/etc/hosts`
   line; BenchBar never sees it.
4. **Done** opens the site and offers a four step walkthrough of the app.

![The wizard's Review page, before anything changes](images/wizard-review.png)

With a bench you already have, choose **I Already Have a Bench**: Find
Benches finds it in a folder and sets up its service after showing the
plan, as `benchbar adopt` does. The rest of this page is the same in
Terminal.

## You already have a bench

The examples use `~/frappe-bench`; put your bench's folder in its place.

```bash
benchbar doctor --bench-dir ~/frappe-bench   # read only
benchbar adopt ~/frappe-bench                # shows its plan and asks
```

`doctor` prints `[OK]`, `[WARN]` or `[FAIL]` per check, and a `fix:`
line with the exact command under every WARN and FAIL. It changes
nothing.

`adopt` writes only the service files: `Procfile.lean` (the list of
processes the bench runs), the runner script, the launchd agent, the
shell helpers and the `/etc/hosts` line for the site, then remembers the
bench. It shows this plan and waits for your yes. It never runs
`migrate`, `build` or `update`, and never touches your apps, sites or
databases. The one exception: when the bench uses the same ports as
another bench benchbar knows, the plan says so and, after asking, writes
the next free port block into `sites/common_site_config.json` (with a
backup first). The `/etc/hosts` line needs your `sudo` password once.
See [install and adopt](reference/cli/install.md#adopt).

## You have no bench yet

```bash
benchbar install
```

`install` runs three phases with a live step list: system dependencies
(Python, Node, MariaDB and Redis from Homebrew), the bench and a site,
and the background service. It asks for:

- the bench folder, `~/frappe-bench` unless you change it (or pass
  `--bench-dir`);
- the site name, `macdev` unless you change it;
- the site's Administrator password (or reads `ADMIN_PASSWORD`). You log
  in with it later.

A fresh MariaDB gets a generated root password, kept in your Keychain
(the macOS password store); set `MARIADB_ROOT_PASSWORD` to choose your
own. When MariaDB already has a root password that the Keychain does
not know, `install` asks for it once and saves it.
It asks for `sudo` once, only when a step ahead needs it: the
wkhtmltopdf package and the `/etc/hosts` line. Started by the BenchBar
app (`BENCHBAR_SUDO=gui`), each of the two shows macOS's own password
dialog instead; cancel one and that step is skipped, with the command to
run it by hand, and the install goes on.

The first run downloads a lot and takes a while. Each step ends as
`done`, `unchanged` or `skipped`; a `failed` step stops the run, and
the full output is in `~/.local/state/benchbar/logs/` (`.benchbar/logs/`
in a git checkout of benchbar). Re-running `install` is safe: it skips
what is already done.

### If the install stops

Run `benchbar install` again: it picks up where it stopped. The cases
below need a word. The rest are on [First run problems](first-run-problems.md).

**It stopped at `bench init` with `No such file or directory: 'uv'`, or
every run says `Bench directory exists but is incomplete`.** See
[First run problems](first-run-problems.md#macos-bench-init-fails-with-no-such-file-or-directory-uv).
The same page covers the Linux stops: a false MariaDB warning, no systemd
user bus, and a failed step that exits with 0.

**`benchbar: command not found`.** Step 1 links `benchbar` into
`~/.local/bin`. A new terminal (or `source ~/.zshrc`) puts that folder on
PATH; until then run `~/.local/bin/benchbar install`.

**It was cut short while it created the site** (Ctrl+C, a closed window).
Run `benchbar install` again. It drops the half made database only when
it can prove that BenchBar made it just now and nobody uses it: BenchBar's
own record in its state folder names it, no site of this bench or of any
bench BenchBar knows names it, and it holds no users but Administrator
and Guest (or no tables at all). It asks you first (the default is No);
`--yes` answers for you. Then it moves the half made site folder to
`<bench>/archived/sites/<site>.incomplete.<time>` and creates the site
again; it needs the MariaDB root password (the Keychain has it) and asks
for the Administrator password again. When any of that fails (a marker an
older release wrote, a database another site names, a database with
users), it drops and moves nothing, names the database and prints the
commands for you to run once you have checked whose it is.

To pick the Frappe version or the apps, pass a profile and a bundle, for
example `benchbar install --profile v16-lts --bundle common`. The choices
are in [Configuration](reference/configuration.md).

## Start it

```bash
source ~/.zshrc
benchup
open http://macdev:8000
```

`source ~/.zshrc` loads the shell helpers such as `benchup` into this
Terminal (a new tab has them already). `benchup` starts the bench in the
background, waits for the site and ends with
`bench is up: http://macdev:8000`.

`macdev` is the default site name on macOS. On Linux and in WSL it is
`linuxdev.localhost`, so open `http://linuxdev.localhost:8000`. When you picked
another one, or adopted a bench, `benchbar status` shows the site's URL: use that.

In the browser, log in as `Administrator` with the password you gave
`install` (or your existing one), and walk through the setup wizard. You
can close Terminal; the bench keeps running until `benchdown`.

## What next

- Learn the daily helpers in [Benches and sites](guides/benches-and-sites.md).
- Open the [menu bar app](app.md) to start, stop and check the bench with
  a click.
- Add apps with [benchbar app](guides/apps.md).
- When something looks wrong, run `benchbar doctor`: see
  [Doctor and repair](guides/doctor-and-repair.md).
