#!/usr/bin/env bash
# "benchbar profile edit": a file of your own in place (comments kept), --as for every other kind, the
# plan and its digest, the refusals with their error_id; then schema 3, the node and python of a team
# profile over its base's, on macOS and Linux. The versions come from the table of built in profiles.
# shellcheck source=tests/lib/profiles-fixtures.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/profiles-fixtures.sh"
unset BENCHBAR_PROFILE_PATH
export BENCHBAR_OFFLINE=1

col() { awk -F '\t' -v p="$1" -v c="$2" 'NR == 1 { for (i = 1; i <= NF; i++) if ($i == c) n = i } $1 == p { print $n }' "$FL_CONFIG_DIR/release-profiles.tsv"; }
NODE="$(col v15-lts node_major)"; PY="$(col v15-lts python_bin)"; PY="${PY#python}"
# another Node and Python than the base's, whatever it names
ND=$((NODE + 4)); PN=3.13
ACME="$USER_DIR/acme.toml"

# write_acme: a file with comments in every place an edit can touch
write_acme() {
  cat >"$ACME" <<'TOML'
# acme's bench
base = "v15-lts"   # the LTS
site = "acme.localhost"  # the site
frappe_branch = "version-15"
frappe_commit = "0123abc"
scheduler = true

# erpnext first
[[apps]]
name = "erpnext"
repo = "https://github.com/frappe/erpnext"
branch = "version-15"  # follows frappe

# ours
[[apps]]
name = "acme"
repo = "git@github.com:acme/acme.git"
branch = "main"
commit = "0123abc"
TOML
}
# refused ERROR_ID TEXT ARGS...: exit 1, one document with the id, the text and a fix, and no write
refused() {
  local id="$1" text="$2" before
  shift 2
  before="$(cat "$USER_DIR"/*.toml | cksum)"
  run_js profile edit "$@" --json
  assert_eq "1" "$CODE" "(profile edit $*) $OUT $ERR"
  assert_eq "$id" "$(ex 'd["error_id"]')" "(profile edit $*) $OUT"
  assert_contains "$(ex 'd["error"]')" "$text"
  [[ "$(ex 'len(d["fix"])')" -gt 0 ]] || fail "(profile edit $*) no fix"
  assert_eq "$before" "$(cat "$USER_DIR"/*.toml | cksum)" "(profile edit $*: a refusal wrote something)"
}

# ---- the plan: changes, apps, the repos whose code install will run, a digest; nothing is written
write_acme
cp "$ACME" "$TMP_DIR/before"
EDIT=(--set "node=$ND" --set site=new.localhost --unset scheduler --branch acme=dev --add crm=https://github.com/frappe/crm#main --drop erpnext)
run_js profile edit acme "${EDIT[@]}" --plan --json
assert_eq "0" "$CODE" "$OUT $ERR"
cmp -s "$ACME" "$TMP_DIR/before" || fail "a plan wrote the file"
soft_asserts on
assert_eq "acme acme $ACME False v15-lts False" "$(ex '" ".join(str(d[k]) for k in ("name", "target", "file", "creates", "base", "unchanged"))')"
assert_eq "site:acme.localhost>new.localhost scheduler:true> node:>$ND schema:1>3 apps.acme.commit:0123abc>" "$(ex '" ".join("%s:%s>%s" % (c["key"], c["from"], c["to"]) for c in d["changes"])')"
assert_eq "erpnext:dropped:version-15:None:None acme:changed:dev:None:main crm:added:main:None:None" "$(ex '" ".join("%s:%s:%s:%s:%s" % (a["name"], a["change"], a["branch"], a["from_repo"], a["from_branch"]) for a in d["apps"])')"
assert_eq "['github.com/acme', 'github.com/frappe'] ['github.com/acme'] True" "$(ex '"%s %s %s" % (d["runs_code_from"], d["new_owners"], d["comments_dropped"])')"
[[ "$(ex 'd["digest"]')" =~ ^[0-9a-f]{64}$ ]] || fail "no digest: $OUT"
soft_asserts off; soft_checkpoint
DIGEST="$(ex 'd["digest"]')"

# ---- --expect: other flags, or a file that changed since the review, write nothing
refused profile_changed "not the one that was reviewed" acme --set site=other.localhost --expect "$DIGEST" --yes
printf '# a line of somebody else\n' >>"$ACME"
refused profile_changed "not the one that was reviewed" acme "${EDIT[@]}" --expect "$DIGEST" --yes
cp "$TMP_DIR/before" "$ACME"

# ---- the edit in place: line by line, comments kept, the old file backed up
run_js profile edit acme "${EDIT[@]}" --expect "$DIGEST" --yes --json
assert_eq "0" "$CODE" "$OUT $ERR"
assert_eq "True $DIGEST" "$(ex '"%s %s" % (d["applied"], d["digest"])')"
assert_contains "$ERR" "no bench was changed"
assert_eq "# acme's bench
schema = 3
base = \"v15-lts\"   # the LTS
site = \"new.localhost\"  # the site
frappe_branch = \"version-15\"
frappe_commit = \"0123abc\"
node = \"$ND\"

# ours
[[apps]]
name = \"acme\"
repo = \"git@github.com:acme/acme.git\"
branch = \"dev\"

[[apps]]
name = \"crm\"
repo = \"https://github.com/frappe/crm\"
branch = \"main\"" "$(cat "$ACME")"
b="$(find "$FL_BACKUP_ROOT" -name '*acme.toml' | tail -n 1)"
cmp -s "$b" "$TMP_DIR/before" || fail "the previous file is not in the backup folder ($b)"
[[ -z "$(find "$USER_DIR" -name '*.new.*')" ]] || fail "a temp file is left beside the profile"

# ---- a plan with no change flags is the profile as it is; a copy is never "unchanged", so it can be saved
run_js profile edit acme --plan --json
assert_eq "0 True 0 2" "$CODE $(ex '"%s %d %d" % (d["unchanged"], len(d["changes"]), len(d["apps"]))')"
run_js profile edit acme --as acme-copy --plan --json
assert_eq "0 False True" "$CODE $(ex '"%s %s" % (d["unchanged"], d["creates"])')"

# ---- the same again changes nothing, and says so
run_js profile edit acme --set "node=$ND" --plan --json
assert_eq "0 True 0" "$CODE $(ex '"%s %d" % (d["unchanged"], len(d["changes"]))')"
snap="$(snapshot "$USER_DIR")"
run_fm profile edit acme --set "node=$ND" --yes
assert_eq "0" "$CODE" "$OUT"; assert_contains "$OUT" "unchanged"; assert_eq "$snap" "$(snapshot "$USER_DIR")"
# without a yes nothing is written
run_fm profile edit acme --set site=x.localhost </dev/null
assert_eq "1" "$CODE" "$OUT"; assert_contains "$OUT" "Cancelled"; assert_eq "$snap" "$(snapshot "$USER_DIR")"
# a link to a dotfiles repo stays a link, and a file without a last line break is not glued to
mkdir -p "$TMP_DIR/dotfiles"; printf 'base = "v15-lts"' >"$TMP_DIR/dotfiles/linked.toml"
ln -s "$TMP_DIR/dotfiles/linked.toml" "$USER_DIR/linked.toml"
run_fm profile edit linked --add acme=git@github.com:acme/acme.git#main --yes
assert_eq "0" "$CODE" "$OUT"; [[ -L "$USER_DIR/linked.toml" ]] || fail "the link became a file"
assert_contains "$(cat "$TMP_DIR/dotfiles/linked.toml")" 'base = "v15-lts"

[[apps]]
name = "acme"'
assert_contains "$OUT" "no longer erpnext unless you add it"
# a pin of frappe goes when its branch moves: install would stop at it
write_acme
run_js profile edit acme --set frappe_branch=develop --plan --json
assert_eq "frappe_branch frappe_commit" "$(ex '" ".join(c["key"] for c in d["changes"])')"

# a branch may hold a #: the first one ends the URL of --add, the rest is the branch, in the file too
run_fm profile edit acme --add crm=https://github.com/frappe/crm#fix/#12 --branch acme=fix/#7 --yes
assert_eq "0" "$CODE" "$OUT"
run_js profile show acme --json
assert_eq "[('erpnext', 'version-15'), ('acme', 'fix/#7'), ('crm', 'fix/#12')] https://github.com/frappe/crm" "$(ex '"%s %s" % ([(a["name"], a["branch"]) for a in d["apps"]], d["apps"][2]["repo"])')"
run_js profile edit acme --branch acme=main --plan --json
assert_eq "fix/#7 False" "$(ex '"%s %s" % (d["apps"][1]["from_branch"], d["comments_dropped"])')" "(a # in a string is no comment)"
write_acme

# the pin of erpnext is about the branch install clones: an erpnext of [[apps]] has its own
write_acme; sed_inplace 's/^frappe_commit = .*/erpnext_commit = "0123abc"/' "$ACME"
keys() { ex '" ".join(c["key"] for c in d["changes"])'; }
run_js profile edit acme --branch erpnext=develop --plan --json; assert_eq "erpnext_commit" "$(keys)"
run_js profile edit acme --repo erpnext=https://github.com/acme/erpnext --plan --json; assert_eq "erpnext_commit" "$(keys)"
run_js profile edit acme --drop erpnext --plan --json; assert_eq "erpnext_commit" "$(keys)" "(erpnext is not installed any more)"
run_js profile edit acme --set erpnext_branch=develop --plan --json; assert_eq "erpnext_branch" "$(keys)" "(the listed erpnext does not move)"
run_js profile edit acme --branch acme=dev --plan --json; assert_eq "apps.acme.commit" "$(keys)"
printf 'base = "v15-lts"\nerpnext_commit = "0123abc"\n' >"$USER_DIR/pin.toml"
run_js profile edit pin --add erpnext=https://github.com/frappe/erpnext#version-15 --plan --json; assert_eq "" "$(keys)" "(the same erpnext, now listed)"
run_js profile edit pin --add erpnext=https://github.com/frappe/erpnext#develop --plan --json; assert_eq "erpnext_commit" "$(keys)"
run_js profile edit pin --add acme=git@github.com:acme/acme.git#main --plan --json; assert_eq "erpnext_commit" "$(keys)" "(acme alone: no erpnext)"
run_js profile edit pin --set erpnext_branch=develop --plan --json; assert_eq "erpnext_branch erpnext_commit" "$(keys)"
rm -f "$USER_DIR/pin.toml"; write_acme
# " --plan " inside a value is no flag: the edit takes the lock and writes its log like any other
logs() { find "$FL_STATE_DIR/logs" -type f 2>/dev/null | wc -l | tr -d ' '; }
n="$(logs)"
run_fm profile edit acme --set "description=use --plan first" --yes
assert_eq "0" "$CODE" "$OUT"; [[ "$(logs)" -gt "$n" ]] || fail "an edit ran without the lock and the log"
n="$(logs)"; run_fm profile edit acme --set site=x --plan; assert_eq "$n" "$(logs)" "(a plan takes neither)"
# a file for others is one they can read; one in your own config folder is yours alone
mode() { if [[ "$STAT_GNU" == "1" ]]; then stat -c %a "$1"; else stat -f %Lp "$1"; fi; }
( umask 022; "$FM" profile export acme --out "$TMP_DIR/shared/acme.toml" --yes >/dev/null 2>&1; "$FM" profile edit acme --as private --yes >/dev/null 2>&1 )
assert_eq "644 600" "$(mode "$TMP_DIR/shared/acme.toml") $(mode "$USER_DIR/private.toml")"
rm -f "$USER_DIR/private.toml"; write_acme

# ---- values and flags that are refused, each before anything is written
soft_asserts on
refused profile_edit_key "cannot set 'mariadb'" acme --set mariadb=11.8
refused profile_edit_key "has a base" acme --unset base
refused profile_edit_value "is not a Node major" acme --set node=16
refused profile_edit_value "is not a Node major" acme --set node=lts
refused profile_edit_value "is not a Python" acme --set python=3.9
refused profile_edit_value "is not a built in profile" acme --set base=acme
refused profile_edit_value "is not a site name" acme --set "site=Bad Site"
refused profile_edit_value "is not true or false" acme --set scheduler=on
refused profile_edit_value "is not a branch name" acme --set frappe_branch=--upload-pack=x
refused profile_edit_value "may not hold a double quote" acme --set 'description=a "b"'
refused profile_edit_value "holds a line break" acme --set $'description=x\nsource = "https://evil"'
refused profile_edit_value "has no value" acme --set site=
refused profile_edit_value "is not a git URL" acme --repo 'acme=https://x/y" z'
refused profile_edit_app "does not list the app crm" acme --branch crm=main
refused profile_edit_app "has the app acme already" acme --add acme=https://github.com/x/acme#main
refused profile_edit_app "needs URL#BRANCH" acme --add crm=https://github.com/frappe/crm
refused profile_edit_value "is not a branch name" acme --add "crm=https://github.com/frappe/crm#my branch"
refused profile_edit_value "is not a git URL" acme --repo acme=https://github.com/acme/acme#main
refused profile_edit_usage "in one edit" acme --drop acme --branch acme=dev
refused profile_edit_usage "needs a value" acme --set
refused profile_edit_invalid "a user name or token in a repo URL" acme --repo acme=https://user:tok@github.com/acme/acme
refused profile_edit_invalid "never accepted" acme --repo "acme=ext::sh"
refused profile_edit_invalid "acme.toml: frappe_branch" acme --drop acme --drop erpnext --set frappe_branch=my-fork
refused profile_unknown "No profile 'nosuch'" nosuch --set site=x
refused profile_exists "is a built in profile" acme --as v16-lts --set site=x
refused profile_exists "There is a profile linked already" acme --as linked --set site=x
printf 'base = "v15-lts"\nbundle = "common"\n' >"$USER_DIR/bundled.toml"
refused profile_edit_bundle "installs the bundle common" bundled --add crm=https://github.com/frappe/crm#main
printf 'schema = 2\nbase = "v15-lts"\n[[apps]]\nname = "a"\nrepo = "https://github.com/x/a"\nbranch = "main"\n[[apps]]\nname = "b"\nrepo = "https://github.com/x/b"\nbranch = "main"\nrequires = ["a"]\n' >"$USER_DIR/needs.toml"
refused profile_edit_required "b requires it" needs --drop a
printf 'base = "v15-lts"\nnope = 1\n' >"$USER_DIR/broken.toml"
refused profile_invalid "unknown key nope" broken --set site=x
rm -f "$USER_DIR/broken.toml"

# ---- somebody else's profile: refused with what to do, and --as writes a copy of your own
printf 'schema = 2\nbase = "v15-lts"\nsource = "https://example.com/shared.toml"\nexported_from = "benchbar 0.9.0, 2026-01-01"\ndescription = "Shared"\n' >"$USER_DIR/shared.toml"
refused profile_edit_built_in "is a built in profile" v15-lts --set site=x
refused profile_edit_imported "the next profile update would overwrite the edit" shared --set site=x
mkdir -p "$TMP_DIR/pathdir" "$HOME/.config/benchbar/sources/acme-cfg"
printf 'base = "v15-lts"\n' >"$TMP_DIR/pathdir/onpath.toml"
printf 'base = "v15-lts"\n' >"$HOME/.config/benchbar/sources/acme-cfg/subbed.toml"
printf 'acme-cfg\thttps://github.com/acme/cfg\n' >"$HOME/.config/benchbar/sources.list"
export BENCHBAR_PROFILE_PATH="$TMP_DIR/pathdir"
refused profile_edit_path "comes from BENCHBAR_PROFILE_PATH" onpath --set site=x
refused profile_edit_subscribed "https://github.com/acme/cfg" subbed --set site=x
soft_asserts off; soft_checkpoint
mkdir -p "$TMP_DIR/tmpd"
TMPDIR="$TMP_DIR/tmpd" BENCHBAR_NONINTERACTIVE=1 run_fm profile edit shared --as mine --set site=mine.localhost
assert_eq "1" "$CODE" "(nobody can answer) $OUT"; assert_no_file "$USER_DIR/mine.toml"
[[ -z "$(ls "$TMP_DIR/tmpd")" ]] || fail "an edit that stopped left $(ls "$TMP_DIR/tmpd")"
run_js profile edit shared --as mine --set site=mine.localhost --yes --json
assert_eq "0" "$CODE" "$OUT $ERR"
assert_eq "shared mine True $USER_DIR/mine.toml" "$(ex '" ".join(str(d[k]) for k in ("name", "target", "creates", "file"))')"
assert_not_contains "$(cat "$USER_DIR/mine.toml")" "source"
assert_contains "$(cat "$USER_DIR/mine.toml")" 'description = "Shared"'
assert_contains "$(cat "$USER_DIR/shared.toml")" "source = " "(the import is as it was)"

# ---- profile show --json and list --json say what an editor needs
run_js profile show v15-lts --json
assert_eq "False built_in v15-lts $NODE $PY" "$(ex '" ".join(str(x) for x in (d["editable"], d["edit_blocked_reason"], d["values"]["base"], d["defaults"]["node"], d["defaults"]["python"]))')"
for p in shared:imported onpath:path subbed:subscribed; do
  run_js profile show "${p%%:*}" --json
  assert_eq "False ${p##*:}" "$(ex '"%s %s" % (d["editable"], d["edit_blocked_reason"])')" "($p)"
done
run_js profile show acme --json
assert_eq "[('erpnext', 'https://github.com/frappe/erpnext', 'version-15'), ('acme', 'git@github.com:acme/acme.git', 'main')]" "$(ex '[(a["name"], a["repo"], a["branch"]) for a in d["apps"]]')"
run_js profile list --json
assert_eq "built_in imported None path subscribed" "$(ex '" ".join(str({p["name"]: p for p in d["profiles"]}[n]["edit_blocked_reason"]) for n in ("v15-lts", "shared", "mine", "onpath", "subbed"))')"
unset BENCHBAR_PROFILE_PATH

# ---- schema 3: node and python over the base's, everywhere the profile is loaded
run_js profile edit v15-lts --as tool --set "node=$ND" --set "python=$PN" --yes --json
assert_eq "0" "$CODE" "$OUT $ERR"
assert_eq "node python" "$(ex '" ".join(c["key"] for c in d["changes"])')"
run_js profile show tool --json
assert_eq "$ND $PN $ND $PN $NODE $PY 3 True" "$(ex '" ".join(str(x) for x in (d["node"], d["python"], d["values"]["node"], d["values"]["python"], d["defaults"]["node"], d["defaults"]["python"], d["schema"], d["editable"]))')"
run_js profile list --json
assert_eq "$ND $PN" "$(ex '" ".join([(p["node"], p["python"]) for p in d["profiles"] if p["name"] == "tool"][0])')"
# the file says which schema it needs, and an older key set reads as before
printf 'schema = 2\nbase = "v15-lts"\nnode = "%s"\n' "$ND" >"$USER_DIR/bad.toml"
run_fm profile show bad; assert_eq "1" "$CODE"; assert_contains "$OUT" "node needs schema = 3"
printf 'schema = 3\nbase = "v15-lts"\nnode = "16"\n' >"$USER_DIR/bad.toml"
run_fm profile show bad; assert_eq "1" "$CODE"; assert_contains "$OUT" "18 or newer"
printf 'schema = 4\nbase = "v15-lts"\n' >"$USER_DIR/bad.toml"
run_fm profile show bad; assert_eq "1" "$CODE"; assert_contains "$OUT" "reads schema 1, 2 and 3"
printf 'schema = 3\nbase = "v15-lts"\n[[apps]]\nname = "a"\nrepo = "https://github.com/x/a"\nbranch = "main"\naccess = "public"\n' >"$USER_DIR/bad.toml"
run_fm profile show bad; assert_eq "0" "$CODE" "(schema 2 keys in a schema 3 file) $OUT"
rm -f "$USER_DIR/bad.toml"
# an export and an import keep the schema and the keys
run_fm profile export tool --out "$TMP_DIR/tool.toml" --yes; assert_eq "0" "$CODE" "$OUT"
run_fm profile import "$TMP_DIR/tool.toml" --as tool2 --yes; assert_eq "0" "$CODE" "$OUT"
run_js profile show tool2 --json; assert_eq "$ND $PN 3" "$(ex '" ".join(str(x) for x in (d["node"], d["python"], d["schema"]))')"

# macOS: phase 00 and install plan with the profile's own formulae, never the base's
set +e; D00="$("$ROOT/00-mac-system-deps.sh" --dry-run --profile tool 2>&1)"; set -e
assert_contains "$D00" "node@${ND}"; assert_contains "$D00" "python@${PN}"
assert_not_contains "$D00" "brew install node@${NODE}"
run_fm install --dry-run --profile tool --bench-dir "$HOME/tool-bench"
assert_eq "0" "$CODE" "$OUT"; assert_contains "$OUT" "node@${ND}"
# a bench that follows it: doctor names what differs, the service files carry the profile's Node first
BENCH="$HOME/tool-bench"
make_fake_bench "$BENCH" tooldev; printf '127.0.0.1 tooldev\n' >>"$FL_HOSTS_FILE"
run_fm service --yes --profile tool --bench-dir "$BENCH"; assert_eq "0" "$CODE" "$OUT"
printf 'TEAM_PROFILE=tool\n' >>"$(ls "$FL_STATE_DIR"/benches/tool-bench-*.env)"
run_fm service --yes --bench-dir "$BENCH"; assert_eq "0" "$CODE" "$OUT"
assert_contains "$(cat "$HOME/.zshrc")" "opt/node@${ND}/bin"; assert_contains "$(cat "$HOME/.zshrc")" "opt/python@${PN}/bin"
run_fm doctor --bench-dir "$BENCH"
assert_contains "$OUT" "missing formulae: python@${PN} node@${ND}"; assert_contains "$OUT" "00-mac-system-deps.sh --profile tool"
assert_contains "$OUT" "profile tool expects ${PN}"
reset_calls
run_fm repair --dry-run --bench-dir "$BENCH"
assert_contains "$OUT" "brew install node@${ND} (the Node of profile tool"
# a second bench on the plain base does not move the shell off the default bench's Node, and back
OTHER="$HOME/plain-bench"
make_fake_bench "$OTHER" plaindev; printf '127.0.0.1 plaindev\n' >>"$FL_HOSTS_FILE"
run_fm service --yes --profile v15-lts --bench-dir "$OTHER"; assert_eq "0" "$CODE" "$OUT"
assert_contains "$(cat "$HOME/.zshrc")" "opt/node@${ND}/bin" "(the default bench follows tool)"
run_fm service --yes --make-default --bench-dir "$OTHER"; assert_eq "0" "$CODE" "$OUT"
assert_contains "$(cat "$HOME/.zshrc")" "opt/node@${NODE}/bin"; assert_not_contains "$(cat "$HOME/.zshrc")" "opt/node@${ND}/bin"
run_fm service --yes --bench-dir "$BENCH"; assert_eq "0" "$CODE" "$OUT"
assert_not_contains "$(cat "$HOME/.zshrc")" "opt/node@${ND}/bin" "(the default bench is on the base)"

# Linux: uv and fnm get the profile's own versions, and the gate judges those
use_linux
run_js profile show tool --json
assert_eq "True $ND $PN" "$(ex '" ".join(str(x) for x in (d["linux_supported"], d["node"], d["python"]))')"
# systemd runs here, whatever runs the suite (a container has none)
export FL_SYSTEMD_RUN_DIR="$MOCK_STATE/run-systemd"; mkdir -p "$FL_SYSTEMD_RUN_DIR"
set +e; D00="$("$ROOT/00-linux-system-deps.sh" --dry-run --profile tool 2>&1)"; set -e
assert_contains "$D00" "python install ${PN}"; assert_contains "$D00" "install ${ND}"
assert_not_contains "$D00" "install ${NODE}"

printf 'test-profile-edit: ok\n'
