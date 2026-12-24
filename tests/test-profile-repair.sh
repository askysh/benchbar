#!/usr/bin/env bash
# One "repair" after "profile edit --set node=N" or "--set python=3.N" leaves a bench with that Node or
# Python and service files that name it: nothing is left to repair, and every toolchain folder in the
# files is there. The versions are on no disk before the repair, which is when it goes wrong: a file
# rendered before the install names a folder the install does not make. test-profile-repair-linux.sh runs
# this file again as the Linux CLI.
# shellcheck source=tests/lib/harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"
LINUX=0; [[ "${BENCHBAR_TEST_PLATFORM:-}" != "linux" ]] || LINUX=1

col() { awk -F '\t' -v c="$1" 'NR == 1 { for (i = 1; i <= NF; i++) if ($i == c) n = i } $1 == "v15-lts" { print $n }' "$FL_CONFIG_DIR/release-profiles.tsv"; }
ND=$(($(col node_major) + 6)); PN=3.13
USER_DIR="$HOME/.config/benchbar/profiles"; mkdir -p "$USER_DIR"

# ---- what the mocks lack: a bench that makes an env of the Python it is given, a brew whose Python
# formula brings a program and counts as asked for
W="$TMP_DIR/wrap"; mkdir -p "$W"
fakepy() { printf '#!/bin/bash\ncase "$*" in\n  *version_info*) echo "%s" ;;\n  --version) echo "Python %s.1" ;;\n  *) exit 0 ;;\nesac\n' "$1" "$1"; }
cat >"$W/bench" <<SH
#!/usr/bin/env bash
"$ROOT/tests/mocks/bin/bench" "\$@" || exit \$?
if [[ "\$1 \${2:-}" == "setup env" ]]; then
  p="\${*: -1}"; v="\${p##*/python}"; [[ -x "\$p" ]] || { echo "no Python at \$p" >&2; exit 1; }
  mkdir -p env/bin; cp "$TMP_DIR/fakepy-\$v" env/bin/python; chmod +x env/bin/python
fi
SH
cat >"$W/brew" <<SH
#!/usr/bin/env bash
f="\${*: -1}"
if [[ "\$1" == "install" && "\$f" == python@* ]]; then
  v="\${f#python@}"; mkdir -p "$MOCK_BREW_PREFIX/opt/\$f/bin"
  cp "$TMP_DIR/fakepy-\$v" "$MOCK_BREW_PREFIX/opt/\$f/bin/python\$v"; chmod +x "$MOCK_BREW_PREFIX/opt/\$f/bin/python\$v"
  printf '%s\n' "\$f" >>"$MOCK_BREW_LEAVES"
fi
exec "$ROOT/tests/mocks/bin/brew" "\$@"
SH
[[ "$LINUX" == 0 ]] || mv "$W/brew" "$TMP_DIR/brew.unused"
chmod +x "$W"/*
fakepy "$PN" >"$TMP_DIR/fakepy-$PN"
export PATH="$W:$PATH"
if [[ "$LINUX" == 1 ]]; then
  export FL_LAUNCHD_PATH_SYSTEM="$ROOT/tests/mocks/bin:/usr/bin:/bin"
  # MariaDB is set up here (as in test-doctor-linux), so nothing but the profile is left to repair
  mkdir -p "$TMP_DIR/mysql/mariadb.conf.d"
  export FL_MARIADB_CONF_DIR="$TMP_DIR/mysql/mariadb.conf.d" FL_MYSQL_CNF="$TMP_DIR/mysql/my.cnf"
  printf '[client-server]\n!includedir %s/\n' "$FL_MARIADB_CONF_DIR" >"$FL_MYSQL_CNF"
  cp "$MOCK_BREW_PREFIX/etc/my.cnf.d/frappe.cnf" "$FL_MARIADB_CONF_DIR/99-frappe.cnf"
  service_file() { printf '%s' "$XDG_CONFIG_HOME/systemd/user/benchbar-$1.service"; }
else
  # a yarn for the new Node (the npm mock installs none)
  mkdir -p "$MOCK_BREW_PREFIX/opt/node@$ND/bin"; cp "$ROOT/tests/mocks/yarn" "$MOCK_BREW_PREFIX/opt/node@$ND/bin/"
  service_file() { printf '%s' "$HOME/Library/LaunchAgents/com.benchbar.$1.plist"; }
fi
# shellcheck disable=SC2020  # a set of characters
# folders FILE: the Node and Python folders a file puts on PATH
folders() { { tr ':"<>=' '\n\n\n\n\n' <"$1" | grep -E '/(node@[0-9]+|python@3\.[0-9]+)/bin$|/node-versions/.*/bin$|/uv/python/.*/bin$' | sort -u; } || true; }

# one BENCH SET EXPECTED...: a bench on a team profile of its own, an edit, one repair
one() {
  local name="$1" set="$2" b="$HOME/$1" f d n
  shift 2
  printf 'base = "v15-lts"\n' >"$USER_DIR/$name.toml"
  make_fake_bench "$b" "$name.localhost"; printf '127.0.0.1 %s.localhost\n' "$name" >>"$FL_HOSTS_FILE"
  run_fm service --yes --make-default --profile "$name" --bench-dir "$b"; assert_eq "0" "$CODE" "$OUT"
  printf 'TEAM_PROFILE=%s\n' "$name" >>"$(ls "$FL_STATE_DIR"/benches/"$name"-????????.env)"
  run_fm profile edit "$name" --set "$set" --yes; assert_eq "0" "$CODE" "$OUT"
  run_fm repair --dry-run --bench-dir "$b"
  assert_eq "0" "$CODE" "($set: a dry run plans what it would install) $OUT"
  for n in "$@"; do assert_contains "$OUT" "$n" "($set: the plan)"; done
  run_fm repair --yes --bench-dir "$b"
  assert_not_contains "$OUT" ": failed" "($set)"
  # nothing is left: no action, and the files are what this moment renders
  run_fm_split repair --dry-run --json --bench-dir "$b"
  assert_eq "[]" "$(printf '%s\n' "$OUT" | python3 -c 'import json,sys; print([a["id"] for a in json.loads(sys.stdin.readline())["actions"] if a["id"] not in ("hosts_entry", "wkhtmltopdf_install", "redis_stop", "autostart_off")])')" "($set: a second repair has something to do)"
  for f in "$(service_file "$name")" "$FL_RC_FILE"; do
    d="$(folders "$f")"
    [[ -n "$d" ]] || fail "$set: no toolchain folder in $f"
    while IFS= read -r n; do [[ -d "$n" ]] || fail "$set: $f names $n, which is not there"; done <<<"$d"
  done
}
if [[ "$LINUX" == 1 ]]; then
  one "node-bench" "node=$ND" "fnm install $ND"
  assert_contains "$(cat "$(service_file node-bench)")" "/node-versions/v$ND."
  one "py-bench" "python=$PN" "uv python install $PN"
  assert_contains "$(cat "$(service_file py-bench)")" "/cpython-$PN."
  printf 'test-profile-repair (linux): ok\n'
  exit 0
fi
one "node-bench" "node=$ND" "brew install node@$ND"
assert_contains "$(cat "$(service_file node-bench)")" "/node@$ND/bin"
one "py-bench" "python=$PN" "brew install python@$PN"
assert_contains "$(cat "$(service_file py-bench)")" "/python@$PN/bin"
assert_eq "$PN" "$("$HOME/py-bench/env/bin/python" -c 'import sys; print("%d.%d" % sys.version_info[:2])')"

printf 'test-profile-repair: ok\n'
