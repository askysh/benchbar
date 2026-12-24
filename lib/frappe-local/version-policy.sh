#!/usr/bin/env bash

FL_PROFILE=""
FL_PROFILE_LABEL=""
FL_FRAPPE_BRANCH=""
FL_ERPNEXT_BRANCH=""
FL_PYTHON_FORMULA=""
FL_PYTHON_BIN_NAME=""
FL_NODE_FORMULA=""
FL_NODE_MAJOR=""
FL_MARIADB_FORMULA=""
FL_MARIADB_MAJOR_MINOR=""
FL_PROFILE_STATUS=""
FL_SUPPORT_END=""
FL_MARIADB_MIN=""
FL_MARIADB_MAX=""
# the oldest frappe-bench CLI known to handle the profile's Frappe
FL_BENCH_MIN=""

# every profile builds mysqlclient (pinned by frappe v16) against these
FL_BUILD_FORMULAE="pkgconf mariadb-connector-c"

FL_SELECTED_APPS=()
FL_INSTALL_SPECS=()

# FL_CONFIG_DIR overrides the config folder (the tests pin their own
# checksums); only under FL_TESTING=1, a production run ignores it
fl_config_bundled() {
  local dir="${SCRIPT_DIR}/config"
  [[ "${FL_TESTING:-}" == "1" ]] && dir="${FL_CONFIG_DIR:-$dir}"
  printf '%s/%s\n' "$dir" "$1"
}

# fl_config_file NAME: a table of config/. The table of built in profiles can be newer than this
# release: "benchbar profile refresh" (profile-data.sh) stores a copy in the state folder, and that
# copy is the one every reader gets while it is valid. The other tables always come with the release.
fl_config_file() {
  if [[ "$1" == "release-profiles.tsv" ]]; then
    [[ "$FL_PROFILE_DATA_PRIMED" == "1" ]] || fl_profile_data_prime
    if [[ -n "$FL_PROFILE_DATA_FILE" ]]; then printf '%s\n' "$FL_PROFILE_DATA_FILE"; return 0; fi
  fi
  fl_config_bundled "$1"
}

# ---------------------------------------------------------------- the stored copy of the profile table
#
# STATE/profile-data/VERSION/release-profiles.tsv, for the version that fetched it. Which of two tables
# is newer is their revision, never where they came from: a row's revision is raised with every change
# of the row to the table's largest plus one, and the largest is the table's. A checkout of next-release
# or a release candidate is often ahead of the main branch the copy came from, so a stored copy counts
# only while its revision is larger than the bundled table's, and only when no row of it is behind the
# bundled one (fl_profile_data_conflict_v): two branches can both have moved on.
# It is validated again on every read (its values pick
# what gets installed), once per process: the entry point and the phase scripts call
# fl_profile_data_prime in their own shell, because most readers run in a $( ). Without a stored copy
# that is one file test and no process.
FL_PROFILE_DATA_FILE=""       # the stored copy in use; empty: the bundled table
FL_PROFILE_DATA_PRIMED=0
FL_PROFILE_DATA_BAD=""        # why a stored copy is not used
FL_PROFILE_DATA_MAX_BYTES=65536
# the values of the status column this version knows
FL_PROFILE_STATUSES="supported"

# fl_cli_version_v VAR: this CLI's version; a phase script started by hand reads it from the entry point
fl_cli_version_v() {
  local __l __v="${FL_VERSION:-}"
  if [[ -z "$__v" && -r "${SCRIPT_DIR}/benchbar" ]]; then
    while IFS= read -r __l; do
      case "$__l" in 'FL_VERSION="'*) __v="${__l#FL_VERSION=\"}"; __v="${__v%\"}"; break ;; esac
    done <"${SCRIPT_DIR}/benchbar"
  fi
  printf -v "$1" '%s' "$__v"
}

# fl_profile_data_path_v VAR: where this version's copy is stored; empty without a state folder
fl_profile_data_path_v() {
  local __ver=""
  [[ -z "${FL_STATE_DIR:-}" ]] || fl_cli_version_v __ver
  if [[ -n "$__ver" ]]; then printf -v "$1" '%s/profile-data/%s/release-profiles.tsv' "$FL_STATE_DIR" "$__ver"; else printf -v "$1" ''; fi
}

# fl_profile_data_revision_v VAR FILE: the revision of a table, its rows' largest; 0 when it has none
fl_profile_data_revision_v() {
  local __l __r __max=0
  while IFS= read -r __l || [[ -n "$__l" ]]; do
    __r="${__l##*$'\t'}"
    if [[ "$__r" =~ ^[1-9][0-9]*$ && "${#__r}" -le 9 && "$__r" -gt "$__max" ]]; then __max="$__r"; fi
  done <"$2"
  printf -v "$1" '%s' "$__max"
}

# fl_profile_data_conflict_v VAR HERE THERE: why the table THERE, newer as a whole, may not replace HERE;
# empty when it may. Two branches can both have moved on: a row that is at a lower revision there would
# go back, and one that differs at the same revision does not say which is newer. The first such row is
# named. In bash: a stored copy is checked at every start. Both files have passed the check above.
fl_profile_data_conflict_v() {
  local __here="" __l __name __old __r __o __nl=$'\n' __tab=$'\t'
  printf -v "$1" ''
  IFS= read -r -d '' __here <"$2" || true
  while IFS= read -r __l; do
    __name="${__l%%"$__tab"*}"
    [[ "$__name" != "profile" && "$__here" == *"${__nl}${__name}${__tab}"* ]] || continue
    __old="${__here#*"${__nl}${__name}${__tab}"}"; __old="${__name}${__tab}${__old%%"$__nl"*}"
    __r="${__l##*"$__tab"}"; __o="${__old##*"$__tab"}"
    if [[ "$__r" -lt "$__o" ]]; then
      printf -v "$1" '%s is at revision %s in it and at %s here' "$__name" "$__r" "$__o"
      return 0
    elif [[ "$__r" == "$__o" && "$__l" != "$__old" ]]; then
      printf -v "$1" '%s is another one at the same revision (%s) here' "$__name" "$__r"
      return 0
    fi
  done <"$3"
}

fl_profile_data_prime() {
  local f="" bundled mine base
  FL_PROFILE_DATA_PRIMED=1; FL_PROFILE_DATA_FILE=""; FL_PROFILE_DATA_BAD=""
  # install --dry-run hands the table it downloaded, and did not store, to the phase scripts it runs
  if [[ "${FL_DRY_RUN:-0}" == "1" && -n "${FL_PROFILE_DATA_PREVIEW:-}" ]]; then f="$FL_PROFILE_DATA_PREVIEW"
  elif [[ -d "${FL_STATE_DIR:-/nonexistent}/profile-data" ]]; then fl_profile_data_path_v f; fi
  [[ -n "$f" ]] && [[ -e "$f" || -L "$f" ]] || return 0
  if [[ ! -f "$f" || -L "$f" || ! -O "$f" ]]; then FL_PROFILE_DATA_BAD="it is not a regular file of yours"; return 0; fi
  bundled="$(fl_config_bundled release-profiles.tsv)"
  FL_PROFILE_DATA_BAD="$(fl_profile_data_problem "$f" "$bundled")"
  [[ -z "$FL_PROFILE_DATA_BAD" ]] || return 0
  # a good copy that is not newer (any more) is no problem and is not used
  fl_profile_data_revision_v mine "$f"; fl_profile_data_revision_v base "$bundled"
  [[ "$mine" -gt "$base" ]] || return 0
  # newer as a whole, but this checkout has moved on in a row of its own
  fl_profile_data_conflict_v FL_PROFILE_DATA_BAD "$bundled" "$f"
  [[ -n "$FL_PROFILE_DATA_BAD" ]] || FL_PROFILE_DATA_FILE="$f"
  return 0
}

# fl_profile_data_problem FILE BUNDLED: why FILE may not be used as the table of built in profiles
# ("line 2, node_major: ..."), or nothing when it may. Strict on purpose: the values name what is
# installed. Always call it in a $( ): it sets LC_ALL, so that a range is ASCII and a length is bytes.
fl_profile_data_problem() {
  local file="$1" bundled="$2" head="" line rest n=0 bytes=0 size i col v py="" node="" db="" names=" " defaults=0 bad limit
  local re_name='^[a-z0-9][a-z0-9._-]*$' re_branch='^version-[0-9]+$' re_py='^python@(3\.(0|[1-9][0-9]?))$' re_node='^node@([1-9][0-9]?[0-9]?)$'
  local re_db='^mariadb@([1-9][0-9]*\.[0-9]+)$' re_year='^[0-9][0-9][0-9][0-9]$' re_mm='^[1-9][0-9]*\.[0-9]+$' re_ver='^[0-9]+\.[0-9]+\.[0-9]+$' re_rev='^[1-9][0-9]*$'
  local re_label='^[ -~]+$'
  local -a cols=() cells=()
  LC_ALL=C
  IFS= read -r head <"$bundled" || true
  size="$(wc -c <"$file" 2>/dev/null || true)"; size=$((size))
  [[ "$size" -gt 0 ]] || { printf 'it is empty'; return 0; }
  [[ "$size" -le "$FL_PROFILE_DATA_MAX_BYTES" ]] || { printf 'it is larger than 64 KB (%s bytes)' "$size"; return 0; }
  while IFS= read -r line || [[ -n "$line" ]]; do
    n=$((n + 1)); bytes=$((bytes + ${#line} + 1))
    if [[ "$n" == "1" ]]; then
      [[ "$line" == "$head" ]] || { printf 'line 1: the header is not the one this version of benchbar reads'; return 0; }
      limit=1000
    else limit="${#cols[@]}"; fi
    # one cell more than the header is enough to refuse a row: each cut copies the rest of the line,
    # and 64 KB of tabs took half a minute
    cells=(); rest="$line"
    while [[ "$rest" == *$'\t'* && "${#cells[@]}" -lt "$limit" ]]; do cells+=("${rest%%$'\t'*}"); rest="${rest#*$'\t'}"; done
    cells+=("$rest")
    if [[ "$n" == "1" ]]; then cols=("${cells[@]}"); continue; fi
    [[ "${#cells[@]}" -le "$limit" ]] || { printf 'line %d: more than %d cells, not %d' "$n" "$limit" "$limit"; return 0; }
    [[ "${#cells[@]}" == "$limit" ]] || { printf 'line %d: %d cells, not %d' "$n" "${#cells[@]}" "$limit"; return 0; }
    i=0
    for col in "${cols[@]}"; do
      v="${cells[$i]}"; i=$((i + 1)); bad=""
      if [[ -z "$v" ]]; then bad="is empty"
      else
        case "$col" in
          profile)
            if [[ ! "$v" =~ $re_name ]]; then bad="is not a profile name"
            elif [[ "$names" == *" ${v} "* ]]; then bad="is listed twice"
            else names="${names}${v} "; fi ;;
          label) if [[ ! "$v" =~ $re_label || "$v" == *[\"\'\`\\]* ]]; then bad="may hold printable ASCII only, without quotes or a backslash"; fi ;;
          frappe_branch|erpnext_branch) [[ "$v" =~ $re_branch ]] || bad="is not version-N" ;;
          python_formula) if [[ "$v" =~ $re_py ]]; then py="${BASH_REMATCH[1]}"; else bad="is not python@3.N"; fi ;;
          python_bin) [[ "$v" == "python${py}" ]] || bad="is not python${py}, the Python of the formula" ;;
          node_formula) if [[ "$v" =~ $re_node ]]; then node="${BASH_REMATCH[1]}"; else bad="is not node@N"; fi ;;
          node_major) [[ "$v" == "$node" ]] || bad="is not ${node}, the Node of the formula" ;;
          mariadb_formula) if [[ "$v" =~ $re_db ]]; then db="${BASH_REMATCH[1]}"; else bad="is not mariadb@X.Y"; fi ;;
          mariadb_major_minor) [[ "$v" == "$db" ]] || bad="is not ${db}, the MariaDB of the formula" ;;
          status) [[ " ${FL_PROFILE_STATUSES} " == *" ${v} "* ]] || bad="is not a status this version knows (${FL_PROFILE_STATUSES})" ;;
          support_end) [[ "$v" =~ $re_year ]] || bad="is not a year" ;;
          default)
            case "$v" in yes) defaults=$((defaults + 1)) ;; no) ;; *) bad="is not yes or no" ;; esac
            [[ "$defaults" -le 1 ]] || bad="is yes on a second profile" ;;
          mariadb_min|mariadb_max) [[ "$v" =~ $re_mm ]] || bad="is not a version X.Y" ;;
          bench_min) [[ "$v" =~ $re_ver ]] || bad="is not a version X.Y.Z" ;;
          revision) [[ "$v" =~ $re_rev && "${#v}" -le 9 ]] || bad="is not a revision (1, 2, 3 ...)" ;;
          *) bad="is a column this version cannot check" ;;
        esac
      fi
      [[ -z "$bad" ]] || { printf 'line %d, %s: %s' "$n" "$col" "$bad"; return 0; }
    done
  done <"$file"
  # read drops a NUL byte, and takes a last line with no line break that other readers skip
  [[ "$bytes" == "$size" ]] || { printf 'line %d: it does not end in a line break, or the file holds a NUL byte' "$n"; return 0; }
  [[ "$defaults" == "1" ]] || { printf 'no profile is the default'; return 0; }
  while IFS=$'\t' read -r v _; do
    [[ "$v" == "profile" || "$names" == *" ${v} "* ]] || { printf 'the profile %s is missing' "$v"; return 0; }
  done <"$bundled"
}

fl_load_profile() {
  local profile="$1" file row
  file="$(fl_config_file release-profiles.tsv)"
  row="$(awk -F '\t' -v p="$profile" 'NR > 1 && $1 == p {print}' "$file")"
  # not built in: a team profile (profiles.sh) loads its base, then its own values
  if [[ -z "$row" ]] && declare -F fl_team_profile_load >/dev/null && fl_team_profile_load "$profile"; then return 0; fi
  FL_TEAM_PROFILE=""
  [[ -n "$row" ]] || fl_die "Unknown release profile: ${profile}" "Built in: --list-profiles. A team profile is ~/.config/benchbar/profiles/${profile}.toml or ${profile}.toml in a BENCHBAR_PROFILE_PATH folder."
  # split on \037, not on the tab: a tab is white space for read, so two tabs (an empty cell) would become one
  row="$(printf '%s' "$row" | tr '\t' '\037')"
  IFS=$'\037' read -r FL_PROFILE FL_PROFILE_LABEL FL_FRAPPE_BRANCH FL_ERPNEXT_BRANCH \
    FL_PYTHON_FORMULA FL_PYTHON_BIN_NAME FL_NODE_FORMULA FL_NODE_MAJOR \
    FL_MARIADB_FORMULA FL_MARIADB_MAJOR_MINOR FL_PROFILE_STATUS FL_SUPPORT_END _default \
    FL_MARIADB_MIN FL_MARIADB_MAX FL_BENCH_MIN _revision <<<"$row"
  FL_MARIADB_MIN="${FL_MARIADB_MIN:-10.6}"; FL_MARIADB_MAX="${FL_MARIADB_MAX:-$FL_MARIADB_MAJOR_MINOR}"
  FL_BENCH_MIN="${FL_BENCH_MIN:-}"
}

# fl_profile_is_loaded NAME: the loaded toolchain is NAME's (no name: yes). A loaded team profile
# with a node or python of its own is not its base, whose name FL_PROFILE keeps.
fl_profile_is_loaded() {
  [[ -n "$1" ]] || return 0
  [[ -z "${FL_TEAM_PROFILE:-}" || "$1" != "$FL_TEAM_PROFILE" ]] || return 0
  [[ "$1" == "$FL_PROFILE" ]] || return 1
  [[ -z "${FL_TEAM_PROFILE:-}" || -z "${FL_TEAM_NODE:-}${FL_TEAM_PYTHON:-}" ]]
}

# fl_profile_toolchain NAME: "PYTHON_FORMULA|PYTHON_BIN|NODE_FORMULA|NODE_MAJOR|MARIADB_FORMULA|BASE" of
# any profile, built in or a team's, whatever is loaded now (the shell block follows the default
# bench's profile). Nothing for a name that is neither. Run it in a $( ): it may load the profile.
fl_profile_toolchain() {
  local row file
  row="$(awk -F '\t' -v p="$1" 'NR > 1 && $1 == p {print $5 "|" $6 "|" $7 "|" $8 "|" $9 "|" $1}' "$(fl_config_file release-profiles.tsv)")"
  if [[ -n "$row" ]]; then printf '%s' "$row"; return 0; fi
  declare -F fl_team_profile_file >/dev/null || return 0
  file="$(fl_team_profile_file "$1")" || return 0
  fl_team_profile_read "$file" || return 0
  fl_load_profile "$FL_TEAM_BASE"
  fl_team_apply_toolchain
  printf '%s|%s|%s|%s|%s|%s' "$FL_PYTHON_FORMULA" "$FL_PYTHON_BIN_NAME" "$FL_NODE_FORMULA" "$FL_NODE_MAJOR" "$FL_MARIADB_FORMULA" "$FL_TEAM_BASE"
}

# ---------------------------------------------------------------- MariaDB source
#
# One MariaDB server serves every bench on the Mac. When one already runs on
# 3306 and its version is inside the loaded profile's range, the profile uses
# that server's formula instead of installing its own (a v16 bench on the
# mariadb@10.11 a v15 bench set up). FL_MARIADB_FORMULA_PINNED (a bench's
# stored MARIADB_FORMULA) wins over detection.

# "formula version" of the server listening on 3306. On Linux that is the
# server's own version (an apt or a vendor mariadbd, doctor-linux.sh), on a Mac
# it comes from the Homebrew path of the binary.
fl_mariadb_running_formula() {
  if fl_is_linux; then fl_mariadb_running_formula_linux; else fl_mariadb_running_formula_brew; fi
}

# from the binary path (.../opt/<formula>/bin/mariadbd or .../Cellar/<formula>/<ver>/bin/mariadbd).
fl_mariadb_running_formula_brew() {
  local pid bin formula ver
  pid="$(lsof -ti tcp:3306 -sTCP:LISTEN 2>/dev/null | awk 'NR==1' || true)"
  [[ -n "$pid" ]] || return 0
  bin="$(ps -o command= -p "$pid" 2>/dev/null | awk '{print $1}' || true)"
  formula="$(printf '%s' "$bin" | sed -n -E 's#.*/(opt|Cellar)/(mariadb(@[0-9.]+)?)/.*#\2#p')"
  [[ -n "$formula" && -x "$bin" ]] || return 0
  ver="$("$bin" --version 2>/dev/null | sed -n 's/.*[^0-9]\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)-MariaDB.*/\1/p' | awk 'NR==1')"
  [[ -n "$ver" ]] && printf '%s %s' "$formula" "$ver"
  return 0
}

fl_mm_to_num() { printf '%s' "$1" | awk -F. '{printf "%d%03d", $1, $2}'; }

# fl_mariadb_prefer_running: switches FL_MARIADB_FORMULA and
# FL_MARIADB_MAJOR_MINOR to the running server when the profile accepts it.
FL_MARIADB_SOURCE="profile"
fl_mariadb_prefer_running() {
  local formula ver mm
  if [[ -n "${FL_MARIADB_FORMULA_PINNED:-}" ]]; then
    FL_MARIADB_FORMULA="$FL_MARIADB_FORMULA_PINNED"
    FL_MARIADB_MAJOR_MINOR="${FL_MARIADB_FORMULA#mariadb@}"
    FL_MARIADB_SOURCE="bench"
    return 0
  fi
  read -r formula ver <<<"$(fl_mariadb_running_formula)"
  [[ -n "$formula" && -n "$ver" && "$formula" != "$FL_MARIADB_FORMULA" ]] || return 0
  mm="$(fl_mm_to_num "$ver")"
  [[ "$mm" -ge "$(fl_mm_to_num "$FL_MARIADB_MIN")" && "$mm" -le "$(fl_mm_to_num "$FL_MARIADB_MAX")" ]] || return 0
  FL_MARIADB_FORMULA="$formula"
  FL_MARIADB_MAJOR_MINOR="$(printf '%s' "$ver" | awk -F. '{print $1 "." $2}')"
  FL_MARIADB_SOURCE="running"
}

# fl_dep_fits SPEC VERSION: VERSION satisfies a PEP 440 style SPEC such as
# ">=15.0.0,<16.0.0" (numbers only: the pre-release tag of the version and of
# the spec is cut off before fl_version_lt, ui.sh, sees them). A clause it
# cannot read is skipped, so an odd spec never blocks anything.
fl_dep_fits() {
  local spec="$1" ver="${2%%[^0-9.]*}" clause op want
  local -a clauses=()
  IFS=, read -r -a clauses <<<"$spec"
  for clause in ${clauses[@]+"${clauses[@]}"}; do
    clause="${clause// /}"
    case "$clause" in
      '>='*) op=ge; want="${clause#>=}" ;;
      '<='*) op=le; want="${clause#<=}" ;;
      '=='*) op=eq; want="${clause#==}" ;;
      '!='*) op=ne; want="${clause#!=}" ;;
      '>'*) op=gt; want="${clause#>}" ;;
      '<'*) op=lt; want="${clause#<}" ;;
      *) continue ;;
    esac
    want="${want%%[^0-9.]*}"
    [[ "$want" =~ ^[0-9]+(\.[0-9]+)*$ ]] || continue
    case "$op" in
      ge) ! fl_version_lt "$ver" "$want" || return 1 ;;
      gt) fl_version_lt "$want" "$ver" || return 1 ;;
      le) ! fl_version_lt "$want" "$ver" || return 1 ;;
      lt) fl_version_lt "$ver" "$want" || return 1 ;;
      eq) if fl_version_lt "$ver" "$want" || fl_version_lt "$want" "$ver"; then return 1; fi ;;
      ne) if ! fl_version_lt "$ver" "$want" && ! fl_version_lt "$want" "$ver"; then return 1; fi ;;
    esac
  done
  return 0
}

# fl_pyproject_frappe_dep FILE: the frappe specifier of [tool.bench.frappe-dependencies]
fl_pyproject_frappe_dep() {
  [[ -s "$1" ]] || return 0
  awk '/^\[/ {s = ($0 ~ /^\[tool\.bench\.frappe-dependencies\]/)}
    s && /^[[:space:]]*frappe[[:space:]]*=/ {sub(/^[^=]*=[[:space:]]*/, ""); sub(/[[:space:]]+#.*/, ""); gsub(/["\047 ]/, ""); print; exit}' "$1"
}

# fl_bench_frappe_version: the version of apps/frappe in the bench (15.113.4), or nothing
fl_bench_frappe_version() {
  # shellcheck disable=SC2153  # set by the bench selection
  sed -n 's/^__version__[[:space:]]*=[[:space:]]*["'"'"']\([0-9][0-9.]*\).*/\1/p' "${FL_BENCH_DIR}/apps/frappe/frappe/__init__.py" 2>/dev/null | awk 'NR==1' || true
}

# The Frappe major version of the loaded profile: 15 for version-15.
fl_profile_major() {
  local v="${FL_FRAPPE_BRANCH#version-}"
  case "$v" in ''|*[!0-9]*) printf '0' ;; *) printf '%s' "$v" ;; esac
}

# fl_profile_detect DIR: the profile whose Frappe branch matches the major
# version of DIR/apps/frappe (15.113.4 -> version-15 -> v15-lts), or nothing.
fl_profile_detect() {
  local init="$1/apps/frappe/frappe/__init__.py" major
  [[ -f "$init" ]] || return 0
  major="$(sed -n 's/^__version__[[:space:]]*=[[:space:]]*["'"'"']\([0-9][0-9]*\)\..*/\1/p' "$init" | awk 'NR==1')"
  [[ -n "$major" ]] || return 0
  awk -F '\t' -v b="version-${major}" 'NR > 1 && $3 == b {print $1; exit}' "$(fl_config_file release-profiles.tsv)"
}

fl_default_profile() {
  awk -F '\t' 'NR > 1 && $13 == "yes" {print $1; exit}' "$(fl_config_file release-profiles.tsv)"
}

fl_list_profiles() {
  awk -F '\t' 'NR == 1 {next} {printf "  %-10s %-28s support-through=%s default=%s status=%s\n", $1, $2, $12, $13, $11}' \
    "$(fl_config_file release-profiles.tsv)"
}

fl_repo_ref_exists() {
  fl_git_remote_ref "$1" "$2"
}

fl_validate_custom_commit() {
  local value="$1"
  [[ "$value" =~ ^[0-9a-fA-F]{7,40}$ ]] || fl_die "Invalid commit hash: ${value}" "Use a 7-40 character hex commit."
}

fl_expand_policy_ref() {
  local ref="$1"
  # shellcheck disable=SC2016
  case "$ref" in
    '${frappe_branch}') printf '%s\n' "$FL_FRAPPE_BRANCH" ;;
    '${erpnext_branch}') printf '%s\n' "$FL_ERPNEXT_BRANCH" ;;
    *) printf '%s\n' "$ref" ;;
  esac
}

# apps.tsv read once for a command that asks about many apps (app list, doctor:
# fl_app_prefetch) instead of one awk per app. While FL_POLTAB_ON is 1 the
# lookups below answer from FL_POLTAB (the rows without the header line).
FL_POLTAB_ON=0
FL_POLTAB=""
fl_policy_table_load() {
  local f line first=1
  f="$(fl_config_file apps.tsv)"
  FL_POLTAB=""
  if [[ -r "$f" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
      if [[ "$first" == "1" ]]; then first=0; continue; fi
      FL_POLTAB="${FL_POLTAB}${line}"$'\n'
    done <"$f"
  fi
  FL_POLTAB_ON=1
}
fl_policy_table_drop() { FL_POLTAB_ON=0; FL_POLTAB=""; }

# fl_lookup_app_policy_v VAR APP PROFILE: fl_lookup_app_policy's answer in VAR
# without a subshell, from the loaded table (fl_policy_table_load); 1 when the
# app has no row
fl_lookup_app_policy_v() {
  local __o="$1" app="$2" profile="$3" repo v15 v16 priority notes branch t _i
  # a loaded team profile names its own apps' repos and branches
  if [[ -n "${FL_TEAM_PROFILE:-}" ]] && declare -F fl_team_app_policy >/dev/null; then
    if t="$(fl_team_app_policy "$app")"; then printf -v "$__o" '%s' "$t"; return 0; fi
  fi
  t=$'\n'"$FL_POLTAB"
  [[ "$t" == *$'\n'"${app}"$'\t'* ]] || return 1
  t="${t#*$'\n'"${app}"$'\t'}"; t="${t%%$'\n'*}"
  # split on tabs by hand: a tab in IFS swallows an empty field, and bash 3.2
  # does not split on a \001 either
  local -a fld=()
  for _i in 1 2 3 4 5; do
    fld+=("${t%%$'\t'*}")
    if [[ "$t" == *$'\t'* ]]; then t="${t#*$'\t'}"; else t=""; fi
  done
  repo="${fld[0]}"; v15="${fld[1]}"; v16="${fld[2]}"; priority="${fld[3]}"; notes="${fld[4]}"
  case "$profile" in
    v16-lts) branch="$v16" ;;
    *) branch="$v15" ;;
  esac
  # shellcheck disable=SC2016  # the literal text of the placeholder
  case "$branch" in
    '${frappe_branch}') branch="$FL_FRAPPE_BRANCH" ;;
    '${erpnext_branch}') branch="$FL_ERPNEXT_BRANCH" ;;
  esac
  printf -v "$__o" '%s|%s|%s|%s' "$branch" "$repo" "$priority" "$notes"
}

# fl__apps_tsv_row FILE APP: "repo|v15|v16|priority|notes" of the first row of
# APP (the header is skipped), read in bash: fields 2 to 6, tabs between them
# written as |, an empty field kept
fl__apps_tsv_row() {
  local line n=0 rest f i out sep
  while IFS= read -r line || [[ -n "$line" ]]; do
    n=$((n + 1))
    [[ "$n" -gt 1 && "${line%%$'\t'*}" == "$2" ]] || continue
    rest=""
    [[ "$line" != *$'\t'* ]] || rest="${line#*$'\t'}"
    out=""; sep=""
    for i in 1 2 3 4 5; do
      f="${rest%%$'\t'*}"
      if [[ "$rest" == *$'\t'* ]]; then rest="${rest#*$'\t'}"; else rest=""; fi
      out="${out}${sep}${f}"; sep="|"
    done
    printf '%s\n' "$out"
    return 0
  done <"$1"
  return 0
}

fl_lookup_app_policy() {
  local app="$1" profile="$2" file row repo v15 v16 priority notes branch t
  if [[ "$FL_POLTAB_ON" == "1" ]]; then
    fl_lookup_app_policy_v t "$app" "$profile" || return 1
    printf '%s\n' "$t"
    return 0
  fi
  # a loaded team profile names its own apps' repos and branches
  if declare -F fl_team_app_policy >/dev/null && fl_team_app_policy "$app"; then return 0; fi
  file="$(fl_config_file apps.tsv)"
  # this file is also read alone, by the phase scripts, without facts.sh
  if [[ -n "${FL_FACTS_DIR:-}" ]]; then row="$(fl_memo "apps-tsv:${app}" fl__apps_tsv_row "$file" "$app")"; else row="$(fl__apps_tsv_row "$file" "$app")"; fi
  [[ -n "$row" ]] || return 1
  IFS='|' read -r repo v15 v16 priority notes <<<"$row"
  case "$profile" in
    v15-lts) branch="$v15" ;;
    v16-lts) branch="$v16" ;;
    *) branch="$v15" ;;
  esac
  branch="$(fl_expand_policy_ref "$branch")"
  printf '%s|%s|%s|%s\n' "$branch" "$repo" "$priority" "$notes"
}

fl_bundle_apps() {
  local bundle="$1" file
  file="$(fl_config_file app-bundles.tsv)"
  awk -F '\t' -v b="$bundle" 'NR > 1 && $1 == b {print $3; exit}' "$file"
}

fl_list_bundles() {
  awk -F '\t' 'NR == 1 {next} {printf "  %-14s %-24s %s\n", $1, $2, $4}' "$(fl_config_file app-bundles.tsv)"
}

fl_resolve_selected_apps() {
  local profile="$1" bundle="$2" raw_apps="${3:-}"
  local app apps policy repo branch priority notes
  FL_SELECTED_APPS=()
  FL_INSTALL_SPECS=()

  if [[ -n "$raw_apps" ]]; then
    apps="$raw_apps"
  else
    apps="$(fl_bundle_apps "$bundle")"
  fi
  [[ -n "$apps" ]] || fl_die "Unknown app bundle: ${bundle}" "Run with APP_BUNDLE=minimal, common, extended, or APPS=\"erpnext\"."

  for app in $apps; do
    FL_SELECTED_APPS+=("$app")
    if policy="$(fl_lookup_app_policy "$app" "$profile")"; then
      IFS='|' read -r branch repo priority notes <<<"$policy"
    else
      branch=""
      repo=""
      priority="999"
      notes="custom app"
    fi
    FL_INSTALL_SPECS+=("${app}|${branch}|${repo}|${priority}|${notes}")
  done
}

fl_validate_app_refs_online() {
  local spec app branch repo _priority _notes
  for spec in "${FL_INSTALL_SPECS[@]}"; do
    IFS='|' read -r app branch repo _priority _notes <<<"$spec"
    [[ -n "$repo" && -n "$branch" ]] || continue
    if ! fl_repo_ref_exists "$repo" "$branch"; then
      fl_die "Branch/tag '${branch}' not found for ${app}." "Cannot access ${repo} at ${branch}. Check the app repo, choose another bundle, or run with APPS=\"erpnext\" for the minimal setup."
    fi
  done
}

fl_update_cache_file() {
  date "+${FL_STATE_DIR}/update-check.%Y%m%d.txt"
}

fl_print_newest_update_cache() {
  local newest
  # shellcheck disable=SC2012
  newest="$(ls -t "${FL_STATE_DIR}"/update-check.*.txt 2>/dev/null | awk 'NR==1' || true)"
  if [[ -n "$newest" ]]; then
    fl_warn "Offline mode: printing newest cached update check from ${newest}"
    cat "$newest"
  else
    fl_warn "Offline mode: no cached update check found."
  fi
}

fl_check_updates() {
  local cache frappe_heads erpnext_heads default_profile default_support max_support max_profile
  mkdir -p "${FL_STATE_DIR}"
  cache="$(fl_update_cache_file)"
  if [[ "${OFFLINE:-0}" == "1" ]]; then
    fl_print_newest_update_cache
    return 0
  fi

  fl_git_remote_run "${FL_GIT_TIMEOUT:-30}" ls-remote --heads -- https://github.com/frappe/frappe 'refs/heads/version-*'
  frappe_heads="$(printf '%s\n' "$FL_GR_OUT" | awk -F/ 'NF {print $NF}' | sort -u | tr '\n' ' ')"
  fl_git_remote_run "${FL_GIT_TIMEOUT:-30}" ls-remote --heads -- https://github.com/frappe/erpnext 'refs/heads/version-*'
  erpnext_heads="$(printf '%s\n' "$FL_GR_OUT" | awk -F/ 'NF {print $NF}' | sort -u | tr '\n' ' ')"
  {
    printf 'Known local profiles:\n'
    fl_list_profiles
    printf '\nRemote version branches found:\n'
    printf '  frappe: %s\n' "${frappe_heads:-unknown}"
    printf '  erpnext: %s\n' "${erpnext_heads:-unknown}"
  } | tee "$cache"

  default_profile="$(fl_default_profile)"
  default_support="$(awk -F '\t' -v p="$default_profile" 'NR > 1 && $1 == p {print $12; exit}' "$(fl_config_file release-profiles.tsv)")"
  max_support="$default_support"
  max_profile="$default_profile"
  while IFS=$'\037' read -r profile _label _fb _eb _pf _pb _nf _nm _mf _mm _status support _default; do
    [[ "$profile" == "profile" ]] && continue
    if [[ "$support" > "$max_support" ]]; then
      max_support="$support"
      max_profile="$profile"
    fi
  done < <(tr '\t' '\037' <"$(fl_config_file release-profiles.tsv)")
  if [[ "$max_profile" != "$default_profile" ]]; then
    fl_warn "${max_profile} is available and has a later public support window than ${default_profile}."
    fl_warn "v15-lts remains the conservative default; use newer profiles only when you intentionally want them."
  fi
}
