#!/usr/bin/env bash
# schema/benchbar.schema.json is the one description of the CLI's JSON, and what reads
# it agrees with it (scripts/json-schema-check.py, docs/json-schema.md):
#   fixtures  every fixture of the Mac app and the Windows tray fits its definition
#   live      what the CLI of this checkout prints under the mocks fits too, and prints
#             every field the schema lists (a field marked x-conditional may be absent)
#   models    the Swift and C# models and mcp.py read only fields the schema has, and
#             need only fields it requires (schema/models.map)
#   docs      the prose and the schema name the same fields
# A field a pull request adds to the CLI's JSON is added to the schema in the same
# pull request: this test fails until it is.
# shellcheck source=tests/lib/harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"

CHK=(python3 -I "$ROOT/scripts/json-schema-check.py")

# check SUBCOMMAND ARGS...: runs the checker, shows what it says, fails when it does
check() {
  local out
  if ! out="$("${CHK[@]}" "$@" 2>&1)"; then
    printf '%s\n' "$out" >&2
    fail "json-schema-check $1 $2"
  fi
  [[ -z "$out" ]] || printf '%s\n' "$out"
}

# the second pass (below) is the same live checks as the Linux CLI of WSL, in a shell of its own,
# because the platform is chosen when the harness is sourced
if [[ "${1:-}" != "--live-only" ]]; then
  check fixtures
  check models
  check docs

  # #418: a **spread in OUTPUT_SCHEMAS or in a tool's fields is a problem, not an AttributeError, and
  # _COMMON_OUT's exit and error are checked against doneFields (_notice is the server's alone)
  cat >"$TMP_DIR/mcpcheck.py" <<'PY'
import ast, importlib.util, json, sys
spec = importlib.util.spec_from_file_location("chk", sys.argv[1])
chk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(chk)
root = json.load(open(chk.SCHEMA_PATH))
def problems(src):
    return chk.check_mcp_output(root, "mcp.py", ast.parse(src), src)
ok = 'OUTPUT_SCHEMAS = {"benchbar_status": {"state": {"type": "string"}}}\n_COMMON_OUT = {"_notice": {"type": "string"}, "exit": {"type": "integer"}, "error": {"type": "string"}}\n'
assert problems(ok) == [], problems(ok)
p = problems('X = {}\nOUTPUT_SCHEMAS = {"benchbar_status": {**X, "state": {"type": "string"}}}\n')
assert len(p) == 1 and "spreads another dict" in p[0] and "benchbar_status" in p[0], p
p = problems('X = {}\nOUTPUT_SCHEMAS = {**X}\n')
assert len(p) == 1 and "spreads another dict" in p[0], p
p = problems('OUTPUT_SCHEMAS = {}\n_COMMON_OUT = {"exit": {"type": "string"}, "nope": {"type": "string"}}\n')
assert any("_COMMON_OUT says exit is string" in x for x in p) and any("_COMMON_OUT has nope" in x for x in p), p
PY
  python3 -I "$TMP_DIR/mcpcheck.py" "$ROOT/scripts/json-schema-check.py" || fail "json-schema-check: the MCP output checks (#418)"

  # the live checks as the Linux CLI, beside the ones below (they share nothing: a HOME and mocks of its own)
  BENCHBAR_TEST_PLATFORM=linux bash "${BASH_SOURCE[0]}" --live-only >"$TMP_DIR/linux.out" 2>&1 &
  LINUX_PID=$!
  on_exit 'kill "$LINUX_PID" 2>/dev/null || true'
fi

# ---- live: one fake bench, every command that prints a document
BENCH="$HOME/dev/frappe-bench"
make_fake_bench "$BENCH"
LIVE="$TMP_DIR/live"
mkdir -p "$LIVE"

# live DEFINITION NAME ARGS...: runs the CLI, keeps stdout in $LIVE/NAME, checks it against DEFINITION
live() {
  local def="$1" name="$2"
  shift 2
  set +e
  "$FM" "$@" >"$LIVE/$name" 2>"$LIVE/$name.err" </dev/null
  CODE=$?
  set -e
  # doctor exits 1 for a failing check and still prints its document; a run that is refused exits 64
  [[ "$CODE" == 0 || ( "$def" == doctor* && "$CODE" == 1 ) || ( "$def" == runRefusal && "$CODE" == 64 ) ]] || fail "benchbar $* exited $CODE: $(cat "$LIVE/$name.err")"
  check live "$def" "$LIVE/$name"
}

# the stream of a command that changes things: plan, steps, done with its envelope
live streamLine service.jsonl service --yes --json --bench-dir "$BENCH"

if [[ "${BENCHBAR_TEST_PLATFORM:-}" == "linux" ]]; then
  # the Linux CLI prints fields the Mac's does not (a distro's prerequisites, the profiles it can install)
  live status status.json status --json --bench-dir "$BENCH"
  live doctor doctor.json doctor --json --bench-dir "$BENCH"
  live doctorPrerequisites prerequisites.json doctor --prerequisites --json
  live profileList profile-list.json profile list --json
  live profileShow profile-show.json profile show v15-lts --json
  live labsList labs-list.json labs list --json
  live list list.json list --json
  live where where.json where --json
  printf 'test-json-schema (linux): ok\n'
  exit 0
fi
live streamLine service-dry.jsonl service --dry-run --json --bench-dir "$BENCH"
live streamLine up-dry.jsonl up --dry-run --json --bench-dir "$BENCH"
live streamLine repair-dry.jsonl repair --dry-run --json --bench-dir "$BENCH"
assert_contains "$(cat "$LIVE/service.jsonl")" '"event":"step"'
assert_contains "$(cat "$LIVE/service.jsonl")" '"event":"done"'

live status status.json status --json --bench-dir "$BENCH"
live list list.json list --json
live approvalsList approvals.json approvals --json
live doctor doctor.json doctor --json --bench-dir "$BENCH"
live doctorPrerequisites prerequisites.json doctor --prerequisites --json
live logs logs.json logs --json -n5 --bench-dir "$BENCH"
live appList app-list.json app list --json --bench-dir "$BENCH"
live appFocus app-focus.json app focus --json --bench-dir "$BENCH"
live siteList site-list.json site list --json --bench-dir "$BENCH"
live profileList profile-list.json profile list --json
# a team profile with a value in every field, a change of it, and newer data of the built in profiles
mkdir -p "$HOME/.config/benchbar/profiles" "$MOCK_STATE/http"
printf 'schema = 2\nbase = "v15-lts"\n[[apps]]\nname = "crm"\nrepo = "https://github.com/frappe/crm"\nbranch = "main"\ncommit = "0123abc"\naccess = "public"\nrequires = ["erpnext"]\n' >"$HOME/.config/benchbar/profiles/acme.toml"
live profileShow profile-show.json profile show acme --json
live profileShow profile-show-builtin.json profile show v15-lts --json
live profileEdit profile-edit-plan.json profile edit acme --set site=x.localhost --branch crm=dev --add acme=git@github.com:acme/acme.git#main --plan --json
live profileEdit profile-edit.json profile edit acme --set site=x.localhost --yes --json
sed -e '2s/version-15/version-99/g' -e '2s/[0-9]*$/999/' "$FL_CONFIG_DIR/release-profiles.tsv" \
  >"$MOCK_STATE/http/$(printf 'https://raw.githubusercontent.com/askysh/benchbar/main/config/release-profiles.tsv' | tr -c 'A-Za-z0-9' '_')"
live profileRefresh profile-refresh-plan.json profile refresh --plan --json
assert_contains "$(cat "$LIVE/profile-refresh-plan.json")" '"status":"available"'
live profileRefresh profile-refresh.json profile refresh --yes --json
# the other checks below keep the bundled table, and no canned download answers them
mv "$FL_STATE_DIR/profile-data" "$TMP_DIR/profile-data.done"; mv "$MOCK_STATE/http" "$TMP_DIR/http.done"
live labsList labs-list.json labs list --json
live portsCheck ports-check.json ports check --json --bench-dir "$BENCH"
live where where.json where --json
live report report.json report --json
live document site-add-plan.json site add qa.localhost --dry-run --json --bench-dir "$BENCH"
live document ports-plan.json ports plan --json --bench-dir "$BENCH" -- "$BENCH"
live commands commands.json commands --json
# the commands of a lab that is on carry its name and are not gated
BENCHBAR_LABS=lan-rooms live commands commands-lab.json commands --json
assert_eq "lan-rooms" "$(jget "$LIVE/commands-lab.json" '[c["lab"] for c in d["commands"] if c["name"] == "lan-guard"][0]')"

# a backup of a site, then the list of them
mkdir -p "$BENCH/sites/bbtest.localhost"; printf '{}\n' >"$BENCH/sites/bbtest.localhost/site_config.json"
printf '# >>> benchbar >>>\n127.0.0.1 bbtest.localhost\n# <<< benchbar <<<\n' >>"$FL_HOSTS_FILE"
printf 'rootpw' >"$MOCK_STATE/mariadb_root_pw"
export MARIADB_ROOT_PASSWORD=rootpw
live siteBackup site-backup.json site backup bbtest.localhost --with-files --json --bench-dir "$BENCH"
live siteBackups site-backups.json site backups bbtest.localhost --json --bench-dir "$BENCH"

# what ran: the service, profile and backup runs above; one through MCP has the tool and the client
BENCHBAR_CALLER=mcp BENCHBAR_MCP_TOOL=benchbar_site_backup BENCHBAR_MCP_CLIENT="codex 1.0" \
  live siteBackup site-backup-mcp.json site backup bbtest.localhost --json --bench-dir "$BENCH"
live history history.json history --json
assert_eq "benchbar_site_backup codex 1.0 backup" "$(jget "$LIVE/history.json" '"%s %s %s" % (d["history"][0]["mcp"]["tool"], d["history"][0]["mcp"]["client"], d["history"][0]["changed"][0]["kind"])')"

# a lease on the bench and one on a site: the holder sees the ids, anyone else sees null
BENCHBAR_CALLER=schema-qa "$FM" lease take --site bbtest.localhost --for 5 --note "schema test" --bench-dir "$BENCH" >/dev/null 2>&1 || fail "lease take"
BENCHBAR_CALLER=schema-qa live leaseList lease-mine.json lease list --json
live leaseList lease-list.json lease list --json
assert_eq "None False" "$(jget "$LIVE/lease-list.json" '"%s %s" % (d["leases"][0]["id"], d["leases"][0]["yours"])')"
BENCHBAR_CALLER=schema-qa "$FM" lease release "$(jget "$LIVE/lease-mine.json" 'd["leases"][0]["id"]')" >/dev/null 2>&1 || fail "lease release"

# the resources of a stopped bench are null, those of a running one are measured
live stats stats-stopped.json stats --json --bench-dir "$BENCH"
add_proc 701 "honcho start -f Procfile.lean" "$BENCH"
printf '701 1 0.5 1000\n' >"$MOCK_STATE/pstable"
live stats stats.json stats --json --bench-dir "$BENCH"
assert_eq "True 0.5" "$(jget "$LIVE/stats.json" '"%s %s" % (d["running"], d["resources"]["cpu_percent"])')"
: >"$MOCK_PROCS"

# benchbar run: a read, the plan of a change and its result (with the backup it takes), and a refusal
add_listener 13000 222 redis-server
live runResult run-read.json run --site bbtest.localhost --bench-dir "$BENCH" --json -- list-apps
live runPlan run-plan.json run --site bbtest.localhost --bench-dir "$BENCH" --dry-run --json -- migrate --skip-failing
live runPlan run-plan-bench.json run --bench-dir "$BENCH" --dry-run --json -- build
live runResult run-apply.json run --site bbtest.localhost --bench-dir "$BENCH" --apply "$(jget "$LIVE/run-plan.json" 'd["token"]')" --yes --json -- migrate --skip-failing
assert_eq "True True" "$(jget "$LIVE/run-apply.json" '"%s %s" % (d["applied"], d["backup"] is not None)')"
live runRefusal run-refused.jsonl run --bench-dir "$BENCH" --jsonl -- update

# the operations: the list, one of a run in front, and one of a detached run with its done line
live opList op-list.json op list --json
assert_eq "run done" "$(jget "$LIVE/op-list.json" '"%s %s" % (d["ops"][0]["command"], d["ops"][0]["state"])')"
live opRecord op-status.json op status "$(jget "$LIVE/op-list.json" 'd["ops"][0]["op_id"]')" --json
"$FM" site backup bbtest.localhost --background --yes --json --bench-dir "$BENCH" >"$LIVE/op-launch.json" 2>/dev/null </dev/null || fail "site backup --background"
live opRecord op-wait.json op wait "$(jget "$LIVE/op-launch.json" 'd["op_id"]')" --timeout 60 --json
assert_eq "True done" "$(jget "$LIVE/op-wait.json" '"%s %s" % (d["background"], d["result"]["event"])')"

wait "$LINUX_PID" || { cat "$TMP_DIR/linux.out" >&2; fail "the live checks as the Linux CLI"; }
cat "$TMP_DIR/linux.out"

printf 'test-json-schema: ok\n'
