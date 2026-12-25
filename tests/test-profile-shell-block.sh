#!/usr/bin/env bash
# The shell block follows the default bench: its Node and Python, also when they are a team profile's
# own, and the MariaDB that bench uses. Another bench that is set up or repaired never moves it.
# shellcheck source=tests/lib/harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"

USER_DIR="$HOME/.config/benchbar/profiles"; mkdir -p "$USER_DIR"
printf 'base = "v16-lts"\n' >"$USER_DIR/acme.toml"
OWN="$(awk -F '\t' '$1 == "v16-lts" { print $9 }' "$FL_CONFIG_DIR/release-profiles.tsv")"
SHARED=mariadb@10.11
[[ "$OWN" != "$SHARED" ]] || fail "test setup: v16-lts names ${SHARED} itself"
envfile() { ls "$FL_STATE_DIR"/benches/"$1"-????????.env; }
# service NAME ARGS...
service() { local b="$HOME/$1"; shift; run_fm service --yes --bench-dir "$b" "$@"; assert_eq "0" "$CODE" "$OUT"; }
dbs() { grep -o 'opt/mariadb@[0-9.]*/bin' "$HOME/.zshrc" | sort -u | tr '\n' ' '; }
# bench NAME PROFILE: a bench on that profile that uses the shared 10.11 server
bench() {
  make_fake_bench "$HOME/$1" "$1.localhost"; printf '127.0.0.1 %s.localhost\n' "$1" >>"$FL_HOSTS_FILE"
  service "$1" --profile "$2"
  sed_inplace '/^MARIADB_FORMULA=/d' "$(envfile "$1")"; printf 'MARIADB_FORMULA=%s\n' "$SHARED" >>"$(envfile "$1")"
}

# ---- the default bench on a team profile over v16-lts, a second one on v16-lts itself, one server for both
bench team-bench acme
printf 'TEAM_PROFILE=acme\n' >>"$(envfile team-bench)"
bench plain-bench v16-lts
service team-bench
assert_eq "opt/${SHARED}/bin " "$(dbs)" "(the default bench)"
service plain-bench
assert_eq "opt/${SHARED}/bin " "$(dbs)" "(the second bench moved the shell to a MariaDB nobody runs)"
# and doctor of either agrees with the block, so repair does not write it back and forth
for b in team-bench plain-bench; do
  run_fm doctor --quick --bench-dir "$HOME/$b"
  assert_contains "$OUT" "[OK] Shell helpers" "($b)"
done
# ---- the same with the default bench on v16-lts and a second one on v15-lts, whose table names another server
service plain-bench --make-default
bench old-bench v15-lts
service old-bench
assert_eq "opt/${SHARED}/bin " "$(dbs)" "(the default bench's own server, not its profile's)"
# ---- a default bench with no server of its own on record: its profile's
sed_inplace '/^MARIADB_FORMULA=/d' "$(envfile plain-bench)"
service old-bench
assert_eq "opt/${OWN}/bin " "$(dbs)"
# ---- two benches on one profile, and only one of them with a server on record: the default bench decides
bench other-bench v16-lts
service other-bench
assert_eq "opt/${OWN}/bin " "$(dbs)" "(the record of the second bench is not the default's)"
service plain-bench
assert_eq "opt/${OWN}/bin " "$(dbs)" "(the default bench writes the same)"
service other-bench --make-default
sed_inplace '/^MARIADB_FORMULA=/d' "$(envfile plain-bench)"
service plain-bench
assert_eq "opt/${SHARED}/bin " "$(dbs)" "(the default's record counts, also for a bench on the same profile without one)"
service other-bench
assert_eq "opt/${SHARED}/bin " "$(dbs)"

printf 'test-profile-shell-block: ok\n'
