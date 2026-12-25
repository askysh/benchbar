#!/usr/bin/env bash
#
# profile-data.sh: "benchbar profile refresh", newer data of the built in
# profiles without a new BenchBar.
#
#   benchbar profile refresh [--plan] [--expect DIGEST] [--yes] [--json]
#
# config/release-profiles.tsv names the Python, Node and MariaDB of each built
# in profile. Homebrew disables a formula, or a Node reaches its end, between
# two releases, so the table of the main branch can be fetched on its own. It
# is a table of values and never code. It is taken only when its revision is
# larger than that of the table in use (fl_profile_data_revision_v), so a
# checkout ahead of main is never moved back. fl_profile_data_problem
# (version-policy.sh) checks every cell before it is stored and again each time
# it is read, and a table that fails is not used. It is stored for this version
# only, in the state folder.
#
# Three callers fetch, and nothing else does: this command, install before its
# plan (fl_profile_data_auto, 5 seconds in total; a failure there is one line
# and the run goes on with the table it has), and doctor --fetch, which only
# says what is there (fl_profile_data_report): it holds no run lock, and the
# table must not change under an install between its phases.

FL_PROFILE_DATA_URL="https://raw.githubusercontent.com/askysh/benchbar/main/config/release-profiles.tsv"
FL_PROFILE_DATA_AUTO_SECS=5
FL_PROFILE_DATA_SECS=15

PD_STATUS=""     # current, available, updated, offline, invalid
PD_ERROR=""
PD_CHANGES=""    # PROFILE\037KEY\037FROM\037TO per line
PD_NEW=""        # the downloaded table, a temp file
PD_SUM=""        # its sha256, once it passed
PD_WARN=""       # why a published table that differs is not used, when a person has to sort it out
PD_NOTE=""       # the published table is older
PD_PREVIEW=""    # the download a dry run plans with, this process's own file

fl_profile_data_drop() { [[ -z "$PD_NEW" ]] || rm -f "$PD_NEW"; PD_NEW=""; }

# fl_profile_data_changes OLD NEW: what differs, by profile and key. The formula and the
# program of a tool say the same version, so each tool is one key.
fl_profile_data_changes() {
  awk -F '\t' '
    BEGIN {
      nk = split("label=label frappe_branch=frappe_branch erpnext_branch=erpnext_branch python=python_bin node=node_major mariadb=mariadb_major_minor status=status support_end=support_end default=default mariadb_min=mariadb_min mariadb_max=mariadb_max bench_min=bench_min", k, " ")
    }
    FNR == 1 { f++; for (i = 1; i <= NF; i++) h[i] = $i; next }
    { if (!($1 in seen)) { seen[$1] = 1; name[++n] = $1 }; for (i = 2; i <= NF; i++) val[f, $1, h[i]] = $i }
    END {
      for (p = 1; p <= n; p++) for (i = 1; i <= nk; i++) {
        split(k[i], q, "="); a = val[1, name[p], q[2]]; b = val[2, name[p], q[2]]
        if (q[1] == "python") { sub(/^python/, "", a); sub(/^python/, "", b) }
        # as text: 10.1 and 10.10 are two versions
        if ((a "") != (b "")) printf "%s\037%s\037%s\037%s\n", name[p], q[1], a, b
      }
    }' "$1" "$2"
}

# fl_profile_data_check SECS: downloads the table (SECS at most) into PD_NEW and compares it with
# the one in use. Sets PD_STATUS to current, available, offline or invalid. Stores nothing.
fl_profile_data_check() {
  local secs="$1" code=0 connect=5 cur why theirs ours conflict=""
  PD_STATUS=""; PD_ERROR=""; PD_CHANGES=""; PD_SUM=""; PD_WARN=""; PD_NOTE=""
  fl_profile_data_drop
  if fl_profile_offline_mode; then PD_STATUS=offline; PD_ERROR="offline mode"; return 0; fi
  [[ "$secs" -gt 5 ]] || connect=3
  PD_NEW="$(mktemp "${TMPDIR:-/tmp}/benchbar-profile-data.XXXXXX")"
  curl -fsS --proto '=https' --tlsv1.2 --connect-timeout "$connect" --max-time "$secs" --max-filesize "$FL_PROFILE_DATA_MAX_BYTES" \
    -o "$PD_NEW" "$FL_PROFILE_DATA_URL" 2>/dev/null || code=$?
  case "$code" in
    0) ;;
    63) PD_STATUS=invalid; PD_ERROR="it is larger than 64 KB"; fl_profile_data_drop; return 0 ;;
    *) PD_STATUS=offline; PD_ERROR="could not download ${FL_PROFILE_DATA_URL} (curl exit ${code})"; fl_profile_data_drop; return 0 ;;
  esac
  why="$(fl_profile_data_problem "$PD_NEW" "$(fl_config_bundled release-profiles.tsv)")"
  if [[ -n "$why" ]]; then PD_STATUS=invalid; PD_ERROR="$why"; fl_profile_data_drop; return 0; fi
  PD_SUM="$(fl_profile_file_digest "$PD_NEW")"
  cur="$(fl_config_file release-profiles.tsv)"
  cmp -s "$cur" "$PD_NEW" || PD_CHANGES="$(fl_profile_data_changes "$cur" "$PD_NEW")"
  # only a larger revision is newer: this checkout, or what is stored, may be ahead of main
  fl_profile_data_revision_v theirs "$PD_NEW"; fl_profile_data_revision_v ours "$cur"
  if [[ -n "$PD_CHANGES" && "$theirs" -le "$ours" ]]; then
    if [[ "$theirs" == "$ours" ]]; then
      PD_WARN="the published table differs from the one in use and has the same revision (${ours}), so it is not used: $(fl_profile_data_changes_text)"
    else PD_NOTE="the published table is older (revision ${theirs}) than the one in use (revision ${ours})"; fi
    PD_CHANGES=""
  elif [[ -n "$PD_CHANGES" ]]; then
    # newer as a whole; all of it is taken or nothing, so one row that would go back stops it
    fl_profile_data_conflict_v conflict "$cur" "$PD_NEW"
    [[ -z "$conflict" ]] || { PD_WARN="the published table is not used: ${conflict}"; PD_CHANGES=""; }
  fi
  if [[ -n "$PD_CHANGES" ]]; then PD_STATUS=available; else PD_STATUS=current; fl_profile_data_drop; fi
  return 0
}

# fl_profile_data_bad_aside: a stored copy that did not pass goes to NAME.bad beside it (the last one is
# kept), so that it is not read and warned about for ever. Only a run that holds the run lock calls it.
fl_profile_data_bad_aside() {
  local target
  [[ -n "$FL_PROFILE_DATA_BAD" ]] || return 0
  fl_profile_data_path_v target
  [[ -n "$target" ]] && [[ -e "$target" || -L "$target" ]] || return 0
  # mv would put the file into a folder of that name
  if [[ -d "${target}.bad" && ! -L "${target}.bad" ]]; then return 0; fi
  mv -f "$target" "${target}.bad" 2>/dev/null || { fl_warn "the stored profile data is not used (${FL_PROFILE_DATA_BAD}) and could not be moved aside: ${target}"; return 0; }
  fl_info "the stored profile data was not used (${FL_PROFILE_DATA_BAD}); moved aside to ${target}.bad"
  fl_changed state "$target" "moved aside"
  fl_profile_data_prime
}

# fl_profile_data_store: PD_NEW becomes this version's stored copy (0600, a rename of a file beside
# it) and the table this process reads from here on. 1 with PD_ERROR when it cannot be written.
fl_profile_data_store() {
  local target dir tmp
  fl_profile_data_path_v target
  [[ -n "$target" ]] || { PD_ERROR="there is no state folder to store it in"; return 1; }
  dir="${target%/*}"; tmp="${target}.new.$$"
  fl_profile_data_bad_aside
  if ! ( umask 077; mkdir -p "$dir" && cp "$PD_NEW" "$tmp" && chmod 600 "$tmp" && mv -f "$tmp" "$target" ) 2>/dev/null; then
    rm -f "$tmp" 2>/dev/null || true
    PD_ERROR="could not write ${target}"
    return 1
  fi
  fl_profile_data_drop
  fl_profile_data_prime
  PD_STATUS=updated
  fl_changed state "$target" "written"
  fl_log "profile data: stored ${target}"
}

# fl_profile_data_changes_text: "v15-lts node 22 to 24, v16-lts ..." on one line
fl_profile_data_changes_text() {
  local p k a b out=""
  while IFS=$'\037' read -r p k a b; do
    [[ -z "$p" ]] || out="${out}${out:+, }${p} ${k} ${a:-(none)} to ${b:-(none)}"
  done <<<"$PD_CHANGES"
  printf '%s' "$out"
}

# fl_profile_data_report: doctor --fetch, on stderr: what profile refresh would do. Stores nothing.
fl_profile_data_report() {
  fl_profile_data_check "$FL_PROFILE_DATA_AUTO_SECS"
  case "$PD_STATUS" in
    available) fl_info "newer data for the built in profiles: $(fl_profile_data_changes_text). Use it with: benchbar profile refresh" >&2 ;;
    current) [[ -z "$PD_WARN" ]] || fl_warn "newer data for the built in profiles: ${PD_WARN}" >&2 ;;
    offline|invalid) fl_info "newer data for the built in profiles: could not look (${PD_ERROR})" >&2 ;;
  esac
  return 0
}

# fl_profile_data_auto: the refresh of install, which holds the run lock. It never fails and never asks.
# A dry run stores nothing: the table it downloaded is this run's only (its phase scripts get the
# file through FL_PROFILE_DATA_PREVIEW, and fl_profile_data_on_exit takes it away at the end),
# so its plan and its token are those of the real run. FL_PROFILE_DATA_NOTE is the line for the plan
# when something changed.
FL_PROFILE_DATA_NOTE=""
fl_profile_data_auto() {
  FL_PROFILE_DATA_NOTE=""
  ! fl_profile_offline_mode || return 0
  fl_profile_data_check "$FL_PROFILE_DATA_AUTO_SECS"
  case "$PD_STATUS" in
    current)
      [[ "${FL_DRY_RUN:-0}" == "1" ]] || fl_profile_data_bad_aside
      [[ -z "$PD_WARN" ]] || fl_warn "built in profile data: ${PD_WARN}" ;;
    available)
      if [[ "${FL_DRY_RUN:-0}" == "1" ]]; then
        FL_PROFILE_DATA_NOTE="built in profile data: newer, used in this plan and stored by the real run: $(fl_profile_data_changes_text)"
        PD_PREVIEW="$PD_NEW"
        FL_PROFILE_DATA_PREVIEW="$PD_NEW"; export FL_PROFILE_DATA_PREVIEW
        PD_NEW=""
        fl_profile_data_prime
      elif fl_profile_data_store; then
        FL_PROFILE_DATA_NOTE="built in profile data: updated, $(fl_profile_data_changes_text)"
      else
        fl_info "built in profile data: ${PD_ERROR}; going on with the table benchbar has"
        fl_profile_data_drop
      fi ;;
    offline|invalid) fl_info "built in profile data: not refreshed (${PD_ERROR}); going on with the table benchbar has" ;;
  esac
  return 0
}

# fl_profile_data_on_exit: the temp files, however the run ends (the exit trap)
fl_profile_data_on_exit() {
  fl_profile_data_drop
  [[ -z "$PD_PREVIEW" ]] || rm -f "$PD_PREVIEW"
  return 0
}

# fl_profile_data_origin_v SOURCE_VAR DATE_VAR TEXT_VAR: where the table in use came from: bundled
# and no date, or refreshed and the day it was stored; the text is for a person
fl_profile_data_origin_v() {
  local __src=bundled __day="" __m
  [[ "$FL_PROFILE_DATA_PRIMED" == "1" ]] || fl_profile_data_prime
  if [[ -n "$FL_PROFILE_DATA_FILE" ]]; then
    __src=refreshed
    __m="$(fl_file_mtime "$FL_PROFILE_DATA_FILE" 2>/dev/null || true)"
    [[ -z "$__m" ]] || __day="$(fl_iso_from_epoch "$__m")"
    __day="${__day%%T*}"
  fi
  printf -v "$1" '%s' "$__src"
  printf -v "$2" '%s' "$__day"
  if [[ "$__src" == "refreshed" ]]; then printf -v "$3" 'built in, updated %s' "${__day:-(unknown)}"; else printf -v "$3" 'built in'; fi
}

fl_profile_refresh_json() {
  local src day text p k a b sep="" digest=""
  fl_profile_data_origin_v src day text
  # of the table there is to apply (or that was applied); null when there is none
  case "$PD_STATUS" in available|updated) digest="$PD_SUM" ;; esac
  printf '{"schema_version":%d,"cli_version":"%s","status":"%s","data_source":"%s","data_date":%s,"changes":[' \
    "$FL_SCHEMA_VERSION" "${FL_VERSION:-0}" "$PD_STATUS" "$src" "$(fl_json_str "$day")"
  while IFS=$'\037' read -r p k a b; do
    [[ -n "$p" ]] || continue
    printf '%s{"profile":%s,"key":"%s","from":%s,"to":%s}' "$sep" "$(fl_json_str "$p")" "$k" "$(fl_json_text "$a")" "$(fl_json_text "$b")"
    sep=","
  done <<<"$PD_CHANGES"
  printf '],"digest":%s,"warnings":%s,"error":%s}\n' "$(fl_json_str "$digest")" "$(fl_profile_json_list ${PD_WARN:+"$PD_WARN"})" "$(fl_json_str "$PD_ERROR")"
}

# --plan exits 0 whatever it finds, as profile check does: status says it. Without --plan a table
# that could not be fetched or used is exit 1.
fl_cmd_profile_refresh() {
  local plan=0 code=0 expect="" p k a b rows=("Profile|What|Now|New")
  while [[ "$#" -gt 0 ]]; do
    case "$1" in
      --plan) plan=1; shift ;;
      --expect) expect="${2:-}"; shift 2 || shift ;;
      --expect=*) expect="${1#*=}"; shift ;;
      *) fl_die "Unknown argument for profile refresh: $1" "Use: benchbar profile refresh [--plan] [--expect DIGEST] [--yes] [--json]" ;;
    esac
  done
  [[ "${FL_DRY_RUN:-0}" != "1" ]] || plan=1
  # shellcheck disable=SC2034  # read by the done line (ui.sh)
  FL_DONE_NO_BENCH=1
  fl_profile_json_begin
  fl_profile_data_check "$FL_PROFILE_DATA_SECS"
  if [[ -n "$expect" && -n "$PD_SUM" && "$expect" != "$PD_SUM" ]]; then
    fl_profile_refuse profile_data_changed "The published profile table is not the one that was reviewed. Nothing was stored." "Review it again: benchbar profile refresh --plan"
  fi
  case "$PD_STATUS" in
    current)
      [[ "$plan" == "1" ]] || fl_profile_data_bad_aside
      fl_ok "the built in profiles are up to date${PD_NOTE:+: ${PD_NOTE}}"
      [[ -z "$PD_WARN" ]] || fl_warn "$PD_WARN" ;;
    offline)
      fl_warn "the built in profiles were not refreshed: ${PD_ERROR}. The table benchbar has stays in use."
      [[ "$plan" == "1" ]] || code=1 ;;
    invalid)
      fl_fail "the downloaded profile table was refused: ${PD_ERROR}. Nothing was written; the table benchbar has stays in use."
      fl_fix "try again later, or update BenchBar"
      [[ "$plan" == "1" ]] || code=1 ;;
    available)
      while IFS=$'\037' read -r p k a b; do rows+=("${p}|${k}|${a:--}|${b:--}"); done <<<"$PD_CHANGES"
      fl_table "${rows[@]}"
      if [[ "$plan" == "1" ]]; then
        fl_info "nothing was stored; benchbar profile refresh stores it"
      elif ! fl_confirm "Use this data for the built in profiles?"; then
        fl_warn "Cancelled. Nothing was stored."
        exit 1
      elif fl_profile_data_store; then
        fl_ok "the built in profiles are updated"
        fl_info "no bench was changed: benchbar doctor shows what differs, benchbar repair applies it"
      else
        fl_fail "$PD_ERROR"
        code=1
      fi ;;
  esac
  if [[ "${OPT_JSON:-0}" == "1" ]]; then fl_profile_refresh_json >&3; fi
  [[ "$code" == "0" ]] || { FL_ERROR_ID="profile_data_${PD_STATUS}"; FL_DIE_MESSAGE="the built in profiles were not refreshed: ${PD_ERROR}"; exit 1; }
}
