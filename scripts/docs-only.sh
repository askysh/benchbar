#!/bin/bash
#
# docs-only.sh: does a range of commits change only documentation?
#
#   scripts/docs-only.sh FROM TO     the files changed between two commits
#   scripts/docs-only.sh --commit C  the files C changed (against its first parent)
#   scripts/docs-only.sh --or-profile-data ...   first: the table of built in profiles passes too
#
# "Only documentation" is the rule CI uses to skip the tests on a push
# (docs_paths in scripts/ci-plan.sh): docs/, site/, any *.md and LICENSE.
# tests/test-release-workflows.sh keeps the two patterns equal. auto-tag.yml
# asks it whether a push to main that keeps its version is a docs fix, and
# scripts/release-ci-gate.sh walks back over such commits to the one that
# ran the tests.
#
# --or-profile-data answers another question: may this change be on main between
# two releases? Docs may, and so may config/release-profiles.tsv, which "benchbar
# profile refresh" reads from main (maintainers/releasing.md, "Fixing a profile
# without a release"). auto-tag.yml and release-promote.sh ask with it. The gate
# never does: CI runs the tests for a change of the table, so such a commit needs
# a green result of its own.
#
# Prints the files that do not pass, one per line.
# Exit: 0 only documentation (or nothing changed), 1 something else changed,
# 2 a commit could not be read.

set -euo pipefail

DOCS_RE='^(docs/.*|site/.*|.*\.md|LICENSE)$'
DATA_FILE='config/release-profiles.tsv'
data_ok=0
if [[ "${1:-}" == "--or-profile-data" ]]; then data_ok=1; shift; fi

if [[ "${1:-}" == "--commit" ]]; then
  c="${2:-}"
  if [[ -z "$c" ]] || ! git rev-parse -q --verify "${c}^{commit}" >/dev/null 2>&1; then
    printf 'docs-only: no commit %s\n' "$c" >&2; exit 2
  fi
  if git rev-parse -q --verify "${c}^1^{commit}" >/dev/null 2>&1; then
    from="${c}^1"
  else
    from="$(git hash-object -t tree /dev/null)"   # a root commit: against the empty tree
  fi
  to="$c"
else
  from="${1:-}" to="${2:-}"
  [[ -n "$from" && -n "$to" ]] || { printf 'usage: docs-only.sh [--or-profile-data] FROM TO | --commit C\n' >&2; exit 2; }
fi

# --no-renames: a file moved to a docs name is also a file that went away
files="$(git diff --no-renames --name-only "$from" "$to")" || { printf 'docs-only: cannot compare %s and %s\n' "$from" "$to" >&2; exit 2; }
rc=0
while IFS= read -r f; do
  [[ -n "$f" ]] || continue
  [[ "$data_ok" != 1 || "$f" != "$DATA_FILE" ]] || continue
  [[ "$f" =~ $DOCS_RE ]] || { printf '%s\n' "$f"; rc=1; }
done <<<"$files"
exit "$rc"
