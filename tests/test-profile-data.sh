#!/usr/bin/env bash
# The table of built in profiles: what may be in it (every cell), and "benchbar profile refresh",
# which fetches a newer one from the main branch, keeps it for this version only, and never uses one
# that does not pass or is not newer (the revision column). install refreshes too, and goes on without
# a network; doctor --fetch only says what is there.
# The versions come from the table itself, so a release that moves a profile needs no edit here.
# shellcheck source=tests/lib/harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"

TABLE="$FL_CONFIG_DIR/release-profiles.tsv"
URL="https://raw.githubusercontent.com/askysh/benchbar/main/config/release-profiles.tsv"
STORED="$FL_STATE_DIR/profile-data/$VER/release-profiles.tsv"
NEW="$TMP_DIR/new.tsv"
# cell LINE COLUMN: a cell of the table by its column name; with a third argument the table with
# that cell changed, on stdout
cell() {
  awk -F '\t' -v OFS='\t' -v l="$1" -v c="$2" -v set="${3+1}" -v v="${3:-}" '
    NR == 1 { for (i = 1; i <= NF; i++) if ($i == c) n = i }
    set == "" { if (NR == l) print $n; next }
    NR == l { $n = v }
    { print }' "$TABLE"
}
NODE="$(cell 2 node_major)"; PY="$(cell 2 python_bin)"; PY="${PY#python}"
NEXT_NODE=$((NODE + 2))
P1="$(cell 2 profile)"; P2="$(cell 3 profile)"

# problem FILE: what fl_profile_data_problem says of FILE
problem() {
  # shellcheck disable=SC2016  # the inner shell expands it
  SCRIPT_DIR="$ROOT" bash -c '. "$1/lib/frappe-local/ui.sh"; . "$1/lib/frappe-local/version-policy.sh"; fl_profile_data_problem "$2" "$3"' _ "$ROOT" "$1" "$TABLE"
}

# ---- the repository's own table passes: profile refresh serves this very file from main
soft_asserts on
assert_eq "" "$(SCRIPT_DIR="$ROOT" problem "$ROOT/config/release-profiles.tsv")" "(config/release-profiles.tsv)"

# ---- cell by cell: LINE COLUMN VALUE and what the refusal says. The error names the line and the cell.
refused() { # LINE COLUMN VALUE TEXT
  cell "$1" "$2" "$3" >"$NEW"
  assert_contains "$(problem "$NEW")" "line $1, $2: $4" "($2 = '$3')"
}
refused 2 profile "Bad Name" "is not a profile name"
refused 2 profile "../x" "is not a profile name"
refused 3 profile "$P1" "is listed twice"
refused 2 label 'x"; rm' "may hold printable ASCII only"
refused 2 label "it's" "may hold printable ASCII only"
refused 2 label 'a\b' "may hold printable ASCII only"
# shellcheck disable=SC2016  # not expanded: that is the point
refused 2 label '`id`' "may hold printable ASCII only"
refused 2 label $'caf\303\251' "may hold printable ASCII only"
refused 2 label $'a\001b' "may hold printable ASCII only"
refused 2 frappe_branch "develop" "is not version-N"
refused 2 frappe_branch "--upload-pack=x" "is not version-N"
refused 2 erpnext_branch "version-15 x" "is not version-N"
refused 2 python_formula "python" "is not python@3.N"
refused 2 python_formula "python@2.7" "is not python@3.N"
refused 2 python_formula "evil/tap/python@3.11" "is not python@3.N"
refused 2 python_bin "python3.99" "is not python${PY}, the Python of the formula"
refused 2 node_formula "node" "is not node@N"
refused 2 node_formula "node@22; id" "is not node@N"
refused 2 node_major "$NEXT_NODE" "is not ${NODE}, the Node of the formula"
refused 2 mariadb_formula "mysql@8.0" "is not mariadb@X.Y"
refused 2 mariadb_major_minor "9.9" "is not $(cell 2 mariadb_major_minor), the MariaDB of the formula"
refused 2 status "great" "is not a status this version knows"
refused 2 support_end "soon" "is not a year"
refused 2 default "maybe" "is not yes or no"
refused 3 default "yes" "is yes on a second profile"
refused 2 mariadb_min "10" "is not a version X.Y"
refused 2 mariadb_max "x" "is not a version X.Y"
refused 2 bench_min "5" "is not a version X.Y.Z"
for v in 0 -1 1.5 x 01 1234567890; do refused 2 revision "$v" "is not a revision"; done
# an empty cell of any column
for c in $(head -n 1 "$TABLE"); do refused 2 "$c" "" "is empty"; done

# ---- the file as a whole
sed '1s/label/name/' "$TABLE" >"$NEW"; assert_contains "$(problem "$NEW")" "line 1: the header is not the one"
sed 's/$/'$'\r''/' "$TABLE" >"$NEW"; assert_contains "$(problem "$NEW")" "line 1: the header is not the one"
sed '2s/$/	extra/' "$TABLE" >"$NEW"; assert_contains "$(problem "$NEW")" "line 2: "; assert_contains "$(problem "$NEW")" " cells, not "
{ cat "$TABLE"; printf '\n'; } >"$NEW"; assert_contains "$(problem "$NEW")" " cells, not " "(a blank line)"
sed '3d' "$TABLE" >"$NEW"; assert_eq "the profile ${P2} is missing" "$(problem "$NEW")"
cell 2 default no >"$NEW"; assert_eq "no profile is the default" "$(problem "$NEW")"
printf '%s' "$(cat "$TABLE")" >"$NEW"; assert_contains "$(problem "$NEW")" "does not end in a line break"
{ cat "$TABLE"; printf '\0'; } >"$NEW"; [[ -n "$(problem "$NEW")" ]] || fail "a NUL byte passed"
: >"$NEW"; assert_eq "it is empty" "$(problem "$NEW")"
{ cat "$TABLE"; head -c 70000 /dev/zero | tr '\0' 'x'; } >"$NEW"; assert_contains "$(problem "$NEW")" "larger than 64 KB"
# a new profile, with everything in order, passes
{ cat "$TABLE"; printf 'v99-lts\tFuture\tversion-99\tversion-99\tpython@3.15\tpython3.15\tnode@30\t30\tmariadb@12.0\t12.0\tsupported\t2035\tno\t11.4\t12.0\t9.0.0\t7\n'; } >"$NEW"
assert_eq "" "$(problem "$NEW")"
# 64 KB of tabs, as the header and as a row: refused at once, not after half a minute of splitting
tabs() { head -c 65000 /dev/zero | tr '\0' '\t'; }
started=$SECONDS
{ tabs; printf '\n'; } >"$NEW"; assert_contains "$(problem "$NEW")" "line 1: the header is not the one"
{ head -n 1 "$TABLE"; tabs; printf '\n'; } >"$NEW"; assert_contains "$(problem "$NEW")" "line 2: "; assert_contains "$(problem "$NEW")" " cells, not "
[[ $((SECONDS - started)) -le 8 ]] || fail "a line of tabs took $((SECONDS - started)) s"
soft_asserts off; soft_checkpoint

# ---- refresh: the plan stores nothing, --yes stores, a second run is current
mkdir -p "$MOCK_STATE/http"
SERVED="$MOCK_STATE/http/$(printf '%s' "$URL" | tr -c 'A-Za-z0-9' '_')"
# newer NODE [REVISION]: the table with P1 on another Node, at a revision that grows with the Node
newer() { cell 2 node_formula "node@$1" | awk -F '\t' -v OFS='\t' -v m="$1" -v r="${2:-$((1000 + $1))}" 'NR == 2 { $8 = m; $NF = r } { print }'; }
status_of() { printf '%s' "$OUT" | jget - '" ".join(str(x) for x in (d["status"], d["data_source"], d["changes"], d["digest"]))'; }

# ---- only a newer table is one: never a downgrade, whatever branch or candidate this checkout is
cp "$TABLE" "$TMP_DIR/bundled.tsv"
cell 2 revision 5 >"$TMP_DIR/r5.tsv"; cp "$TMP_DIR/r5.tsv" "$TABLE"
newer "$((NODE - 2))" 4 >"$SERVED"
run_fm_split profile refresh --plan --json
assert_eq "0 current bundled [] None" "$CODE $(status_of)" "(an older table is not an update)"
assert_contains "$ERR" "revision 4"
run_fm profile refresh --yes
assert_eq "0" "$CODE" "$OUT"; assert_no_file "$STORED" "(an older table is not stored)"
run_fm install --dry-run --bench-dir "$HOME/older-bench"
assert_contains "$OUT" "node@${NODE}"; assert_not_contains "$OUT" "node@$((NODE - 2))" "(an install is never moved back)"; assert_not_contains "$OUT" "built in profile data"
# the same revision with another content: somebody forgot to raise it. Not used, and said
newer "$((NODE + 2))" 5 >"$SERVED"
run_fm_split profile refresh --plan --json
assert_eq "0 current bundled [] None" "$CODE $(status_of)"
assert_contains "$ERR" "[WARN]"; assert_contains "$ERR" "has the same revision (5)"
assert_contains "$(printf '%s' "$OUT" | jget - 'd["warnings"]')" "has the same revision (5)" "(the document says it too: the apps read nothing else)"
run_fm install --dry-run --bench-dir "$HOME/older-bench"
assert_contains "$OUT" "[WARN] built in profile data: "; assert_contains "$OUT" "has the same revision (5)" "(install says it too)"
assert_contains "$OUT" "node@${NODE}"
# two tables that went apart: the published one is newer as a whole (another profile moved) and older in
# one row. Taking it would move that profile back, so it is not taken at all
diverged() { awk -F '\t' -v OFS='\t' -v n="$1" -v r="$2" 'NR == 2 { $7 = "node@" n; $8 = n; $NF = r } NR == 3 { $2 = $2 " (newer)"; $NF = 9 } { print }' "$TABLE"; }
diverged "$((NODE - 2))" 4 >"$SERVED"
run_fm_split profile refresh --plan --json
assert_eq "0 current bundled [] None" "$CODE $(status_of)" "(a diverged table)"
assert_eq "1" "$(printf '%s\n' "$ERR" | grep -c "${P1} is at revision 4 in it and at 5 here")" "$ERR"
run_fm profile refresh --yes; assert_eq "0" "$CODE" "$OUT"; assert_no_file "$STORED"
run_fm install --dry-run --bench-dir "$HOME/older-bench"
assert_contains "$OUT" "${P1} is at revision 4 in it and at 5 here"; assert_contains "$OUT" "node@${NODE}"; assert_not_contains "$OUT" "node@$((NODE - 2))"
# the same number for two different changes of one row says nothing about which is newer
diverged "$((NODE + 2))" 5 >"$SERVED"
run_fm_split profile refresh --plan --json
assert_eq "0 current bundled [] None" "$CODE $(status_of)"; assert_contains "$ERR" "${P1} is another one at the same revision (5)"
# a copy stored before this checkout moved on is held to the same rule, and goes aside with a refresh
mkdir -p "${STORED%/*}"; diverged "$((NODE - 2))" 4 >"$STORED"
run_fm profile list
assert_contains "$OUT" "the stored profile data is not used (${P1} is at revision 4 in it and at 5 here)"; assert_not_contains "$OUT" "built in, updated"
run_fm profile show "$P1"; assert_contains "$OUT" "node@${NODE}"
run_fm profile refresh --yes; assert_contains "$OUT" "moved aside"; assert_no_file "$STORED"
# a higher one is the update; any row carries the table's revision
newer "$((NODE + 2))" 6 >"$SERVED"
run_fm_split profile refresh --yes --json
assert_contains "$(status_of)" "updated refreshed"
assert_eq "[]" "$(printf '%s' "$OUT" | jget - 'd["warnings"]')" "(always there)"
# a stored copy counts while it is newer than the bundled table, and says nothing once it is not
cell 3 revision 6 >"$TMP_DIR/r6.tsv"; cp "$TMP_DIR/r6.tsv" "$TABLE"
run_fm profile list
assert_not_contains "$OUT" "built in, updated"; assert_not_contains "$OUT" "is not used"
run_fm profile show "$P1"; assert_contains "$OUT" "node@${NODE}"
cp "$TMP_DIR/bundled.tsv" "$TABLE"
mv "$FL_STATE_DIR/profile-data" "$TMP_DIR/profile-data.r6"

# ---- refresh: what it asks for, shows and stores
newer "$NEXT_NODE" >"$SERVED"
reset_calls
run_fm_split profile refresh --plan --json
assert_eq "0" "$CODE" "$OUT $ERR"
assert_eq "available bundled None None" "$(printf '%s' "$OUT" | jget - '" ".join(str(x) for x in (d["status"], d["data_source"], d["data_date"], d["error"]))')"
assert_eq "[{'profile': '$P1', 'key': 'node', 'from': '$NODE', 'to': '$NEXT_NODE'}]" "$(printf '%s' "$OUT" | jget - 'd["changes"]')"
DIGEST="$(printf '%s' "$OUT" | jget - 'd["digest"]')"
assert_eq "$(shasum -a 256 "$SERVED" | awk '{print $1}')" "$DIGEST"
assert_no_file "$FL_STATE_DIR/profile-data" "(a plan stores nothing)"
# another table was published after the review: refused, nothing stored
newer "$((NEXT_NODE + 6))" >"$SERVED"
run_fm_split profile refresh --expect "$DIGEST" --yes --json
assert_eq "1 profile_data_changed" "$CODE $(printf '%s' "$OUT" | jget - 'd["error_id"]')" "$ERR"
assert_no_file "$FL_STATE_DIR/profile-data"
newer "$NEXT_NODE" >"$SERVED"
assert_calls_contain "^curl .*--proto =https --tlsv1.2 .*--max-filesize 65536 .*${URL}\$"
run_fm_split profile refresh --json
assert_eq "1" "$CODE" "(nobody said yes) $OUT $ERR"; assert_no_file "$FL_STATE_DIR/profile-data"
run_fm_split profile refresh --expect "$DIGEST" --yes --json
assert_eq "0" "$CODE" "$OUT $ERR"
assert_eq "updated refreshed $(date -u +%Y-%m-%d) 1" "$(printf '%s' "$OUT" | jget - '" ".join(str(x) for x in (d["status"], d["data_source"], d["data_date"], len(d["changes"])))')"
cmp -s "$STORED" "$SERVED" || fail "the stored copy is what was served"
if [[ "$STAT_GNU" == "1" ]]; then perm="$(stat -c %a "$STORED")"; else perm="$(stat -f %Lp "$STORED")"; fi
assert_eq "600" "$perm"
[[ -z "$(find "$FL_STATE_DIR/profile-data" -name '*.new.*')" ]] || fail "a temp file is left beside the stored copy"
run_fm_split profile refresh --plan --json
assert_eq "current refreshed None" "$(printf '%s' "$OUT" | jget - '" ".join(str(x) for x in (d["status"], d["data_source"], d["digest"]))')"

# ---- every reader sees it, and says where it came from
run_fm profile list
assert_contains "$OUT" "built in, updated $(date -u +%Y-%m-%d)"
run_fm_split profile list --json
assert_eq "refreshed $NEXT_NODE" "$(printf '%s' "$OUT" | jget - '" ".join((d["data_source"], d["profiles"][0]["node"]))')"
run_fm profile show "$P1"
assert_contains "$OUT" "built in, updated"; assert_contains "$OUT" "node@${NEXT_NODE}"

# ---- a stored table that does not count: another version's, a tampered one, a link
mv "$FL_STATE_DIR/profile-data/$VER" "$FL_STATE_DIR/profile-data/0.0.1"
run_fm_split profile list --json
assert_eq "bundled $NODE" "$(printf '%s' "$OUT" | jget - '" ".join((d["data_source"], d["profiles"][0]["node"]))')" "(the copy of another version is ignored)"
mv "$FL_STATE_DIR/profile-data/0.0.1" "$FL_STATE_DIR/profile-data/$VER"
cp "$STORED" "$TMP_DIR/good.tsv"
sed_inplace "s/node@${NEXT_NODE}/node@${NEXT_NODE};id/" "$STORED"
run_fm profile list
assert_contains "$OUT" "the stored profile data is not used (line 2, node_formula: is not node@N)"
assert_not_contains "$OUT" "built in, updated"
run_fm profile show "$P1"
assert_contains "$OUT" "node@${NODE}" "(a tampered copy falls back to the bundled table)"; assert_not_contains "$OUT" ";id"
mv "$TMP_DIR/good.tsv" "$TMP_DIR/elsewhere.tsv"; ln -sf "$TMP_DIR/elsewhere.tsv" "$STORED"
run_fm_split profile list --json
assert_eq "bundled" "$(printf '%s' "$OUT" | jget - 'd["data_source"]')" "(a link is not used)"
rm -f "$STORED"
# a bad copy goes aside with a refresh, also when there is nothing newer to put in its place
for how in tampered link; do
  if [[ "$how" == "link" ]]; then ln -s "$TMP_DIR/elsewhere.tsv" "$STORED"; else printf 'garbage\n' >"$STORED"; fi
  cp "$TABLE" "$SERVED"
  run_fm profile refresh --plan
  assert_eq "0" "$CODE" "$OUT"; [[ -e "$STORED" ]] || fail "a plan moved the bad copy ($how)"
  run_fm profile refresh --yes
  assert_eq "0" "$CODE" "$OUT"; assert_contains "$OUT" "moved aside"; assert_contains "$OUT" "up to date"
  [[ ! -e "$STORED" && ! -L "$STORED" ]] || fail "the bad copy is still there ($how)"
  [[ -e "$STORED.bad" || -L "$STORED.bad" ]] || fail "the bad copy was not kept aside ($how)"
  run_fm profile list; assert_not_contains "$OUT" "is not used" "($how)"
done
cmp -s "$TMP_DIR/elsewhere.tsv" <(newer "$NEXT_NODE") || fail "the file a link led to was changed"
cp "$TMP_DIR/elsewhere.tsv" "$STORED"

# ---- a download that is refused or does not come leaves what is stored
cell 2 python_formula "python@3.11 --HEAD" >"$SERVED"
run_fm_split profile refresh --yes --json
assert_eq "1" "$CODE" "$OUT $ERR"
assert_eq "invalid line 2, python_formula: is not python@3.N refreshed" "$(printf '%s' "$OUT" | jget - '" ".join((d["status"], d["error"], d["data_source"]))')"
cmp -s "$STORED" "$TMP_DIR/elsewhere.tsv" || fail "a refused download changed the stored copy"
run_fm_split profile refresh --plan --json
assert_eq "0 invalid" "$CODE $(printf '%s' "$OUT" | jget - 'd["status"]')" "(a plan exits 0 whatever it finds)"
touch "$MOCK_STATE/http_offline"
run_fm_split profile refresh --yes --json
assert_eq "1 offline" "$CODE $(printf '%s' "$OUT" | jget - 'd["status"]')"
run_fm profile refresh --plan
assert_eq "0" "$CODE" "$OUT"; assert_contains "$OUT" "were not refreshed"
reset_calls
BENCHBAR_OFFLINE=1 run_fm_split profile refresh --plan --json
assert_eq "offline" "$(printf '%s' "$OUT" | jget - 'd["status"]')"; assert_calls_not_contain '^curl '
run_fm profile refresh --bogus
assert_eq "64" "$CODE" "$OUT"

# ---- install: offline it goes on with the table it has, and says so in one line
rm -f "$STORED"
add_proc 900 "mariadbd --datadir=/x"; add_proc 901 "redis-server *:6379"
printf 'mariadb@10.11 started akash file\nredis started akash file\n' >"$MOCK_BREW_SERVICES"
touch "$MOCK_STATE/wkhtml_installed"; printf 'rootpw' >"$MOCK_STATE/mariadb_root_pw"
BENCH="$HOME/new-bench"
run_fm install --dry-run --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
assert_eq "1" "$(printf '%s\n' "$OUT" | grep -c 'built in profile data: not refreshed')" "$OUT"
assert_contains "$OUT" "node@${NODE}"
rm -f "$MOCK_STATE/http_offline"
# offline mode: no request at all
reset_calls
run_fm install --dry-run --offline --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"; assert_not_contains "$OUT" "built in profile data"; assert_calls_not_contain "^curl .*release-profiles"

# ---- a dry run plans with the newer table and stores nothing: the token is the one of the real run
token() { printf '%s\n' "$OUT" | python3 -c 'import json,sys; print([json.loads(l) for l in sys.stdin if l.strip()][0]["token"])'; }
run_fm_split install --dry-run --offline --json --bench-dir "$BENCH"; OLD_TOKEN="$(token)"
newer "$NEXT_NODE" >"$SERVED"
mkdir -p "$TMP_DIR/tmpd"
TMPDIR="$TMP_DIR/tmpd" run_fm install --dry-run --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "built in profile data: newer, used in this plan and stored by the real run: ${P1} node ${NODE} to ${NEXT_NODE}"
assert_contains "$OUT" "node@${NEXT_NODE}" "(the phase script plans with it too)"
assert_no_file "$STORED" "(a dry run stores nothing)"
[[ -z "$(find "$TMP_DIR/tmpd" -name 'benchbar-profile-data.*')" ]] || fail "a dry run left its download behind"
run_fm_split install --dry-run --json --bench-dir "$BENCH"; NEW_TOKEN="$(token)"
[[ "$OLD_TOKEN" != "$NEW_TOKEN" ]] || fail "the install token does not cover the versions the profile names"

# ---- the real install stores it, says so, and installs what it names
# (the npm mock says yarn is installed under every Node, and only the harness's own has the file)
mkdir -p "$MOCK_BREW_PREFIX/opt/node@${NEXT_NODE}/bin"; cp "$ROOT/tests/mocks/yarn" "$MOCK_BREW_PREFIX/opt/node@${NEXT_NODE}/bin/yarn"
reset_calls
MARIADB_ROOT_PASSWORD=rootpw ADMIN_PASSWORD=adminpw run_fm install --yes --apply "$NEW_TOKEN" --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "built in profile data: updated, ${P1} node ${NODE} to ${NEXT_NODE}"
assert_calls_contain "^brew install node@${NEXT_NODE}\$"
assert_file "$STORED"

# ---- doctor --fetch says what is there and stores nothing: it holds no lock, and an install may run
cp "$STORED" "$TMP_DIR/before-doctor.tsv"
newer "$((NEXT_NODE + 2))" >"$SERVED"
reset_calls
run_fm doctor --quick --bench-dir "$BENCH"
assert_calls_not_contain "^curl .*release-profiles" "(a plain doctor asks nobody)"
run_fm_split doctor --quick --fetch --bench-dir "$BENCH"
assert_contains "$ERR" "newer data for the built in profiles: ${P1} node ${NEXT_NODE} to $((NEXT_NODE + 2))"
assert_contains "$ERR" "benchbar profile refresh"
cmp -s "$STORED" "$TMP_DIR/before-doctor.tsv" || fail "doctor --fetch changed the stored table without the run lock"
# with --json there is the document and nothing else on both streams together, so nothing is asked
reset_calls
run_fm doctor --quick --fetch --json --bench-dir "$BENCH"
printf '%s' "$OUT" | jget - 'd["profile"]' >/dev/null || fail "doctor --fetch --json is not one document"
assert_calls_not_contain "^curl .*release-profiles"

printf 'test-profile-data: ok\n'
