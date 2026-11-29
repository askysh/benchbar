#!/bin/bash
# shellcheck disable=SC2016  # the backticks are Markdown, not commands
#
# release-notes.sh: the GitHub release notes for one version, on stdout.
#
#   scripts/release-notes.sh 0.6.0            ad hoc signed build
#   scripts/release-notes.sh 0.6.0 --signed   Developer ID and notarized
#   scripts/release-notes.sh 0.9.0-rc.1 --signed   a release candidate
#
# An "Update" section first (the command people on an older version copy,
# and the app's Update Now), then the version's CHANGELOG.md section, then
# how to install and the checksums. CHANGELOG defaults to CHANGELOG.md in
# the repository; the release workflow runs this.
#
# A release candidate (X.Y.Z-rc.N) is a pre-release that no updater offers,
# so it gets no Update section and no Homebrew line: it says what it is and
# gives the command that names its version. Its changes are the section of
# its own version when CHANGELOG.md has one, else "## Unreleased" with the
# fragments in changelog.d folded in (scripts/changelog-fold.sh --print).
#
# GitHub refuses a release body over 125000 characters (HTTP 422), and the
# draft step of the release then fails after the build. Notes longer than
# RELEASE_NOTES_MAX bytes (120000; a byte count is never below the character
# count) keep the start of the changes up to a whole entry and link to the
# full list at the tag. The 5000 left below GitHub's limit are for the
# Windows block that release-windows.yml adds to the same draft (about 1300).

set -euo pipefail

VERSION="${1:-}"
SIGNED=0
[[ "${2:-}" == "--signed" ]] && SIGNED=1
[[ -n "$VERSION" ]] || { printf 'Usage: scripts/release-notes.sh VERSION [--signed]\n' >&2; exit 1; }
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CHANGELOG="${CHANGELOG:-$ROOT/CHANGELOG.md}"
INSTALLER="https://raw.githubusercontent.com/askysh/benchbar/main/install.sh"
MAX="${RELEASE_NOTES_MAX:-120000}"
TREE="https://github.com/askysh/benchbar"

"$ROOT/scripts/check-version.sh" --valid "$VERSION" || exit 1
RC=0
[[ "$VERSION" == *-rc.* ]] && RC=1

FOLDED=0
section="$(awk -v v="$VERSION" '/^## /{p = ($2 == v)} p' "$CHANGELOG" | tail -n +2)"
if [[ -z "$section" && "$RC" == "1" ]]; then
  section="$(CHANGELOG="$CHANGELOG" bash "$ROOT/scripts/changelog-fold.sh" --print | tail -n +2)"
  FOLDED=1
fi
[[ -n "$section" ]] || { printf 'CHANGELOG has no "## %s " section\n' "$VERSION" >&2; exit 1; }

# the text before the changes, up to and with their heading
header() {
  if [[ "$RC" == "1" ]]; then
    printf '## Release candidate\n\n'
    printf 'This is a **pre-release** of BenchBar %s, for testing before the release. It is not offered as an update: Sparkle, the app'"'"'s update banner, `benchbar self-update`, the one line installers and Homebrew all stay on the last release. To try it, name the version:\n\n' "${VERSION%%-*}"
    printf '```bash\ncurl --proto '"'"'=https'"'"' --tlsv1.2 -fsSL https://raw.githubusercontent.com/askysh/benchbar/v%s/install.sh | bash -s -- --version v%s\n```\n\n' "$VERSION" "$VERSION"
    printf 'On a Mac this line installs the app and the command line tool at this tag (add `--no-app` for the tool alone). Homebrew and `benchbar self-update` cannot install a candidate: they only see releases. If BenchBar on your Mac came from Homebrew, the line stops and says how to try the candidate and how to go back: remove Homebrew'"'"'s copies first, and your benches and settings stay. On Windows, the notes below give the PowerShell line. To go back, run the normal installer without a version, or, if you came from Homebrew, the way back the line gave.\n\n'
    printf '## Changes so far\n'
    return
  fi
  printf '## Update\n\n'
  printf 'Already using BenchBar? In the app, click **Update Now** in the update banner or the menu bar menu (BenchBar 0.6 and later check once a day). On 0.5.x, run this in Terminal:\n\n'
  printf '```bash\ncurl --proto '"'"'=https'"'"' --tlsv1.2 -fsSL %s | bash -s -- --yes\n```\n\n' "$INSTALLER"
  printf 'It updates the benchbar CLI in `~/.local/share/benchbar` and the app in `~/Applications`, quits a running BenchBar first and never touches a bench. From 0.6 on, `benchbar self-update` runs the same. If your benchbar is a git checkout of your own, `git pull` there and add `--app-only`.\n\n'
  printf 'Installed with Homebrew? Run `brew upgrade --cask askysh/tap/benchbar-app` (a plain `brew upgrade` skips a cask that updates itself), or click **Update Now** in the app. From 0.7.1 the app carries its command line tool and Homebrew'"'"'s benchbar hands off to it, so updating the app updates both; `brew upgrade askysh/tap/benchbar` alone changes only the formula, and the app'"'"'s command line tool is the one that runs. The tap gets the release once its pull request is merged, a few minutes after the release is published.\n\n'
  printf 'What this release means for you, and what to do after the update: [What'"'"'s new](https://benchbar.akashmishra.com/whats-new/).\n\n'
  printf '## Changes\n'
}

# the text after the changes: how to install and the checksums
footer() {
  printf '\n---\n\n'
  if [[ "$RC" == "1" ]]; then
    if [[ "$SIGNED" == "1" ]]; then
      printf 'Signed with a Developer ID and notarized by Apple. Download the DMG or zip below, or use the line above.\n\n'
    else
      printf 'This build is **not signed with an Apple Developer ID** (ad hoc signature): use the line above, which downloads with curl and opens without the Gatekeeper prompt.\n\n'
    fi
    printf 'Checksums are in `SHA256SUMS`.\n'
    return
  fi
  if [[ "$SIGNED" == "1" ]]; then
    printf 'Signed with a Developer ID and notarized by Apple. Install with Homebrew:\n\n'
    printf '```bash\nbrew install askysh/tap/benchbar askysh/tap/benchbar-app\n```\n\n'
    printf 'or with the DMG, or with the one line installer:\n\n'
  else
    printf 'This build is **not signed with an Apple Developer ID** (ad hoc signature). macOS shows "Apple could not verify" on first open of the DMG: use System Settings > Privacy & Security > Open Anyway, or install with the one liner, which downloads with curl and opens without that prompt:\n\n'
  fi
  printf '```bash\ncurl --proto '"'"'=https'"'"' --tlsv1.2 -fsSL %s | bash\n```\n\n' "$INSTALLER"
  printf 'Checksums are in `SHA256SUMS`.\n'
}

# the sentence after a list that was cut, with the links to the whole list
cut_note() {
  printf '_The list stops here: GitHub shows at most 125,000 characters of release notes. Every change is in [CHANGELOG.md](%s/blob/v%s/CHANGELOG.md)' "$TREE" "$VERSION"
  if [[ "$FOLDED" == "1" ]]; then
    printf ' and the fragments in [changelog.d](%s/tree/v%s/changelog.d)' "$TREE" "$VERSION"
  fi
  printf ' at this tag._\n'
}

# cut_section BYTES: the section from stdin, cut before the first entry that
# does not fit in BYTES. A cut is only made where an entry starts (a line
# that opens a list item or a heading, outside a code fence), so no entry is
# shown in part; headings and blank lines left at the end are dropped.
cut_section() {
  LC_ALL=C awk -v max="$1" '
    { line[NR] = $0
      if (!fence && ($0 ~ /^- / || $0 ~ /^#+ /) && size <= max) last = NR - 1
      if ($0 ~ /^```/) fence = !fence
      size += length($0) + 1 }
    END {
      if (size <= max) last = NR
      while (last > 0 && (line[last] ~ /^[[:space:]]*$/ || line[last] ~ /^#/)) last--
      for (i = 1; i <= last; i++) print line[i]
    }'
}

bytes() { printf '%s' "$1" | LC_ALL=C wc -c | tr -d ' '; }

# command substitution drops trailing newlines; the x keeps them
head_text="$(header; printf x)"; head_text="${head_text%x}"
foot_text="$(footer; printf x)"; foot_text="${foot_text%x}"
body="${section}"$'\n'
if (( $(bytes "$head_text") + $(bytes "$body") + $(bytes "$foot_text") > MAX )); then
  note="$(cut_note)"
  budget=$(( MAX - $(bytes "$head_text") - $(bytes "$foot_text") - $(bytes "$note") - 4 ))
  body="$(printf '%s\n' "$section" | cut_section "$budget")"$'\n\n'"${note}"$'\n'
fi
printf '%s%s%s' "$head_text" "$body" "$foot_text"
