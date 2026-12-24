#!/usr/bin/env bash
# scripts/check-profile-revisions.sh: a row of config/release-profiles.tsv that changed since the last
# release has a larger revision than anything that release had, or no user would get the change
# ("benchbar profile refresh" takes a table only when its revision is larger).
# shellcheck source=tests/lib/harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"

CHECK="$ROOT/scripts/check-profile-revisions.sh"
export PATH="/usr/bin:/bin"   # a real git, not the mock of the harness
g() { git -c user.name=t -c user.email=t@example.com "$@"; }
run() { set +e; OUT="$(bash "$R/scripts/check-profile-revisions.sh" "$@" 2>&1)"; CODE=$?; set -e; }
R="$TMP_DIR/repo"
git init -q "$R"; mkdir -p "$R/config" "$R/scripts"; cp "$CHECK" "$R/scripts/"
# table A_VALUE A_REVISION B_VALUE B_REVISION
table() { printf 'profile\tnode\trevision\na\t%s\t%s\nb\t%s\t%s\n' "$@" >"$R/config/release-profiles.tsv"; }
commit() { ( cd "$R"; g add -A; g commit -q -m "$1" ); }

# ---- no release in the clone: nothing to compare with
table 22 1 24 1; commit base
run; assert_eq "0" "$CODE" "$OUT"; assert_contains "$OUT" "skipped"
# where the history is (CI's plan job) that is a failure: a check that compares nothing must not pass
run --require; assert_eq "2" "$CODE" "$OUT"; assert_contains "$OUT" "no release tag"
( cd "$R"; g tag v1.0.0 )
run; assert_eq "0" "$CODE" "$OUT"
# ---- a changed row needs more than the largest revision of the release, not only more than its own
table 24 1 24 1; run; assert_eq "1" "$CODE"; assert_contains "$OUT" "a: "; assert_contains "$OUT" "2"
table 24 2 24 1; run; assert_eq "0" "$CODE" "$OUT"
commit two; ( cd "$R"; g tag v1.0.1 )
table 24 2 26 2; run; assert_eq "1" "$CODE"; assert_contains "$OUT" "b: "; assert_contains "$OUT" "3"
table 24 2 26 3; run; assert_eq "0" "$CODE" "$OUT"
# a revision never goes down, and a new row is a change
table 24 1 24 1; run; assert_eq "1" "$CODE" "$OUT"
printf 'c\t30\t2\n' >>"$R/config/release-profiles.tsv"; run; assert_eq "1" "$CODE"; assert_contains "$OUT" "c: "
# a release candidate is no release; a release before the column counts as revision 0; REF names another commit
table 24 2 26 3; commit rc; ( cd "$R"; g tag v1.0.2-rc.1 )
table 24 2 28 3; run; assert_eq "0" "$CODE" "$OUT"
run HEAD; assert_eq "1" "$CODE" "$OUT"
printf 'profile\tnode\na\t20\n' >"$R/config/release-profiles.tsv"; commit old; ( cd "$R"; g tag v1.1.0 )
table 22 1 24 1; run; assert_eq "0" "$CODE" "$OUT"

# ---- a second fix on main before the next release: new against the release, and the same number again
# against main, so whoever stored the first fix would stay on it. A pull request is compared with its base
table 22 1 24 1; commit base2; ( cd "$R"; g tag v1.2.0 )
table 24 2 24 1; commit "first fix"; ( cd "$R"; g branch published )
table 26 2 24 1
run --require; assert_eq "0" "$CODE" "$OUT"
run published; assert_eq "1" "$CODE" "$OUT"; assert_contains "$OUT" "so give it 3"
table 26 3 24 1; run published; assert_eq "0" "$CODE" "$OUT"
run --require nosuchref; assert_eq "2" "$CODE" "$OUT"
# CI does both, in the job that has the whole history and the tags
JOB="$(sed -n '/^  changes:$/,/^  cli-macos:$/p' "$ROOT/.github/workflows/ci.yml")"
assert_contains "$JOB" "fetch-depth: 0"
assert_contains "$JOB" "scripts/check-profile-revisions.sh --require"
# shellcheck disable=SC2016  # the workflow's own text
assert_contains "$JOB" 'BASE_REF: ${{ github.event.pull_request.base.ref }}'
# shellcheck disable=SC2016  # the workflow's own text
assert_contains "$JOB" 'scripts/check-profile-revisions.sh "origin/$BASE_REF"'

# ---- this repository's table against its last release, when the clone has it
OUT="$(bash "$CHECK" 2>&1)" || fail "config/release-profiles.tsv: $OUT"

printf 'test-profile-revisions: ok\n'
