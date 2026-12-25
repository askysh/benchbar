### Command line

- `benchbar profile edit NAME` changes a team profile of your own without opening its file: base, description, site, scheduler, branches and apps, with a review first and your comments kept. `--as NEW` writes your own copy of a built in, imported or subscribed profile (#486).
- A team profile can name its own Node and Python (`node = "26"`, `python = "3.12"`), which replace the ones of its base on macOS and Linux. Such a file is `schema = 3`; a benchbar before 0.9.1 refuses it (#486).
- `benchbar profile refresh` gets newer Python, Node and MariaDB versions for the built in profiles without a new BenchBar, and never older ones. `benchbar doctor --fetch` says when there are any, and the fix of a formula that Homebrew disables names it first (#486).
- `benchbar profile show NAME --json` prints one profile with what its file sets and what its base gives, and `profile list --json` says whether a profile can be edited and why not (#486).
- The token of `benchbar install` and `benchbar repair` covers the Python and Node of the profile, so a plan made before the profile changed is refused (#486).

- `benchbar repair` installs the profile's Python with Homebrew when it is missing, as it did with uv on Linux, before it rebuilds the env. On Linux the systemd unit and the shell block name the Node that the same repair installed, so one repair is enough (#486).
- The shell block keeps the MariaDB of the default bench. Setting up or repairing another bench could point it at a MariaDB that no bench runs (#486).

### Install

- `benchbar install` checks for newer versions of the built in profiles before its plan, 5 seconds at most. Without a network it goes on with the ones it has (#486).

### For contributors

- A pull request that changes only `config/release-profiles.tsv` may target `main`, like a docs only one: it reaches users without a release. CI still tests it like code (#486).
