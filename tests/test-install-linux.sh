#!/usr/bin/env bash
#
# The Linux install path under mocks: phase 00 (apt, uv, fnm, MariaDB over its
# unix socket, the utf8mb4 drop-in, Redis, the wkhtmltopdf .deb, the shell
# block), the MariaDB root password file, phase 01's Linux defaults, the
# benchbar install entry point and the hosts functions that do nothing here.
# shellcheck source=tests/lib/harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"
use_linux

# ---- the machine: Ubuntu 24.04 with systemd, a socket-only MariaDB root
XBIN="$MOCK_STATE/xbin"; FRESHBIN="$MOCK_STATE/fresh/bin"
mkdir -p "$XBIN" "$FRESHBIN"
# the mocks look for their helpers next to bin/ (env-python, honcho, python3.11)
for f in "$ROOT"/tests/mocks/*; do [[ -f "$f" ]] && ln -sf "$f" "$MOCK_STATE/fresh/${f##*/}"; done
cp "$ROOT/tests/mocks/bin/_mocklib.sh" "$XBIN/"
cp "$ROOT/tests/mocks/mariadb" "$XBIN/mariadb"
# a systemctl for the system units mariadb and redis-server: active when their
# apt package is installed (apt starts them), until stopped; start clears that
cat >"$XBIN/systemctl" <<'MOCK'
#!/usr/bin/env bash
. "$(dirname "$0")/_mocklib.sh"
# the user units belong to the shared systemctl mock
for a in "$@"; do [[ "$a" == "--user" ]] && exec "__ROOT__/tests/mocks/bin/systemctl" "$@"; done
mock_log "$@"
args=()
for a in "$@"; do case "$a" in --quiet|--no-pager) ;; *) args+=("$a") ;; esac; done
verb="${args[0]:-}"; unit="${args[1]:-}"
case "$unit" in mariadb) pkg=mariadb-server ;; redis-server) pkg=redis-server ;; *) pkg="" ;; esac
case "$verb" in
  is-active)
    [[ -n "$pkg" && ! -f "$MOCK_STATE/stopped_$unit" ]] && grep -qx "$pkg" "$MOCK_STATE/apt_installed" 2>/dev/null && exit 0
    exit 3 ;;
  start|restart) rm -f "$MOCK_STATE/stopped_$unit" ;;
  stop) touch "$MOCK_STATE/stopped_$unit" ;;
esac
exit 0
MOCK
sed_inplace "s#__ROOT__#$ROOT#" "$XBIN/systemctl"; chmod +x "$XBIN/systemctl"
chmod +x "$XBIN/systemctl" "$XBIN/mariadb"
# the mock tools minus uv and fnm: the installers below put those in place
for f in "$ROOT"/tests/mocks/bin/*; do
  case "${f##*/}" in uv|fnm) ;; *) ln -sf "$f" "$FRESHBIN/${f##*/}" ;; esac
done
# no uv or fnm of the machine running the suite either
export PATH="$XBIN:$FRESHBIN:/usr/bin:/bin"
export FL_MARIADB_BIN="$XBIN/mariadb"
export FL_MYSQL_CONF_DIR="$MOCK_STATE/mysql-conf.d" FL_SYSTEMD_RUN_DIR="$MOCK_STATE/run-systemd" FL_MARIADB_DATA_DIR="$MOCK_STATE/var-lib-mysql"
export MOCK_MARIADB_ROOT_SOCKET_ONLY=1
mkdir -p "$FL_SYSTEMD_RUN_DIR"
# the installers' scripts the curl mock serves: they put wrappers around the mocks in place
key() { printf '%s' "$1" | tr -c 'A-Za-z0-9' '_'; }
mkdir -p "$MOCK_STATE/http"
cat >"$MOCK_STATE/http/$(key https://astral.sh/uv/install.sh)" <<SCRIPT
#!/bin/sh
mkdir -p "\$HOME/.local/bin"
printf '#!/usr/bin/env bash\nexec "$ROOT/tests/mocks/bin/uv" "\$@"\n' >"\$HOME/.local/bin/uv"
chmod +x "\$HOME/.local/bin/uv"
printf 'UV_NO_MODIFY_PATH=%s\n' "\$UV_NO_MODIFY_PATH" >>"$MOCK_STATE/installer_env"
SCRIPT
cat >"$MOCK_STATE/http/$(key https://fnm.vercel.app/install)" <<SCRIPT
#!/usr/bin/env bash
dir=""; rel=""; while [[ "\$#" -gt 0 ]]; do case "\$1" in --install-dir) dir="\$2"; shift 2 ;; --release) rel="\$2"; shift 2 ;; *) shift ;; esac; done
printf 'fnm installer args: --install-dir %s --release %s\n' "\$dir" "\$rel" >>"$MOCK_STATE/installer_env"
mkdir -p "\$dir"
printf '#!/usr/bin/env bash\nexec "$ROOT/tests/mocks/bin/fnm" "\$@"\n' >"\$dir/fnm"
chmod +x "\$dir/fnm"
SCRIPT
# the installers are pinned by URL and sha256 (INST-9); a test is a mirror, so it
# names its own URLs and the sums of the scripts above
export UV_INSTALLER_URL=https://astral.sh/uv/install.sh FNM_INSTALLER_URL=https://fnm.vercel.app/install
UV_INSTALLER_SHA256="$(shasum -a 256 "$MOCK_STATE/http/$(key "$UV_INSTALLER_URL")" | awk '{print $1}')"
FNM_INSTALLER_SHA256="$(shasum -a 256 "$MOCK_STATE/http/$(key "$FNM_INSTALLER_URL")" | awk '{print $1}')"
export UV_INSTALLER_SHA256 FNM_INSTALLER_SHA256

run00() { set +e; OUT="$("$ROOT/00-linux-system-deps.sh" "$@" 2>&1)"; CODE=$?; set -e; }
run01() { set +e; OUT="$("$ROOT/01-install-bench-and-site.sh" "$@" 2>&1)"; CODE=$?; set -e; }
pw_file() { printf '%s' "$FL_STATE_DIR/secrets/mariadb-root"; }
perm_of() { if [[ "$STAT_GNU" == "1" ]]; then stat -c %a "$1"; else stat -f %Lp "$1"; fi; }
count_calls() { grep -c -E "$1" "$MOCK_LOG" || true; }

fresh_machine() {
  : >"$MOCK_STATE/apt_installed"
  : >"$MOCK_LISTEN"
  rm -rf "$HOME/.local/share/uv" "$HOME/.local/share/fnm" "$HOME/.local/bin/uv" "$FL_STATE_DIR/secrets" "$FL_STATE_DIR/downloads" \
    "$FL_MYSQL_CONF_DIR" "$MOCK_STATE/installer_env" "$MOCK_STATE/stopped_mariadb" "$MOCK_STATE/stopped_redis-server"
  mkdir -p "$FL_MYSQL_CONF_DIR"
  rm -f "$MOCK_STATE/mariadb_root_pw" "$MOCK_STATE/mariadb_sql.log" "$MOCK_STATE/wkhtml_installed"
  touch "$MOCK_STATE/wkhtml_missing"
  printf '# test bashrc\nexport EDITOR=vim\n' >"$HOME/.bashrc"
  printf '127.0.0.1 localhost\n' >"$FL_HOSTS_FILE"
  reset_calls
}

# ---- the profile gate (no mutation at all): a profile Linux cannot install is
# refused with the reason before anything runs. v16-lts is not one (see below);
# one whose MariaDB range excludes what apt gives is
cp -R "$FL_CONFIG_DIR" "$TMP_DIR/config-future"
printf 'v17-future\tFuture\tversion-17\tversion-17\tpython@3.15\tpython3.15\tnode@26\t26\tmariadb@12.0\t12.0\tsupported\t2031\tno\t11.4\t12.0\t5.30.0\t1\n' >>"$TMP_DIR/config-future/release-profiles.tsv"
fresh_machine
FL_CONFIG_DIR="$TMP_DIR/config-future" run00 --profile v17-future --yes
assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "not supported on Linux yet"
assert_contains "$OUT" "MariaDB 12.0"
assert_contains "$OUT" "10.11"
assert_contains "$OUT" "11.4 to 12.0" "(the profile's range, so the reason is checkable)"
assert_contains "$OUT" "benchbar install --profile v15-lts" "(the advice names a profile this system takes)"
assert_calls_not_contain '^(sudo|apt-get|uv|fnm|curl .*(wkhtmltox|astral\.sh/uv|fnm\.vercel))'
FL_CONFIG_DIR="$TMP_DIR/config-future" run_fm install --profile v17-future --dry-run
assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "not supported on Linux yet"
assert_calls_not_contain '^(sudo|apt-get|uv|fnm|curl .*(wkhtmltox|astral\.sh/uv|fnm\.vercel))'

# profile list says the same, per profile, with the same reason: the wizard asks once and never plans a dry run per profile
FL_CONFIG_DIR="$TMP_DIR/config-future" run_fm profile list --json
assert_eq "0" "$CODE" "$OUT"
assert_eq "True None" "$(printf '%s' "$OUT" | jget - '" ".join(str(x) for x in next((p["linux_supported"], p["unsupported_reason"]) for p in d["profiles"] if p["name"]=="v15-lts"))')"
assert_eq "False" "$(printf '%s' "$OUT" | jget - 'next(p["linux_supported"] for p in d["profiles"] if p["name"]=="v17-future")')"
assert_contains "$(printf '%s' "$OUT" | jget - 'next(p["unsupported_reason"] for p in d["profiles"] if p["name"]=="v17-future")')" "it needs MariaDB 12.0, apt on this release gives 10.11, and the profile accepts 11.4 to 12.0 only"
mkdir -p "$HOME/.config/benchbar/profiles"
printf 'schema = 1
base = "v17-future"
' >"$HOME/.config/benchbar/profiles/futureteam.toml"
printf 'schema = 1
base = "v15-lts"
' >"$HOME/.config/benchbar/profiles/okteam.toml"
printf 'base = "v15-lts"
bogus = 1
' >"$HOME/.config/benchbar/profiles/brokenteam.toml"
FL_CONFIG_DIR="$TMP_DIR/config-future" run_fm profile list --json
assert_eq "False True None None" "$(printf '%s' "$OUT" | jget - '" ".join(str(x) for x in [next(p["linux_supported"] for p in d["profiles"] if p["name"]=="futureteam"), next(p["linux_supported"] for p in d["profiles"] if p["name"]=="okteam"), next(p["linux_supported"] for p in d["profiles"] if p["name"]=="brokenteam"), next(p["unsupported_reason"] for p in d["profiles"] if p["name"]=="brokenteam")])')" "(a team profile passes or fails with its base; an invalid file is not asked)"
find "$HOME/.config/benchbar/profiles" -name '*team.toml' -delete

# ---- v16-lts on Linux: Python 3.14 from uv, Node 24 from fnm, and the MariaDB
# apt gives (10.11 is inside v16's range, 10.6 to 11.8); the plan says so
run00 --profile v16-lts --dry-run
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "Python:  3.14 from uv (python3.14)"
assert_contains "$OUT" "Node:    24 from fnm"
assert_contains "$OUT" "MariaDB: mariadb-server 10.11 from apt"
assert_contains "$OUT" "uv python install 3.14"
assert_contains "$OUT" "fnm install 24"
assert_calls_not_contain '^(sudo|apt-get|uv|fnm|curl .*(wkhtmltox|astral\.sh/uv|fnm\.vercel))'
run_fm install --profile v16-lts --dry-run --yes --bench-dir "$HOME/frappe-bench"
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "System dependencies (00-linux-system-deps.sh)"
assert_calls_not_contain '^(sudo|apt-get|uv|fnm)'

# ---- Ubuntu 26.04: apt gives MariaDB 11.8, so v16-lts installs with it and
# v15-lts (up to 10.11) is refused before anything runs, naming v16-lts
cp "$FL_OS_RELEASE" "$TMP_DIR/os-release-24.04"
printf 'NAME="Ubuntu"\nID=ubuntu\nID_LIKE=debian\nVERSION_ID="26.04"\n' >"$FL_OS_RELEASE"
fresh_machine
run00 --profile v16-lts --dry-run
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "Ubuntu 26.04 detected"
assert_contains "$OUT" "MariaDB: mariadb-server 11.8 from apt"
assert_contains "$OUT" "uv python install 3.14"
run00 --profile v15-lts --yes
assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "it needs MariaDB 10.11, apt on this release gives 11.8, and the profile accepts 10.6 to 10.11 only"
assert_contains "$OUT" "benchbar install --profile v16-lts"
run_fm install --dry-run --yes --bench-dir "$HOME/frappe-bench"
assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "benchbar install --profile v16-lts" "(the default profile is v15-lts)"
assert_calls_not_contain '^(sudo|apt-get|uv|fnm|curl .*(wkhtmltox|astral\.sh/uv|fnm\.vercel))'
run_fm profile list --json
assert_eq "v15-lts=False v16-lts=True" "$(printf '%s' "$OUT" | jget - '" ".join("%s=%s" % (p["name"], p["linux_supported"]) for p in d["profiles"] if p["name"] in ("v15-lts", "v16-lts"))')"
# the whole phase, with apt's 11.8 client: the version check after apt passes
cp "$XBIN/mariadb" "$TMP_DIR/mariadb-10.11"
sed_inplace 's/10\.11\.[0-9]*-MariaDB/11.8.6-MariaDB/g' "$XBIN/mariadb"; chmod +x "$XBIN/mariadb"
run00 --yes --profile v16-lts
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "mariadb - 11.8.6 at"
assert_calls_contain '^uv python install 3.14$'
cp "$TMP_DIR/mariadb-10.11" "$XBIN/mariadb"
cp "$TMP_DIR/os-release-24.04" "$FL_OS_RELEASE"
fresh_machine

# ---- dry run on a fresh machine: the plan, no sudo, no apt-get, no installer
run00 --profile v15-lts --dry-run
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "DRY RUN"
assert_contains "$OUT" "dry-run: sudo apt-get install -y mariadb-server"
assert_contains "$OUT" "dry-run: would ask for your password once (sudo)"
assert_contains "$OUT" "uv python install 3.11"
assert_contains "$OUT" "fnm install 24"
assert_calls_not_contain '^(sudo|apt-get|uv|fnm|curl .*(wkhtmltox|astral\.sh/uv|fnm\.vercel))'
[[ ! -s "$(pw_file)" ]] || fail "a dry run must not write the password file"
assert_no_file "$FL_MYSQL_CONF_DIR/99-frappe.cnf"
run_fm install --dry-run --yes --bench-dir "$HOME/frappe-bench"
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "System dependencies (00-linux-system-deps.sh)"
assert_contains "$OUT" "linuxdev.localhost"
assert_calls_not_contain '^(sudo|apt-get|uv|fnm)'
assert_eq "127.0.0.1 localhost" "$(cat "$FL_HOSTS_FILE")" "(no hosts line on Linux)"

# ---- a dry run on a fresh machine (no uv, no pipx) is a plan: exit 0, and what step 1
# installs is "will be installed by step 1", not a failure of step 2
fresh_machine
: >"$MOCK_LISTEN"
unlink "$FRESHBIN/pipx"
run_fm install --dry-run --json --yes --bench-dir "$HOME/frappe-bench"
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" '"event":"done","exit":0'
assert_contains "$OUT" '"dry_run":true'
assert_calls_not_contain '^(sudo|apt-get|uv|fnm|pipx)'
run_fm install --dry-run --yes --bench-dir "$HOME/frappe-bench"
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "uv is not installed yet; step 1 (00-linux-system-deps.sh) will install it"
assert_contains "$OUT" "node is not installed yet; step 1 (00-linux-system-deps.sh) will install it"
assert_not_contains "$OUT" "Neither uv nor pipx"
assert_not_contains "$OUT" "real install would stop here"
# a real blocker still fails the dry run: not enough disk
FL_DISK_AVAILABLE_GB=1 run_fm install --dry-run --json --yes --bench-dir "$HOME/frappe-bench"
assert_eq "1" "$CODE" "$OUT"
FL_DISK_AVAILABLE_GB=1 run_fm install --dry-run --yes --bench-dir "$HOME/frappe-bench"
assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "free disk space is required"
# and a real run without uv or pipx still stops with the fix
run01 --yes
assert_eq "1" "$CODE" "$OUT"
ln -sf "$ROOT/tests/mocks/bin/pipx" "$FRESHBIN/pipx"
printf '3306 111 mariadbd 127.0.0.1\n' >"$MOCK_LISTEN"

# ---- a port another WSL distro holds: a blocker in the plan, before sudo and step 1
# (WSL distros share one network; ss shows no owner for the other distro's process)
fresh_machine
printf '3306 - ? 0.0.0.0\n' >"$MOCK_LISTEN"
run_fm install --dry-run --json --yes --bench-dir "$HOME/frappe-bench"
assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" '"blockers":[{"id":"port_3306_in_use","message":"Another WSL distro or program already uses port 3306 (MariaDB). WSL distros share one network, so only one can run MariaDB on it. Stop MariaDB in the other distro, or install in that distro.","fix":"In the other distro run: sudo systemctl stop mariadb'
assert_contains "$OUT" '"event":"done","exit":1'
assert_contains "$OUT" '"error_id":"port_3306_in_use"'
assert_contains "$OUT" '"fix":"In the other distro run: sudo systemctl stop mariadb'
assert_not_contains "$OUT" '"fix":null'
assert_calls_not_contain '^(sudo|apt-get|uv|fnm)'
run_fm install --dry-run --yes --bench-dir "$HOME/frappe-bench"
assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "Another WSL distro or program already uses port 3306 (MariaDB)."
assert_contains "$OUT" "fix: In the other distro run: sudo systemctl stop mariadb"
# a real run stops at the same place, with nothing changed
run_fm install --yes --bench-dir "$HOME/frappe-bench"
assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "port 3306 (MariaDB)"
# (the hosts probe of the plan is a curl too: only a download counts)
assert_calls_not_contain '^(sudo|apt-get|uv|fnm|curl .*(wkhtmltox|astral\.sh/uv|fnm\.vercel))'
assert_no_file "$HOME/frappe-bench"
# the system Redis port too, and both are listed
printf '3306 - ? 0.0.0.0\n6379 - ? 127.0.0.1\n' >"$MOCK_LISTEN"
run_fm install --dry-run --json --yes --bench-dir "$HOME/frappe-bench"
assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" '"id":"port_6379_in_use"'
assert_contains "$OUT" 'only one can run Redis on it'
printf '6379 - ? 127.0.0.1\n' >"$MOCK_LISTEN"
run_fm install --dry-run --json --yes --bench-dir "$HOME/frappe-bench"
assert_contains "$OUT" '"error_id":"port_6379_in_use"'
# outside WSL the message does not blame a distro
printf 'Linux version 6.8.0-generic (buildd@lcy02) #1 SMP\n' >"$FL_PROC_VERSION"
printf '3306 - ? 0.0.0.0\n' >"$MOCK_LISTEN"
run_fm install --dry-run --yes --bench-dir "$HOME/frappe-bench"
assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "Another program already uses port 3306 (MariaDB), so the MariaDB of this install could not start."
assert_not_contains "$OUT" "WSL"
printf 'Linux version 6.6.0-microsoft-standard-WSL2 (root@build) (gcc) #1 SMP\n' >"$FL_PROC_VERSION"
# this distro's own MariaDB (its unit is active) is not a blocker: a rerun is safe
printf 'mariadb-server\nredis-server\n' >"$MOCK_STATE/apt_installed"
printf '3306 - ? 127.0.0.1\n6379 - ? 127.0.0.1\n' >"$MOCK_LISTEN"
run_fm install --dry-run --json --yes --bench-dir "$HOME/frappe-bench"
assert_contains "$OUT" '"blockers":[]'
assert_not_contains "$OUT" "error_id"
# a free machine has none either
fresh_machine
: >"$MOCK_LISTEN"
run_fm install --dry-run --json --yes --bench-dir "$HOME/frappe-bench"
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" '"blockers":[]'
printf '3306 111 mariadbd 127.0.0.1\n' >"$MOCK_LISTEN"

# ---- the installers as shipped: a version in the URL and a sha256, no "latest"
fresh_machine
OUT="$(env -u UV_INSTALLER_URL -u UV_INSTALLER_SHA256 -u FNM_INSTALLER_URL -u FNM_INSTALLER_SHA256 "$ROOT/00-linux-system-deps.sh" --profile v15-lts --dry-run 2>&1)"
assert_contains "$OUT" "download https://github.com/astral-sh/uv/releases/download/0.13.9/uv-installer.sh, check sha256 ccc888115ac831bd9c30855c1d4abeae32fce679701d2aac8e72eb0beffb41c2"
assert_contains "$OUT" "download https://raw.githubusercontent.com/Schniz/fnm/v1.39.0/.ci/install.sh, check sha256 a732195fcf0e69199a21043b9e987a0240d4b12488850c6b13abf2b3b517b522"
assert_contains "$OUT" "bash --release v1.39.0 --skip-shell"
assert_not_contains "$OUT" "astral.sh/uv/install.sh"
assert_not_contains "$OUT" "fnm.vercel.app"

# ---- an installer whose sha256 is not the pinned one is not run
fresh_machine
UV_INSTALLER_SHA256="0000000000000000000000000000000000000000000000000000000000000000" run00 --yes --profile v15-lts
assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "The uv installer from https://astral.sh/uv/install.sh has sha256 "
assert_contains "$OUT" "It was not run."
assert_contains "$OUT" "The uv install failed."
assert_not_contains "$OUT" "uv installer matches its pinned sha256"
assert_eq "no" "$([[ -e "$MOCK_STATE/installer_env" ]] && echo yes || echo no)" "(the installer script never ran)"
assert_calls_not_contain '^uv python install'

# ---- 00 on a fresh machine: apt, uv, fnm, the socket-only root, the drop-in, the .deb
fresh_machine
run00 --yes --profile v15-lts
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "Ubuntu 24.04 detected, running in WSL"
assert_eq "1" "$(count_calls '^sudo -v$')" "(one sudo prompt for the whole run)"
assert_contains "$OUT" "install the apt packages: mariadb-server mariadb-client redis-server build-essential pkg-config libmariadb-dev libssl-dev libffi-dev zlib1g-dev git curl zip"
assert_calls_contain '^sudo apt-get update$'
assert_calls_contain '^sudo apt-get install -y mariadb-server mariadb-client redis-server build-essential pkg-config libmariadb-dev libssl-dev libffi-dev zlib1g-dev git curl zip'
# uv and fnm installers (no sudo, no shell edits), then Python and Node through them
assert_calls_contain '^curl .*https://astral.sh/uv/install.sh'
# the installers' downloads: a connect limit and retries, a slow network is not a hang
assert_calls_contain "^curl -fsSL --proto =https --connect-timeout 15 --retry 3 --retry-delay 2 -o .* https://astral.sh/uv/install.sh\$"
assert_calls_contain "^curl -fsSL --proto =https --connect-timeout 15 --retry 3 --retry-delay 2 -o .* https://fnm.vercel.app/install\$"
assert_contains "$OUT" "uv installer matches its pinned sha256"
assert_contains "$OUT" "fnm installer matches its pinned sha256"
# every apt call: no questions, a wait for the dpkg lock, the old config kept (fl_apt_get)
apt_calls="$(cat "$MOCK_STATE/apt_sudo_raw")"
assert_contains "$apt_calls" "env DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get -o DPkg::Lock::Timeout=600 -o Dpkg::Options::=--force-confold update"
assert_contains "$apt_calls" "-o Dpkg::Options::=--force-confold install -y mariadb-server mariadb-client"
assert_contains "$apt_calls" "-o Dpkg::Options::=--force-confold install -y /tmp/benchbar-wkhtmltopdf."
assert_eq "0" "$(grep -c -v 'DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a apt-get -o DPkg::Lock::Timeout=600' "$MOCK_STATE/apt_sudo_raw" || true)" "(no apt call without them)"
assert_calls_contain '^curl .*https://fnm.vercel.app/install'
assert_contains "$(cat "$MOCK_STATE/installer_env")" "UV_NO_MODIFY_PATH=1"
assert_contains "$(cat "$MOCK_STATE/installer_env")" "fnm installer args: --install-dir $HOME/.local/share/fnm --release v1.39.0"
assert_calls_contain '^uv python install 3.11$'
assert_calls_contain '^fnm install 24$'
assert_contains "$OUT" "[OK] python3.11 - 3.11.9"
assert_contains "$OUT" "[OK] node - v24."
assert_contains "$OUT" "[OK] yarn - "
assert_calls_not_contain '^sudo (curl|sh|bash|uv|fnm|npm)( |$)' "(the third party installers run as the user)"
# MariaDB: started by apt, then root administered over the socket with sudo
assert_contains "$OUT" "[OK] mariadb - 10.11.14"
assert_contains "$OUT" "logs in over the socket only (a fresh apt install); setting a password (generated) through sudo mariadb"
assert_calls_contain "^sudo $XBIN/mariadb --protocol=socket -u root"
PW="$(cat "$(pw_file)")"
[[ "${#PW}" -ge 20 ]] || fail "a generated password is expected in the password file, got [$PW]"
assert_eq "$PW" "$(mariadb_pw)" "(the file and MariaDB must agree)"
assert_eq "600" "$(perm_of "$(pw_file)")"
assert_eq "700" "$(perm_of "$FL_STATE_DIR/secrets")"
assert_contains "$OUT" "saved to $(pw_file)"
sql="$(cat "$MOCK_STATE/mariadb_sql.log")"
assert_contains "$sql" "DELETE FROM mysql.global_priv WHERE User='';"
assert_contains "$sql" "Host NOT IN ('localhost', '127.0.0.1', '::1')"
assert_contains "$sql" "DROP DATABASE IF EXISTS test;"
assert_contains "$sql" "ALTER USER 'root'@'localhost' IDENTIFIED VIA unix_socket OR mysql_native_password USING PASSWORD('"
assert_contains "$OUT" "MariaDB root password set, anonymous users and the test database removed, remote root blocked"
# the password is never printed, on a command line, or in a log
assert_not_contains "$OUT" "$PW" "(the password is never printed)"
assert_not_contains "$(cat "$MOCK_LOG")" "$PW" "(the password is never on a command line)"
if grep -rqF --exclude-dir=secrets -- "$PW" "$FL_STATE_DIR"; then fail "the password is in a file of the state folder"; fi
# the drop-in goes in with sudo install, then MariaDB restarts
assert_file "$FL_MYSQL_CONF_DIR/99-frappe.cnf"
grep -q 'character-set-server = utf8mb4' "$FL_MYSQL_CONF_DIR/99-frappe.cnf" || fail "utf8mb4 config expected"
assert_calls_contain "^sudo install -m 0644 .* ${FL_MYSQL_CONF_DIR}/99-frappe.cnf\$"
assert_calls_contain '^sudo systemctl restart mariadb$'
# Redis is the apt unit
assert_contains "$OUT" "[OK] redis-server is running"
# the pinned .deb: downloaded, checksummed by the user and by root, installed through apt
assert_calls_contain '^curl .*wkhtmltox_0.12.6.1-3.jammy_amd64.deb'
assert_contains "$OUT" "sha256 ok"
assert_calls_contain '^sudo sha256sum /tmp/benchbar-wkhtmltopdf\..*/wkhtmltox_0.12.6.1-3.jammy_amd64.deb$'
assert_calls_contain '^sudo apt-get install -y /tmp/benchbar-wkhtmltopdf\..*/wkhtmltox_0.12.6.1-3.jammy_amd64.deb$'
assert_file "$FL_STATE_DIR/downloads/wkhtmltox_0.12.6.1-3.jammy_amd64.deb"
assert_contains "$OUT" "[OK] wkhtmltopdf 0.12.6 (with patched qt)"
assert_calls_not_contain '(softwareupdate|installer -pkg|brew)' "(no Mac tool is called)"
# the credential is dropped before the uv and fnm installers
assert_calls_contain '^sudo -k$'
# the shell block is in ~/.bashrc with the uv Python and fnm Node folders
grep -q -x -F "# >>> benchbar >>>" "$HOME/.bashrc" || fail "00 must write the benchbar block"
grep -q "uv/python/cpython-3.11" "$HOME/.bashrc" || fail "the uv Python folder is expected in the block"
grep -q "fnm/node-versions/v24" "$HOME/.bashrc" || fail "the fnm Node folder is expected in the block"
assert_contains "$OUT" "source ${HOME}/.bashrc"
# nothing touched /etc/hosts or the Homebrew world
assert_eq "127.0.0.1 localhost" "$(cat "$FL_HOSTS_FILE")"
assert_calls_not_contain 'hosts'

# ---- second run: unchanged everywhere, no sudo, no apt-get install, no installer
reset_calls; : >"$MOCK_STATE/mariadb_sql.log"
snap_before="$(snapshot "$HOME" "$FL_MYSQL_CONF_DIR" "$FL_STATE_DIR/secrets")"
sleep 1
run00 --yes --profile v15-lts
assert_eq "0" "$CODE" "$OUT"
assert_eq "$snap_before" "$(snapshot "$HOME" "$FL_MYSQL_CONF_DIR" "$FL_STATE_DIR/secrets")" "(00 rerun must write nothing)"
assert_calls_not_contain '^sudo ' "(a set up machine never asks for sudo)"
assert_calls_not_contain '^apt-get (install|update)'
assert_calls_not_contain '^(uv python install|fnm install|curl .*(wkhtmltox|astral\.sh/uv|fnm\.vercel))'
[[ ! -s "$MOCK_STATE/mariadb_sql.log" ]] || fail "no SQL on a rerun"
assert_contains "$OUT" "[OK] unchanged: all apt packages are installed"
assert_contains "$OUT" "[OK] MariaDB root password verified (password file, unchanged)"
assert_contains "$OUT" "[OK] frappe.cnf utf8mb4 config present"
assert_contains "$OUT" "[OK] mariadb is running"
assert_contains "$OUT" "[OK] redis-server is running"
assert_contains "$OUT" "[OK] wkhtmltopdf patched Qt build"
assert_contains "$OUT" "has the benchbar block"
assert_contains "$OUT" "All dependencies are configured"
assert_not_contains "$OUT" "$PW"

# ---- 01 on Linux: site linuxdev.localhost, the password from the file, no hosts check
BENCH="$HOME/frappe-bench"
ADMIN_PASSWORD=adminpw run01 --yes --offline
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "MariaDB root password read from the password file"
assert_calls_contain '^bench new-site linuxdev.localhost'
assert_contains "$OUT" "http://linuxdev.localhost:8000"
assert_not_contains "$OUT" "/etc/hosts"
assert_not_contains "$(cat "$MOCK_LOG")" "$PW" "(phase 01 passes the password on stdin, not argv)"
assert_not_contains "$OUT" "$PW"
assert_calls_not_contain '(brew|pipx)'
assert_eq "127.0.0.1 localhost" "$(cat "$FL_HOSTS_FILE")"
rm -rf "$BENCH"
# a name that does not resolve gets the command to run by hand
ADMIN_PASSWORD=adminpw SITE_NAME=erp.test run01 --yes --offline
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "erp.test does not resolve to this machine; add it to /etc/hosts yourself"
assert_eq "127.0.0.1 localhost" "$(cat "$FL_HOSTS_FILE")" "(benchbar never edits /etc/hosts on Linux)"
rm -rf "$BENCH"
# the profile gate is in phase 01 too
FL_CONFIG_DIR="$TMP_DIR/config-future" run01 --yes --offline --profile v17-future
assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "not supported on Linux yet"
# the hosts functions: *.localhost always reaches the machine; the JSON keeps its keys
make_fake_bench "$BENCH" linuxdev.localhost
run_fm site list --json --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
assert_eq "True" "$(printf '%s' "$OUT" | jget - "d['sites'][0]['hosts_entry']")"
assert_eq "linuxdev.localhost" "$(printf '%s' "$OUT" | jget - "d['sites'][0]['name']")"
assert_eq "None" "$(printf '%s' "$OUT" | jget - "d['sites'][0]['ping_code']")"
run_fm site hosts --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
assert_calls_not_contain '^sudo '
rm -rf "$BENCH"

# ---- MARIADB_ROOT_PASSWORD on a fresh machine: that password is set, kept in the file, never shown
fresh_machine
MARIADB_ROOT_PASSWORD='My0wnPassw0rd' run00 --yes --profile v15-lts
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "setting a password (environment) through sudo mariadb"
assert_eq "My0wnPassw0rd" "$(cat "$(pw_file)")"
assert_eq "My0wnPassw0rd" "$(mariadb_pw)"
assert_not_contains "$OUT" "My0wnPassw0rd"
assert_not_contains "$(cat "$MOCK_LOG")" "My0wnPassw0rd"
assert_eq "1" "$(count_calls '^sudo -v$')"

# ---- an existing password nobody knows: exit 2 with the manual step; the env var fixes it
rm -rf "$FL_STATE_DIR/secrets"; reset_calls
printf 'olderpw' >"$MOCK_STATE/mariadb_root_pw"
run00 --yes --profile v15-lts
assert_eq "2" "$CODE" "$OUT"
assert_contains "$OUT" "PENDING MANUAL STEPS"
assert_contains "$OUT" "MARIADB_ROOT_PASSWORD='the password'"
assert_contains "$OUT" "sudo mariadb -e \"ALTER USER 'root'@'localhost'"
assert_eq "olderpw" "$(mariadb_pw)" "(an existing password is never replaced)"
assert_no_file "$(pw_file)"
MARIADB_ROOT_PASSWORD=wrongpw run00 --yes --profile v15-lts
assert_eq "2" "$CODE" "$OUT"
assert_contains "$OUT" "does not work"
MARIADB_ROOT_PASSWORD=olderpw run00 --yes --profile v15-lts
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "verified (from MARIADB_ROOT_PASSWORD)"
assert_eq "olderpw" "$(cat "$(pw_file)")"
assert_eq "600" "$(perm_of "$(pw_file)")"
run_fm_tty mariadb-password --yes
assert_eq "0" "$CODE" "$OUT"
assert_eq "olderpw" "$OUT"
rm -rf "$FL_STATE_DIR/secrets"
run_fm_tty mariadb-password --yes
assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "no MariaDB root password in $(pw_file)"

# ---- sudo refused: nothing is installed, the run says how to continue
fresh_machine
touch "$MOCK_STATE/sudo_refused"
run00 --yes --profile v15-lts
assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "sudo is needed to set up the system dependencies"
assert_calls_not_contain '^(apt-get|uv|fnm|curl .*(wkhtmltox|astral\.sh/uv|fnm\.vercel))'
rm -f "$MOCK_STATE/sudo_refused"

# ---- a tampered .deb: the checksum stops it, apt never sees it, the run goes on
fresh_machine
printf 'tampered\n' >"$MOCK_STATE/download_payload"
run00 --yes --profile v15-lts
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "checksum mismatch"
assert_contains "$OUT" "wkhtmltopdf            FAILED"
assert_calls_not_contain '^sudo apt-get install -y /tmp/benchbar-wkhtmltopdf'
printf 'stub download\n' >"$MOCK_STATE/download_payload"

# ---- benchbar install: the Linux phase 00 is chosen, one sudo prompt, then phase 01
fresh_machine
rm -rf "$BENCH"; : >"$FL_STATE_FILE"
export ADMIN_PASSWORD=adminpw
# what ran before the background service step (its own sudo needs are the service layer's)
# (the plan and install ask the user manager whether it answers, before sudo: the service step is the daemon-reload)
before_service() { sed '/^systemctl --user daemon-reload/,$d' "$MOCK_LOG"; }
run_fm install --yes --bench-dir "$BENCH" --site linuxdev.localhost
assert_contains "$OUT" "1. System dependencies (00-linux-system-deps.sh)"
assert_contains "$OUT" "install the apt packages: mariadb-server"
assert_eq "1" "$(before_service | grep -c '^sudo -v$')" "(one sudo prompt for phases 00 and 01)"
# no /etc/hosts write (doctor's read only "getent hosts" is fine)
assert_not_contains "$(before_service)" "/etc/hosts"
assert_not_contains "$(before_service)" "tee -a"
assert_not_contains "$(cat "$MOCK_LOG")" "softwareupdate"
assert_not_contains "$(cat "$MOCK_LOG")" "installer -pkg"
assert_calls_contain '^bench new-site linuxdev.localhost'
PW="$(cat "$(pw_file)")"
assert_not_contains "$OUT" "$PW"
assert_not_contains "$(cat "$MOCK_LOG")" "$PW"
# the second install asks for nothing in phases 00 and 01
reset_calls
run_fm install --yes --bench-dir "$BENCH" --site linuxdev.localhost
assert_eq "0" "$(before_service | grep -c '^sudo ')"
assert_eq "0" "$(before_service | grep -c -E '^apt-get (install|update)')"
assert_not_contains "$OUT" "install the apt packages"
unset ADMIN_PASSWORD

# ---- v16-lts, the steps: a fresh machine gets Python 3.14 from uv and Node 24
# from fnm, and the MariaDB apt gives (10.11, inside v16's range)
fresh_machine
run00 --yes --profile v16-lts
assert_eq "0" "$CODE" "$OUT"
assert_calls_contain '^uv python install 3\.14$'
assert_calls_contain '^fnm install 24$'
assert_calls_not_contain '^uv python install 3\.11$'
assert_calls_not_contain '^fnm install 22$'
assert_contains "$OUT" "[OK] python3.14 - 3.14.9"
assert_contains "$OUT" "[OK] node - v24."
assert_contains "$OUT" "[OK] mariadb - 10.11.14"
grep -q "uv/python/cpython-3.14" "$HOME/.bashrc" || fail "the helper block names the v16 Python folder"
grep -q "fnm/node-versions/v24" "$HOME/.bashrc" || fail "the helper block names the v16 Node folder"
# a team profile follows its base: the same toolchain, the same plan
mkdir -p "$HOME/.config/benchbar/profiles"
printf 'schema = 1\nbase = "v16-lts"\nbundle = "minimal"\n' >"$HOME/.config/benchbar/profiles/acme16.toml"
fresh_machine
run_fm install --profile acme16 --dry-run --yes --bench-dir "$HOME/frappe-bench"
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "System dependencies (00-linux-system-deps.sh)"
assert_calls_not_contain '^(sudo|apt-get|uv|fnm)'
