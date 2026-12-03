### Install

- `benchbar install` asks "Start this bench when you log in?" at a terminal. On a Mac or Linux machine with 8 GB of RAM or less the default is no, so a new bench no longer starts at every login and uses 1 to 1.5 GB of RAM you did not ask for. `--autostart on|off` chooses without a question, and `--yes` or `BENCHBAR_NONINTERACTIVE=1` use the RAM based default. The plan, the plan JSON (`autostart`, `autostart_source`, `ram_bytes`) and the new "Starts at login" box at the end say what starts at login (the bench, MariaDB), what it costs and how to change it (#306, #308).

### Command line

- `benchbar doctor` has a new check, `low_ram_autostart`: a warning, never a failure, on a machine with 8 GB of RAM or less when the bench or Homebrew's MariaDB starts at login. It says how much RAM they use now, the fix is `benchbar autostart off`, and `doctor --ack low_ram_autostart` silences it. `repair` offers the fix as a question and never runs it under `--yes` (#307).
- `benchbar status --json` has a `memory` object: the resident bytes of the bench's processes, MariaDB and Redis right now (`bench_bytes`, `mariadb_bytes`, `redis_bytes`, `total_bytes`), from one `ps` (#308).

### New defaults

- A new install on a machine with 8 GB of RAM or less has autostart off. Larger machines keep it on, and an existing bench keeps its setting. MariaDB still starts at login from Homebrew on every machine; `brew services stop mariadb@10.11` stops it (#306).

### Docs

- A new FAQ entry, "My Mac is slow after installing BenchBar", covers autostart, MariaDB at login, memory pressure and a short `trustd` spike after a large install. The README links to it (#308).
