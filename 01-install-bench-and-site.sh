#!/usr/bin/env bash
#
# 01-install-bench-and-site.sh
#
# Phase 1 for local Frappe/ERPNext development on macOS and Linux.
# Creates or repairs a bench, resolves apps from policy, creates a site,
# installs apps idempotently, and records resumable state.

# shellcheck disable=SC2153  # BENCH_DIR, SITE_NAME and passwords may come from the environment
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/frappe-local/install-kind.sh
. "${SCRIPT_DIR}/lib/frappe-local/install-kind.sh"
# shellcheck source=lib/frappe-local/ui.sh
. "${SCRIPT_DIR}/lib/frappe-local/ui.sh"
# shellcheck source=lib/frappe-local/secrets.sh
. "${SCRIPT_DIR}/lib/frappe-local/secrets.sh"
# shellcheck source=lib/frappe-local/run.sh
. "${SCRIPT_DIR}/lib/frappe-local/run.sh"
# shellcheck source=lib/frappe-local/platform.sh
. "${SCRIPT_DIR}/lib/frappe-local/platform.sh"
# shellcheck source=lib/frappe-local/version-policy.sh
. "${SCRIPT_DIR}/lib/frappe-local/version-policy.sh"
# shellcheck source=lib/frappe-local/toml.sh
. "${SCRIPT_DIR}/lib/frappe-local/toml.sh"
# shellcheck source=lib/frappe-local/profiles.sh
. "${SCRIPT_DIR}/lib/frappe-local/profiles.sh"
# shellcheck source=lib/frappe-local/state.sh
. "${SCRIPT_DIR}/lib/frappe-local/state.sh"
# shellcheck source=lib/frappe-local/bench.sh
. "${SCRIPT_DIR}/lib/frappe-local/bench.sh"
# shellcheck source=lib/frappe-local/templates.sh
. "${SCRIPT_DIR}/lib/frappe-local/templates.sh"
# shellcheck source=lib/frappe-local/mariadb.sh
. "${SCRIPT_DIR}/lib/frappe-local/mariadb.sh"
fl_platform_load
trap fl_on_error ERR
fl_signal_traps_install
# the last section of a --json install ends with the script
trap 'fl_jsonl_section_exit "$?"' EXIT

ASSUME_YES=0
# --yes and --make-default are flags, never values left in the environment
FL_ASSUME_YES=0
FL_MAKE_DEFAULT=0
PROFILE="${PROFILE:-}"
LIST_PROFILES=0
CHECK_UPDATES=0
# --offline, OFFLINE=1 or BENCHBAR_OFFLINE=1: no remote checks
OFFLINE="${OFFLINE:-0}"; [[ "${BENCHBAR_OFFLINE:-0}" == "1" ]] && OFFLINE=1
ADVANCED=0
DRY_RUN=0
REPAIR_BENCH=0
APP_BUNDLE="${APP_BUNDLE:-}"
APPS="${APPS:-}"
FRAPPE_COMMIT_FLAG=""
ERPNEXT_COMMIT_FLAG=""

usage() {
  cat <<EOF
Usage: ./01-install-bench-and-site.sh [options]

Recommended:
  ./01-install-bench-and-site.sh
  APP_BUNDLE=common ./01-install-bench-and-site.sh
  APP_BUNDLE=extended ./01-install-bench-and-site.sh

Advanced:
  ./01-install-bench-and-site.sh --profile v16-lts
  ./01-install-bench-and-site.sh --advanced
  APPS="erpnext crm" ./01-install-bench-and-site.sh

Options:
  -y, --yes             Non-interactive; secrets must be supplied by env
  --profile VALUE       Use release profile
  --list-profiles       Print known profiles and exit
  --check-updates       Check remote Frappe/ERPNext version branches
  --offline             Skip remote checks
  --advanced            Prompt for custom branch/tag or commit pins
  --frappe-commit SHA   Pin frappe to a commit (a team profile: frappe_commit)
  --erpnext-commit SHA  Pin erpnext to a commit (a team profile: erpnext_commit)
  --dry-run             Print mutating commands without running them
  --repair-bench        Move incomplete bench aside and re-init
  --make-default        Make this bench the default even when another bench already is
  -h, --help            Show this help

Exit codes:
  0  the bench and the site are in place
  1  something failed
  2  the MariaDB root password is unknown (pass MARIADB_ROOT_PASSWORD)
  3  cancelled at the plan: no bench or site was created
EOF
}

while [[ "$#" -gt 0 ]]; do
  case "$1" in
    -y|--yes) ASSUME_YES=1; FL_ASSUME_YES=1; shift ;;
    --profile) PROFILE="${2:-}"; shift 2 ;;
    --list-profiles) LIST_PROFILES=1; shift ;;
    --check-updates) CHECK_UPDATES=1; shift ;;
    --offline) OFFLINE=1; shift ;;
    --advanced) ADVANCED=1; shift ;;
    --frappe-commit) [[ -n "${2:-}" && "${2:-}" != -* ]] || fl_die "--frappe-commit needs a commit hash."; FRAPPE_COMMIT_FLAG="$2"; shift 2 ;;
    --erpnext-commit) [[ -n "${2:-}" && "${2:-}" != -* ]] || fl_die "--erpnext-commit needs a commit hash."; ERPNEXT_COMMIT_FLAG="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; FL_DRY_RUN=1; shift ;;
    --repair-bench) REPAIR_BENCH=1; shift ;;
    --make-default) FL_MAKE_DEFAULT=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) fl_die "Unknown argument: $1" "Use --help for usage." ;;
  esac
done
fl_profile_data_prime
# the passwords are read by this process (the site is created with them on
# stdin, see bench.sh) and must not reach pip, yarn, bench get-app or any
# other child
fl_secrets_fd_take
export -n MARIADB_ROOT_PASSWORD ADMIN_PASSWORD
# one line each: the site is created with them on stdin
fl_secrets_single_line ADMIN_PASSWORD MARIADB_ROOT_PASSWORD

if [[ "$LIST_PROFILES" == "1" ]]; then
  fl_list_profiles
  exit 0
fi

[[ -n "$PROFILE" ]] || PROFILE="$(fl_default_profile)"
fl_load_profile "$PROFILE"
fl_mariadb_prefer_running
if fl_is_linux; then fl_linux_profile_require; fi

FRAPPE_REF="$FL_FRAPPE_BRANCH"
ERPNEXT_REF="$FL_ERPNEXT_BRANCH"
# a pin: the flag, else the environment, else the team profile's
FRAPPE_COMMIT="${FRAPPE_COMMIT_FLAG:-${FRAPPE_COMMIT:-$FL_TEAM_FRAPPE_COMMIT}}"
ERPNEXT_COMMIT="${ERPNEXT_COMMIT_FLAG:-${ERPNEXT_COMMIT:-$FL_TEAM_ERPNEXT_COMMIT}}"
[[ -z "$FRAPPE_COMMIT" ]] || fl_validate_custom_commit "$FRAPPE_COMMIT"
[[ -z "$ERPNEXT_COMMIT" ]] || fl_validate_custom_commit "$ERPNEXT_COMMIT"

prompt_value() {
  local varname="$1" prompt="$2" default="$3"
  if [[ -n "${!varname:-}" ]]; then
    fl_info "using env-provided ${varname}=${!varname}"
  elif [[ "$ASSUME_YES" == "1" ]]; then
    printf -v "$varname" '%s' "$default"
    fl_info "auto-accepted ${varname}=${default}"
  else
    fl_ask "$varname" "$prompt" "$default"
  fi
}

prompt_secret() {
  local varname="$1" prompt="$2"
  if [[ -n "${!varname:-}" ]]; then
    fl_info "using env-provided ${varname} (hidden)"
  elif [[ "$FL_DRY_RUN" == "1" ]]; then
    printf -v "$varname" '%s' "dry-run-placeholder"
    fl_info "dry-run: using placeholder for ${varname}"
  elif [[ "$ASSUME_YES" == "1" ]]; then
    fl_die "Secret '${varname}' must be supplied via env var when using --yes." "Re-run with: ${varname}='...' benchbar install --yes"
  elif [[ ! -t 0 ]]; then
    # no terminal (an agent, a pipe): read would fail and end the run silently
    fl_die "Cannot ask for ${varname}: there is no terminal to type it in." \
      "Pass it in the environment: ${varname}='...' benchbar install, or run the install in a terminal"
  else
    fl_ask_secret "$varname" "$prompt"
  fi
}

fl_section "PROFILE"
fl_ok "Using ${FL_PROFILE_LABEL} (${FL_PROFILE})"
if [[ "$FL_PROFILE" == "v15-lts" ]]; then
  fl_info "This is the conservative default for a stable local Frappe/ERPNext setup."
  fl_info "Support window: through planned end of ${FL_SUPPORT_END}."
  fl_info "For v16 experiments only, run: ./01-install-bench-and-site.sh --profile v16-lts"
  fl_info "For custom branches/tags/commits, run: ./01-install-bench-and-site.sh --advanced"
else
  fl_warn "${FL_PROFILE} is ${FL_PROFILE_STATUS}; use it only when you intentionally want this version."
fi

if [[ "$ADVANCED" == "1" ]]; then
  fl_section "ADVANCED VERSION MODE"
  if [[ -n "$FRAPPE_COMMIT" || -n "$ERPNEXT_COMMIT" ]]; then
    fl_validate_custom_commit "$FRAPPE_COMMIT"
    fl_validate_custom_commit "$ERPNEXT_COMMIT"
  elif [[ "$ASSUME_YES" == "1" ]]; then
    FRAPPE_REF="${FRAPPE_REF:-$FL_FRAPPE_BRANCH}"
    ERPNEXT_REF="${ERPNEXT_REF:-$FL_ERPNEXT_BRANCH}"
  else
    printf '  1. Branch or tag\n  2. Specific commit\n'
    read -r -p "  Choose [1]: " advanced_choice
    advanced_choice="${advanced_choice:-1}"
    case "$advanced_choice" in
      1)
        fl_ask FRAPPE_REF "Frappe branch/tag" "$FL_FRAPPE_BRANCH"
        fl_ask ERPNEXT_REF "ERPNext branch/tag" "$FL_ERPNEXT_BRANCH"
        ;;
      2)
        fl_ask FRAPPE_COMMIT "Frappe commit hash" ""
        fl_validate_custom_commit "$FRAPPE_COMMIT"
        fl_ask ERPNEXT_COMMIT "ERPNext commit hash" ""
        fl_validate_custom_commit "$ERPNEXT_COMMIT"
        ;;
      *) fl_die "Unknown advanced mode: ${advanced_choice}" ;;
    esac
  fi
fi

if [[ "$CHECK_UPDATES" == "1" ]]; then
  fl_check_updates
fi

fl_platform_init
fl_section "PRECHECK"
fl_preflight_basics "$OFFLINE" "$FL_MIN_DISK_GB" "$HOME"
if fl_is_linux; then
  # uv's Python, fnm's Node and ~/.local/bin; the apt -dev packages put
  # headers and pkg-config files where the compiler looks
  LINUX_TOOLCHAIN_PATH="$(fl_linux_toolchain_path)"
  export PATH="${LINUX_TOOLCHAIN_PATH}:$PATH"
else
  export PATH="${FL_BREW_PREFIX}/opt/${FL_PYTHON_FORMULA}/bin:${FL_BREW_PREFIX}/opt/${FL_NODE_FORMULA}/bin:${FL_BREW_PREFIX}/opt/${FL_MARIADB_FORMULA}/bin:$HOME/.local/bin:$PATH"
  export LDFLAGS="-L${FL_BREW_PREFIX}/opt/openssl@3/lib -L${FL_BREW_PREFIX}/opt/libffi/lib -L${FL_BREW_PREFIX}/opt/zlib/lib"
  export CPPFLAGS="-I${FL_BREW_PREFIX}/opt/openssl@3/include -I${FL_BREW_PREFIX}/opt/libffi/include -I${FL_BREW_PREFIX}/opt/zlib/include"
  export PKG_CONFIG_PATH="${FL_BREW_PREFIX}/opt/openssl@3/lib/pkgconfig:${FL_BREW_PREFIX}/opt/libffi/lib/pkgconfig:${FL_BREW_PREFIX}/opt/zlib/lib/pkgconfig:${FL_BREW_PREFIX}/opt/mariadb-connector-c/lib/pkgconfig"
fi

if [[ "$OFFLINE" != "1" ]]; then
  if [[ -z "$FRAPPE_COMMIT" ]]; then
    fl_repo_ref_exists "https://github.com/frappe/frappe" "$FRAPPE_REF" || fl_die "Frappe ref not found: ${FRAPPE_REF}"
  fi
  if [[ -z "$ERPNEXT_COMMIT" ]]; then
    fl_repo_ref_exists "https://github.com/frappe/erpnext" "$ERPNEXT_REF" || fl_die "ERPNext ref not found: ${ERPNEXT_REF}"
  fi
else
  fl_warn "Offline mode: skipping remote branch/tag checks. Failures may happen later during git clone."
fi

if [[ "$FL_DRY_RUN" == "1" ]]; then
  for cmd in "$FL_PYTHON_BIN_NAME" node npm yarn mariadb redis-server wkhtmltopdf; do
    if command -v "$cmd" >/dev/null 2>&1; then
      fl_ok "${cmd} found"
    else
      if [[ -n "${BENCHBAR_PLAN_STEP1:-}" ]]; then
        fl_info "dry-run: ${cmd} is not installed yet; step 1 (${BENCHBAR_PLAN_STEP1}) will install it"
      else
        fl_warn "dry-run: ${cmd} not found; real install would stop here"
      fi
    fi
  done
  fl_info "dry-run: skipping service checks for mariadbd and redis-server"
else
  fl_require_cmd "$FL_PYTHON_BIN_NAME" "Run ./$(fl_phase00_script) --profile ${FL_TEAM_PROFILE:-$FL_PROFILE}"
  fl_require_cmd node "Run ./$(fl_phase00_script) --profile ${FL_TEAM_PROFILE:-$FL_PROFILE}"
  fl_require_cmd npm "Run ./$(fl_phase00_script) --profile ${FL_TEAM_PROFILE:-$FL_PROFILE}"
  fl_require_cmd yarn "Run ./$(fl_phase00_script) --profile ${FL_TEAM_PROFILE:-$FL_PROFILE}"
  fl_require_cmd mariadb "Run ./$(fl_phase00_script) --profile ${FL_TEAM_PROFILE:-$FL_PROFILE}"
  fl_require_cmd redis-server "Run ./$(fl_phase00_script) --profile ${FL_TEAM_PROFILE:-$FL_PROFILE}"
  if command -v wkhtmltopdf >/dev/null 2>&1; then
    fl_ok "wkhtmltopdf found"
  else
    fl_warn "wkhtmltopdf is not installed: the bench works, PDF printing does not. Run ./$(fl_phase00_script) to add it later."
  fi
  # the apt MariaDB on Linux is this install's own: no existing-server note
  if fl_port_listening 3306 && ! fl_is_linux && ! fl_mariadb_listener_is_own; then
    fl_mariadb_safe_mode_note
  fi
  # (on Linux the systemd unit counts too)
  fl_process_running mariadbd || { fl_is_linux && fl_brew_service_running mariadb; } || fl_die "mariadbd is not running." "$(fl_service_start_hint "${FL_MARIADB_FORMULA}")"
  # on macOS no Homebrew redis service runs (phase 00 does not start it): the bench's own Redis starts below
  if fl_is_linux; then
    fl_process_running redis-server || fl_brew_service_running redis || fl_die "redis-server is not running." "$(fl_service_start_hint redis)"
  fi
  fl_ok "system services are running"
fi

fl_section "INPUTS"
prompt_value BENCH_DIR "Bench directory" "${HOME}/frappe-bench"
case "$BENCH_DIR" in
  /*) ;;
  '~'|'~/'*) BENCH_DIR="${HOME}${BENCH_DIR#'~'}" ;;
  *) BENCH_DIR="${PWD}/${BENCH_DIR}" ;;
esac
BENCH_DIR="${BENCH_DIR%/}"
fl_bench_path_valid "$BENCH_DIR"
prompt_value SITE_NAME "Site name (lowercase, hostname-like)" "${FL_TEAM_SITE:-$(fl_default_site)}"
if ! [[ "$SITE_NAME" =~ ^[a-z0-9][a-z0-9.-]*$ ]]; then
  fl_die "Invalid site name: '${SITE_NAME}'." "Use lowercase letters, digits, '-' and '.' only."
fi
# a site folder with a "creating" marker is a cut short new-site, not a site: it
# needs the passwords, since the rerun cleans it up and makes the site again
SITE_EXISTS=0
[[ -d "${BENCH_DIR}/sites/${SITE_NAME}" && ! -f "$(fl_site_creating_marker "$BENCH_DIR" "$SITE_NAME")" ]] && SITE_EXISTS=1

TEAM_APPS=0
if [[ -n "$APPS" ]]; then
  fl_info "APPS overrides app bundle selection."
elif [[ -n "$FL_TEAM_PROFILE" && "${#FL_TEAM_APPS[@]}" -gt 0 ]]; then
  TEAM_APPS=1
  fl_info "apps from team profile ${FL_TEAM_PROFILE} (${FL_TEAM_PROFILE_FILE})"
  APP_BUNDLE="${APP_BUNDLE:-minimal}"
else
  [[ -n "$APP_BUNDLE" ]] || APP_BUNDLE="$FL_TEAM_BUNDLE"
  if [[ -z "$APP_BUNDLE" ]]; then
    if [[ "$ASSUME_YES" == "1" || ! -t 0 ]]; then
      APP_BUNDLE="minimal"
    else
      printf '\nInstall bundle:\n'
      fl_list_bundles
      printf '  %-14s %s\n' "custom" "Type apps manually"
      read -r -p "  Bundle [minimal]: " bundle_answer
      bundle_answer="${bundle_answer:-minimal}"
      if [[ "$bundle_answer" == "custom" ]]; then
        fl_ask APPS "Apps to install (space-separated)" "erpnext"
      else
        APP_BUNDLE="$bundle_answer"
      fi
    fi
  fi
fi
[[ -n "$APP_BUNDLE" ]] || APP_BUNDLE="minimal"

if [[ "$TEAM_APPS" == "1" ]]; then
  # the team profile's own list: its repos and branches, in its order,
  # without the repos git cannot read and the apps that require them
  [[ "$OFFLINE" == "1" ]] || fl_profile_install_skips
  apps_line=""
  for spec in "${FL_TEAM_APPS[@]}"; do
    [[ "$FL_PROFILE_SKIP" == *" ${spec%%|*} "* ]] || apps_line="${apps_line} ${spec%%|*}"
  done
  for note in ${FL_PROFILE_SKIP_NOTES[@]+"${FL_PROFILE_SKIP_NOTES[@]}"}; do fl_warn "skipping ${note}"; done
  [[ -n "${apps_line// /}" ]] || fl_die "No app of team profile ${FL_TEAM_PROFILE} can be read with your credentials." "benchbar profile check ${FL_TEAM_PROFILE} says why."
  fl_resolve_selected_apps "$FL_PROFILE" "$APP_BUNDLE" "$apps_line"
else
  fl_resolve_selected_apps "$FL_PROFILE" "$APP_BUNDLE" "$APPS"
fi

if [[ -n "$ERPNEXT_COMMIT" && " ${FL_SELECTED_APPS[*]} " != *" erpnext "* ]]; then
  fl_warn "an erpnext commit pin is set, but erpnext is not among the apps to install (${FL_SELECTED_APPS[*]}); the pin does nothing"
fi

CUSTOMIZED_SPECS=()
for spec in "${FL_INSTALL_SPECS[@]}"; do
  IFS='|' read -r app branch repo priority notes <<<"$spec"
  if [[ -z "$branch" ]]; then
    upper="$(printf '%s' "$app" | tr '[:lower:]-' '[:upper:]_')"
    env_branch_var="${upper}_BRANCH"
    env_url_var="${upper}_URL"
    if [[ -n "${!env_branch_var:-}" && -n "${!env_url_var:-}" ]]; then
      branch="${!env_branch_var}"
      repo="${!env_url_var}"
    elif [[ "$ASSUME_YES" == "1" ]]; then
      fl_die "Unknown app '${app}' in --yes mode." "Supply ${env_url_var}=... and ${env_branch_var}=..."
    else
      fl_warn "'${app}' is not in the app registry."
      fl_ask "$env_url_var" "git URL for '${app}'" ""
      fl_ask "$env_branch_var" "branch for '${app}'" "main"
      repo="${!env_url_var}"
      branch="${!env_branch_var}"
    fi
  fi
  CUSTOMIZED_SPECS+=("${app}|${branch}|${repo}|${priority}|${notes}")
done
FL_INSTALL_SPECS=("${CUSTOMIZED_SPECS[@]}")

if [[ "$OFFLINE" != "1" ]]; then
  fl_validate_app_refs_online
fi

if [[ "$SITE_EXISTS" == "1" ]]; then
  fl_info "site ${SITE_NAME} already exists: no passwords needed"
  MARIADB_ROOT_PASSWORD="${MARIADB_ROOT_PASSWORD:-}"
  ADMIN_PASSWORD="${ADMIN_PASSWORD:-}"
else
  # environment, then the Keychain (written by phase 00), then a prompt
  # exit 2, the documented "root password unknown" code, not a generic failure
  fl_mariadb_root_password_resolve || fl_die "MariaDB root password needed to create the site." \
    "Re-run with: MARIADB_ROOT_PASSWORD='...' $0 --yes, or run ./$(fl_phase00_script) once to store it in the ${FL_SECRET_STORE}." 2
  MARIADB_ROOT_PASSWORD="$FL_MARIADB_ROOT_PW"
  prompt_secret ADMIN_PASSWORD "Site admin password (Administrator login)"
fi

fl_section "PLAN"
PLAN_PYTHON="$FL_PYTHON_FORMULA"; PLAN_NODE="$FL_NODE_FORMULA"; PLAN_MARIADB="$FL_MARIADB_FORMULA"
if fl_is_linux; then
  PLAN_PYTHON="${FL_PYTHON_BIN_NAME} (uv)"; PLAN_NODE="${FL_NODE_MAJOR} (fnm)"; PLAN_MARIADB="mariadb-server ${FL_MARIADB_MAJOR_MINOR} (apt)"
fi
cat <<EOF
  Profile: ${FL_PROFILE}, Frappe ${FRAPPE_REF}, ERPNext ${ERPNEXT_REF}
  Bundle: ${APP_BUNDLE}
  Python: ${PLAN_PYTHON}
  Node: ${PLAN_NODE}
  MariaDB: ${PLAN_MARIADB}
  Bench directory: ${BENCH_DIR}
  Site: ${SITE_NAME}
  Apps: ${FL_SELECTED_APPS[*]}
EOF
if [[ -n "$FRAPPE_COMMIT" || -n "$ERPNEXT_COMMIT" ]]; then
  printf '  Commit pins: frappe=%s erpnext=%s\n' "${FRAPPE_COMMIT:-none}" "${ERPNEXT_COMMIT:-none}"
fi
if [[ -n "$FL_TEAM_PROFILE" ]]; then
  printf '  Team profile: %s (%s)\n' "$FL_TEAM_PROFILE" "$FL_TEAM_PROFILE_FILE"
fi
if [[ "${#FL_PROFILE_SKIP_NOTES[@]}" -gt 0 ]]; then
  printf '  Skipped apps: %s\n' "$(printf '%s, ' "${FL_PROFILE_SKIP_NOTES[@]}" | sed 's/, $//')"
fi

if [[ "$ASSUME_YES" != "1" && "$FL_DRY_RUN" != "1" ]]; then
  # exit 3, its own code: the caller (benchbar install) must not take a
  # cancel for a finished phase and go on to register a bench that is not there
  fl_confirm "Proceed?" || { fl_warn "Cancelled at the plan: no bench or site was created."; exit 3; }
fi

if [[ "$FL_DRY_RUN" != "1" && "$SITE_EXISTS" != "1" ]]; then
  fl_section "VERIFY DB CREDENTIALS"
  fl_mariadb_root_verify "$MARIADB_ROOT_PASSWORD" \
    || fl_die "MariaDB root password is wrong." "Ask the person who installed it for the right one (they can read the stored one in their own terminal with benchbar mariadb-password); MARIADB_ROOT_PASSWORD='...' overrides it."
  DB_CHARSET="$(fl_mariadb_server_charset "$MARIADB_ROOT_PASSWORD")"
  [[ "$DB_CHARSET" == "utf8mb4" ]] || fl_die "MariaDB character_set_server is '${DB_CHARSET}', expected 'utf8mb4'." "Run ./$(fl_phase00_script) again (it writes the utf8mb4 drop-in and restarts MariaDB)."
  fl_ok "MariaDB root password verified and charset is utf8mb4"
fi

fl_state_init
# per bench settings; the default bench changes only when there is none yet
# (or --make-default), so a second bench never takes over benchup
fl_bench_state_migrate "$(fl_state_get BENCH_DIR)"
fl_bstate_set_for "$BENCH_DIR" PROFILE "$FL_PROFILE"
[[ -z "$FL_TEAM_PROFILE" ]] || fl_bstate_set_for "$BENCH_DIR" TEAM_PROFILE "$FL_TEAM_PROFILE"
fl_bstate_set_for "$BENCH_DIR" APP_BUNDLE "$APP_BUNDLE"
fl_bstate_set_for "$BENCH_DIR" APPS "${FL_SELECTED_APPS[*]}"
fl_bstate_set_for "$BENCH_DIR" SITE_NAME "$SITE_NAME"
fl_bstate_set_for "$BENCH_DIR" MARIADB_FORMULA "$FL_MARIADB_FORMULA"

# bench init needs uv even when bench itself comes from pipx: said before pipx,
# bench and the init cost any time (a bench that is complete needs no init)
fl_bench_complete "$BENCH_DIR" || fl_bench_require_uv
fl_install_pipx_if_needed
fl_install_bench_if_needed
fl_bench_init_if_needed "$BENCH_DIR" "$FRAPPE_REF" "$(command -v "$FL_PYTHON_BIN_NAME")" "$REPAIR_BENCH" "$([[ -n "$FRAPPE_COMMIT" ]] && printf 1 || printf 0)"
# Frappe v15 imports pkg_resources: the env gets 'setuptools<70' now, as
# repair would give it, so a new bench starts with no doctor warning
if [[ "$(fl_profile_major)" == "15" && "$FL_DRY_RUN" != "1" && -x "$BENCH_DIR/env/bin/python" ]] \
   && ! "$BENCH_DIR/env/bin/python" -c 'import pkg_resources' >/dev/null 2>&1; then
  fl_bench_env_setuptools "$BENCH_DIR" || fl_die "could not install setuptools<70 into ${BENCH_DIR}/env (log: ${FL_LOG_FILE:-none})"
fi

# a pinned commit the clone does not reach stops the run here, before any build
if [[ -n "$FRAPPE_COMMIT" ]]; then
  fl_pin_app_commit "$BENCH_DIR" frappe "$FRAPPE_COMMIT" "$FRAPPE_REF"
fi

fl_section "GET APPS"
for spec in "${FL_INSTALL_SPECS[@]}"; do
  IFS='|' read -r app branch repo _priority _notes <<<"$spec"
  # a team profile may pin a commit; erpnext also by --erpnext-commit or the profile's erpnext_commit
  pin_commit=""
  for team_spec in ${FL_TEAM_APPS[@]+"${FL_TEAM_APPS[@]}"}; do
    [[ -n "$FL_TEAM_PROFILE" && "${team_spec%%|*}" == "$app" ]] && pin_commit="${team_spec##*|}"
  done
  [[ "$app" == "erpnext" && -n "$ERPNEXT_COMMIT" ]] && pin_commit="$ERPNEXT_COMMIT"
  if [[ -n "$pin_commit" ]]; then
    fl_get_app_if_needed "$BENCH_DIR" "$app" "$branch" "$repo" "$pin_commit" "1"
  else
    fl_get_app_if_needed "$BENCH_DIR" "$app" "$branch" "$repo" "" "0"
  fi
done

# one build after a pin, or after an earlier run that left it for later (a pinned
# clone is fetched without its first build, and a run can stop before this point)
if [[ "$FL_PINS_APPLIED" == "1" || -f "$(fl_needs_build_marker "$BENCH_DIR")" ]]; then
  fl_warn "Building the bench: assets were left for after the commit pins"
  fl_bench_run_long "bench setup requirements" "$BENCH_DIR" bench setup requirements
  fl_bench_run_long "bench build" "$BENCH_DIR" bench build
  [[ "$FL_DRY_RUN" == "1" ]] || rm -f "$(fl_needs_build_marker "$BENCH_DIR")"
fi

# the port block benchbar install chose (BENCHBAR_PORT_BLOCK, "web socketio
# queue cache"), written before the bench's Redis starts on bench's defaults
if [[ "${BENCHBAR_PORT_BLOCK:-}" =~ ^[0-9]+\ [0-9]+\ [0-9]+\ [0-9]+$ ]]; then
  read -r _pb_web _pb_sio _pb_queue _pb_cache <<<"$BENCHBAR_PORT_BLOCK"
  if [[ "$FL_DRY_RUN" == "1" ]]; then
    fl_info "dry-run: bench set-config -g the port block (web ${_pb_web}, socketio ${_pb_sio}, redis ${_pb_queue} and ${_pb_cache}) and bench setup redis"
  elif ! grep -Eq "\"webserver_port\"[[:space:]]*:[[:space:]]*${_pb_web}[,[:space:]]" "${BENCH_DIR}/sites/common_site_config.json" 2>/dev/null; then
    fl_bench_write_ports "$BENCH_DIR" "$_pb_web" "$_pb_sio" "$_pb_queue" "$_pb_cache" \
      || fl_die "could not write the port block with bench set-config (log: ${FL_LOG_FILE:-none})"
    fl_ok "ports: web ${_pb_web}, socketio ${_pb_sio}, redis ${_pb_queue} and ${_pb_cache}"
  fi
fi

# the bench's Redis runs for new-site and install-app (frappe v16 needs it)
fl_bench_redis_up "$BENCH_DIR"
trap 'fl_jsonl_section_exit "$?"; fl_bench_redis_down' EXIT
fl_new_site_if_needed "$BENCH_DIR" "$SITE_NAME" "$MARIADB_ROOT_PASSWORD" "$ADMIN_PASSWORD"
# used: nothing after the site needs it
unset ADMIN_PASSWORD

fl_section "INSTALL APPS ON SITE"
for spec in "${FL_INSTALL_SPECS[@]}"; do
  IFS='|' read -r app _branch _repo _priority _notes <<<"$spec"
  fl_install_app_if_needed "$BENCH_DIR" "$SITE_NAME" "$app"
done

fl_verify_site_health "$BENCH_DIR" "$SITE_NAME"

# only now, with the site verified: a failed install must not become the
# bench that benchup starts
fl_remember_default "$BENCH_DIR" || fl_info "the default bench stays $(fl_state_get BENCH_DIR); pass --make-default to benchbar install to change it"

fl_section "READY"
# the port the site will answer on: benchbar install passes the block it
# plans (--port-offset), else the bench's own config, else bench's default
READY_WEB_PORT="${BENCHBAR_WEB_PORT:-}"
if ! [[ "$READY_WEB_PORT" =~ ^[0-9]+$ ]]; then
  READY_WEB_PORT="$(sed -E -n 's/^[[:space:]]*"webserver_port"[[:space:]]*:[[:space:]]*([0-9]+).*/\1/p' "${BENCH_DIR}/sites/common_site_config.json" 2>/dev/null | awk 'NR==1' || true)"
fi
[[ "$READY_WEB_PORT" =~ ^[0-9]+$ ]] || READY_WEB_PORT=8000
if fl_is_linux; then
  # *.localhost needs no hosts line; any other name has to resolve by itself
  if ! fl_linux_hosts_resolves "$SITE_NAME"; then
    fl_warn "${SITE_NAME} does not resolve to this machine; add it to /etc/hosts yourself:"
    printf '  printf "127.0.0.1 %s\\n" | sudo tee -a /etc/hosts\n\n' "$SITE_NAME"
  fi
elif ! grep -qE "^[[:space:]]*127\.0\.0\.1[[:space:]]+(.*[[:space:]])?${SITE_NAME//./\\.}([[:space:]]|$)" "${FL_HOSTS_FILE:-/etc/hosts}" 2>/dev/null; then
  fl_warn "No /etc/hosts entry for ${SITE_NAME} yet; benchbar install (or repair) adds it, or run:"
  printf '  printf "127.0.0.1 %s\\n" | sudo tee -a /etc/hosts\n\n' "$SITE_NAME"
fi
for note in ${FL_PROFILE_SKIP_NOTES[@]+"${FL_PROFILE_SKIP_NOTES[@]}"}; do
  fl_warn "skipped ${note}; once git can read it: benchbar app add ${note%% *} --bench-dir ${BENCH_DIR}"
done
cat <<EOF
Run in the background (recommended):
  ${FL_SELF} service --bench-dir ${BENCH_DIR}
  benchup

Or in the foreground:
  cd ${BENCH_DIR} && bench start

Open:
  http://${SITE_NAME}:${READY_WEB_PORT}

Login:
  Administrator / <password you entered>
EOF
