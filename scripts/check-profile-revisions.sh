#!/bin/bash
#
# check-profile-revisions.sh: does every change of the built in profiles raise the revision?
#
#   scripts/check-profile-revisions.sh [--require] [REF]
#
# "benchbar profile refresh" takes a published table only when its revision (the largest of the last
# column) is larger than the one of the table in use. So a row of config/release-profiles.tsv that
# changed needs the revision after the largest one of the table it is compared with, or nobody gets
# the change. REF is that table's commit: the last release under HEAD (vX.Y.Z, no candidate) by
# default. The release alone is not enough: a second fix on main before the next release may not take
# the number of the first, which users have stored by then. So a pull request is also compared with the
# branch it goes to (origin/main). CI does both in the plan job ("changes" in ci.yml), which has the
# history and the tags, with --require: having nothing to compare with is a failure there. The test legs
# have a clone without tags.
#
# Exit: 0 fine, or nothing to compare with (a clone without tags); 1 a row needs a larger revision;
# 2 REF cannot be read, or --require and no release tag.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FILE=config/release-profiles.tsv
cd "$ROOT"

require=0
if [[ "${1:-}" == "--require" ]]; then require=1; shift; fi
ref="${1:-}"
if [[ -z "$ref" ]]; then
  ref="$(git tag --merged HEAD --list 'v[0-9]*' --sort=-v:refname 2>/dev/null | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | awk 'NR == 1' || true)"
  if [[ -z "$ref" && "$require" == 1 ]]; then
    printf 'check-profile-revisions: no release tag under HEAD in this clone, so there is nothing to compare with (a checkout with fetch-depth: 0 has the tags)\n' >&2
    exit 2
  fi
  if [[ -z "$ref" ]]; then printf 'check-profile-revisions: skipped, no release tag in this clone\n'; exit 0; fi
fi
old="$(git show "${ref}:${FILE}" 2>/dev/null)" || { printf 'check-profile-revisions: cannot read %s at %s\n' "$FILE" "$ref" >&2; exit 2; }

# the columns by name: a release before the revision column has revision 0 everywhere, and its rows are
# compared by the columns both tables have
printf '%s\n' "$old" | awk -F '\t' -v ref="$ref" '
  FNR == 1 { t++; for (i = 1; i <= NF; i++) { name[t, i] = $i; col[t, $i] = i }; next }
  { r = ((t, "revision") in col) ? $(col[t, "revision"]) + 0 : 0 }
  t == 1 { if (r > max) max = r; had[$1] = r; for (i = 1; i <= NF; i++) was[$1, name[1, i]] = $i; next }
  {
    changed = !($1 in had)
    for (i = 1; i <= NF; i++) { c = name[2, i]; if (c != "revision" && ((1, c) in col) && (was[$1, c] "") != ($i "")) changed = 1 }
    if (changed && r <= max) { printf "%s: it changed since %s and has revision %d; the largest one there is %d, so give it %d\n", $1, ref, r, max, max + 1; bad = 1 }
    else if (!changed && r < had[$1]) { printf "%s: its revision went down, from %d at %s to %d\n", $1, had[$1], ref, r; bad = 1 }
  }
  END { exit bad }
' - "$FILE" >&2 || exit 1
printf 'check-profile-revisions: ok (against %s)\n' "$ref"
