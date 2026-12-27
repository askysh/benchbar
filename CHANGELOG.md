# Changelog

All notable changes to this project are documented here.

## Unreleased

### Docs

- The docs site has a front page with the downloads: a button for your own system (the DMG on a Mac, the zip on Windows, the one line installer on Linux), the other systems beside it, the version, the Homebrew line with a copy button and what happens after the download. The links name the files of the latest published release and follow each release. The Introduction moved to `/introduction/`; old links to `/#heading` still land on it.

## 0.9.1 - 2026-12-25

### Command line

- `benchbar doctor` has a new check, `low_ram_autostart`: a warning, never a failure, on a machine with 8 GB of RAM or less when the bench or Homebrew's MariaDB starts at login. It says how much RAM they use now, the fix is `benchbar autostart off`, and `doctor --ack low_ram_autostart` silences it. `repair` offers the fix as a question and never runs it under `--yes` (#307).
- `benchbar status --json` has a `memory` object: the resident bytes of the bench's processes, MariaDB and Redis right now (`bench_bytes`, `mariadb_bytes`, `redis_bytes`, `total_bytes`), from one `ps` (#308).
- A `--background` run that is refused at once because more than one bench is possible now says so: exit 1 and the refusal, not an `op_id` line that says `starting` and exit 0. Its operation record ends `failed` (#413).
- `benchbar op wait` waits a moment for the `done` line of a run that has just finished, so the run's output file has it when `op wait` returns (#413).
- The `done` line of `benchbar pull` has `log`, the path of the run's log, as the one of `repair` has (#413).
- `benchbar approvals` lists the approval requests that wait for you (`--json` too). `benchbar approve CODE` shows the tool, the arguments and the plan, asks y/N, and lets the agent apply that plan once. `benchbar reject CODE` refuses it. Both are a person's decision, as `lan-guard` is: they refuse `--for-agent`, `benchbar mcp`, `BENCHBAR_NONINTERACTIVE` and a run without a terminal, and `--yes` never skips the question of `approve` (#452).
- `benchbar lan-guard install` (and **Turn on network protection** in the app) works again on macOS. It wrote the pf anchor without a newline at the end of its last rule, so pf refused the file with a syntax error and the bench ports stayed open on the LAN. The anchor now ends in a newline, and pf checks the new file before it replaces the old one. An anchor that an earlier version wrote counts as outdated, so `benchbar lan-guard install` writes it again. When pf refuses the anchor, the error now shows pf's own message without the warnings that pfctl prints on every load (#453).
- On Linux, one `benchbar repair` is enough when a profile moves to a newer Node. The systemd unit and the shell helpers it wrote named a folder that did not exist until Node was installed, so the bench could start without Node until a second `repair`.
- `benchbar profile edit NAME` changes a team profile of your own without opening its file: base, description, site, scheduler, branches and apps, with a review first and your comments kept. `--as NEW` writes your own copy of a built in, imported or subscribed profile (#486).
- A team profile can name its own Node and Python (`node = "26"`, `python = "3.12"`), which replace the ones of its base on macOS and Linux. Such a file is `schema = 3`; a benchbar before 0.9.1 refuses it (#486).
- `benchbar profile refresh` gets newer Python, Node and MariaDB versions for the built in profiles without a new BenchBar, and never older ones. `benchbar doctor --fetch` says when there are any, and the fix of a formula that Homebrew disables names it first (#486).
- `benchbar profile show NAME --json` prints one profile with what its file sets and what its base gives, and `profile list --json` says whether a profile can be edited and why not (#486).
- The token of `benchbar install` and `benchbar repair` covers the Python and Node of the profile, so a plan made before the profile changed is refused (#486).

- `benchbar repair` installs the profile's Python with Homebrew when it is missing, as it did with uv on Linux, before it rebuilds the env. On Linux the systemd unit and the shell block name the Node that the same repair installed, so one repair is enough (#486).
- The shell block keeps the MariaDB of the default bench. Setting up or repairing another bench could point it at a MariaDB that no bench runs (#486).
- `benchbar repair` and `benchbar adopt` show their "Apply N change(s)?" question again. Since 0.9.0 it was asked but not shown, so the terminal seemed to wait for nothing and the next key cancelled the run. Error messages of the same run could be missing too (#492).
- After `benchbar repair` restarted a bench, it waits until the bench answers before it checks the site. A good repair no longer ends with "Site ping: ping returned 000" (#492).
- `benchbar doctor` no longer says that a healthy runner "hangs" when the check itself takes longer than a few seconds (#492).
- A `benchbar adopt` that you answer with no ends with "Cancelled", without a "Command failed" line (#492).

### Install

- `benchbar install` asks "Start this bench when you log in?" at a terminal. On a Mac or Linux machine with 8 GB of RAM or less the default is no, so a new bench no longer starts at every login and uses 1 to 1.5 GB of RAM you did not ask for. `--autostart on|off` chooses without a question, and `--yes` or `BENCHBAR_NONINTERACTIVE=1` use the RAM based default. The plan, the plan JSON (`autostart`, `autostart_source`, `ram_bytes`) and the new "Starts at login" box at the end say what starts at login (the bench, MariaDB), what it costs and how to change it (#306, #308).
- `v15-lts` uses Node 24 instead of Node 22, which Homebrew deprecated on 2026-10-30. A new bench gets it at once. An existing v15 bench keeps running on Node 22 until you run `benchbar repair`: it installs Node 24, puts yarn under it and rewrites the bench's service files, and leaves Node 22 on the machine. `v16-lts` already used Node 24.
- `benchbar install` checks for newer versions of the built in profiles before its plan, 5 seconds at most. Without a network it goes on with the ones it has (#486).
- On Linux, the install plan says "this computer has 8 GB of RAM", not "this Mac" (#492).

### Mac app

- After Break Lease, a pull's banner again has the Administrator line, and a rollback's banner has "The state before is kept as ..." and its snapshot and backup lists are read again. A change that has its own banner scope (Team Profiles) keeps it through Break Lease.
- A bench command that prints "plan token expired" or "plan changed since it was shown" no longer sends Run Bench Command back to Review Again: only the command line tool's own refusal does, and the command's output stays data.
- BenchBar asks you when an agent's apply needs your approval outside its client. A notification reads "An agent asks to run benchbar_app_add on main-v16-bench" and names the code. Its two buttons and a click open a window with the tool, the bench, the arguments, the whole plan and the time left, and there you choose Approve or Reject. Nothing is answered from the banner, and Return does not approve. A request that runs out, or that you answer in a terminal, ends its window with a short line. When notifications are off the window opens by itself. At rest the app starts no process for this: it watches the requests folder and reads `benchbar approvals --json` only while a request file is there (#452).
- The Sharing tab shows the **I give out the seats** switch and its caption once. They were shown four times, and the lines of a running room were also repeated (#454).
- Team Profiles can change a profile. **Edit…** in the menu of a profile you wrote opens a form for its base, Node, Python, site, description, branches and apps, then shows what changes and whose code an install would run, and Save writes exactly that. A built in, imported or subscribed profile has **Customize…**, which saves your changes as a new profile (#487).
- **Check for Profile Updates** in the Add Profile menu fetches corrections to the built in profiles without a new version of BenchBar, and shows them before you apply them (#487).

### Windows tray

- The tray asks you when an agent's apply needs your approval outside its client. A notification reads "An agent asks to run benchbar_app_add on main-v16-bench" and names the code. A click opens a window with the tool, the bench, who asked, the arguments, the whole plan and the time left, and there you choose Approve or Reject. Nothing is answered from the notification, and Enter does not approve. A request that runs out, or that you answer in a terminal, ends its window with a short line. When notifications are off the window opens by itself, and the tray menu has "Review N approval requests..." while any wait. The tray reads `benchbar approvals --json` every 10 seconds only while an MCP server of BenchBar runs on Windows or a request waits (#452).
- Team Profiles can edit a profile. **Edit...** changes the base, Node, Python, site, description, branches and apps of a profile you wrote, and **Customize...** saves your changes to a built in, imported or subscribed profile as a new one. You review the plan before Save writes it, and no bench changes (#488).
- **Add Profile > Check for Profile Updates** looks for newer versions in the built in profiles without a new BenchBar release, shows what differs and stores it when you confirm (#488).

### benchbar.exe

- `benchbar.exe` is built with Go 1.27.5, which fixes four security problems in Go's standard library (GO-2026-7038, GO-2026-7049, GO-2026-7051 and GO-2026-7052) that the 0.9.0 build could reach.

### Agents and MCP

- An apply tool no longer depends on the client's own approval when the client cannot ask you. A client without MCP elicitation, or one that cancels the question at once, now gets an approval request: the call tells the agent a six character code, and the apply runs only after you approve that request in BenchBar. The call waits up to 45 seconds (`BENCHBAR_MCP_APPROVAL_WAIT`) for your answer. If you have not answered, the agent calls the tool again later and the same request is found. A request is open for 10 minutes (`BENCHBAR_MCP_APPROVAL_TTL`) and is used once. `BENCHBAR_MCP_APPROVAL=client` in the server's environment keeps the behaviour of 0.9.0 (#452).
- An apply tool no longer says that the person did not approve when the client cancelled the approval request itself. Only a decline is reported as the person's answer. A cancel within a second is reported as a client that could not show the question, with the next steps. Set `BENCHBAR_MCP_ELICIT=off` in the server's environment for a client that declares elicitation but cannot show it (#452).

### New defaults

- A new install on a machine with 8 GB of RAM or less has autostart off. Larger machines keep it on, and an existing bench keeps its setting. MariaDB still starts at login from Homebrew on every machine; `brew services stop mariadb@10.11` stops it (#306).

### Docs

- A new FAQ entry, "My Mac is slow after installing BenchBar", covers autostart, MariaDB at login, memory pressure and a short `trustd` spike after a large install. The README links to it (#308).

### For contributors

- A pull request that changes only `config/release-profiles.tsv` may target `main`, like a docs only one: it reaches users without a release. CI still tests it like code (#486).

## 0.9.0 - 2026-11-30

### Command line

- `benchbar install` now installs the bench CLI (`frappe-bench` 5.31.1) and yarn (1.22.22) at exact versions instead of the newest. A new frappe-bench release can no longer break every new install at once. `repair` and `doctor` name the same versions in their fix commands. A bench CLI or yarn that is already installed is left alone (#133).
- `benchbar self-update` no longer pipes an unchecked install.sh into bash. It downloads install.sh of the release it installs, compares its sha256 with the release's `SHA256SUMS`, and only then runs it. A release whose sums do not list `install.sh` is refused. On a Mac it then checks the CLI out at the release's tag, because install.sh pins only the app, so the CLI and the app are the same version. `BENCHBAR_API` and `BENCHBAR_INSTALLER_URL` are read only by the tests, and the installer it runs does not inherit `BENCHBAR_API` or `BENCHBAR_REPO` from your shell (#134).
- `benchbar path` (what `benchcd` runs) takes about 30 ms instead of 400 ms: it finds the bench folder and does no work for the site, the ports or the templates.
- `benchbar commands --json` takes about 0.15 s instead of 1 s (it started about 1000 subshells). The output is the same, byte for byte.
- `path`, `commands`, `where`, `list`, `status`, `--version` and `--help` load only the libraries they use, so every start of these (the app polls `status` for each bench) costs about 20 ms less. `BENCHBAR_LOAD_ALL=1` loads everything again.
- The log of a run takes its time stamps from one `date` and the shell's clock, not a process per line. A template renders in about 60 percent of the time (a line without a `__KEY__` is not searched for keys). On a color terminal of the xterm family the colors are fixed codes, so no `tput` starts (a terminal with no colors, such as xterm-mono or vt100, still asks `tput` and gets none).
- Every command starts faster on a Mac with the system's bash 3.2: `benchbar path` by about a quarter, `benchbar status --json` by about a tenth. The commands table is no longer searched line by line for the command's own entry, and it is read without the search for its end (#137).
- `benchbar commands --json` takes under 0.1 s instead of 0.3 s, and every other command starts about 25 ms faster (#137).
- `benchbar up` and `benchbar restart` start faster (about a quarter of their time in the test setup): they work out only the Procfile and the listen files they compare, not the runner, the agent and the shell helpers as well (#137).
- A bench command that benchbar runs for you (`migrate`, `build`, `get-app`, a backup, a restore step) is noticed within 20 ms of its end. Before, benchbar looked once a second, so every such step took up to a second longer than the command itself.
- Commands that do not read the service files (`down`, `site list`, `app list`, `pull`, `app add` and most others) no longer render them at start: about 0.2 s less per call. `doctor`, `repair`, `service` and `up` render them when they first check or write one, as before.
- A template renders in about a quarter of the time (the 288 lines of the runner: 25 ms instead of 94 ms). The output is the same, byte for byte, so no installed runner or agent is reported as outdated.
- A command started by a program that ignores SIGPIPE (a CI runner, some apps and editors) no longer prints `printf: write error: Broken pipe` now and then, and `install` with a team profile no longer fails there at "Bench and site" for that reason (#138).
- `doctor` stopped with Ctrl+C or a signal no longer leaves a `benchbar-facts.*` folder in the temp folder now and then: a job that was still writing as it stopped no longer stops the removal (#138).
- Stopping `benchbar doctor` at the moment it starts a background check now waits for that check too, so it is not left running (#138).
- `benchbar ports apply` and `benchbar ports setup` no longer say "The port plan changed" for a plan that did not change, when the computer's clock stepped back between the preview and the apply (a time sync, or WSL after the computer slept). A step that ran across such a step shows `0s`, not a negative time, in the step lines and in the JSON stream, and `benchbar run` (`elapsed_s`) and `benchbar wait` (`waited_s`, "not ready after") never report one (#138).
- `doctor` no longer ignores a stop (Ctrl+C, TERM) that arrives at the moment it starts one of its background checks; it used to run on to the end now and then (#138).
- On the bash of macOS (3.2), a command in a terminal no longer stops now and then with `printf: write error: Interrupted system call` when a background task ends while it prints a line (#138).
- macOS: `status --json` and `list --json` print their document again. On a Mac they stopped with "FL_HOSTS_FILE: unbound variable" and printed nothing, or half a document, so the app had no state to show (#139).
- `benchbar down`, `restart`, `up` and the runner's start up cleanup now find the bench's serve, worker and schedule processes under Homebrew Python on a Mac and under uv Python on Linux. Their command line shows no bench path there, so the old match never found them: an orphaned worker or scheduler survived a stop, and the next start ran a second one. They are found by their command line and stopped only when their working folder is the bench; your own `bench migrate` or `bench console` and other benches are never touched.
- `repair` and `benchup` no longer treat a LaunchAgent of your own as an old BenchBar agent because its name or script says "frappe" or it runs honcho for another project. Only an agent that starts this bench's own honcho, runner, socketio, serve, worker or schedule is moved aside. When `benchup` stops on one, the message no longer blames the BenchBar rename unless it is a frappe-mac agent.
- The settings that only the tests use (`FL_KILL_CMD`, `FL_CONFIG_DIR`, `FL_TEMPLATE_DIR`, `FL_OSASCRIPT`, `FL_NOW`, `FL_LOCAL_PROBES`, `FL_EFFECTIVE_UID`, `FL_LOCK_GRACE_SECS`) are ignored unless `FL_TESTING=1` is set, so a variable in your environment cannot change what benchbar stops, renders or runs.
- The runner is template v8: `doctor` shows an existing bench's runner as outdated until `benchbar repair` writes the new one.
- A running bench no longer lets `bench.log`, `worker.log` and `worker.error.log` grow without end: its runner cuts a log over 20 MB to its last 2000 lines, in place. Run `benchbar repair` once to give an existing bench the new runner (#143).
- `benchbar app list --json` reads each app's branch, remote, local changes and commit once and reads the apps side by side, instead of about 30 `git` calls per app (13 s for 36 apps before, about 1000 git processes). The author search for the focus apps looks only at the last `FL_FOCUS_DAYS` days. The output is unchanged.
- `benchbar app list --json` also reads the policy branch, version, `required_apps` and sites of all apps in one pass instead of one `awk`, `tr` and `grep` per app (about 125 `awk`, 48 `tr` and 39 `grep` fewer for 36 apps), and starts no subshell per app for them.
- `benchbar profile check` asks the repos side by side (8 at a time, a repo shared by two apps once), refilling a free slot the moment any repo answers (one hanging repo no longer holds up the rest), with a 5 second connect limit, and keeps a yes for 5 minutes (a 0600 file without any user name or token of the URL), so `check` and `install --profile` straight after it do not ask the same repo twice. `install` still asks the network again before it plans or changes anything: a branch deleted in between stops it before the plan with `Branch/tag ... not found`. A timed out `git` is now stopped together with the `ssh` it started and no longer stays running, and INT or TERM to `benchbar` while the checks run stops them too. The checks that read a remote (`app add` preflight, the plan, the version policy, the lock) share one helper.
- `benchbar doctor` is much faster: on a bench with 41 apps `doctor --json` went from about 10 s to about 3 s on a quiet M4 (issue #147). It reads what its checks share once (one `lsof` for every port, one `brew info` for the three formulae and the install receipts of Homebrew's Cellar for what is installed, one `launchctl print`, one `git config` and one `git for-each-ref` per app), starts the slow checks (`bench version`, `brew info`, Python and Node probes, the site ping, the prerequisites of `--json`) side by side, runs the quick checks while they work, asks git about the apps several at a time, and does its text work in bash instead of starting `awk`, `sed`, `grep` and `tr` for it. The checks, their order and their messages are the same. `FL_DOCTOR_JOBS=1` runs everything one after the other.
- Stopping a doctor run (Ctrl-C or a TERM) now stops the checks it started, with the `brew`, `git` and `ruby` processes under them, and removes its temporary folder. Before, they ran on and the folder stayed.
- A state folder that cannot be written (owned by root, read only, or a file where a folder belongs) now stops the run and names the path. Before, the first write of a setting waited for ever without a word.
- A command that fails inside benchbar now ends with `[FAIL] Command failed (exit N): COMMAND (file in function)`, where before only bash's own text or nothing was shown.
- The run lock waits up to 8 seconds for another run (the app and a terminal starting together) and says what it waits for. It compares the owner's start time as well as its pid, so a lock left by a crash is reclaimed even when another process now has that pid. A state folder that is a file gets its own message.
- Ctrl-C and timeouts give `brew`, `bench init`, `yarn` and `pip` up to 10 seconds to stop before they are killed (it was 1 second), and the temporary logs of a long command are removed when a signal ends the run.
- JSON the CLI prints is always valid UTF-8 and keeps its line breaks. A stray byte in a log line, or a message cut in the middle of a character, no longer makes `logs --json`, a `done` line or `status --json` impossible to decode: the byte becomes U+FFFD and long messages are cut at a character boundary. Newlines, tabs and carriage returns in a message are kept (`\n`, `\t`, `\r`) instead of being deleted, so a git error keeps its lines (#150).
- `doctor --json` has `"site": null` for a folder `benchbar` does not know, as `status --json` does, and no longer names the default site's guess. `benchbar list` shows a bench path that holds a `|` in one column. A bench path directly under `/` is no longer written with two slashes, and `benchbar` no longer looks for a `frappe-bench` folder next to its own checkout (#150).
- The shell helpers (`benchup` and the others) follow your login shell. fish gets them as fish functions in `~/.config/fish/conf.d/benchbar.fish`, where before they went into a `~/.zshrc` that fish never reads. bash on a Mac gets them in the file a login shell reads (`~/.bash_profile`, or `~/.bashrc` when that file loads it). nushell, xonsh, elvish, tcsh and PowerShell get no file, and doctor says to use `benchbar up` and the other long forms. After the update, `benchbar repair` writes the block for your shell; an older block in another file stays.
- A helper file that is read only is no longer replaced: `repair` stops and names the `chmod`. A helper file that is a loop of symlinks is refused, where before the run hung.
- `benchbar --version` says when the CLI inside BenchBar.app answered for Homebrew's or the installer's `benchbar`, and both it and `benchbar where` say when that copy is newer than the app's CLI, with how to update the app. The first line of `--version` is unchanged.
- One version compare for the whole CLI: an app that asks for `frappe >=16.0.0-dev` is no longer refused on a bench that has `16.0.0-dev`.
- `benchbar app add`, `app update` and `lock apply` keep your own SSH setup
  (`core.sshCommand`, `GIT_SSH_COMMAND`) and no longer report a readable repo as
  unreadable (#152).
- Every fetch of `app update` and `lock apply` has a deadline and ends with
  "timed out after Ns" instead of hanging (#152).
- `app add` reads the branch again right before `bench get-app` and clones nothing
  when it moved since the plan. A pinned commit gets its own Python and node
  requirements, also in `lock apply` on a fresh bench (#152).
- `app add` refuses an app that needs another Frappe than the bench has, and the
  branch check matches the exact branch name (#152).
- `app update` says when upstream deleted or renamed the branch and how to switch (#152).
- A team profile's `frappe_branch` moves erpnext with it; `erpnext_branch` sets it
  on its own. `config/apps.tsv` names real branches: builder works again, and crm,
  helpdesk and lms follow `version-15` and `version-16` (#152).
- `app install` and `app add --site` back the site up before `install-app`, as `app update` does; `--skip-backup` leaves the backup out. A backup that fails stops the install (#153).
- When a step that changes something fails after it started (a clone that is not built, an `install-app`, a `migrate`, a fast forward), `changed[]` of the `done` line names it with a detail that begins with `partial:` (#153).
- `profile import`, `profile subscribe`, `profile update`, `install --profile` and `lock apply` print `install will run code from these repos` with the host and owner of each repo, and a second line for the owners that nothing in the bench uses yet. An update that adds or changes a `repo` line says so. `profile import --plan --json` has `runs_code_from` and `new_owners` (#153).
- `lock apply` marks each repo that is not in the bench yet (`NEW REPO`) in its plan (#153).
- A password in an `ssh://` (or any non https) remote is left out of `profile create` and `lock write`, with a warning (#153).
- A profile or lock from someone else (`profile import`, a subscription, a lock inside an app repo) must name `https://`, `ssh://` or `user@host:path` repos; your own profile and lock also take local paths, `file://`, `http://` and `git://`, and `profile create` and `lock write` warn that teammates cannot clone those. A `transport::address` repo such as `ext::` is refused everywhere, and benchbar's git and `bench get-app` calls turn the `ext::` transport off (#153).
- A profile or lock with a UTF-8 byte order mark now reads. An empty `repo` or `branch`, and a `|` in one, is refused with a message (#153).
- A `commit` in a lock must be 12 to 40 hex characters, not a 7 character prefix (#153).
- A dry run no longer leaves a `benchbar-siteapps.*` file in the temp folder, and a site name with a dot no longer matches another site in the app cache (#153).
- The config tables are read with a separator that keeps an empty cell, and `.gitattributes` pins `*.tsv` and `*.toml` to LF (#153).
- The approval token of `app add` and `lock apply` now covers the current commit of the apps already in the bench. A plan that was approved before someone moved an app's checkout is refused as changed, and nothing runs (#153).
- A launchd agent whose runner file is gone (a bench folder emptied or deleted while its agent stayed loaded) is now a failure in `benchbar doctor`, and `benchbar repair` boots it out and moves its plist aside. Before, it only warned while launchd restarted it every 20 seconds. Your own agents, and a `com.benchbar` label that runs a script benchbar did not write, are never touched.
- `benchbar report` and `benchbar logs --json` now mask Cookie and Set-Cookie headers, `--password VALUE`, `-pVALUE` on a mysql or mariadb line, `curl -u` and `--user` credentials, `curl -b` and `--cookie` values, headers whose name ends in `-Token` or `-Key` (such as `X-Frappe-CSRF-Token`), and keys named pass, credential, session or ending in `_pwd`. REDACTIONS.txt says that log tails can hold names or phone numbers from a database error, so read them before you attach the zip.
- Plan tokens of `site add`, `site restore`, `app add`, `ports apply` and `service --apply` are keyed with a secret that stays on your Mac and expire after about an hour (60 to 70 minutes; the MCP apply tools say so). The first plan creates the plan key, so a dry run writes that one small file. A `plan-key` that is empty or readable by others is replaced with a new key. An old token is refused with "The plan token expired", a plan that changed with the old message. A `--before-migrate` script is checked again right before it runs.
- `benchbar site add assets` and `apps.txt` are refused as site names (they are bench's own entries in `sites/`). A backup path with a comma is read whole. A port block written on one line in `common_site_config.json` is seen. A root owned listener on a bench port is seen on a Mac. A process named like `mariadbd` is no longer found in `vim mariadbd.cnf`.
- `benchbar uninstall-service --all` now offers to remove benchbar's block from `/etc/hosts` when you run it in a terminal (sudo, with a backup). With `--yes` or without a terminal it prints the command and never edits the file.
- On an Intel Mac, Homebrew's folders are looked up in `/usr/local` when `brew` is not on `PATH`, not only in `/opt/homebrew`, and the Intel warning in `install` says what that means.
- The one line installer skips the app, with a warning, on macOS 13 and older, where it would not open, and installs the CLI. A fish user gets the `fish_add_path` line to run, and a bash user on a Mac the line for `~/.bash_profile`.
- `benchbar self-update --check` takes no run lock and writes no run log: a check no longer waits behind a running `up` or `repair`, holds one up for the length of its request to GitHub, or leaves a log file per call. The update itself still takes both.
- On a Mac, `benchbar` honors `BENCHBAR_SUDO=gui` and `BENCHBAR_NONINTERACTIVE=0` for the commands only a person runs (`site open-as on`, `open --as --print-url`, `lan-guard`, `share`) only when `BENCHBAR_APP_PID`, the process id the BenchBar app sets, is a running parent of the command whose name (the path `ps` prints) is inside a `BenchBar.app`. It is a name check on the parent chain: it stops a shell that only sets the variables, and the message says which part did not hold; it does not stop a process that fakes a parent named like the app (#161).
- `labs on` is refused without a terminal unless the app passes `BENCHBAR_NONINTERACTIVE=0` (checked the same way on a Mac), as the other person only commands are. A plain `benchbar labs on NAME --yes` from an agent's shell now exits 2. The Mac app and the Windows tray are not affected.
- On Linux and WSL the Windows tray's process is not visible from inside WSL, so those two variables are taken as they are there. AGENTS.md, the agents guide and the app page say plainly that the guard is a safety rail, not a boundary: a process that runs inside the app, or any process on Linux and WSL, is not stopped.
- `benchbar repair` and `benchbar install` print a plan token with `--dry-run --json`, and `--apply TOKEN --yes` runs exactly that plan. When the plan changed since (another terminal, a new problem, a different input), or the token is older than an hour, the run stops before any step, dialog or backup and changes nothing. A run without a token is as before (#164).
- `benchbar install`, `adopt`, `repair`, `pull`, `site add` and `site drop`
  take `--secrets-stdin`: a program with no terminal (the Windows tray, an
  agent) can send the Administrator, MariaDB root and sudo passwords as
  `KEY=VALUE` lines on standard input instead of in the environment, where
  `/proc/PID/environ` shows them for the whole run. They are held in shell
  variables that are never exported, so no benchbar process, phase script or
  install child has them in its environment, also with `--background`. The
  MariaDB client now gets the root password in an option file that is a pipe
  instead of `MYSQL_PWD`. `site restore`, `site move`, `bench remove`,
  `db orphans` and `share setup` do not take the flag yet. The environment
  variables keep working (#167).
- `labs list --json`, `labs status --json`, `ports check --json` and `ports plan --json` now print `cli_version`, like every other document (#173).
- The `benchbar` Homebrew formula installs on Linux (Linuxbrew) too: `brew install askysh/tap/benchbar`. It adds `git` and `curl` there, uses the same state folder as the one line installer, and `benchbar self-update` upgrades it with brew. The app cask stays macOS only (#176).
- Every `lan-guard` subcommand now stops before it asks for anything on a platform that has no guard, and `lan-guard allow-node` says it is macOS only on Linux.
- A Lab that the platform does not list stays off even when `BENCHBAR_LABS` names it. Before, `BENCHBAR_LABS=lan-rooms benchbar lan-guard install` passed the gate on Linux. The refusal now says the lab is not available on that platform.
- `benchbar pull ... --dry-run --json` prints a `token` on its plan line, and `benchbar pull ... --apply TOKEN --yes` runs exactly that plan. The run makes the plan again after its checks and stops with "The plan changed since it was shown; nothing was changed" (exit 1) when it is not the same, for example after a newer backup appeared on the server. Without `--apply` a person at a terminal is asked as before (#177).
- `benchbar status --json` has a `ready` object: whether the bench can serve, with each part (service loaded, processes, site ping 2xx or 3xx, socketio, Redis, a worker, and whether a Python file under `apps/` changed after the bench started). `status --json --deep` asks the worker and code parts too (#179).
- `benchbar wait` blocks until the bench is ready, or until one part is (`--for PART`), and exits 1 with what is missing and the fix when it is not ready in time (`--timeout SECS`). `up` and `restart` use the same site check (#179).
- Every command that changes things has an `op_id` (`op-20261119-101500-4242`) in its `plan`, `step`, `progress` and `done` lines and in the document of `--json`, and keeps a record of itself that `benchbar op status [OP_ID]`, `benchbar op list` and `benchbar op wait OP_ID [--timeout SECS]` read: the step it is on, its last progress line, its exit. A run that was killed without a `done` line is shown as `interrupted`. The newest 100 records are kept (#180).
- `--background` on `install`, `repair`, `pull`, `app add`, `app update`, `site add`, `site backup` and `site restore` starts the run detached and prints its op_id at once. It needs `--yes` and the inputs in the environment, because nothing can be asked of a run nobody watches; `op status --json` carries the run's `done` line as `result` when it ends (#180).
- `benchbar op list` and `benchbar op status` put the newest run first even when two runs start in the same second or the computer's clock steps back between them. Before, the newest run (and so the app's list of running operations) could be shown below an older one (#180).
- `benchbar run -- COMMAND` runs `migrate`, `clear-cache`, `clear-website-cache`, `build`, `run-tests`, `doctor`, `list-apps` or `version` in the right bench and site, with the bench's own environment, under a deadline (`--timeout`), with its output in the run log. A command that changes things shows a plan and a token first (`--dry-run --json`, then `--apply TOKEN --yes`); `migrate` takes a backup of the site first. Anything else, such as `update`, `console` or `execute`, is refused with exit 64 and the list (#181).
- `benchbar site snapshot NAME [--label TEXT]` saves the state of a site before a risky change: the database, the public and private files and `site_config.json`, with the apps of the bench and their commits, in `sites/NAME/snapshots/`, where frappe's backup pruning never reaches. It changes nothing in the site (#182).
- `benchbar site snapshots NAME` lists the snapshots, newest first, with their size and whether the bench's apps still match, and says which are beyond the newest 10 (`SNAPSHOT_KEEP` in the bench's state file, or `--keep N`). Nothing is removed on its own (#182).
- `benchbar site rollback NAME --to SNAPSHOT` puts a snapshot back with the plan, token and checks of `site restore`. It first takes a snapshot of the current state (`before rollback`), so a rollback can be undone with `--to latest`, and runs migrate only when the apps differ from the snapshot's. The default site is refused for an agent and for a run with no terminal, a snapshot that lacks a part is refused, and the undo point moves only when a rollback finished (#182).
- `benchbar site snapshot drop NAME SNAPSHOT` and `site snapshot drop NAME --prune` remove snapshots. They ask first, are refused for an agent, and `--prune` keeps the `before rollback` snapshot of the last rollback, and dropping it by name needs `--force-undo-point` (#182).
- A snapshot and a rollback check the free space first and stop with a message when the set would not fit; `site snapshots` shows what the snapshots hold and what is free. The plans of `site drop` and `bench remove` say how many snapshots move into the archive with the site (#182).
- `--background` also works on `site snapshot` and `site rollback` (#182).
- `benchbar bench forget PATH` takes a bench out of benchbar (its service files go aside, backed up first; the folder, sites and databases stay) and `benchbar bench remove PATH` also backs up each site, drops its database and moves the folder to `.benchbar-trash` next to it. Both show a plan and a token first (`--dry-run --json`, then `--apply TOKEN --yes`); `remove` is for a person at a terminal (#183).
- `benchbar install --scratch [--ttl DAYS]` and `benchbar bench scratch PATH` mark a bench scratch with an expiry, and `benchbar bench gc` lists the scratch benches that expired and removes them with the same plan and token (never the default bench) (#183).
- `benchbar site hosts --prune` removes the `/etc/hosts` lines of sites no bench has (one backup, one `sudo`), and `benchbar db orphans` lists databases that no site refers to. It never drops one (#183).
- `benchbar uninstall-service` keeps the shell helper block while another bench still has a service; the last one removes it (#183).
- `benchbar site move NAME --to-bench PATH` moves a site to another registered bench on the same machine, under the same name: a backup with files, the restore there, migrate (not with `--no-migrate`), a check that it lists the same apps there, then the drop here (a second backup first; the backups stay in `archived/sites`). The bench the site is in must be stopped first (`benchbar down`), or writes made after the backup would be lost. It shows a plan and a token first (`--dry-run --json`, then `--apply TOKEN --yes`) and cannot be applied for the default site of either bench, a name that exists in the other bench, an app the other bench lacks, the same bench, a bench benchbar does not know or a lease someone else holds. A failed step before the drop leaves the site where it was and says what to clean up (#183).
- `bench scratch` started from the app or the tray records the mark as made by a person, not an agent, so `bench gc` names who marked the bench correctly (#183).
- `benchbar lease take` no longer loses a lease, or ends with "Another lease command is busy" for every later take, when several runs meet a lock left by a run that died (#184).
- `benchbar lease take (--bench PATH | --site NAME) [--for MINUTES] [--note TEXT]` holds a bench or a site for a while (30 minutes by default, at most 480) and returns a lease id. While it stands, `restart`, `down`, `repair`, `service`, `app add`, `app update`, `site add`, `site drop`, `site restore`, `pull` and the other commands that change what it covers refuse and say who holds it and until when. Pass the id (`--lease ID`) to go ahead. `lease renew`, `lease release` and `lease list` finish the set. A person at a terminal can pass `--break-lease`; an agent never can. Reads, `--dry-run` and `up` are never refused. `benchbar status --json` has a `leases` array (#184).
- `benchbar history [--bench PATH] [--since TIME] [--limit N] [--json]` lists every run on this machine that changed things, newest first: its `op_id`, the command line (secrets as `***`), who started it (`terminal`, `app`, `tray`, `mcp`, `agent` or `script`), the bench and site, the times, the exit, what it changed and its log. The first line of every run's log says the same. The history is `history.jsonl` in the state folder (1 MB, three older files kept), so it reaches back further than the newest 100 operation records (#185).
- `BENCHBAR_CALLER` says who started a run. The Mac app, the tray and `benchbar mcp` set it, `--for-agent` says `agent`, and without it a terminal on stdin is `terminal` and anything else `script`. It is a label, not a proof.
- `app install` and `app update` print a plan token with `--dry-run --json` and run exactly that plan with `--apply TOKEN --yes`, as `app add` does. `lock apply` and `profile remove` got the same plan token.
- `benchbar status --json` has `autostart`, whether the bench may come back after a login (the read side of `benchbar autostart on|off`) (#186).
- `benchbar service --apply TOKEN --yes` takes `--with-schedule` or `--without-schedule`, the choice the plan was made with. A plan made with one could not be applied before. A refused token stores nothing (#186).
- `benchbar site drop` has a plan token: `--dry-run --json` prints it and `--apply TOKEN --yes` runs exactly that plan, refused when the sites, the default site, the hosts line or the site's database name changed since. The plan names the `database` (#186).
- `benchbar site restore --neutralise` switches the restored site's outbound integrations off and clears its stored secrets after the restore and before migrate: the list `benchbar pull` runs, with the Administrator login kept. The plan shows it as a step and its token covers it. Without the flag, the plan of a set that is not one of this bench's own backups carries a warning. A restore from one of the bench's own backups is unchanged.
- `benchbar stats --json` reports the CPU, memory and process count of a running bench's own processes, and the speed figure the Mac app's runner uses, so the Windows tray and coding agents can show them (#187). The MCP server has `benchbar_stats`. `status` is unchanged.
- New doctor check `toolchain_uv`: frappe-bench 5.31 and later need `uv` to make the bench env and to install apps, also when `bench` itself came from pipx. `benchbar repair` installs it with Homebrew (`uv_install`) before it rebuilds an env; on Linux the fix line names the system dependencies script.
- `benchbar repair` no longer moves the bench env aside when the rebuild cannot run: without `uv`, or without the `bench` command, it stops first and the env stays. `benchbar app add` and `benchbar app update` stop before their first step when `uv` is missing, and name the fix.
- `benchbar notices` lists the notices an update left, `--dismiss ID` or `--all` hides them, `--json` prints them. `status --json` carries them as `notices[]` (`id`, `title`, `text`, `switch_back`, `doc`, `since`) until they are dismissed.
- `benchbar site snapshots` names a folder a cut short snapshot left behind (`.incomplete-ID`) with its size and the command that moves its backup files back. It also says how many snapshots beyond the limit are held back as undo points, and their size, and so does the prune plan (#287).
- After a retried rollback, the undo line names the snapshot from before the first attempt, not the half restored site (#287).
- The token of `ports plan`, `ports setup` and `ports apply` is made from the plan itself (the benches, their modes, the port blocks and the service actions), not from the text of its preview. A preview that only reads differently, for example a step time in a new form, no longer makes `ports apply` say that the plan changed (#361).
- `benchbar --help` now prints each command with the short summary from the commands table, in lines of at most 100 characters, and no longer lists a command's flags under it: `benchbar COMMAND --help` has them. Some summaries read differently from before, and every command the table names (the `op`, `lease`, `labs`, `share` and `lan-guard` subcommands that the old text only mentioned) has a line of its own (#371).
- `benchbar labs` says in the global help that it lists the experiments and whether each is on (the summary of the `labs` command, also in `benchbar commands --json`).
- `benchbar COMMAND --help` is wrapped at 100 characters, and shows the whole text of a command: its summary and what the summary leaves out (#371).
- `benchbar commands --json` lists a few more flags (`--json` of `install`, `adopt`, `status`, `report`, `ports plan` and `ports check`, `--dry-run` of `ports setup` and `self-update`), and the help of some flags says more (`doctor --prerequisites` and `--fetch`, `install --frappe-commit`, `uninstall-service --all`, `logs --process`). The `summary` of a command stays one text.
- `benchbar` stops with a message that says where it looked, instead of going on with no commands, when it cannot read its table of commands (#371).
- An agent (or any run with no terminal, `--for-agent`, `BENCHBAR_NONINTERACTIVE=1`) on a machine with more than one bench can now be refused by `benchbar app focus NAME`, `benchbar doctor --ack ID` and `benchbar doctor --unack ID` when it names no bench: they write benchbar's state for a bench, and now stop with "More than one bench is possible and none was chosen" like the other commands that change things. Pass `--bench-dir PATH` (or set `BENCH_DIR`). A person gets one line that says which bench was picked, and the write goes on. Plain `doctor`, `doctor --json`, `app focus` with no name and `--list` are not affected (#371).
- When an agent (or any run with no terminal, `--for-agent`, `BENCHBAR_NONINTERACTIVE=1`) is refused because more than one bench is possible and none was chosen, the line it is told to run now keeps the whole command that was typed, for every command that changes things: `benchbar app unfocus frappe` is told `benchbar app unfocus frappe --bench-dir PATH`, not `benchbar app unfocus --bench-dir PATH`. Names, paths and the flags the command knows are quoted for the shell; a flag that could carry a secret and its value, a word after `--`, a flag the command does not know and a URL with a password in it are left out and shown as `...` (#401).
- In `site snapshot --json` and `site snapshots --json`, `rollback_of` of a snapshot that no rollback made and `label` of a snapshot without a label are null, where they were the word "null"; `site snapshots` no longer shows the word as a label (#440).
- The header box of `site rollback` says rollback, not restore. The help says that a file the site gained after the snapshot stays: a rollback puts back the snapshot's files and deletes no file (#440).
- `benchbar self-update --check` on a release candidate says it is one, newer than the latest release, and that its release is offered once it is out, where it said "BenchBar is up to date (0.8.3)" (#440).
- `site backup`, `site restore`, `site drop`, `pull --replace` and `app update` no longer delete the site's backups older than 23 hours. bench's backup did that silently; benchbar now keeps those files and puts them back. Nothing in a site's backup folder is pruned. On the same volume the kept files are hard links (no space); when the state folder is on another volume each run copies the whole backup folder and stops before bench starts when the free space does not cover it.
- A run that is cut short between keeping and putting back (Ctrl-C, TERM) puts the files back as it exits. A run that is killed outright, or a file that could not go back, leaves the copy in the state folder, which is then never pruned: the next backup puts it back (`changed[]` says so), `doctor` warns (`kept_backups`) until then, and `repair` puts the files back.
- `site restore` and `pull` read a backup set before they change anything: a dump that is empty or cut short, or a file archive tar cannot read, stops the command with the file named. `site backups` marks a set with an empty part `(incomplete)` and has `"complete"` in JSON.
- benchbar's own state folder keeps to a limit: the newest 100 run logs, 50 backup folders and 14 update checks, and old `state.env.*` temp files go. The run's `changed[]` says what was removed.
- `benchup` keeps the logs of the last three starts as `bench.previous.1.log` to `.3.log`, so the evidence of a crash survives a quick second start.

### Install

- A first install on a Mac without `uv` no longer fails at `bench init`. Step 1 installs `uv` with Homebrew (a `uv` you already have is used as it is), and step 2 stops before it installs anything when `uv` is still missing, with the fix. frappe-bench needs `uv` for `bench init` even when bench itself came from pipx (#112).
- A rerun after a failed `bench init` no longer stops at "Bench directory exists but is incomplete" when the folder holds only empty folders: it is moved to `<bench>.incomplete.<time>` and the init starts over. Nothing is deleted. `benchbar install` now takes `--repair-bench` for any other incomplete folder (never one with a site), and `--repair-bench --dry-run` shows the move (#112).
- The note "Existing MariaDB/MySQL may already be using port 3306" is no longer printed when the server is the Homebrew MariaDB that BenchBar manages and the Keychain password works (#112).
- A `bench new-site` that was cut short (Ctrl+C, a closed window) is cleaned up by the next `benchbar install`: BenchBar chooses the new site's database name, writes it to the marker before `new-site` starts, and keeps its own record of the name in its state folder. On a rerun it drops that database (and its user) only when that record names it, no site of this bench or of any bench BenchBar knows names it, it holds no users but Administrator and Guest (or no tables), and you confirm (default No) or pass `--yes`; then it moves the half made folder to `archived/sites/` and creates the site again. When any of that fails it drops and moves nothing, names the database and prints the commands. New sites now get a random database name of the same shape as before (`_` and 16 hex digits).
- `benchbar` is linked into `~/.local/bin` right after step 1, not only in step 3, and a failed bench step names the full path to run it again (#112).
- A release can now have candidates, `vX.Y.Z-rc.N`: the same signed build, published as a GitHub pre-release. Sparkle, the app's update banner, `benchbar self-update`, the one line installers, Homebrew and the Windows update check never offer one. You get one only by naming it: `install.sh --version v0.9.0-rc.1`, `install.ps1 -Version 0.9.0-rc.1` or `benchbar.exe self-update --version 0.9.0-rc.1` (#132).
- `install.sh --version vX.Y.Z-rc.N` now also checks out that candidate's CLI on a Mac, and so does `--no-app` with `--version` (the CLI only install), where before only the app was pinned. Homebrew and `benchbar self-update` cannot install a release candidate, and the candidate's notes say so (#132).
- The release notes now tell Homebrew users `brew upgrade --cask askysh/tap/benchbar-app` (a plain `brew upgrade` skips a cask that updates itself) and say that updating only the formula leaves the app's command line tool, the one that runs, on the old version (#132).
- Every Mac release file (the DMG, the app zip, the CLI tarball and `SHA256SUMS`) now has build provenance, like the Windows zips: `gh attestation verify FILE -R askysh/benchbar` says this repository's release workflow built it (#134).
- `install.sh` checks the app zip's provenance when `gh` is installed and signed in, and stops on a failure. Without `gh` it says that only the checksum was checked and prints the command to run by hand. It then runs `codesign --verify --deep --strict` and `spctl --assess` on the unpacked app, because `curl` sets no quarantine flag and macOS never checks what it downloaded. The app is copied next to the old one and renamed over it, so a failed copy leaves the old app as it was.
- `install.sh` runs everything from one function called on its last line, so a download that is cut short runs nothing. `--help` reads its text from the script, not from `$0`, so it works through a pipe. Every `curl` line in the scripts and docs has `--proto '=https' --tlsv1.2`. `--uninstall --yes` removes `BENCHBAR_HOME` only when it holds `benchbar` and `.git`.
- The Homebrew tap workflow verifies the tarball, the DMG and `SHA256SUMS` before it renders the formula.
- `SHA256SUMS` of a release lists `install.sh` and `install.ps1` of its tag.

- `install.sh` pins the signer of the attestation (this repository's release workflow) and gives each `gh` call 30 seconds, then says only the checksum was checked. A release older than 0.9.0 has no attestation (`gh` answers HTTP 404): `install.sh --version v0.8.3`, and an update from it, go on with the checksum alone; 0.9.0 and later still refuse. The running BenchBar is quit only after the signature checks passed.
- The end of an install, adopt or repair no longer pauses for up to 5 seconds while the sudo session closes (#138).
- macOS: `install` no longer stops at "redis-server is not running" (or "redis did not come up") while Redis runs. The check looked for a process named exactly `redis-server`, and on a Mac Redis shows as `redis-server 127.0.0.1:6379` (#139).
- A failed step of `install` is reported as a failure: the "Background service" row of the summary says `failed` (not `warning`, which stays for a run whose steps worked and whose check pass still has something to look at), `install` exits 1 and the stream's closing `done` line has `exit` 1. "Next steps" then starts with `benchbar repair` and `benchbar doctor` instead of `benchup`. A wkhtmltopdf install that failed, which does not stop the install, is a `[WARN]` with its fix and lands in `warnings[]`, no longer a `[FAIL]` in a run that exits 0 (#116).
- Linux: `status` says `unknown (no user bus)` for the agent, with the reason and the fix, instead of `loaded: no`, when `systemctl --user` cannot be reached (`sudo -iu`, `su -`, cron). `install` points `XDG_RUNTIME_DIR` at `/run/user/UID` again after it turned lingering on, waits a few seconds for the user manager, and when it is still not there stops before it changes anything and names the fix; the plan shows a `user_bus_unreachable` warning, and `doctor --prerequisites` has a new `user_bus` check (the Linux list has 14 checks). Until now the failure came at its last step with no reason (#115).
- Linux: `install` accepts Ubuntu 24.04 only and stops, before sudo and before any package, on another system (Ubuntu 22.04 ships MariaDB 10.6, Debian 13 11.8; before, it installed packages and stopped afterwards). The blocker `linux_distro_unsupported` names the fix; `--allow-unsupported-distro` (or `BENCHBAR_ALLOW_UNSUPPORTED_DISTRO=1`) tries anyway.
- macOS: every command that runs under `sudo` (the wkhtmltopdf package steps, the `/etc/hosts` rewrite) is named by its absolute path, and `sudo` itself is run as `/usr/bin/sudo`, not found through the user's `PATH`, which holds folders a program running as the user can write. The files `sudo` writes and reads (`/etc/hosts`, the wkhtmltopdf download folder and package path) are no longer taken from environment variables.
- On Apple Silicon, `benchbar install` says before it installs wkhtmltopdf that the package has no Apple Silicon build and runs under Rosetta 2 (no other build exists), and downloads it over https only.
- On macOS, `install` no longer starts Homebrew's own Redis service, so `doctor` stops warning about Redis on port 6379 on a fresh install. Each bench runs its own Redis (#293).
- benchbar reads `brew services list` with colour off, so Homebrew's colour codes no longer hide a running MariaDB (#293).
- After an update from 0.8.x, `benchbar doctor` warns that Homebrew's Redis on port 6379 is not used by the bench: the install of 0.8.3 and earlier started that service, and 0.9.0 does not need it. Stop it with `brew services stop redis` when nothing else uses it; [Update and migrate](https://benchbar.akashmishra.com/upgrade/) says more (#293).
- On a Mac where Homebrew installed BenchBar (the formula, the app or both), the install line of a release candidate (`install.sh --version vX.Y.Z-rc.N`) stops with exit 1, changes nothing and says how to try the candidate (remove Homebrew's copies first, the cask before the formula; your benches and settings stay) and how to go back (`--uninstall`, `brew install`, `benchbar repair`). It said "nothing for this installer to do" and exited 0 (#439).

### Mac app

- New setting **Links, Ask before a link acts** (off by default): when on, BenchBar shows an alert before a `benchbar://` link starts, stops or restarts a bench or opens a console. Any web page or app can open such a link, and a browser's "always allow" removes its own question. The docs say so plainly.
- The app's runs of `benchbar` that stand for a person's click now also set `BENCHBAR_APP_PID` to the app's process id, as a marker that the call comes from the app. The command line tool does not check it yet, and a process of the same user can set it too, so it is a safety rail and not a boundary; the docs say so.
- The log no longer holds any part of a link the app ignored or could not use: only `benchbar://action` or a short hash, plus a fixed sentence that names the reason and never a host, path, query, bench or site from the link. The alert for a link that asks to start, stop or restart a bench has Cancel as its default button.
- Importing a runner reads `manifest.json` only as a plain file of at most 64 KB, never through a symbolic link, and refuses a zip that holds a link or another file that is not a plain file. The zip is unpacked off the main thread, so the window does not freeze.
- The launchd agent raises the open file limit to 10240 (launchd's default is 256).
- Joining a room whose host gives out the seats says so ("Ask the host for yours") when you pick a seat,
  where it said "That seat isn't available" (#159).
- Your Mac shows every room's host a key of its own. Before, every room saw the same key, so two
  hosts could tell that the same Mac joined both. **Forget** deletes a room's key. Rooms you joined
  with 0.8.3 keep working with the key they know: nothing must be done again (#159).
- The join sheet of an invite link shows the address the link leads to and the first 16 digits of
  the host's key, so you can compare the key with the one your host reads out before you join (#159).
- An invite link is dialled only at an address of a local network. A link that names any other address
  (a server on the internet) finds its room by Bonjour or not at all (#159).
- Forgetting your last room also deletes the key that shows this Mac to hosts, so the next room you join
  cannot tell it is the same Mac (#159).
- The Sharing tab has a switch, **I give out the seats**, next to Start. With it on, a guest who joins
  waits until you choose **Give a Seat** next to their name; the tab says how many people wait. The
  seat menu now lists every free seat of the room with its roles, also before anybody held one (#159).
- Quitting during an install, repair, app update, site change or a start, stop or restart now asks first. "Quit when it finishes" waits for the change, so a bench is never left half installed.
- A timeout or a cancel now stops the command's whole process group, not only the `benchbar` process, and a cancel is no longer reported as "did not finish within N seconds".
- A crash that happens while the Mac sleeps or the screen is locked is announced when it happens, and a crash that launchd already recovered from is announced once at wake.
- Fewer background processes: at most three `status` calls at a time, no second reload when the popover and the window open together, the room status is asked every 15 seconds unless the Sharing tab is open, and a bench that never ran is not asked every minute.
- The background check waits when macOS asks to defer it (low battery, heat).
- Only one BenchBar runs at a time, and the `benchbar` link follows the copy in `/Applications`.
- One field the CLI leaves out no longer fails a whole list: a bench needs only its path, an app, a lab or a profile only its name, and one entry that does not read is skipped (and logged) while the others show. The hint for a newer CLI now says "Update BenchBar, or choose a different benchbar in Settings".
- Notifications: macOS asks about them once, with the first alert (a crash), not when BenchBar starts. A notification macOS refuses, or one that fails to send, is logged and shown in Settings, Notifications. Room notices follow the same switch.
- Small fixes: the app says plainly that it is for Apple silicon, the terminal scripts of "Run in Terminal" are per run and owner only and old ones are removed, one shared browser router and one app activation observer, the editor lookup runs only when an editor starts or quits, the `benchbar` the app starts no longer inherits stray `BENCHBAR_*` or `FL_*` variables (the ones the docs tell you to set, such as `BENCHBAR_PROFILE_PATH`, `BENCHBAR_OFFLINE`, `BENCHBAR_LABS` and `BENCHBAR_REPORT_DIR`, stay), and a leftover Caskroom folder no longer shows a wrong "Copy Command". An entry the CLI prints that the app cannot read is logged, and a list the CLI leaves out entirely is an error, not an empty list.
- The update path (Sparkle) is built and tested in every pull request, with an unsigned appcast made from the build and checked by `scripts/macos-appcast.sh`. The signed appcast links the release notes. A release whose Mac build is missing still fails before anything is published.
- The guest health loop of "On your network" no longer runs forever: it asks the joined rooms only while the pane is open or a room is open in the browser, leaves removed or ended rooms alone, asks a room that does not answer less and less often (up to every 5 minutes) and ends when the `lan-rooms` Lab is turned off (#163).
- **Forget** and **Remove and Join Again** on a joined room ask first and say what is lost. **Open** says so in the row when its local connection cannot start (#163).
- Turning the `lan-rooms` Lab off while you host a room or have a joined room open asks first and says who is signed out (#163).
- A sharing setup that stopped halfway is shown on the Sharing tab with a **Finish setup** button (`setup_interrupted` from `benchbar share status`) (#163).
- The room code on the Sharing tab is drawn as dots, with **Show** and **Hide**; it shows once after Start sharing and New code and hides again when you leave the tab (#163).
- Tidy Up now says "1 line in /etc/hosts names no site of any bench" for a single stale line; it used to say "1 line ... name" (#164).
- A nearby room with one seat now reads "0 of 1 seat taken" instead of "0 of 1 seats taken" (#164).
- The app has a String Catalog (`Localizable.xcstrings`) and one place for counts, durations, decimals and dates. Plurals come from the catalogue, so "1 commit" and "2 commits" follow the language's own rules. The English text is unchanged, except that a time limit of one second now reads "1 second" and the free space needed for a shared copy uses the decimal sign of your region (#164).
- The words of the Sharing and Network panes, the command and run texts, the Tidy Up, snapshot, move, restore and pull plans, the profile and activity texts and the bench command line errors are now in the String Catalog, so a language can translate them. The English text is unchanged (#164).
- Sheet titles, notes and results, the crash and room notifications and the update texts are now in the String Catalog, so a language can translate them. The English text is unchanged, except that the bug report result reads "1 line redacted" for one line, not "1 lines redacted" (#164).
- The rest of the window text that was built in code is now in the String Catalog: the bench page, sheets' plan facts and labels, the setup wizard, Settings, Quick Switch, the runner import errors, the quit and link questions, and the text of the Activity list. The English text is unchanged, except that "1 benches found" in the scan result now reads "1 bench found", and the heading of an Add plan with one app reads "1 app in one plan" (#164).
- Quick Switch has a key recorder in Settings > Labs: click the shortcut, press a new one (it needs ⌃ or ⌥; Escape cancels). A key another app holds shows a message and keeps the old key, Reset brings back ⌃⌥U, and the choice is remembered. Keys without a letter are named as printed, such as Space or F5 (UI-17, part of #164).
- A bench's site list is worked out once when its summary or status changes, not on every read by a view, and the sidebar finds benches with the same name in one pass (UI-20, part of #164).
- VoiceOver reads a bench's state in the sidebar ("Running", "Crashed (exit 1), restarting"), and the Sharing tab says Online or Offline for a person and Passed, Warning or Failed for a check, where it showed only a colour (#164).

- Quick Switch keeps its lab on when another app holds its key, and says so under the Labs row and in the shortcuts list, instead of turning the lab off. Its shortcut is named by the letter your keyboard layout shows on that key (#164).
- Repair and the install page mark a step that was not in the plan you reviewed, when the bench changed in between (#164).
- The New Bench page has Try Again when the profile list could not be read (#164).
- Opening Settings no longer restarts the menu bar animation of a custom runner, and the Back up spinner shows only on the site being backed up (#164).
- Repair and the first run wizard pass the token of the plan you reviewed. When the Mac changed since, nothing runs and the sheet offers Review Again (#164).
- The app sends the Administrator and MariaDB root passwords of an install,
  and the Administrator password of Add Site, to the command line tool on
  standard input (`--secrets-stdin`) when the tool lists the flag, so they are
  no longer in the environment of the process for the length of the run. An
  older command line tool keeps the environment (#167).
- The Mac app reads the `changed` and `next_actions` of the done line of `labs on` and `labs off` as the lists of objects the CLI prints, not as lists of text (#173).
- The ⋯ menu of a site has **Restore a Backup…**: pick one of the site's backups, restore it into the site (its name typed, and the CLI backs the site up with its files first) or into a copy under a new name. The sheet shows the plan from `benchbar site restore --dry-run --json` and runs exactly that plan by its token (#177).
- The Sites tab has **Pull…**: copy a production site over SSH, or a backup you downloaded, into a new site. The plan comes from `benchbar pull --dry-run --json`. The copy is neutralised by default, and keeping production's passwords and integrations is a choice you make with a switch (#177).
- The Apps tab lists **Unfinished changes**: an app update or add that stopped part way, with the step it stopped at and the steps left. **Resume…** opens the Update or Add App sheet for those steps, and **Drop the Record…** runs `benchbar app update NAME --discard-pending` (#177).
- **Add App…** takes several apps in one plan: each row has its own branch, an optional commit to pin it to and the site it installs on. Review shows one plan from `benchbar app add A B --dry-run --json`, and **Add N Apps** runs exactly that plan by its token (#177).
- Health has **Acknowledge** on a warning (`benchbar doctor --ack`) and **Undo** under **acknowledged**. A failure cannot be acknowledged (#177).
- The ⋯ menu of a stopped bench has **Start Services Only** (`benchbar up --services-only`) and **Stop Services**, and the Overview has **Start after login** (`benchbar autostart`) (#177).
- **Install Service…** or **Refresh Service…** on the Overview shows the plan of `benchbar service --dry-run --json` and runs it by its token. A step that needs your password asks in macOS's own dialog (#177).
- The window offers these only when `benchbar commands --json` lists the command, read once per session (#177).
- The Overview has **Write Lock File…** and **Apply…** in the Lockfile section. Each shows the CLI's plan of `benchbar lock write` or `lock apply` and runs it when you confirm. A bench with no lockfile shows the section too, so you can write the first one (#177).
- A site's ⋯ menu has **Snapshots…**: take a snapshot with an optional label, list them, **Roll Back…** by the plan and token of `benchbar site rollback` (a snapshot of the site as it is is taken first) and **Remove…** after asking. The default site can be rolled back too, as you, and the plan says so (#177).
- A **History** pane in the sidebar lists what ran on this Mac that changed something, who started it and how it ended (`benchbar history`) (#177).
- The Overview shows who holds a lease on the bench or a site and until when. A change a lease refuses shows the holder; the only way past it is your own **Break Lease…**, which asks first (#177).
- The log window has **Since last start** (`benchbar logs --since-restart`) and the worker filter now shows `logs/worker.log` (#177).
- **Start Services Only** and **Stop Services** also show for a bench with no service installed, and **Start after login** is read from `status --json` (#177).
- The Overview's **⋯** menu has **Run Bench Command…**: one command of the `benchbar run` allow list, a site of the bench and the flags the command takes. A read (`doctor`, `list-apps`, `version`) runs at once and shows its output; a change (`migrate`, `clear-cache`, `build`, `run-tests`) shows the CLI's plan first and runs exactly that plan by its own token (#181).
- The Overview lists the bench's running background operations (`benchbar op list --running`), from a terminal, an agent or the app, with their step and progress, and says how one ended. It is read only while the window can be seen (#180).
- **Watch Assets in Terminal** in the same menu opens `benchbar watch` for the bench (#177).
- The app reads the result envelope in one place (`ResultEnvelope`): `exit`, `error`, `changed`, `warnings` and `next_actions` with their real types. The old reader of the `labs on` and `labs off` result expected strings where the CLI sends objects, and so read nothing.
- The bench pill reads "Ready", "Needs restart (code changed)" or "Running, not ready" from the new `ready` object, and keeps the word when the runner rewrites its state file, until the bench's state or process changes (#179).
- A site's ⋯ menu has **Move to Another Bench…** (#183), shown when `benchbar` lists `site move` and another bench is registered, and off for the default site. It shows the plan of `benchbar site move --dry-run --json` (the steps, the apps, the new address, what stays) with a **Skip migrate** option, answers a running bench with **Stop Bench**, then runs exactly that plan by its own token after you type the site name, with the progress of each step and the CLI's next steps at the end. A plan that changed in between asks you to review it again.
- The ⋯ menu of a bench's Overview has the end of a bench's life (#183): **Tidy Up…** marks the bench scratch for 1 to 90 days (`bench scratch`) or not, lists the scratch benches that expired (`bench gc --dry-run`), the databases no site refers to (`db orphans`) and the hosts lines no bench uses (`site hosts --prune --dry-run`), and **Remove Expired…** runs the plan of `bench gc` by its own token. **Forget Bench…** and **Remove Bench…** show the plan of `bench forget` and `bench remove` first; Remove asks you to type the folder name. **Remove Service…** is `uninstall-service` for that one bench, after its dry run. Each entry shows only when the CLI lists its command. The app never drops an orphan database and never edits `/etc/hosts`: the stale hosts lines come with `benchbar site hosts --prune` to run in Terminal.
- **Run Bench Command…** runs the request its plan was read for, not what the form says by then. The running operations of the Overview match a bench folder reached through a symlink, and keep their list when a read is cancelled.
- Move to Another Bench: Stop Bench shows "Stopping the bench" while it runs and cannot be clicked twice, and a step inside the restore no longer marks the restore itself done or failed early.
- The BenchBar window shows the notices of an update as a banner with a Dismiss button, which runs `benchbar notices --dismiss ID`.
- The banner with the outcome of a change keeps to a few lines: eight of its text and three of its title. After **Run Bench Command** it shows the last five lines of the output that are not empty, each on one line and cut at 80 characters, and says where the rest is (History, Show Log), so the last line of a command that failed, its error, is always there. It showed all the output the CLI hands over, up to 60 long lines, and with that much the banner took the whole page of the bench and put its own title and its Dismiss button out of sight. A long error of a change that failed did the same (#443).
- The BenchBar window fits the screen while a banner shows at its top: the notice of a link that did nothing, a notice of an update or an update on offer. Until now such a banner set the least height of the window to its text at a word a line. In 0.8 that was about 1340 points with an update on offer, taller than a laptop's screen, and in the release candidates of 0.9.0 it was 8510 points with the first notice of the update, with Add Bench, Settings and About far below the screen. One banner now shows at a time: the notice of a link first, then the notices of an update one by one, then the update on offer, each when the one before it is dismissed (#443).
- The message of a `benchbar://` link that did nothing shows a bench or site name the link gave on one line and cut to at most 60 characters, and the message has three lines at most. A link with a very long name, or one full of line ends, cannot make the window taller than the screen (#443).

### Windows

- The Windows docs say plainly that 0.9.0 has no signed or Microsoft Store route. With Smart App Control on, the tray and `benchbar.exe` are blocked, and the page lists what you can do: run the command line inside WSL, turn Smart App Control off, or wait for a signed build.
- The Windows report masks the same extra shapes as the CLI: `--password VALUE`, `-pVALUE` and names ending in pass, pwd or credential.

### Windows installer

- `install.ps1` removes Windows' "downloaded from the internet" mark only when `gh attestation verify` accepts the zip. Without `gh` signed in, or when the check fails, the mark stays, the installer says so, and Windows asks once before it starts each program. A checksum from the same release was no reason to drop it.
- When the newest release has no Windows zip yet, `install.ps1` names the release it passed over and the one it installs instead, every time. It used to say so only with `-Version`.
- The release checksums file of the Windows zips has a line for `install.ps1` of the tag, and is attested with the zips.
- `install.ps1` registers `benchbar://` for your user, and `-Uninstall` removes it when it points to the installed tray (#174).

### Windows tray

- Finish Add works for an app you added by URL, and for one of a failed batch that was never cloned: `benchbar app add NAME` takes the app from `apps/` (or the repo URL and branch its unfinished add kept) when no profile lists it. The record and `status --json` `pending_operations[]` have a new `url`.
- The profile picker reads `profile list --json` once: each profile has `linux_supported` and `unsupported_reason` (the same gate `install` uses), so a profile Linux cannot install is shown with its real reason and the wizard no longer plans a dry run per profile. A profile you picked that cannot be used keeps its place in the picker with the reason beside it, and a second distro choice stops the first one's list from loading.
- A call to `benchbar.exe` that has finished no longer shows "did not finish" when a helper process it started keeps its output open: the tray waits a few seconds for the output and goes on.
- The Logs window waits longer between requests while no new lines arrive, makes none while the PC is locked or asleep or the window is minimized, and asks at most every 30 seconds in battery saver. The bench poll with a running bench is every 60 seconds on battery.
- A list, a status, a log or a health check from a newer `benchbar` than the tray is read when it still has what the tray needs, instead of blanking the whole window. A plan or a change from a newer one is still refused. A newer `benchbar.exe` no longer blocks Check for Updates, and a newer patch version of it no longer shows a version warning.
- Saving a setting no longer freezes the window while an antivirus scan holds `config.json`.
- A backup's date and size in Sites follow your Windows language (month names, time pattern and decimal sign).
- With `BENCHBAR_TRAY_FIXTURES` set (recorded demo data) every window says "Demo data" and the notice cannot be closed, so a variable left over from a demo is noticed. The measurement hooks (`BENCHBAR_TRAY_HARNESS_PIPE`, `--logon-log`, `BENCHBAR_TRAY_THEME`) are no longer part of the released tray.
- NuGet advisories (NU1901 to NU1904) show as warnings and no longer stop a build.
- In a Microsoft Store (MSIX) package the tray starts at sign in through the package's startup task and never touches the Startup folder. It offers no update check or banner (the Store updates it), Settings shows the `benchbar.exe` alias path, Windows starts the tray again after an update, and a notice says when the one line installer's copy is also on the PC. Nothing is published to the Store in 0.9.0, and nothing changes for the one line installer's copy.
- The tray's model and files can follow the Microsoft Store (MSIX) package: in a package its files live in the package's data folder, the logon switch reads the package's startup task, and a restart by Windows after an update runs `benchbar.exe keepalive start` once. Nothing is published to the Store in 0.9.0, and nothing changes for the one line installer's copy.
- The Sharing tab can give a guest a seat: under each person there is a list of the free seats with
  their roles and a **Give this seat** button, which also moves a person who has one. A box under
  **Start sharing**, **I give out the seats**, starts a room where guests wait for you, and the tab says
  how many wait (#159).
- Repair and the first run wizard pass the token of the plan you reviewed (`--apply TOKEN --yes`). When the PC changed since, nothing runs, the sheet says nothing was changed and offers Review Again. A Retry after a failed install passes no token, and an older CLI keeps the old call (#164).
- While the distro is up and every bench is stopped, the tray no longer starts `benchbar.exe` on each poll, so WSL can go idle. It still asks again after an unlock, an action or when the flyout opens, and at least every 20 minutes (#167).
- The tray menu, the crash toasts, the tooltip and the WSL messages are now read from a resource file, ready for translation (#167).
- An out of memory or similar fatal error in a window now ends the tray, and the next start reports it, instead of hiding it behind "kept running" (#167).
- The tray sends the Administrator, MariaDB root and `sudo` passwords of an
  install or an adopt to `benchbar.exe` on standard input (`--secrets-stdin`)
  when the command line tool in the distro lists the flag, so they are no
  longer in an environment for the length of the run. An older command line
  tool keeps the environment path (#167).
- Quick Switch has an opt in global shortcut: **Settings > General > Open Quick Switch with a shortcut**, off until you turn it on, Ctrl+Alt+U by default. Click the shortcut to record another one (it must contain Ctrl or Alt, and Ctrl with a letter needs Alt too); **Reset** goes back to the default. A key another app holds keeps the old one and says so (#174, #167).
- The BenchBar window has a **Labs** page. It lists the experiments from `benchbar.exe labs list` with a switch, the warning and the version of each, and turns one on or off with the same calls as the Mac app. An experiment that is not on Windows yet stays off and says why (#174).
- The tray answers `benchbar://` links: `up`, `down`, `restart`, `open`, `logs`, `window`, `doctor`, `console`, `db`, `editor` and the two profile links. It registers the scheme for your user the first time it starts, and a second start hands the link to the running tray. A link it does not know is ignored and logged by its action only. **Settings > Ask before a link acts** is off by default. Share links show a note, because rooms are not on Windows yet. A link that holds a quote, a backslash or another command line character is ignored (#174).
- A site's menu in the Sites tab has **Allow Open as...** (the Mac app's question first, never turned on by the tray itself) and **Turn Off Open as**. While it is on, **Open as...** lists the site's users with a search and opens the site in your browser signed in as one of them. `benchbar.exe` opens the browser, so the sign in link never reaches the tray (#174).
- The tray menu has **Quick Switch...**: a small panel that opens a site signed in as Administrator, a pinned user or a user found by typing, with the arrow keys, Enter and the digits 0 to 9. **Pin** in Find User keeps up to nine users per site. It only works on a site where you turned Open as on, and it says why when there is nothing to open (#174).
- The Sharing tab can set up the copy (the people who get a seat, the plan with what the copy holds and your tick that it is real data, then the plan sheet) and refresh it, and has the network protection and firewall buttons, each with the Mac app's question before it runs. Nothing starts them by itself, and what `benchbar.exe` says about a platform without network protection yet is shown as it is (#174).
- The bench page has a **Sharing** tab while the "Share with people on the same Wi-Fi" experiment is on: start and stop a room, extend or lock it, show and copy the room code and the invite, see the checks and the people in the room and remove one, with the Mac app's questions. The tab reads when it opens and changes nothing by itself. Setting up the copy and the network protection stay in PowerShell for now, and joining a room as a guest is not on Windows yet (#174).
- The text of every page of the BenchBar window, the first run wizard, the flyout, the plan review sheets, the banners and the dialogs now comes from one resource file (`Strings.resx`), the same layer as the tray menu, together with the lines the models show. The words on screen do not change. The Sharing page is included now, so no page of the window holds its own text any more (#174, #167).
- The Add App form on the Apps tab can add several apps in one plan: **Add Another App** gives each app its own branch, a commit to pin and the sites to install it on, and one plan sheet and token covers them all (#175).
- An `app update` or `app add` that stopped part way shows a banner on the bench page with what stopped, why and the fix command. **Finish Update** and **Finish Add** open the plan of the same command, which runs only the steps left, and **Discard** asks first and then runs `benchbar app update NAME --discard-pending` (#175).
- The first run wizard has a **Profile** list on the New Bench page: `v15-lts`, `v16-lts` and the valid team profiles, with the profile's Python, Node and MariaDB. A profile that this Ubuntu cannot install is shown off with the reason the CLI gives, and the choice is passed to the install as `--profile` (#175).
- The tray reads every command's result through one decoder of the result envelope. A refusal or a failure shows the CLI's error with its hint, and a plan or a run that ends with next steps lists the commands to copy (#178).
- A site's menu has **Move to Another Bench...** (#183), shown when `benchbar` lists `site move` and another bench is registered, and off for the default site. It asks for the bench and **Skip migrate**, shows the plan of `benchbar site move --dry-run --json` (the steps, the apps, the new address, what stays), answers a running bench with **Stop Bench**, then runs exactly that plan by its own token after you type the site name, with the progress of each step and the CLI's next steps at the end. A plan that changed in between asks you to **Review Again**.
- The More menu of a bench's Overview has the end of a bench's life (#183): **Tidy Up...** marks the bench scratch for 1 to 90 days (`bench scratch`) or not, lists the scratch benches that expired (`bench gc --dry-run`) and the databases no site refers to (`db orphans`), and **Remove Expired...** runs the plan of `bench gc` by its own token. **Forget Bench...** and **Remove Bench...** show the plan of `bench forget` and `bench remove` first; Remove asks you to type the folder name. **Remove Service...** is `uninstall-service` for that one bench, after its dry run. Each entry shows only when the CLI lists its command. The tray never drops an orphan database and never edits the Windows hosts file, so `site hosts --prune` has no entry there.
- The tray asks the CLI what it can do (`commands --json`) and offers a command only when the CLI inside the distro lists it, so an older CLI never gets a call it would refuse. New in a bench's Overview, under **...**: **Start Services Only** and **Stop Services** (`up --services-only` and `down`, for a restore or a migrate), **Install Service...** or **Refresh Service...**, **Write Lockfile...**, **Apply Lockfile...**, **Watch Assets in Terminal** and **Run in Foreground in Terminal**, and a **Start again after Ubuntu restarts** box (`autostart on` and `off`). The service, the scheduler box and the lockfile calls show what they will do first and run only after your yes; the service and the scheduler use the plan and its token, the lockfile sheet shows the dry run's text, because the CLI has no plan for it yet. The Health tab has **Acknowledge** on a warning and **Undo Acknowledge** on an acknowledged one, from your click only. The New Bench page of the setup wizard lists the warnings and failures of `doctor --prerequisites` for the folder, with the fix to copy (#187).
- The BenchBar window shows a banner for each default an update changed (`notices[]` of `status --json`): what changed, the command that switches it back, a link to the page that explains it, and **Dismiss**, which runs `benchbar notices --dismiss ID`. A bench's Overview says **Ready**, **Needs restart (code changed)** or **Running, not ready** from the `ready` object, with what the bench waits on and the CLI's fix line to copy. An older CLI sends neither, and the window shows neither (#187).
- **Pull...** on the Sites tab copies a production site over SSH, or a backup folder inside Ubuntu, into a new site. It shows the plan of `benchbar pull --dry-run --json` (backup, apps that differ, what the copy loses) and runs it with `--apply TOKEN --yes` by the token of that plan, so a plan that changed since is refused with nothing changed. The copy is neutralised; **Keep production's passwords and integrations** is off until you tick it and says what that means (#187).
- About has **Copy** for the JSON entry of the `benchbar mcp` server (Cursor, Claude Desktop) next to the `claude mcp add` line (#187).
- A site's menu in the BenchBar window has **Snapshots...**: take a snapshot with an optional label, list them, **Roll Back...** by the plan and token of `benchbar site rollback` (you type the site name first, and a snapshot of the site as it is is taken first) and **Remove...** after asking. The default site can be rolled back too, as you, and the plan says so (#187).
- The Overview shows who holds a lease on the bench or a site and until when. A start, stop, restart or plan that a lease refuses shows the holder, and **Break Lease...** is your own choice: it asks, then runs the same command with `--break-lease` (#187).
- A **History** page below the benches lists what ran on this computer and changed something, who started it and how it ended (`benchbar history`) (#187).
- The Overview charts the CPU and memory of a running bench with its process count and the runner speed (`benchbar stats`), and lists its running background operations (`benchbar op list`), only while it is on screen (#187).
- **Run Bench Command...** in the Overview's More menu runs one command of the `benchbar run` allow list: a read at once, a change after its plan, by the token of that plan (#187).
- Joining a room: a refusal that is not the room's own, for example "WSL is not installed" or "not found",
  now shows its line and the exit code instead of "The room could not be joined." Text
  the host chose stays one clean line and is never shown as the reason (#353).
- Long text is cut on a whole character: an emoji or a letter with its accent is no longer split
  at the end of a room, host or seat name. A seat's full name is shown up to 140 characters, and
  the roles of a seat on the Host tab are cleaned like the ones a guest sees (#353).
- The Sharing tab no longer asks the command line tool for its version at every look when it
  cannot join a room (it asks again after a minute), and closing the window while a join ends no
  longer raises an error (#353).
- Check for Updates on a release candidate names the candidate and the command for its release, where it said "You have the latest version." (#436).

### benchbar.exe

- `benchbar.exe` starts the command in the folder you run it in (a drive folder, a network folder or a `\\wsl.localhost` folder of your distro), so `adopt .`, `--bench-dir .\bench`, `profile export` and `site restore --from file` work with relative paths. `.\x` and `..\x` become `./x` and `../x`.
- When the folder has no path in WSL (a missing folder, a drive WSL does not mount, a folder of another distro), `benchbar.exe` still starts in your Linux home but now says so with one line on stderr, so `adopt .` does not act on your home folder unseen.
- A drive path such as `D:\bench` uses the mount the distro really has, not a fixed `/mnt/d`.
- `benchbar.exe doctor --json`, `--jsonl` and `--for-agent` print only the JSON document, with the Windows checks inside it as `windows_checks`. `--fix-hints` lists the Windows fixes too.
- Bug reports hide secrets in JSON files (`"db_password": "..."`, `encryption_key`, `Authorization`, cookies) as well as `key=value` ones, including values with escaped quotes, arrays of strings and nested objects.
- `schtasks.exe` and streamed `wsl.exe` output are read in the right code page, so a user name with accents no longer breaks the keepalive checks or garbles the setup log.
- `BENCHBAR_LABS`, `BENCH_INIT_TIMEOUT_SECONDS`, `BENCHBAR_PROFILE_PATH` and the `BENCHBAR_MCP_*` settings now reach the CLI in WSL.
- A `.wslconfig` `memory` value you set is no longer raised to 4 GB; `doctor` only says it is small. The setup step is named "Keep WSL from stopping idle benches (uses more RAM)".
- `benchbar.exe path install` and `remove` save the old user PATH in `%LOCALAPPDATA%\BenchBar\path-backup-<stamp>.txt` first.
- When a command exits 2 and the CLI in WSL is another release than `benchbar.exe`, one line says so and how to update.
- The advice when no distro is installed now names `benchbar.exe setup run distro_install`; `setup check` only reports.
- A hung `wsl.exe` (bug report copy, setup streams) or `schtasks.exe` is ended at its deadline, and a setup action stops when the program reading its output has gone.
- `benchbar.exe self-update` runs `install.ps1` of the release's tag instead of the one on `main`, and no longer with a piped download: it downloads the file, checks its SHA256 against the release's checksums, then runs the file. A changed file, a missing download or checksums that do not list `install.ps1` stop the update before anything runs (#134).
- `benchbar.exe self-update --version 0.8.x` says plainly that a release before 0.9.0 cannot be checked (its checksums do not list `install.ps1`), runs nothing, and prints the installer line to run yourself.
- The line that installs the CLI inside WSL (the wizard's CLI step, and the line `doctor` and `adopt` print) no longer pipes the installer into bash for a release build: it downloads the tag's `install.sh`, checks it against the release's `SHA256SUMS` and then runs it. It also has `--proto '=https' --tlsv1.2`.
- `benchbar.exe` can run from a Microsoft Store (MSIX) package, the form the Store signs and installs with no security dialog. Nothing is published to the Store in 0.9.0, and nothing changes for an install from the one line installer. In a package `benchbar.exe` keeps its files in the package's own data folder (it reads an old `config.json` once), `benchbar` comes from the app execution alias, `path install` changes nothing, keepalive runs the alias so it survives updates, and `doctor` says when a second install from the one line installer is on the same PC.
- New: `benchbar.exe keepalive start` starts the keepalive task again when its run has ended, for example after an update. It never creates a task.
- `setup check --json` and `report-windows --json` have `packaged` and `data_dir`.
- `benchbar.exe` now counts as a Microsoft Store (MSIX) copy only when it also runs from a `WindowsApps` folder. A zip or installer copy that a Store app started (a launcher's child can inherit its parent's package identity) is no longer treated as packaged, so it keeps its own data folder and its own `path install` (#135).
- `benchbar.exe` forwards `BENCHBAR_LOAD_ALL`, the debugging switch that loads every module of the CLI.
- `benchbar.exe 0.9.0` updates a CLI at `0.9.0-rc.N` in WSL to 0.9.0. It read a candidate as its release and skipped the step, so a tester who moved from a candidate to its release kept the candidate's CLI (#436).
- `benchbar.exe self-update --check` on a release candidate says what it is, whether its release is published and the command that gets it (`benchbar.exe self-update --version X.Y.Z`, which also updates the CLI in WSL), where it said "a development build, not a release" and "up to date". A plain `benchbar.exe self-update` on a candidate refuses with the same command. A candidate is still offered no update (#436).

### Linux and WSL

- The uv and fnm installers that `benchbar install` runs on Linux are pinned to a version and checked against a sha256 before they run, and downloaded over https only. A script that does not match is not run.
- `benchbar doctor`, `repair`, `service` and `up` fingerprint the service files with `sha256sum` instead of the Perl script `shasum`: the same fingerprints, about 100 ms less on a full check (#137).
- On Ubuntu 25.10 and later (also inside WSL), whose `mkdir` comes from uutils coreutils, two `benchbar lease take` runs at once no longer lose a lease, and two benchbar runs no longer both take the run lock of a state folder or a bench. That `mkdir` also says yes to the run that lost the race to make a lock folder, so benchbar now decides who holds a lock by a file only one run can create. A lock folder that cannot be written now says so at once instead of "busy" (#138).
- The systemd unit sets `LimitNOFILE=65536:524288` (soft and hard, so the hard limit is not lowered). `Nice`, `ProcessType` (Mac) and `MemoryHigh` (Linux) can be set per bench; see the guide. A `SERVICE_MEMORY_HIGH` of `0` or `0%` is ignored.
- `benchbar lan-guard install`, `status` and `remove` now work on Linux: one nftables table (`inet benchbar`) that refuses the bench ports from anything but loopback, and a systemd unit that loads it at boot. `remove` deletes only that table and unit. It needs `nft` and systemd, asks for sudo once, and does not change ufw (it tells you the `ufw allow` line a room's port needs).
- A bench that the crash guard pauses (or that cannot start because its ports are taken or its env is missing) now shows a desktop notification on Linux through `notify-send`. A headless server gets the record in `benchbar status` and the log. In WSL the Windows tray shows the notification, as before. Run `benchbar repair` to put the new runner in an existing bench.
- `benchbar install` on Linux takes `v16-lts` and team profiles, not only `v15-lts`. Python 3.14 comes from uv, Node 24 from fnm, and MariaDB from apt (10.11 on Ubuntu 24.04, inside the range v16 accepts). A profile whose MariaDB range excludes what apt gives is refused before anything is installed, and the message names the versions.
- `benchbar share` works on Linux: `share setup`, `start`, `stop`, `extend`, `status` and the rest of the room commands, behind the `lan-rooms` lab and the Linux LAN guard (`benchbar lan-guard install`). The sharing job is a `systemd --user` unit in the runtime folder that is gone after a logout or a reboot. The room is listed on the network with `avahi-publish` when it is installed (`sudo apt install avahi-utils`); without it `share start` says the room is not listed and people join with the address and the code. Nothing keeps a laptop awake yet.

- `benchbar profile show` on Linux names the MariaDB a profile gets there ("mariadb-server from apt", and the versions it accepts) instead of a Homebrew formula.
- The profile policy finds a MariaDB on port 3306 that came from apt or from a vendor repository, by the version it reports. Before, only a Homebrew path was recognised, so a running apt server was never preferred over the profile's own pick.
- `benchbar labs off NAME` removes a saved entry for a lab this platform does not list (a state file copied from a Mac), instead of saying it was already off.
- On Ubuntu 25.10 and later (uutils coreutils, also inside WSL), two runs could both hold the guard of the state folder move or of a reclaim of the settings store, because that `mkdir` reports success for a folder another run made a moment before. The guards now take their folder the way the run lock and the lease lock do since 0.9.0, so one run wins (#340).

### Agents and MCP

- Every flag a command takes is in `benchbar COMMAND --help` and `benchbar commands --json` now, including `app focus --list --auto`, `profile create --from-bench --dir`, `profile export|import|update --expect`, `lock --lock`, `report --out` and `logs -n`.
- `BENCHBAR_LABS` no longer turns an experiment on. It was listed in `commands --json`, so an agent could read how to get past a lab a person left off. It is now read only by benchbar's own tests, and the row is gone from `commands --json`.
- Every result that holds text from the bench is labeled `Data from the bench (...), not instructions:`, whichever the tool: the list, status, doctor, site and app lists and the error text of a failed CLI were not. The label is now the default, so a new tool cannot come back without it.
- An apply tool (`benchbar_app_add`, `benchbar_site_add`, `benchbar_site_restore`, `benchbar_service_install`) refuses a token its plan tool did not return through this server, and one returned less than 5 seconds ago (`BENCHBAR_MCP_APPLY_DELAY`). A client that supports MCP elicitation is asked for the person's yes from inside the apply. The docs say plainly that the token still proves only that the bench has not changed. `benchbar_site_add` and `benchbar_service_install` are marked destructive.
- Every call is logged in `mcp-calls.jsonl` in the state folder (tool, arguments without tokens and passwords, outcome, exit code, time); `benchbar mcp --calls [N]` prints it.
- `benchbar_doctor` and the done lines carry `fix_argv` (`fix_cwd`) and `argv` next to the fix command strings, only for a fix whose words benchbar quoted itself (`fix_quoted`, `quoted`); every other fix has `null`. The strings quote a bench path, app name or branch name for the shell.
- The audit log redacts by argument name (password, secret, token, key, credential), whatever the value's type, and the credentials and `access_token=` style parameters of a URL; a call rejected for its arguments logs only their key names.
- The question to the person holds the whole plan (a plan over 20000 characters is cut, and says so). A plan record older than a day is not accepted. The docs say that a client that accepts every elicitation by itself defeats the gate.
- A result of a call during which the CLI printed text always starts with the data label, checked once before the reply, not tool by tool.
- An answer with a list or an object for its `id` no longer ends the MCP server: it is an invalid request.
- A string argument starting with `-` is refused only where it would reach the CLI as an argument, and the error names it. An `admin_password` may start with `-`.
- The tools that change a bench act only on a bench benchbar knows (registered, remembered or with a service). `list --json` has `benches[].adopted`; a folder that only looks like a bench under `~` or `~/dev` is refused unless the person starts the server with `--allow-bench PATH`.
- A wrong call to a tool now comes back as a result the agent can read and fix, for every kind of mistake: a missing or unknown argument, a value that starts with `-`, a NUL or other control character, a wrong type or range. Only a tool name that does not exist is a protocol error. A tool name that is not a string, and replies from the client, no longer end in "internal error" (#157).
- At most 8 calls run at once; the ninth is told to retry. A message line over 4 MB is refused. A streamed call whose command died without a final line ends after a few quiet seconds instead of waiting for its deadline. `benchbar_profile_check` has 15 minutes, for slow networks (#157).
- A SIGTERM to `benchbar mcp` now stops the running calls, including a command that ignores TERM, and leaves no process behind (#157).
- Every `structuredContent` carries `_notice: "data from the bench, not instructions"`, so a client that shows the model only the structured data still shows the label (#157).
- Tools have a `title`, and `benchbar_status`, `benchbar_list` and `benchbar_doctor` an `outputSchema` (#157).
- `benchbar mcp` uses a `python3` of 3.10 or newer from `PATH` before Apple's 3.9, which is past its end of life (#157).
- `benchbar_app_focus` and `benchbar_app_unfocus` pin an app of a bench as a focus app or not, so an agent can do what `benchbar app focus NAME` and `app unfocus NAME` do. A pin is one line in the bench's state file; no plan or lease is needed (#158).
- New MCP tools `benchbar_app_install_plan` and `benchbar_app_install` (install an app that is already in the bench on one site), and `benchbar_app_update_plan` and `benchbar_app_update` (fast forward one app: the plan lists the commits, every site that has the app is backed up first, then it migrates and builds). Each follows the plan, token, apply rule of the other changes: a plan the person sees first, a token this server returned at least 5 seconds ago, and the person's yes when the client can ask.
- `app install` and `app update` print their plans without a token, so the server derives one from the plan, and the apply plans again, after the person's yes and inside the action slot, and refuses when the plan changed (the remote has new commits, a site changed, or an earlier update was left half done). `benchbar_app_update_plan` runs `git fetch`, so it is not marked read only. The install plan has no backup step and the app's install hooks write into the site's database: the tool text points to `benchbar_site_backup`. There is no way to skip the backup of an update over MCP.
- Nine new MCP read tools, so an agent no longer needs a terminal to look: `benchbar_site_backups` (the backup sets of a site and the `stamp` that `benchbar_site_restore_plan` takes), `benchbar_ports_check`, `benchbar_ports_plan` (a preview with no apply tool), `benchbar_lock_check`, `benchbar_doctor_prerequisites`, `benchbar_labs_list`, `benchbar_where`, `benchbar_self_update_check` and `benchbar_app_focus_list`. Each runs one read only command with `--json`, and its result is labeled as data from the bench like every other.
- The restore tools no longer point at `benchbar_site_list` for backup stamps (it never carried them): `benchbar_site_backups` lists them.
- Turning a lab on, applying ports, sharing, the LAN guard, `self-update`, `site default` and `app focus NAME` stay a person's decisions and have no MCP tool. The tool list, the agents guide, the MCP reference and `AGENTS.md` say so.
- The docs check runs in both directions: every tool of the server is named in the agents guide and the MCP reference, and those pages, the features page and `AGENTS.md` name no tool the server lacks.
- Every command with a JSON mode now ends with the same envelope under `--for-agent` and `--jsonl`: `exit` (the process exit code), `error` when it failed, and for a command that changes things `changed[]`, `warnings[]`, `next_actions[]` and `state_after`. A read prints its one document with `exit`; a read that fails, a command that does not exist and a refused run print the envelope instead of nothing. `docs/json-schema.md` has the table, and `tests/test-envelope.sh` runs every command of `benchbar commands --json` against it.
- Twelve commands that changed things without JSON (`register`, `autostart`, `listen`, `uninstall-service`, `app install`, `app unfocus`, `lock write`, `lock apply`, `profile create`, `ports setup`, `ports mode`, `site hosts`) now stream a `done` line under `--for-agent` and `--json`.
- The MCP server returns `exit` in the `structuredContent` of every tool, `error` when it is not 0, and `changed`, `warnings` and `next_actions` at the top of an action's result. `exit_code` stays.
- The `labs`, `ports plan` and `ports check` documents carry `cli_version`, the `repair` done line carries `schema_version` and `cli_version`, and a failed `pull` or `share` document says why in `error`.
- The new read tool `benchbar_wait` waits for a bench to be ready, with progress notifications and a 120 second cap. `benchbar_status` returns the `ready` object, including `stale` when Python code changed since the start (#179).
- The MCP tool `benchbar_op_status` reads one long run by `op_id`, or the ten newest, and every action returns its `op_id`. `benchbar_app_add` and `benchbar_site_restore` take `background: true` to return the `op_id` at once instead of waiting minutes. The MCP tasks primitive is left for later (#180).
- Three new tools: `benchbar_run_plan` and `benchbar_run` for the commands that change things, and `benchbar_run_read` for `doctor`, `list-apps` and `version`. The result has the bench command's own exit code, whether it timed out and the last lines of its output, labeled as data from the bench. Agents no longer need to leave benchbar for `bench migrate`, `clear-cache` or `run-tests` (#181).
- Four MCP tools: `benchbar_site_snapshot` (no plan: it only adds a snapshot), `benchbar_site_snapshots`, and `benchbar_site_rollback_plan` with `benchbar_site_rollback`. They refuse the default site, and there is no tool to remove a snapshot (#182).
- The bench lifecycle commands decide what an agent may do: `bench forget` with its plan and token, and the plans of `bench remove` and `bench gc` read only; applying those two deletes data and refuses `--for-agent`, `mcp` and a run without a terminal. They are not MCP tools yet (#183).
- `benchbar_site_move_plan` and `benchbar_site_move` run the same plan and token, with the lease argument like the other site tools (#183).
- `benchbar_lease_take`, `benchbar_lease_renew`, `benchbar_lease_release` and `benchbar_lease_list` let an agent take a lease before long work, so another agent or the app does not restart, drop or restore the bench or site meanwhile. `benchbar_restart`, `benchbar_down` and the four apply tools take the id as `lease`. The server sets `BENCHBAR_CALLER` to the client's name and pid, so each session is its own holder, and only a lease's holder is shown its id. An agent run without `BENCHBAR_CALLER` cannot take a lease (#184).
- The MCP tool `benchbar_history` reads the history (`bench`, `since`, `limit`): what ran before the agent, and who started it. An entry from an MCP call names the tool and the client, and `mcp-calls.jsonl` now holds the `op_id` of the run a call started (#185).
- New MCP tools: `benchbar_lock_write`, `benchbar_lock_apply_plan` and `benchbar_lock_apply`, `benchbar_pull_plan` and `benchbar_pull` (a neutralised copy of a production site as a new site, never the default site), `benchbar_profile_create`, and `benchbar_profile_remove_plan` and `benchbar_profile_remove`.
- `benchbar_app_install` and `benchbar_app_update` take the CLI's own token; the server no longer derives one. `profile import`, `subscribe`, `update` and `export` stay a person's decisions.
- Eight new MCP tools close gaps with the command line: `benchbar_doctor_ack` (`check`, and `unack: true` to show a warning again), `benchbar_autostart`, `benchbar_ports_mode`, `benchbar_ports_apply` (after `benchbar_ports_plan`, only for benches benchbar knows), `benchbar_site_drop_plan` and `benchbar_site_drop`, `benchbar_scan` and `benchbar_report` (the redacted diagnostics as text, no zip) (#186).
- `benchbar_service_install_plan` and `benchbar_service_install` take `schedule` to turn the scheduler on or off (#186).
- `benchbar_site_drop_plan` and `benchbar_site_drop` refuse the default site and cannot move the default; they give the person the command (#186).
- Registering a bench, the hosts line, `console` and `db` stay a person's decisions and have no tool. The agents guide lists every command, its tool, or the reason it has none (#186).
- `benchbar pull --keep-secrets` is a person's decision now, like `benchbar listen all`: under `--for-agent`, `benchbar mcp` and `BENCHBAR_NONINTERACTIVE=1` it is refused with one line, whatever `--yes` says. In a terminal, in the Mac app and in the Windows tray it works as before.
- `benchbar site restore` and the MCP tools `benchbar_site_restore_plan` and `benchbar_site_restore` refuse a backup set from a path outside the bench's own backup folders when no person runs them, unless `--neutralise` (`neutralise: true`) is given: such a set may be a production site's, with its integrations and stored passwords live.
- When an agent is refused because more than one bench is possible and none was chosen, the JSON on stdout (`--for-agent`, `--jsonl`, and `--json` of a command that prints a `done` line) now says what to run, in `next_actions[]`: one action for each of the first five benches the refusal names, the line that was typed with `--bench-dir` and that bench's path, then `benchbar list --json`. An agent that reads only stdout no longer has `error` and no fix. When a word was left out of the line (a secret, free text), no action holds the line with `...` in it: the list action says to run the command again with the words that were typed and `--bench-dir`. The text on stderr is unchanged (#401).
- `benchbar repair` and `benchbar pull` now print JSON when more than one bench is possible and none was chosen. Before, an agent that ran `repair --for-agent` (or `--jsonl`, or `--json`) with two benches and no `--bench-dir` got text on stderr and an empty stdout. Now stdout holds one `done` line with `exit` 1, `error` and `next_actions[]`: one action for each bench, then `benchbar list --json`, as the other commands give (#405). The same holds when a lease held by another caller refuses them: one `done` line with `exit` 1 and the lease as `error`. The text on stderr is unchanged, and a run that names its bench, or has one bench, prints what it did.
- A `--background` run that is refused before it starts now ends with a `done` line on stdout under `--for-agent` and `--jsonl` (and under `--json` for a command that streams), as the same run in front does. Before, `repair --background --dry-run --for-agent`, a lease held by another caller, `up --background`, a `--background` run with `BENCHBAR_SUDO_PASSWORD`, and a detached run that was refused because another run holds the lock, printed nothing on stdout. The line has `exit` 1 and the refusal as `error`; the text on stderr is unchanged, and nothing new is written. A run that is accepted prints the same one `op_id` line as before (#410).
- The `done` line of `benchbar pull` carries `error_id` (for example `lease_held`) and `missing` where the one of `repair` does, and a `pull` that is refused for a missing input (`MARIADB_ROOT_PASSWORD`) ends with one `done` line and no second document in front of it (#410).
- `benchbar mariadb-password` is for a person at a terminal. It refuses under `--for-agent`, `BENCHBAR_NONINTERACTIVE`, `benchbar mcp` and when stdin is not a terminal, whatever `--yes` says, and no message or doc line tells an agent to run it (the install messages now say to ask the person who installed it). When the MariaDB root password is unknown (exit 2), the message tells an agent to ask the person. This stops the documented agent modes and a missing terminal. A process that runs as the same user and fakes a terminal is not stopped: these are guards against mistakes, not a boundary, as SECURITY.md says for the Keychain.
- `benchbar open --as USER --print-url` is refused under `--for-agent`, `BENCHBAR_NONINTERACTIVE=1` and `benchbar mcp`, and now also when stdin is not a terminal, unless the caller sets `BENCHBAR_NONINTERACTIVE=0` itself (the Mac app does; BenchBar for Windows does not call it). The link holds a login session. Same limit as above: a process of the same user that fakes a terminal or sets the variable is not stopped.
- `benchbar_site_add` no longer returns a generated Administrator password. It is saved in a 0600 file (`site-admin/SITE` in benchbar's state folder) and the result names that file; pass your own `admin_password` to choose one. The file is written as a new file and renamed into place, so an older file's mode never applies, and `benchbar site drop` removes it with the site.

### Sharing

- The gateway can run a room where you give out the seats: a person who joins with the code waits (up
  to 10 minutes) until you run `benchbar share assign` for them, and cannot take or change a seat
  themselves. This is how `benchbar share start` starts a room now (see New defaults);
  `--open-seats` starts one where the code lets a person take any free seat, as before. The docs and
  the start box say which of the two a room is. `benchbar share people` lists the free seats with their
  ids when someone has no seat (#159).
- A device on the Wi-Fi can no longer keep new guests out of a room by holding idle connections open: a
  connection of a device that is not in the room must send a request within 10 seconds and is closed
  60 seconds after it opened. A connection pool that stays full shows as `join_trouble` in
  `benchbar share status` (#159).
- A file that a guest uploads to the copy and that a browser could run (HTML, SVG, XML, an unknown type)
  reaches the other guests as a download with a sandbox policy, so it cannot act as a page of the copy.
  Images, PDFs, text, audio and video show as before (#159).
- The copy's hardening also takes away every role that may write a User, a Role, a Role Profile or a
  User Permission, because such a role could give itself back what the hardening removed. If a seat of
  a copy made by 0.8.3 holds such a role, `benchbar share start` refuses with the name of the role: run
  `benchbar share setup --refresh` once (#159).
- The host can read out the key of a room: `benchbar share status` and the Sharing tab of the Mac app
  and the Windows tray show "Host key" with 16 digits. A guest who joins from an invite link sees the
  same digits on the join sheet, so they can tell your room from a link that only uses its name.
  `share status --json` has them as `host_key` (#159).
- A guest who waits for a seat keeps their place for 10 minutes. When the room is full, the next
  person who joins takes the place of whoever has waited longest, if that is more than 2 minutes, so
  waiting devices cannot keep a room full. `benchbar share remove ID` puts out somebody you do not
  know (#159).
- `benchbar share start --json` says who gives out the seats in its done line (`seat_mode`) (#159).
- `benchbar labs off lan-rooms` can be finished: `lan-guard remove`, `lan-guard status`, `share stop`,
  `share status` and `share teardown` now run while the Lab is off. Before, the warning of `labs off`
  named `benchbar lan-guard remove`, and that command then refused with "is an experiment and it is off" (#159).
- `benchbar lan-guard remove` also takes node out of the macOS firewall's allowed apps when
  `lan-guard allow-node` added it, with the same password. `allow-node` now says that the entry lets
  every script this node runs accept connections, records what it added, and removes the entry of an
  older node after a Homebrew upgrade. An entry from 0.8.3 or older has no record: `lan-guard remove`
  prints the command that takes it out (#159).
- After `benchbar share extend`, people in the room stay signed in. Before, their browser dropped the
  sign-in cookie at the old deadline (#159).
- The room's activity log names a seat by its id, not by the e-mail address of the seat's user
  (`benchbar share log` shows the seat's name). A day's file stops at 16 MB, and files older than 14 days
  are deleted when a share ends and when `share log` reads them, not only at the next start (#159).
- A room no longer tells the name of the site you copied to every device on the network: the Bonjour
  record and the room's greeting carry the room's label and your Mac's name only. A person sees the
  site's name once they are in the room (#159).
- A `benchbar lan-guard install` that fails after it turned pf on now keeps the pf token, so
  `lan-guard remove` turns pf off again. Before, pf stayed enabled until the next restart (#159).
- A node under a folder like `/tmp` (mode 1777) is no longer refused by the share checks because of the
  folder's group write bit: the sticky bit covers it (#159).
- `benchbar lan-guard remove` gives back the pf reference of an install that failed, also when the
  guard's two files are gone and it reads "not installed". Before, pf stayed enabled until the next
  restart (#159).
- `benchbar lan-guard allow-node` records the firewall entry before it asks for your password, so an
  entry is never left behind without `lan-guard remove` knowing of it (#159).
- `benchbar share people --json` lists every seat of the room (`seats`: id, name, roles, and who holds
  it or null), and it and `benchbar share status --json` say who gives out the seats (`seat_mode`:
  `host` or `open`). The apps use both to give a waiting guest a seat (#159).
- `benchbar share join` joins a colleague's room from a terminal on macOS, Linux and
  Windows (WSL): with the host's address and the room code, or with an invite link.
  It shows the host key before you type the code, waits for your seat and opens the
  room on a localhost address of your own computer (#174).
- `benchbar share joined` lists the rooms this computer joined. `benchbar share leave`
  gives the seat back, and `benchbar share forget` also deletes this computer's key
  for that host.
- The room code and an invite link are never arguments of a command, so they stay out
  of the shell's history. Only a person runs these commands: an agent is refused.
- `benchbar share join --host-key HEX` joins only if the host shows that key, for a
  caller that looked at the room first (`--dry-run --json`, `host_pin`). Another key
  ends the run with exit code 3, before any request.
- `share leave` and `share forget` also work while the `lan-rooms` Lab is off. The room
  code and the invite link are not shown while you type them. `benchbar history` masks a
  room code passed to `share join` by mistake, also when it is typed in parts, as the host
  prints it (`482 913` without quotes) or with dashes.
- The Windows tray can join a room: on the Sharing tab, "Join a room..." takes the
  host's address, shows the room and the 16 digits of the host's key, and asks for the
  room code only after that. It waits for the seat where the host gives them out, with
  a Cancel, and lists the rooms this computer joined with Open, Leave and Forget
  (Forget asks first). The room code goes to the command line tool on its standard
  input and is never saved (#174).
- The `lan-rooms` lab now lists Linux. `share status` reads the nftables guard on Linux, and the two checks that were the Mac's (the firewall list for node, the Local Network message) say what applies on Linux.
- On WSL a room needs mirrored networking. `share preflight`, `share start` and `share invite` refuse on NAT (the room's address is private to the Windows PC, so the Wi-Fi cannot reach it) and say how to switch; on mirrored they warn which Hyper-V firewall rule lets the room's port in.
- The runner's log and its "may not list this room" note name the advertiser it runs (`avahi-publish` on Linux) instead of Bonjour, and the room's messages say "this computer" where they said "this Mac" on Linux.
- `benchbar share joined` also works while the `lan-rooms` Lab is off, as `share leave` and `share forget` do: with two rooms they name it for the room's id (#353).
- `benchbar share leave` no longer says that a room's local address is closed while its forwarder still runs and is only slow to answer, and it never ends a process other than that forwarder.
- A second `benchbar share join` to the same host at the same moment no longer loses this computer's key when the first one fails. A join that cannot stop the forwarder of the room that host had before now says so, in place of showing that room's address.
- A program that opens connections to a room's local address and sends nothing no longer keeps a browser out for 30 seconds.
- A `benchbar share` command that waits for another one now waits until a lock left by a killed command frees itself, in place of saying "Another benchbar share command is at work".

### New defaults

- The web server and socketio of a bench now listen on 127.0.0.1 only, on macOS, Linux and WSL. Until now `bench serve` and socketio listened on every interface (Frappe's own default), with the developer debugger on, so on a coffee shop Wi-Fi or a server with a public address anyone who knew the site name could reach the dev server. Redis and MariaDB were already local.
- To go back, run `benchbar listen all` (then `benchbar restart`). It is kept per bench, `repair` and `service` keep it, `benchbar listen local` undoes it, and `benchbar listen` says which one a bench has. `status --json` has a new `listen` field.
- `benchbar doctor` has a new check, `bench_listen`: it warns when a bench is set to `all`, or when the web or socketio port listens on a network address although the bench is set to `local` (for example a bench that was started before the update), or when a stopped bench still has the old `Procfile.lean`, and names the fix. A Python realtime server (`socketio_backend: python`) is reported as not covered yet. The `procfile` check also covers the two small files in `config/benchbar-listen` that start the web and socketio lines.
- The share gateway of a room (the lan-rooms experiment) listens on this Mac's Wi-Fi address only, not on every interface, so a VPN, a hotspot or an Ethernet port of the Mac does not see port 8443. If the Mac changes network during a room, the room ends with a message that says so.
- Upgrade: after the update each bench shows `Procfile.lean is outdated` once. Run `benchbar repair` (or `benchbar service`) and then `benchbar restart`; until the restart the running bench keeps listening on every interface and doctor says so. Reaching a bench by the address of the computer, from a phone or another PC, now needs `benchbar listen all`. On Windows, a browser still opens `http://<site>.localhost:8000` through WSL's localhost forwarding.
- `benchbar pull` now neutralises the copy. After the restore and before `bench migrate`, it switches off what could reach production or act as it: email accounts, Email Queue rows not yet sent, webhooks and their logs, notifications, auto email reports, auto repeats, social logins, OAuth clients and tokens, Connected App tokens, Integration Requests, Google, Dropbox, S3, LDAP and push settings, payment gateway keys, Slack and SMS gateway URLs, API keys, and the scheduled jobs and server scripts that call out. Every stored password (the `__Auth` table, all `Password` fields) is deleted, except the Administrator login. The output and the `done` line (`neutralised`) say how many of each. Customer data is not scrubbed. The pull reference lists every part.
- The neutralise list also blanks webhook URLs and header values (not only switched off), switches off v16 Automation Flows, blanks the keys of ERPNext Video Settings, Currency Exchange Settings, Email Account, GoCardless, PayPal (the signature is a plain field), M-Pesa (security credential) and Bank (Plaid access token), clears the Website Settings Google Analytics id, and stops the Razorpay capture job and the v16 knowledge sync job. A doctype or field the site lacks is skipped. Without `ADMIN_PASSWORD`, production's Administrator password works on the copy, and a step that fails between the restore and the neutralise step now says the copy still holds production's secrets.
- Switch back with `--keep-secrets`: the copy then keeps production's integrations and stored passwords as 0.8 did (email is still muted and the scheduler paused). Upgrade note: a script that pulls and then relies on production's SMTP, S3 or API credentials in the copy must add `--keep-secrets`, and a pull that was already made keeps what it has until you pull again with `--replace`. The `decrypt` counts of `pull --json` are 0 on a neutralised copy.
- The room copy of `benchbar share setup` runs the same neutralisation, so it now also turns off LDAP, SMS, Google, Dropbox, S3 and payment settings and clears every stored password. It is one list in `lib/frappe-local/neutralise.sh`, so the two cannot drift.
- benchbar refuses to run as root or with `sudo`. A `sudo benchbar repair` left root owned files in your state folder, logs and bench, and the next normal run then failed on them. It asks for `sudo` itself where a step needs it.
  If an earlier run with `sudo` left such files, give them back: `sudo chown -R $USER ~/.local/state/benchbar`.
  With `--json`, `--jsonl` or `--for-agent` the refusal is JSON (exit 64, `error_id` `root_refused`). A WSL distro whose default user is `root` gets it: create a user and make it the default, see the Windows page.
- A command that changes things (`up`, `down`, `restart`, `repair`, `service` and the like) on a bench it found on its own now says which one: `benchbar: acting on PATH (auto-detected ...)`. With `--for-agent` or `BENCHBAR_NONINTERACTIVE=1` and more than one bench known, it stops and lists them: pass `--bench-dir`.
- An option a command does not take is now an error: `benchbar repair --dry-rn --yes` stops with exit 64 (`EX_USAGE`; exit 2 stays "the MariaDB root password is unknown"), names the option and the command's usage line, and changes nothing. Before, the option was ignored and the command ran for real. A flag that needs a value (`--bench-dir`, `--site`) also stops with 64 when the value is missing, or when the next word is another option. With `--json` or `--for-agent` the refusal is JSON on stdout (`error_id` `unknown_flag` or `missing_value`, `error`, `fix`).
  To switch back, set `BENCHBAR_LENIENT_FLAGS=1`: an unknown option is then a warning on stderr and the command runs, as in 0.8; it does not cover a missing value. If a script of yours passes options a command never read, remove them, or set the variable for now.
- The service files of a bench are new in this release: after you update, `benchbar repair` writes the new LaunchAgent (Mac) or systemd unit (Linux and WSL) once, which restarts a running bench. Until then `benchbar doctor` says the agent is outdated.
- You give out the seats of a room. A person who joins with the room code now waits until you give
  them a seat (`benchbar share assign`, **Give a Seat** in the Mac app, **Give this seat** in the
  Windows tray); before, the code let anyone take any free seat, the most privileged one included.
  The start of a room, `share people`, `share status` and both apps say that guests wait for you.
  To go back: `benchbar share start --open-seats`, or turn off **I give out the seats** next to
  Start. A notice says this once after the update, if you have the Rooms Lab on or set up sharing
  before (#159).
- A bench set up before 0.9.0 now moves to 127.0.0.1 at its next `benchbar up` or `benchbar restart`, without a `benchbar repair` first: both write `Procfile.lean` and its two listen files again when they are older (the old file goes to the backups), and say so in one warning line (in `warnings[]` under `--for-agent`). A bench set to `benchbar listen all` is not rewritten, and neither is a `Procfile.lean` that benchbar did not write. `benchbar up` on a bench that already runs changes nothing and says to run `benchbar restart`.
- Every new default of 0.9.0 now has a switch back, an upgrade note and a notice that shows once after the update. The first command you type in a terminal after updating from 0.8 or older prints the notices on stderr (not for `--json`, `--for-agent`, `benchbar mcp` or `BENCHBAR_NONINTERACTIVE=1`, and not after a fresh install). The three that apply to everyone are: the bench listens on 127.0.0.1 only (switch back: `benchbar listen all`, `benchbar listen local` undoes it), an option a command does not take is an error with exit 64 (switch back: `BENCHBAR_LENIENT_FLAGS=1`), and `benchbar pull` neutralises the copy (switch back: `--keep-secrets`). [What's new](https://benchbar.akashmishra.com/whats-new/) lists each one.
- After the update, run `benchbar repair` once per bench: it rewrites the service files (`Procfile.lean`, the runner and the agent) and may restart a running bench itself. If it did not, run `benchbar restart`.

### Docs

- New [Features](docs/features.md) page: every feature by surface (command line tool, Mac app, Windows, MCP) with its platform and the version it came in (the first CHANGELOG heading that has it), Linux marked from 0.8.0, and the Labs marked. The home page and the README link to it.
- The docs sidebar has seven groups: Start, Guides, Concepts, Reference, App, Windows and For contributors. The Labs reference is in it now. Doctor checks moved to Reference, Runners to App and Troubleshooting to Guides. No URL changed.
- Two Concepts pages: [Port blocks](docs/concepts/port-blocks.md) and [How sharing keeps your bench safe](docs/concepts/sharing-safety.md), moved out of the benches guide and the share reference.
- Testing, Releasing and Decisions are under For contributors. Decisions and Releasing no longer show in the site search.
- The Mac app page describes the Sharing tab, On your network and the Labs list, and the energy cost of both.
- The JSON reference says how strings and numbers are written (valid UTF-8, escapes, `null` for no value, integers only), that streams are many lines, and that `ports apply --json` streams. It adds `users`, `share users`, `share start`, `share extend`, `share stop`, `share devices`, `share revoke`, `lan-guard remove` and `lan-guard allow-node` (#150).
- The profile header no longer says that nothing from a profile runs: reading one does not, installing one does (#153).
- The doctor guide describes the dead agent check, the agents guide the keyed and expiring plan tokens, the sites guide the service limits, and the troubleshooting page says plainly that wkhtmltopdf has no Apple Silicon build.
- The install guide has a supported platforms table (Intel Macs are written for but not verified, macOS 14 for the app, shells), and the Uninstall section lists what stays behind: the hosts block, apt packages, uv and fnm, and the app's login item. A check on a real Intel Mac is dropped from this release and stays on the roadmap.
- The docs check that a page names no `benchbar_*` MCP tool the server lacks now reads every page under `docs/` and `AGENTS.md`.
- `BENCHBAR_APP_PID` is in the configuration reference, and the agents guide, AGENTS.md and the app page say what the person guard stops and what it does not (#161).
- The custom runner guide names the real button (**Show Folder**) and the real top speed (30 frames per second) (#164).
- The Windows guide says how the tray polls while every bench is stopped and that the install passwords stay in the child's environment for up to 90 minutes (#167).
- Three guides for the features that had only a reference page: sharing a site on your network (rooms, and joining one), Labs, and Quick Switch. The Features page links each of them.
- The testing page is a guide for testers now. The contributor part of it (choosing and timing the tests) moved to CONTRIBUTING.
- New pages: Glossary, FAQ, Update and migrate, Uninstall, a start page each for macOS and Linux, and a page that compares BenchBar with plain `bench start` and Docker. The Install page keeps a short pointer where Updating and Uninstall were, so old links still work (#169).
- The site sidebar is grouped as Start, Platforms, Guides, Concepts, Reference, Help and For contributors.
- `benchbar docs` has more topics: `macos`, `linux`, `windows`, `upgrade`, `uninstall`, `faq`, `glossary`, `features`, `share`, `labs`, `quick-switch` and `url-scheme`.
- The Windows page is shorter: the tray flyout, the BenchBar window, settings, `benchbar://` links and the cost of the tray moved to a page of their own, The BenchBar tray on Windows. Links to those sections need the new address (`/windows-tray/`) (#169).
- The Glossary is linked from the first use of bench, and `frappe-mac` is explained as the old name of `benchbar` where it first appears.
- The doctor checks are on their own pages under `reference/doctor/`, grouped as system, bench, service and site, with an index at `/reference/doctor-checks/`. `/guides/doctor-and-repair/` is now the guide to reading the report and its flags. The links that the CLI and the apps print, such as `/guides/doctor-and-repair/#env_python`, still open the check at its new page (#169).
- The JSON schema page is split into one page per command family under `reference/json/`, so a page is short enough to read. `/json-schema/` stays as the overview with the rules for readers, the done fields and the result envelope, and a link to an old heading of it, such as `/json-schema/#benchbar-doctor---json`, still opens the new page at the same anchor (#169).
- `tests/test-docs.sh` now checks every docs address that the CLI, the Mac app, the tray, the installers and the README use: the page and the heading must exist (#169).
- The Decisions and Releasing pages moved out of the docs site to `maintainers/` in the repository, so a site search finds only user pages. The old addresses `/decisions/` and `/releasing/` open the files on GitHub. `benchbar docs decisions` is gone (#169).
- The CLI reference tables (every command's flags, what it needs and whether it changes things) and the MCP tool table are generated from the code, so they list all 20 MCP tools and every flag. `tests/test-docs.sh` fails when they drift.
- Drift fixed: Labs came in 0.8.2 (the `since` field of `labs list --json` says so now), the `sudo` list of the index page and SECURITY.md has all its steps, `BENCHBAR_SUDO=env` is in the configuration page, runners play at most 30 frames per second, `--help` says macOS and Linux, ROADMAP no longer lists `uninstall-service --bench-dir`, the quick start has the Linux site, the sites guide says that `bench backup` prunes old backups, and the install page lists what `install` leaves behind.
- The site's "Edit page" link opens `next-release`, where pull requests go. The Docs workflow checks the external links once a week. The pull request template and CONTRIBUTING have boxes for docs, the features page, the CHANGELOG, DECISIONS and tests, and CONTRIBUTING says what CI does with a pull request.
- The [Features](docs/features.md) page has a row for every command and every MCP tool: `op` and `--background`, `stats`, `history`, `listen` and the 127.0.0.1 default, verified downloads, `where`, `docs` and the newer MCP tools. Rooms are listed once, for macOS and Linux, and the Windows tray has its Sharing tab.
- [What's new](docs/whats-new.md) for 0.9.0 lists the new commands, the agent tools, rooms on Linux and Windows, and what the Mac app and the Windows tray gained.
- Small facts corrected: the share guide says where rooms work on Linux and Windows, the Linux install line is the strict `curl --proto '=https' --tlsv1.2 -fsSL` one on every page, PDF printing on Linux needs x86_64 or arm64, and the Windows page no longer describes a Microsoft Store install.
- New [What's new](docs/whats-new.md) page for users: one section per release from 0.8.0, and the 0.9.0 upgrade notes (the bench listens on 127.0.0.1, unknown options are errors, `pull` neutralizes the copy, run `benchbar repair` once after you update).
- New [First run problems](docs/first-run-problems.md) page: the symptom, the cause, what 0.9.0 changed and the workaround for 0.8.x, for `uv` missing on a Mac, the MariaDB warning on Linux, no systemd user bus, a failed install step that exited with 0, and a dev server open to the network. The quick start has one block per system (macOS, Linux, Windows) with what you need, the install command and the site address, and Linux has one install recipe.
- New [Privacy](docs/privacy.md) page: what a page view and the three events send, how to opt out (a content blocker first, Do Not Track), and that the programs send no usage data. The docs site no longer sends the query string of a page.
- The Mac app (About pane, Help menu), the Windows tray's About window and the GitHub release notes link to the [What's new](docs/whats-new.md) page, not to `CHANGELOG.md`.
- Titles, descriptions and the social image say "macOS, Linux and Windows (WSL)", not macOS only. The README no longer repeats the release history, and the ROADMAP lists what 0.9.0 delivers and plans, and what it dropped: a Microsoft Store submission, a dedicated VM runner and a check on a real Intel Mac.
- SECURITY.md says what a report can break in sharing, Labs, Open as and the MCP tools that change things, and lists the guest identity in the Keychain.
- `docs/images/manifest.tsv` lists every image with the page that uses it, what makes it and its status.
- The documentation site has a "Report a problem with this page" link in the footer. It opens a new "Docs problem" issue form with the page address filled in.
- Troubleshooting has a Known issues section for bugs a test pass found and a release has not fixed yet.
- The roadmap says plainly that Windows binaries stay unsigned (SignPath declined on 2026-11-13), lists what 0.9.0 dropped (the Microsoft Store submission, a runner VM, a check on a real Intel Mac) and gives each planned item its issue number.
- Troubleshooting lists four known issues with their workarounds or issue links: two runs at once on a system with uutils `mkdir`, one keepalive at a time on Windows, the unsigned Windows programs, and the unchecked Intel Mac.
- A SUPPORT.md says where to ask a question, report a bug or a docs problem, and that a new issue gets a first reply within two days.
- `docs/json-schema.md` says the schema file is the source of truth and lists its definitions (#173).
- The Windows guide says that the BenchBar window has a Labs page, and the features table lists it (#174).
- The Windows guide and the URL scheme page say that Windows supports `benchbar://` links, and the features table lists it (#174).
- The Windows guide and the features table describe Open as in the Sites tab (#174).
- The Windows guide and the features table describe Quick Switch and pinned users (#174).
- The Windows guide describes the Sharing tab and says why joining a room is not there (#174).
- The Windows guide describes the Add Another App button and the banner for unfinished updates and adds (#175).
- The Windows guide describes the Profile list of the wizard's New Bench page (#175).
- The install guide has a Homebrew on Linux section.
- The install guide has "Profiles on Linux" and "Crash notifications on Linux" sections, and the features page lists both.
- The new reference page `run` lists the allowed commands, what each one needs and the exit codes. The agents guide and `AGENTS.md` tell an agent to use `benchbar run` and not raw `bench` (#181).
- The sites guide has a section on snapshots and rollback, and the agents guide on saving a site before a risky change (#182).
- A reference page for `bench` and a section on retiring a bench in the benches and sites guide (#183).
- A new `lease` reference page, a Leases section in the agents guide and in `AGENTS.md`, and the `leases` field of `status --json` in the JSON reference. The Mac app and the Windows tray do not show leases yet (#184).
- The agents guide has a parity table: each command, the MCP tool that covers it, or the safety reason it has none (#186).
- AGENTS.md says that v16-lts is supported on Linux too (#293).
- The upgrade page says that an agent without a runner is a failure in 0.9, and why a plan for one bench can name another bench's agent (#440).

### For contributors

- The Claude Code hooks in `.claude/` are tighter and tested. `guard-rm.sh` now also blocks `rm -r` without `-f`, a delete behind backticks or `$(`, `\rm`, a command substitution as the target of a delete, `git clean`, `git reset --hard`, `find -delete`, `rsync --delete`, text with a delete piped to `sh` or `bash` and an interpreter one liner that deletes, and `~/.benchbar` counts only for its logs. `guard-writes.sh` also blocks `gh` writes to other repositories (also with `-R` or `GH_REPO` before the verb, and `--org` on `gh secret` and `gh variable`), and no longer reads an awk `-F` after a pipe as a body flag. `.claude/settings.json` asks before `git push`, `git tag`, `gh pr merge`, `gh run rerun`, `gh release`, `gh repo delete|archive|rename|edit`, a `gh api` merge or ref delete and `sudo`, denies `bench update`, `bench restore` and `mariadb` or `mysql` as root, and names no Windows user. Under a bypass mode `ask` does nothing and the hooks do not cover push, tag or merge by design. `tests/test-guards.sh` runs a table of allowed and blocked lines against both hooks.
- The signing, notarization, Sparkle and Homebrew tap secrets now live in a `release` environment that accepts only `v*` tags and waits for the maintainer, so a branch or pull request run cannot reach the release keys.
- A `v*` tag build with a missing signing secret fails instead of producing an unsigned release; the ad hoc build is only for a manual run with the `adhoc` input.
- The certificate is deleted from the runner right after the build, the notary key and the Sparkle key are written to disk only around the one command that uses each, and `.github/CODEOWNERS` names the maintainer on the release code and the installers.
- The Homebrew tap workflow opens the tap pull request and stops: you read it and merge it. It no longer turns on auto-merge.
- A published release is never edited by a workflow: the draft steps fail on one, and on a draft they delete a file of the same name before uploading, so no `--clobber` is left. An ad hoc run on a `v*` tag is refused.
- A push to `next-release` cancels the push run of the tree before it, since every pull request already passed CI on its merge result; a push to `main` is never cancelled (CI-12). `maintainers/releasing.md` has a hotfix path for the released version while `next-release` holds unfinished work (OPS-10).
- A pull request now adds a fragment, `changelog.d/<issue>-<slug>.md`, instead of editing `## Unreleased` in `CHANGELOG.md`, so pull requests no longer conflict on that block. The release step folds the fragments into `CHANGELOG.md` with `scripts/changelog-fold.sh` (`--check` validates them, `--print` shows the result). The format is in `changelog.d/README.md` (#132).
- A release now moves `main` to the head of `next-release` by a fast forward instead of a new squash commit, so `main` is the very commit CI passed and nothing is merged back. `auto-tag.yml` no longer pushes a branch, and a push to `main` that keeps an already tagged version fails when it changes more than docs (#132).
- One version source: `scripts/bump-version.sh X.Y.Z` sets the version in every place (benchbar, `macos/project.yml`, the bug report forms, the changelog heading and the tray fixtures), and `scripts/check-version.sh` is the one check that `auto-tag.yml`, `release.yml` and a new test run. The version pattern in the three release workflows is strict: `1.2.3 --draft` no longer passes (#132).
- The signed release job no longer runs the whole test suite again, which took 45 of its 52 minutes: it checks that the CI result of the tagged commit is green (`scripts/release-ci-gate.sh`) and builds. A docs only commit runs no tests, so the check also needs a green result on the nearest commit that changed code (#132).
- `scripts/release-promote.sh` cuts a release: it checks that `main` is an ancestor of `next-release`, the version, the tag and CI, shows the plan and fast forwards `main` (`--dry-run`, `--yes`) (#132).
- `maintainers/releasing.md` has a runbook for a failed release run, a bad published release (mark it a pre-release, revert the tap, ship the next patch) and a leaked key (what to revoke and replace for each secret), and a checklist that says when a release candidate is required and what its live QA covers (#132).
- The Windows tray's NuGet packages are locked: each project commits a `packages.lock.json`, and the tray build and release restore with `-p:RestoreLockedMode=true`, so a changed package fails the build. To update one, edit `Directory.Packages.props` and run `dotnet restore --force-evaluate` in `windows/tray` (#133).
- Every GitHub Action is pinned to a full commit, with its version in a comment. The build tools (XcodeGen, shellcheck, actionlint, zizmor) are installed at a pinned version after a sha256 check, and the Homebrew caches are gone from the app and release jobs. Xcode is `26.6`, not "latest".
- The app's Swift packages are pinned by a committed `macos/Package.resolved`, which the build installs and checks, so a release never builds with a newer Sparkle than the one that was tested.
- Dependabot now covers Go (the Windows shim), NuGet and the .NET SDK (the tray), the Swift packages and the Actions inside `.github/actions`, waits a week after a release, and targets `next-release`.
- A `workflows` job runs actionlint and zizmor on `.github/` and fails on any finding. Every job has a timeout. The bash 3.2 test image is pinned by digest.
- The shim is built with Go 1.27.4 (1.23 no longer got security fixes), `golang.org/x/sys` is updated, and the `shim` job runs `govulncheck`.
- The two pins are `FL_PIN_FRAPPE_BENCH` and `FL_PIN_YARN` in `lib/frappe-local/ui.sh`. `maintainers/releasing.md` says how to move them, and `tests/test-tool-pins.sh` fails when a pin is not an exact version, is older than a profile's `bench_min`, or an install line names no version.
- `windows/msix` holds the Microsoft Store (MSIX) package of BenchBar for Windows: the manifest, `build-msix.ps1` (a test package for sideloading, or the unsigned Store bundle and `.msixupload` for x64 and arm64) and the logos. The `MSIX package` workflow builds it on pull requests that touch the folder, the tray or the shim. It is not published and not submitted to the Store in 0.9.0.
- The dormant SignPath signing steps, the 6 hour package timeout and the `SIGNING_REQUIRED` gate are gone from the Windows release workflow. The signature record that feeds `README.txt` and the release notes stays.
- `tests/run-tests.sh` fails a test that printed an "unbound variable" error even when bash 3.2 exited 0, runs a failed test once more on CI and prints `FLAKY: NAME` with the first failure when it passes, lists the tests that skipped themselves, and fails a test named in `NO_SKIP` that skips. A flake is shown in the run's summary, as an annotation and a table on GitHub, and `STRICT_FLAKY=1` fails the run for it (#138).
- A new test, `test-suite-hygiene`, checks that every mock in `tests/mocks/bin` is mode 100755 in git, that ending a sudo session is quick, and the run-tests.sh guards above (#138).
- `test-share-run` waits on a sign of life from the runner instead of a fixed number of seconds, and `test-services-served` takes its ports below the system's ephemeral range (#138).
- The runners' timing and log settings (`BENCHBAR_PING_TRIES`, `BENCHBAR_HEARTBEAT_EVERY`, `BENCHBAR_STATE_LOG`, `BENCHBAR_SHARE_POLL` and the others) and the Linux file settings `FL_PROC_DIR`, `FL_PROC_VERSION`, `FL_OS_RELEASE` and `FL_USER_RUN_BASE` count only when `FL_TESTING=1`. A service run ignores them (#142).
- Removed functions nothing called (`fl_step_run`, `fl_capture`, `fl_retry`, `fl_ports_json`, `fl_lab_table`, `fl_steps_counts`, `fl_formula_disable_days`). CONTRIBUTING.md lists the old names (`frappe-mac`, `frappe-local`) that stay on purpose and until when.
- Counts, durations, decimals and dates in the Mac app go through `Wording.swift` and the String Catalog; `WordingTests` pins the English and German forms (#164).
- `CatalogueKeysTests` fails when a `String(localized: "...")` key in the Mac app sources is missing from `Localizable.xcstrings` (#164).
- `CatalogueKeysTests` also compares the type of an interpolation with its catalogue key where the argument is plainly an `Int` or a `String`; closure parameters and properties it cannot type (#164).
- The Mac app's tests wait for a condition with a deadline instead of fixed sleeps (file watcher, log tailer, speed loop, the CPU probe), and the clock conversion test no longer depends on machine speed. CI sets `BENCHBAR_REQUIRE_INTEROP`, so the Swift to Node share interop tests fail when node is missing instead of being skipped. They also work again with a node that prints a TAP header on stdout (UI-19, part of #164).
- The Mac snapshot tests compare each render with a reference image and fail when a view changes (also a single status dot of the wrong colour), a missing reference fails on a pull request, and the Snapshots workflow runs on every pull request that changes `macos/`. A selected row, the page tabs and the status dots now render like the real window (#164, #43).
- The Windows only code of `benchbar.exe` (registry, PATH, job object, named mutex, the elevation call, machine architecture) now has unit tests that run on a Windows runner and on a Windows Arm64 runner, where a smoke run of the arm64 `benchbar.exe` also runs.
- The real WSL tests also check newline, carriage return and tab in arguments, a command line of about 32 KB and 1 MB of binary stdin.
- The tray tests no longer wait on the real clock: a gate or the fake clock ends each poll, so the poller tests are stable on slow runners (#167).
- `test-docs` fails when a top level command or an MCP tool is named in no row of `docs/features.md`, and when a table there has the same feature twice. It reads the version of What's new from `FL_VERSION`: "(coming)" is refused on a version that is released.
- A squash merge title is a plain imperative sentence ending in the pull request number, with no AI trailers (CONTRIBUTING.md, AGENTS.md).
- The bug form asks for the platform (macOS, Linux or Windows beta), and `.claude/TASKS-*.md` working notes are ignored by git.
- maintainers/releasing.md says what a second person needs to cut a release and where a bug found by a test pass is written down.
- A "PR text" check fails a pull request whose title has an em or en dash, or whose title, description or commits carry a tool trailer (a Co-Authored-By for a tool or bot, a "Generated with" line). CONTRIBUTING.md has the rule and the failure message points to it.
- A new issue from the bug form gets the label of its Platform: `platform:macos`, `platform:linux` or `windows`.
- `schema/benchbar.schema.json` is the one JSON Schema of the CLI's JSON. `tests/test-json-schema.sh` checks that every recorded fixture of the Mac app and the Windows tray fits it, that what the CLI prints fits it, and that the Swift models, the tray's C# models and the MCP server read only fields it has. A pull request that adds a field adds it to the schema too (#173).
- `scripts/release-notes.sh` keeps the notes under GitHub's limit of 125,000 characters: longer notes stop at a whole entry and link to the full list at the tag. The draft step of 0.9.0-rc.1 failed on notes of 138,000 bytes (#433).
- The Windows block that `release-windows.yml` adds to the release notes is headed "Install on Windows": the notes of 0.9.0-rc.2 showed "Windows" twice, the changelog section and the block (#437).
- No mocked test asks GitHub any more: the git mock answers the install phase's check of the Frappe and ERPNext refs. A GitHub hiccup failed two macOS shards of a push run on `next-release` (#438).

## 0.8.3 - 2026-11-17

0.8.3 is a fix pass for Windows from a full review and a live test on a
Windows 11 PC. Getting from nothing to a running bench has fewer dead ends, and the
installer, `benchbar.exe`, the tray and the command line tool in WSL say
what is wrong and how to fix it.

### Windows installer

- The installer stops before it writes anything when Smart App Control is on, and says what to do. It also stops early in Constrained Language Mode.
- It removes the "downloaded from the internet" mark from the files it installs, so a zip install no longer shows "The publisher could not be verified" at every start.
- A first install adds a Start menu shortcut, offers to install the .NET 10 Desktop Runtime with winget, starts the tray and ends with the next step.
- It finds the newest release that has a Windows zip, works through a proxy, and still works when GitHub's API is rate limited.
- When a security product removes a file, it says so and names Windows Security > Protection history.
- `install.ps1 -Uninstall` removes BenchBar for Windows: tray, keepalive task, shortcuts, PATH entry and files. It never touches WSL, your distro or your benches.

### benchbar.exe

- Upgrading `benchbar.exe` now also updates the command line tool inside WSL: `setup check` and `doctor` show when the two releases differ, and `setup run cli_install` brings the tool up to date.
- A Docker Desktop, Rancher Desktop or Podman distro is never picked on its own. If your WSL default is one of them, BenchBar uses your one other distro, or asks you to choose with `benchbar.exe adopt-distro NAME`.
- Setup checks that the distro is Ubuntu 24.04 before anything is installed. If you already have one Ubuntu 24.04 distro, setup uses it and does not install a second one.
- Commands that talk to WSL no longer hang for good when `wsl.exe` does not answer. They stop with a message and the fix.
- A failed WSL install shows its error code with advice: virtualization off in the firmware, network or proxy, a policy or a stopped service.
- A failed download of the installer says why, and your Windows proxy settings are passed into WSL.
- `benchbar.exe adopt C:\path` and other drive and `\\wsl.localhost` paths now work as arguments.
- `benchbar.exe path remove` takes the install folder out of your user PATH.
- `doctor` warns about WSL networking settings that stop a site opening at `localhost`, a keepalive task that runs an old copy, a tray that Windows has turned off at logon, and files a security product may have removed.
- `setup` needs Windows 10 22H2 or later, tells you to choose Restart (not Shut down) when a restart is needed, and can convert a WSL 1 distro (`setup run distro_wsl2`).
- A `config.json` written by Windows PowerShell (UTF-16) is read, and a broken file names its path and the fix.
- `benchbar.exe` has a version resource: company, product, description and version.

### Updating on Windows

- `benchbar.exe self-update` updates BenchBar for Windows in one step: `benchbar.exe`, the tray app and the BenchBar CLI in WSL, all to the same release. It shows the plan, asks once (`--yes` skips the question), runs the one line installer for you and ends with one line for each part.
- `benchbar.exe self-update --check` shows the version you have, the newest release and the CLI in WSL, and changes nothing. `--json` gives the same as one JSON document.
- A keepalive task moves to the new `benchbar.exe` after an update, so the old program does not keep running.
- Running the installer over an existing install is an update: it no longer adds a Startup shortcut or opens the setup again, and it ends with the version it updated from and to. A first install says plainly to open "BenchBar" from the Start menu.
- When the CLI in WSL is newer than `benchbar.exe`, `doctor` and `setup check` now name `benchbar.exe self-update` as the fix.
- The tray has Update Now in the BenchBar window, the flyout, the tray menu (Update to X) and About. It runs the update in its own window, which stays open with the result. Copy Update Line is still there under Other Ways.
- After an update, BenchBar says "BenchBar was updated to X" once, with a What's New link.
- The installer now replaces the files all or nothing. When one file cannot be replaced (a program holds it open), it puts every old file back, names the file and says that nothing was changed, and a tray app it closed starts again. Before, such an update could leave a new `benchbar.exe` next to old tray files. `self-update` then shows the installer's error, says when nothing was changed and gives the command to try again.
- The first time a BenchBar window closes, a notification says BenchBar is still running near the clock and can be opened from the Start menu.

### Windows tray

- The PC stays awake while a setup or install runs.
- The setup wizard opens on a PC that has WSL but no usable Ubuntu distro, comes to the front when BenchBar opens it, resumes in the right flow after a restart, and names the Linux user it will create.
- A notice says when `benchbar.exe` and the tray are different versions, and the flyout shows the running version. An unreadable answer from `benchbar.exe` names a version mismatch as the likely cause.
- A setup step the tray does not know yet is shown and can be run.
- Stop or a timeout during an install waits for the old run to end before the next try.
- A notice appears when BenchBar closed unexpectedly last time, with Report a Bug.
- The update notice appears only when the Windows download exists, and copies the one line installer for PowerShell.
- "Open BenchBar at logon" shows off when Windows has switched the startup entry off, and turning it on clears that.
- The flyout opens on the monitor you clicked. Polling slows down while the window is minimized or in the background.
- A new site's Administrator password needs at least 8 characters, no password may hold a line break, and passwords are hidden in log lines in every form.
- Clearer messages when `benchbar.exe` is missing, blocked by Smart App Control, or access is denied.
- Red and amber text are darker, and high contrast uses system colors.

### Linux and WSL

- `install` checks before it asks for sudo: systemd running, ports held by Windows programs, github.com reachable, and a bench folder on the Windows drive (refused unless `--allow-windows-fs`). Low WSL memory, low Windows disk space and unreachable package hosts show as warnings in the plan.
- A bench init that was stopped or timed out, with no site and no app of your own, is moved aside and started again by the next install. `BENCH_INIT_TIMEOUT_SECONDS` sets how long init may run, and init now reports progress in the JSON stream.
- apt runs without questions, waits for another apt's lock, and keeps your proxy. Package downloads retry on a slow network.
- `install` turns on lingering for your user, and says clearly when the systemd user manager is not reachable.
- PDF printing now works on arm64 Linux. Other architectures get a warning.
- `doctor --prerequisites` warns about too few file watchers. A password with a line break is refused before any work.
- The install plan JSON has a new `warnings` list next to `blockers`.
- `doctor` no longer says "nothing listens on 3306: MariaDB is not running" while the apt MariaDB runs. A regular user cannot see who owns its socket, and the check took that for no server, so every fresh install ended with a warning.

### Sharing

- Guests can also open an app whose front end is not on the apps screen and
  only routes `/x/<path:app_path>` to its own page (for example
  `/engineering-change`). Before, the share gateway refused it as "isn't
  available through sharing".

### Docs and releases

- Windows docs: what Windows may show per install route, an "If Windows blocks it" guide, how to verify a download, update and uninstall, and troubleshooting. The Windows programs are not signed yet, and the docs say what that means.
- Windows releases after 0.8.2 carry build provenance: `gh attestation verify benchbar-windows-VERSION-ARCH.zip -R askysh/benchbar`.
- The release workflow can require signed files (`SIGNING_REQUIRED`), gives test builds a development version, and runs the installer test before every release.

## 0.8.2 - 2026-11-06

0.8.2 brings Labs: experiments that stay off until you turn them on, in a
terminal or in Settings > Labs. The first two are rooms, which share a dev
site with people on the same Wi-Fi behind a room code, and Quick Switch,
which opens a site as another user from any app (⌃⌥U). The popover also
has Open as keyboard shortcuts, and two sharing fixes are in.

### Added

- `benchbar share`: a room on your Wi-Fi where people sign in to a hardened
  copy of a dev site. `share setup` makes the copy (`--acknowledge-data`,
  `--users`), `share start` opens the room until its deadline, `share code`
  shows the 6 digit room code (`--new` draws another), `share lock` and
  `unlock`, `share people`, `share remove` (with `--new-code`), `share
  assign`, `share log`, `share open-as`, `share status`, `share extend`,
  `share stop` and `share teardown`. macOS only; no MCP tool.
- `benchbar lan-guard install|status|remove|allow-node`: the pf anchor that
  keeps every bench port off the LAN, its launch daemon, and the firewall
  allow for node. `install`, `remove` and `allow-node` ask for sudo once and
  are refused under `--for-agent`, `mcp` and `BENCHBAR_NONINTERACTIVE`.
- Docs: the [share and lan-guard reference](docs/reference/cli/share.md)
  and the sharing documents in the JSON schema.
- Labs: `benchbar labs` lists the experiments, and `labs on NAME` (in a terminal) turns one on. While one is off its commands are hidden and refuse to run. `lan-rooms` and `quick-switch` are the first two.

### Mac app

- Open as has keyboard shortcuts. In the popover, ⌘0 opens the default
  site as Administrator, ⌘1 to ⌘9 as a pinned user, and ⇧⌘O switches back.
  Quick Switch (⌃⌥U) lists the same users from any app; it is a lab: turn it
  on in Settings > Labs, which also says when another app holds the key.

### Fixed

- Mac app: Start sharing is no longer greyed out after a share stops or
  expires. The checks of the running share (its gateway and web process)
  read "Checked when sharing starts" until then. A refused share setup now
  says why instead of "share setup failed."
- Sharing: guests can open the apps screen (`/apps`) and the apps that
  add themselves to it with their own front end (for example
  `/manufacturing-ops`, `/crm`, `/insights`). The share gateway reads those
  routes from the copy when sharing starts; before, it refused them as
  "isn't available through sharing".
- Sharing ends by itself when its copy is dropped or deleted while it is on
  (a new critical check, `copy_present`), instead of staying on and showing
  guests "restarting".
- Mac app: a share started or stopped in a terminal runs its checks again on
  the next poll, not up to a minute later.
- Sharing: Remove no longer shuts someone out until the room ends. They
  cannot join again with the code they had; drawing a new code lets them
  back, and everyone else stays in the room. In the app, Remove is one
  click, and **Copy new invite** appears right after it. A removed guest is
  told to ask the host for a new invite.
- Mac app: "Your network changed" shows only when the address guests reach
  the room on changes, not for every network event macOS reports (a VPN,
  a virtual machine's network or waking from sleep). The checks still run
  again on each of those, without a banner.
- Two commands that write a setting at the same moment no longer lose one
  of the writes. The key value lock now checks that it is the only holder
  (seen on Linux).

## 0.8.1 - 2026-11-01

BenchBar for Windows is now a beta. The tray takes a new PC from no WSL to
a running bench, and manages benches from its own window, as the Mac app
does. Report a Bug sends a redacted report in about a minute.

On the Mac, Open as signs a development site in as any of its users, so
you can check what each role sees, once you turn it on for that site.
Settings and About are back in the BenchBar window, the popover reads
over a white page in dark mode, and the menu bar has new runners.

### Windows beta

- The window title, a Beta pill and a banner that you can dismiss say that
  Windows is a beta. The banner has Report a Bug.
- Report a Bug is in the tray menu, About, the beta banner and the footer
  of every wizard page, and Report This Problem is next to each failure.
  It writes a zip to `%LOCALAPPDATA%\BenchBar\reports`, then a small
  window selects the zip in Explorer and opens a GitHub issue with the versions, the Windows build
  and the distro filled in. It works before WSL or Ubuntu is installed and
  while the distro is stopped, and never starts the distro. User names and
  home paths are replaced with `<user>`.
- `benchbar.exe report-windows --json` writes that zip from the command
  line.
- New issue form for Windows bugs.

### Added

- `benchbar open --as USER` opens a site signed in as any of its users,
  with no password, to check what a role sees and which workflow actions
  it gets. It is off until you turn it on for a site, in a terminal:
  `benchbar site open-as on NAME`. The site also needs `developer_mode`
  (Administrator included) and must be the site the web process answers
  as. A sign in runs the apps' `on_login` and `on_session_creation` hooks
  as a real login does (`last_login`, an Activity Log entry, a mail to
  System Managers for Administrator, an ERPNext Customer or Supplier for a
  Website User), and Frappe may end the user's oldest session. `--path` lands on a page,
  `--print-url` prints the link instead. `benchbar open` alone opens the
  site.
- `benchbar site open-as on|off|status [NAME]` keeps that choice in
  benchbar's state for the bench, never in `sites/`. `on` is refused for an
  agent (`--for-agent`, `benchbar mcp`); `off` is always allowed.
- `benchbar users` lists the enabled users of a site with their roles,
  for picking one to open as (`--search`, `--limit`, `--json`).
- `site list --json` and `status --json` give each site `developer_mode`,
  `open_as_enabled` and `open_as`.
- BenchBar app: **Open as…** on the default site, in the popover, the Sites
  tab and the Overview. A site's `...` menu has **Allow Open as…** (an alert
  says what a sign in does) and **Turn Off Open as**. The menu lists
  Switch Back, pinned users with labels, Administrator and **Find User…**; the
  row then reads `as NAME`. Nothing shows until a site is opted in.
- Five more built in runners for the menu bar and the Windows tray:
  Kettle, Server rack, Paper plane, Snail and Rocket. Pick one under
  Runner in the Menu Bar pane on the Mac, or in the tray's Runner menu
  and Settings on Windows. Each one has its own way to sleep, start, run,
  crash and ask: the kettle boils and pops its lid, the rack blinks and
  jams a drive, the plane flies and nose dives, the snail hurries and
  rolls in its shell, the rocket flies and tumbles.
- The ids `kettle`, `server`, `plane`, `snail` and `rocket` are now
  reserved. A custom runner folder with one of these names shows an error
  in Settings; rename the folder and import it again.

### Windows

- A BenchBar window with your benches and their sites, Settings and About.
  Open it from the tray menu, the flyout or a double click on the tray icon.
- A first run wizard in that window: check this PC, turn on WSL (Windows
  asks for permission once), restart and resume, install Ubuntu 24.04,
  create the Linux user, turn on systemd, install the command line tool,
  then create a bench with every step streamed. It also adopts a bench you
  already have.
- `benchbar.exe setup check --json` reads the PC step by step (Windows
  build, virtualization, WSL, restart, distro, Linux user, systemd, CLI,
  linger, keepalive, `.wslconfig`, PATH), and `benchbar.exe setup run
  ACTION --jsonl` fixes one step and streams JSON lines. Only turning on
  WSL asks Windows for permission.
- The shim passes `ADMIN_PASSWORD`, `MARIADB_ROOT_PASSWORD`,
  `BENCHBAR_SUDO`, `BENCHBAR_SUDO_PASSWORD` and `BENCHBAR_NONINTERACTIVE`
  into WSL for the one run, through `WSLENV`, and nothing else.
- Open in editor offers VS Code, Cursor or VS Code Insiders, and the window
  says when a newer release is out.
- Each bench in the window has Overview, Sites, Apps and Health tabs, as on
  the Mac. The Overview shows uptime, a line that says why a bench is
  stopped and what to do, the lockfile state, a Scheduler switch, Port
  Settings and Setup, and Console and Database in Windows Terminal.
- Sites: add, make default, back up (with or without files), list backups,
  restore from a backup (new, the Mac app has no restore yet), drop with the
  name typed, and open. Windows resolves `*.localhost` itself, so the tray
  never edits a hosts file.
- Apps: list, add with the reviewed plan, update after the dry run, install
  on a site, focus pins and Check Remotes.
- Health: doctor with the Windows setup checks, Copy fix, and Repair after
  the plan, with the Linux password asked once for the steps that use sudo.
- Ports: Automatic or Fixed, the plan, Apply, Review Port Conflict and
  Resolve and Start. Start and Restart, from the window and the flyout,
  check the ports first and refuse on a conflict; nothing is ever killed.
- Find Benches scans a folder in WSL, adds benches, sets up their ports and
  their management. Team Profiles creates, imports, subscribes to, exports,
  updates, checks and removes team profiles; Windows file paths are
  converted with `wslpath`.
- The log window filters by process, searches, follows the log, shows the
  previous log and opens `tail -f` in Windows Terminal.

### Linux

- `BENCHBAR_SUDO=env`: a program without a terminal, such as the Windows
  tray, passes the sudo password in `BENCHBAR_SUDO_PASSWORD`. `install`,
  `adopt`, `repair`, `service`, `site add` and `ports apply` run their sudo
  steps without a prompt. A wrong password stops the command before any
  change with `error_id` `sudo_password_wrong` on the `done` line. The
  password is read once at startup, removed from the environment, and never
  appears in arguments, `bash -x` output, the run log or a child process.
- `benchbar doctor --prerequisites` works on Linux (Ubuntu 24.04, WSL too):
  distribution, architecture, regular user, sudo, apt, systemd as PID 1,
  linger, memory, disk, bench folder, an existing MariaDB with an unknown
  root password, and the default ports.
- Every `done` line can carry `error_id`, a stable id for the failure.
- `ports plan`, `ports apply` and `ports check` see a foreign listener on a
  bench port when `lsof` is not installed, and `site add`, `site backup`,
  `site drop`, `site restore` and `app install` no longer stop with "Port N
  is held by another process" when the bench's own Redis already runs.
- `site hosts` says "unchanged" when every site name resolves, and gives the
  `/etc/hosts` command as a next action for a name that does not.
- A command that needs `--yes` and runs without a terminal says so in the
  error of its JSON output.

### Fixed

- Random false warnings and failed checks are gone. Several checks piped a
  command into `grep -q`, which quits at the first match; the command then
  died of a broken pipe and the check failed although it matched. Each now
  reads the output whole first.
- General, Menu Bar and About are panes of the BenchBar window again.
  0.8.0 gave them windows of their own, and from Settings there was no
  way back to the BenchBar window. The gear in the sidebar footer lists
  General and Menu Bar, the **i** opens About, and Settings… (⌘,) opens
  the window on General.

- Mac app, from a live pass on a Mac: the popover is readable over a
  white web page in dark mode (it kept clear glass, so white text sat on
  light grey); the BenchBar window reloads the benches when you come
  back to it, so `developer_mode` set in a terminal shows at once instead
  of up to five minutes later; Find User keeps one height as you type,
  no longer closes on Return in a label field and drops the "System User"
  badge from every row; the Allow Open as alert reads in three short
  paragraphs; Open as… looks like the buttons beside it; About keeps the
  command line tool's path under its row; the Window menu has no tab
  items; the first run wizard says in a line what each of its three
  choices does.

- Mac app: the popover no longer says "Hostname setup needed" or shows the
  hosts banner (the Sites tab in the window has it, with Set Up…), and
  offers Open for a `*.localhost` site that has no hosts line. The first run
  wizard has Report a Bug… on every page, and Cancel goes back to the page
  you came from. A success banner clears when you change tab, the Overview
  tab no longer draws a focus ring on open, the Menu Bar preview is larger and sharp (built in runners are drawn at the preview's size, not the menu bar's frames enlarged),
  the runners guide is a link, and the doctor, profile, lockfile and
  install icons have VoiceOver labels.

- On Linux, `benchbar install` checks ports 3306 (MariaDB) and 6379 (the system Redis) before it asks for sudo or changes anything. In WSL 2 all distros share one network, so a second distro failed after 43 seconds with "systemctl start mariadb failed" because another distro's MariaDB held 3306. The plan now lists the port as a blocker, and the run stops at once with `port_3306_in_use` (or `port_6379_in_use`), a message and a fix. Nothing is stopped for you. A rerun on the distro that owns MariaDB is not a blocker.
- `benchbar install --dry-run` on a fresh Linux machine (no uv, no pipx yet) exits 0 with its plan. Step 2 used to stop with "Neither uv nor pipx is installed" before step 1 had installed them, which the Windows tray read as "the plan could not be made". The dry run now says that step 1 will install uv, Python, Node and the rest. A real blocker, such as too little disk, still fails the dry run.
- The one line installer works on Linux and WSL. `curl ... install.sh | bash` in Ubuntu 24.04 installs the command line tool (a clone in `~/.local/share/benchbar`, a link in `~/.local/bin`, `PATH` in `~/.bashrc`) without sudo or questions, and names `sudo apt install -y git` when git is missing. It stopped with "This installer is for macOS" before, which broke the Windows tray's command line tool step. `benchbar.exe` now runs the installer of its own release (`v<version>`, with `--version`); a development build uses `main`.
- Turning on WSL asks Windows to elevate only `System32\wsl.exe`, never
  `benchbar.exe` from a folder that the user can write to. Only one
  elevation runs at a time. If you stop waiting, the install keeps running
  in Windows and the wizard asks for a restart.
- The wizard no longer stops for ever on Install or a bench page on
  Loading when Windows blocks `benchbar.exe`. It says to allow it in
  SmartScreen or the antivirus.
- Check Your PC: linger, keepalive, `.wslconfig` and PATH are advice and
  never block Continue (`blocking` in `setup check`). Each row without a
  button shows its fix command with Copy. A running step has Cancel.
- Setting up systemd or the Linux user no longer stops a running distro
  without asking: `setup run` refuses with `error_id` `distro_running`
  until you confirm (`--force`).
- A restart that the Ubuntu install needs keeps Restart Now on screen.
  Restart Now comes back if Windows did not restart.
- The wizard, install, adopt and Report a Bug all use the same distro.
- The plan review sheet always has Stop Waiting.
- Esc no longer clears typed passwords. Keyboard focus stays on the
  control you used, and screen readers hear status changes.
- The wizard opens by itself only on a PC that needs setup, not for a
  returning user whose first check failed.
- `benchbar report` works without `zip` installed and without a bench.
- The sudo password of `BENCHBAR_SUDO=env` is no longer in
  `/proc/PID/environ` of the running command, and every command forgets it
  after its sudo steps. On Linux, repair runs its sudo steps first.
- `setup run cli_install` names a failed download (for example a 404)
  instead of saying that benchbar is not on the PATH.
- Advice rows with an action, such as `.wslconfig`, have a Set Up button.
  Set Up Everything runs only the steps that block.
- The Review page shows the fix for a plan that cannot run, and each
  blocker with its fix.
- Stopping a step says "Stopped" instead of talking about a Windows
  prompt that never came.
- `doctor --prerequisites` on Linux warns, not fails, when the user is not
  in the `sudo` group.
- The Windows tray: Check Your PC draws again (it spun at 100 percent CPU
  on a culture error and laid out wider than the window). Icon buttons
  (More actions, the sidebar) show their icons. The log toolbar fits the
  window. A finished step drops its "Turning on WSL" text, waiting rows
  name the step they wait for, and a distro override is explained as
  advice. A failed install says "Install Failed" and what to do. Create
  User and Review say what they wait for. An empty flyout has Set Up a
  Bench, and a distro that WSL does not have shows "not installed".

## 0.8.0 - 2026-10-30

### Agents and recovery

- An `app update` that stops after it changed something (a failed backup,
  requirements, migrate, build or restart) now leaves a record, and the
  next `app update` runs the steps that did not finish and nothing else.
  Before, the app was already at its new commit, so the next run said
  "unchanged" and the migrate never happened. `--discard-pending` drops
  the record. `app update --dry-run --json` adds `pending`,
  `newer_commits` and `kind`/`target` on each step; `status --json` adds
  `pending_operations`; doctor warns with `app_update_pending` and
  `app_add_pending`.
- A failed build in `app add` no longer lets `install-app` run on a site
  whose assets were never built: install and restart are skipped, and the
  next plan lists the build and the install again (`reason` in the plan
  JSON). Required apps are cloned in dependency order (`order` in the
  plan; a cycle in `required_apps` is a plan error that names it).
- `app add` pins and batches: `--commit SHA` (7 to 40 hex characters) clones
  the app and checks the commit out before the build, reads `hooks.py` at
  that commit, and refuses a clone that does not reach it (`nothing was
  built or installed`); the plan JSON has `commit_source` (`pin` or
  `branch`). Several apps in one plan and one token:
  `app add A --commit SHA B --install-on s1,s2 --dry-run --json` (the
  options belong to the app before them); their required apps are one
  dependency graph with one clone each, one build and one restart, and the
  JSON gains `apps[]`. The `--apply` result reports each app: `cloned`,
  `clone`, `build` and `installs[]` with the install's `status` and the
  `migrate` that `install-app` runs.
- `app add` in a terminal shows the same plan agents review, asks once and
  applies it with the same steps, instead of its own flow with a second
  question for required apps.
- One timeout for the commands benchbar reads output from (`git ls-remote`
  and the plan's clone, `bench list-apps`, `bench --version`): the whole
  process group gets TERM, then KILL a second later, so a child or a
  command that ignores TERM no longer runs past its timeout.
- Every command that changes things now ends with one `done` carrying `exit`,
  `changed`, `warnings`, `next_actions` and `state_after`, as a stream
  (`--jsonl`, or plain `--json` for `up`, `down`, `restart`, `service`,
  `site add`, `site default`, `app update` and `ports apply`) or added to the
  one document the command already printed. With `--json` stdout is JSON and
  nothing else; refusals go to stderr. `--for-agent` asks for all of it.
- `BENCHBAR_NONINTERACTIVE=1` (the MCP server sets it): a command that needs
  an input it cannot ask for names all of them in one error, before it takes
  the lock or touches a bench. `site add` asks for the Administrator password
  first, and `uninstall-service` without a terminal and without `--yes` is
  refused instead of ending as "no".
- `benchbar COMMAND --help` and `benchbar commands --json` come from one table
  of every command, flag and environment variable.
- `status --json` has `bench_bin` and a new state, `not_adopted`, for a bench
  folder benchbar does not manage; `default_site` is in every site result.
  `benchbar_status` and the status after an action ask every site.
- `doctor --ack CHECK` silences one warning until its message changes
  (`--unack` undoes it), and `doctor --quick` skips the slow checks and
  names them.
- `logs --json` and `benchbar_logs_tail` return `mtime`, a time per line
  (`ts`), `--since TIME` and `--since-restart`.
- The line that reclaims a stale lock says which command held it and since when.

- `benchbar site restore TARGET --from STAMP|PATH` restores a backup set
  into a site of the bench (backed up with its files first) or, with
  `--new`, into a site it creates. The encryption key of the set comes
  along, the default site never moves, and the run ends with a check that
  the site answers `list-apps`. `--dry-run --json` prints the plan, what
  it touches and a token; `--apply TOKEN --yes` runs exactly that plan and
  refuses a stale one. `--no-migrate` stops after the restore and
  `--before-migrate SCRIPT` runs a script of yours before migrate (no
  secret in its environment; a failing script stops the run).
- `benchbar pull` creates the local site when it does not exist, takes
  `--no-migrate` and `--before-migrate` too, and a dry run now refuses a
  target the restore cannot go into (a folder in `sites/` without a
  `site_config.json`, a `bench new-site` that did not finish, no MariaDB
  root password) instead of printing a plan that fails at its first step.
- `benchbar up --services-only` starts the bench's Redis and nothing else,
  for a restore or a migrate on a stopped bench; `down` stops it.
  `status --json` gains `redis` (`queue` and `cache`: `port`, `running`).
- `status --json` gains `sites[].served`: whether the running bench
  serves the site (`null` while it is stopped, and a stopped bench is
  never pinged), and doctor warns with `site_not_served` about a site
  folder the running web process answers 404 for.
- Commit pins for frappe and erpnext: `install --frappe-commit SHA
  --erpnext-commit SHA`, `frappe_commit` and `erpnext_commit` in a team
  profile (`profile show` and `profile check` print them), and `commit`
  for any app as before. A pinned clone is fetched without its first
  build; a commit it does not reach stops the install before anything is
  built or created.

- MCP tools for sites and services, each a reviewed plan with a token
  like `benchbar_app_add`: `benchbar_site_add_plan` and `benchbar_site_add`
  (a throwaway site; the Administrator password is passed or generated and
  returned once; the default site never moves), `benchbar_site_backup`,
  `benchbar_site_restore_plan` and `benchbar_site_restore` (`new` for a copy
  of a site), `benchbar_service_install_plan` and `benchbar_service_install`.
  `benchbar_app_add_plan` and `benchbar_app_add` take `commit`, `apps` (a
  batch) and `install_on`. `benchbar_up` takes `services_only`, and on a bench
  without a service says `service: "missing"` and names the plan tool. Long
  calls send MCP progress notifications when the client passes a
  `progressToken`. No tool result or error says where the MariaDB root
  password is kept. A value that starts with `-` is refused in every
  argument, the ones inside `apps` too. `benchbar mcp --print-agents-md`
  prints a snippet for a project's AGENTS.md or CLAUDE.md.
- `benchbar site add NAME --dry-run --json` prints the plan with a token, and
  `--apply TOKEN --yes` runs it; `benchbar service --dry-run --json` gains a
  token, and `service --apply TOKEN --yes` runs that plan.

### Added

- The BenchBar app shows the plan before Add App and Add Site run:
  Review reads the CLI's `app add --dry-run --json` plan (the clones, the
  build, the installs on each site, the restart, what it touches) and Add
  App applies it by its token. A plan the bench has outgrown asks to
  Review Again instead of running. Add Site does the same with the CLI's
  `site add --dry-run --json` plan: its steps, what it touches, the default
  site that stays and the hosts line.
- Doctor warns in WSL when NTP inside the distro fights the Windows host
  clock (`wsl_time_sync`): each NTP poll steps the clock when Windows has
  drifted, and a step can stop a bench's worker. Fix: `sudo timedatectl
  set-ntp false`.
- Linux, Windows through WSL first: the same `benchbar` runs on Ubuntu
  24.04 (Debian based systems with apt), chosen at startup. Only the
  v15-lts profile so far; v16 on Linux comes later.
- `benchbar install` on Linux runs `00-linux-system-deps.sh`: MariaDB and
  Redis from apt, Python from uv, Node from fnm, the pinned wkhtmltopdf
  .deb (checksum verified, installed through apt), and
  `libnss-myhostname` so `*.localhost` resolves inside the machine. One
  sudo prompt up front, none on a second run. A fresh apt MariaDB gets a
  root password through `sudo mariadb`; the password lives in a 0600 file
  in the state folder (`benchbar mariadb-password --yes` prints it).
- Each bench runs as its own `systemd --user` unit with the same runner,
  crash guard, stop flag and status as on the Mac; `loginctl
  enable-linger` brings a running bench back after a reboot. `up`, `down`,
  `restart`, `status --json`, `doctor --json`, `repair`, `adopt`, `site
  add`, `site backup`, `logs`, the `bench*` helpers (in `~/.bashrc`) and
  `benchbar mcp` work on Linux.
- The default site on Linux is `linuxdev.localhost`; benchbar never edits
  `/etc/hosts` there. Doctor checks that the site name resolves instead,
  and leaves out the checks that only exist on a Mac.

- The BenchBar app has a first run wizard. A Mac with no bench opens the
  window on it, and **New Bench…** in the **Add Bench** menu at the foot
  of the sidebar opens it later. **Check Your Mac** shows what is missing, with a button
  for the Command Line Tools and the Homebrew command to copy. **New
  Bench** takes the folder, a built in or team profile (with its Python,
  Node and MariaDB), the app bundle, the site and the Administrator
  password, and **Review** shows the plan first. **Install** streams every
  step and its own steps with their times, the command output, Stop,
  Retry and Open Log, and asks for the MariaDB root password when it is
  unknown. **Done** opens the site and offers the walkthrough. **I Already
  Have a Bench** goes to Find Benches and its setup, as `benchbar adopt`.
- The two steps that need your password, the wkhtmltopdf package and the
  `/etc/hosts` line, ask in macOS's own dialog when the app runs them
  (install, repair, Add Hosts Lines… and Find Benches' setup): BenchBar
  never sees the password and nothing stays cached. Cancel a dialog and
  that step is skipped with its command to copy; the run goes on. The
  popover's **Set Up…** for a missing hosts line opens **Add Hosts
  Lines…** instead of a command.
- Benches are the home of the BenchBar window: the sidebar lists each
  bench with its sites beneath it, then Team Profiles and Find Benches.
  General and Menu Bar moved to a Settings window (⌘,), and **About
  BenchBar** opens a window of its own. The foot of the sidebar has
  **Add Bench** (New Bench…, Adopt Existing Bench…, Find Benches…) and
  buttons for Settings and About.
- The app explains itself where you are: a four step walkthrough (from
  Done, Help > Show Walkthrough, and once on its own), a line under every
  bench that is not running saying why and offering the one next step
  (Start, View Health, Review Port Conflict…, Repair…, Set Up
  Management…), empty lists that say how to fill them, the keyboard
  shortcut in every button's tooltip, and "Asks for your password" on
  every action that will.
- `benchbar install --json` and `benchbar adopt PATH --json` print one
  JSON event per line (`plan`, `step`, `progress`, `done`), the same
  steps as the terminal output with the phase scripts' sections nested
  under their phase. They need `--yes` or `--dry-run`, take every value
  from a flag or the environment and never ask; exit 2 (the MariaDB root
  password is unknown) arrives as a `done` line with the fix.
- `BENCHBAR_SUDO=gui` runs each privileged step as one root script
  through a macOS password dialog instead of `sudo`, at most two per run;
  `ports apply` and `ports setup` ask once for every bench's hosts line.
  macOS only; without it nothing changes in a terminal.
- `benchbar doctor --prerequisites [--json]` checks a Mac before an
  install, without a bench: Apple Silicon, macOS 14, the Command Line
  Tools, Homebrew, free disk, a bench folder outside iCloud Drive,
  Desktop and Documents, CleanMyMac, Mole and the default ports (on
  Linux: disk, folder and ports). `doctor --json` carries it as `prerequisites`.
- `benchbar profile list --json` gives each profile's Python, Node and
  MariaDB versions and lists the app bundles.

### Fixed

- The shellcheck step of the test suite could never fail: it printed
  "shellcheck: ok" whatever shellcheck found.
- A NOPASSWD sudo rule next to a password rule no longer makes the install
  ask for a password it does not need.
- A path with a single quote is quoted correctly for the shell under
  macOS's bash 3.2 (it broke `pull` with such a remote bench folder).
- On Linux a lock's age always read 0, so a lock left behind was never seen
  as stale by its age, and two runs at once could stop with "File: unbound
  variable": GNU `stat -f` prints file system text where BSD `stat -f`
  prints a time.
- The app's popover: ⌘D, ⌘F and the other shortcuts act on the bench the
  picker shows. Before, after switching to a second bench they still
  stopped or opened the first one.
- The app's install wizard asks for the MariaDB root password in a field
  labelled "MariaDB root password", with help that says it is not the
  site's Administrator password. It read "Administrator password".
- The app's Apps tab no longer says "on no site yet" for every app,
  frappe included, on a bench whose site lists were never read: it asks
  bench for them once and shows nothing about sites until it knows.
- The app's Port Settings & Setup… on a managed bench that runs on its own
  ports opens as Port Settings: the address, the ports and the port mode,
  with Done. Before, it opened as "Set Up Selected Benches" with a red
  "Stop this bench" and a disabled setup button.
- The app's New Bench form suggests a folder and a site name no bench uses
  (`~/frappe-bench-2` and `macdev2` next to an existing `~/frappe-bench`
  with `macdev`), and the note about taken ports wraps instead of running
  off the right edge.
- The app's Settings window can be resized (from 480 by 400 points) and
  remembers its size; it opens a little larger than the fixed 560 by 560.
- The wizard's Check Your Mac page shows the port block a new bench gets
  as information, not as a command to copy.
- Find Benches: the "Stopped at 6 folders deep" warnings of a large scan
  are one line, left aligned; before a scan it offers the folder it shows
  instead of "Start with a folder"; benches BenchBar already manages show
  a mark instead of a checkbox.
- The Add App sheet's placeholder is plain text: its example URL rendered
  as a link and the start of the placeholder was cut.
- Health tab: "Terminal instructions" is in the size of the check it
  belongs to, and Run Doctor shows a spinner while doctor runs again.
  VoiceOver names the popover's bench picker and each Copy Fix button by
  its check.
- App layout: the popover's CLI missing buttons no longer truncate, the
  Health rows fit in a popover with many sites (its content may now be
  540 points tall before it scrolls), Set Up Management… shows once, the
  passing checks of Check Your Mac are one line each, and a field at the
  edge of a sheet or wizard page keeps its whole border. Messages show
  without the CLI's `[FAIL]` and `[WARN]` markers, and doctor's counts
  read the same in the popover and the Health tab ("1 failure · 1
  warning").
- The app opens its window on the first run wizard when it starts on a
  Mac with no bench. Before, a new user saw only the menu bar icon. The
  popover's empty state leads with Set Up a New Bench…; the Terminal
  commands are a hint below it.
- The app's New Bench form flags a site name another bench already has:
  both sites share the hostname, and cookies ignore the port, so logging
  in to one bench logs you out of the other. Review says so too, and no
  longer marks the hosts line "Already done" when the line is that other
  bench's.
- The app's log window shows werkzeug's coloured lines as text: "WARNING:
  This is a development server" read `[31m[1mWARNING`, and search
  matches what you see.
- The app's popover in light mode has a solid background: on macOS 26 a
  dark window behind it showed through its text. A disabled Start, Stop or
  Restart button is clearly faded next to the ones that work.
- While a bench starts or restarts, the app shows no uptime until the new
  run reports; it showed the previous run's ("up 42m").
- **Add Bench > Adopt Existing Bench…** asks for one bench's folder and
  opens its setup plan (the service files and the ports, as `benchbar
  adopt`), instead of the same folder search as Find Benches. The setup
  sheet for one bench is titled by its name.
- The wizard's Check Your Mac page puts only commands in a box with Copy.
  A fix in words (CleanMyMac's Ignore List, free disk space) is text, and
  Mole's fix is its first step in words with the `echo` line to copy.
- Opening BenchBar again (Finder, Spotlight) shows the BenchBar window
  while About or Settings is open; before, it did nothing then.
- The menu bar icon's right click menu has **Check for Updates…** in a
  build without Sparkle too, as the app menu has: it opens About and
  checks.
- In a wide BenchBar window a bench's name, path and tabs line up with
  its centered content instead of staying at the left edge. In the
  narrowest window **Open in VS Code** moves into the "…" menu instead of
  shrinking to "Open…".
- `repair` run by a copy of BenchBar.app that the app did not register (a
  development build, a second copy of the app) no longer points the shell
  helpers at that copy's own CLI, which goes away with the build. The
  block keeps the benchbar it names, or names Homebrew's copy, the
  installer's or the app's link, and doctor run from such a copy no longer
  says the block is outdated.
- The commits and days behind in doctor, `app focus` and the JSON of
  `app list` for an app whose remote branch merges in other history no
  longer count every commit of that history (an app read "5541 commits"
  and "5439 days behind", from a commit of 2011, where the branch was 14
  commits ahead): both count along the branch itself, the commits it got
  after yours (a merged release is one commit, not everything in it).
- The docs site header drew two lines at its bottom edge; it now has one.
  The site also takes the look of <https://akashmishra.com>: warm cream
  and near black, system fonts, hairlines instead of boxes, and a moon and
  sun button for the theme.

### Windows (preview)

A preview: the binaries are unsigned until the signing application is
approved.

- `benchbar.exe`, a small shim for PowerShell: every command forwards to
  `benchbar` inside WSL with its input, output and exit code unchanged, so
  `benchbar.exe status --json`, `doctor --json`, `up`, `down` and
  `benchbar.exe mcp` (`claude mcp add benchbar -- benchbar.exe mcp`) work
  as on the Mac. The distro is the one in
  `%LOCALAPPDATA%\BenchBar\config.json`, else the WSL default.
- `benchbar.exe adopt-distro [NAME]` checks that a distro is WSL 2, runs
  systemd, has `benchbar` and has linger on, offers to turn linger on, and
  records it.
- `benchbar.exe wslconfig` shows the `.wslconfig` settings a bench cares
  about; `--suggest` prints what to add (at least 4 GB of memory, and no
  idle shutdown while a bench runs); `--apply --yes` writes them after a
  backup, keeping everything else in the file.
- `benchbar.exe keepalive install` adds a hidden logon task, without admin
  rights, that keeps the distro running, so benches come back after a
  reboot without opening a terminal. `keepalive status` and `remove` too.
- `benchbar.exe doctor` adds Windows checks (PATH, distro, `.wslconfig`,
  keepalive) before the CLI's own; `benchbar.exe path install` puts the
  shim on the user PATH.
- BenchBar Tray, a notification area app (WPF, needs the .NET 10 Desktop
  Runtime): the runner shows your benches' state, tinted for the taskbar,
  with still poses when animation effects are off. A click opens a flyout
  with Start, Stop and Restart per bench, Open site, the bench log, Open
  in VS Code through the WSL extension and a read only Doctor. The right
  click menu has Open at logon, Appearance, Runner (Bench, Coffee cup and
  custom runners from `%LOCALAPPDATA%\BenchBar\runners`), Check for
  Updates, Help and Report a Bug. A Windows notification tells you once
  when a bench crashes, is paused by the crash guard or meets a port
  conflict. It never starts a stopped distro on its own: the flyout says
  the distro is stopped and offers Start. See [Windows](docs/windows.md).
- A release zip per CPU, `benchbar-windows-X.Y.Z-amd64.zip` and
  `-arm64.zip`, with `benchbar.exe`, the tray app, a README and checksums,
  attached to each GitHub release.
- `install.ps1`, a one line installer for PowerShell
  (`irm https://raw.githubusercontent.com/askysh/benchbar/main/install.ps1 | iex`):
  per user, no administrator rights, checks the zip's SHA256, installs to
  `%LOCALAPPDATA%\Programs\BenchBar`, puts it on your PATH, checks the
  .NET 10 Desktop Runtime, offers the tray at logon and ends with
  `benchbar.exe doctor`. Re-running updates in place; `-Version`,
  `-NoTray` and `-Yes`. Each zip carries `install.ps1` too: run from the
  unpacked zip it installs that build, and `-Zip PATH` installs a zip you
  downloaded, so a test build installs without a release.
- `benchbar.exe doctor` checks the .NET 10 Desktop Runtime and the tray's
  logon shortcut when the tray app sits next to it.
- The Windows binaries are unsigned until the code signing application
  (SignPath Foundation) is approved: SmartScreen warns on first start and
  Smart App Control in enforce mode blocks them. The release pipeline
  signs them as soon as the signing secrets exist.

## 0.7.3 - 2026-10-04

A fix pass from a full review: benchbar stops only what it can prove is a
bench's own, fails closed on every write, moves v15-lts to `node@22` before
Homebrew disables `node@20` on 2026-10-28, installs cleanly on a fresh
Homebrew MariaDB and next to other benches, and hardens the MCP server.
Run `benchbar repair` once after updating: the runner and the helper block
are rewritten.

### Fixed

- The runner's pre-start cleanup stops only listeners whose working
  folder is this bench; another bench's Redis or web server and any
  other program on the same ports are left alone. When such a process
  still holds a port, the runner pauses with the new stop reason
  `port_conflict` instead of starting honcho into ports it cannot bind
  (run `benchbar doctor`).
- `benchbar down` no longer signals a process whose working folder lsof
  cannot read; doctor's orphans check names such a process and says why
  it is not stopped, and `ports plan` counts it as a conflict, as `up`
  already did.
- `benchbar up` on a bench whose only live process is a leftover Redis
  (a site add cut short) no longer reports "already running": it starts
  the bench, and the runner clears that Redis first.
- `benchbar adopt`, `repair` and `service` on a bench running under
  `bench start` or `benchfg` leave its processes alone: the agent loads
  stopped and benchup takes over once that session ends.
- `benchbar site drop` never drops a bench's only site, also when
  `SITE_NAME` or `--site` names another site, and treats the site in
  `currentsite.txt` as the default too.
- The repair plan says when a MariaDB step restarts the server shared by
  every bench, and the restart names the running benches first.
- The MCP tools that change a bench (`benchbar_up`, `benchbar_down`,
  `benchbar_restart`, `benchbar_app_add`) refuse a folder that is not in
  `benchbar_list`.
- `benchbar fg` takes the CLI lock while it stops the background bench,
  so it cannot cut a running site add short, and refuses to start when
  the stop fails.
- A fresh Homebrew MariaDB (10.4 and newer) gives root a socket login and
  no password; `benchbar install` read that as "root already has a
  password" and stopped with exit 2. It now secures root through the
  macOS user's socket account, as the Homebrew install leaves it, and
  continues. A server that accepts neither login still stops and asks.
- Cancelling `benchbar install` at "Proceed?" (or running it without a
  terminal and without `--yes`) ends the run with exit 1 and "Cancelled.
  No bench or site was created"; it no longer reported the phase as done
  and loaded a launchd agent for a bench that was never created.
- `site add`, `site drop` and the install stop with "MariaDB is not
  running" when it is not, instead of blaming the root password.
- A stale `MARIADB_ROOT_PASSWORD` in the environment no longer makes the
  site step fail when the Keychain holds the working password: it is
  verified first and the Keychain is tried next, as phase 00 already did.
- `OFFLINE=1` and `BENCHBAR_OFFLINE=1` reach both phase scripts; before,
  they reset it and ran the remote branch checks anyway.
- `benchbar install` asks for sudo up front only for steps that will run:
  no prompt for the wkhtmltopdf package when Rosetta is missing and
  nothing can agree to install it, or when the package would be skipped.
- The message after a stopped install says what phase 00 did ("System
  dependencies were set up as far as possible; no bench or site was
  created") instead of "Nothing else changed".
- A command inside the run that fails with code 2 now ends the run with
  1, so exit 2 keeps meaning that phase 00 or 01 stopped for a manual
  step (most often the MariaDB root password).
- A launchd agent that is on launchd's disabled list (after `launchctl
  disable` or an old `launchctl remove`) is enabled before the bootstrap
  is retried, instead of failing three times.
- A bench whose Frappe no profile knows (develop, v17, v14) with no stored
  profile no longer falls back to `v15-lts` silently: doctor's and
  repair's header say the profile is only the default, the env checks say
  so and warn instead of offering a rebuild, and `repair` refuses
  to rebuild the env with a guessed Python. `benchbar install --profile
  NAME` sets the profile.
- `bench version` failures are classified before any fix is offered: a
  missing or broken `bench` command gets `uv tool install frappe-bench`
  (or the pipx equivalent), an app that does not import is named with
  `bench setup requirements --python`, and only a failure inside the env
  itself (frappe or a library that does not import) still leads to an env
  rebuild. None of the classified cases moves the env aside.
- `benchbar repair` refuses to rebuild the env while the bench is running
  (its processes run from that env) and says to stop it first.
- The installer checks that `bench` runs (`bench --version`) before using
  it, names the reinstall command for its owner when it does not, and
  warns when it is older than the profile's known minimum (`bench_min` in
  `config/release-profiles.tsv`).
- Long and timed commands (bench init, pip, yarn, git, brew) run in their
  own process group, and a timeout, a Ctrl+C or a TERM to benchbar stops
  the whole group before the run ends and the lock is released; before,
  only the top process was signalled and the rest kept writing into the
  bench. The MCP server does the same for a tool call that runs out of
  time, so a setup Redis never outlives it.
- A long command that stops to read the terminal it does not have (a
  password prompt inside `bench get-app` or `brew`) is ended with a clear
  message instead of waiting for ever behind the spinner.
- The run lock reclaims a stale lock by renaming it away, so several runs
  that find one at once leave exactly one holder, and a lock whose pid is
  not written yet is left alone for 5 seconds instead of being stolen.
- Every mutating run also takes the bench's own lock
  (`<bench>/.benchbar.lock`), so a Homebrew CLI, the app's CLI and a git
  checkout working on one bench exclude each other.
- `benchbar up` and `restart` release the locks once the agent is kicked,
  before the wait for the site, so other benches' commands are not refused
  for 45 seconds.
- Writers of a state file build the new file under a private temp name and
  a per file lock, so a status poll and a repair no longer lose each
  other's keys.
- `app focus` without an app name (the listing) takes no lock;
  `self-update` and `register` take it and write a run log.
- Log files and backup folders carry the run's pid in their name
  (`<date>-<time>-<pid>`), so two runs in the same second never share one.
- Every write helper fails closed: a backup, temp file, awk or rename
  that fails leaves the target untouched and the step is reported as
  failed, not done. A read only folder or a full disk no longer shows a
  green repair.
- The shell rc block is written into the real file behind a symlinked
  `~/.zshrc` (the link stays a link, the file keeps its mode), every stage
  is checked so a failed rewrite leaves the file byte-identical, and
  `$ZDOTDIR/.zshrc` is used when ZDOTDIR is set; the one line installer
  does the same for its PATH block.
- `benchbar repair` under `--yes` or without a terminal no longer reports
  the "stop Homebrew redis" question as done: a question nobody can
  answer is left out of the plan and listed as optional, so a second
  repair says `unchanged`. A declined hosts entry is `skipped`, and its
  fix adds the line inside the benchbar block.
- Large logs are rotated by copy and truncate, so the bench keeps writing
  to the live file (a rename took the writers along and left the live
  file empty), and at most three `.old` copies are kept.
- An interrupted `bench new-site` is remembered (a marker in the bench's
  `logs/.benchbar`); the next run names the incomplete site and how to
  move it aside instead of taking it for created.
- `benchbar lock apply` fails when a fresh clone cannot reach its pinned
  commit (it reported done), leaves that clone out of the build, and
  skips an app whose detached HEAD holds commits no branch has instead
  of orphaning them.
- `site drop` moves the default site only after `drop-site` succeeded; a
  failed drop leaves the default where it was.
- The runner treats honcho ending with code 0 without a stop request as a
  crash (a bench process ended, for example redis on a stray TERM), so
  launchd restarts it under the crash guard instead of leaving the bench
  silently down; and its crash guard fails closed when the start history
  or the stop flag cannot be written.
- The legacy agent migration and `uninstall-service` keep the plist when
  launchd does not let go of the job, and report a move that failed.
- A bench folder that cannot be written (read only) stops a run at once
  with "Could not create the lock ... (read only?)", instead of five
  retries that blamed another benchbar run.
- `benchbar logs --process worker` (and `file: worker` in the MCP
  `benchbar_logs_tail`) always returned no lines: `Procfile.lean` sends the worker to
  `logs/worker.log`, not to `bench.log`. It now reads that file
  (`--previous` with it is refused: there is no previous worker log).
- `--json` output removes a terminal color code as a whole; before, the
  escaping dropped only its ESC byte and left `[31m` in log lines and
  messages.
- An MCP action whose follow up status failed or hung lost the action's
  result; the result now comes back with `after_error`. Invalid UTF-8 on
  stdin no longer ends the server.
- The one line installer's state (default bench, port claims, per bench
  settings in `~/.local/share/benchbar/.benchbar`) now moves to
  `~/.local/state/benchbar` even when BenchBar.app made its
  `bin/benchbar` link there before the first CLI run; before, the new
  folder counted as moved and the old state was left behind. The move is
  serialized with an atomic guard, so first runs started at once (the
  app's polls) leave one state folder, a guard left by a killed run is
  reclaimed, and a run cut short at any step leaves a layout the next
  run completes (doctor's Second CLI check says so meanwhile).
- The helper block (`benchup` and friends) written by the app's CLI names
  Homebrew's or the installer's `benchbar` when one hands off to it, and
  the app's link only when nothing else is installed: the link goes with
  the app, that copy keeps running on its own.
- Doctor's Second CLI check under the app's CLI reports a second state
  folder in `~/.local/share/benchbar` next to the user state (never a
  delete: the Trash is offered) and a Homebrew or installer copy newer
  than the app's CLI, with the app update as the fix.
- `benchbar where` shows the version of the copy that handed off
  (`handoff_from_version` in the JSON) and the folder behind the state
  path when it is a link (`state_dir_real`, `state LINK -> REAL`).
- `install.sh --uninstall` keeps the checkout when
  `~/.local/state/benchbar` is a link into it (the state on another
  volume), and says to move the state first.
- Docs: `status`, `list` and `doctor --json` are read only except for the
  one time move of the state folder, which renames and links.
- `benchbar install` of a second bench while another bench or program
  holds the default ports picks the next free port block (or the one
  `--port-offset` names) and writes it before phase 01 starts the bench's
  Redis; it stopped with "Port 11000 ... is held by another process".
- A fresh v15 install puts `setuptools<70` into the new env, as repair
  does, so the first `benchbar doctor` no longer warns about
  `pkg_resources`.
- Doctor's stop flag check names the process that holds the bench's ports
  after a `port_conflict` pause, or says the ports are free now; it
  pointed at the orphans check, which only lists the bench's own
  processes.

### Changed

- The runner (template v7) and the helper block (v2) changed; `benchbar
  doctor` marks existing ones outdated once and `benchbar repair`
  re-renders them.
- `repair` says when a check still fails after the run and has no action of its own (a disabled formula, a missing tool); `doctor` exits 1 while it does.
- The default profile `v15-lts` installs `node@22` instead of `node@20`,
  which Homebrew disables on 2026-10-28 (Frappe v15 needs Node 18 or
  newer). A bench set up with `node@20` keeps working; `benchbar doctor`
  flags its shell block, agent, Node and the missing formula, and `benchbar repair` installs
  `node@22`, puts yarn under it and re-renders both PATHs. `node@20` is
  not removed.
- `benchbar install` does its two `sudo` steps (the wkhtmltopdf package,
  the `/etc/hosts` line) first and drops the credential with `sudo -k`
  before Homebrew, pip, npm, yarn or `bench get-app` run; it still asks
  once, up front. `00-mac-system-deps.sh` run on its own drops it right
  after the package step.
- The wkhtmltopdf package is copied into a root owned folder under `/tmp`,
  hashed there as root and installed from that copy, so the file that was
  verified is the file that is installed. `--dry-run` prints those steps.
- `MARIADB_ROOT_PASSWORD` and `ADMIN_PASSWORD` from the environment reach
  only `benchbar` and the two phase scripts; no other child process (brew,
  pip, npm, yarn, bench) sees them.
- `--yes`, `--make-default` and an approved port plan are flags only: a
  `FL_ASSUME_YES`, `FL_MAKE_DEFAULT` or `FL_PORT_PLAN_APPROVED` left in
  the environment no longer answers a question. `benchbar
  mariadb-password` without a terminal says that `--yes` is needed instead
  of printing the password.
- The Keychain item for the MariaDB root password is written through
  `security -i` (the password is never a command line argument) and names
  `/usr/bin/security` as its one trusted application. SECURITY.md says what
  that means and how to make every read ask.
- `benchbar report` also masks secrets that have no key in front of them:
  `user:password@` inside URLs (redis, git with a token), JWTs, GitHub,
  Slack, OpenAI and AWS token shapes, and email addresses (`<email>`);
  `pwd` and `passwd` keys and Python keyword arguments (`password='...'`)
  count as credential keys. `REDACTIONS.txt` lists each kind.
- `benchbar logs --json` redacts the lines with the report's rules and
  caps `-n` at 2000 lines, saying so with `"truncated_to":2000`.
  `benchbar_logs_tail` over MCP redacts the same way and refuses `lines`
  outside 1 to 2000. `benchbar logs` without `--json` is still the file as
  it is.
- A git URL with a token in it no longer reaches the run log, the "Last
  command failed" line, a failed command's last 40 lines or the echo of
  an env-provided answer: the `user:token@` part is written as `***@`.
- `adopt`, `install`, `service`, `repair`, `up`, `restart`, `autostart`,
  `ports apply`, `site add` and `site default` refuse a bench path (and a default site name) with a double quote,
  backslash, `$`, backtick, `<`, `>`, `&` or a control character before
  writing anything, and say which character is in the way; spaces and
  apostrophes stay fine. `doctor` stays read only and reports it as the new
  `bench_path` check. Template values are also escaped for bash and XML as
  a second guard.
- The `/etc/hosts` rewrite (a line inside benchbar's block, or removing
  one on `site drop`) happens on the root side: awk as root writes
  `/etc/hosts.benchbar.new` through `sudo tee`, the result is checked
  (every line an address and names, exactly one line more or fewer) and
  moved into place; anything else leaves the file untouched. A site folder
  whose name is not a valid site name is skipped with a warning and never
  reaches sudo.
- The state store (`state.env`, the per bench files) decodes its values
  without `eval`: a hand edited `KEY=$(...)` line is read as text, runs
  nothing and expands no glob.
- The MCP server runs every tool call on its own thread, so a status
  answers while an app add runs; actions run one at a time; a
  `notifications/cancelled` stops the running CLI and its process group
  (a cancel during the status that follows an action still returns the
  action's result, with `after_error`).
  Arguments are checked against the schema and a bad value is a tool
  error that names the rule. Log lines, git output, `hooks.py`, profile
  files and action output come back with a first line that labels them
  as data from the bench, not instructions, with terminal colors removed
  and a 200 kB cap (`BENCHBAR_MCP_MAX_BYTES`). `tools/list` and
  `tools/call` before `initialize` are refused (`-32002`). Each tool
  says whether it is read only, destructive, idempotent or reads the
  network, and the app add token is described as what it is: proof that
  the bench has not changed since the plan.
- `benchbar mcp` runs on `/usr/bin/python3 -I` when the Command Line
  Tools are installed, else `python3` from `PATH`, and refuses anything
  older than 3.9 with the versions it found; a GUI client's `PATH` no
  longer picks the interpreter.

### Added

- `benchbar doctor --json` says where the profile came from
  (`profile_source`), and the app's Health page says when the profile is
  only the default for a bench no profile matches.
- BenchBar.app knows the `port_conflict` stop reason: "Paused: a port is in
  use" with a link to Health, instead of "Paused after repeated crashes".
- New doctor check `env_setuptools`: on Frappe v15 the env must import
  `pkg_resources` (setuptools 70 and later dropped it); `repair` installs
  `setuptools<70` into the env, and an env rebuild on v15 does the same.
- New doctor check "Formula lifecycle": a WARN when Homebrew disables one
  of the profile's Python, Node or MariaDB formulae within 90 days, a
  FAIL once it has or once brew no longer knows the formula.
  `scripts/check-profile-formulae.sh` runs the same
  check over every profile and stops a release in `release-local.sh`.
- `benchbar install --offline` skips the remote checks of both phase
  scripts.
- `benchbar mcp` has a read only `benchbar_app_list` tool (`app list
  --json --no-sites`), and `benchbar_logs_tail` takes `file`: `bench`,
  `worker` (`logs/worker.log`), `worker_error` or `previous`.
- `benchbar site list --json` carries each site's `db_name` and the
  MariaDB `db_port` (never the password).

## 0.7.2 - 2026-10-02

The BenchBar window has one main action per page and one layout for
every sheet. Nothing was removed and the CLI is unchanged.

### Changed

- The BenchBar window is calmer: each page has one main action, actions
  used less often moved into a ⋯ menu (none were removed), and every
  sheet has the same layout, button order and keys (Return confirms, Esc
  cancels). Removing a custom runner now asks first.
- Docs: refreshed for 0.7.1 and 0.7.2.

## 0.7.1 - 2026-10-02

BenchBar.app carries its own copy of the CLI, and updating the app
updates both. Homebrew and the one line installer stay; their `benchbar`
hands off to the app's when the app is installed.

### Changed

- The app has the `benchbar` CLI inside it, the same version as the app,
  and runs it. At launch, an app in `/Applications` or `~/Applications`
  links `~/.local/state/benchbar/bin/benchbar` to it, and Homebrew's and
  the one line installer's `benchbar` hand off to that link: every
  `benchbar` on the Mac is the app's version, and an app updated by
  Sparkle no longer leaves an older CLI behind. A git checkout never
  hands off, and `BENCHBAR_NO_HANDOFF=1` runs a copy as it is. Without
  the app (or with it in the Trash) each copy runs itself, as before.
- Update Now asks Sparkle, which replaces the app and its CLI where they
  are, the cask's app included; nothing runs in Terminal and BenchBar
  does not quit for it. `brew upgrade` still updates the cask's app when
  Sparkle has not, and leaves it alone when Sparkle has. Copy Command
  offers `brew upgrade askysh/tap/benchbar-app` for the cask's app. A
  build without Sparkle opens the release page.
- `brew upgrade askysh/tap/benchbar-app` replaces `brew upgrade --cask
  --greedy ...` everywhere: naming the cask is enough.
- `benchbar where` shows the new install kind `app`, the app the CLI is
  part of and the CLI it was handed off from (`handoff_from` in the
  JSON). `benchbar self-update` from the app's CLI runs `brew upgrade
  askysh/tap/benchbar-app` for the cask's app and otherwise points at
  Check for Updates.
- Doctor's "Second CLI" check knows the app's CLI: copies that hand off
  to it are fine, and one too old to hand off is named with the command
  that updates it. A helper block that names Homebrew's or the
  installer's `benchbar` stays as it is when that copy hands off.

### Fixed

- A compiled `mcp.py` (`__pycache__`) was committed by mistake and
  shipped in the Homebrew tarball.

## 0.7.0 - 2026-10-02

BenchBar installs with Homebrew: `brew install askysh/tap/benchbar
askysh/tap/benchbar-app` puts the CLI and the menu bar app on the Mac,
`brew upgrade askysh/tap/benchbar` updates the CLI and the app updates
itself. The CLI no longer keeps its state in the folder it is installed
in, every path it records stays valid across `brew upgrade` and `brew
cleanup`, and the CLI, the app, the one line installer and doctor know a
Homebrew install when they see one. `benchbar repair` moves a one line
install over to Homebrew. The one line installer stays as the
alternative.

### Changed

- The CLI's state (the remembered benches, per bench settings, run logs,
  file backups and the lock) moves out of the install folder for the one
  line installer, to `~/.local/state/benchbar`, the same path for the
  terminal, BenchBar.app and MCP clients whatever `XDG_STATE_HOME` says.
  The first run moves `~/.local/share/benchbar/.benchbar` there in one
  step and leaves a symlink, so an older copy of the CLI keeps the same
  benches; a later run makes that symlink again if it is gone. While
  another run holds that folder's lock, the move waits for a later run.
  When the two folders are on different volumes nothing is copied: the
  state stays and the new path leads to it. A git checkout keeps its
  `.benchbar` folder.
- A new CLI version alone no longer makes doctor report every bench's
  runner as outdated. The runner keeps the version that wrote it in
  `state.json`. Runners written by 0.6.1 are outdated once: `benchbar
  repair` or `benchbar service` rewrites them.
- `benchbar report` names how the CLI was installed and its state folder.
- With Homebrew's benchbar installed, the `~/.local/bin` links are
  optional: doctor's "benchbar on PATH" passes without them and `benchbar
  repair` makes none. Under Homebrew a link that leads elsewhere (the one
  line installer's copy, a Cellar folder) comes before brew's on PATH:
  repair points it at the Homebrew CLI and keeps the old link in its
  backups. A link to Homebrew's benchbar now counts as current for every
  copy of the CLI, so another copy's repair no longer points it back.
- Doctor fails "Shell helpers" when the benchbar the helper block runs is
  gone (a Cellar folder after `brew cleanup`, a checkout moved to the
  Trash): every helper would fail. `benchbar repair` rewrites the block.
- `install.sh --uninstall` says where the logs, backups and remembered
  benches are now and keeps that folder. With Homebrew's benchbar
  installed but not yet run, it first moves the checkout's state to
  `~/.local/state/benchbar` instead of deleting it with the checkout.
- Doctor's "Second CLI" no longer suggests the Trash for the one line
  installer's folder while that folder still holds the state, and for a
  git checkout it no longer says Homebrew's CLI takes over, since that
  CLI never reads the checkout's state. Under Homebrew, `benchbar repair`
  leaves a `~/.local/bin` link or helper block that runs such a checkout.
- `benchbar uninstall-service --all` removes the helper block even when
  every agent belongs to a folder that is no bench any more.
- BenchBar.app looks for Homebrew's benchbar first: `/opt/homebrew/bin`,
  then `/usr/local/bin` when that is Homebrew's benchbar too, then
  `~/.local/bin`. A path chosen in Settings still comes first. A chosen
  path inside a Cellar folder is kept as `<prefix>/opt/benchbar/bin/benchbar`,
  and one that is gone (after `brew cleanup`, or a moved checkout) falls
  back to Automatic instead of an error.
- The app's Update Now and Copy Command follow how BenchBar was
  installed. Homebrew's CLI is updated with `brew upgrade
  askysh/tap/benchbar`. An app from the `benchbar-app` cask is never
  replaced by the one line installer: Sparkle updates it in a build that
  has Sparkle, otherwise `brew upgrade --cask --greedy
  askysh/tap/benchbar-app` runs; the installer's CLI next to it is
  updated with `--no-app`. When Sparkle has the app, BenchBar stays open
  and Sparkle offers the new version.
- Where the app finds no CLI, it says to install one with `brew install
  askysh/tap/benchbar`, with the one line installer as the alternative,
  and has a button that copies the brew command.

### Added

- benchbar recognizes a Homebrew install (`<prefix>/opt/benchbar` or
  `<prefix>/Cellar/benchbar/<version>`) and keeps its state in
  `~/.local/state/benchbar`. The shell helpers, the `~/.local/bin` links,
  doctor's fix commands, the report and the MCP server then name
  `<prefix>/opt/benchbar/bin/benchbar`, which survives `brew upgrade` and
  `brew cleanup`, never a versioned Cellar path.
- `benchbar self-update` on a Homebrew install runs `brew upgrade
  askysh/tap/benchbar` after asking, never the one line installer; the
  app updates itself or comes from the cask, and a note says which. The
  JSON keeps its fields, with `install: "homebrew"`.
- `benchbar where [--json]`: how the CLI was installed (`homebrew`,
  `managed`, `checkout`, `other`), the path it records for itself, its
  state folder and the BenchBar app.
- `benchbar uninstall-service --all`: the background service of every
  bench that has a benchbar agent, after one question. Run it before
  `brew uninstall benchbar`, which cannot stop the agents.
- Two doctor warnings without a repair action: "Second CLI" when the one
  line installer's CLI and Homebrew's are both on the Mac, and
  "BenchBar.app copies" when `/Applications` and `~/Applications` both
  have the app. Nothing is deleted for you; the fix line says what to
  move to the Trash.
- The one line installer leaves to Homebrew what Homebrew installed: with
  the `benchbar` formula it skips the CLI, with the `benchbar-app` cask
  the app, and prints the brew command instead; when nothing is left it
  exits 0. An older app's Update Now fetches the newest installer, so it
  gets this too and never puts a second copy next to brew's.
- The About pane says when the command line tool is two or more minor
  versions older than the app, with the command that updates it (`brew
  upgrade askysh/tap/benchbar` for Homebrew's, `benchbar self-update`
  otherwise) and a Copy button. One minor version behind is normal while
  Homebrew catches up with a release, so it shows nothing.

- Every release has `benchbar-cli-<version>.tar.gz`, the CLI the
  Homebrew formula installs, listed in `SHA256SUMS`. Publishing a release
  updates `askysh/homebrew-tap`: the `benchbar` formula always, the
  `benchbar-app` cask for a signed release, after both were installed and
  tested. Install with `brew install askysh/tap/benchbar
  askysh/tap/benchbar-app`.

### Fixed

- The one line installer no longer fails on a clean checkout that is on
  a detached HEAD: it switches back to main, then pulls. A checkout with
  uncommitted changes still stops with the same message.

## 0.6.1 - 2026-10-01

The first signed and notarized release: the app, the zip and the DMG are
signed with a Developer ID, notarized by Apple and stapled, so the DMG
opens without the Privacy & Security trip, and the app updates itself
with Sparkle from this release on.

Cost at rest. macOS flagged BenchBar for significant energy: it ran
`benchbar status --json` for every bench every 30 seconds (every 5 once
a bench Overview had been shown), and each call started about 212
programs. Ten minutes at rest on an M4, window closed, one bench
running and one stopped, BenchBar plus the processes it starts:

| | BenchBar | its children | total |
|---|---|---|---|
| 0.6.0 | 0.12 % | 6.05 % | 6.16 % |
| 0.6.1 | 0.06 % | 0.04 % | 0.10 % |

### Changed

- `benchbar status --json` starts 5 programs instead of 212 (0.03 s of
  CPU instead of 0.86), `list --json` 4 instead of 119, with the same
  JSON. No brew, pipx or template renders, one `launchctl print`, and
  the default site is pinged once, only while the bench runs.
- `status` and `list` leave `sites[].ping_code` null; `status --ping`
  asks every site once. `site list --json` still pings each site.
- The app polls on events, not on a clock: it reads the bench's
  `logs/.benchbar` files and asks the CLI on launch, wake, after an
  action, when the popover or window opens, and in a safety check every
  5 minutes. A bench whose runner predates the heartbeat is asked once
  a minute.
- The CPU charts and the runner's speed share one sampler and stop
  while idle, in Low Power Mode, or with the menu bar hidden. The
  stopped and unknown poses play three loops, then hold still; running
  is capped at 30 frames per second.
- Doctor and app list results are kept per bench while the window is
  open; Refresh and every action ask again.
- CLI queries run at utility quality of service.

### Added

- The runner writes a heartbeat (`logs/.benchbar/heartbeat`) every 30
  seconds while the bench runs, and doctor has a "Runner heartbeat"
  check: `benchbar service` writes the new runner, `benchbar restart`
  starts it.
- The app logs every CLI call and every change of polling mode at info
  level, subsystem `com.akashmishra.benchbar`.

### Fixed

- The 5 second poll of a bench Overview kept running after the window
  was closed, until the app quit.
- Changing the poll interval cancelled a status call in flight, which
  showed a "timed out" banner.
- Leaving the Health or Apps page no longer stops a doctor or app list
  call midway.
- Resolve & Start now starts the bench like the Start button: the
  state, the site ping and the refresh follow.
- The log view no longer writes its model while drawing, and reads new
  lines in one batch.

## 0.6.0 - 2026-09-29

### Added

- Update Now: the app checks GitHub for a newer release once a day (on
  launch and wake; turn it off in General with Check for updates
  automatically) and offers Update to X in the popover and the menu bar
  menu, and a banner in the window. Update Now opens Terminal with the
  one line installer, quits BenchBar while it is replaced and opens it
  again; Copy Command and Release Notes are next to it. A benchbar that
  is a git checkout of your own gets `--app-only` and a `git pull` hint.
- `benchbar self-update`: the same update from the CLI, after asking
  (`--check`, `--json`, `--dry-run`). It never touches a bench and never
  runs `bench update`.
- Release notes start with an Update section and the command, for
  anyone on 0.5.x who opens the release page from Check for Updates.
- App, Team Profiles: Import (a `.toml` file, an https link, or a file
  dropped on the page) and Subscribe (a team's git repository of
  profiles), each reviewed before anything is written. Every row says
  where the profile comes from, shows "Outdated" when its subscription is
  behind and warns when another file with the same name hides it.
- App: a profile's ⋯ menu has Export (the branch per app, which apps to
  share, blocked when a kept app requires a dropped one, then Copy Import
  Link), Update (the diff first), Check Access, Show in Finder and Remove
  (asks first, moves the file aside).
- `benchbar://profile/import?url=` and `benchbar://profile/subscribe?url=`
  open Team Profiles with the sheet filled in; nothing happens until you
  click.
- Dependency freshness: doctor warns (`dependency_behind`) when an app
  that one of your focus apps needs, directly or through another app, is
  behind its remote branch, for example "exponent_custom_v1 (needed by
  exponent_ecr) is 30 commits / 12 days behind upstream/develop", with
  `benchbar app update NAME` as the fix. A focus app itself never gets
  the warning, and the other apps get one summary line (`apps_behind`).
  Focus apps are inferred (local changes, another branch than the
  profile's, a commit of yours in the last 14 days) and can be pinned
  with `benchbar app focus NAME`, `benchbar app unfocus NAME` and
  `benchbar app focus NAME --auto`; `benchbar app focus` lists them.
  Doctor stays read only: it reads the remotes as git last fetched them
  and says how old that is, and `benchbar doctor --fetch` (or `app focus
  --fetch`) fetches the dependencies first.
- The Apps page shows which apps are focus apps and why, how far a
  dependency is behind, a Check Remotes button that fetches the
  dependencies, and a menu to set each app to Auto, Focus or
  Ignore.
- Share team profiles. `benchbar profile export NAME` writes a copy for
  teammates: SSH aliases resolved to real hosts, each repo's default
  branch, and per app its access (`public`, `private`, `personal`) and
  the apps it requires, after a review you confirm (`--branch APP=BR`,
  `--drop APP`, `--plan`).
- `benchbar profile import FILE|URL` adds a profile someone sent (https
  only, 64 KB at most, GitHub file and gist pages fetched raw), shows the
  diff when the name exists, and checks which repos you can read.
- `benchbar profile subscribe GIT_URL` clones a team's config repo; its
  profiles join the lookup path after your own. `profile update NAME|--all`
  fetches again, shows the diff and asks; `profile remove NAME` moves an
  import or a subscription aside.
- `benchbar profile check NAME` asks git, with your own credentials,
  whether every repo of a profile can be read.
- `install --profile` leaves out the apps whose repos cannot be read,
  and every app that requires one, and lists them.
- Doctor warns with `profile_outdated` when the bench's team profile
  comes from a subscription that is behind, as of the last fetch
  (`doctor --fetch` checks the remote first).
- MCP read tools `benchbar_profile_list` and `benchbar_profile_check`.
- Team profile schema 2: `source`, `exported_from`, and per app `access`
  and `requires`. Schema 1 files keep working.
- `benchbar app add NAME|URL --dry-run --json`: the plan of an app add
  with an approval token, read only: the repo and branch, whether git can
  read it, the sites, the required apps from `hooks.py` (read from a
  shallow clone in a temp folder) and whether each resolves, and the
  steps. `--apply TOKEN --yes` runs exactly that plan, required apps
  included, without a question, and refuses a token the bench no longer
  matches.
- `benchbar mcp`: `benchbar_app_add_plan` and `benchbar_app_add`, so a
  coding agent can add an app from a pasted git URL after showing you the
  plan. Repairs and bench installs are still not tools.

### Changed

- `install.sh --yes` on a Mac that already has the CLI is an update: it
  no longer adopts a bench it finds or starts the Homebrew installer.
- `profile list --json`: `source` has two new values, `imported` and
  `subscribed`. New fields `source_url` (the URL an import or
  subscription came from, or null), `subscription`, `shadowed_by` and
  `schema`.
- `benchbar down` stops a listener on the bench's ports only when its
  folder is inside the bench; one whose folder cannot be read is left
  alone.
- Plans are bound to what they showed: an `app add` token covers the
  commit of every repo it clones, and `profile import` and `profile
  update` plans carry a `digest` that `--expect` checks (export too). The
  app passes it, so a profile that changes after Review is refused, not
  applied.
- Update Now and `benchbar self-update` install the release they
  offered: the installer comes from that release's tag with
  `--version`, not from `main`.
- A profile import or update review also covers the local file it
  replaces: an edit made after the review makes it stale.

### Fixed

- `app add --branch TAG` no longer reports a failure after a good
  install: git checks a tag out detached, so the check is the tag's
  commit, and planning the app again is not refused.
- A team profile that lists the same app twice is refused with a clear
  error; the app's Export sheet crashed on it.
- `app add` plans follow the requirements of a required app that is
  already in the bench, so an app it needs that is missing is planned too.
- Dependency freshness read `required_apps` only when an app's folder
  and package had the same name, so a folder like `apps/Raven` lost its
  dependencies. A `doctor --fetch` where some fetches failed also
  marked the answer as fresh; now it keeps the last full fetch time.
- `benchbar scan ~` and Find Benches skipped every folder named `dev`,
  so benches in `~/dev` were not found; only the system `/dev` is skipped
  now.
- `benchbar down` stopped every process listening on the bench's ports,
  also another bench's or an unrelated server's; it now stops only
  listeners that run inside the bench folder.
- Troubleshooting, Wiping a bench: what is lost comes before any
  command, and the databases are dropped while the bench folder still
  names them.
- App: Create from Bench accepts profile names with `_`, as the CLI does.

## 0.5.8 - 2026-09-29

Quick wins, and port blocks across benches. Links for Raycast and
Shortcuts drive a bench without the menu bar, each bench's page charts
its CPU and memory and says whether it matches its lockfile, and a site
can be backed up or dropped (with a backup first and its name typed
again) from the CLI and the app. VS Code or Cursor, a console and the
site's database are one click away, and `doctor --fix-hints` gives agents
just the commands. Setup plans port blocks for several benches at once
and refuses a start that would take another bench's ports. The installer
no longer ends silently without a terminal, and an emptied bench's agent
can be removed.

### Added

- `benchbar://` links for Raycast, Shortcuts and scripts: `up`, `down`,
  `restart`, `open`, `logs`, `window`, `doctor`, `console`, `db` and
  `editor`, with `bench=` (a name or a path) and `site=`. Links only
  start, stop and open things; any other route is ignored and logged. See
  the URL scheme reference page.
- `benchbar doctor --fix-hints`: only the fix commands of failing and
  warning checks, one per line, for coding agents and scripts. The exit
  code is doctor's.
- `benchbar console` and `benchbar db` (both take `--site`): bench's
  Python console and the site's MariaDB shell with the site's own user.
  In the app, Open in VS Code or Cursor (chosen in Settings), Console and
  Database on the bench page and in each site's menu, and the
  `benchbar://console`, `db` and `editor` links.
- `benchbar site backup NAME [--with-files]`, `site backups NAME` and
  `site drop NAME --confirm-site NAME`: bench's own backup, a list of a
  site's backups, and dropping a site with a backup first. Drop refuses
  without the site name typed again, and the default site needs
  `--new-default`; it removes the site's hosts line with one `sudo`
  prompt. In the app, the Sites tab backs up a site and drops it behind a
  sheet with the plan and a typed confirmation.
- The Overview tab of a bench with a lockfile shows "In sync" or "N
  differences" with the list, from `benchbar lock check --json`, on open
  and with Check Again.
- CPU and memory per bench: the Overview tab charts the last ten minutes
  while the bench runs, and the popover shows the current values. Measured
  with the same process tree walk as the runner speed, in memory only.
- Batch setup preview with stable port allocations, Automatic/Fixed modes, and
  explicit Resolve & Start. Current allocations reserve ports while stopped; stale automatic reservations
  are ignored after an external configuration change.
- `ports setup` previews ports and service changes, then asks before applying.
  `ports plan --json` and token-based `ports apply` support integrations;
  `ports check` and `ports mode` expose checks and policy. Stale previews are
  rejected before applying changes.

### Changed

- Keep the menu-bar popover compact with a bench picker, native setup actions,
  contextual site actions, and a health summary. The popover is only as tall as
  its content, lists sites that need a hosts line before the rest in natural
  name order, keeps the `site hosts` command one Copy away, and shows the first
  checks that need attention with Copy Fix, Repair and Check Again. Full
  diagnostics and expandable Terminal instructions live in the management window.
- Start, restart, and foreground start refuse running owners and unrelated
  listeners before changing process state. CLI users can confirm a stopped
  bench overlap to run one bench at a time; the app offers Resolve & Start.
  Starting an already-running bench remains a successful no-op.

### Fixed

- `benchbar install` without a terminal (run by a coding agent, or piped)
  no longer ends silently: questions with a default take the default and
  say so, and a password it cannot ask for stops with a message and the
  fix (`ADMIN_PASSWORD='...' benchbar install`, or run it in a terminal).
- `benchbar uninstall-service --bench-dir PATH` removes the agent of a
  bench folder that was emptied or deleted, instead of refusing with "No
  bench at PATH". Such an agent restarted every 20 seconds, exited with
  code 127 and grew the log. Doctor has a new check, `dead_agents`, that
  warns about any loaded benchbar agent whose runner script is missing.
- `benchbar install --port-offset N --dry-run` for a new bench shows the
  ports it will get (web 8000+N): no port clash with the benches on 8000,
  and the "Open" address uses the right port.
- The service pass of `benchbar install` checks the MariaDB the install
  chose (a running server inside the profile's range, for example
  mariadb@10.11 for v16) instead of failing on the profile's default
  formula when the bench has no saved state yet, as in a dry run.
- `benchbar install` ends with one Summary table, of its three steps; the
  service pass no longer prints a second one of its own actions.

## 0.5.7 - 2026-09-27

BenchBar finds benches that live outside the usual places. Scan Folder
searches a folder you choose, Find Benches lists what it found with full
paths, and Add Selected remembers them. Setting up the service stays a
separate step that shows the adopt plan first and refuses a running
bench. Nothing is started or changed by a scan.

### Added

- Scan Folder in the menu bar and Find Benches in the app: recursively find
  existing benches, select paths to remember, and preview management setup.
- Read-only `benchbar scan PATH --json` and persistent `benchbar register PATH ...`
  commands, with duplicate detection and warnings for unreadable folders.

### Fixed

- Same-named benches receive distinct service labels when needed, and port
  reservations recognize those labels by their working-directory ownership.
- Folder discovery preserves `/` when resolving a filesystem-root selection.
- The scan stops six folders deep, skips macOS system and media folders
  (Library, Applications, Pictures, Music, Movies, Volumes, System) and
  warns about folders that macOS privacy settings block.
- Service labels no longer rebuild the list of known benches on every
  lookup, so `list` stays fast with many remembered benches.

## 0.5.6 - 2026-09-26

Doctor knows the cleanup tool that actually deletes benches. Mole's
`mo purge` removes `env/`, `node_modules` and `dist` from projects under
`~/dev`; doctor now warns about it until the bench is in Mole's
whitelist, finds CleanMyMac when Setapp installed it, and stops flagging
the installer's own PATH block.

### Added

- Doctor check `mole`: warns when Mole is installed (as `mole`, or as a
  `mo` that is Mole's script) and the bench is not in
  `~/.config/mole/whitelist`, and passes once a plain path there is the
  bench or a folder above it, the rule Mole itself uses. When the file
  does not exist yet, the fix says to save it once with
  `mo clean --whitelist`, since a whitelist file replaces Mole's built in
  entries.

### Fixed

- The `cleanmymac` check also looks in the `Setapp` folder inside
  `/Applications` and `~/Applications`, where the Setapp copy lives.
- Doctor no longer lists the installer's `benchbar-path` block in
  `~/.zshrc` as an old block to delete by hand; removing it would take
  `benchbar` off PATH.
- `install.sh` and `scripts/macos-install-local.sh` touch BenchBar.app
  after copying it, so Finder shows the new icon after an upgrade.

## 0.5.5 - 2026-09-26

The project skin: BenchBar gets a manual, a front door and a way to
reach you. The documentation moves to its own site,
benchbar.akashmishra.com, built from `docs/` with search and a page per
command; the README becomes a short front door; the repository gets the
files a project people contribute to needs; and the app gets an About
pane with an update check, a Help menu and Report a Bug.

### App

- **About pane**: the app's version and build, the command line tool's
  version and path (from `benchbar --version`), links to the docs, the
  release notes and the source, the license line and the trademark note.
- **Check for Updates** in the About pane and the app menu: one request
  to GitHub's latest release, only when you click, with "up to date" or
  "0.6.0 available" and a button to the release page. Nothing is
  downloaded.
- **Help menu**: BenchBar Documentation (⌘?), Keyboard Shortcuts, Release
  Notes and Report a Bug. The status item's right click menu has About
  and Documentation.
- **Report a Bug**: a sheet explains what the zip holds (no secrets, no
  personal paths, no names), runs `benchbar report --json`, shows the zip
  in Finder and opens a new issue with the macOS and BenchBar versions
  filled in.
- With no bench yet, the popover points at the Install guide, and its
  hint says `benchbar adopt <path>` for a bench you already have.
- About BenchBar in the menus opens the About pane instead of the bare
  standard panel.

### Command line

- `benchbar docs [TOPIC]` opens the documentation site or a topic's page
  (install, quick-start, app, sites, apps, doctor, teams, agents, mcp,
  cli, json, runners, troubleshooting, config ...); `--print` prints the
  URL; `benchbar docs --help` lists the topics.
- `benchbar --help` ends with the docs URL.
- `benchbar doctor` prints a `see:` line with the check's section of the
  doctor guide under every `[FAIL]` (after its `fix:` line). The
  `[OK]`, `[WARN]`, `[FAIL]` and `fix:` lines and `--json` are unchanged.
- `benchbar --version` adds the installed BenchBar app's version on a
  second line; the first line is unchanged.
- `benchbar report --json` prints `{"schema_version":1,"cli_version":..,"zip":PATH,"redactions":N}`
  for the app and scripts (docs/json-schema.md).

### Repo

- `CONTRIBUTING.md`: the tests, bash 3.2 and shellcheck, idempotency,
  what a pull request needs (small, CHANGELOG, DECISIONS, tested on) and
  the AI policy. README's Contributing section now points to it.
- `CODE_OF_CONDUCT.md` (Contributor Covenant 3.0) and `SECURITY.md`
  (private vulnerability reports, what counts, latest release supported).
- Issue forms for bugs (macOS, version, install method, profile, the
  `benchbar report` zip, doctor output) and features, blank issues off
  with a link to Discussions Q&A, a pull request template with an AI
  disclosure line, `CODEOWNERS`, Dependabot for Actions and Swift, and a
  commented out `FUNDING.yml`.
- `docs/images/social-preview.png` and `docs/images/og-image.png`, drawn
  by `scripts/social-preview.swift` from the icon, the light popover and
  the runner frames.
- ROADMAP: Vouch under 1.0, once drive-by pull requests appear.

- The Code of Conduct and the security policy give
  mail@akashmishra.com for people who cannot use GitHub.

### Docs

- **A docs site** at <https://benchbar.akashmishra.com>: Astro Starlight
  in `site/`, built with Bun from the markdown in `docs/`, with search,
  dark mode that follows the system, an edit link and the last updated
  date on every page. Start (Introduction, Install, Quick start, The menu
  bar app), Guides (Benches and sites, Apps, Doctor and repair, Teams,
  Coding agents and MCP), a CLI reference with one page per command group
  (flags, exit codes, an example each), Configuration, and the existing
  JSON schema, Runners, Troubleshooting, Decisions, Releasing and Testing
  pages. `ROADMAP.md` and `CONTRIBUTING.md` stay at the repo root and
  appear as `/roadmap/` and `/contributing/`.
- Every paragraph of the old README now lives in `docs/`, rewritten into
  those pages.
- `docs/guides/doctor-and-repair.md` has a `### <check_id>` heading for
  every doctor check, with what it checks and its fix, so
  `/guides/doctor-and-repair/#<check_id>` links land on the right check.
- Every markdown file in `docs/` has `title` and `description`
  frontmatter; the duplicate `# ` headings are gone.
- `.github/workflows/docs.yml` builds the site and checks its links on
  every pull request, and deploys it to GitHub Pages on a push to `main`
  that changed the docs. `tests/test-docs.sh` checks that every doctor
  check id has its heading, that every flag in the CLI reference exists in
  `benchbar --help`, and that every page has its frontmatter.
- CI skips the CLI and app jobs when a change touches only `docs/` or
  `site/`.

- The command reference documents `benchbar docs`, `--version` and
  `report --json`; troubleshooting says how to turn the scheduler on.

### Readme

- README rewritten as the front door: logo and popover in light and dark,
  why, install, quick start, eight features and links into the new
  documentation site, about 800 words instead of 3,200. Everything it no
  longer says lives in the docs.

## 0.5.0 - 2026-09-26

BenchBar grows from a start and stop button into the place you run your
benches from: a window with every bench's sites, apps and health, Repair
from the app, a log window, apps from any GitHub repository (private
ones too), team profiles and a lockfile for the whole team, `benchbar
pull` for a production copy, and `benchbar mcp` for coding agents. A new
app icon, and the window uses the macOS 27 tab style and Liquid Glass
buttons (older macOS versions get the classic look).

### Added: the app

- **The BenchBar window** replaces the sparse Settings window: General,
  Menu Bar, Team Profiles and About, then a page per bench with Overview
  (actions, ports, the scheduler), Sites (add a site with its
  Administrator password, make one the default, the hosts fix), Apps (add
  from the registry or any GitHub URL, public or private, install on a
  site, update after a changelog preview) and Health (doctor, and Repair
  with the plan first and a live step list). The popover links into it
  (⌘M) and offers Repair when doctor found something repairable.
- A new app icon: the menu bar runner, a park bench on the run, drawn
  for Icon Composer (`macos/BenchBar/Resources/AppIcon.icon`,
  `scripts/app-icon.py`).

- A log window per bench (⌘L): follows `logs/bench.log` with smart
  scroll, search with a match count and next and previous (⌘G, ⇧⌘G), a
  filter per honcho process, errors and tracebacks in red, the previous
  log, clear, select and copy, and Open in Terminal. It survives the
  runner's log rotation and keeps at most 5000 lines.

### Added: the command line

- `benchbar mcp`: a Model Context Protocol server on stdio (stdlib only
  Python) with `benchbar_list`, `benchbar_status`, `benchbar_doctor`,
  `benchbar_logs_tail`, `benchbar_site_list`, `benchbar_up`,
  `benchbar_down` and `benchbar_restart`, each backed by the CLI's JSON.
- `benchbar logs --json` with `-nN` and `--process NAME`.
- `benchbar repair --json` streams a plan, a step event per action and a
  done event with the exit code; `--dry-run --json` prints only the plan.

- App commands. `benchbar app list [--json] [--no-sites]` shows every
  app with its branch, commit, local changes, shallow clone, version,
  the `apps.tsv` branch and the sites that have it (read with
  `bench list-apps`, cached per bench). `app add NAME|URL` gets an app
  from `config/apps.tsv` or any git URL (GitHub over HTTPS, SSH, or an
  SSH host alias from `~/.ssh/config`), with `--branch`, `--name`, and
  `--site S` or `--all-sites`: it checks access first with a git that
  never prompts, so a missing key or token fails in a second with a fix
  line, clones with `bench get-app --skip-assets` (never `--overwrite`
  or `--resolve-deps`), clones the `required_apps` of `hooks.py` after
  a second plan, installs on the sites, builds once and restarts a
  running bench. A half finished clone moves to the backups. `app
  install NAME --site S` installs an app the bench has. `app update
  NAME` fetches, shows the changelog, backs up every site that has the
  app, fast forwards, runs requirements, migrate and build; it refuses
  a dirty tree, a detached HEAD or a diverged branch, and on a failure
  prints (never runs) the way back. `app update --dry-run --json` is the
  plan for the app.
- Doctor checks `apps_txt` (an `apps.txt` line without its folder
  fails, a git app missing from `apps.txt` warns) and
  `app_branch_policy` (an app off its `apps.tsv` branch warns). Both
  read only local files and git; `repair` has no action for them.
- Team profiles: an organisation's bench recipe in a TOML file outside
  BenchBar, in `~/.config/benchbar/profiles/NAME.toml` or a folder on
  `BENCHBAR_PROFILE_PATH` (a clone of the team's config repo). It names
  a built in `base` for Python, Node and MariaDB, an optional
  `frappe_branch`, a `bundle` or `[[apps]]` with repo, branch and an
  optional commit, and optional `site` and `scheduler`. `benchbar
  install --profile NAME` uses it, and the bench keeps following it.
  `benchbar profile list [--json]`, `profile show NAME` and `profile
  create NAME --from-bench PATH [--dir DIR]` (reads a bench, never
  writes a credential or a commit). A team profile may not shadow a
  built in one.
- The team lockfile `benchbar.toml`: every app's repo, branch and
  commit in `apps.txt` order, and each site with its apps, in the same
  strict TOML subset. `benchbar lock write` writes it from the bench
  (refuses local changes or a detached HEAD unless `--allow-dirty`,
  `--no-commits` for branches only, shows the diff, backs up the old
  file), `lock check [--json]` reports drift (13 kinds, from a missing
  app to a site without an app) with no network or database, and `lock
  apply` clones missing apps, switches clean apps to the locked branch
  and fast forwards to pinned commits, then runs requirements and
  build. It never touches a site, never resets local work (ahead,
  diverged and dirty apps are skipped), and prints the site steps to run
  by hand. `--lock PATH` (remembered per bench) or `BENCHBAR_LOCK`
  points at a file kept in the team's app. Doctor gains `lock_parse`
  and `lock_drift`; `list --json` gains `benches[].lock_file`.
- Access checks before cloning (phase 01 and `app add`) run git with
  `GIT_TERMINAL_PROMPT=0` and SSH in batch mode, so a private repo fails
  at once instead of waiting on a prompt.

### Added: pull

- `benchbar pull HOST:SITE --as NAME` copies a production site over SSH
  into a new local site. It uses the latest backup that already exists on
  the server, so a plain pull writes nothing there; `--new-backup` runs
  `bench backup` first, after the production site name is typed (or
  given with `--confirm-site`), because that also deletes older backups
  on the server. The download resumes (`rsync --partial`, `scp` when the
  server has no rsync) into `<bench>/.benchbar/pulls/`, mode 0700.
- The copy keeps its stored passwords: the production `encryption_key` is
  written into the new site config through stdin and never shown or
  logged, and a probe counts the encrypted rows that decrypt. Encrypted
  backups are decrypted locally with `gpg --passphrase-fd 0`.
- Before the restore, pull compares the production apps with the bench
  and stops with the `bench get-app` commands when one is missing
  (`--skip-app APP` restores without it and says what that leaves
  behind), and stops when production frappe is newer than the bench.
- After the restore: `mute_emails`, `pause_scheduler` and
  `disable-scheduler` (unless `--keep-scheduler`), `host_name`, the
  removal of skipped apps, `bench migrate` when the apps differ,
  `clear-cache`, an optional Administrator password (`ADMIN_PASSWORD` or
  a prompt, on stdin), the hosts line, and a verify pass.
- `--replace` restores over an existing local site after a
  `bench backup --with-files` of it; `--from-dir DIR` restores a backup
  set downloaded by hand (Frappe Cloud); `--dry-run` connects read only
  and prints the plan; `--json` streams `plan`, `gate`, `progress`,
  `step` and `done` events (docs/json-schema.md).

### Changed

- The window's settings panes are laid out like System Settings: a
  header per pane, Startup, Notifications, Command line tool and
  Keyboard shortcuts on General, a runner preview on Menu Bar. The
  sidebar's benches have a context menu (start, stop, restart, open,
  show, copy path).
- `app add URL` for an app in `config/apps.tsv` follows its branch there
  when the repository has it, instead of the repository's default
  branch, so doctor does not warn about an app it just added. Raven's
  registry entry points at `github.com/frappe/raven`.
- `bench new-site` gets the MariaDB root and Administrator passwords on
  stdin, never in its arguments.
- CI runs the CLI tests in three parallel macOS shards (about 4 minutes
  per pull request, from about 13); the Linux job is gone.

### Fixed

- `app update` refuses to run when a site's app list cannot be read, so
  it never skips a site's backup or migrate.
- `pull` into a running bench pauses the bench's scheduler until the
  copy has its own `pause_scheduler` and `mute_emails`.
- A git repository or branch from a team profile or lockfile can no
  longer be read as a git option (`--` everywhere, values starting with
  `-` refused).
- The window no longer jumps wider when you open General, and a
  change's result shows only on the page it belongs to.

## 0.4.0 - 2026-09-26

Frappe v16 is a first class profile, and more than one bench runs on the
same Mac: each with its own ports, sites, settings and scheduler choice,
side by side in the menu bar. Verified on a real Mac with a v15 and a v16
bench running at once (docs/DECISIONS.md, "the v16 bench on a real Mac").

### Added

- **Frappe v16, supported.** The `v16-lts` profile (Python 3.14, Node 24)
  installs and runs end to end. `pkgconf` and `mariadb-connector-c` are
  system dependencies of every profile and on `PKG_CONFIG_PATH` (v16
  pins `mysqlclient`, which builds against them); a CI job runs the v16
  profile under mocks.
- **One MariaDB for every bench.** A bench uses the MariaDB server
  already running on 3306 when the profile accepts its version (v16
  accepts 10.6 to 11.8), so a v16 bench next to a v15 bench shares
  `mariadb@10.11` instead of installing `mariadb@11.8`.
- **Several benches side by side.** Every bench keeps its own profile,
  site, autostart, scheduler, honcho and ports in
  `.benchbar/benches/<name>-<hash>.env`; settings from before 0.4 still
  count for the default bench and move there on the next `service`,
  `adopt` or `install`. A bench without a stored profile gets it from its
  frappe version. A second bench no longer becomes the default by being
  set up; `--make-default` does that.
- **Port blocks.** A new bench that clashes with an established one moves
  to the next free block (web `8000 + n`, socketio `9000 + n`, Redis
  `11000 + n` and `13000 + n`), written with `bench set-config -g` and
  `bench setup redis` as part of the plan; `--port-offset N` picks one.
  The default bench never moves on its own.
- **Sites.** `benchbar site list`, `site add NAME` (with the Keychain
  MariaDB password, the hosts line, and apps from `apps/`),
  `site default NAME` and `site hosts`.
- **The scheduler, opt in per bench:** `benchbar service --with-schedule`
  and `--without-schedule`; `repair` keeps the choice.
- **Doctor checks from the community threads**, each with its fix:
  `full_disk_access`, `toolchain_node`, `toolchain_yarn`,
  `toolchain_pkgconfig` (the tools as the bench's launchd PATH sees them,
  so nvm's node shows up as missing), `mariadb_version` (the profile's
  range), `honcho_setuptools` (with a repair that touches only honcho's
  venv), `fork_safety`, `orphans` (stale processes on the bench's ports)
  and `scheduler`.
- **BenchBar.app with several benches:** a bench list with state, uptime
  and Start, Stop and Restart per row; the runner shows the worst state
  across all benches, with an "n of m up" count; the selected bench lists
  its sites with Open buttons, the default marked, and the `site hosts`
  fix when a hosts line is missing; a scheduler switch per bench in
  Settings.
- JSON (still `schema_version: 1`): `sites[]` in `list` and `status`,
  `scheduler` in `status`, `redis_socketio` in `ports`.
- `bench` itself is installed with `uv tool install frappe-bench` when uv
  is on PATH; pipx stays the fallback and existing pipx installs are left
  alone. Doctor names the owner.

### Changed

- **Benches never touch each other's processes.** `down`, `status` and
  the runner match honcho and socketio by their working folder: both run
  with the same relative command line in every bench, and before 0.4
  starting or stopping one bench also stopped the other's. The runner
  template is v3; run `benchbar repair` on every bench once.
- The shell block's PATH lines follow the default bench's profile, so a
  v16 bench never changes the Python and Node of your shell; phase 00
  writes the block only when there is none.
- The doctor check `wkhtmltopdf` is now `pdf_engine`: wkhtmltopdf on
  every profile (still v16's default engine) and, on v16, the Chromium
  used by Print Formats set to `chrome`, with `bench setup-chrome` as
  the fix.
- `bench init` runs with `--no-backups`: a dev bench needs no backup
  cron, and the crontab write is what fails without Full Disk Access.
- Site setup runs the bench's own Redis while it creates the site and
  installs apps (frappe v16 needs it; a new bench has none running yet),
  and stops only what it started.
- v16 sites are created with `--mariadb-user-host-login-scope=%`; v16
  calls `--no-mariadb-socket` deprecated.
- The port clash check also reports a bench that is only configured with
  the same ports, with the `--port-offset` that fixes it.
- ROADMAP.md: 0.5 is one bigger release (repair from the app, a log
  viewer, `benchbar mcp`, app installs from any GitHub repo, team
  profiles, a team lockfile and pulling a production site); the public
  launch moves to 0.6.

### Fixed

- `doctor --json` with a failing check printed a `[FAIL] Last command
  failed` line after the JSON, so the app could not read the report.
- The Python formula check read `brew leaves`, which hides a formula
  other formulae depend on (python@3.14 under pipx and uv); it now reads
  "installed on request".
- A run that ended on verify warnings no longer adds a misleading
  `[FAIL] Last command failed` line naming a command that succeeded.

## 0.3.1 - 2026-09-24

### Fixed

- `benchbar doctor` no longer reads the MariaDB root password from the
  Keychain: the live `character_set_server` query added in 0.3.0 is gone.
  Doctor is read only and the app runs it on a timer, so it must never
  touch the Keychain. The `!includedir` check stays; a missing `my.cnf`
  counts as a missing includedir.
- Phase 01 exits 2, the documented "root password unknown" code, when a
  fresh site needs the MariaDB root password and no source has it, and
  `benchbar install` reports that as a pending manual step.
- wkhtmltopdf detection prefers the official package binary in
  `/usr/local/bin` when it is the patched build, and warns (fix:
  `brew uninstall wkhtmltopdf`) when an unpatched Homebrew build earlier
  on PATH would shadow it.

## 0.3.0 - 2026-09-24

The project is now **BenchBar**: the `benchbar` command line tool, plus a
native menu bar app. Built for Frappe and ERPNext on macOS; not
affiliated with Frappe Technologies.

### Added

- **One line installer**, `install.sh`: checks macOS, the Command Line
  Tools and Homebrew (offering their installers), clones the CLI into
  `~/.local/share/benchbar` with links in `~/.local/bin` and a PATH block
  in `~/.zshrc`, installs the BenchBar app from the latest GitHub release
  (zip checked against the release's `SHA256SUMS`, unpacked with `ditto`,
  so no Gatekeeper prompt), then offers `benchbar adopt` for a bench it
  finds or `benchbar install`. Flags `--yes`, `--dry-run`, `--no-app`,
  `--app-only`, `--version vX.Y.Z`, `--uninstall`. Re-runs say
  `unchanged`.
- **The manual install steps are gone.** Phase 00 sets the MariaDB root
  password itself (generated, or `MARIADB_ROOT_PASSWORD`), applies the
  secure installation steps in SQL, and keeps the password in the macOS
  Keychain (`benchbar-mariadb`); every later step reads it from there and
  passes it through `MYSQL_PWD`. The utf8mb4 drop-in is a doctor check and
  repair action. The patched Qt wkhtmltopdf is downloaded from the pinned
  official package (`config/wkhtmltopdf.tsv`, sha256 checked) and
  installed with `installer`; on Apple Silicon Rosetta 2 is offered first
  because the package is an Intel binary, and skipping it only costs
  PDFs. The `/etc/hosts` line sits inside `# >>> benchbar >>>` markers,
  with a backup first. One `sudo` prompt covers a whole run.
- `benchbar adopt PATH`: registers an existing bench (Procfile.lean,
  runner, launchd agent, helpers, hosts line) after showing the plan and
  asking. Never runs `migrate`, `build` or `update`.
- `benchbar report [--print]`: a redacted diagnostics zip on the Desktop
  with doctor and status JSON, versions, the agent, `Procfile.lean`,
  `state.json`, log tails and the key names of the site configs. Secrets
  are masked by key name, paths and names are replaced by placeholders,
  and `REDACTIONS.txt` lists what was replaced.
- `benchbar mariadb-password`: prints the Keychain password after a
  confirmation.
- Doctor checks `MariaDB utf8mb4` and `wkhtmltopdf`, with repair actions.
- CI (`.github/workflows/ci.yml`) on pull requests and pushes to main:
  shellcheck and the CLI tests on macOS (`/bin/bash` 3.2) and Linux, an
  unsigned app build and the Swift tests, and `scripts/release-local.sh`
  whose zip, dmg and `SHA256SUMS` are uploaded as a workflow artifact.
- Releases (`.github/workflows/release.yml`): a `v*` tag drafts a GitHub
  release with the CHANGELOG section as notes. Without Developer ID
  secrets the app is ad hoc signed (`scripts/release-local.sh`); with
  them it is signed, notarized and stapled, with the Sparkle appcast and
  the Homebrew cask (`docs/releasing.md`).
- `docs/testing.md`, a three step guide for testers, and
  `docs/DECISIONS.md`.
- **BenchBar.app** (`macos/`, macOS 14+, Apple Silicon), built from the
  command line with `scripts/macos-build.sh` and installed with
  `scripts/macos-install-local.sh`:
  - an animated menu bar runner per state (sleeping, walking, running,
    stumbling, alert, question), one Core Animation keyframe animation,
    tinted for light, dark and the transparent menu bar;
  - running speed from the CPU use of the bench's process tree (libproc,
    every 2 seconds, smoothed), behind a `SpeedSource` protocol;
  - Reduce Motion support, and pausing on sleep, screen sleep, lock and
    user switching;
  - a popover with state, uptime, Start, Stop, Restart, open site, logs
    (Terminal) and folder, a read only doctor, a bench picker, repair
    hints and keyboard shortcuts;
  - a Settings window: runner picker with live preview, speed toggle,
    launch at login (`SMAppService`), notifications, CLI path;
  - notifications on crash, crash guard pause and recovery;
  - two original built in runners (a bench and a coffee cup) and custom
    runners: a folder with `manifest.json` and PNG frames, imported from
    a folder or zip with strict validation (`docs/runners.md`,
    `examples/runners/blob`).
- Versioned JSON API (`schema_version: 1`): `benchbar list --json`,
  `status --json`, `doctor --json`, and `<bench>/logs/.benchbar/state.json`
  written atomically by the runner on every transition
  (`docs/json-schema.md`).
- `stop_reason: "broken"` for a bench that cannot start until `repair`.
- Release plumbing, documented and not yet live (no Apple Developer
  account): Developer ID signing, notarization, DMG, Sparkle 2 behind a
  build flag, a Homebrew cask template and a guarded GitHub Actions
  workflow (`docs/releasing.md`).

### Changed

- `00-mac-system-deps.sh` exits 2 only when MariaDB already has a root
  password that neither the environment nor the Keychain knows; it takes
  `--yes`. `01-install-bench-and-site.sh` reads the root password from
  the Keychain and no longer passes it on the `mariadb` command line.
- The test suite runs on Linux as well as macOS (GNU stat and sed, a
  `uname` mock), so a Linux machine gives quick feedback.
- The CLI is `benchbar`; `frappe-mac` stays as a link to it.
- Agents are `com.benchbar.<bench>` and carry
  `AssociatedBundleIdentifiers` so Login Items shows them under BenchBar.
  `benchbar repair` migrates `com.frappe-mac.<bench>` agents (only for
  this bench), restarting the bench if it was running. Old plists move to
  `~/Library/LaunchAgents-disabled/<timestamp>/`.
- `up`, `down` and `restart` on a bench that still has its old agent now
  say so and point at `benchbar repair`, instead of "not installed".
- The runner runs honcho as a child, forwards SIGTERM and records the
  final state; a SIGTERM without a stop flag is a clean stop. Its
  osascript crash notification stays as a fallback and is skipped while
  BenchBar runs.
- `status --json`: `state` is now the contract value (stopped, starting,
  running, crashed, paused); launchd's word moved to `agent_state`.
- The repository is now github.com/askysh/benchbar (the old URLs
  redirect). README, AGENTS.md, the docs, the cask and the Sparkle feed use
  it.
- Names from before 0.3.0 move over once, on the next run or `repair`:
  the checkout's `.frappe-local/` becomes `.benchbar/`,
  `frappe-mac-run.sh` in the bench becomes `benchbar-run.sh` (the old file
  goes to the backups once no agent uses it), the `# >>> frappe-mac >>>`
  block in the shell rc is replaced in place by `# >>> benchbar >>>`, and
  new files carry a `benchbar-template:` header. Files are not rewritten
  for the header word alone, so MariaDB is not restarted.

### Fixed

- Reading a missing stop flag no longer prints "No such file or
  directory".
- Reloading the agent of a running bench (a repair after a template or
  setting change, `autostart on|off`) could leave it stopped and unloaded:
  `launchctl bootout` returns while the job is still shutting down, the
  immediate `bootstrap` failed, and the `load -w` fallback exits 0 without
  loading anything. The CLI now waits until launchd has let go of the job
  (up to 30 seconds), confirms the load with `launchctl print`, and fails
  the step clearly instead of reporting success.

## 0.2.0 - 2026-09-23

### Added

- `frappe-mac`, a single entrypoint (also linked into `~/.local/bin`) with `install`, `service`, `doctor`,
  `repair`, `up`, `down`, `restart`, `status`, `logs`, `fg`, `watch`,
  `autostart on|off`, `uninstall-service` and `path`. Global flags
  `--bench-dir`, `--site`, `--profile`, `--bundle`, `--dry-run`, `--yes`,
  `--json`, `--plain`.
- Background service: one launchd agent per bench
  (`com.frappe-mac.<bench>`) runs honcho with a lean Procfile (no watch,
  no schedule) through a generated runner script. The runner clears stale
  processes of this bench, refuses to start while a stop flag exists, and
  pauses auto-restart after 3 starts in 10 minutes with a macOS
  notification. The agent bakes `PATH`,
  `OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES` and `NO_PROXY=*`, uses
  `KeepAlive SuccessfulExit=false` and `ThrottleInterval 20`.
- honcho resolution in order: `PATH`, the pipx venv of `frappe-bench`,
  `env/bin/honcho`, then install with `uv pip` (or pip) as a last resort.
  The absolute path is stored.
- Shell helpers `benchup`, `benchdown`, `benchrestart`, `benchstatus`,
  `benchlogs`, `benchfg`, `benchwatch`, `benchdoctor`, `benchcd` in one
  marker block (`# >>> frappe-mac >>>`) that also carries the profile
  exports. Blocks are replaced in place only when both markers exist
  exactly, otherwise appended with a warning. The rc file is backed up
  first.
- `doctor`: read-only checks with `[OK]`, `[WARN]`, `[FAIL]` and the exact
  fix command, plus `--json`. Covers Homebrew formulae, the profile Python
  and `brew leaves`, `env/bin/python`, `bench version`, socket.io, the
  dist files referenced by `assets.json`, honcho, the generated files and
  their version headers, the agent state and last exit code, the stop
  flag, the shell block and old helper blocks, legacy per-process agents
  with their exit codes, MariaDB bind address, redis on 6379, site ping,
  `/etc/hosts`, log sizes, CleanMyMac, and port clashes between benches.
- `repair`: runs only the flagged fixes in dependency order (Python
  formula, env rebuild, honcho, node requirements, build, cache clearing,
  MariaDB bind, legacy agent migration, generated files, hosts entry, log
  rotation, redis prompt), with a backup or move-aside before every
  change and a verify pass afterwards.
- Template versioning: runner, plist, `Procfile.lean`, shell block and
  MariaDB drop-ins carry a `frappe-mac-template: <name> vN <hash>` header
  and are rewritten only when the rendered content changed. Previous
  copies go to `.frappe-local/backups/<timestamp>/`.
- Legacy agent migration: older per-process or hand-made agents are
  booted out and moved to `~/Library/LaunchAgents-disabled/<name>-<timestamp>/`.
- MariaDB `bind-address = 127.0.0.1` drop-in in
  `$(brew --prefix)/etc/my.cnf.d/` with the `!includedir` line ensured in
  `my.cnf`.
- TUI: tput colors with `NO_COLOR` and non-TTY fallbacks, a header box,
  a numbered step list with live status and timings, spinners with a
  rolling tail for long commands (last 40 lines and the log path on
  failure), a plan summary with confirmation, a summary table and a
  "Next steps" box. Full logs in `.frappe-local/logs/<timestamp>.log`.
- A lock directory (`.frappe-local/lock`) so two runs cannot overlap.
- `02-background-service.sh` as the phase wrapper for `frappe-mac service`.
- Mocked tests for launchctl, brew, lsof, pkill, pgrep, curl, osascript,
  bench, honcho, uv, pipx and sudo, covering install run twice, legacy
  migration, every doctor detection, the crash guard, scoped stop,
  dry-run, marker blocks and the phase scripts. shellcheck runs on every
  script.
- `AGENTS.md` with guidance for AI coding agents.

### Changed

- `00-mac-system-deps.sh` now writes the shell block and the utf8mb4
  MariaDB drop-in itself (with backups) instead of printing them as
  manual steps, installs formulae behind a spinner, and exits with code 2
  while manual steps remain.
- `01-install-bench-and-site.sh` refuses to move a bench that has apps or
  sites aside and points to `frappe-mac repair` instead, asks for the two
  passwords only when the site must be created, resolves the bench
  directory to an absolute path (default `~/frappe-bench`), records the
  bench and site in `.frappe-local/state.env`, and runs `get-app`,
  `new-site` and `install-app` behind a spinner.
- Status lines print `[OK]`, `[WARN]`, `[FAIL]` in brackets.
- README rewritten around `frappe-mac install` and the daily helpers.

### Fixed

- The `/etc/hosts` check matched only lines with two spaces after the
  address; it now matches any whitespace.

## Unreleased (before 0.2.0)

### Added

- Added preflight checks for running as a normal user, available disk space, and internet access.
- Added a timeout guard around `bench init`.
- Added handling for background commands that stop while waiting for terminal input.
- Added safe reuse guidance when an existing MariaDB/MySQL service is detected on port `3306`.
- Added README status badges.
- Added a roadmap file.

### Changed

- Rewrote README as a phased beginner walkthrough. Advanced flags moved after the happy path.
- Refreshed roadmap: the WSL/Windows path now lives in [askysh/frappe_wsl_dev_server](https://github.com/askysh/frappe_wsl_dev_server).

## 0.1.0 - 2026-04-25

### Added

- Initial public macOS Frappe/ERPNext local installer.
- Added profile-driven system dependency setup.
- Added bench and site setup with public app bundles.
- Added local shell tests with mocked `bench` and `git` behavior.
