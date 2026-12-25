#!/usr/bin/env bash
#
# 00-mac-system-deps.sh
#
# Phase 0 for local Frappe/ERPNext development on macOS.
# Installs and verifies profile-driven system dependencies.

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
# shellcheck source=lib/frappe-local/templates.sh
. "${SCRIPT_DIR}/lib/frappe-local/templates.sh"
# shellcheck source=lib/frappe-local/shellrc.sh
. "${SCRIPT_DIR}/lib/frappe-local/shellrc.sh"
# shellcheck source=lib/frappe-local/sudo.sh
. "${SCRIPT_DIR}/lib/frappe-local/sudo.sh"
# shellcheck source=lib/frappe-local/mariadb.sh
. "${SCRIPT_DIR}/lib/frappe-local/mariadb.sh"
# shellcheck source=lib/frappe-local/wkhtmltopdf.sh
. "${SCRIPT_DIR}/lib/frappe-local/wkhtmltopdf.sh"
fl_platform_load
trap fl_on_error ERR
fl_signal_traps_install
# the last section of a --json install ends with the script (done, warning
# for the exit code 2 of pending manual steps, else failed)
trap 'fl_jsonl_section_exit "$?"; fl_sudo_end' EXIT

PROFILE="${PROFILE:-}"
LIST_PROFILES=0
CHECK_UPDATES=0
# --offline, OFFLINE=1 or BENCHBAR_OFFLINE=1: no remote checks
OFFLINE="${OFFLINE:-0}"; [[ "${BENCHBAR_OFFLINE:-0}" == "1" ]] && OFFLINE=1
DRY_RUN=0
PENDING_STEPS=()
# --yes is a flag, never a value left in the environment
FL_ASSUME_YES=0

usage() {
  cat <<EOF
Usage: ./00-mac-system-deps.sh [options]

Recommended:
  ./00-mac-system-deps.sh
  ./00-mac-system-deps.sh --profile v15-lts
  ./00-mac-system-deps.sh --list-profiles

Recovery:
  ./00-mac-system-deps.sh --dry-run

Exit codes:
  0  everything is installed and configured
  2  manual steps remain (they are printed at the end)

Environment:
  MARIADB_ROOT_PASSWORD   Password to set (fresh MariaDB) or to verify (existing one).
                          Otherwise a strong one is generated. It is kept in the Keychain.

Options:
  -y, --yes            Do not ask; confirmations are accepted (sudo still asks for its password)
  --profile VALUE      Use release profile (default: v15-lts)
  --list-profiles      Print known profiles and exit
  --check-updates      Check remote Frappe/ERPNext version branches
  --offline            Skip network checks and use cached update info
  --dry-run            Print mutating commands without running them
  -h, --help           Show this help
EOF
}

while [[ "$#" -gt 0 ]]; do
  case "$1" in
    -y|--yes) FL_ASSUME_YES=1; shift ;;
    --profile) PROFILE="${2:-}"; shift 2 ;;
    --list-profiles) LIST_PROFILES=1; shift ;;
    --check-updates) CHECK_UPDATES=1; shift ;;
    --offline) OFFLINE=1; shift ;;
    --dry-run) DRY_RUN=1; FL_DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) fl_die "Unknown argument: $1" "Use --help for usage." ;;
  esac
done
export FL_DRY_RUN
fl_profile_data_prime
# the root password is read here (fl_mariadb_root_setup) and must not reach
# brew, npm or the formulae's own scripts
fl_secrets_fd_take
export -n MARIADB_ROOT_PASSWORD ADMIN_PASSWORD

if [[ "$LIST_PROFILES" == "1" ]]; then
  fl_list_profiles
  exit 0
fi

[[ -n "$PROFILE" ]] || PROFILE="$(fl_default_profile)"
fl_load_profile "$PROFILE"
fl_mariadb_prefer_running

fl_section "PROFILE"
fl_ok "Using ${FL_PROFILE_LABEL} (${FL_PROFILE})"
if [[ "$FL_PROFILE" == "v15-lts" ]]; then
  fl_info "Conservative default for a stable local Frappe/ERPNext setup."
  fl_info "Support window: through planned end of ${FL_SUPPORT_END}."
else
  fl_warn "${FL_PROFILE} is ${FL_PROFILE_STATUS}; use only for explicit migration work."
fi

if [[ "$CHECK_UPDATES" == "1" ]]; then
  fl_check_updates
fi

fl_platform_init
# the profile's keg only formulae first on PATH, as phase 01 does: npm and
# yarn start with "#!/usr/bin/env node", and a shell without the helper
# block (a fresh Mac, or the BenchBar app) has no node@NN on PATH
export PATH="${FL_BREW_PREFIX}/opt/${FL_PYTHON_FORMULA}/bin:${FL_BREW_PREFIX}/opt/${FL_NODE_FORMULA}/bin:${FL_BREW_PREFIX}/opt/${FL_MARIADB_FORMULA}/bin:$PATH"

add_pending() { PENDING_STEPS+=("$1"); }

fl_section "SYSTEM"
fl_preflight_basics "$OFFLINE" "$FL_MIN_DISK_GB" "$HOME"
MACOS_VERSION="$(sw_vers | awk -F':[[:space:]]*' '$1 == "ProductVersion" { print $2 }')"
fl_ok "macOS detected (${MACOS_VERSION})"
if [[ "$FL_ARCH" != "arm64" ]]; then
  fl_warn "Architecture is ${FL_ARCH}, an Intel Mac: the CLI supports it (Homebrew in ${FL_BREW_PREFIX}), but it is not checked on real hardware and the BenchBar app is Apple Silicon only."
else
  fl_ok "Apple Silicon (${FL_ARCH})"
fi

if xcode-select -p >/dev/null 2>&1; then
  fl_ok "Xcode Command Line Tools at $(xcode-select -p)"
elif [[ "$FL_DRY_RUN" == "1" ]]; then
  fl_warn "Xcode CLT not found; dry-run would launch xcode-select --install."
else
  fl_warn "Xcode CLT not found; launching installer."
  xcode-select --install || true
  fl_die "Xcode CLT install was launched." "Complete the GUI installer, then re-run this script."
fi
fl_ok "Homebrew $(brew --version | awk 'NR==1' | awk '{print $2}') at ${FL_BREW_PREFIX}"

fl_section "PLAN"
[[ "$FL_MARIADB_SOURCE" == "running" ]] && fl_info "MariaDB: using the ${FL_MARIADB_FORMULA} server already running on 3306 (inside ${FL_PROFILE}'s range ${FL_MARIADB_MIN} to ${FL_MARIADB_MAX})"
cat <<EOF
  Profile: ${FL_PROFILE}, Frappe ${FL_FRAPPE_BRANCH}, ERPNext ${FL_ERPNEXT_BRANCH}
  Python:  ${FL_PYTHON_FORMULA} (${FL_PYTHON_BIN_NAME})
  Node:    ${FL_NODE_FORMULA}
  MariaDB: ${FL_MARIADB_FORMULA}
  Redis:   redis
EOF

for formula in "$FL_PYTHON_FORMULA" "$FL_NODE_FORMULA" "$FL_MARIADB_FORMULA"; do
  fl_brew_formula_available "$formula" || fl_die "Homebrew formula unavailable: ${formula}" "The selected profile may be newer than this script's Homebrew mapping. Run --profile v15-lts or update config/release-profiles.tsv after verifying Frappe docs."
done

if [[ "$FL_DRY_RUN" == "1" ]]; then
  fl_section "DRY RUN"
  fl_run brew install "$FL_PYTHON_FORMULA"
  fl_uv_on_path || fl_run brew install uv
  fl_run brew install "$FL_NODE_FORMULA"
  fl_run brew install "$FL_MARIADB_FORMULA"
  fl_run brew install redis
  fl_run brew install openssl@3
  fl_run brew install libffi
  fl_run brew install zlib
  fl_run brew install pkgconf
  fl_run brew install mariadb-connector-c
  exit 0
fi

fl_section "PYTHON"
fl_brew_ensure "$FL_PYTHON_FORMULA"
PY_BIN="$(fl_python_bin)"
[[ -x "$PY_BIN" ]] || PY_BIN="$(command -v "$FL_PYTHON_BIN_NAME" || true)"
[[ -n "$PY_BIN" && -x "$PY_BIN" ]] || fl_die "${FL_PYTHON_BIN_NAME} not found after brew install." "Try: brew reinstall ${FL_PYTHON_FORMULA}"
PY_VERSION="$("$PY_BIN" --version 2>&1 | awk '{print $2}')"
case "$PY_VERSION" in
  ${FL_PYTHON_BIN_NAME#python}.*) fl_ok "${FL_PYTHON_BIN_NAME} - ${PY_VERSION} at ${PY_BIN}" ;;
  *) fl_die "Expected ${FL_PYTHON_BIN_NAME}, got ${PY_VERSION} at ${PY_BIN}." ;;
esac
"$PY_BIN" -m pip --version >/dev/null 2>&1 || fl_die "pip not available for ${FL_PYTHON_BIN_NAME}."
"$PY_BIN" -c 'import venv' >/dev/null 2>&1 || fl_die "venv module missing for ${FL_PYTHON_BIN_NAME}."
fl_ok "pip and venv available"

fl_section "UV"
# bench init makes the bench's env with "uv venv", whoever installed bench
# itself (frappe-bench 5.31, issue 112). A uv that is there already, from
# any installer, is the one used.
if fl_uv_on_path; then
  fl_ok "uv at $(command -v uv)"
else
  fl_brew_ensure uv
  fl_uv_on_path || fl_die "uv not found after brew install uv." "Try: brew reinstall uv"
  fl_ok "uv installed at $(command -v uv)"
fi

fl_section "NODE"
fl_brew_ensure "$FL_NODE_FORMULA"
NODE_BIN="$(fl_node_bin)"
NPM_BIN="$(fl_npm_bin)"
[[ -x "$NODE_BIN" ]] || fl_die "${FL_NODE_FORMULA} binary not found at ${NODE_BIN}." "Try: brew reinstall ${FL_NODE_FORMULA}"
NODE_VERSION="$("$NODE_BIN" --version)"
case "$NODE_VERSION" in
  v${FL_NODE_MAJOR}.*) fl_ok "node - ${NODE_VERSION} at ${NODE_BIN}" ;;
  *) fl_die "Expected Node v${FL_NODE_MAJOR}.x but got ${NODE_VERSION}." ;;
esac
NPM_VERSION="$("$NPM_BIN" --version)"
fl_ok "npm - ${NPM_VERSION} at ${NPM_BIN}"
NPM_GLOBALS="$("$NPM_BIN" ls -g --depth=0 2>/dev/null || true)"
if [[ "$NPM_GLOBALS" == *' yarn@'* ]]; then
  fl_info "yarn already globally installed under ${FL_NODE_FORMULA}"
else
  fl_run "$NPM_BIN" install -g "yarn@${FL_PIN_YARN}"
fi
YARN_BIN="$(fl_formula_prefix "$FL_NODE_FORMULA")/bin/yarn"
[[ -x "$YARN_BIN" ]] || YARN_BIN="$(command -v yarn || true)"
[[ -n "$YARN_BIN" && -x "$YARN_BIN" ]] || fl_die "yarn not found after install."
YARN_VERSION="$("$YARN_BIN" --version)"
fl_ok "yarn - ${YARN_VERSION} at ${YARN_BIN}"

fl_section "DATABASE"
fl_brew_ensure "$FL_MARIADB_FORMULA"
if fl_port_listening 3306 && ! fl_mariadb_listener_is_own; then
  fl_mariadb_safe_mode_note
fi
MARIADB_BIN="$(fl_mariadb_bin)"
[[ -x "$MARIADB_BIN" ]] || MARIADB_BIN="$(command -v mariadb || true)"
[[ -n "$MARIADB_BIN" && -x "$MARIADB_BIN" ]] || fl_die "mariadb client not found." "Try: brew reinstall ${FL_MARIADB_FORMULA}"
MARIADB_VERSION_LINE="$("$MARIADB_BIN" --version 2>&1 | awk 'NR==1')"
MARIADB_DISTRIB="$(printf '%s\n' "$MARIADB_VERSION_LINE" | fl_parse_mariadb_version | awk 'NR==1')"
[[ -n "$MARIADB_DISTRIB" ]] || fl_die "Could not parse MariaDB version from: ${MARIADB_VERSION_LINE}"
case "$MARIADB_DISTRIB" in
  ${FL_MARIADB_MAJOR_MINOR}.*) fl_ok "mariadb - ${MARIADB_DISTRIB} at ${MARIADB_BIN}" ;;
  *) fl_die "Expected MariaDB ${FL_MARIADB_MAJOR_MINOR}.x but got ${MARIADB_DISTRIB}." ;;
esac
fl_ensure_service_started "$FL_MARIADB_FORMULA" "mariadbd"

MARIADB_DATA_DIR="${FL_BREW_PREFIX}/var/mysql"
if [[ -f "${MARIADB_DATA_DIR}/mariadb_upgrade_info" ]]; then
  DATA_DIR_VER="$(tr -d '\0' < "${MARIADB_DATA_DIR}/mariadb_upgrade_info" | awk 'NR==1')"
  DATA_DIR_VER="${DATA_DIR_VER%%-*}"
  DATA_DIR_MAJOR_MINOR="$(printf '%s\n' "$DATA_DIR_VER" | awk -F. '{print $1 "." $2}')"
  if [[ "$DATA_DIR_MAJOR_MINOR" == "$FL_MARIADB_MAJOR_MINOR" ]]; then
    fl_ok "data dir version matches selected profile (${DATA_DIR_VER})"
  else
    fl_warn "data dir was initialized by ${DATA_DIR_VER} but profile expects ${FL_MARIADB_MAJOR_MINOR}."
    fl_warn "Move ${MARIADB_DATA_DIR} aside and re-init before using this profile."
  fi
fi

root_setup_code=0
if fl_mariadb_root_setup; then root_setup_code=0; else root_setup_code=$?; fi
case "$root_setup_code" in
  0) ;;
  2) add_pending "MARIADB_PASSWORD" ;;
  *) fl_die "Could not set up the MariaDB root password." ;;
esac

UTF8_CNF_PATH="$(fl_mariadb_utf8_dropin_path)"
if [[ "$(fl_template_status "$UTF8_CNF_PATH" "$(fl_template_render mariadb-frappe.cnf)")" == "current" ]]; then
  fl_ok "frappe.cnf utf8mb4 config present at ${UTF8_CNF_PATH}"
else
  fl_warn "utf8mb4 config missing or outdated at ${UTF8_CNF_PATH}; writing it"
  fl_mariadb_dropin_apply mariadb-frappe.cnf "$UTF8_CNF_PATH"
  if [[ "$FL_DRY_RUN" == "1" ]]; then
    fl_info "dry-run: brew services restart ${FL_MARIADB_FORMULA}"
  else
    fl_mariadb_restart_if_running || true
  fi
fi

fl_section "REDIS"
fl_brew_ensure redis
REDIS_BIN="$(command -v redis-server || true)"
[[ -n "$REDIS_BIN" && -x "$REDIS_BIN" ]] || REDIS_BIN="${FL_BREW_PREFIX}/opt/redis/bin/redis-server"
[[ -x "$REDIS_BIN" ]] || fl_die "redis-server not found." "Try: brew reinstall redis"
REDIS_VERSION="$("$REDIS_BIN" --version | sed -n 's/.*v=\([0-9.]*\).*/\1/p')"
fl_ok "redis-server - ${REDIS_VERSION:-unknown} at ${REDIS_BIN}"
# Homebrew's own redis service is not started: each bench runs its own Redis on its own ports (11000 and
# 13000 by default), and a service on 6379 that nothing uses is what doctor's redis_6379 check warns about
fl_info "Homebrew's redis service is not started: each bench runs its own Redis"

fl_section "PDF"
# ok | skipped (declined on purpose, return 2) | failed (download, checksum,
# installer). PDFs are optional either way, but a failure is said out loud
# and listed at the end instead of looking like a choice.
# BENCHBAR_PDF_STEP (from benchbar install, which runs the sudo steps first):
# the package was skipped or failed there, or its dry-run plan was shown;
# say so without asking (or printing the plan) again.
WKHTML_STATE=ok
if [[ -n "${BENCHBAR_PDF_STEP:-}" && "$(fl_wkhtmltopdf_state)" != "patched" ]]; then
  WKHTML_STATE="$BENCHBAR_PDF_STEP"
  case "$WKHTML_STATE" in
    dry-run) WKHTML_STATE=ok; fl_info "dry-run: the wkhtmltopdf plan is above (benchbar install showed it)" ;;
    skipped) fl_warn "wkhtmltopdf was skipped above (benchbar install asked already): PDFs will not work until it is installed" ;;
    *) WKHTML_STATE=failed; fl_warn "the wkhtmltopdf install failed above (see benchbar install's output); the bench works, PDF printing does not"; fl_fix "${FL_SELF} repair"; add_pending "WKHTMLTOPDF_FAILED" ;;
  esac
elif fl_wkhtmltopdf_ensure; then WKHTML_STATE=ok; else
  case "$?" in 2) WKHTML_STATE=skipped ;; *) WKHTML_STATE=failed; add_pending "WKHTMLTOPDF_FAILED" ;; esac
fi
# the package was the only step that runs as root: nothing after this (brew,
# the shell block) may find a cached sudo credential
fl_sudo_drop

fl_section "BUILD DEPS"
for formula in openssl@3 libffi zlib $FL_BUILD_FORMULAE; do
  fl_brew_ensure "$formula"
  fl_ok "$formula - $(brew list --versions "$formula" | awk 'NR==1')"
done

fl_section "SHELL CONFIG"
ZSHRC="$(fl_rc_file)"
HELPER_BLOCK="$(fl_rc_helpers_render "${FL_TEAM_PROFILE:-$FL_PROFILE}" "$FL_SELF")"
# a shell that reads no block of ours (nushell and the like) gets no file
RC_STATUS=none
[[ -z "$ZSHRC" ]] || RC_STATUS="$(fl_rc_block_status "$ZSHRC" "$HELPER_BLOCK")"
case "$RC_STATUS" in
  none)
    fl_ok "no shell helper block: ${SHELL##*/} cannot read one; use ${FL_SELF} up, down, restart, status and logs"
    ;;
  current)
    fl_ok "${ZSHRC} has the benchbar block (profile exports and bench helpers)"
    ;;
  outdated|broken)
    # its PATH follows the default bench, which only benchbar service and
    # repair know; this phase must not switch it to another profile
    fl_ok "${ZSHRC} has the benchbar block; benchbar service or repair keeps it current"
    ;;
  *)
    fl_warn "${ZSHRC} needs the benchbar block; writing it (profile exports and bench helpers)"
    fl_rc_block_write "$ZSHRC" "$HELPER_BLOCK"
    if [[ "$FL_DRY_RUN" != "1" ]]; then
      fl_ok "wrote the benchbar block to ${ZSHRC}"
      add_pending "SOURCE_RC"
    fi
    ;;
esac

fl_section "SUMMARY"
printf '%-22s %-22s %s\n' "DEP" "VERSION" "PATH"
printf '%-22s %-22s %s\n' "----" "-------" "----"
printf '%-22s %-22s %s\n' "profile" "$FL_PROFILE" "$FL_PROFILE_LABEL"
printf '%-22s %-22s %s\n' "$FL_PYTHON_BIN_NAME" "$PY_VERSION" "$PY_BIN"
printf '%-22s %-22s %s\n' "node" "$NODE_VERSION" "$NODE_BIN"
printf '%-22s %-22s %s\n' "$FL_MARIADB_FORMULA" "$MARIADB_DISTRIB" "$MARIADB_BIN"
printf '%-22s %-22s %s\n' "redis-server" "${REDIS_VERSION:-?}" "$REDIS_BIN"
case "$WKHTML_STATE" in
  ok) printf '%-22s %-22s %s\n' "wkhtmltopdf" "$("$(fl_wkhtmltopdf_bin)" --version 2>/dev/null | awk 'NR==1' | awk '{print $2}')" "$(fl_wkhtmltopdf_bin)" ;;
  skipped) printf '%-22s %-22s %s\n' "wkhtmltopdf" "skipped" "PDFs will not work until it is installed" ;;
  *) printf '%-22s %-22s %s\n' "wkhtmltopdf" "FAILED" "the install did not succeed; see the step below" ;;
esac

if (( ${#PENDING_STEPS[@]} == 0 )); then
  fl_section "READY"
  printf '\n%sAll dependencies are configured.%s Next: ./01-install-bench-and-site.sh\n\n' "$FL_GREEN$FL_BOLD" "$FL_RESET"
  exit 0
fi

fl_section "PENDING MANUAL STEPS"
step_n=0
for step in "${PENDING_STEPS[@]}"; do
  step_n=$((step_n + 1))
  case "$step" in
    SOURCE_RC)
      cat <<EOF
${step_n}) Load the new shell block into this terminal (or open a new one):

   source ${ZSHRC}

EOF
      ;;
    WKHTMLTOPDF_FAILED)
      cat <<EOF
${step_n}) The wkhtmltopdf install failed (not skipped): a download, checksum or
   installer error is printed above. The bench works without it, PDF printing
   does not. Run this again to retry, or install the package by hand:

   https://github.com/wkhtmltopdf/packaging/releases   (0.12.6-2, macos-cocoa.pkg)
   ${FL_SELF} repair                         (retries the download and install)

EOF
      ;;
    MARIADB_PASSWORD)
      cat <<EOF
${step_n}) MariaDB root already has a password, and neither the environment nor the
   Keychain knows it. Run this once with the password (it is verified, then saved
   to the Keychain and never asked again):

   MARIADB_ROOT_PASSWORD='the password' ${FL_SELF} install

   Or run ${FL_SELF} install without --yes and type it when asked.
   Forgotten? Reset it (this keeps the databases):
     brew services stop ${FL_MARIADB_FORMULA}
     ${FL_BREW_PREFIX}/opt/${FL_MARIADB_FORMULA}/bin/mariadbd-safe --skip-grant-tables --skip-networking &
     mariadb -u root -e "FLUSH PRIVILEGES; ALTER USER 'root'@'localhost' IDENTIFIED VIA mysql_native_password USING PASSWORD('new-password');"
     kill %1; brew services start ${FL_MARIADB_FORMULA}

EOF
      ;;
  esac
done

printf '%sAfter completing the above, re-run this script to verify.%s\n\n' "$FL_YELLOW$FL_BOLD" "$FL_RESET"
# "source the rc file" and a failed optional PDF tool do not block the next phase
only_soft=1
for step in "${PENDING_STEPS[@]}"; do
  case "$step" in SOURCE_RC|WKHTMLTOPDF_FAILED) ;; *) only_soft=0 ;; esac
done
[[ "$only_soft" == "1" ]] && exit 0
exit 2
