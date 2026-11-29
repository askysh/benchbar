#!/usr/bin/env bash
# scripts/release-notes.sh: the Update section with the command comes
# first, then the version's CHANGELOG section, then install and checksums;
# signed and ad hoc wording; a version without a section fails.
# shellcheck source=tests/lib/harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"

NOTES="$ROOT/scripts/release-notes.sh"
cat >"$TMP_DIR/CHANGELOG.md" <<'MD'
# Changelog

## Unreleased

- not yet

## 9.1.0 - 2026-10-01

The summary line.

### Added

- a thing

## 9.0.0 - 2026-09-01

- older
MD
notes() { set +e; OUT="$(CHANGELOG="$TMP_DIR/CHANGELOG.md" bash "$NOTES" "$@" 2>&1)"; CODE=$?; set -e; }

notes 9.1.0
assert_eq "0" "$CODE" "$OUT"
assert_eq "## Update" "${OUT%%$'\n'*}" "(the Update section comes first)"
assert_contains "$OUT" "curl --proto '=https' --tlsv1.2 -fsSL https://raw.githubusercontent.com/askysh/benchbar/main/install.sh | bash -s -- --yes"
assert_contains "$OUT" "**Update Now**"
assert_contains "$OUT" "benchbar self-update"
# the cask updates itself, so plain "brew upgrade" skips it: the notes name the cask
assert_contains "$OUT" 'brew upgrade --cask askysh/tap/benchbar-app'
# shellcheck disable=SC2016 # the backticks are Markdown, not a command
assert_contains "$OUT" 'a plain `brew upgrade` skips a cask that updates itself'
assert_contains "$OUT" "--app-only"
assert_contains "$OUT" "The summary line."
assert_contains "$OUT" "- a thing"
assert_contains "$OUT" "https://benchbar.akashmishra.com/whats-new/"
assert_not_contains "$OUT" "older"
assert_not_contains "$OUT" "not yet"
assert_not_contains "$OUT" "## 9.1.0"
assert_contains "$OUT" "not signed with an Apple Developer ID"
assert_contains "$OUT" "Checksums are in \`SHA256SUMS\`."
# the Update command comes before the changes
upd="$(grep -m1 -n -- '--yes$' <<<"$OUT" | cut -d: -f1)"
chg="$(printf '%s\n' "$OUT" | grep -n 'The summary line' | cut -d: -f1)"
[[ "$upd" -lt "$chg" ]] || fail "the update command must come before the changes"

notes 9.1.0 --signed
assert_contains "$OUT" "Signed with a Developer ID and notarized"
assert_not_contains "$OUT" "not signed"

notes 1.2.3
assert_eq "1" "$CODE"; assert_contains "$OUT" 'no "## 1.2.3 " section'

# a release candidate: no Update section, no Homebrew line, the pinned install
# line, and its changes from "## Unreleased" plus the fragments
mkdir -p "$TMP_DIR/frags"
printf '### Docs\n\n- A waiting fragment.\n' >"$TMP_DIR/frags/7-waiting.md"
export CHANGELOG_DIR="$TMP_DIR/frags"
notes 9.2.0-rc.1 --signed
assert_eq "0" "$CODE" "$OUT"
assert_eq "## Release candidate" "${OUT%%$'\n'*}"
assert_contains "$OUT" "pre-release** of BenchBar 9.2.0"
assert_contains "$OUT" "askysh/benchbar/v9.2.0-rc.1/install.sh | bash -s -- --version v9.2.0-rc.1"
assert_contains "$OUT" "- not yet"
assert_contains "$OUT" "Homebrew and \`benchbar self-update\` cannot install a candidate"
assert_contains "$OUT" "(add \`--no-app\` for the tool alone)"
assert_contains "$OUT" "If the BenchBar app on your Mac came from Homebrew, the line stops and says how to try the candidate and how to go back"
assert_contains "$OUT" "A waiting fragment."
assert_contains "$OUT" "Signed with a Developer ID and notarized"
assert_not_contains "$OUT" "## Update"
assert_not_contains "$OUT" "brew install"
assert_not_contains "$OUT" "self-update --yes"
# its own section wins when CHANGELOG.md has one
printf '\n## 9.3.0-rc.2 - 2026-11-01\n\n- own section\n' >>"$TMP_DIR/CHANGELOG.md"
notes 9.3.0-rc.2
assert_contains "$OUT" "- own section"; assert_not_contains "$OUT" "A waiting fragment."
assert_contains "$OUT" "not signed with an Apple Developer ID"
unset CHANGELOG_DIR

# GitHub refuses a release body over 125000 characters (HTTP 422), so notes
# that would be longer stop at a whole entry and link to the full list. The
# limit is in bytes, which are never fewer than characters.
big="$TMP_DIR/big"
mkdir -p "$big"
# shellcheck disable=SC2016 # the backticks are Markdown, not a command
{
  printf '# Changelog\n\n## Unreleased\n\n### Command line\n\n'
  for i in $(seq 1 900); do
    printf -- '- Entry %04d: a change that takes a long line to say, with `code` and a [link](https://example.com/%d), so that one line is about two hundred bytes long and many add up.\n' "$i" "$i"
  done
  printf '\n### Docs\n\n```bash\n- not a cut point inside a fence\n```\n\n- The last entry.\n'
} >"$big/CHANGELOG.md"
cp "$big/CHANGELOG.md" "$big/CHANGELOG-final.md"
sed -i.bak 's/^## Unreleased$/## 9.4.0 - 2026-12-01/' "$big/CHANGELOG-final.md"
mkdir -p "$big/frags"
long() { set +e; OUT="$(CHANGELOG="$1" CHANGELOG_DIR="$big/frags" bash "$NOTES" "${@:2}" 2>&1)"; CODE=$?; set -e; }
for case in "rc|$big/CHANGELOG.md|9.4.0-rc.1|--signed" "final|$big/CHANGELOG-final.md|9.4.0|--signed"; do
  IFS='|' read -r kind file ver flag <<<"$case"
  long "$file" "$ver" "$flag"
  assert_eq "0" "$CODE" "($kind: $(tail -n 3 <<<"$OUT"))"
  bytes="$(LC_ALL=C; printf '%s' "$OUT" | wc -c | tr -d ' ')"
  [[ "$bytes" -le 120000 ]] || fail "$kind: the notes are $bytes bytes, over the 120000 that keep them under GitHub's limit"
  assert_contains "$OUT" "- Entry 0001:"
  assert_not_contains "$OUT" "The last entry."
  assert_contains "$OUT" "GitHub shows at most 125,000 characters of release notes"
  assert_contains "$OUT" "https://github.com/askysh/benchbar/blob/v${ver}/CHANGELOG.md"
  # the cut is at the start of an entry: the last entry shown is whole
  last="$(grep -- '^- Entry ' <<<"$OUT" | tail -n 1)"
  assert_contains "$last" "many add up." "(the last entry kept is whole)"
  # and the footer is still there
  assert_contains "$OUT" "Checksums are in \`SHA256SUMS\`."
done
long "$big/CHANGELOG.md" 9.4.0-rc.1
assert_contains "$OUT" "https://github.com/askysh/benchbar/tree/v9.4.0-rc.1/changelog.d" "(a candidate's list is also in its fragments)"
# a final release has no fragments to link
long "$big/CHANGELOG-final.md" 9.4.0 --signed
assert_not_contains "$OUT" "changelog.d" "(a final release links only CHANGELOG.md)"
# notes that fit are not cut
notes 9.1.0
assert_not_contains "$OUT" "GitHub shows at most"

# where the cut falls, with small caps: never inside an entry that goes on
# over more lines, never inside a code fence, and never after a heading that
# has none of its entries
small="$TMP_DIR/small"
mkdir -p "$small/frags"
# shellcheck disable=SC2016 # the backticks are Markdown, not a command
{
  printf '# Changelog\n\n## 9.5.0 - 2026-12-02\n\n### Command line\n\n'
  printf -- '- First entry.\n'
  printf -- '- Second entry, which goes on\n  over a second line and\n  a third.\n'
  printf '\n```text\n- inside a fence\n```\n\n'
  printf '### Docs\n\n- Docs entry.\n\n### Backups\n\n'
  for i in $(seq 1 15); do printf -- '- Filler entry %02d, with enough words to take up some room.\n' "$i"; done
} >"$small/CHANGELOG.md"
# the whole output, with its last newline, which $(...) would drop: the cap counts it
sized() {
  OUT="$(RELEASE_NOTES_MAX="$1" CHANGELOG="$small/CHANGELOG.md" CHANGELOG_DIR="$small/frags" bash "$NOTES" 9.5.0 2>&1; printf 'x%d' "$?")"
  CODE="${OUT##*x}"; OUT="${OUT%x*}"
}
nbytes() { (LC_ALL=C; printf '%s' "$1" | wc -c | tr -d ' '); }
sized 10000000
assert_eq "0" "$CODE" "$OUT"
full="$(nbytes "$OUT")"
# exactly at the cap: nothing is cut; one byte under: cut
sized "$full"
assert_not_contains "$OUT" "GitHub shows at most" "(notes of exactly the cap are not cut)"
assert_contains "$OUT" "- Filler entry 15"
sized "$((full - 1))"
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "GitHub shows at most"
assert_not_contains "$OUT" "- Filler entry 15"
# the shortest cut notes: an empty list, the note and the rest
sized 1
floor="$(nbytes "$OUT")"
assert_not_contains "$OUT" "First entry" "(a cap below every entry leaves the list empty)"
seen_fence=0 seen_second=0
for cap in $(seq "$((full - 1))" -3 "$floor"); do
  sized "$cap"
  bytes="$(nbytes "$OUT")"
  [[ "$bytes" -le "$cap" ]] || fail "cap $cap: the notes are $bytes bytes"
  # an entry is whole or not there
  if [[ "$OUT" == *"Second entry"* ]]; then
    seen_second=1
    assert_contains "$OUT" "  a third." "(cap $cap: an entry is whole or not there)"
  fi
  # a fence is never left open, and never cut inside
  fences="$(grep -c '^```' <<<"$OUT" || true)"
  [[ $((fences % 2)) == 0 ]] || fail "cap $cap: a code fence is left open"
  if [[ "$OUT" == *"- inside a fence"* ]]; then seen_fence=1; fi
  # the list never ends on a heading
  # a here-string, not a pipe: awk stops early, and a writer into a pipe would get SIGPIPE
  before="$(awk '/^_The list stops here/ { print p2; exit } { p2 = p1; p1 = $0 }' <<<"$OUT")"
  [[ "$before" != "#"* ]] || fail "cap $cap: the list ends on the heading '$before'"
done
# the sweep reached both the entry over three lines and the fence
assert_eq "1 1" "$seen_second $seen_fence" "(the caps cut around the second entry and the fence)"
# only the strict form is a version
notes "1.2.3 --draft"; assert_eq "1" "$CODE"; assert_contains "$OUT" "is not a version"
notes 9.1.0-beta.1; assert_eq "1" "$CODE"
notes
assert_eq "1" "$CODE"; assert_contains "$OUT" "Usage:"

printf 'test-release-notes: ok\n'
