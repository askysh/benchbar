#!/usr/bin/env bash
#
# harness.sh: shared setup for the mocked tests.
#
# Creates a throwaway HOME, a fake bench, a fake Homebrew prefix and puts
# tests/mocks/bin first on PATH. Every mock appends its call to $MOCK_LOG so
# a test can assert what was (not) run. Nothing touches the real machine.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT_DIR="$ROOT"
# resolved (/var is /private/var on macOS): the CLI resolves bench paths too
TMP_DIR="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/benchbar-test.XXXXXX")" && pwd -P)"
# Soft assertions (see soft_asserts below) count their failures in a file, so a failure inside
# a $(...) subshell counts too. The trap cleans up, then turns a test that recorded failures
# and otherwise ended well into a failing one.
SOFT_FILE="$TMP_DIR/soft-fails"
SOFT_ASSERTS="${BENCHBAR_SOFT_ASSERTS:-0}"
# on_exit CMD: cleanup the test needs (kill a listener, stop a server); runs in order, each in a
# subshell, before the folder is removed. So an "exit" or a set -u abort in one cleanup ends only
# that cleanup, and nothing it does changes the test's status. A cleanup that must change the
# shell of the test itself is not supported. A test never sets its own EXIT trap: that replaces
# harness_exit and a soft failure then passes (test-harness checks for it).
ON_EXIT_CMDS=""
on_exit() { ON_EXIT_CMDS="${ON_EXIT_CMDS}${1}"$'\n'; }
harness_exit() {
  local code="$?" n=0 c
  while IFS= read -r c; do
    [[ -z "$c" ]] || ( eval "$c" ) || true
  done <<<"$ON_EXIT_CMDS"
  [[ -f "$SOFT_FILE" ]] && n="$(wc -l <"$SOFT_FILE" | tr -d ' ')"
  cd / 2>/dev/null || true
  rm -rf "$TMP_DIR"
  if [[ "$code" == "0" && "$n" != "0" ]]; then
    printf 'FAIL: %s assertion(s) failed (listed above)\n' "$n" >&2
    code=1
  fi
  exit "$code"
}
trap harness_exit EXIT

export HOME="$TMP_DIR/home"
# the platform the CLI sees: a Mac, whatever the host (use_linux, or
# BENCHBAR_TEST_PLATFORM=linux before sourcing this file, switches)
export FL_PLATFORM=macos
export MOCK_STATE="$TMP_DIR/mock"
export MOCK_LOG="$MOCK_STATE/calls.log"
export MOCK_PROCS="$MOCK_STATE/procs"
export MOCK_LISTEN="$MOCK_STATE/listen"
export MOCK_BREW_PREFIX="$TMP_DIR/brew"
export MOCK_BREW_INSTALLED="python@3.11 node@22 mariadb@10.11 redis openssl@3 libffi zlib pipx pkgconf mariadb-connector-c"
export MOCK_UV_SRC="$ROOT/tests/mocks/bin/uv"
export MOCK_BREW_LEAVES="$MOCK_STATE/leaves"
export MOCK_BREW_SERVICES="$MOCK_STATE/services"
export MOCK_CURL_CODE="000"
export MOCK_PIPX_HOME="$HOME/.local/pipx"
export FL_STATE_DIR="$TMP_DIR/state"
export FL_STATE_FILE="$FL_STATE_DIR/state.env"
export FL_BACKUP_ROOT="$TMP_DIR/state/backups"
export FL_HOSTS_FILE="$TMP_DIR/hosts"
# where the official wkhtmltopdf package would put its binary (tests never look at /usr/local)
export FL_WKHTML_PKG_BIN="$TMP_DIR/usr-local-bin/wkhtmltopdf"
export FL_RC_FILE="$HOME/.zshrc"
export FL_UP_WAIT_SECS=2
# a run that meets a live lock refuses at once (a production run waits a few seconds first)
export FL_LOCK_WAIT_SECS=0
# the status and doctor probes (Redis ports, a site's Host) talk to 127.0.0.1
# in bash: off, so no test ever meets a real service of this machine; the
# tests of the probes set FL_LOCAL_PROBES=1 and bring their own listeners
export FL_LOCAL_PROBES=0
# every FL_* and BENCHBAR_* test seam below is read only when this is 1;
# a production run ignores them (maintainers/DECISIONS.md)
export FL_TESTING=1
# the sudo function (lib/frappe-local/sudo.sh) runs this program: the mock
export FL_SUDO_BIN="$ROOT/tests/mocks/bin/sudo"
export FL_KILL_CMD=mockkill
export BENCHBAR_KILL_CMD=mockkill
export FL_APP_DIRS="$HOME/Applications"
# a name that is on no PATH, so the Mac running the suite does not leak its own Mole
export FL_MOLE_CMDS=benchbar-test-no-mole
export NO_COLOR=1
# the suite may run as root on a Linux machine; the CLI must still see a normal user
export FL_EFFECTIVE_UID=501
# the system part of the bench's (launchd) PATH: no /usr/local/bin, so a node
# or yarn of the machine running the suite never stands in for the mocks'
export FL_LAUNCHD_PATH_SYSTEM=/usr/bin:/bin:/usr/sbin:/sbin
# the macOS account name the CLI uses (a MariaDB socket account is named after it)
export FL_OS_USER=tester
export SHELL=/bin/zsh
unset BENCH_DIR SITE_NAME FL_DRY_RUN FL_ASSUME_YES 2>/dev/null || true
# the Mac app's marker and a process tree under it (the ps mock answers it): this CLI is a child
# of a bash that is a child of BenchBar.app, so a run that says BENCHBAR_SUDO=gui or
# BENCHBAR_NONINTERACTIVE=0 passes fl_person_env_ok like the app's own runs do.
# tests/test-person-guard.sh changes the tree and the variable to see it refuse.
export BENCHBAR_APP_PID=4200 FL_PERSON_SELF_PID=4201
# benchbar mcp keeps the 0.9.0 gates in every test but tests/test-mcp-approvals.sh: with no elicitation an apply
# runs at once (BENCHBAR_MCP_APPROVAL=client). That test asks for the layered default itself.
export BENCHBAR_MCP_APPROVAL=client

mkdir -p "$HOME/Library/LaunchAgents" "$MOCK_STATE/agents" "$FL_STATE_DIR" "$MOCK_BREW_PREFIX/etc/my.cnf.d" \
  "$MOCK_BREW_PREFIX/opt/python@3.11/bin" "$MOCK_PIPX_HOME/venvs/frappe-bench/bin" "$HOME/.local/bin"
: >"$MOCK_LOG"; : >"$MOCK_PROCS"; : >"$MOCK_LISTEN"; : >"$MOCK_BREW_SERVICES"
# the plan token key: a real install makes it at its first plan; made here so a
# test that checks "a dry run writes nothing" is not the first plan
(umask 077; printf '%s\n' 5eed5eed5eed5eed5eed5eed5eed5eed5eed5eed5eed5eed5eed5eed5eed5eed >"$FL_STATE_DIR/plan-key")
# a fixed plan clock, so two plans of one test never straddle a token window
export FL_PLAN_NOW=1795000000
# 50 GB free on every volume (the df mock): the installer's 10 GB check must
# not depend on the runner's disk, which is sometimes below it. A test of
# the check writes its own value.
printf '%s' 52428800 >"$MOCK_STATE/df_avail_kb"
printf 'python@3.11\nnode@22\nmariadb@10.11\nredis\n' >"$MOCK_BREW_LEAVES"
printf "%s\\n" "$MOCK_BREW_INSTALLED" | tr " " "\\n" >"$MOCK_STATE/installed"
mkdir -p "$MOCK_STATE/pstree"
printf '1 /Applications/BenchBar.app/Contents/MacOS/BenchBar
' >"$MOCK_STATE/pstree/4200"
printf '4200 /bin/bash
' >"$MOCK_STATE/pstree/4201"
mkdir -p "$MOCK_BREW_PREFIX/opt/node@22/bin" "$MOCK_BREW_PREFIX/opt/mariadb@10.11/bin"
cp "$ROOT/tests/mocks/python3.11" "$MOCK_BREW_PREFIX/opt/python@3.11/bin/python3.11"
cp "$ROOT/tests/mocks/node" "$ROOT/tests/mocks/npm" "$ROOT/tests/mocks/yarn" "$MOCK_BREW_PREFIX/opt/node@22/bin/"
cp "$ROOT/tests/mocks/mariadb" "$MOCK_BREW_PREFIX/opt/mariadb@10.11/bin/mariadb"
mkdir -p "$MOCK_BREW_PREFIX/bin"
# on the bench's (launchd) PATH, which does not include tests/mocks/bin
cp "$ROOT/tests/mocks/bin/pkg-config" "$ROOT/tests/mocks/bin/_mocklib.sh" "$MOCK_BREW_PREFIX/bin/"
chmod +x "$MOCK_BREW_PREFIX"/opt/*/bin/*
# MariaDB runs on 3306 on a set up machine (tests of a stopped server clear this)
printf '3306 111 mariadbd 127.0.0.1\n' >"$MOCK_LISTEN"
# the user typed a sudo password a moment ago: "sudo -n" works until something runs "sudo -k"
touch "$MOCK_STATE/sudo_cred"
printf '127.0.0.1 localhost\n' >"$FL_HOSTS_FILE"
printf '[client-server]\n!includedir %s/etc/my.cnf.d\n' "$MOCK_BREW_PREFIX" >"$MOCK_BREW_PREFIX/etc/my.cnf.d/../my.cnf"
printf '# test zshrc\nexport EDITOR=vim\n' >"$HOME/.zshrc"
# the utf8mb4 drop-in is in place on a set up machine; tests of phase 00 remove it first
SCRIPT_DIR="$ROOT" bash -c '. "$1/lib/frappe-local/ui.sh"; . "$1/lib/frappe-local/templates.sh"; fl_template_render mariadb-frappe.cnf' _ "$ROOT" \
  >"$MOCK_BREW_PREFIX/etc/my.cnf.d/frappe.cnf"
# config with the checksum of the mocked wkhtmltopdf download (the curl mock writes "stub download")
export FL_CONFIG_DIR="$TMP_DIR/config"
mkdir -p "$FL_CONFIG_DIR"; cp "$ROOT"/config/*.tsv "$FL_CONFIG_DIR/"
printf 'stub download\n' >"$MOCK_STATE/download_payload"
STUB_SHA="$(shasum -a 256 "$MOCK_STATE/download_payload" | awk '{print $1}')"
# (the macOS row and the Linux .deb rows alike)
sed -e "s/81a66b77b508fede8dbcaa67127203748376568b3673a17f6611b6d51e9894f8/${STUB_SHA}/" \
    -e "s/4f723b2691ad8638a9df960e0421d346d7315083e3583a334f33362280ddba15/${STUB_SHA}/" \
    -e "s/2095f20256661ebf0983b9311168596c9d012666e21a94bc24f304db6ac69ec5/${STUB_SHA}/" "$ROOT/config/wkhtmltopdf.tsv" >"$FL_CONFIG_DIR/wkhtmltopdf.tsv"
cp "$ROOT/tests/mocks/honcho" "$MOCK_PIPX_HOME/venvs/frappe-bench/bin/honcho"
chmod +x "$MOCK_PIPX_HOME/venvs/frappe-bench/bin/honcho"
export PATH="$ROOT/tests/mocks/bin:$PATH"

FM="$ROOT/benchbar"
# the CLI's own version, so a release bump needs no test edits
VER="$(sed -n 's/^FL_VERSION="\(.*\)"$/\1/p' "$FM")"

# use_mocks_without NAME...: PATH holds a copy of the mocks without the named
# commands, and no folder that has any of them (a uv or pipx of the machine
# running the suite): the Mac of a first time user. use_all_mocks puts it back.
SAVED_PATH="$PATH"
use_mocks_without() {
  local d="$TMP_DIR/mocks-without" n dir newpath="" parts hit
  rm -rf "$d"; mkdir -p "$d"; cp -R "$ROOT/tests/mocks/." "$d/"
  for n in "$@"; do rm -f "$d/bin/$n"; done
  IFS=: read -r -a parts <<<"$SAVED_PATH"
  for dir in "${parts[@]}"; do
    if [[ "$dir" == "$ROOT/tests/mocks/bin" ]]; then dir="$d/bin"; fi
    hit=0
    for n in "$@"; do [[ -x "$dir/$n" ]] && hit=1; done
    [[ "$hit" == "0" ]] && newpath="${newpath:+${newpath}:}${dir}"
  done
  PATH="$newpath"
  for n in "$@"; do ! command -v "$n" >/dev/null 2>&1 || fail "use_mocks_without: ${n} is still on PATH ($(command -v "$n"))"; done
  command -v python3 >/dev/null 2>&1 || fail "use_mocks_without: python3 left PATH with the folders that hold ${*}"
}
use_all_mocks() { PATH="$SAVED_PATH"; }

# ---------------------------------------------------------------- platform

# use_linux: the CLI sees Ubuntu on x86_64 under WSL. Call it right after
# sourcing this file, before any CLI run (or set BENCHBAR_TEST_PLATFORM=linux
# before sourcing). Sets FL_PLATFORM, MOCK_UNAME, FL_PROC_VERSION (mentions
# microsoft), FL_WSLINFO (the wslinfo mock), FL_PROC_DIR (add_proc's third argument is /proc/PID/cwd),
# FL_OS_RELEASE, XDG_CONFIG_HOME with the systemd user unit folder, SHELL and
# FL_RC_FILE (bash), a fake uv Python and fnm Node (the mocks copied to where
# fl_python_bin and fl_node_bin look) and the apt package set dpkg-query reads.
use_linux() {
  local v m
  export FL_PLATFORM=linux MOCK_UNAME=Linux
  export FL_PROC_VERSION="$MOCK_STATE/proc_version" FL_PROC_DIR="$MOCK_STATE/proc" FL_OS_RELEASE="$MOCK_STATE/os-release"
  mkdir -p "$FL_PROC_DIR"
  # the memory size the CLI reads (a test of its own sets FL_MEMINFO again): 16 GB, never this machine's
  export FL_MEMINFO="$MOCK_STATE/meminfo"
  printf 'MemTotal:       16777216 kB\n' >"$FL_MEMINFO"
  printf 'Linux version 6.6.0-microsoft-standard-WSL2 (root@build) (gcc) #1 SMP\n' >"$FL_PROC_VERSION"
  printf 'NAME="Ubuntu"\nID=ubuntu\nID_LIKE=debian\nVERSION_ID="24.04"\n' >"$FL_OS_RELEASE"
  # wslinfo: the mock's networking mode (MOCK_WSL_NETMODE, mirrored unless a test says nat), never this machine's
  export FL_WSLINFO="$ROOT/tests/mocks/bin/wslinfo"
  export XDG_CONFIG_HOME="$HOME/.config"
  unset XDG_STATE_HOME XDG_DATA_HOME UV_PYTHON_INSTALL_DIR FNM_DIR 2>/dev/null || true
  mkdir -p "$XDG_CONFIG_HOME/systemd/user"
  export SHELL=/bin/bash
  export FL_RC_FILE="$HOME/.bashrc"
  [[ -f "$FL_RC_FILE" ]] || printf '# test bashrc\nexport EDITOR=vim\n' >"$FL_RC_FILE"
  for v in 3.11 3.14; do
    mkdir -p "$HOME/.local/share/uv/python/cpython-${v}.9-linux-x86_64-gnu/bin"
    cp "$ROOT/tests/mocks/python3.11" "$HOME/.local/share/uv/python/cpython-${v}.9-linux-x86_64-gnu/bin/python${v}"
  done
  for v in 22 24; do
    m="$HOME/.local/share/fnm/node-versions/v${v}.11.0/installation/bin"
    mkdir -p "$m"
    cp "$ROOT/tests/mocks/node" "$ROOT/tests/mocks/npm" "$ROOT/tests/mocks/yarn" "$m/"
  done
  chmod +x "$HOME"/.local/share/uv/python/*/bin/* "$HOME"/.local/share/fnm/node-versions/*/installation/bin/*
  printf '%s\n' mariadb-server mariadb-client redis-server build-essential pkg-config libmariadb-dev libssl-dev libffi-dev zlib1g-dev git curl zip >"$MOCK_STATE/apt_installed"
}
if [[ "${BENCHBAR_TEST_PLATFORM:-}" == "linux" ]]; then use_linux; fi

# ---------------------------------------------------------------- asserts

# fail MSG: stops the test. After "soft_asserts on" it records the failure and carries on, so
# the later assertions of the file report too; the test then exits 1 at its end.
fail() {
  printf 'FAIL: %s\n' "$*" >&2
  if [[ "${SOFT_ASSERTS:-0}" == "1" ]]; then printf 'x\n' >>"$SOFT_FILE"; return 0; fi
  exit 1
}
# fail_now MSG: stops the test even in soft mode (a later step depends on this one)
fail_now() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
# soft_asserts on|off: a block of independent checks reports all its failures; turn it off
# (or call soft_checkpoint) before a step that needs the checks above it to hold.
# BENCHBAR_SOFT_ASSERTS=1 turns it on for every test, to see everything a change broke.
soft_asserts() { if [[ "$1" == "on" ]]; then SOFT_ASSERTS=1; else SOFT_ASSERTS=0; fi; }
# soft_checkpoint: stops the test now if a soft assertion failed before this line
soft_checkpoint() {
  [[ -s "$SOFT_FILE" ]] || return 0
  printf 'FAIL: %s assertion(s) failed before this point\n' "$(wc -l <"$SOFT_FILE" | tr -d ' ')" >&2
  exit 1
}
assert_eq() { [[ "$1" == "$2" ]] || fail "expected [$1], got [$2] ${3:-}"; }
assert_contains() { case "$1" in *"$2"*) ;; *) fail "expected output to contain [$2] ${3:-}"$'\n'"--- output ---"$'\n'"$1" ;; esac; }
assert_not_contains() { case "$1" in *"$2"*) fail "expected output NOT to contain [$2] ${3:-}"$'\n'"--- output ---"$'\n'"$1" ;; esac; }
assert_file() { [[ -e "$1" ]] || fail "expected file ${1} ${2:-}"; }
assert_no_file() { [[ ! -e "$1" ]] || fail "expected no file ${1} ${2:-}"; }
assert_calls_contain() { grep -q -E "$1" "$MOCK_LOG" || fail "expected a mock call matching [$1] ${2:-}"$'\n'"--- calls ---"$'\n'"$(cat "$MOCK_LOG")"; }
assert_calls_not_contain() { ! grep -q -E "$1" "$MOCK_LOG" || fail "expected no mock call matching [$1] ${2:-}"$'\n'"--- calls ---"$'\n'"$(cat "$MOCK_LOG")"; }
assert_status() {
  local expected="$1" actual=0
  shift
  set +e; "$@" >/dev/null 2>&1; actual="$?"; set -e
  [[ "$actual" == "$expected" ]] || fail "expected exit ${expected}, got ${actual}: $*"
}
run_fm() {
  # run_fm ARGS...: runs frappe-mac, captures output and exit code in OUT and CODE
  set +e
  OUT="$("$FM" "$@" 2>&1)"
  CODE="$?"
  set -e
}
# run_fm_split ARGS...: as run_fm, with the streams kept apart: OUT is stdout, ERR is stderr
# (also in $MOCK_STATE/stderr), no terminal on stdin. For JSON, and to assert where a message went.
run_fm_split() {
  set +e
  OUT="$("$FM" "$@" 2>"$MOCK_STATE/stderr" </dev/null)"
  CODE="$?"
  ERR="$(cat "$MOCK_STATE/stderr")"
  set -e
}
# run_fm_tty ARGS...: as run_fm, with a terminal (a pty) on stdin, the one thing a
# person at a prompt has and an agent's plain shell lacks; stdout and stderr stay a pipe
run_fm_tty() {
  set +e
  OUT="$(python3 -c '
import os, pty, subprocess, sys
master, slave = pty.openpty()
p = subprocess.run(sys.argv[1:], stdin=slave, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
sys.stdout.buffer.write(p.stdout)
sys.exit(p.returncode)' "$FM" "$@" 2>&1)"
  CODE="$?"
  set -e
}
reset_calls() { : >"$MOCK_LOG"; }
# BSD stat on macOS, GNU stat on Linux (the suite also runs on Linux machines).
if stat --version >/dev/null 2>&1; then STAT_GNU=1; else STAT_GNU=0; fi
# sed_inplace SCRIPT FILE: edit a file in place without the BSD/GNU "-i" difference
sed_inplace() { sed "$1" "$2" >"$2.tmp" && mv "$2.tmp" "$2"; }
# mtime_of FILE: modification time in seconds
mtime_of() { if [[ "$STAT_GNU" == "1" ]]; then stat -c %Y "$1"; else stat -f %m "$1"; fi; }

# mkgz FILE [TEXT]: a real gzip file, the way a backup reader checks it (gzip -t)
mkgz() { printf '%s\n' "${2:-dump}" | gzip -c >"$1"; }
# mktar FILE: a real tar archive with one member (tar -tf reads it)
mktar() {
  local d
  d="$(mktemp -d "${TMP_DIR}/mktar.XXXXXX")"
  printf 'x\n' >"$d/member"
  tar -cf "$1" -C "$d" member
  rm -rf "$d"
}

# Snapshot of every file (path, size, mtime) under the given dirs, for
# "second run writes nothing" assertions.
snapshot() {
  find "$@" -type f 2>/dev/null | sort | while IFS= read -r f; do
    if [[ "$STAT_GNU" == "1" ]]; then stat -c '%n %s %Y' "$f"; else stat -f '%N %z %m' "$f"; fi
  done
}

# ---------------------------------------------------------------- fake bench

make_fake_bench() {
  local dir="$1" site="${2:-macdev}"
  mkdir -p "$dir/apps/frappe/node_modules/socket.io" "$dir/apps/frappe/frappe/public/dist/js" "$dir/apps/frappe/frappe/public/dist/css" \
    "$dir/sites/$site" "$dir/sites/assets" "$dir/env/bin" "$dir/logs" "$dir/config" "$dir/apps/erpnext"
  printf 'frappe\nerpnext\n' >"$dir/sites/apps.txt"
  printf '%s\n' "$site" >"$dir/sites/currentsite.txt"
  # the database name and a password that must never reach any output
  printf '{\n "db_name": "_%s",\n "db_password": "fake-db-pw"\n}\n' "$site" >"$dir/sites/$site/site_config.json"
  cat >"$dir/sites/common_site_config.json" <<JSON
{
 "default_site": "$site",
 "redis_cache": "redis://127.0.0.1:13000",
 "redis_queue": "redis://127.0.0.1:11000",
 "socketio_port": 9000,
 "webserver_port": 8000
}
JSON
  printf 'x\n' >"$dir/apps/frappe/frappe/public/dist/js/desk.bundle.ABC123.js"
  printf 'x\n' >"$dir/apps/frappe/frappe/public/dist/css/desk.bundle.DEF456.css"
  ln -s "$dir/apps/frappe/frappe/public" "$dir/sites/assets/frappe"
  cat >"$dir/sites/assets/assets.json" <<JSON
{
    "desk.bundle.js": "/assets/frappe/dist/js/desk.bundle.ABC123.js",
    "desk.bundle.css": "/assets/frappe/dist/css/desk.bundle.DEF456.css"
}
JSON
  make_fake_env_python "$dir"
  printf 'redis_cache: redis-server config/redis_cache.conf\nweb: bench serve --port 8000\n' >"$dir/Procfile"
}

make_fake_env_python() {
  local dir="$1"
  mkdir -p "$dir/env/bin"
  cp "$ROOT/tests/mocks/env-python" "$dir/env/bin/python"
  chmod +x "$dir/env/bin/python"
}

# add_proc PID CMDLINE: adds a line to the fake process table used by pgrep/pkill
# add_proc PID CMDLINE [CWD]: CWD is what lsof reports as its working folder
add_proc() {
  printf '%s %s\n' "$1" "$2" >>"$MOCK_PROCS"; printf '%s %s\n' "$1" "$2" >>"$MOCK_STATE/ever_procs"
  if [[ -n "${3:-}" ]]; then
    mkdir -p "$MOCK_STATE/cwd" "$MOCK_STATE/proc/$1"; printf '%s' "$3" >"$MOCK_STATE/cwd/$1"
    # what /proc/PID/cwd is on Linux (use_linux points FL_PROC_DIR here)
    ln -sfn "$3" "$MOCK_STATE/proc/$1/cwd"
  fi
}
# add_listener PORT PID CMD ADDR: a fake TCP listener for the lsof mock
add_listener() { printf '%s %s %s %s\n' "$1" "$2" "$3" "${4:-127.0.0.1}" >>"$MOCK_LISTEN"; }
# keychain_get: the MariaDB root password the security mock stored
keychain_get() { cat "$MOCK_STATE/keychain/benchbar-mariadb--root" 2>/dev/null || true; }
# mariadb_pw: the root password the mariadb mock currently expects (empty: none)
mariadb_pw() { cat "$MOCK_STATE/mariadb_root_pw" 2>/dev/null || true; }
# set_agent LABEL STATE PID EXIT: a fake loaded launchd agent
set_agent() {
  printf 'state = %s\npid = %s\nlast exit code = %s\n' "$2" "${3:-}" "${4:-0}" >"$MOCK_STATE/agents/$1"
}

# jget FILE_OR_DASH EXPR: evaluates a Python expression on the parsed JSON
# document `d` (reads stdin for "-"), for asserting JSON output.
jget() {
  local src="$1" expr="$2"
  # a document that does not parse is printed to stderr, so a CI log shows what the CLI wrote
  if [[ "$src" == "-" ]]; then
    python3 -c "
import json,sys
raw=sys.stdin.read()
try: d=json.loads(raw)
except Exception as e:
    sys.stderr.write('jget: not JSON (%s)\\n--- document ---\\n%s\\n--- end ---\\n' % (e, raw[:4000])); raise
print($expr)"
  else
    python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print($expr)" "$src"
  fi
}
