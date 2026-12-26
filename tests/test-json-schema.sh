#!/usr/bin/env bash
# schema/benchbar.schema.json is the one description of the CLI's JSON, and what reads
# it agrees with it (scripts/json-schema-check.py, docs/json-schema.md):
#   fixtures  every fixture of the Mac app and the Windows tray fits its definition
#   live      what the CLI of this checkout prints under the mocks fits too, and prints
#             every field the schema lists (a field marked x-conditional may be absent) and no other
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
    fail "json-schema-check $*"
  fi
  [[ -z "$out" ]] || printf '%s\n' "$out"
}

# eight more passes run beside this one, each in a shell of its own: the same live checks as the Linux CLI
# of WSL (--live-only; the platform is chosen when the harness is sourced), the plans and results of
# the site commands (--sites-only), the plans of the app commands, whose git is the real one (--apps-only),
# the set up of a second bench (--setup-only: scan, adopt, ports, repair), what a person does: open as
# a user (--person-only), the profiles a team shares (--profiles-only), a shared site, the host's side and
# a guest's (--share-only; the Linux CLI, because a share of the Mac needs more of the Mac than the mocks have),
# and the end of a bench's life (--retire-only)
if [[ -z "${1:-}" ]]; then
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
# what the CLI prints has no field the schema lacks (nested ones too), and the values of a map are checked
def live(name, doc):
    with open(sys.argv[2], "w") as f:
        json.dump(doc, f)
    return chk.check_files(True, name, [sys.argv[2]])
good = {"on": True, "counts": {"webhooks": 2}, "labels": {"webhooks": "webhooks switched off"}}
assert live("pullNeutralised", good) == [], live("pullNeutralised", good)
p = live("pullNeutralised", dict(good, extra=1))
assert len(p) == 1 and "the schema has no field extra" in p[0], p
# a Swift field that cannot be nil reads no field the schema says can be null (an optional one may)
def swift(typ):
    with open(sys.argv[2], "w") as f:
        f.write("struct Probe: Codable {\n    var app: String\n    var repo: %s\n}\n" % typ)
    return chk.check_swift(root, sys.argv[2], "Probe", ["appAddPlan"])
assert swift("String?") == [], swift("String?")
p = swift("String")
assert len(p) == 1 and "Probe.repo: the model needs a value, appAddPlan says it can be null" in p[0], p
p = live("pullNeutralised", dict(good, counts={"webhooks": "2"}))
assert len(p) == 1 and "counts.webhooks: expected integer" in p[0], p
PY
  python3 -I "$TMP_DIR/mcpcheck.py" "$ROOT/scripts/json-schema-check.py" "$TMP_DIR/mcpcheck.json" || fail "json-schema-check: the checks of the checker (#418)"

  # the other passes, beside the checks below (they share nothing: a HOME and mocks of their own)
  BENCHBAR_TEST_PLATFORM=linux bash "${BASH_SOURCE[0]}" --live-only >"$TMP_DIR/linux.out" 2>&1 &
  LINUX_PID=$!
  bash "${BASH_SOURCE[0]}" --sites-only >"$TMP_DIR/sites.out" 2>&1 &
  SITES_PID=$!
  bash "${BASH_SOURCE[0]}" --apps-only >"$TMP_DIR/apps.out" 2>&1 &
  APPS_PID=$!
  bash "${BASH_SOURCE[0]}" --setup-only >"$TMP_DIR/setup.out" 2>&1 &
  SETUP_PID=$!
  bash "${BASH_SOURCE[0]}" --person-only >"$TMP_DIR/person.out" 2>&1 &
  PERSON_PID=$!
  bash "${BASH_SOURCE[0]}" --profiles-only >"$TMP_DIR/profiles.out" 2>&1 &
  PROFILES_PID=$!
  BENCHBAR_TEST_PLATFORM=linux bash "${BASH_SOURCE[0]}" --share-only >"$TMP_DIR/share.out" 2>&1 &
  SHARE_PID=$!
  bash "${BASH_SOURCE[0]}" --retire-only >"$TMP_DIR/retire.out" 2>&1 &
  RETIRE_PID=$!
  # shellcheck disable=SC2016  # expanded when it runs
  on_exit 'kill "$LINUX_PID" "$SITES_PID" "$APPS_PID" "$SETUP_PID" "$PERSON_PID" "$PROFILES_PID" "$SHARE_PID" "$RETIRE_PID" 2>/dev/null || true'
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
  # doctor exits 1 for a failing check, lock check for a drift, profile export for a drop it refuses, share preflight for a failing check, and they still print the document; a run that is refused exits 64
  [[ "$CODE" == 0 || ( "$def" =~ ^(doctor|lockCheck|profileExportRefusal|sharePreflight) && "$CODE" == 1 ) || ( "$def" == runRefusal && "$CODE" == 64 ) ]] || fail "benchbar $* exited $CODE: $(cat "$LIVE/$name.err")"
  check live "$def" "$LIVE/$name"
}

if [[ "${1:-}" == "--sites-only" ]]; then
  # ---- the documents of a site: two benches of their own, with a dump that names the apps of the site
  printf 'rootpw' >"$MOCK_STATE/mariadb_root_pw"
  export MARIADB_ROOT_PASSWORD=rootpw
  SRC="$HOME/dev/docs-src"; TGT="$HOME/dev/docs-tgt"
  make_fake_bench "$SRC" macdev
  make_fake_bench "$TGT" tgtdev
  sed_inplace 's/"webserver_port": 8000/"webserver_port": 8001/; s/"socketio_port": 9000/"socketio_port": 9001/' "$TGT/sites/common_site_config.json"
  for b in "$SRC" "$TGT"; do
    cp "$ROOT/tests/mocks/frappe-python" "$b/env/bin/python"; chmod +x "$b/env/bin/python"
    printf 'port 11000\n' >"$b/config/redis_queue.conf"; printf 'port 13000\n' >"$b/config/redis_cache.conf"
  done
  printf '3306 111 mariadbd 127.0.0.1\n' >"$MOCK_LISTEN"
  printf '%s\n' "INSERT INTO \`tabDefaultValue\` VALUES ('a','__default','installed_apps','[\\\"frappe\\\",\\\"erpnext\\\"]');" >"$TMP_DIR/dump.sql"
  export MOCK_BENCH_BACKUP_DB="$TMP_DIR/dump.sql.gz"
  gzip -c "$TMP_DIR/dump.sql" >"$MOCK_BENCH_BACKUP_DB"
  "$FM" register "$SRC" "$TGT" >/dev/null 2>&1 || fail "register"
  mkdir -p "$SRC/sites/acme.localhost"
  printf '{"db_name":"_acme","db_password":"acmedbpw"}\n' >"$SRC/sites/acme.localhost/site_config.json"
  printf 'frappe 1.0.0\nerpnext 1.0.0\n' >"$SRC/sites/acme.localhost/installed_apps"
  # token NAME: the token of the plan kept as NAME
  token() { jget "$LIVE/$1" 'd["token"]'; }
  # live_last DEFINITION NAME: the last line of the stream kept as NAME, against a definition of its own
  live_last() { tail -n1 "$LIVE/$2" >"$LIVE/last-$2"; check live "$1" "$LIVE/last-$2"; }

  # site add: the plan, and the done line of the run
  export ADMIN_PASSWORD=adminpw
  live siteAddPlan site-add-plan.json site add qa.localhost --apps erpnext --dry-run --json --bench-dir "$SRC"
  live streamLine site-add.jsonl site add qa.localhost --apps erpnext --apply "$(token site-add-plan.json)" --yes --jsonl --bench-dir "$SRC"
  live_last siteAddDone site-add.jsonl

  # snapshots: a dry run, one taken, the list, a rollback (plan and result), a prune (plan) and a drop
  live siteSnapshotResult snapshot-dry.json site snapshot acme.localhost --dry-run --json --bench-dir "$SRC"
  live siteSnapshotResult snapshot.json site snapshot acme.localhost --label "Before upgrade" --json --bench-dir "$SRC"
  SNAP="$(jget "$LIVE/snapshot.json" 'd["snapshot"]["id"]')"
  live siteRestorePlan rollback-plan.json site rollback acme.localhost --to "$SNAP" --dry-run --json --bench-dir "$SRC"
  live siteRestoreResult rollback.json site rollback acme.localhost --to "$SNAP" --apply "$(token rollback-plan.json)" --yes --json --bench-dir "$SRC"
  assert_eq "$SNAP $SNAP" "$(jget "$LIVE/rollback-plan.json" 'd["rollback"]["snapshot"]') $(jget "$LIVE/rollback.json" 'd["rollback"]["snapshot"]')"
  mkdir -p "$SRC/sites/acme.localhost/snapshots/.incomplete-20260930_000001"; printf 'x' >"$SRC/sites/acme.localhost/snapshots/.incomplete-20260930_000001/20260930_000001-acme_localhost-database.sql.gz"
  live siteSnapshots snapshots.json site snapshots acme.localhost --json --bench-dir "$SRC"
  assert_eq "2 1" "$(jget "$LIVE/snapshots.json" '"%d %d" % (len(d["snapshots"]), len(d["leftovers"]))')"
  live siteSnapshotDrop snapshot-prune.json site snapshot drop acme.localhost --prune --keep 1 --dry-run --json --bench-dir "$SRC"
  BENCHBAR_NONINTERACTIVE=0 live siteSnapshotDrop snapshot-drop.json site snapshot drop acme.localhost "$SNAP" --yes --json --bench-dir "$SRC"

  # site restore: a plan with an error (no set), one that can run, and its result
  live siteRestorePlan restore-plan-errors.json site restore acme.localhost --from 20200101_000000 --dry-run --json --bench-dir "$SRC"
  assert_eq "None" "$(jget "$LIVE/restore-plan-errors.json" 'd["source"]["set"]')"
  live siteBackup restore-set.json site backup acme.localhost --with-files --json --bench-dir "$SRC"
  live siteRestorePlan restore-plan.json site restore acme.localhost --from "$(jget "$LIVE/restore-set.json" 'd["backup"]["stamp"]')" --with-files --dry-run --json --bench-dir "$SRC"
  live siteRestoreResult restore.json site restore acme.localhost --from "$(jget "$LIVE/restore-set.json" 'd["backup"]["stamp"]')" --with-files --apply "$(token restore-plan.json)" --yes --json --bench-dir "$SRC"

  # pull from a folder: the plan with its done line, a run, and a refusal
  PULLSET="$TMP_DIR/pullset"; mkdir -p "$PULLSET"
  gzip -c "$TMP_DIR/dump.sql" >"$PULLSET/20260925_020000-erp_example_com-database.sql.gz"
  mktar "$PULLSET/20260925_020000-erp_example_com-files.tar"; mktar "$PULLSET/20260925_020000-erp_example_com-private-files.tar"
  printf '{"db_name":"_prod","db_password":"proddbpw","encryption_key":"prodEncKey"}\n' >"$PULLSET/20260925_020000-erp_example_com-site_config_backup.json"
  live pullLine pull-dry.jsonl pull --from-dir "$PULLSET" --as copy.localhost --dry-run --json --bench-dir "$SRC"
  live pullLine pull.jsonl pull --from-dir "$PULLSET" --as copy.localhost --yes --json --bench-dir "$SRC"
  live_last pullDone pull.jsonl
  assert_eq "True 2" "$(jget "$LIVE/last-pull.jsonl" '"%s %s" % (d["neutralised"]["on"], d["neutralised"]["counts"]["webhooks"])')"
  "$FM" pull --from-dir "$PULLSET" --as copy.localhost --yes --json --bench-dir "$SRC" >"$LIVE/pull-refused.jsonl" 2>/dev/null </dev/null && fail "a pull onto a site that is there must be refused"
  live_last pullDone pull-refused.jsonl

  # bench drop-site is in the plain python mock, the restore steps are in the other one
  cp "$ROOT/tests/mocks/env-python" "$SRC/env/bin/python"
  # site drop: the plan and the result, of a site that has a snapshot
  live siteSnapshotResult snapshot-qa.json site snapshot qa.localhost --json --bench-dir "$SRC"
  live siteDropPlan drop-plan.json site drop qa.localhost --confirm-site qa.localhost --dry-run --json --bench-dir "$SRC"
  live siteDropResult drop.json site drop qa.localhost --confirm-site qa.localhost --apply "$(token drop-plan.json)" --yes --json --bench-dir "$SRC"
  assert_eq "$SRC/archived/sites/qa.localhost" "$(jget "$LIVE/drop.json" 'd["archived_path"]')"
  assert_eq "1 1" "$(jget "$LIVE/drop-plan.json" 'd["snapshots"]["count"]') $(jget "$LIVE/drop.json" 'd["snapshots"]["count"]')"

  # site move: a plan with an error (the default site), one that can run, and its result
  live siteMovePlan move-plan-errors.json site move macdev --to-bench "$TGT" --dry-run --json --bench-dir "$SRC"
  live siteMovePlan move-plan.json site move acme.localhost --to-bench "$TGT" --dry-run --json --bench-dir "$SRC"
  live siteMoveResult move.json site move acme.localhost --to-bench "$TGT" --apply "$(token move-plan.json)" --yes --json --bench-dir "$SRC"
  assert_eq "True" "$(jget "$LIVE/move.json" 'd["moved"]')"
  printf 'test-json-schema (sites): ok\n'
  exit 0
fi

if [[ "${1:-}" == "--apps-only" ]]; then
  # ---- the plans of the app commands: real git repositories, reached over file://
  # shellcheck source=tests/lib/apps-fixtures.sh
  . "$ROOT/tests/lib/apps-fixtures.sh"
  printf 'frappe\n' >"$BENCH/sites/apps.txt"
  rmdir "$BENCH/apps/erpnext"
  SITE=macdev
  printf 'frappe 15.0.0\n' >"$BENCH/sites/$SITE/installed_apps"
  make_app_remote acme_base; add_policy acme_base main
  make_app_remote acme_crm acme_base; add_policy acme_crm main
  make_app_remote acme_hr; add_policy acme_hr main

  # app add: one app with a required one, several in one plan, one that cannot run
  live appAddPlan app-add-plan.json app add acme_crm --install-on "$SITE" --dry-run --json --bench-dir "$BENCH"
  assert_eq "acme_base clone_required,clone,build,backup,install,restart" "$(jget "$LIVE/app-add-plan.json" 'd["required_apps"][0]["name"] + " " + ",".join(s["kind"] for s in d["steps"])')"
  live appAddPlan app-add-plan-many.json app add acme_crm --install-on "$SITE" acme_hr --commit "$(git -C "$REMOTES/acme_hr.git" rev-parse main)" --dry-run --json --bench-dir "$BENCH"
  assert_eq "2 pin" "$(jget "$LIVE/app-add-plan-many.json" '"%d %s" % (len(d["apps"]), d["apps"][1]["commit_source"])')"
  live appAddPlan app-add-plan-errors.json app add acme_hr --branch nosuch --dry-run --json --bench-dir "$BENCH"
  assert_eq "False" "$(jget "$LIVE/app-add-plan-errors.json" 'd["can_apply"]')"
  # an app that is in the bench and has no remote has no repo
  git clone -q -b main "file://$REMOTES/acme_hr.git" "$BENCH/apps/acme_hr"
  git -C "$BENCH/apps/acme_hr" remote remove origin
  sed '/^acme_hr/d' "$FL_CONFIG_DIR/apps.tsv" >"$TMP_DIR/apps.tsv"; cp "$TMP_DIR/apps.tsv" "$FL_CONFIG_DIR/apps.tsv"
  printf 'frappe\nacme_hr\n' >"$BENCH/sites/apps.txt"
  live appAddPlan app-add-plan-local.json app add acme_hr --install-on "$SITE" --dry-run --json --bench-dir "$BENCH"
  assert_eq "None True" "$(jget "$LIVE/app-add-plan-local.json" '"%s %s" % (d["repo"], d["present"])')"

  # app update: nothing to take, new commits, and the record of a run that stopped at the migrate
  "$FM" app add acme_crm --site "$SITE" --yes --bench-dir "$BENCH" >"$LIVE/app-add.out" 2>&1 </dev/null || fail "app add: $(cat "$LIVE/app-add.out")"
  live appUpdatePlan app-update-none.json app update acme_crm --dry-run --json --bench-dir "$BENCH"
  assert_eq "None False" "$(jget "$LIVE/app-update-none.json" '"%s %s" % (d["token"], d["can_apply"])')"
  push_commits acme_crm 2
  live appUpdatePlan app-update-plan.json app update acme_crm --dry-run --json --bench-dir "$BENCH"
  assert_eq "2 True" "$(jget "$LIVE/app-update-plan.json" '"%d %s" % (len(d["commits"]), d["can_apply"])')"
  MOCK_BENCH_MIGRATE_EXIT=1 "$FM" app update acme_crm --yes --bench-dir "$BENCH" >/dev/null 2>&1 </dev/null && fail "the migrate must fail"
  live appUpdatePlan app-update-pending.json app update acme_crm --dry-run --json --bench-dir "$BENCH"
  assert_eq "migrate" "$(jget "$LIVE/app-update-pending.json" 'd["pending"]["failed_step"]')"

  # lock check: in sync, then a file changed by hand and an app that is gone
  make_app_remote frappe
  mv "$BENCH/apps/frappe" "$TMP_DIR/frappe-fake"; mv "$BENCH/apps/acme_hr" "$TMP_DIR/acme_hr"
  git clone -q --origin upstream --branch version-15 "file://$REMOTES/frappe.git" "$BENCH/apps/frappe"
  printf 'frappe\nacme_base\nacme_crm\n' >"$BENCH/sites/apps.txt"
  MOCK_BENCH_VERSION=5.31.0 "$FM" lock write --yes --bench-dir "$BENCH" >"$LIVE/lock-write.out" 2>&1 </dev/null || fail "lock write: $(cat "$LIVE/lock-write.out")"
  MOCK_BENCH_VERSION=5.31.0 live lockCheck lock-check.json lock check --json --bench-dir "$BENCH"
  assert_eq "True 0" "$(jget "$LIVE/lock-check.json" '"%s %d" % (d["in_sync"], len(d["drift"]))')"
  printf 'x\n' >>"$BENCH/apps/acme_crm/acme_crm/__init__.py"; mv "$BENCH/apps/acme_base" "$TMP_DIR/acme_base"
  MOCK_BENCH_VERSION=5.31.0 live lockCheck lock-check-drift.json lock check --json --bench-dir "$BENCH"
  assert_eq "False True" "$(jget "$LIVE/lock-check-drift.json" '"%s %s" % (d["in_sync"], len(d["drift"]) > 1)')"
  printf 'test-json-schema (apps): ok\n'
  exit 0
fi

if [[ "${1:-}" == "--setup-only" ]]; then
  # a bench that nothing knows yet: what a scan finds, and the plan of its adoption
  OTHER="$HOME/dev/other-bench"
  make_fake_bench "$OTHER" otherdev
  live scan scan.json scan "$HOME/dev" --json
  assert_eq "True" "$(jget "$LIVE/scan.json" 'len(d["benches"]) > 0')"
  live serviceLine adopt-dry.jsonl adopt "$OTHER" --dry-run --json --bench-dir "$OTHER"
  live portsPlan ports-plan.json ports plan --json --bench-dir "$BENCH" -- "$BENCH" "$OTHER"
  # a repair with something to do: the plan with its token, the run of it, and the same token again, which is refused
  live repairPlan repair-plan-todo.json repair --dry-run --json --bench-dir "$OTHER"
  REPAIR_TOKEN="$(jget "$LIVE/repair-plan-todo.json" 'd["token"]')"
  live repairLine repair.jsonl repair --apply "$REPAIR_TOKEN" --yes --json --bench-dir "$OTHER"
  assert_contains "$(cat "$LIVE/repair.jsonl")" '"event":"step","action":"write_procfile","status":"done"'
  "$FM" repair --apply "$REPAIR_TOKEN" --yes --json --bench-dir "$OTHER" >"$LIVE/repair-stale.jsonl" 2>/dev/null </dev/null && fail "a stale repair token must be refused"
  check live repairLine "$LIVE/repair-stale.jsonl"
  assert_contains "$(cat "$LIVE/repair-stale.jsonl")" "changed since it was shown"
  printf 'test-json-schema (setup): ok\n'
  exit 0
fi

if [[ "${1:-}" == "--person-only" ]]; then
  # ---- open as a user, on a mock bench that runs: BENCHBAR_SUDO=gui is the app after its own question
  printf 'port 11000\n' >"$BENCH/config/redis_queue.conf"; printf 'port 13000\n' >"$BENCH/config/redis_cache.conf"
  printf '127.0.0.1 macdev\n' >>"$FL_HOSTS_FILE"
  printf '{\n "db_name": "_macdev",\n "developer_mode": 1\n}\n' >"$BENCH/sites/macdev/site_config.json"
  printf '[{"name": "Administrator", "full_name": "Administrator", "user_type": "System User", "enabled": 1, "roles": ["System Manager"], "last_login": null},
    {"name": "priya@example.com", "full_name": "Priya N", "user_type": "System User", "enabled": 1, "roles": ["Stock User"], "last_login": "2026-10-29 10:00:00"}]\n' >"$MOCK_STATE/users.json"
  add_listener 8000 4242 python; add_listener 13000 4243 redis-server
  live siteOpenAs open-as-status.json site open-as status --json --bench-dir "$BENCH"
  BENCHBAR_SUDO=gui live streamLine open-as-dry.jsonl site open-as on --dry-run --yes --json --bench-dir "$BENCH"
  BENCHBAR_SUDO=gui live siteOpenAs open-as-on.json site open-as on --yes --json --bench-dir "$BENCH"
  assert_eq "True True" "$(jget "$LIVE/open-as-on.json" '"%s %s" % (d["open_as_enabled"], d["open_as"])')"
  live userList users.json users --json --bench-dir "$BENCH"
  assert_eq "2" "$(jget "$LIVE/users.json" 'len(d["users"])')"
  live openResult open.json open --no-browser --json --bench-dir "$BENCH"
  live openResult open-url.json open --print-url --json --bench-dir "$BENCH"
  live openAsResult open-as.json open --as priya@example.com --json --bench-dir "$BENCH"
  assert_eq "priya@example.com False" "$(jget "$LIVE/open-as.json" '"%s %s" % (d["user"], "url" in d)')"
  printf 'test-json-schema (person): ok\n'
  exit 0
fi

if [[ "${1:-}" == "--profiles-only" ]]; then
  # ---- profile export, import, check, subscribe, update and remove: the remotes are local repos the git mock maps
  # shellcheck source=tests/lib/apps-fixtures.sh
  . "$ROOT/tests/lib/apps-fixtures.sh"
  export BENCHBAR_ALLOW_LOCAL_REPOS=1
  PROFILES="$HOME/.config/benchbar/profiles"; mkdir -p "$PROFILES"
  make_app_remote acme_base; make_app_remote acme_hr acme_base
  printf 'https://github.com/acme/acme_base.git\t%s\tpublic\nhttps://github.com/acme/acme_hr.git\t%s\tprivate\nhttps://github.com/acme/ghost.git\t%s\tgone\n' \
    "$REMOTES/acme_base.git" "$REMOTES/acme_hr.git" "$REMOTES/nothing.git" >"$MOCK_STATE/git_remotes"
  printf 'schema = 2\nbase = "v15-lts"\ndescription = "Acme"\n[[apps]]\nname = "acme_base"\nrepo = "https://github.com/acme/acme_base.git"\nbranch = "main"\n[[apps]]\nname = "acme_hr"\nrepo = "https://github.com/acme/acme_hr.git"\nbranch = "main"\nrequires = ["acme_base"]\n' >"$PROFILES/acme.toml"
  live profileExportPlan export-plan.json profile export acme --plan --json
  live profileExportRefusal export-refusal.json profile export acme --drop acme_base --out "$TMP_DIR/no.toml" --yes --json
  live profileExportResult export.json profile export acme --out "$TMP_DIR/shared.toml" --yes --json
  printf '[[apps]]\nname = "ghost"\nrepo = "https://github.com/acme/ghost.git"\nbranch = "main"\n' >>"$TMP_DIR/shared.toml"
  live profileImportPlan import-plan.json profile import "$TMP_DIR/shared.toml" --as shared --plan --json
  assert_eq "['ghost'] False" "$(jget "$LIVE/import-plan.json" '"%s %s" % (d["skipped_apps"], d["check"]["repos"][2]["reachable"])')"
  live profileImportResult import.json profile import "$TMP_DIR/shared.toml" --as shared --yes --json
  live profileCheck check.json profile check shared --json
  BENCHBAR_OFFLINE=1 live profileCheck check-offline.json profile check shared --json
  assert_eq "None" "$(jget "$LIVE/check-offline.json" 'd["repos"][0]["reachable"]')"
  sed_inplace 's/^description = "Acme"$/description = "Acme 2"/' "$TMP_DIR/shared.toml"
  live profileUpdatePlan update-plan.json profile update shared --plan --json
  live profileUpdatePlan update.json profile update shared --yes --json
  assert_eq "imported None True" "$(jget "$LIVE/update.json" '"%s %s %s" % (d["updates"][0]["kind"], d["updates"][0]["behind"], d["applied"])')"
  # a repo of profiles, subscribed to
  mkdir -p "$WORK/team/profiles"
  printf 'base = "v15-lts"\ndescription = "Team"\n[[apps]]\nname = "acme_hr"\nrepo = "https://github.com/acme/acme_hr.git"\nbranch = "main"\n' >"$WORK/team/profiles/team-a.toml"
  git -C "$WORK/team" init -q -b main . && git -C "$WORK/team" add -A && git -C "$WORK/team" commit -q -m profiles
  git clone -q --bare "$WORK/team" "$REMOTES/team.git"
  live profileSubscribeResult subscribe-plan.json profile subscribe "file://$REMOTES/team.git" --plan --json
  live profileSubscribeResult subscribe.json profile subscribe "file://$REMOTES/team.git" --yes --json
  live profileList profile-list-shared.json profile list --json
  assert_eq "0" "$(jget "$LIVE/profile-list-shared.json" '[p for p in d["profiles"] if p["name"] == "team-a"][0]["subscription"]["behind"]')"
  live profileRemovePlan remove-plan.json profile remove team-a --dry-run --json
  live profileRemoveResult remove.json profile remove team-a --yes --json
  live profileRemovePlan remove-plan-file.json profile remove shared --dry-run --json
  assert_eq "subscription file" "$(jget "$LIVE/remove-plan.json" 'd["kind"]') $(jget "$LIVE/remove-plan-file.json" 'd["kind"]')"
  printf 'test-json-schema (profiles): ok\n'
  exit 0
fi

if [[ "${1:-}" == "--retire-only" ]]; then
  # ---- the end of a bench's life: benches of their own, and a person's run (BENCHBAR_NONINTERACTIVE=0) for what deletes data
  printf 'rootpw' >"$MOCK_STATE/mariadb_root_pw"
  export MARIADB_ROOT_PASSWORD=rootpw
  printf '3306 111 mariadbd 127.0.0.1\n' >"$MOCK_LISTEN"
  for n in one two three; do
    b="$HOME/dev/scratch-$n"
    make_fake_bench "$b" "$n.localhost"
    printf '{\n "db_name": "_00000000000000b%d"\n}\n' "${#n}" >"$b/sites/$n.localhost/site_config.json"
    printf 'port 11000\n' >"$b/config/redis_queue.conf"; printf 'port 13000\n' >"$b/config/redis_cache.conf"
    "$FM" register "$b" >/dev/null 2>&1 || fail "register $b"
  done
  ONE="$HOME/dev/scratch-one"; TWO="$HOME/dev/scratch-two"; THREE="$HOME/dev/scratch-three"
  "$FM" service --yes --bench-dir "$BENCH" >"$LIVE/service.out" 2>&1 </dev/null || fail "service: $(cat "$LIVE/service.out")"
  "$FM" service --yes --bench-dir "$ONE" >"$LIVE/service.out" 2>&1 </dev/null || fail "service: $(cat "$LIVE/service.out")"
  token() { jget "$LIVE/$1" 'd["token"]'; }

  # scratch: marked and cleared; gc: one that expired, one that waits and the default bench
  export FL_NOW=1800000000
  live benchScratch scratch.json bench scratch "$ONE" --ttl 2 --yes --json
  live benchScratch scratch-two.json bench scratch "$TWO" --yes --json
  live benchScratch scratch-default.json bench scratch "$BENCH" --ttl 1 --yes --json
  live benchScratch scratch-three.json bench scratch "$THREE" --yes --json
  live benchScratch scratch-clear.json bench scratch "$THREE" --clear --yes --json
  assert_eq "2 False None" "$(jget "$LIVE/scratch.json" 'd["ttl_days"]') $(jget "$LIVE/scratch-clear.json" '"%s %s" % (d["scratch"], d["scratch_until"])')"
  export FL_NOW=1800200000
  live benchGcPlan gc-plan.json bench gc --dry-run --json
  assert_eq "1 1 1" "$(jget "$LIVE/gc-plan.json" '"%d %d %d" % (len(d["expired"]), len(d["pending"]), len(d["skipped"]))')"
  BENCHBAR_NONINTERACTIVE=0 live benchGcResult gc.json bench gc --apply "$(token gc-plan.json)" --yes --json
  assert_eq "$ONE" "$(jget "$LIVE/gc.json" 'd["removed"][0]')"

  # remove: a site with a snapshot, the default bench (refused), and the run; forget: the plan and the run
  mkdir -p "$TWO/sites/two.localhost/snapshots/20260101_000000-seed"
  printf 'dump' >"$TWO/sites/two.localhost/snapshots/20260101_000000-seed/20260101_000000-two_localhost-database.sql.gz"
  live benchRetirePlan remove-plan.json bench remove "$TWO" --dry-run --json
  assert_eq "1 True" "$(jget "$LIVE/remove-plan.json" '"%s %s" % (d["sites"][0]["snapshots"]["count"], d["can_apply"])')"
  live benchRetirePlan remove-default.json bench remove "$BENCH" --dry-run --json
  assert_eq "False" "$(jget "$LIVE/remove-default.json" 'd["can_apply"]')"
  BENCHBAR_NONINTERACTIVE=0 live benchRetireResult remove.json bench remove "$TWO" --confirm-bench scratch-two --apply "$(token remove-plan.json)" --yes --json
  live benchRetirePlan forget-plan.json bench forget "$THREE" --dry-run --json
  live streamLine forget.jsonl bench forget "$THREE" --apply "$(token forget-plan.json)" --yes --jsonl
  assert_eq "None" "$(jget "$LIVE/remove-default.json" 'd["sites"][0].get("snapshots")')"

  # the databases no site names
  printf '_00000000000000b5\n_00000000000000dd\n_00000000000000ee\nmysql\n' >"$MOCK_STATE/mariadb_dbs"
  mkdir -p "$BENCH/archived/sites/old.localhost"
  printf '{\n "db_name": "_00000000000000dd"\n}\n' >"$BENCH/archived/sites/old.localhost/site_config.json"
  live orphanDatabases orphans.json db orphans --json
  assert_eq "2 None" "$(jget "$LIVE/orphans.json" '"%d %s" % (len(d["orphans"]), d["orphans"][1]["archived_site"])')"
  printf 'test-json-schema (retire): ok\n'
  exit 0
fi

if [[ "${1:-}" == "--share-only" ]]; then
  # ---- share: what the mocks print. The room is a stand-in on the control socket with a code of its own, and
  # the guest's room is the gateway of tests/share on loopback: no real bench, room, host or code
  export BENCHBAR_LABS=lan-rooms BENCHBAR_SUDO=gui MARIADB_ROOT_PASSWORD=rootpw XDG_RUNTIME_DIR="$TMP_DIR/run"
  export FL_NC="$ROOT/tests/mocks/bin/nc" FL_CURL="$ROOT/tests/mocks/bin/curl" FL_IP="$ROOT/tests/mocks/bin/ip"
  export MOCK_ENV_PYTHON="$ROOT/tests/mocks/env-python" FL_SHARE_CONTROL_SOCK="$TMP_DIR/c.sock"
  mkdir -m 700 "$XDG_RUNTIME_DIR"
  printf 'rootpw' >"$MOCK_STATE/mariadb_root_pw"
  printf 'eth0\n' >"$MOCK_STATE/lan_iface"; printf '192.168.1.20\n' >"$MOCK_STATE/lan_ip"
  cp "$ROOT/tests/mocks/frappe-python" "$BENCH/env/bin/python"; chmod +x "$BENCH/env/bin/python"
  SITE="$(tr -d '[:space:]' <"$BENCH/sites/currentsite.txt")"
  printf '%s\n' '[{"name":"sam@example.com","full_name":"Sam Rao","user_type":"System User","enabled":1,"roles":["Sales User","System Manager"]}]' >"$MOCK_STATE/users.json"

  # before share setup, and its plan
  live shareStatus share-status-unset.json share status --json
  assert_eq "off None None" "$(jget "$LIVE/share-status-unset.json" '"%s %s %s" % (d["state"], d["copy"], d["host_key"])')"
  live shareUsers share-users.json share users --json
  live streamLine share-setup-now.jsonl share setup --users sam@example.com --backup-now --dry-run --json
  head -n1 "$LIVE/share-setup-now.jsonl" >"$LIVE/share-setup-plan.json"
  check live shareSetupPlan "$LIVE/share-setup-plan.json"
  assert_eq "None" "$(jget "$LIVE/share-setup-plan.json" 'd["source_stamp"]')"

  # the bash 3.2 container of CI has no openssl; the Linux and Mac jobs have it
  if [[ ! -x /usr/bin/openssl ]]; then
    printf 'test-json-schema (share): ok (the documents of a set up copy and of a room SKIPPED: no openssl)\n'
    exit 0
  fi

  # a copy that is set up, with an app that moved on since: the checks, and the status with them
  SHARE="$FL_STATE_DIR/share"; COPY="$BENCH/sites/share.localhost"
  mkdir -p "$SHARE" "$COPY"; chmod 700 "$SHARE"
  printf '{\n "db_name": "_share"\n}\n' >"$COPY/site_config.json"
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -keyout "$SHARE/host.key" -out "$SHARE/host.crt" -subj /CN=test -days 2 2>/dev/null
  cat >"$SHARE/share.json" <<JSON
{
  "v": 3,
  "site": "$SITE",
  "share_site": "share.localhost",
  "allowed_users": ["sam@example.com"],
  "room_label": "Test Room",
  "seats": [
    {"seat_id":"s_11111111","user":"sam@example.com","full_name":"Sam Rao","roles":["Sales User"]},
    {"seat_id":"s_22222222","user":"asha@example.com","full_name":"Asha K","roles":["Stock User"]}
  ],
  "web_port": 8001,
  "fingerprint": "sha256:$(printf '0123456789abcdef%.0s' 1 2 3 4)",
  "copy_made": "2026-11-02T10:00:00Z",
  "apps_at_copy": {"frappe":"$(printf 'a%.0s' {1..40})"}
}
JSON
  live sharePreflight share-preflight.json share preflight --json
  assert_eq "['frappe'] True" "$(jget "$LIVE/share-preflight.json" '"%s %s" % ([c["apps"] for c in d["checks"] if c["id"] == "copy_drift"][0], "rule" in [c for c in d["checks"] if c["id"] == "wsl_networking"][0])')"
  live shareStatus share-status-off.json share status --preflight --json
  assert_eq "off True critical" "$(jget "$LIVE/share-status-off.json" '"%s %s %s" % (d["state"], d["copy"]["drifted"], d["preflight"]["checks"][0]["class"])')"
  live sharePeople share-people-off.json share people --json
  printf '{"ts":"%s","device":"d_0a1b2c3d","seat":"s_11111111","method":"GET","path":"/app/sales-invoice","status":200}\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >"$SHARE/activity-$(date -u +%Y-%m-%d).log"

  NODE="$(command -v node 2>/dev/null || true)"
  if [[ -z "$NODE" ]] || [[ "$("$NODE" -p 'process.versions.node.split(".")[0]')" -lt 22 ]]; then
    printf 'test-json-schema (share): ok (the room documents SKIPPED: no node 22)\n'
    exit 0
  fi
  mkdir -p "$TMP_DIR/nodebin"; chmod 755 "$TMP_DIR/nodebin"
  printf '#!/bin/bash\nexec "%s" "$@"\n' "$NODE" >"$TMP_DIR/nodebin/node"; chmod 755 "$TMP_DIR/nodebin/node"
  export FL_SHARE_NODE="$TMP_DIR/nodebin/node"

  # the room that is on
  printf '{"room_label":"Test Room","port":8443,"seat_mode":"host","started_epoch":%s,"deadline_epoch":%s}\n' "$(date +%s)" "$(($(date +%s) + 3600))" >"$SHARE/gateway.json"
  mkdir -p "$MOCK_STATE/units"
  printf 'LoadState=loaded\nActiveState=active\nMainPID=1\n' >"$MOCK_STATE/units/benchbar-share-gateway.service"
  cat >"$TMP_DIR/gw.py" <<'PY'
import json, os, socket, sys, time
def person(i, name, seat, full):
    return {"id": i, "name": name, "model": "Laptop", "seat_id": seat, "full_name": full, "paired_ip": "192.168.1.31",
            "added": "2026-11-03T09:00:00.000Z", "last_seen": None if seat is None else "2026-11-03T09:05:00.000Z", "online": seat is not None}
people = [person("d_0a1b2c3d", "Sam", "s_11111111", "Sam Rao"), person("d_1a2b3c4d", "Asha", None, None)]
status = {"ok": True, "deadline_epoch": int(time.time()) + 3600, "online": ["d_0a1b2c3d"], "web_up": True, "locked": False, "lock_reason": None,
          "budget_left": 10, "seats": 2, "people": 2, "join_trouble": False, "wipe_failed": ["asha@example.com"]}
replies = {"status": status, "people": {"ok": True, "people": people}, "code": {"ok": True, "code": "000000", "salt": "0" * 32}, "wipe": {"ok": True, "wiped": 1, "wipe_failed": []}}
srv = socket.socket(socket.AF_UNIX)
srv.bind(sys.argv[1])
srv.listen(8)
srv.settimeout(1)
parent = os.getppid()
while os.getppid() == parent:
    try:
        conn, _ = srv.accept()
        conn.settimeout(2)
        msg = json.loads(conn.makefile().readline())
        conn.sendall((json.dumps(replies.get(msg.get("op"), {"ok": False, "error": "unknown_op"})) + "\n").encode())
        conn.close()
    except (OSError, ValueError):
        continue
PY
  python3 "$TMP_DIR/gw.py" "$FL_SHARE_CONTROL_SOCK" &
  GW_PID=$!
  # shellcheck disable=SC2016  # expanded when it runs
  on_exit 'kill "$GW_PID" ${ROOM_PID:-} 2>/dev/null || true'
  for ((n = 0; n < 100; n++)); do [[ ! -S "$FL_SHARE_CONTROL_SOCK" ]] || break; sleep 0.1; done
  live shareStatus share-status-on.json share status --json
  assert_eq "on host 0123456789abcdef" "$(jget "$LIVE/share-status-on.json" '"%s %s %s" % (d["state"], d["seat_mode"], d["host_key"])')"
  live sharePeople share-people.json share people --json
  assert_eq "None d_0a1b2c3d 1" "$(jget "$LIVE/share-people.json" '"%s %s %s" % (d["people"][1]["seat_id"], d["seats"][0]["held_by"], d["wipe"]["wiped"])')"
  live shareCode share-code.json share code --json
  live shareInvite share-invite.json share invite --json
  live shareLog share-log.json share log --json
  assert_eq "Sam Rao" "$(jget "$LIVE/share-log.json" 'd["entries"][0]["user"]')"

  # a guest: the look, the join with no seat yet, the seat, the list, leave and forget
  export FL_SHARE_GUEST_LOOPBACK=1
  cat >"$TMP_DIR/room.js" <<'JS'
const H = require(process.argv[2] + "/tests/share/helpers.js");
H.startGateway({ config: {} }).then((gw) => {
    process.stdout.write(JSON.stringify({ port: gw.port, sock: gw.cfg.control_sock }) + "\n");
    process.on("SIGTERM", () => gw.stop().then(() => process.exit(0)));
});
JS
  cat >"$TMP_DIR/code.py" <<'PY'
import json, socket, sys
c = socket.socket(socket.AF_UNIX)
c.connect(sys.argv[1])
c.sendall(b'{"op":"code"}\n')
print(json.loads(c.makefile().readline())["code"])
PY
  live shareJoined share-joined-none.json share joined --json
  "$NODE" "$TMP_DIR/room.js" "$ROOT" >"$TMP_DIR/room.out" 2>&1 &
  ROOM_PID=$!
  for ((n = 0; n < 150; n++)); do ! grep -q '^{' "$TMP_DIR/room.out" || break; sleep 0.1; done
  grep '^{' "$TMP_DIR/room.out" >"$TMP_DIR/room.json" || fail "the room did not start: $(cat "$TMP_DIR/room.out")"
  ROOM="127.0.0.1:$(jget "$TMP_DIR/room.json" 'd["port"]')"
  live shareLook share-look.json share join "$ROOM" --dry-run --json
  # the code goes in on stdin, as the tray sends it, and stays in this folder
  python3 "$TMP_DIR/code.py" "$(jget "$TMP_DIR/room.json" 'd["sock"]')" | "$FM" share join "$ROOM" --name "Test PC" --no-wait --no-open --json >"$LIVE/share-join-waiting.json" 2>"$LIVE/share-join.err" \
    || fail "share join: $(cat "$LIVE/share-join.err")"
  check live shareJoin "$LIVE/share-join-waiting.json"
  assert_eq "waiting False None" "$(jget "$LIVE/share-join-waiting.json" '"%s %s %s" % (d["state"], d["host_assigns"], d["seats"][0]["taken_by"])')"
  live shareJoin share-join-ready.json share join "$ROOM" --seat seat2 --no-open --json
  assert_eq "ready False" "$(jget "$LIVE/share-join-ready.json" '"%s %s" % (d["state"], "seats" in d)')"
  live shareJoined share-joined.json share joined --json
  live streamLine share-leave.jsonl share leave --json
  tail -n1 "$LIVE/share-leave.jsonl" >"$LIVE/share-leave.json"; check live shareLeave "$LIVE/share-leave.json"
  live shareJoined share-joined-closed.json share joined --json
  live streamLine share-forget.jsonl share forget --json
  tail -n1 "$LIVE/share-forget.jsonl" >"$LIVE/share-forget.json"; check live shareLeave "$LIVE/share-forget.json"
  assert_eq "False True" "$(jget "$LIVE/share-forget.json" '"%s %s" % (d["told_host"], d["forgotten"])')"
  printf 'test-json-schema (share): ok\n'
  exit 0
fi

# the stream of a command that changes things: plan, steps, done with its envelope
live serviceLine service.jsonl service --yes --json --bench-dir "$BENCH"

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
live serviceLine service-dry.jsonl service --dry-run --json --bench-dir "$BENCH"
live streamLine up-dry.jsonl up --dry-run --json --bench-dir "$BENCH"
live repairPlan repair-plan.json repair --dry-run --json --bench-dir "$BENCH"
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
wait "$SITES_PID" || { cat "$TMP_DIR/sites.out" >&2; fail "the live checks of the site commands"; }
cat "$TMP_DIR/sites.out"
wait "$APPS_PID" || { cat "$TMP_DIR/apps.out" >&2; fail "the live checks of the app commands"; }
cat "$TMP_DIR/apps.out"
wait "$SETUP_PID" || { cat "$TMP_DIR/setup.out" >&2; fail "the live checks of the set up of a bench"; }
cat "$TMP_DIR/setup.out"
wait "$PERSON_PID" || { cat "$TMP_DIR/person.out" >&2; fail "the live checks of open as"; }
cat "$TMP_DIR/person.out"
wait "$PROFILES_PID" || { cat "$TMP_DIR/profiles.out" >&2; fail "the live checks of the shared profiles"; }
cat "$TMP_DIR/profiles.out"
wait "$SHARE_PID" || { cat "$TMP_DIR/share.out" >&2; fail "the live checks of a shared site"; }
cat "$TMP_DIR/share.out"
wait "$RETIRE_PID" || { cat "$TMP_DIR/retire.out" >&2; fail "the live checks of the end of a bench"; }
cat "$TMP_DIR/retire.out"

printf 'test-json-schema: ok\n'
