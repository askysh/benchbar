#!/usr/bin/env bash
# benchbar self-update: the version compare, --check and --json against a
# mocked GitHub release, --dry-run, the installer it runs (a stub served by
# the curl mock) for a managed install, a git checkout and some other
# install, an app outside ~/Applications, a Homebrew install (brew upgrade
# through the brew mock, never the installer), offline, and never a bench.
# shellcheck source=tests/lib/harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"

# an offered release is installed from its own tag, pinned with --version,
# after its sha256 matched the release's SHA256SUMS
PINNED="https://raw.githubusercontent.com/askysh/benchbar/v99.0.0/install.sh"
SUMS99="https://github.com/askysh/benchbar/releases/download/v99.0.0/SHA256SUMS"

# ---- the version compare
lt() { bash -c '. "$1/lib/frappe-local/ui.sh"; fl_version_lt "$2" "$3"' _ "$ROOT" "$1" "$2"; }
lt 0.5.8 0.6.0 || fail "0.5.8 < 0.6.0"
lt v0.5.8 0.6.0 || fail "v0.5.8 < 0.6.0"
lt 0.9.0 0.10.0 || fail "0.9 < 0.10"
lt 0.6 0.6.1 || fail "0.6 < 0.6.1"
lt 0.6.0-beta.1 0.6.0 || fail "a prerelease comes before its release"
! lt 0.6.0 0.6.0 || fail "equal is not older"
! lt 0.6.0 0.6 || fail "0.6.0 == 0.6"
! lt 0.10.0 0.9.0 || fail "0.10 is newer"
! lt 0.6.0 0.6.0-beta.1 || fail "a release is newer than its prerelease"
! lt local 0.6.0 || fail "a version that does not parse is never older"

release() {
  cat >"$MOCK_STATE/release.json" <<JSON
{"url": "https://api.github.com/repos/askysh/benchbar/releases/1", "html_url": "https://github.com/askysh/benchbar/releases/tag/v$1", "tag_name": "v$1", "draft": false}
JSON
}
# the stub installer records its arguments and the app folder it was given
cat >"$MOCK_STATE/installer.sh" <<'SH'
printf 'args: %s\n' "$*" >>"$MOCK_STATE/installer.log"
printf 'app_dir: %s\n' "${BENCHBAR_APP_DIR:-}" >>"$MOCK_STATE/installer.log"
printf 'api: %s repo: %s\n' "${BENCHBAR_API:-}" "${BENCHBAR_REPO:-}" >>"$MOCK_STATE/installer.log"
echo "stub installer ran"
SH
installer_log() { cat "$MOCK_STATE/installer.log" 2>/dev/null || true; }
# the release's SHA256SUMS lists the stub installer (the curl mock serves release.sums)
sums_for_installer() {
  printf '%s  install.sh\n' "$(shasum -a 256 "$MOCK_STATE/installer.sh" | awk '{print $1}')" >"$MOCK_STATE/release.sums"
}
sums_for_installer
app_at() {
  mkdir -p "$1/BenchBar.app/Contents"
  printf '<plist><dict>\n<key>CFBundleShortVersionString</key>\n<string>%s</string>\n</dict></plist>\n' "$2" >"$1/BenchBar.app/Contents/Info.plist"
}

# ---- --help lists it; its own help
run_fm --help; assert_contains "$OUT" "self-update"
run_fm self-update --help; assert_eq "0" "$CODE"; assert_contains "$OUT" "never runs"
run_fm self-update --bogus; assert_eq "64" "$CODE"; assert_contains "$OUT" "Unknown option for self-update: --bogus"

# ---- up to date: nothing runs
release "$VER"
reset_calls
run_fm self-update --yes; assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "BenchBar is up to date (${VER})"
assert_eq "" "$(installer_log)" "(no installer when up to date)"
# a release candidate is newer than the latest release: the check says so, where it said
# "BenchBar is up to date (0.8.3)" (rc.2 QA on a Mac); once its release is out it is offered
cand="$TMP_DIR/cand"
mkdir -p "$cand"
cp -R "$ROOT/benchbar" "$ROOT/lib" "$ROOT/templates" "$ROOT/config" "$cand/"
sed_inplace 's/^FL_VERSION=".*"$/FL_VERSION="9.9.0-rc.1"/' "$cand/benchbar"
chmod +x "$cand/benchbar"
fm_saved="$FM"; FM="$cand/benchbar"
release 9.8.0
run_fm self-update --check
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "BenchBar 9.9.0-rc.1 is a release candidate, newer than the latest release (9.8.0)"
assert_contains "$OUT" "once 9.9.0 is out, benchbar self-update says how to update this copy" "(a copy of kind other)"
assert_not_contains "$OUT" "is up to date"
release 9.9.0
run_fm self-update --check
assert_contains "$OUT" "BenchBar 9.9.0 is available"
FM="$fm_saved"
release "$VER"
assert_calls_contain "^curl .*--max-time 10 .*/releases/latest"

# ---- --check: this CLI (a git checkout: the repo itself) against 99.0.0
release 99.0.0
reset_calls
run_fm self-update --check; assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "CLI ${VER} at ${ROOT} (a git checkout)"
assert_contains "$OUT" "BenchBar app not installed"
assert_contains "$OUT" "latest release 99.0.0: https://github.com/askysh/benchbar/releases/tag/v99.0.0"
assert_contains "$OUT" "BenchBar 99.0.0 is available"
assert_contains "$OUT" "git -C ${ROOT} pull"
assert_calls_not_contain "install.sh"

# ---- --json: the same, as JSON, and never runs anything
run_fm self-update --json; assert_eq "0" "$CODE" "$OUT"
printf '%s' "$OUT" >"$TMP_DIR/su.json"
assert_eq "1" "$(jget "$TMP_DIR/su.json" 'd["schema_version"]')"
assert_eq "$VER" "$(jget "$TMP_DIR/su.json" 'd["cli_version"]')"
assert_eq "99.0.0" "$(jget "$TMP_DIR/su.json" 'd["latest"]')"
assert_eq "True" "$(jget "$TMP_DIR/su.json" 'd["update_available"]')"
assert_eq "checkout" "$(jget "$TMP_DIR/su.json" 'd["install"]')"
assert_eq "True" "$(jget "$TMP_DIR/su.json" 'd["app_only"]')"
assert_eq "None" "$(jget "$TMP_DIR/su.json" 'd["app_version"]')"
assert_eq "None" "$(jget "$TMP_DIR/su.json" 'd["error"]')"
assert_eq "cd \"\$(mktemp -d)\" && curl --proto '=https' --tlsv1.2 -fsSL -o install.sh ${PINNED} && curl --proto '=https' --tlsv1.2 -fsSL ${SUMS99} | grep ' install.sh\$' | shasum -a 256 -c - && bash install.sh --yes --app-only --version v99.0.0" "$(jget "$TMP_DIR/su.json" 'd["command"]')"
assert_eq "" "$(installer_log)"

# ---- --dry-run: the plan, nothing runs
run_fm self-update --dry-run; assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "runs: cd "
assert_contains "$OUT" "-o install.sh ${PINNED} && "
assert_contains "$OUT" "bash install.sh --yes --app-only --version v99.0.0"
assert_contains "$OUT" "dry-run: nothing was run"
assert_eq "" "$(installer_log)"

# ---- no terminal and no --yes: asks, the answer is no
run_fm self-update </dev/null; assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "Cancelled"
assert_eq "" "$(installer_log)"

# ---- a git checkout with --yes: the installer runs with --app-only
reset_calls
run_fm self-update --yes; assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "stub installer ran"
assert_eq "args: --yes --app-only --version v99.0.0" "$(installer_log | sed -n 1p)" "(the release that was shown, not whatever is latest later)"
assert_contains "$OUT" "install.sh of v99.0.0 matches the release's SHA256SUMS"
assert_calls_contain "^curl --proto =https --tlsv1.2 -fsSL --max-time 60 -o .*/install.sh ${PINNED}$"
assert_calls_contain "^curl --proto =https --tlsv1.2 -fsSL --max-time 60 -o .*/SHA256SUMS ${SUMS99}$"
assert_calls_not_contain '^bench '
# app only: the CLI is not this command's, so git is not asked to check it out
assert_calls_not_contain '^git '
rm -f "$MOCK_STATE/installer.log"

# ---- the installer is checked before it runs
# a changed install.sh (the hash in SHA256SUMS is of another file)
printf '%s  install.sh\n' "$(printf 'something else' | shasum -a 256 | awk '{print $1}')" >"$MOCK_STATE/release.sums"
reset_calls
run_fm self-update --yes; assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "install.sh of v99.0.0 does not match the release's SHA256SUMS"
assert_contains "$OUT" "it was not run"
assert_eq "" "$(installer_log)" "(a changed installer never runs)"
assert_not_contains "$OUT" "stub installer ran"
# a release whose SHA256SUMS does not list install.sh (made before they were)
printf '%s  BenchBar-99.0.0.zip\n' "$STUB_SHA" >"$MOCK_STATE/release.sums"
run_fm self-update --yes; assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "has no line for install.sh, so the installer cannot be checked and was not run"
assert_eq "" "$(installer_log)"
sums_for_installer
# the two test seams are read only under FL_TESTING=1: with it off, an
# installer or an API in the environment changes nothing
reset_calls
FL_TESTING=0 BENCHBAR_INSTALLER_URL="https://evil.example/install.sh" BENCHBAR_API="https://evil.example/api" run_fm self-update --dry-run
assert_eq "0" "$CODE" "$OUT"
assert_not_contains "$OUT" "evil.example"
assert_calls_not_contain 'evil.example'
assert_calls_contain "^curl .*https://api.github.com/repos/askysh/benchbar/releases/latest"
# and with it on, the installer seam is used (and still checked against the sums)
reset_calls
BENCHBAR_INSTALLER_URL="https://raw.githubusercontent.com/askysh/benchbar/testing/install.sh" run_fm self-update --dry-run
assert_contains "$OUT" "-o install.sh https://raw.githubusercontent.com/askysh/benchbar/testing/install.sh && "

# ---- install.sh does not inherit BENCHBAR_API or BENCHBAR_REPO from the
# shell, unless the tests ask for them (FL_TESTING=1)
rm -f "$MOCK_STATE/installer.log"
FL_TESTING=0 BENCHBAR_API="https://evil.example/api" BENCHBAR_REPO="https://evil.example/repo.git" run_fm self-update --yes
assert_eq "0" "$CODE" "$OUT"
assert_eq "api:  repo: " "$(installer_log | sed -n 3p)" "(the installer got no BENCHBAR_API or BENCHBAR_REPO)"
rm -f "$MOCK_STATE/installer.log"
BENCHBAR_API="https://api.github.com/repos/askysh/benchbar" BENCHBAR_REPO="file:///repo.git" run_fm self-update --yes
assert_eq "0" "$CODE" "$OUT"
assert_eq "api: https://api.github.com/repos/askysh/benchbar repo: file:///repo.git" "$(installer_log | sed -n 3p)" "(kept under FL_TESTING=1)"
rm -f "$MOCK_STATE/installer.log"

# ---- a managed install (the CLI in BENCHBAR_HOME): CLI and app
reset_calls
# a copy of the CLI that the git mock treats as a checkout (never the repo itself)
MANAGED="$TMP_DIR/managed-cli"; mkdir -p "$MANAGED/.git"
cp -R "$ROOT/benchbar" "$ROOT/lib" "$ROOT/templates" "$ROOT/config" "$MANAGED/"
: >"$MANAGED/.git/mock-checkout"; printf 'ref: refs/heads/main\n' >"$MANAGED/.git/HEAD"
export BENCHBAR_HOME="$MANAGED"
FM_ROOT="$FM"; FM="$MANAGED/benchbar"
run_fm self-update --json; assert_eq "managed" "$(printf '%s' "$OUT" | jget - 'd["install"]')"
assert_eq "False" "$(printf '%s' "$OUT" | jget - 'd["app_only"]')"
run_fm self-update --yes; assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "it pulls the CLI in ${MANAGED}"
assert_eq "args: --yes --version v99.0.0" "$(installer_log | sed -n 1p)"
assert_eq "app_dir: " "$(installer_log | sed -n 2p)"
assert_calls_not_contain '^bench '
# the CLI is left at the release's tag, after the installer (which pins only the app on a Mac)
assert_calls_contain "^git -C ${MANAGED} fetch --quiet --tags$"
assert_calls_contain "^git -C ${MANAGED} checkout --quiet v99.0.0$"
assert_contains "$OUT" "CLI at ${MANAGED} is at v99.0.0"
assert_eq "deadbee" "$(cat "$MANAGED/.git/HEAD")" "(a detached checkout of the tag)"
printf 'ref: refs/heads/main\n' >"$MANAGED/.git/HEAD"
# an installer that fails: no checkout, its exit code
printf 'echo "stub installer failed"; exit 7\n' >"$MOCK_STATE/installer.sh"; sums_for_installer
reset_calls
run_fm self-update --yes; assert_eq "7" "$CODE" "$OUT"
assert_calls_not_contain 'checkout'
cat >"$MOCK_STATE/installer.sh" <<'SH'
printf 'args: %s\n' "$*" >>"$MOCK_STATE/installer.log"
printf 'app_dir: %s\n' "${BENCHBAR_APP_DIR:-}" >>"$MOCK_STATE/installer.log"
printf 'api: %s repo: %s\n' "${BENCHBAR_API:-}" "${BENCHBAR_REPO:-}" >>"$MOCK_STATE/installer.log"
echo "stub installer ran"
SH
sums_for_installer
rm -f "$MOCK_STATE/installer.log"

# ---- an older app with a current CLI is an update too; an app in a writable
# folder other than ~/Applications is updated where it is
release "$VER"
export FL_APP_DIRS="$TMP_DIR/Apps:$HOME/Applications"
app_at "$TMP_DIR/Apps" 0.1.0
run_fm self-update --json
assert_eq "True" "$(printf '%s' "$OUT" | jget - 'd["update_available"]')"
assert_eq "0.1.0" "$(printf '%s' "$OUT" | jget - 'd["app_version"]')"
assert_eq "$TMP_DIR/Apps" "$(printf '%s' "$OUT" | jget - 'd["app_dir"]')"
assert_contains "$(printf '%s' "$OUT" | jget - 'd["command"]')" "&& BENCHBAR_APP_DIR=${TMP_DIR}/Apps bash install.sh --yes"
run_fm self-update --yes; assert_eq "0" "$CODE" "$OUT"
assert_eq "app_dir: $TMP_DIR/Apps" "$(installer_log | sed -n 2p)"
rm -f "$MOCK_STATE/installer.log"
# the app in ~/Applications: the installer's default, no BENCHBAR_APP_DIR
rm -rf "$TMP_DIR/Apps"; app_at "$HOME/Applications" 0.1.0
run_fm self-update --json
assert_eq "None" "$(printf '%s' "$OUT" | jget - 'd["app_dir"]')"
unset BENCHBAR_HOME
FM="$FM_ROOT"

# ---- a CLI installed some other way (no .git, not BENCHBAR_HOME): app only
OTHER="$TMP_DIR/other-cli"; mkdir -p "$OTHER"
cp -R "$ROOT/benchbar" "$ROOT/lib" "$ROOT/templates" "$ROOT/config" "$OTHER/"
set +e; OUT="$("$OTHER/benchbar" self-update --json 2>&1)"; CODE=$?; set -e
assert_eq "0" "$CODE" "$OUT"
assert_eq "other" "$(printf '%s' "$OUT" | jget - 'd["install"]')"
assert_eq "True" "$(printf '%s' "$OUT" | jget - 'd["app_only"]')"
assert_contains "$OUT" "the way you installed it"

# ---- a CLI installed with Homebrew (a keg in the fake prefix, run by its
# opt path): brew upgrades it, the installer never runs, and the JSON keeps
# its fields with install "homebrew"
KEG="$MOCK_BREW_PREFIX/Cellar/benchbar/$VER"
mkdir -p "$KEG/libexec" "$KEG/bin"
cp -R "$ROOT/benchbar" "$ROOT/lib" "$ROOT/templates" "$ROOT/config" "$KEG/libexec/"
printf '#!/bin/bash\nexec "%s/opt/benchbar/libexec/benchbar" "$@"\n' "$MOCK_BREW_PREFIX" >"$KEG/bin/benchbar"
chmod +x "$KEG/bin/benchbar"
ln -sfn "../Cellar/benchbar/$VER" "$MOCK_BREW_PREFIX/opt/benchbar"
BREW_CLI="$MOCK_BREW_PREFIX/opt/benchbar/bin/benchbar"
run_brew_cli() { set +e; OUT="$("$BREW_CLI" "$@" 2>&1)"; CODE=$?; set -e; }
export FL_APP_DIRS="$TMP_DIR/Apps:$HOME/Applications"
rm -rf "$HOME/Applications/BenchBar.app"; app_at "$TMP_DIR/Apps" 0.1.0
release 99.0.0
rm -f "$MOCK_STATE/installer.log"
reset_calls
run_brew_cli self-update --json; assert_eq "0" "$CODE" "$OUT"
printf '%s' "$OUT" >"$TMP_DIR/su-brew.json"
assert_eq "homebrew" "$(jget "$TMP_DIR/su-brew.json" 'd["install"]')"
assert_eq "False" "$(jget "$TMP_DIR/su-brew.json" 'd["app_only"]')"
assert_eq "None" "$(jget "$TMP_DIR/su-brew.json" 'd["app_dir"]')"
assert_eq "True" "$(jget "$TMP_DIR/su-brew.json" 'd["update_available"]')"
assert_eq "brew upgrade askysh/tap/benchbar" "$(jget "$TMP_DIR/su-brew.json" 'd["command"]')"
assert_eq "$MOCK_BREW_PREFIX/opt/benchbar/libexec" "$(jget "$TMP_DIR/su-brew.json" 'd["cli_dir"]')"
assert_contains "$(jget "$TMP_DIR/su-brew.json" '" ".join(d["notes"])')" "the app at $TMP_DIR/Apps/BenchBar.app updates itself"
# the same keys as every other kind: a reader of 0.6.1 finds its fields
assert_eq "$(jget "$TMP_DIR/su.json" 'sorted(d)')" "$(jget "$TMP_DIR/su-brew.json" 'sorted(d)')"
assert_not_contains "$OUT" "/Cellar/"
# --dry-run and --check show the brew command and run nothing
run_brew_cli self-update --dry-run; assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "(installed with Homebrew)"
assert_contains "$OUT" "runs: brew upgrade askysh/tap/benchbar"
assert_contains "$OUT" "dry-run: nothing was run"
run_brew_cli self-update --check; assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "fix: benchbar self-update   (runs: brew upgrade askysh/tap/benchbar)"
assert_calls_not_contain '^brew upgrade'
# no terminal and no --yes: asks, the answer is no
run_brew_cli self-update </dev/null; assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "Upgrade benchbar to 99.0.0 with Homebrew now?"
assert_calls_not_contain '^brew upgrade'
# --yes hands over to brew: no installer, no curl but the release check
run_brew_cli self-update --yes; assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "==> Upgrading askysh/tap/benchbar"
assert_calls_contain '^brew upgrade askysh/tap/benchbar$'
assert_calls_not_contain 'install\.sh'
assert_eq "" "$(installer_log)" "(the installer never runs under Homebrew)"
# with Homebrew's cask the note names brew's cask command
mkdir -p "$MOCK_BREW_PREFIX/Caskroom/benchbar-app/0.1.0"
run_brew_cli self-update --json; assert_eq "0" "$CODE" "$OUT"
assert_contains "$(printf '%s' "$OUT" | jget - '" ".join(d["notes"])')" "brew upgrade askysh/tap/benchbar-app"
assert_eq "brew upgrade askysh/tap/benchbar" "$(printf '%s' "$OUT" | jget - 'd["command"]')"
# a current CLI is up to date, even with an older app: the app is not
# this command's, so nothing runs and the note says how the app updates
release "$VER"
reset_calls
run_brew_cli self-update --yes; assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "the benchbar CLI is up to date (${VER})"
assert_contains "$OUT" "BenchBar app 0.1.0 is older than ${VER}"
assert_contains "$OUT" "brew upgrade askysh/tap/benchbar-app"
assert_calls_not_contain '^brew upgrade'
run_brew_cli self-update --json
assert_eq "False" "$(printf '%s' "$OUT" | jget - 'd["update_available"]')"
rm -rf "$MOCK_BREW_PREFIX/Caskroom" "$TMP_DIR/Apps"
export FL_APP_DIRS="$HOME/Applications"
release 99.0.0

# ---- --check takes no run lock and opens no run log (the MCP read tool polls it); the update itself still does
mkdir -p "$FL_STATE_DIR/lock"; printf '%s\n' "$$" >"$FL_STATE_DIR/lock/pid"
LOGS_BEFORE="$(find "$FL_STATE_DIR/logs" -type f 2>/dev/null | wc -l)"
run_fm self-update --check --json; assert_eq "0" "$CODE" "$OUT"
assert_not_contains "$OUT" "Another benchbar run is active"
assert_eq "True" "$(printf '%s' "$OUT" | jget - 'd["update_available"]')"
run_fm self-update --check; assert_eq "0" "$CODE" "$OUT"
assert_not_contains "$OUT" "Another benchbar run is active"
assert_eq "$LOGS_BEFORE" "$(find "$FL_STATE_DIR/logs" -type f 2>/dev/null | wc -l)" "(--check must leave no run log)"
reset_calls
run_fm self-update --yes; assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "Another benchbar run is active"
assert_eq "" "$(installer_log)" "(a refused self-update runs no installer)"
rm -rf "$FL_STATE_DIR/lock"

# ---- offline: exit 1 with the command to run later
rm -f "$MOCK_STATE/release.json"
run_fm self-update --check; assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" "could not ask GitHub"
assert_contains "$OUT" "fix: try again later"
assert_not_contains "$OUT" "curl -fsSL https://raw.githubusercontent.com/askysh/benchbar/main/install.sh"
assert_not_contains "$OUT" "Last command failed"
run_fm self-update --json; assert_eq "1" "$CODE" "$OUT"
assert_eq "None" "$(printf '%s' "$OUT" | jget - 'd["latest"]')"
assert_eq "None" "$(printf '%s' "$OUT" | jget - 'd["update_available"]')"
assert_contains "$(printf '%s' "$OUT" | jget - 'd["error"]')" "could not ask GitHub"
assert_eq "" "$(installer_log)"

printf 'test-self-update: ok\n'
