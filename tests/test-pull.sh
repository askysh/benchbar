#!/usr/bin/env bash
# benchbar pull: a fake production server (ssh, rsync, scp and gpg mocks
# serve a folder in $MOCK_STATE) copied into new local sites. Nothing here
# connects anywhere.
# shellcheck source=tests/lib/harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"

# never the real tools: a mock that is not executable would let the real ssh run
for m in ssh rsync scp gpg df; do
  [[ "$(command -v "$m")" == "$ROOT/tests/mocks/bin/$m" ]] || fail "the ${m} mock is not first on PATH (is it executable?)"
done

BENCH="$HOME/dev/pull-bench"
make_fake_bench "$BENCH" devsite
printf 'port 11000\n' >"$BENCH/config/redis_queue.conf"; printf 'port 13000\n' >"$BENCH/config/redis_cache.conf"
cp "$ROOT/tests/mocks/frappe-python" "$BENCH/env/bin/python"; chmod +x "$BENCH/env/bin/python"
mkdir -p "$BENCH/apps/erpnext/erpnext" "$BENCH/apps/frappe/.git" "$BENCH/apps/erpnext/.git"
printf '__version__ = "15.41.0"\n' >"$BENCH/apps/frappe/frappe/__init__.py"
printf '__version__ = "15.30.0"\n' >"$BENCH/apps/erpnext/erpnext/__init__.py"
printf 'ref: refs/heads/version-15\n' >"$BENCH/apps/frappe/.git/HEAD"
printf 'ref: refs/heads/develop\n' >"$BENCH/apps/erpnext/.git/HEAD"
# the MariaDB root password is in the (mocked) Keychain, so nothing passes it around
printf 'rootpw' >"$MOCK_STATE/mariadb_root_pw"
mkdir -p "$MOCK_STATE/keychain"; printf 'rootpw\n' >"$MOCK_STATE/keychain/benchbar-mariadb--root"
unset MARIADB_ROOT_PASSWORD ADMIN_PASSWORD

# ---- the fake production server: ~/frappe-bench with erp.example.com
RS="erp.example.com"
RB="$MOCK_STATE/remote/home/frappe-bench"
BK="$RB/sites/$RS/private/backups"
ENC_KEY="prodEncKey-Zm9vYmFyYmF6cXV4"
BACKUP_KEY="prodBackupKey-s3cr3t"
mkdir -p "$BK" "$RB/env/bin"
cp "$ROOT/tests/mocks/frappe-python" "$RB/env/bin/python"; chmod +x "$RB/env/bin/python"
for a in frappe erpnext hrms; do
  mkdir -p "$RB/apps/$a/.git"; printf 'ref: refs/heads/version-15\n' >"$RB/apps/$a/.git/HEAD"
  printf 'https://github.com/frappe/%s.git\n' "$a" >"$RB/apps/$a/.git/origin_url"
done
printf 'https://x-access-token:ghp_SECRETTOKEN@github.com/frappe/hrms.git\n' >"$RB/apps/hrms/.git/origin_url"
printf 'frappe  15.40.0 version-15\nerpnext 15.30.0 version-15\nhrms    15.20.0 version-15\n' >"$RB/sites/$RS/installed_apps"
write_remote_config() {
  python3 - "$RB/sites/$RS/site_config.json" "$@" <<'PY'
import json, sys
conf = {"db_name": "_prod", "db_password": "proddbpw"}
for kv in sys.argv[2:]:
    k, v = kv.split("=", 1)
    conf[k] = v
json.dump(conf, open(sys.argv[1], "w"), indent=1)
PY
}
write_remote_config "encryption_key=$ENC_KEY" "backup_encryption_key=$BACKUP_KEY"
printf '%s' "$ENC_KEY" >"$MOCK_STATE/site_key"
printf '%s' "$BACKUP_KEY" >"$MOCK_STATE/backup_key"
cat >"$MOCK_STATE/dump.sql" <<'SQL'
INSERT INTO `tabDefaultValue` VALUES ('a','__default','installed_apps','[\"frappe\",\"erpnext\",\"hrms\"]');
SQL
gzip -c "$MOCK_STATE/dump.sql" >"$MOCK_STATE/remote_dump.sql.gz"
make_backup_set() {
  # make_backup_set TIMESTAMP [ENC]: a complete set in the server's backup folder
  local base="$BK/$1-erp_example_com" enc="${2:+-enc}"
  cp "$MOCK_STATE/remote_dump.sql.gz" "${base}-database${enc}.sql.gz"
  mktar "${base}-files${enc}.tar"
  mktar "${base}-private-files${enc}.tar"
  cp "$RB/sites/$RS/site_config.json" "${base}-site_config_backup${enc}.json"
}
make_backup_set 20260924_020000
make_backup_set 20260925_020000
SRC="prod:$RS"

# every secret of the run: none may reach a command line, a mock call log,
# the output or the run log
assert_no_secrets() {
  local s
  for s in rootpw adminpw "$ENC_KEY" "$BACKUP_KEY" proddbpw ghp_SECRETTOKEN; do
    ! grep -q -F -- "$s" "$MOCK_LOG" || fail "secret ${s} in the mock call log ${1:-}"
    assert_not_contains "$OUT" "$s" "${1:-}"
    ! grep -r -q -F -- "$s" "$FL_STATE_DIR/logs" 2>/dev/null || fail "secret ${s} in the run log ${1:-}"
  done
}
# only the read only commands benchbar may run on the server (and bench backup when asked)
assert_remote_allowlist() {
  local extra="${1:-}" bad
  bad="$(grep '^ssh ' "$MOCK_LOG" | grep -v -E -e 'echo benchbar-ok$' -e 'list-apps$' -e 'rev-parse --abbrev-ref HEAD' \
    -e '&& ls -1$' -e '&& wc -c ' -e 'has encryption_key backup_encryption_key$' -e 'value (encryption_key|backup_encryption_key)$' \
    -e 'command -v rsync$' -e ' -O exit ' ${extra:+-e "$extra"} || true)"
  [[ -z "$bad" ]] || fail "remote commands outside the allowlist:"$'\n'"$bad"
}
pulled_files() { find "$BENCH/.benchbar/pulls" -type f 2>/dev/null | wc -l | tr -d ' '; }
conf_get() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get(sys.argv[2], ""))' "$BENCH/sites/$1/site_config.json" "$2"; }

# ---- refusals before anything happens
run_fm pull --bench-dir "$BENCH"; assert_eq "1" "$CODE" "$OUT"; assert_contains "$OUT" "Usage: benchbar pull HOST:SITE"
run_fm pull "-oProxyCommand=x:$RS" --bench-dir "$BENCH"; assert_eq "64" "$CODE" "$OUT"
run_fm pull "$SRC" --as "Bad_Name" --bench-dir "$BENCH"; assert_eq "1" "$CODE" "$OUT"; assert_contains "$OUT" "Invalid site name"
run_fm pull "$SRC" --skip-app frappe --bench-dir "$BENCH"; assert_eq "1" "$CODE" "$OUT"; assert_contains "$OUT" "frappe cannot be skipped"
touch "$MOCK_STATE/ssh_refused"
run_fm pull "$SRC" --as copy1 --yes --bench-dir "$BENCH"
assert_eq "1" "$CODE" "$OUT"; assert_contains "$OUT" "No SSH connection to prod"; assert_contains "$OUT" "~/.ssh/config"
rm -f "$MOCK_STATE/ssh_refused"
run_fm pull "$SRC" --remote-bench /srv/nothing --as copy1 --yes --bench-dir "$BENCH"
assert_eq "1" "$CODE" "$OUT"; assert_contains "$OUT" "No site erp.example.com in /srv/nothing"

# ---- a missing app stops the run with the get-app command, no token shown
reset_calls
run_fm pull "$SRC" --as copy1 --yes --bench-dir "$BENCH"
assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "bench get-app --branch version-15 https://github.com/frappe/hrms.git"
assert_contains "$OUT" "--skip-app APP"
assert_not_contains "$OUT" "ghp_SECRETTOKEN"
assert_no_file "$BENCH/sites/copy1"
assert_calls_not_contain '^(rsync|scp) '
assert_remote_allowlist

# ---- dry run: reads the server, changes nothing anywhere
reset_calls
snap="$(snapshot "$BENCH" "$FL_HOSTS_FILE" "$FL_STATE_DIR" "$MOCK_STATE/remote")"
run_fm pull "$SRC" --as copy1 --skip-app hrms --dry-run --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "20260925_020000"
assert_contains "$OUT" "nothing is written on prod"
assert_contains "$OUT" "Restore into copy1"
assert_contains "$OUT" "hrms"
assert_eq "$snap" "$(snapshot "$BENCH" "$FL_HOSTS_FILE" "$FL_STATE_DIR" "$MOCK_STATE/remote")" "(dry run)"
assert_calls_not_contain '^(rsync|scp|gpg|sudo) '
assert_calls_not_contain '^python benchbar-frappe'
assert_calls_not_contain '^bench '
assert_calls_not_contain ' backup( --with-files)?$'
assert_remote_allowlist
assert_contains "$OUT" "Create the site copy1 (bench new-site)"

# ---- a target the restore cannot go into stops the dry run too, instead of
# failing at its first step (--replace on a folder that is no site used to
# print [OK] and fail at "bench backup", step 1)
mkdir -p "$BENCH/sites/halfmade"
reset_calls
snap="$(snapshot "$BENCH" "$FL_HOSTS_FILE" "$FL_STATE_DIR" "$MOCK_STATE/remote")"
for flags in "--replace" ""; do
  # shellcheck disable=SC2086  # the flag is a word or nothing
  run_fm pull "$SRC" --as halfmade --skip-app hrms $flags --dry-run --bench-dir "$BENCH"
  assert_eq "1" "$CODE" "$OUT"
  assert_contains "$OUT" "[FAIL] Site halfmade cannot be restored into: sites/halfmade exists but has no site_config.json"
  assert_contains "$OUT" "mv ${BENCH}/sites/halfmade"
done
assert_eq "$snap" "$(snapshot "$BENCH" "$FL_HOSTS_FILE" "$FL_STATE_DIR" "$MOCK_STATE/remote")" "(a refused dry run writes nothing)"
assert_calls_not_contain '^(rsync|scp|gpg|sudo|bench) '
rmdir "$BENCH/sites/halfmade"
# a new-site cut short before leaves its marker: the same refusal, with its recovery
mkdir -p "$BENCH/sites/cutshort" "$BENCH/logs/.benchbar"
printf '2026-10-03T10:00:00Z\n' >"$BENCH/logs/.benchbar/creating-cutshort"
run_fm pull "$SRC" --as cutshort --skip-app hrms --dry-run --bench-dir "$BENCH"
assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "an earlier bench new-site did not finish"
assert_contains "$OUT" "mv ${BENCH}/sites/cutshort ~/cutshort.incomplete"
rmdir "$BENCH/sites/cutshort"; rm -f "$BENCH/logs/.benchbar/creating-cutshort"
# no root password anywhere: a dry run says so (exit 2), it does not pass with a placeholder
saved_pw="$(cat "$MOCK_STATE/keychain/benchbar-mariadb--root")"
rm -f "$MOCK_STATE/keychain/benchbar-mariadb--root"
run_fm pull "$SRC" --as copy1 --skip-app hrms --dry-run --bench-dir "$BENCH"
assert_eq "2" "$CODE" "$OUT"; assert_contains "$OUT" "The MariaDB root password is needed for the restore"
printf '%s\n' "$saved_pw" >"$MOCK_STATE/keychain/benchbar-mariadb--root"

# ---- the real thing: latest existing backup, key carried, email muted
reset_calls
ADMIN_PASSWORD=adminpw run_fm pull "$SRC" --as copy1 --skip-app hrms --yes --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
assert_calls_contain '^rsync -a --partial --append-verify --info=progress2 -e ssh -o BatchMode=yes -o ControlPath=[^ ]*/cm -o ControlMaster=auto -o ControlPersist=60 prod:frappe-bench/sites/erp.example.com/private/backups/20260925_020000-erp_example_com-database.sql.gz '
assert_calls_contain '^python benchbar-frappe copy1 restore --mariadb-root-password [^ ]*/.benchbar/pulls/erp.example.com-20260925_020000/20260925_020000-erp_example_com-database.sql.gz --with-public-files [^ ]*-files.tar --with-private-files [^ ]*-private-files.tar$'
assert_eq "rootpw" "$(cat "$MOCK_STATE/stdin-restore")" "(the root password reaches restore on stdin)"
# the target did not exist: pull made it first, with the passwords on stdin
n="$(grep -m1 -n '^bench new-site copy1 ' "$MOCK_LOG" | cut -d: -f1)"
r="$(grep -m1 -n '^python benchbar-frappe copy1 restore' "$MOCK_LOG" | cut -d: -f1)"
[[ -n "$n" && -n "$r" && "$n" -lt "$r" ]] || fail "pull creates the site before the restore (${n} ${r})"$'\n'"$(cat "$MOCK_LOG")"
assert_eq "rootpw" "$(sed -n 1p "$MOCK_STATE/stdin-new-site")" "(the root password reaches new-site on stdin)"
assert_eq "adminpw" "$(sed -n 2p "$MOCK_STATE/stdin-new-site")" "(ADMIN_PASSWORD is the new site's Administrator password)"
assert_contains "$OUT" "Create the site copy1 (bench new-site)"
assert_calls_contain '^redis-server config/redis_queue.conf --daemonize yes$' "(v16 restore needs the bench's Redis)"
assert_calls_contain '^redis-cli -p 11000 shutdown save$'
assert_eq "$ENC_KEY" "$(conf_get copy1 encryption_key)" "(the production key)"
assert_eq "localdbpw" "$(conf_get copy1 db_password)" "(nothing else from production)"
assert_eq "1" "$(conf_get copy1 mute_emails)"
assert_eq "1" "$(conf_get copy1 pause_scheduler)"
assert_eq "http://copy1:8000" "$(conf_get copy1 host_name)"
assert_calls_contain '^bench --site copy1 disable-scheduler$'
assert_calls_contain '^bench --site copy1 remove-from-installed-apps hrms$'
assert_calls_contain '^bench --site copy1 migrate$' "(local frappe is newer than the dump)"
assert_calls_contain '^bench --site copy1 clear-cache$'
assert_calls_contain '^python benchbar-frappe copy1 set-admin-password -$'
assert_eq "adminpw" "$(cat "$MOCK_STATE/stdin-set-admin-password")"
grep -q '^127.0.0.1 copy1$' "$FL_HOSTS_FILE" || fail "hosts line for the copy"
assert_contains "$OUT" "apps on copy1: erpnext frappe"
# neutralised by default: the one shared routine ran on the copy, after the restore and before migrate, nothing secret in its call
assert_calls_contain '^python benchbar-neutralise copy1 1$' "(the copy is neutralised, Administrator's login kept)"
n="$(grep -n -m1 '^python benchbar-neutralise copy1 1$' "$MOCK_LOG" | cut -d: -f1)"
m="$(grep -n -m1 '^bench --site copy1 migrate$' "$MOCK_LOG" | cut -d: -f1)"
[[ -n "$n" && -n "$r" && -n "$m" && "$r" -lt "$n" && "$n" -lt "$m" ]] || fail "neutralise runs after the restore and before migrate (${r} ${n} ${m})"
assert_contains "$OUT" "neutralised copy1: 2 webhooks switched off, 1 email accounts switched off, 7 stored secrets cleared"
assert_contains "$OUT" "--keep-secrets"
assert_contains "$OUT" "customer data"
assert_not_contains "$OUT" "stored passwords decrypt"
assert_eq "0" "$(pulled_files)" "(the download is removed afterwards)"
assert_calls_not_contain ' backup( --with-files)?$'
assert_no_file "$MOCK_STATE/remote_backup_taken"
assert_remote_allowlist
assert_no_secrets "(happy path)"
assert_eq "devsite" "$(cat "$BENCH/sites/currentsite.txt")" "(the default site stays)"
# the default: pull again from the last source
run_fm pull --as copy1 --dry-run --bench-dir "$BENCH"
assert_contains "$OUT" "source from the last pull: prod:erp.example.com"

# ---- --keep-secrets: the copy keeps production's integrations and stored passwords (the switch back)
reset_calls
run_fm pull "$SRC" --as keepcopy --skip-app hrms --keep-secrets --yes --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
assert_calls_not_contain 'benchbar-neutralise'
assert_contains "$OUT" "stored passwords decrypt: 5 of 5"
assert_contains "$OUT" "not neutralised (--keep-secrets)"
assert_eq "1" "$(conf_get keepcopy mute_emails)" "(email stays muted)"
assert_eq "1" "$(conf_get keepcopy pause_scheduler)" "(and the scheduler paused)"
assert_no_secrets "(keep secrets)"
run_fm pull "$SRC" --as keepplan --skip-app hrms --keep-secrets --dry-run --bench-dir "$BENCH"
assert_contains "$OUT" "kept as production had them (--keep-secrets)"
assert_not_contains "$OUT" "Neutralise the copy"
# --keep-secrets is a person's decision, like listen all (SVC-4, issue 186): a run nobody watches is
# refused with one line, whatever --yes says, the plan included, and nothing is read or changed
for agent in "env" "--for-agent"; do
  reset_calls
  if [[ "$agent" == "env" ]]; then
    BENCHBAR_NONINTERACTIVE=1 run_fm pull "$SRC" --as keepagent --skip-app hrms --keep-secrets --yes --bench-dir "$BENCH"
  else
    run_fm pull "$SRC" --as keepagent --skip-app hrms --keep-secrets --yes --for-agent --bench-dir "$BENCH"
  fi
  assert_eq "1" "$CODE" "$OUT"
  assert_contains "$OUT" "--keep-secrets leaves production's integrations and stored passwords live in the copy, a person's decision"
  assert_no_file "$BENCH/sites/keepagent"
  assert_calls_not_contain '^(ssh|scp|rsync|bench) ' "(a refused --keep-secrets reaches neither the server nor the bench)"
done
BENCHBAR_NONINTERACTIVE=1 run_fm pull "$SRC" --as keepagent --skip-app hrms --keep-secrets --dry-run --json --bench-dir "$BENCH"
assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "a person's decision"
# without the flag the same agent run is not refused for it
BENCHBAR_NONINTERACTIVE=1 run_fm pull "$SRC" --as keepagent --skip-app hrms --dry-run --bench-dir "$BENCH"
assert_not_contains "$OUT" "a person's decision"
run_fm pull "$SRC" --as neutplan --skip-app hrms --dry-run --bench-dir "$BENCH"
assert_contains "$OUT" "Neutralise the copy"
assert_contains "$OUT" "outbound integrations off, stored secrets cleared"

# ---- an existing site: stop, or --replace after a local backup
reset_calls
run_fm pull "$SRC" --as copy1 --skip-app hrms --yes --bench-dir "$BENCH"
assert_eq "1" "$CODE" "$OUT"; assert_contains "$OUT" "Site copy1 already exists"; assert_contains "$OUT" "--replace"
assert_calls_not_contain '^rsync '
reset_calls
run_fm pull "$SRC" --as copy1 --skip-app hrms --replace --yes --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
b="$(grep -m1 -n '^bench --site copy1 backup --with-files$' "$MOCK_LOG" | cut -d: -f1)"
r="$(grep -m1 -n '^python benchbar-frappe copy1 restore' "$MOCK_LOG" | cut -d: -f1)"
[[ -n "$b" && -n "$r" && "$b" -lt "$r" ]] || fail "--replace backs the site up before the restore"
assert_no_secrets "(replace)"

# ---- a neutralisation that fails stops the run: a half neutralised copy is not handed over
MOCK_NEUTRALISE_FAIL=1 run_fm pull "$SRC" --as neutfail --skip-app hrms --yes --bench-dir "$BENCH"
assert_eq "1" "$CODE" "$OUT"; assert_contains "$OUT" "neutralis"
assert_calls_not_contain '^bench --site neutfail migrate$'
assert_contains "$OUT" "--replace"

# ---- a step that fails between the restore and neutralise says the copy still holds production's secrets
MOCK_BENCH_SITE_SET_CONFIG_EXIT=1 run_fm pull "$SRC" --as midfail --skip-app hrms --yes --bench-dir "$BENCH"
assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "midfail was not neutralised: the copy still holds production's secrets and integrations"
assert_calls_not_contain 'benchbar-neutralise midfail'
assert_calls_not_contain '^bench --site midfail migrate$'

# ---- no key on production: a warning, and the probe says so
write_remote_config "backup_encryption_key=$BACKUP_KEY"
run_fm pull "$SRC" --as nokey --skip-app hrms --keep-secrets --yes --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "[WARN] production has no encryption_key"
assert_contains "$OUT" "5 of 5 stored passwords do not decrypt"
write_remote_config "encryption_key=$ENC_KEY" "backup_encryption_key=$BACKUP_KEY"

# ---- production frappe newer than the bench: stop before anything
sed_inplace 's/^frappe  15.40.0/frappe  15.50.0/' "$RB/sites/$RS/installed_apps"
reset_calls
run_fm pull "$SRC" --as newer --skip-app hrms --yes --bench-dir "$BENCH"
assert_eq "1" "$CODE" "$OUT"; assert_contains "$OUT" "Production runs frappe 15.50.0, this bench frappe 15.41.0"
assert_calls_not_contain '^rsync '
sed_inplace 's/^frappe  15.50.0/frappe  15.40.0/' "$RB/sites/$RS/installed_apps"

# ---- not enough disk: stop before the transfer
printf '0\n' >"$MOCK_STATE/df_avail_kb"
reset_calls
run_fm pull "$SRC" --as lowdisk --skip-app hrms --yes --bench-dir "$BENCH"
assert_eq "1" "$CODE" "$OUT"; assert_contains "$OUT" "Not enough free disk space"
assert_calls_not_contain '^rsync '
rm -f "$MOCK_STATE/df_avail_kb"

# ---- a dropped link: the next run resumes the partial file (old rsync flags)
printf '6' >"$MOCK_STATE/rsync_fail_after"
run_fm pull "$SRC" --as resumed --skip-app hrms --yes --bench-dir "$BENCH"
assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "the download of 20260925_020000-erp_example_com-database.sql.gz stopped"
assert_contains "$OUT" "the transfer resumes"
assert_file "$BENCH/.benchbar/pulls/erp.example.com-20260925_020000/20260925_020000-erp_example_com-database.sql.gz"
assert_no_file "$BENCH/sites/resumed"
printf '2.6.9' >"$MOCK_STATE/rsync_version"
reset_calls
run_fm pull "$SRC" --as resumed --skip-app hrms --yes --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
assert_eq "6" "$(cat "$MOCK_STATE/rsync_resumed_from")" "(resumed from the partial file)"
assert_calls_contain '^rsync -a --partial --progress -e '
assert_calls_not_contain 'append-verify'
rm -f "$MOCK_STATE/rsync_version"

# ---- no rsync on the server: scp
touch "$MOCK_STATE/remote_no_rsync"
reset_calls
run_fm pull "$SRC" --as scpcopy --skip-app hrms --no-files --yes --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
assert_calls_contain '^scp -q -o BatchMode=yes .* prod:frappe-bench/sites/erp.example.com/private/backups/20260925_020000-erp_example_com-database.sql.gz '
assert_calls_not_contain '^rsync '
assert_calls_not_contain '^scp .*files.tar'
rm -f "$MOCK_STATE/remote_no_rsync"

# ---- --new-backup: the site name must be typed, even with --yes
reset_calls
run_fm pull "$SRC" --as fresh --skip-app hrms --new-backup --yes --bench-dir "$BENCH"
assert_eq "1" "$CODE" "$OUT"; assert_contains "$OUT" "needs the production site name typed"
assert_contains "$OUT" "deletes backup files older than keep_backups_for_hours"
run_fm pull "$SRC" --as fresh --skip-app hrms --new-backup --confirm-site erp.example.org --yes --bench-dir "$BENCH"
assert_eq "1" "$CODE" "$OUT"; assert_contains "$OUT" "does not match"
assert_no_file "$MOCK_STATE/remote_backup_taken"
assert_calls_not_contain ' backup( --with-files)?$'
assert_no_file "$BENCH/sites/fresh"
printf '20260926_120000' >"$MOCK_STATE/new_backup_ts"
reset_calls
run_fm pull "$SRC" --as fresh --skip-app hrms --new-backup --confirm-site "$RS" --yes --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
assert_file "$MOCK_STATE/remote_backup_taken"
assert_calls_contain "^ssh .* frappe --site 'erp.example.com' backup --with-files$"
grep -q '20260926_120000-erp_example_com-database.sql.gz' "$MOCK_STATE/restore_args" || fail "the new backup is the one restored"
assert_remote_allowlist 'backup --with-files$'
assert_no_secrets "(new backup)"

# ---- an encrypted backup: gpg here, the passphrase on stdin
make_backup_set 20260926_130000 enc
reset_calls
run_fm pull "$SRC" --as enccopy --skip-app hrms --yes --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
assert_calls_contain '^gpg --batch --yes --quiet --pinentry-mode loopback --passphrase-fd 0 -o [^ ]*/20260926_130000-erp_example_com-database.sql.gz -d [^ ]*/20260926_130000-erp_example_com-database-enc.sql.gz$'
assert_file "$MOCK_STATE/gpg_passphrase_ok"
grep -q -- '--mariadb-root-password [^ ]*/20260926_130000-erp_example_com-database.sql.gz ' "$MOCK_STATE/restore_args" || fail "restore uses the decrypted dump"
assert_eq "0" "$(pulled_files)" "(downloaded and decrypted files removed)"
assert_no_secrets "(encrypted)"
mkdir -p "$MOCK_STATE/aside"; mv "$BK"/20260926_1* "$MOCK_STATE/aside/"

# ---- the plan token: --dry-run --json prints it, --apply TOKEN --yes runs exactly that plan
DLT="$TMP_DIR/tokens"; mkdir -p "$DLT"; cp "$BK"/20260925_020000-* "$DLT/"
plan_token() { printf '%s\n' "${1%%$'\n'*}" | jget - 'd["token"]'; }
plan_of() { "$FM" pull --from-dir "$DLT" --as "$1" --skip-app hrms "${@:2}" --dry-run --json --bench-dir "$BENCH" 2>/dev/null; }
reset_calls
JOUT="$(plan_of tokcopy)" || fail "pull --dry-run --json (token)"
TOK="$(plan_token "$JOUT")"
[[ "$TOK" =~ ^[0-9a-f]{64}$ ]] || fail "the plan line has a token (got '${TOK}')"
assert_eq "True" "$(printf '%s\n' "${JOUT%%$'\n'*}" | jget - 'str(d["dry_run"])')" "(the dry run says so)"
assert_eq "$TOK" "$(plan_token "$(plan_of tokcopy)")" "(the same plan, the same token)"
# other arguments are another plan: the name, the apps, the secrets, the files, the migrate, the scheduler
assert_eq "no" "$([[ "$(plan_token "$(plan_of tokother)")" == "$TOK" ]] && printf yes || printf no)" "(another name)"
for flags in "--skip-app erpnext" "--keep-secrets" "--no-files" "--no-migrate" "--keep-scheduler"; do
  # shellcheck disable=SC2086  # the flag is words
  o="$(plan_of tokcopy $flags)" || fail "plan of ${flags}"
  [[ "$(plan_token "$o")" != "$TOK" ]] || fail "the token of '${flags}' must differ from the plain plan's"$'\n'"$o"
done
# a refusal before anything runs: no token, no --yes, a dry run
run_fm pull --from-dir "$DLT" --as tokcopy --skip-app hrms --apply notatoken --yes --bench-dir "$BENCH"
assert_eq "1" "$CODE" "$OUT"; assert_contains "$OUT" "--apply needs the token of a plan"
run_fm pull --from-dir "$DLT" --as tokcopy --skip-app hrms --apply "$TOK" --bench-dir "$BENCH"
assert_eq "1" "$CODE" "$OUT"; assert_contains "$OUT" "pass its token with --apply TOKEN --yes"
run_fm pull --from-dir "$DLT" --as tokcopy --skip-app hrms --apply "$TOK" --yes --dry-run --bench-dir "$BENCH"
assert_eq "1" "$CODE" "$OUT"; assert_contains "$OUT" "--apply runs the plan; --dry-run shows it"
assert_no_file "$BENCH/sites/tokcopy"
# the token of other arguments: nothing is changed, the run ends in done with exit 1
set +e; JOUT="$("$FM" pull --from-dir "$DLT" --as tokcopy --skip-app hrms --keep-secrets --apply "$TOK" --yes --json --bench-dir "$BENCH" 2>"$TMP_DIR/err")"; code=$?; set -e
assert_eq "1" "$code" "$(cat "$TMP_DIR/err")"
assert_contains "$(cat "$TMP_DIR/err")" "The plan changed since it was shown; nothing was changed"
assert_eq "1" "$(printf '%s\n' "$JOUT" | tail -n1 | jget - 'd["exit"]')" "(a stale token still ends in done)"
assert_no_file "$BENCH/sites/tokcopy"
assert_calls_not_contain '^(bench|python benchbar-frappe|rsync|scp) '
# the right token runs the plan, with no question
reset_calls
set +e; JOUT="$("$FM" pull --from-dir "$DLT" --as tokcopy --skip-app hrms --apply "$TOK" --yes --json --bench-dir "$BENCH" 2>"$TMP_DIR/err")"; code=$?; set -e
assert_eq "0" "$code" "$(cat "$TMP_DIR/err")"
assert_file "$BENCH/sites/tokcopy/site_config.json"
printf '%s\n' "$JOUT" | python3 -c '
import json, sys
events = [json.loads(line) for line in sys.stdin if line.strip()]
plan = events[0]
assert plan["event"] == "plan" and plan["dry_run"] is False and plan["token"] == sys.argv[1], plan
assert any(e["event"] == "gate" and e["name"] == "apply" and e["answer"] == "yes" for e in events), "the apply gate"
assert events[-1]["event"] == "done" and events[-1]["exit"] == 0, events[-1]
# the keys the app reads of the done line stay (macos PullDone: exit, site, url, warnings, neutralised {on, counts, labels})
done = events[-1]
assert {"exit", "site", "url", "warnings", "neutralised"} <= set(done), set(done)
# the log of the run, as in the done line of repair (#413)
assert isinstance(done.get("log"), str) and done["log"].endswith(".log"), done.get("log")
n = done["neutralised"]
assert {"on", "counts", "labels"} <= set(n) and n["on"] is True, n
assert n["counts"] and set(n["counts"]) == set(n["labels"]), n
assert all(isinstance(v, int) for v in n["counts"].values()) and all(isinstance(v, str) for v in n["labels"].values()), n
' "$TOK" || fail "pull --apply events"$'\n'"$JOUT"
# a plan that changed after it was shown: a newer backup is another plan
DLS="$TMP_DIR/stale"; mkdir -p "$DLS"; cp "$BK"/20260925_020000-* "$DLS/"
JOUT="$("$FM" pull --from-dir "$DLS" --as tokstale --skip-app hrms --dry-run --json --bench-dir "$BENCH" 2>/dev/null)" || fail "pull --dry-run --json (stale)"
TOKS="$(plan_token "$JOUT")"
for f in "$BK"/20260925_020000-*; do cp "$f" "$DLS/20260927_020000-${f##*/20260925_020000-}"; done
reset_calls
run_fm pull --from-dir "$DLS" --as tokstale --skip-app hrms --apply "$TOKS" --yes --bench-dir "$BENCH"
assert_eq "1" "$CODE" "$OUT"; assert_contains "$OUT" "The plan changed since it was shown; nothing was changed"
assert_no_file "$BENCH/sites/tokstale"
assert_calls_not_contain '^(bench|python benchbar-frappe|rsync|scp) '

# ---- --json: one object per line on stdout, ending in done
JOUT="$("$FM" pull "$SRC" --as jsoncopy --skip-app hrms --yes --json --bench-dir "$BENCH" 2>/dev/null)" || fail "pull --json failed"
printf '%s\n' "$JOUT" | python3 -c '
import json, sys
events = [json.loads(line) for line in sys.stdin if line.strip()]
assert all(e["schema_version"] == 1 for e in events), "schema_version"
kinds = [e["event"] for e in events]
assert kinds[0] == "plan" and kinds[-1] == "done", kinds
plan = events[0]
assert plan["site"] == "jsoncopy" and plan["backup"]["name"].startswith("20260925_020000"), plan
assert {a["app"]: a["status"] for a in plan["apps"]}["hrms"] == "skipped", plan["apps"]
steps = [e for e in events if e["event"] == "step"]
assert [s["n"] for s in steps] == list(range(1, len(plan["steps"]) + 1)), steps
assert all(s["status"] in ("done", "unchanged", "skipped", "failed") for s in steps), steps
assert any(e["event"] == "progress" and e["bytes"] == e["total"] for e in events), "progress"
assert any(e["event"] == "gate" and e["name"] == "apply" and e["answer"] == "yes" for e in events)
done = events[-1]
assert done["exit"] == 0 and done["site"] == "jsoncopy" and done["decrypt"] == {"ok": 0, "failed": 0}, done
n = done["neutralised"]
assert n["on"] is True and n["counts"]["webhooks"] == 2 and n["counts"]["stored_secrets"] == 7, n
assert n["labels"]["webhooks"] == "webhooks switched off", n
assert plan["neutralise"] is True, plan
' || fail "pull --json events"$'\n'"$JOUT"
set +e; JOUT="$("$FM" pull "$SRC" --as jsonfail --yes --json --bench-dir "$BENCH" 2>/dev/null)"; code=$?; set -e
assert_eq "1" "$code"
assert_eq "1" "$(printf '%s\n' "$JOUT" | tail -n1 | jget - 'd["exit"]')" "(a refusal still ends in done)"

# ---- --from-dir: a backup downloaded by hand, no SSH
DL="$TMP_DIR/download"; mkdir -p "$DL"
cp "$BK"/20260925_020000-* "$DL/"
reset_calls
run_fm pull --from-dir "$DL" --as fromdir --yes --bench-dir "$BENCH"
assert_eq "1" "$CODE" "$OUT"; assert_contains "$OUT" "bench get-app hrms"
run_fm pull --from-dir "$DL" --as fromdir --skip-app hrms --yes --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
assert_calls_not_contain '^(ssh|rsync|scp) '
assert_eq "$ENC_KEY" "$(conf_get fromdir encryption_key)"
assert_file "$DL/20260925_020000-erp_example_com-database.sql.gz" "(the folder is left as it was)"
assert_no_secrets "(from dir)"

# ---- a running bench: its scheduler is paused for the whole bench until
# the copy has its own pause_scheduler and mute_emails, then resumed
add_proc 4242 "honcho start -f Procfile.lean" "$BENCH"
reset_calls
run_fm pull --from-dir "$DL" --as livecopy --skip-app hrms --yes --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "Pause this bench's scheduler during the restore"
q="$(grep -m1 -n 'set-config -g -p pause_scheduler 1$' "$MOCK_LOG" | cut -d: -f1)"
r="$(grep -m1 -n 'benchbar-frappe livecopy restore' "$MOCK_LOG" | cut -d: -f1)"
p="$(grep -m1 -n 'bench --site livecopy set-config -p pause_scheduler 1$' "$MOCK_LOG" | cut -d: -f1)"
u="$(grep -m1 -n 'config remove-common-config pause_scheduler$' "$MOCK_LOG" | cut -d: -f1)"
[[ -n "$q" && -n "$r" && -n "$p" && -n "$u" && "$q" -lt "$r" && "$r" -lt "$p" && "$p" -lt "$u" ]] || fail "pause the bench, restore, pause the site, resume the bench (${q} ${r} ${p} ${u})"$'\n'"$(cat "$MOCK_LOG")"
assert_eq "False" "$(python3 -c 'import json,sys; print("pause_scheduler" in json.load(open(sys.argv[1])))' "$BENCH/sites/common_site_config.json")"
assert_eq "1" "$(conf_get livecopy pause_scheduler)"
# a bench paused by hand stays paused: no step touches it
(cd "$BENCH" && bench set-config -g -p pause_scheduler 1)
reset_calls
run_fm pull --from-dir "$DL" --as livecopy2 --skip-app hrms --yes --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
assert_calls_not_contain 'remove-common-config'
assert_eq "1" "$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["pause_scheduler"])' "$BENCH/sites/common_site_config.json")"
(cd "$BENCH" && bench config remove-common-config pause_scheduler)

# ---- --replace of a site that is there makes no site; of one that is not, creates it
: >"$MOCK_PROCS"
reset_calls
run_fm pull --from-dir "$DL" --as livecopy --skip-app hrms --replace --yes --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
assert_calls_not_contain '^bench new-site'
reset_calls
run_fm pull --from-dir "$DL" --as replacednew --skip-app hrms --replace --yes --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "--replace: there is no site replacednew to replace; it is created"
assert_calls_contain '^bench new-site replacednew '
assert_calls_not_contain 'replacednew backup'

# ---- --no-migrate: the run ends after the restore, before bench migrate
reset_calls
run_fm pull --from-dir "$DL" --as nomig --skip-app hrms --no-migrate --dry-run --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
assert_not_contains "$OUT" "bench migrate"
JOUT="$("$FM" pull --from-dir "$DL" --as nomig --skip-app hrms --no-migrate --dry-run --json --bench-dir "$BENCH" 2>/dev/null)" || fail "pull --dry-run --json"
assert_eq "False True" "$(printf '%s\n' "${JOUT%%$'\n'*}" | jget - 'str(d["migrate"]) + " " + str(d["create_site"])')"
# the app's Pull sheet reads the plan line: every key of its fixture is still printed, and so are the nested ones it reads
printf '%s\n' "${JOUT%%$'\n'*}" | python3 -c '
import json, sys
live = json.loads(sys.stdin.readline())
fixture = json.loads(open(sys.argv[1]).readline())
assert fixture["event"] == "plan" and set(fixture) <= set(live), set(fixture) - set(live)
assert set(fixture["backup"]) <= set(live["backup"]) and set(fixture["apps"][0]) <= set(live["apps"][0])
' "$ROOT/macos/BenchBarTests/Fixtures/pull-plan.jsonl" || fail "pull --dry-run --json and the app fixture pull-plan.jsonl disagree"
reset_calls
run_fm pull --from-dir "$DL" --as nomig --skip-app hrms --no-migrate --yes --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
assert_calls_contain '^python benchbar-frappe nomig restore '
assert_calls_not_contain 'nomig migrate$'
assert_calls_contain '^bench --site nomig clear-cache$'

# ---- --before-migrate: after the restore and the dev safety, before migrate; no secret in its environment
HOOK="$TMP_DIR/hook.sh"
cat >"$HOOK" <<'HOOK'
#!/bin/bash
printf 'hook ran\n' >>"$MOCK_LOG"
{ printf 'cwd=%s\n' "$PWD"; env; } >"$MOCK_STATE/hook_env"
exit "${HOOK_EXIT:-0}"
HOOK
chmod +x "$HOOK"
run_fm pull --from-dir "$DL" --as hooked --skip-app hrms --before-migrate "$TMP_DIR/nosuch.sh" --dry-run --bench-dir "$BENCH"
assert_eq "1" "$CODE" "$OUT"; assert_contains "$OUT" "--before-migrate: no file"
reset_calls
export MY_API_TOKEN=tok1 DB_PASSWORD=pw1 KEEP_ME=kept
MARIADB_ROOT_PASSWORD=rootpw ADMIN_PASSWORD=adminpw run_fm pull --from-dir "$DL" --as hooked --skip-app hrms --before-migrate "$HOOK" --yes --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
r="$(grep -m1 -n 'benchbar-frappe hooked restore' "$MOCK_LOG" | cut -d: -f1)"
p="$(grep -m1 -n 'bench --site hooked set-config -p pause_scheduler 1$' "$MOCK_LOG" | cut -d: -f1)"
h="$(grep -m1 -n '^hook ran$' "$MOCK_LOG" | cut -d: -f1)"
m="$(grep -m1 -n 'bench --site hooked migrate$' "$MOCK_LOG" | cut -d: -f1)"
[[ -n "$r" && -n "$p" && -n "$h" && -n "$m" && "$r" -lt "$p" && "$p" -lt "$h" && "$h" -lt "$m" ]] || fail "restore, dev safety, hook, migrate in order (${r} ${p} ${h} ${m})"$'\n'"$(cat "$MOCK_LOG")"
grep -q "^cwd=$BENCH\$" "$MOCK_STATE/hook_env" || fail "the hook runs in the bench folder"
grep -q '^BENCHBAR_SITE=hooked$' "$MOCK_STATE/hook_env" || fail "BENCHBAR_SITE"
grep -q "^BENCHBAR_BENCH=$BENCH\$" "$MOCK_STATE/hook_env" || fail "BENCHBAR_BENCH"
grep -q '^BENCHBAR_DB_NAME=_mock[0-9]*$' "$MOCK_STATE/hook_env" || fail "BENCHBAR_DB_NAME"
grep -q '^KEEP_ME=kept$' "$MOCK_STATE/hook_env" || fail "the rest of the environment stays"
for v in MARIADB_ROOT_PASSWORD ADMIN_PASSWORD MY_API_TOKEN DB_PASSWORD; do
  ! grep -q "^${v}=" "$MOCK_STATE/hook_env" || fail "${v} is in the hook's environment"
done
assert_no_secrets "(hook)"
# a failing hook stops before migrate
reset_calls
HOOK_EXIT=3 run_fm pull --from-dir "$DL" --as hookfail --skip-app hrms --before-migrate "$HOOK" --yes --bench-dir "$BENCH"
assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "the --before-migrate script failed; hookfail is restored but not migrated"
assert_calls_contain '^hook ran$'
assert_calls_not_contain 'hookfail migrate$'
assert_calls_not_contain 'hookfail clear-cache$'
unset MY_API_TOKEN DB_PASSWORD KEEP_ME
# a hook that is not the script of the plan (swapped while the restore ran) is not run
SWAPPED="$TMP_DIR/swapped.sh"
# shellcheck disable=SC2016  # the script text is written as it is
printf '#!/bin/bash\nprintf "swapped hook ran\\n" >>"$MOCK_LOG"\n' >"$SWAPPED"; chmod +x "$SWAPPED"
reset_calls
# shellcheck disable=SC2016  # bash -c expands its own variables
OUT="$(FL_BENCH_DIR="$BENCH" bash -c '. "$1/lib/frappe-local/ui.sh"; . "$1/lib/frappe-local/run.sh"; . "$1/lib/frappe-local/pull.sh"
  FL_PULL_HOOK="$2"; FL_PULL_HOOK_SHA="$3"; FL_PULL_AS=swapsite; fl_pull_step_before_migrate' _ "$ROOT" "$SWAPPED" "$(printf 'the script of the plan' | shasum -a 256 | awk '{print $1}')" 2>&1)" && CODE=0 || CODE=$?
assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "is not the script the plan showed"
assert_contains "$OUT" "swapsite is restored but not migrated"
assert_calls_not_contain 'swapped hook ran'
# the plan names the hook and the site it creates
JOUT="$("$FM" pull --from-dir "$DL" --as hookplan --skip-app hrms --before-migrate "$HOOK" --dry-run --json --bench-dir "$BENCH" 2>/dev/null)" || fail "pull --dry-run --json"
assert_eq "$HOOK True True" "$(printf '%s\n' "${JOUT%%$'\n'*}" | jget - 'd["before_migrate"] + " " + str(d["migrate"]) + " " + str(d["create_site"])')"
assert_eq "devsite" "$(cat "$BENCH/sites/currentsite.txt")" "(the default site never moves)"

printf 'test-pull: ok\n'
