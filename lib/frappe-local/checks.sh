#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are shared with the other lib files
#
# checks.sh: every doctor check as a function chk_<name>. A check never
# changes anything. It sets:
#   CHK_STATUS  ok | warn | fail
#   CHK_MSG     one line for humans
#   CHK_FIX     the exact command a human would run (may be empty)
#   CHK_ACTION  the repair action id that fixes it (may be empty)
#
# Groups (used by "benchbar service" versus "benchbar repair"):
#   system, bench, service, site

FL_CHECK_ORDER="brew formula_dates python_leaves mariadb_bind mariadb_utf8 pdf_engine redis_6379 cleanmymac mole app_copies full_disk_access env_python env_setuptools bench_version toolchain_node toolchain_yarn toolchain_uv mariadb_version toolchain_pkgconfig socketio assets apps_txt app_branch_policy app_update_pending app_add_pending dependency_behind apps_behind lock_parse lock_drift profile_outdated logs kept_backups bench_path honcho honcho_setuptools procfile bench_listen runner agent runner_heartbeat fork_safety scheduler stop_flag low_ram_autostart helpers cli_link cli_duplicate legacy_agents dead_agents hosts port_clash share_scheduler orphans ping site_not_served"
FL_LOG_WARN_MB="${FL_LOG_WARN_MB:-50}"
# doctor --quick leaves these out: they start brew, python, node, bench, git
# or ask the site, which takes seconds each; the JSON names them (skipped_checks)
FL_QUICK_SKIP="brew formula_dates python_leaves pdf_engine app_copies env_python env_setuptools bench_version toolchain_node toolchain_yarn mariadb_version toolchain_pkgconfig socketio dependency_behind apps_behind ping"
# FL_HOSTS_FILE, the file sudo writes, is set in sites.sh, which every start loads

# port_block only exists while a plan moves this bench's ports
# (FL_PORT_TARGET, set by fl_ports_plan); doctor never shows it.
chk_port_block() {
  if [[ -n "${FL_PORT_TARGET:-}" && "$FL_PORT_TARGET" != "$(fl_port_offset_current)" ]]; then
    chk__set warn "ports move to block ${FL_PORT_TARGET}: $(fl_port_block "$FL_PORT_TARGET" | tr ' ' '/')" "$(fl_fix_cmd "$FL_SELF" service --port-offset "$FL_PORT_TARGET" --bench-dir "$FL_BENCH_DIR")" port_block
  else
    chk__set ok "ports stay ${FL_WEB_PORT}/${FL_SOCKETIO_PORT}/${FL_REDIS_QUEUE_PORT}/${FL_REDIS_CACHE_PORT}"
  fi
}

fl_check_group() {
  case "$1" in
    brew|formula_dates|python_leaves|mariadb_bind|mariadb_utf8|pdf_engine|redis_6379|cleanmymac|mole|app_copies|full_disk_access|wsl_time_sync) printf 'system' ;;
    env_python|env_setuptools|bench_version|toolchain_*|socketio|assets|apps_txt|app_branch_policy|app_update_pending|app_add_pending|dependency_behind|apps_behind|lock_parse|lock_drift|logs) printf 'bench' ;;
    profile_outdated|kept_backups) printf 'bench' ;;
    ping|site_not_served) printf 'site' ;;
    *) printf 'service' ;;
  esac
}

fl_check_label() {
  # Linux names three checks differently; the ids stay
  if fl_is_linux; then
    case "$1" in
      brew) printf 'System packages'; return 0 ;;
      agent) printf 'systemd unit'; return 0 ;;
      hosts) printf 'Site name resolves'; return 0 ;;
    esac
  fi
  case "$1" in
    brew) printf 'Homebrew formulae' ;;
    python_leaves) printf 'Python formula' ;;
    env_python) printf 'Bench env' ;;
    bench_version) printf 'bench command' ;;
    socketio) printf 'socket.io module' ;;
    assets) printf 'Built assets' ;;
    honcho) printf 'honcho' ;;
    procfile) printf 'Procfile.lean' ;;
    bench_listen) printf 'Listen address' ;;
    runner) printf 'Runner script' ;;
    agent) printf 'launchd agent' ;;
    runner_heartbeat) printf 'Runner heartbeat' ;;
    stop_flag) printf 'Stop flag' ;;
    helpers) printf 'Shell helpers' ;;
    cli_link) printf 'benchbar on PATH' ;;
    cli_duplicate) printf 'Second CLI' ;;
    app_copies) printf 'BenchBar.app copies' ;;
    legacy_agents) printf 'Legacy agents' ;;
    dead_agents) printf 'Agents without a runner' ;;
    mariadb_bind) printf 'MariaDB bind address' ;;
    mariadb_utf8) printf 'MariaDB utf8mb4' ;;
    pdf_engine) printf 'PDF engine' ;;
    redis_6379) printf 'Homebrew redis' ;;
    ping) printf 'Site ping' ;;
    site_not_served) printf 'Sites served' ;;
    hosts) printf '/etc/hosts entry' ;;
    logs) printf 'Log sizes' ;;
    kept_backups) printf 'Kept older backups' ;;
    bench_path) printf 'Bench path' ;;
    cleanmymac) printf 'CleanMyMac' ;;
    mole) printf 'Mole' ;;
    wsl_time_sync) printf 'WSL time sync' ;;
    port_clash) printf 'Port clash' ;;
    share_scheduler) printf 'Share scheduler pause' ;;
    port_block) printf 'Port block' ;;
    scheduler) printf 'Scheduler' ;;
    low_ram_autostart) printf 'Low RAM at login' ;;
    full_disk_access) printf 'Full Disk Access' ;;
    toolchain_node) printf 'Node' ;;
    formula_dates) printf 'Formula lifecycle' ;;
    env_setuptools) printf 'env setuptools' ;;
    toolchain_yarn) printf 'yarn' ;;
    toolchain_uv) printf 'uv' ;;
    mariadb_version) printf 'MariaDB server' ;;
    toolchain_pkgconfig) printf 'pkg-config' ;;
    honcho_setuptools) printf 'honcho imports' ;;
    fork_safety) printf 'Fork safety env' ;;
    orphans) printf 'Stale processes' ;;
    apps_txt) printf 'Apps in apps.txt' ;;
    app_branch_policy) printf 'App branches' ;;
    app_update_pending) printf 'Unfinished app updates' ;;
    app_add_pending) printf 'Unfinished app adds' ;;
    dependency_behind) printf 'Dependencies of focus apps' ;;
    apps_behind) printf 'Other apps' ;;
    lock_parse) printf 'benchbar.toml' ;;
    lock_drift) printf 'Lockfile drift' ;;
    profile_outdated) printf 'Team profile subscription' ;;
    *) printf '%s' "$1" ;;
  esac
}

chk__set() { CHK_STATUS="$1"; CHK_MSG="$2"; CHK_FIX="${3:-}"; CHK_ACTION="${4:-}"; }
# chk__q VALUE: VALUE quoted for the shell, for a fix command (a bench path with a space or an
# apostrophe, an app or branch name from a repo): a fix is text an agent may run
chk__q() { printf '%q' "$1"; }

# fl_brew_cellar_v VAR: Homebrew's Cellar folder (what "brew --prefix" says,
# plus /Cellar, read from where the brew on PATH lives: no program), or
# nothing when it is not there. brew's own answers about what is installed come
# from the folders of the Cellar, so reading them is the same answer for the
# time of one brew start.
fl_brew_cellar_v() {
  local __b __c=""
  __b="$(command -v brew 2>/dev/null)" || __b=""
  if [[ "$__b" == */bin/brew && -d "${__b%/bin/brew}/Cellar" ]]; then __c="${__b%/bin/brew}/Cellar"; fi
  printf -v "$1" '%s' "$__c"
}

# fl_brew_has FORMULA: FORMULA is installed: a version folder in its Cellar
# folder. Without a Cellar (a test's brew) one "brew list --formula
# --versions" for every formula, kept for the doctor run (facts.sh).
fl_brew_has() {
  local list cellar d
  fl_brew_cellar_v cellar
  if [[ -n "$cellar" ]]; then
    for d in "${cellar}/${1}"/*/; do [[ -d "$d" ]] && return 0; done
    return 1
  fi
  fl_memo_v list brew-versions brew list --formula --versions || true
  [[ $'\n'"$list" == *$'\n'"$1 "* ]]
}

# fl_brew_on_request FORMULA: FORMULA was installed on request, not as a
# dependency (brew list --installed-on-request): the receipt of its newest
# version says so. Without a Cellar, brew's own list.
fl_brew_on_request() {
  local cellar d r="" receipt requested
  fl_brew_cellar_v cellar
  if [[ -n "$cellar" ]]; then
    for d in "${cellar}/${1}"/*/INSTALL_RECEIPT.json; do [[ -f "$d" ]] && r="$d"; done
    [[ -n "$r" ]] || return 1
    IFS= read -r -d '' receipt <"$r" || true
    [[ "$receipt" =~ \"installed_on_request\":[[:space:]]*true ]]
    return
  fi
  fl_memo_v requested brew-on-request brew list --formula --installed-on-request || true
  fl_has_line "$requested" "$1"
}

chk_brew() {
  local missing="" f
  command -v brew >/dev/null 2>&1 || { chk__set fail "Homebrew is not installed" "Install from https://brew.sh"; return 0; }
  for f in "$FL_PYTHON_FORMULA" "$FL_NODE_FORMULA" "$FL_MARIADB_FORMULA" redis; do
    fl_brew_has "$f" || missing="${missing} ${f}"
  done
  if [[ "$missing" == " ${FL_NODE_FORMULA}" ]]; then
    # only the Node formula: a profile that moved to a newer Node (v15-lts
    # from node@22 to node@24); repair installs it, the old one stays
    if [[ -d "${FL_BENCH_DIR}/apps/frappe" ]]; then
      chk__set fail "missing formula: ${FL_NODE_FORMULA} (the profile's Node moved; the bench still runs on the old one)" "${FL_SELF} repair" node_install
    else
      # no bench yet (a fresh install): there is no old Node to run on
      chk__set fail "missing formula: ${FL_NODE_FORMULA}" "${FL_SELF} repair" node_install
    fi
    return 0
  fi
  if [[ -n "$missing" ]]; then
    chk__set fail "missing formulae:${missing}" "${FL_SELF_DIR}/00-mac-system-deps.sh --profile ${FL_TEAM_PROFILE:-$FL_PROFILE}"
    return 0
  fi
  # build formulae: mysqlclient (a frappe v16 dependency) compiles against them
  for f in $FL_BUILD_FORMULAE; do
    fl_brew_has "$f" || missing="${missing} ${f}"
  done
  if [[ -n "$missing" ]]; then
    chk__set warn "${FL_PYTHON_FORMULA}, ${FL_NODE_FORMULA}, ${FL_MARIADB_FORMULA}, redis installed; missing build formulae:${missing} (needed to build mysqlclient for frappe v16)" "brew install${missing}"
  else
    chk__set ok "${FL_PYTHON_FORMULA}, ${FL_NODE_FORMULA}, ${FL_MARIADB_FORMULA}, redis, pkgconf, mariadb-connector-c installed"
  fi
}

# Homebrew deprecates a formula about a year before it disables it, and a
# disabled formula cannot be installed: a fresh install and every "brew
# install" fix of this profile fail from that day. WARN inside the last 90
# days, FAIL once disabled. The fix is newer profile data (profile refresh, or a
# newer BenchBar), which has moved on; a bench keeps the formulae it has. Read from the local tap
# (brew info --json), no network.
chk_formula_dates() {
  local f days soon="" gone="" fix
  command -v brew >/dev/null 2>&1 || { chk__set ok "Homebrew is not installed; nothing to date"; return 0; }
  local deprecated disabled dep_date dis_date unknown="" dates rest
  # one brew info for the three (a start of brew costs a third of a second or more)
  fl_memo_v rest formula-dates fl_brew_formulae_dates "$FL_PYTHON_FORMULA" "$FL_NODE_FORMULA" "$FL_MARIADB_FORMULA" || true
  for f in "$FL_PYTHON_FORMULA" "$FL_NODE_FORMULA" "$FL_MARIADB_FORMULA"; do
    dates="${rest%%$'\n'*}"
    if [[ "$rest" == *$'\n'* ]]; then rest="${rest#*$'\n'}"; else rest=""; fi
    read -r deprecated disabled dep_date dis_date <<<"$dates"
    if [[ "$deprecated" == "missing" ]]; then unknown="${unknown}${unknown:+, }${f}"; continue; fi
    days="$(fl_formula_disable_days_from "$deprecated" "$disabled" "$dis_date")"
    [[ -n "$days" ]] || continue
    if [[ "$days" -lt 0 ]]; then gone="${gone}${gone:+, }${f} (since ${dis_date})"
    elif [[ "$days" -le "$FL_FORMULA_DISABLE_WARN_DAYS" ]]; then soon="${soon}${soon:+, }${f} (${dis_date}, in ${days} days)"; fi
  done
  fix="benchbar profile refresh   (newer profile data names the current formulae; when it has none, update BenchBar: brew upgrade benchbar, or Check for Updates in the app)"
  if [[ -n "$unknown" ]]; then
    chk__set fail "Homebrew no longer has ${unknown} (removed from the tap after being disabled): brew install fails, so a fresh install and this profile's fixes cannot run" "$fix"
  elif [[ -n "$gone" ]]; then
    chk__set fail "Homebrew has disabled ${gone}: brew install fails, so a fresh install and this profile's fixes cannot run" "$fix"
  elif [[ -n "$soon" ]]; then
    chk__set warn "Homebrew disables ${soon}; after that brew install fails for this profile" "$fix"
  else
    chk__set ok "${FL_PYTHON_FORMULA}, ${FL_NODE_FORMULA}, ${FL_MARIADB_FORMULA} are not near a Homebrew disable date"
  fi
}

chk_python_leaves() {
  local py ver want
  py="$(fl_python_bin)"
  want="${FL_PYTHON_BIN_NAME#python}"
  if [[ ! -x "$py" ]]; then
    chk__set fail "${py} not found" "brew install ${FL_PYTHON_FORMULA}"
    return 0
  fi
  ver="$("$py" --version 2>&1 | awk '{print $2}')"
  case "$ver" in
    "${want}".*) ;;
    *) chk__set fail "${py} is ${ver}, profile expects ${want}.x" "brew reinstall ${FL_PYTHON_FORMULA}"; return 0 ;;
  esac
  # installed on request, not "a leaf": brew leaves hides a formula another
  # formula depends on (python@3.14 under pipx or uv) even when it was asked for
  if fl_brew_on_request "$FL_PYTHON_FORMULA"; then
    chk__set ok "${FL_PYTHON_FORMULA} ${ver} is user-installed (safe from brew autoremove)"
  else
    chk__set warn "${FL_PYTHON_FORMULA} is only a dependency; brew autoremove could delete it" "brew tab --installed-on-request ${FL_PYTHON_FORMULA}" python_leaves
  fi
}

# fl_profile_is_guess: the profile is only the default, with a Frappe in
# apps/ that no profile matches (develop, v17, v14). The env then follows
# that Frappe, not the default's Python, and an env rebuild with the
# default's Python would break a working bench: no check offers it.
fl_profile_is_guess() {
  [[ "${FL_PROFILE_SOURCE:-}" == "default" ]] || return 1
  # a bench with content: frappe in apps/ (even one whose version file is
  # gone) or a site; a bench being installed has neither yet
  [[ -d "${FL_BENCH_DIR}/apps/frappe" || -f "${FL_BENCH_DIR}/sites/apps.txt" ]]
}

chk_env_python() {
  local py="${FL_BENCH_DIR}/env/bin/python" ver want
  want="${FL_PYTHON_BIN_NAME#python}"
  if [[ ! -e "$py" && ! -L "$py" ]]; then
    if fl_profile_is_guess; then
      chk__set fail "env/bin/python is missing, and no profile matches this bench's Frappe, so the Python to rebuild it with is unknown" "$(fl_fix_cmd benchbar install --profile NAME --bench-dir "$FL_BENCH_DIR")   (or: cd $(chk__q "$FL_BENCH_DIR") && bench setup env --python /path/to/pythonX.Y)"
    else
      chk__set fail "env/bin/python is missing (env deleted, for example by a cleanup tool)" "${FL_SELF} repair" env_rebuild
    fi
    return 0
  fi
  if ! ver="$("$py" -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null)"; then
    if fl_profile_is_guess; then
      chk__set fail "env/bin/python does not run, and no profile matches this bench's Frappe, so the Python to rebuild it with is unknown" "$(fl_fix_cmd benchbar install --profile NAME --bench-dir "$FL_BENCH_DIR")   (or: cd $(chk__q "$FL_BENCH_DIR") && bench setup env --python /path/to/pythonX.Y)"
    else
      chk__set fail "env/bin/python does not run (broken symlink or removed interpreter)" "${FL_SELF} repair" env_rebuild
    fi
    return 0
  fi
  if [[ "$ver" != "$want" ]]; then
    if fl_profile_is_guess; then
      chk__set warn "env uses Python ${ver}; no profile matches this bench's Frappe (${FL_PROFILE} is only the default), so the env is left as it is" "$(fl_fix_cmd benchbar install --profile NAME --bench-dir "$FL_BENCH_DIR")   (sets the profile; a team profile can name any Frappe branch)"
    else
      chk__set fail "env uses Python ${ver}, profile ${FL_TEAM_PROFILE:-$FL_PROFILE} expects ${want}" "${FL_SELF} repair" env_rebuild
    fi
    return 0
  fi
  chk__set ok "env/bin/python runs (Python ${ver})"
}

# honcho and bench on Frappe v15 import pkg_resources; setuptools 70 and
# later drop it, and a fresh env made with Python 3.12+ has no setuptools
# at all. Only v15 benches: v16 does not import it.
chk_env_setuptools() {
  local py="${FL_BENCH_DIR}/env/bin/python"
  fl_profile_is_guess && { chk__set ok "skipped: no profile matches this bench, so its Frappe version is unknown"; return 0; }
  [[ "$(fl_profile_major)" == "15" ]] || { chk__set ok "skipped: only Frappe v15 needs pkg_resources"; return 0; }
  [[ -x "$py" ]] || { chk__set ok "skipped: env is missing (see the env check)"; return 0; }
  if "$py" -c 'import pkg_resources' >/dev/null 2>&1; then
    chk__set ok "env/bin/python imports pkg_resources"
  else
    chk__set warn "env/bin/python lacks pkg_resources (setuptools 70+ or none): bench and honcho fail on Frappe v15" "${FL_SELF} repair   (installs 'setuptools<70' into the env)" env_setuptools
  fi
}

# fl_bench_cli_fix: the command that reinstalls the bench CLI with the
# tool that owns it (uv unless pipx does)
fl_bench_cli_fix() {
  local how="${1:-install}" owner
  owner="$(fl_bench_owner)"
  # no bench at all: the tool that is on the Mac installs it (uv first, as
  # the installer does), so the fix line is a command that runs
  if [[ -z "$owner" ]] && ! command -v uv >/dev/null 2>&1 && command -v pipx >/dev/null 2>&1; then owner="pipx"; fi
  # a bench that neither uv nor pipx installed: uv's reinstall would land in
  # uv's own folder and leave the broken one first on PATH, so no guess
  if [[ "$owner" == "other" ]]; then
    printf "the bench at %s was not installed by uv or pipx: reinstall it with the tool that did, or remove it and run: uv tool install frappe-bench==%s" "$(command -v bench 2>/dev/null || printf bench)" "$FL_PIN_FRAPPE_BENCH"
    return 0
  fi
  if [[ "$owner" == "pipx" ]]; then
    case "$how" in install) printf 'pipx install frappe-bench==%s' "$FL_PIN_FRAPPE_BENCH" ;; *) printf 'pipx reinstall frappe-bench' ;; esac
  else
    case "$how" in install) printf 'uv tool install frappe-bench==%s' "$FL_PIN_FRAPPE_BENCH" ;; *) printf 'uv tool install --reinstall frappe-bench==%s' "$FL_PIN_FRAPPE_BENCH" ;; esac
  fi
}

# "bench version" fails for several reasons, and only one of them is the
# env's: the CLI missing or not running is the CLI's, an app that does not
# import is that app's, and an env rebuild (which moves a working env
# aside) is offered for none of these.
chk_bench_version() {
  local out code=0 last mod
  if [[ ! -e "${FL_BENCH_DIR}/env/bin/python" ]]; then
    if fl_profile_is_guess; then
      chk__set fail "skipped: env is missing and no profile matches this bench" "$(fl_fix_cmd benchbar install --profile NAME --bench-dir "$FL_BENCH_DIR")"
    else
      chk__set fail "skipped: env is missing" "${FL_SELF} repair" env_rebuild
    fi
    return 0
  fi
  if ! command -v bench >/dev/null 2>&1; then
    chk__set fail "the bench command is not on the bench's PATH (frappe-bench is not installed)" "$(fl_bench_cli_fix install)"
    return 0
  fi
  out="$(cd "$FL_BENCH_DIR" && bench version 2>&1)" || code=$?
  if [[ "$code" == "0" ]]; then
    chk__set ok "bench version works ($(printf '%s' "$out" | grep -m1 -E '^frappe' || printf 'ok'); bench installed by $(fl_bench_owner))"
    return 0
  fi
  last="$(printf '%s' "$out" | tail -n1)"
  if [[ "$code" == "126" || "$code" == "127" ]] || [[ "$out" == *"bad interpreter"* ]]; then
    chk__set fail "the bench command does not run (exit ${code}: ${last}); its own venv is broken, not the bench env" "$(fl_bench_cli_fix reinstall)"
    return 0
  fi
  mod="$(printf '%s' "$out" | sed -n "s/.*No module named '\([A-Za-z0-9_.]*\)'.*/\1/p" | tail -n1)"
  mod="${mod%%.*}"
  if [[ -n "$mod" && "$mod" != "frappe" ]] && fl_has_line "$(fl_apps_txt || true)" "$mod"; then
    chk__set fail "bench version fails: the app ${mod} does not import (${last})" "$(fl_fix_cmd cd "$FL_BENCH_DIR" '&&' bench setup requirements --python)   (or: ${FL_SELF} app add $(chk__q "$mod") --bench-dir $(chk__q "$FL_BENCH_DIR"), which re-clones it)"
    return 0
  fi
  if fl_profile_is_guess; then
    chk__set fail "bench version fails: ${last}" "$(fl_fix_cmd cd "$FL_BENCH_DIR" '&&' bench setup requirements --python)   (no profile matches this bench, so no env rebuild is offered)"
    return 0
  fi
  chk__set fail "bench version fails: ${last}" "${FL_SELF} repair" env_rebuild
}

chk_socketio() {
  if [[ -d "${FL_BENCH_DIR}/apps/frappe/node_modules/socket.io" ]]; then
    chk__set ok "apps/frappe/node_modules/socket.io present"
  else
    chk__set fail "apps/frappe/node_modules/socket.io is missing (node_modules deleted)" "$(fl_fix_cmd cd "$FL_BENCH_DIR" '&&' bench setup requirements --node)" node_requirements
  fi
}

# Reads sites/assets/assets.json and checks the dist files it references.
fl_assets_missing() {
  local json="${FL_BENCH_DIR}/sites/assets/assets.json" ref rel checked=0 missing=0
  [[ -f "$json" ]] || { printf 'nojson'; return 0; }
  while IFS= read -r ref; do
    rel="${ref#/assets/}"
    checked=$((checked + 1))
    [[ -e "${FL_BENCH_DIR}/sites/assets/${rel}" ]] || missing=$((missing + 1))
  done < <(grep -o '"/assets/[^"]*"' "$json" | tr -d '"' | sort -u)
  printf '%s/%s' "$missing" "$checked"
}

chk_assets() {
  local r
  r="$(fl_assets_missing)"
  case "$r" in
    nojson) chk__set fail "sites/assets/assets.json is missing (never built)" "$(fl_fix_cmd cd "$FL_BENCH_DIR" '&&' bench build)" build ;;
    0/0) chk__set warn "assets.json references no dist files" "$(fl_fix_cmd cd "$FL_BENCH_DIR" '&&' bench build)" build ;;
    0/*) chk__set ok "all ${r#0/} dist files referenced by assets.json exist" ;;
    *) chk__set fail "${r%%/*} of ${r##*/} dist files referenced by assets.json are missing (site loads unstyled)" "$(fl_fix_cmd cd "$FL_BENCH_DIR" '&&' bench build)" build ;;
  esac
}

chk_honcho() {
  if [[ -n "$FL_HONCHO" ]]; then
    chk__set ok "honcho at ${FL_HONCHO}"
  else
    chk__set fail "honcho not found on PATH, in the pipx venv or in env/bin" "$(fl_fix_cmd uv pip install --python "${FL_BENCH_DIR}/env/bin/python" honcho)" honcho_install
  fi
}

chk__template() {
  local label="$1" path="$2" rendered="$3" action="$4" status
  status="$(fl_template_status "$path" "$rendered")"
  case "$status" in
    current) chk__set ok "${label} is current ($(fl_template_header_of "$rendered" | awk '{print $3, $4}'))" ;;
    missing) chk__set warn "${label} is missing (${path})" "${FL_SELF} repair" "$action" ;;
    outdated) chk__set warn "${label} is outdated (template or settings changed)" "${FL_SELF} repair" "$action" ;;
    foreign) chk__set warn "${label} exists but was not written by benchbar" "${FL_SELF} repair" "$action" ;;
  esac
}

# The bench path and the default site name land inside the runner's double
# quotes, the agent's plist and a hosts line. Doctor names what is in the
# way and stays read only; the commands that write refuse
# (fl_require_plain_bench).
chk_bench_path() {
  if ! fl_text_plain_ok "$FL_BENCH_DIR"; then
    chk__set fail "the bench path contains ${FL_TEXT_PROBLEM}, which the runner script and the launchd agent cannot carry as plain text" "move the bench to a folder without it, then: ${FL_SELF} adopt <new path>"
  elif ! fl_text_plain_ok "$FL_SITE" || [[ "$FL_SITE" == *[[:space:]]* ]]; then
    chk__set fail "the default site name '${FL_SITE}' contains ${FL_TEXT_PROBLEM:-whitespace}, which the runner script and the hosts file cannot carry" "${FL_SELF} site default <name>   (or rename the site folder; lowercase letters, digits, '-' and '.' are safe)"
  else
    chk__set ok "the bench path and the site name are plain text"
  fi
}

# Procfile.lean, and in the default "local" listen mode the two files its web
# and socketio lines start with: a Procfile that names a file that is gone
# would stop the bench, so the files are part of this one check.
chk_procfile() {
  fl_render_ensure
  local f
  chk__template "Procfile.lean" "$(fl_procfile_path)" "$FL_R_PROCFILE" write_procfile
  [[ "$CHK_STATUS" == "ok" && -n "$FL_R_LISTEN_PY" ]] || return 0
  # shellcheck disable=SC2153 # FL_R_LISTEN_JS is set with FL_R_LISTEN_PY in service.sh
  for f in "$(fl_listen_py_path)|$FL_R_LISTEN_PY" "$(fl_listen_js_path)|$FL_R_LISTEN_JS"; do
    chk__template "the listen file ${f%%|*}" "${f%%|*}" "${f#*|}" write_procfile
    [[ "$CHK_STATUS" == "ok" ]] || return 0
  done
  chk__set ok "Procfile.lean and its listen files are current ($(fl_template_header_of "$FL_R_PROCFILE" | awk '{print $3, $4}'))"
}

# Where the dev web server (with its debugger) and socketio listen. Frappe
# binds both to every interface; 0.9.0 starts them on 127.0.0.1 unless the
# bench was set to "all" (benchbar listen all). Ways to be exposed: the
# setting says all; the setting says local but Procfile.lean (or a listen file
# it starts) is not the current one, so the next start binds every interface
# (the bench is stopped or not, a stopped bench is no proof); a listener on a
# bench port is not on loopback although the files are current (the bench still
# runs the old Procfile, or something started it outside benchbar); or the
# realtime server is the Python one, which benchbar does not patch (a restart
# cannot help there). Read only: the fixes are a person's command.
# the Procfile and the files it starts are one that binds loopback: false only
# for a Procfile of an older benchbar or a missing listen file. A bench with no
# Procfile.lean (no service) or a foreign one is not this check's: the
# procfile check says so, and nothing here knows how that bench starts.
fl_listen_files_stale() {
  fl_render_procfile_ensure
  local st
  st="$(fl_template_status "$(fl_procfile_path)" "$FL_R_PROCFILE")"
  case "$st" in
    outdated) return 0 ;;
    current) [[ -f "$(fl_listen_py_path)" && -f "$(fl_listen_js_path)" ]] || return 0 ;;
  esac
  return 1
}

chk_bench_listen() {
  local exposed="" port a addrs listening=0 fix backend="" cmd sio_exposed=0
  for port in "$FL_WEB_PORT" "$FL_SOCKETIO_PORT"; do
    addrs="$(fl_port_listen_addresses "$port")"
    [[ -z "$addrs" ]] && continue
    listening=1
    while IFS= read -r a; do
      case "$a" in
        127.0.0.1:*|"[::1]:"*|localhost:*) ;;
        *) exposed="${exposed} ${a}"; [[ "$port" == "$FL_SOCKETIO_PORT" ]] && sio_exposed=1 ;;
      esac
    done <<<"$addrs"
  done
  if fl_listen_is_all; then
    if [[ -n "$exposed" ]]; then
      chk__set warn "the web server and socketio listen on${exposed}: anyone on the network can reach the dev server and its debugger (listen is set to all)" "${FL_SELF} listen local --bench-dir ${FL_BENCH_DIR}, then ${FL_SELF} restart --bench-dir ${FL_BENCH_DIR}"
    else
      chk__set warn "listen is set to all: the web server and socketio listen on every interface once the bench runs (the dev server has its debugger on)" "${FL_SELF} listen local --bench-dir ${FL_BENCH_DIR}"
    fi
    return 0
  fi
  if fl_listen_files_stale; then
    # the next start of this bench binds every interface, running or not
    chk__set warn "Procfile.lean is not the 0.9.0 one (or a file in config/benchbar-listen is missing): the web server and socketio bind every interface when the bench starts" "${FL_SELF} repair --bench-dir ${FL_BENCH_DIR}"
    return 0
  fi
  if [[ "$sio_exposed" == "1" ]]; then
    fl_site_config_value_v backend socketio_backend
    cmd="$(fl_port_listener_summary "$FL_SOCKETIO_PORT")"
    cmd="${cmd#* }"
    case "$backend:$cmd" in
      python:*|*:[Pp]ython*|*:uvicorn*) backend=python ;;
      *) backend="" ;;
    esac
  fi
  if [[ "$backend" == "python" ]]; then
    # a restart does not change this: uvicorn gets its host from frappe
    chk__set warn "the realtime server is the Python one (socketio_backend: python) and listens on${exposed}: benchbar does not cover that backend yet, so it stays on every interface whatever listen says" "switch to the node socketio server: remove socketio_backend or set it to node in ${FL_BENCH_DIR}/sites/common_site_config.json (a restart alone does not change this)"
  elif [[ -n "$exposed" ]]; then
    chk__set warn "the web server or socketio listens on${exposed}, not on 127.0.0.1 only: the bench was started before listen local took effect, or outside benchbar" "${FL_SELF} restart --bench-dir ${FL_BENCH_DIR}"
  elif [[ "$listening" == "1" ]]; then
    chk__set ok "the web server and socketio listen on 127.0.0.1 only"
  else
    chk__set ok "the web server and socketio start on 127.0.0.1 only (listen all changes that)"
  fi
}
chk_runner() {
  fl_render_ensure
  chk__template "runner" "$(fl_runner_path)" "$FL_R_RUNNER" write_runner
  # frappe-mac-run.sh from before 0.3.0, left behind if a repair was interrupted
  if [[ "$CHK_STATUS" == "ok" && -f "$(fl_runner_path_legacy)" ]] && ! fl_runner_legacy_in_use; then
    chk__set warn "the old runner $(fl_runner_path_legacy) is still in the bench" "${FL_SELF} repair" write_runner
  fi
}

chk_agent() {
  fl_render_ensure
  local plist state pid code
  plist="$(fl_agent_plist_path)"
  chk__template "agent plist" "$plist" "$FL_R_PLIST" write_plist
  [[ "$CHK_STATUS" == "ok" ]] || return 0
  if ! fl_agent_loaded; then
    chk__set warn "agent $(fl_agent_label) is written but not loaded" "$(fl_agent_load_hint "$plist")" write_plist
    return 0
  fi
  state="$(fl_agent_field state)"; pid="$(fl_agent_field pid)"; code="$(fl_agent_field 'last exit code')"
  if [[ "$state" == "running" ]]; then
    chk__set ok "agent $(fl_agent_label) loaded, running (pid ${pid:-?})"
  elif [[ -n "$code" && "$code" != "0" && "$code" != "(never exited)" ]]; then
    chk__set warn "agent loaded, ${state:-not running}, last exit code ${code}" "${FL_SELF} logs"
  else
    chk__set ok "agent $(fl_agent_label) loaded, ${state:-not running}"
  fi
}

# runner_heartbeat: since 0.6.1 a running runner rewrites
# logs/.benchbar/heartbeat every 30 seconds, and the app trusts state.json
# only while that file is fresh. A current runner script whose running
# process beats no more was started before the script was rewritten
# (benchbar service does not restart a bench), so the fix is a restart. An
# outdated script is the runner check's to report. No repair action: repair
# never restarts a bench on its own.
FL_HEARTBEAT_STALE_SECS="${FL_HEARTBEAT_STALE_SECS:-90}"
# a beat may land a moment after the clock was read; more than this in the
# future is a clock that moved back, which a beating runner fixes in 30 s
FL_HEARTBEAT_FUTURE_SECS=5
chk_runner_heartbeat() {
  fl_render_ensure
  local hb="${FL_BENCH_DIR}/logs/.benchbar/heartbeat" age fix
  fix="$(fl_fix_cmd "$FL_SELF" restart --bench-dir "$FL_BENCH_DIR")"
  if [[ "$(fl_template_status "$(fl_runner_path)" "$FL_R_RUNNER")" != "current" ]]; then
    chk__set ok "no heartbeat to check until the runner script is current (see the runner check)"
    return 0
  fi
  fl_state_json_read
  if [[ ! ( "$SJ_STATE" == running || "$SJ_STATE" == starting ) || ! "$SJ_PID" =~ ^[0-9]+$ ]] || ! fl_pid_alive "$SJ_PID"; then
    chk__set ok "no runner running, nothing to beat"
    return 0
  fi
  if [[ ! -f "$hb" ]]; then
    chk__set warn "the runner running now (pid ${SJ_PID}) started before its script was updated and writes no heartbeat" "$fix"
    return 0
  fi
  age=$(( $(fl_now) - $(fl_file_mtime "$hb") ))
  # a doctor run keeps the time it started with (fl_now), and a run can take longer than the runner
  # waits between two beats: a beat that came after the start is not "in the future"
  if [[ "$age" -lt 0 && ! ( "${FL_TESTING:-}" == "1" && -n "${FL_NOW:-}" ) ]]; then age=$(( $(date +%s) - $(fl_file_mtime "$hb") )); fi
  if [[ "$age" -le "-$FL_HEARTBEAT_FUTURE_SECS" ]]; then
    chk__set warn "the runner's last heartbeat is dated $(( -age ))s in the future (pid ${SJ_PID}): the clock moved back and the runner has not beaten since, it hangs" "$fix"
  elif [[ "$age" -gt "$FL_HEARTBEAT_STALE_SECS" ]]; then
    chk__set warn "the runner's last heartbeat is ${age}s old (pid ${SJ_PID}): it started before its script was updated, or hangs" "$fix"
  else
    chk__set ok "runner heartbeat ${age}s ago (pid ${SJ_PID})"
  fi
}

chk_stop_flag() {
  local flag reason
  flag="$(fl_stop_flag_path)"
  if [[ ! -f "$flag" ]]; then
    chk__set ok "no stop flag: auto-restart is armed"
    return 0
  fi
  reason="$(tr -d '[:space:]' <"$flag")"
  case "$reason" in
    manual) chk__set ok "stopped on purpose (benchdown); start with benchup" ;;
    crash) chk__set warn "auto-restart paused after repeated crashes" "${FL_SELF} logs, fix the cause, then benchup" ;;
    broken) chk__set warn "auto-restart paused: honcho or env was missing" "${FL_SELF} repair, then benchup" ;;
    port_conflict)
      # name what holds the ports now; nothing when it has gone since
      local held
      held="$(fl_port_current_listener_conflicts | tr '\n' ';' | sed 's/;$//; s/;/; /g')"
      chk__set warn "auto-restart paused: another process held this bench's ports at start$([[ -n "$held" ]] && printf ' (now: %s)' "$held" || printf ' (the ports are free now)')" "free the port or move the bench (${FL_SELF} ports setup -- $(chk__q "$FL_BENCH_DIR")), then benchup" ;;
    *) chk__set warn "stop flag has unknown content '${reason}'" "rm ${flag}" ;;
  esac
}

chk_helpers() {
  fl_render_ensure
  local rc status legacy recorded own="" sh="${SHELL:-}"
  rc="$(fl_rc_file)"
  if [[ -z "$rc" ]]; then
    chk__set ok "no helper block: ${sh##*/} cannot read one (benchup and the others are for zsh, bash and fish); use ${FL_SELF} up, down, restart, status and logs"
    return 0
  fi
  status="$(fl_rc_block_status "$rc" "$FL_R_HELPERS")"
  legacy="$(fl_rc_legacy_blocks "$rc")"; legacy="${legacy//$'\n'/,}"
  case "$status" in
    current) chk__set ok "helper block in ${rc} is current" ;;
    missing) chk__set warn "helper block missing from ${rc}" "${FL_SELF} repair" write_helpers ;;
    outdated) chk__set warn "helper block in ${rc} is outdated" "${FL_SELF} repair" write_helpers ;;
    broken) chk__set warn "benchbar markers in ${rc} are malformed; a fresh block will be appended" "${FL_SELF} repair" write_helpers ;;
  esac
  # every helper runs the benchbar the block names: one that is gone (a
  # Cellar folder after brew cleanup, a checkout moved to the Trash) breaks
  # them all, whatever the block's hash says
  fl_rc_recorded_cli_v recorded "$rc"
  if [[ -n "$recorded" && ! -e "$recorded" ]]; then
    chk__set fail "benchup and the other helpers in ${rc} run ${recorded}, which is gone" "${FL_SELF} repair" write_helpers
  elif [[ "$CHK_STATUS" != ok && "${FL_INSTALL_KIND:-}" == homebrew && -n "$recorded" ]]; then
    # a checkout with its own state keeps its block (act_write_helpers)
    fl_cli_own_state_v own "$recorded"
    [[ -z "$own" ]] || chk__set warn "the helper block in ${rc} runs ${recorded}, a checkout with its own state (${own}), which Homebrew's benchbar never reads; leaving it" "brew uninstall benchbar   (the checkout stays in use)"
  fi
  if [[ -n "$legacy" ]]; then
    [[ "$CHK_STATUS" == "ok" ]] && CHK_STATUS=warn
    CHK_MSG="${CHK_MSG}; old block(s) still present: ${legacy} (remove by hand, the benchbar block wins because it comes later)"
    [[ -n "$CHK_FIX" ]] || CHK_FIX="open ${rc} and delete the old '${legacy}' block"
  fi
}

fl_cli_link_path() { printf '%s/.local/bin/%s' "$HOME" "${1:-benchbar}"; }

# fl_brew_cli: Homebrew's benchbar when its formula is installed (this CLI
# under Homebrew, else <prefix>/opt/benchbar/bin/benchbar), or nothing.
# Brew then puts benchbar on PATH, so a link in ~/.local/bin is optional.
fl_brew_cli() {
  if [[ "${FL_INSTALL_KIND:-}" == homebrew ]]; then printf '%s' "$FL_SELF"; return 0; fi
  if [[ -n "${FL_BREW_PREFIX:-}" && -x "${FL_BREW_PREFIX}/opt/benchbar/bin/benchbar" ]]; then
    printf '%s' "${FL_BREW_PREFIX}/opt/benchbar/bin/benchbar"
  fi
  return 0
}

# A link is current when it leads to this CLI: FL_SELF, which repair links,
# or either name in its folder (never a Cellar folder). A link to Homebrew's
# benchbar is current for every kind: whenever brew has the formula, its CLI
# is the one on PATH, and no other copy's repair points the link away.
fl_cli_link_ok() {
  local link="$1" have
  [[ -L "$link" ]] || return 1
  have="$(readlink "$link")"
  [[ "$have" == "$FL_SELF" ]] && return 0
  if fl_cli_path_is_brew "$have" && [[ -e "$link" ]]; then return 0; fi
  if fl_cli_hands_off "$have"; then return 0; fi
  [[ "${FL_INSTALL_KIND:-}" != homebrew ]] || return 1
  [[ "$have" == "${SCRIPT_DIR}/benchbar" || "$have" == "${SCRIPT_DIR}/frappe-mac" ]]
}

# fl_cli_own_state_v VAR CLI: the .benchbar a CLI at that path keeps next to
# itself and this run does not use (a git checkout's), else empty. The
# installer's folder never counts: Homebrew's CLI moves its state. No
# process: tests on the path alone.
fl_cli_own_state_v() {
  local __d="${2%/*}"
  printf -v "$1" '%s' ""
  [[ "$2" == /* && "$__d" != "$FL_MANAGED_HOME" && "${__d}/.benchbar" != "$FL_STATE_DIR" ]] || return 0
  if [[ -d "${__d}/.benchbar" && ! -L "${__d}/.benchbar" ]]; then printf -v "$1" '%s' "${__d}/.benchbar"; fi
  return 0
}

# The first release whose Homebrew and installer copies hand off to the
# app's CLI (install-kind.sh). An older one runs itself.
FL_HANDOFF_SINCE="0.7.1"

# fl_cli_hands_off PATH: true when this is the app's CLI and PATH is a
# Homebrew or installer copy that hands off to it (new enough to, and the
# app's link in place). Running PATH then runs this CLI.
fl_cli_hands_off() {
  local script v
  [[ "${FL_INSTALL_KIND:-}" == app && "$FL_SELF" == "$FL_APP_CLI" ]] || return 1
  script="$(fl_cli_standalone_script "$1")"
  [[ -n "$script" && -f "$script" ]] || return 1
  v="$(fl_cli_version_at "$script")"
  [[ -n "$v" ]] && ! fl_version_lt "$v" "$FL_HANDOFF_SINCE"
}

# ~/.local/bin/benchbar and frappe-mac. A copy installed some other way
# needs them (the helper block puts ~/.local/bin on PATH), and repair makes
# them. With Homebrew's benchbar installed they are optional and never
# made, and under Homebrew a link that leads elsewhere comes before brew's
# benchbar on PATH: repair points it at FL_SELF, keeping the old link.
chk_cli_link() {
  local name link bad="" foreign="" absent=0 brew to_self="" to_brew="" to_app="" target="$FL_SELF" own="" own_state=""
  brew="$(fl_brew_cli)"
  for name in benchbar frappe-mac; do
    link="$(fl_cli_link_path "$name")"
    if fl_cli_link_ok "$link"; then
      if [[ "${FL_INSTALL_KIND:-}" == app ]] && fl_cli_hands_off "$(readlink "$link")"; then to_app="${to_app} ${name}"
      elif [[ "${FL_INSTALL_KIND:-}" != homebrew ]] && fl_cli_path_is_brew "$(readlink "$link")"; then to_brew="${to_brew} ${name}"; else to_self="${to_self} ${name}"; fi
      continue
    fi
    # under Homebrew a link to a checkout with its own state stays: pointed
    # here, every benchbar call would start without that state
    if [[ "${FL_INSTALL_KIND:-}" == homebrew && -L "$link" ]]; then
      fl_cli_own_state_v own_state "$(readlink "$link")"
      if [[ -n "$own_state" ]]; then own="${own}${own:+, }${link}"; continue; fi
    fi
    if [[ -e "$link" && ! -L "$link" ]]; then
      foreign="${foreign}${foreign:+, }${link}"
    elif [[ -L "$link" ]]; then
      bad="${bad}${bad:+; }${link} points to $(readlink "$link")"
    elif [[ -n "$brew" ]]; then
      absent=$((absent + 1))
    else
      bad="${bad}${bad:+; }no ${link} yet"
    fi
  done
  if [[ -n "$bad" && "${FL_INSTALL_KIND:-}" == homebrew ]]; then
    chk__set warn "${bad}, ahead of Homebrew's benchbar on PATH" "${FL_SELF} repair" write_cli_link
  elif [[ -n "$own" ]]; then
    chk__set warn "${own} leads to a checkout with its own state (${own_state}), which Homebrew's benchbar never reads; leaving it" "brew uninstall benchbar   (the checkout stays in use)"
  elif [[ -n "$bad" ]]; then
    chk__set warn "${bad} (so 'benchbar' and 'frappe-mac' work from any folder)" "${FL_SELF} repair" write_cli_link
  elif [[ -n "$foreign" && "${FL_INSTALL_KIND:-}" == homebrew ]]; then
    chk__set warn "${foreign} is not a symlink and comes before Homebrew's benchbar on PATH; leaving it alone" "mv ${foreign%%,*} ${foreign%%,*}.bak"
  elif [[ -n "$foreign" ]]; then
    chk__set warn "${foreign} exists and is not a symlink; leaving it alone" "mv ${foreign%%,*} ${foreign%%,*}.bak && ln -s ${target} ${foreign%%,*}"
  elif [[ "$absent" == "2" ]]; then
    chk__set ok "no link in ~/.local/bin: Homebrew puts benchbar on PATH (${brew})"
  elif [[ "${FL_INSTALL_KIND:-}" == homebrew ]]; then
    chk__set ok "~/.local/bin leads to this CLI (${FL_SELF})"
  elif [[ -n "$to_app" && -z "$to_self" ]]; then
    chk__set ok "~/.local/bin leads to $(readlink "$(fl_cli_link_path)"), which hands off to the app's CLI (${SCRIPT_DIR})"
  elif [[ -n "$to_brew" && -z "$to_self" ]]; then
    chk__set ok "~/.local/bin leads to Homebrew's benchbar (${brew}), not to this copy"
  elif [[ -n "$brew" ]]; then
    chk__set ok "~/.local/bin leads to this copy (${to_self# }), ahead of Homebrew's benchbar (${brew}); see Second CLI"
  else
    chk__set ok "~/.local/bin/benchbar and ~/.local/bin/frappe-mac point to this checkout"
  fi
}

# A second copy of the CLI: the one line installer's checkout next to
# Homebrew's formula. Those two share one state folder (state.sh moves the
# installer's to ~/.local/state/benchbar), but only one of them is benchbar
# on PATH, and the other one's repair or self-update changes the copy
# nobody runs. A git checkout keeps its own .benchbar, which Homebrew's CLI
# never reads, so for it Homebrew's is no drop in. Which one stays is the
# user's call, so no repair action; nothing is ever deleted for them, and
# the Trash is offered only for a folder that no longer holds the state.
chk_cli_duplicate() {
  local other v name link linked=0 legacy repair="" state
  if [[ "${FL_INSTALL_KIND:-}" == app ]]; then chk_cli_duplicate_app; return 0; fi
  if [[ "${FL_INSTALL_KIND:-}" == homebrew ]]; then
    other="${FL_MANAGED_HOME}/benchbar"
    if [[ ! -f "$other" ]]; then
      chk__set ok "no other copy: the one line installer's CLI is not in ${FL_MANAGED_HOME}"
      return 0
    fi
    v="$(fl_cli_version_at "$other")"
    for name in benchbar frappe-mac; do
      link="$(fl_cli_link_path "$name")"
      [[ -L "$link" && "$(readlink "$link")" == "${FL_MANAGED_HOME}/"* ]] && linked=1
    done
    legacy="${FL_MANAGED_HOME}/.benchbar"
    [[ "$linked" == "1" ]] && repair="${FL_SELF} repair, then: "
    if [[ "$FL_STATE_DIR" == "${FL_MANAGED_HOME}/"* ]]; then
      # the move waits for a run of the old CLI (or failed): the folder still holds the state
      chk__set warn "the one line installer's benchbar ${v:-?} is still in ${FL_MANAGED_HOME}, and so is the state (${FL_STATE_DIR}): a run of it holds the lock, or the move failed" "${FL_SELF} repair once no other benchbar run is active: the state moves to ~/.local/state/benchbar first, and this check then says what can go"
    elif [[ -L "$FL_STATE_DIR" && -d "$legacy" && ! -L "$legacy" ]]; then
      # another volume: the state stayed in the old folder, behind a link
      if [[ "$linked" == "1" ]]; then
        chk__set warn "the one line installer's benchbar ${v:-?} is still in ${FL_MANAGED_HOME}, and ~/.local/bin leads to it; that folder also holds the state (${FL_STATE_DIR} leads to ${legacy}), so keep it" "${FL_SELF} repair"
      else
        chk__set ok "the one line installer's benchbar ${v:-?} is in ${FL_MANAGED_HOME}, which also holds the state (${FL_STATE_DIR} leads to ${legacy}); keep it"
      fi
    elif [[ -d "$legacy" && ! -L "$legacy" ]]; then
      # an older CLI made its folder again after the move: two states
      chk__set warn "the one line installer's benchbar ${v:-?} is still in ${FL_MANAGED_HOME} and has started a state folder of its own (${legacy}) since the state moved to ${FL_STATE_DIR}, so its runs no longer share it" "${repair}mv ${FL_MANAGED_HOME} ~/.Trash/   (its .benchbar holds only what it wrote since the move; the benches and ${FL_STATE_DIR} stay)"
    elif [[ "$linked" == "1" ]]; then
      chk__set warn "the one line installer's benchbar ${v:-?} is still in ${FL_MANAGED_HOME}, and ~/.local/bin leads to it" "${repair}mv ${FL_MANAGED_HOME} ~/.Trash/   (the benches and ${FL_STATE_DIR} stay)"
    else
      chk__set warn "the one line installer's benchbar ${v:-?} is still in ${FL_MANAGED_HOME}, though ~/.local/bin no longer leads to it" "mv ${FL_MANAGED_HOME} ~/.Trash/   (the benches and ${FL_STATE_DIR} stay)"
    fi
    return 0
  fi
  other="$(fl_brew_cli)"
  if [[ -z "$other" ]]; then
    chk__set ok "no other copy: Homebrew has no benchbar formula"
    return 0
  fi
  v="$(fl_cli_version_at "${other%/bin/benchbar}/libexec/benchbar")"
  state="${HOME%/}/.local/state/benchbar"
  if [[ "${FL_INSTALL_KIND:-}" == managed || "$FL_STATE_DIR" == "$state" ]]; then
    chk__set warn "Homebrew has benchbar ${v:-?} too (${other}): two copies of the CLI for the same benches" "${other} repair   (Homebrew's takes over), or: brew uninstall benchbar   (this one stays)"
  else
    chk__set warn "Homebrew has benchbar ${v:-?} too (${other}), with its own state in ${state}: this copy's remembered benches, settings and backups are in ${FL_STATE_DIR}, which Homebrew's never reads" "brew uninstall benchbar   (this one stays; Homebrew's would start without this copy's state)"
  fi
}

# The app's CLI next to Homebrew's or the installer's copy is the normal
# case: those hand off to it. Worth a word: a copy too old to hand off
# (benchbar in Terminal then runs that older copy), a copy newer than this
# CLI (it hands off to the older one until the app updates), and the
# installer checkout's own state folder next to the user state, two states
# that never merge (what chk_cli_duplicate says under Homebrew).
chk_cli_duplicate_app() {
  local brew script v found="" old="" fix="" newer="" legacy state="${HOME%/}/.local/state/benchbar" also=""
  brew="$(fl_brew_cli)"
  if [[ -n "$brew" ]]; then
    script="$(fl_cli_standalone_script "$brew")"
    v="$(fl_cli_version_at "$script")"
    found="Homebrew's benchbar ${v:-?}"
    if [[ -z "$v" ]] || fl_version_lt "$v" "$FL_HANDOFF_SINCE"; then old="Homebrew's benchbar ${v:-?} (${brew})"; fix="brew upgrade askysh/tap/benchbar"
    elif fl_version_lt "${FL_VERSION:-0}" "$v"; then newer="Homebrew's benchbar ${v} (${brew})"; fi
  fi
  if [[ -f "${FL_MANAGED_HOME}/benchbar" ]]; then
    v="$(fl_cli_version_at "${FL_MANAGED_HOME}/benchbar")"
    found="${found}${found:+ and }the one line installer's benchbar ${v:-?}"
    if [[ -z "$v" ]] || fl_version_lt "$v" "$FL_HANDOFF_SINCE"; then
      old="${old}${old:+ and }the one line installer's benchbar ${v:-?} (${FL_MANAGED_HOME})"
      fix="${fix}${fix:+ && }git -C ${FL_MANAGED_HOME} pull --ff-only"
    elif fl_version_lt "${FL_VERSION:-0}" "$v"; then
      newer="${newer}${newer:+ and }the one line installer's benchbar ${v} (${FL_MANAGED_HOME})"
    fi
  fi
  # a real state folder in the installer's checkout (state.sh leaves a link)
  for legacy in "${FL_MANAGED_HOME}/.benchbar" "${FL_MANAGED_HOME}/.frappe-local" ""; do
    [[ -n "$legacy" && -d "$legacy" && ! -L "$legacy" ]] && break
  done
  if [[ -n "$legacy" && "$FL_STATE_DIR" == "${FL_MANAGED_HOME}/"* ]]; then
    # the move waits for a run of an older CLI (or failed): that folder still holds the state
    chk__set warn "the state is still in ${FL_STATE_DIR}: a run of an older benchbar holds its lock, or the move to ${state} failed" "${FL_SELF} repair once no other benchbar run is active: the state moves to ${state} first"
    return 0
  elif [[ -n "$legacy" && -L "$state" ]]; then
    # another volume: the state stayed in the checkout, behind the link
    also="; ${FL_MANAGED_HOME} also holds the state (${state} leads to ${legacy}), so keep that folder"
  elif [[ -n "$legacy" && "$FL_STATE_DIR" == "$state" && -d "$state" ]]; then
    if [[ -d "${legacy}/bin" || -L "${legacy}/bin" ]] || fl_state_dir_shell_only "$state"; then
      # a run cut short in the middle of the move (the app's bin/ already
      # travelled into the old folder, or the new folder holds no state yet)
      chk__set warn "the move of the state from ${legacy} to ${state} did not finish (a run was cut short); the next benchbar run completes it" "${FL_SELF} where   (any benchbar run completes the move; nothing to delete)"
      return 0
    fi
    # two states: an older CLI made its folder again after the move, or the two were never merged
    if [[ -f "${FL_MANAGED_HOME}/benchbar" ]]; then
      chk__set warn "the one line installer's benchbar in ${FL_MANAGED_HOME} has started a state folder of its own (${legacy}) since the state moved to ${state}, so its runs no longer share this CLI's benches and settings" "mv ${FL_MANAGED_HOME} ~/.Trash/   (move anything you still need out of ${legacy} first; the benches and ${state} stay)"
    else
      chk__set warn "a second state folder (${legacy}) is left next to this CLI's (${state}): nothing runs from ${FL_MANAGED_HOME} any more, and the two never merge" "mv ${legacy} ~/.Trash/   (move anything you still need out of it first; the benches and ${state} stay)"
    fi
    return 0
  fi
  if [[ -z "$found" ]]; then
    chk__set ok "no other copy: this is the app's CLI, and nothing else is installed"
  elif [[ -n "$old" ]]; then
    if [[ "$old" == *" and "* ]]; then
      chk__set warn "${old} are too old to hand off to the app's CLI, so benchbar in Terminal may run them instead of this one (${FL_VERSION})" "$fix"
    else
      chk__set warn "${old} is too old to hand off to the app's CLI, so benchbar in Terminal may run it instead of this one (${FL_VERSION})" "$fix"
    fi
  elif [[ "$FL_SELF" != "$FL_APP_CLI" ]]; then
    chk__set ok "${found} run on their own: this app's CLI (${SCRIPT_DIR}) is not the one BenchBar.app registered in ${FL_APP_CLI}${also}"
  elif [[ -n "$newer" ]]; then
    if [[ "$newer" == *" and "* ]]; then
      chk__set warn "${newer} are newer than the app's CLI (${FL_VERSION}) and hand off to it, so every benchbar runs the older one until the app updates" "Check for Updates in BenchBar, or: ${FL_SELFUPDATE_CASK_CMD:-brew upgrade askysh/tap/benchbar-app}"
    else
      chk__set warn "${newer} is newer than the app's CLI (${FL_VERSION}) and hands off to it, so every benchbar runs the older one until the app updates" "Check for Updates in BenchBar, or: ${FL_SELFUPDATE_CASK_CMD:-brew upgrade askysh/tap/benchbar-app}"
    fi
  else
    chk__set ok "${found} hand off to the app's CLI, so every benchbar runs ${FL_VERSION}${also}"
  fi
}

chk_legacy_agents() {
  local list n desc="" path label state code
  list="$(fl_legacy_agents_list)"
  if [[ -z "$list" ]]; then
    chk__set ok "no legacy per-process agents"
    return 0
  fi
  n=0
  while IFS='|' read -r path label state code; do
    [[ -n "$path" ]] || continue
    n=$((n + 1))
    desc="${desc}${desc:+; }${label} (${state}, last exit ${code})"
  done <<<"$list"
  chk__set warn "${n} legacy agent(s): ${desc}" "${FL_SELF} repair (moves them to ${FL_LEGACY_DIR})" legacy_migrate
}

# Any bench's agent, not only this one's: a loaded agent whose runner is
# gone restarts every 20 seconds, exits 127 and writes to its bench.log (a
# failure, not a hint: it goes on for as long as the person is logged in).
# Only runners benchbar writes count, so a person's own script never does.
# The fix depends on the folder: a folder that is no bench any more loses
# its agent (the dead_agents action, which repair runs from any bench), this
# bench's runner is written again by the runner check, another bench that
# is still there is repaired from its own folder.
chk_dead_agents() {
  local list n=0 desc="" fixes="" plist label dir act=""
  list="$(fl_dead_agents_list)"
  if [[ -z "$list" ]]; then
    chk__set ok "every loaded benchbar agent has its runner"
    return 0
  fi
  while IFS='|' read -r plist label dir; do
    [[ -n "$plist" ]] || continue
    n=$((n + 1))
    desc="${desc}${desc:+; }${label} (${dir:-no folder})"
    if [[ -n "$dir" ]] && fl_is_bench_dir "$dir"; then
      if fl_same_path "$dir" "$FL_BENCH_DIR"; then fixes="${fixes}${fixes:+ ; }${FL_SELF} repair"
      else fixes="${fixes}${fixes:+ ; }${FL_SELF} repair --bench-dir $(fl_sq "$dir")"; fi
    else
      act="dead_agents"
      fixes="${fixes}${fixes:+ ; }${FL_SELF} uninstall-service --bench-dir $(fl_sq "$dir")"
    fi
  done <<<"$list"
  chk__set fail "${n} loaded agent(s) whose runner script is missing, restarted every 20 s: ${desc}" "$fixes" "$act"
}

fl_mariadb_dropin_path() {
  printf '%s/etc/my.cnf.d/frappe-mac-local-only.cnf' "${FL_BREW_PREFIX:-$(fl_brew_default_prefix)}"
}

chk_mariadb_bind() {
  local addrs exposed="" a dropin
  dropin="$(fl_mariadb_dropin_path)"
  addrs="$(fl_port_listen_addresses 3306)"
  if [[ -n "$addrs" ]]; then
    while IFS= read -r a; do
      case "$a" in
        127.0.0.1:*|"[::1]:"*|localhost:*) ;;
        *) exposed="${exposed} ${a}" ;;
      esac
    done <<<"$addrs"
    if [[ -n "$exposed" ]]; then
      chk__set warn "MariaDB listens on${exposed} (reachable from the network)" "${FL_SELF} repair (writes ${dropin} and restarts MariaDB)" mariadb_bind
    else
      chk__set ok "MariaDB listens on 127.0.0.1 only"
    fi
    return 0
  fi
  if [[ -f "$dropin" ]] || grep -qs 'bind-address[[:space:]]*=[[:space:]]*127\.0\.0\.1' "${FL_BREW_PREFIX:-$(fl_brew_default_prefix)}"/etc/my.cnf.d/*.cnf 2>/dev/null; then
    chk__set ok "MariaDB is not running; bind-address drop-in present"
  else
    chk__set warn "MariaDB is not running and no bind-address drop-in exists" "${FL_SELF} repair" mariadb_bind
  fi
}

chk_mariadb_utf8() {
  local dropin status mycnf
  dropin="$(fl_mariadb_utf8_dropin_path)"
  mycnf="${FL_BREW_PREFIX:-$(fl_brew_default_prefix)}/etc/my.cnf"
  status="$(fl_template_status "$dropin" "$(fl_template_render mariadb-frappe.cnf)")"
  case "$status" in
    current) chk__set ok "utf8mb4 drop-in ${dropin} is current" ;;
    foreign)
      if grep -q 'character-set-server[[:space:]]*=[[:space:]]*utf8mb4' "$dropin" 2>/dev/null; then
        chk__set ok "${dropin} sets utf8mb4 (not written by benchbar, left alone)"
      else
        chk__set warn "${dropin} exists but does not set utf8mb4" "${FL_SELF} repair" mariadb_utf8
        return 0
      fi ;;
    *) chk__set warn "utf8mb4 drop-in is ${status} (${dropin}); Frappe needs utf8mb4 server wide" "${FL_SELF} repair" mariadb_utf8; return 0 ;;
  esac
  # the drop-in only counts when my.cnf pulls the folder in. The server's
  # live charset is not queried: doctor is read only and must never read the
  # Keychain (the app runs it on a timer).
  if ! fl_mariadb_includedir_present; then
    chk__set warn "${mycnf} is missing or has no '!includedir' for my.cnf.d, so the utf8mb4 drop-in is ignored" "${FL_SELF} repair" mariadb_utf8
  fi
}

# The Chromium frappe v16 uses for Print Formats set to "chrome": the
# chromium_path from common_site_config.json, else <bench>/chromium, where
# "bench setup-chrome" (or the first chrome PDF) downloads it.
fl_chromium_path() {
  local p
  p="$(fl_site_config_value chromium_path)"
  if [[ -n "$p" ]]; then
    [[ "$p" == /* ]] || p="$(command -v "$p" 2>/dev/null || printf '%s' "$p")"
    printf '%s' "$p"
    return 0
  fi
  # the folder inside the download is named for the platform (Linux: not
  # checked against a real "bench setup-chrome", no frappe checkout was at hand)
  if fl_is_linux; then printf '%s/chromium/chrome-linux/headless_shell' "$FL_BENCH_DIR"; return 0; fi
  printf '%s/chromium/chrome-mac/headless_shell' "$FL_BENCH_DIR"
}

# wkhtmltopdf is the default PDF engine on every profile (frappe v16 still
# defaults Print Formats to it); from v16 on a Print Format can use Chromium.
chk_pdf_engine() {
  local shadow chrome="" chrome_ok=1 bin
  if [[ "$(fl_profile_major)" -ge 16 ]]; then
    bin="$(fl_chromium_path)"
    if [[ -x "$bin" ]]; then chrome="; Chromium at ${bin}"; else chrome_ok=0; chrome="; Chromium for chrome Print Formats is not downloaded yet"; fi
  fi
  case "$(fl_wkhtmltopdf_state)" in
    patched)
      shadow="$(fl_wkhtmltopdf_shadow)"
      if [[ -n "$shadow" ]]; then
        chk__set warn "patched build at $(fl_wkhtmltopdf_bin), but ${shadow} comes first on PATH and is not patched${chrome}" "$(fl_is_linux && printf 'sudo apt-get remove wkhtmltopdf' || printf 'brew uninstall wkhtmltopdf')"
      elif [[ "$chrome_ok" == "0" ]]; then
        chk__set warn "wkhtmltopdf: patched Qt build at $(fl_wkhtmltopdf_bin)${chrome}" "$(fl_fix_cmd cd "$FL_BENCH_DIR" '&&' bench setup-chrome)"
      else
        chk__set ok "wkhtmltopdf: patched Qt build at $(fl_wkhtmltopdf_bin)${chrome}"
      fi ;;
    unpatched) chk__set warn "$(fl_wkhtmltopdf_bin) is not the patched Qt build; PDFs will crash${chrome}" "${FL_SELF} repair (installs the official package, sudo)" wkhtmltopdf_install ;;
    *) chk__set warn "wkhtmltopdf is not installed; PDF printing will not work${chrome}" "${FL_SELF} repair (installs the official package, sudo)" wkhtmltopdf_install ;;
  esac
}

chk_redis_6379() {
  local who
  who="$(fl_port_listener_summary 6379)"
  if [[ -z "$who" ]]; then
    chk__set ok "nothing on 6379 (bench uses its own redis on ${FL_REDIS_QUEUE_PORT} and ${FL_REDIS_CACHE_PORT})"
  else
    chk__set warn "redis on 6379 (${who}) is not used by the bench" "brew services stop redis (only if nothing else needs it)" redis_stop
  fi
}

fl_hosts_has_site() {
  local site_re
  site_re="$(printf '%s' "$FL_SITE" | sed 's/\./\\./g')"
  grep -qE "^[[:space:]]*127\.0\.0\.1[[:space:]]+(.*[[:space:]])?${site_re}([[:space:]]|$)" "$FL_HOSTS_FILE" 2>/dev/null
}

chk_ping() {
  local code reason
  code="$(fl_site_ping_code)"
  if [[ "$code" == "200" ]]; then
    chk__set ok "http://${FL_SITE}:${FL_WEB_PORT}/api/method/ping returned 200"
    return 0
  fi
  reason="$(fl_stop_flag_reason)"
  if fl_bench_is_serving; then
    chk__set fail "bench processes are running but ping returned ${code}" "${FL_SELF} logs"
  elif fl_bench_is_running; then
    chk__set ok "services only: the bench's Redis runs, nothing serves the site (ping ${code}); ${FL_SELF} down stops it, benchup starts the bench"
  elif [[ "$reason" == "manual" || -z "$reason" && ! -f "$(fl_runner_path)" ]]; then
    chk__set ok "bench is stopped; start it with benchup"
  elif [[ "$reason" == "crash" || "$reason" == "broken" || "$reason" == "port_conflict" ]]; then
    chk__set warn "bench is paused (${reason}); fix, then benchup" "${FL_SELF} logs"
  else
    chk__set warn "bench is not running (ping ${code})" "benchup"
  fi
}

# A site folder on the bench that the running web process does not serve: its
# Host header gets a 404. Asked only while the bench runs (a stopped bench is
# never pinged), one GET per site, in bash.
chk_site_not_served() {
  local s served bad="" n=0 code end
  if ! fl_bench_is_serving; then
    chk__set ok "the bench is not running; no site is asked"
    return 0
  fi
  # as status: nobody is asked when the default site does not answer, and all the
  # probes share a 2 second budget (what is left is not judged)
  code="$(fl_site_ping_code)"
  if [[ "$code" == "000" ]]; then
    chk__set ok "the default site does not answer its ping; no other site is asked"
    return 0
  fi
  end=$((SECONDS + 2))
  while IFS= read -r s; do
    [[ -n "$s" && "$SECONDS" -lt "$end" ]] || continue
    fl_http_code_v code "$s" "$FL_WEB_PORT" /api/method/ping 1
    fl_site_served_v served "$s" "$code"
    [[ "$served" == "false" ]] && bad="${bad}${bad:+, }${s}"
    n=$((n + 1))
  done < <(fl_sites_list)
  if [[ -n "$bad" ]]; then
    chk__set warn "the web process on port ${FL_WEB_PORT} answers 404 for ${bad}: the site is in ${FL_BENCH_DIR}/sites, the running bench does not serve it" \
      "$(fl_fix_cmd "$FL_SELF" restart --bench-dir "$FL_BENCH_DIR")   (then: ${FL_SELF} status --json shows sites[].served)"
  else
    chk__set ok "the running bench serves every site it was asked about (${n})"
  fi
}

chk_hosts() {
  if fl_hosts_has_site; then
    chk__set ok "${FL_HOSTS_FILE} maps ${FL_SITE} to 127.0.0.1"
  else
    chk__set warn "${FL_HOSTS_FILE} has no entry for ${FL_SITE}" "$(fl_fix_cmd "$FL_SELF" repair --bench-dir "$FL_BENCH_DIR")   (adds '127.0.0.1 ${FL_SITE}' inside the benchbar block, with sudo)" hosts_entry
  fi
}

fl_file_mb() {
  local f="$1" bytes
  [[ -f "$f" ]] || { printf '0'; return 0; }
  # wc, not stat: BSD and GNU stat disagree on -f, and the suite runs on both
  bytes="$(wc -c <"$f" | tr -d ' ')"
  printf '%d' $((bytes / 1024 / 1024))
}

# older backups of a site that a run of bench's backup did not put back
# (site-backups.sh): only in the state folder, never pruned there
chk_kept_backups() {
  local kdir n f msg=""
  while IFS= read -r kdir; do
    [[ -n "$kdir" ]] || continue
    n=0
    for f in "$kdir"/*; do [[ -f "$f" ]] && n=$((n + 1)); done
    msg="${msg}${msg:+; }${n} file(s) of ${kdir##*/} in ${kdir}"
  done < <(fl_kept_dirs "$FL_BENCH_DIR")
  if [[ -n "$msg" ]]; then
    chk__set warn "older backups that bench's backup deleted are only in the state folder (a run was cut short): ${msg}" "${FL_SELF} repair (puts them back into the site's backup folder)" kept_backups
  else
    chk__set ok "no older backups wait in the state folder"
  fi
}

chk_logs() {
  local f mb big=""
  for f in bench.log worker.log worker.error.log; do
    mb="$(fl_file_mb "${FL_BENCH_DIR}/logs/${f}")"
    [[ "$mb" -ge "$FL_LOG_WARN_MB" ]] && big="${big} ${f} (${mb} MB)"
  done
  if [[ -n "$big" ]]; then
    chk__set warn "large logs:${big}" "${FL_SELF} repair (copies them aside and empties the live files)" rotate_logs
  else
    chk__set ok "bench.log and worker logs are under ${FL_LOG_WARN_MB} MB"
  fi
}

FL_APP_DIRS="${FL_APP_DIRS:-/Applications:$HOME/Applications}"

chk_cleanmymac() {
  local app found="" dir dirs
  dirs="$FL_APP_DIRS"
  while [[ -n "$dirs" ]]; do
    dir="${dirs%%:*}"
    [[ "$dirs" == *:* ]] && dirs="${dirs#*:}" || dirs=""
    # Setapp installs its copy in a Setapp folder inside Applications
    for app in "$dir"/CleanMyMac*.app "$dir"/Setapp/CleanMyMac*.app; do
      [[ -d "$app" ]] && found="$app"
    done
  done
  if [[ -n "$found" ]]; then
    chk__set warn "$(basename "$found") is installed; its cleanup can delete env/, node_modules and public/dist" "In CleanMyMac, add ${FL_BENCH_DIR} to the Ignore List before running any cleanup"
  else
    chk__set ok "CleanMyMac not installed"
  fi
}

# Homebrew links both mole and mo; the script installer can leave only mo,
# a name another tool (the mustache renderer) also uses
FL_MOLE_CMDS="${FL_MOLE_CMDS:-mole mo}"

fl_mole_bin() {
  local name bin
  for name in $FL_MOLE_CMDS; do
    bin="$(command -v "$name" 2>/dev/null || true)"
    [[ -n "$bin" && -f "$bin" ]] || continue
    if [[ "${name##*/}" == "mole" ]] || head -c 4096 "$bin" 2>/dev/null | grep -a -q -i 'mole'; then
      printf '%s' "$bin"
      return 0
    fi
  done
  return 1
}

# Mole's "mo purge" deletes node_modules, dist and any folder with a
# CACHEDIR.TAG (a virtualenv's env/) under ~/dev and similar folders,
# unless a line in ~/.config/mole/whitelist is the
# bench or a folder above it. Glob lines are not read: the bench counts as
# covered only by a plain path.
fl_mole_protects() {
  local dir="$1" file="$HOME/.config/mole/whitelist" line
  [[ -f "$file" ]] || return 1
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    [[ -z "$line" || "$line" == \#* ]] && continue
    [[ "$line" == "~"* ]] && line="${HOME}${line#"~"}"
    line="${line//\$\{HOME\}/$HOME}"
    line="${line//\$HOME/$HOME}"
    line="${line%/}"
    case "$line" in *\** | *\?* | *\[*) continue ;; esac
    [[ -n "$line" ]] || continue
    [[ "$dir" == "$line" || "$dir" == "$line"/* ]] && return 0
  done <"$file"
  return 1
}

chk_mole() {
  local bin fix
  bin="$(fl_mole_bin || true)"
  fix="echo $(fl_sq "$FL_BENCH_DIR") >> ~/.config/mole/whitelist"
  # a new whitelist file replaces Mole's default entries; its editor writes them first
  [[ -f "$HOME/.config/mole/whitelist" ]] || fix="run 'mo clean --whitelist' and save once (it writes Mole's defaults), then: ${fix}"
  if [[ -z "$bin" ]]; then
    chk__set ok "Mole not installed"
  elif fl_mole_protects "$FL_BENCH_DIR"; then
    chk__set ok "Mole is installed; ${FL_BENCH_DIR} is in ~/.config/mole/whitelist"
  else
    chk__set warn "Mole is installed (${bin}); 'mo purge' can delete env/, node_modules and dist folders inside the bench" "$fix"
  fi
}

# Two BenchBar.app copies, typically the cask's in /Applications and the one
# line installer's in ~/Applications: one bundle id, so Launch Services, the
# login item and the updater may each pick a different one. Which one goes
# is the user's call, so no repair action; no app is ever deleted for them.
chk_app_copies() {
  local dirs="$FL_APP_DIRS" dir apps=() app desc="" v home_app="${HOME}/Applications/BenchBar.app" fix
  while [[ -n "$dirs" ]]; do
    dir="${dirs%%:*}"
    [[ "$dirs" == *:* ]] && dirs="${dirs#*:}" || dirs=""
    [[ -d "${dir}/BenchBar.app" ]] && apps+=("${dir}/BenchBar.app")
  done
  case "${#apps[@]}" in
    0) chk__set ok "BenchBar.app is not installed"; return 0 ;;
    1) chk__set ok "one BenchBar.app (${apps[0]})"; return 0 ;;
  esac
  for app in "${apps[@]}"; do
    v="$(fl_app_bundle_version_at "$app")"
    desc="${desc}${desc:+, }${app} (${v:-version unknown})"
  done
  if [[ -n "${FL_BREW_PREFIX:-}" && -d "${FL_BREW_PREFIX}/Caskroom/benchbar-app" && -d "$home_app" ]]; then
    fix="quit BenchBar, then: mv $(fl_sq "$home_app") ~/.Trash/   (the one line installer's copy; Homebrew's cask benchbar-app is the other)"
  else
    fix="quit BenchBar, keep the copy you use and move the other to the Trash, for example: mv $(fl_sq "${apps[${#apps[@]}-1]}") ~/.Trash/"
  fi
  chk__set warn "${#apps[@]} copies share one bundle id, so macOS may open either: ${desc}" "$fix"
}

# Running benchbar benches that use this bench's web or socketio port, as
# " label:port" words; "benchbar up" asks before starting next to one.
fl_port_clash_running() {
  local f other label state wd ports clash=""
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    label="$(fl_plist_label "$f")"
    [[ "$label" == "$(fl_agent_label)" || "$label" == "$(fl_agent_label_legacy)" ]] && continue
    state="$(fl_agent_field state "$(fl_launchd_domain)/${label}")"
    [[ "$state" == "running" ]] || continue
    wd="$(fl_plist_working_dir "$f")"
    [[ -n "$wd" && "$wd" != "$FL_BENCH_DIR" && -f "$wd/sites/common_site_config.json" ]] || continue
    ports="$(sed -E -n 's/^[[:space:]]*"webserver_port"[[:space:]]*:[[:space:]]*([0-9]*).*/\1/p' "$wd/sites/common_site_config.json"; sed -E -n 's/^[[:space:]]*"socketio_port"[[:space:]]*:[[:space:]]*([0-9]*).*/\1/p' "$wd/sites/common_site_config.json")"
    for other in $ports; do
      if [[ "$other" == "$FL_WEB_PORT" || "$other" == "$FL_SOCKETIO_PORT" ]]; then clash="${clash} ${label}:${other}"; fi
    done
  done < <(fl_agent_files all)
  printf '%s' "$clash"
}

# Another bench with the same ports: a warning while it runs, and also when
# it is only configured that way (then only one of them can run at a time).
chk_port_clash() {
  local running configured next
  running="$(fl_port_clash_running)"
  # "third: 8000, 9000, 11000, 13000; other: 8000"
  configured="$(fl_port_clashes_with_benches | awk '{ if (!($2 in seen)) { order[++k] = $2; seen[$2] = $1 } else seen[$2] = seen[$2] ", " $1 }
    END { for (i = 1; i <= k; i++) { n = order[i]; sub(/.*\//, "", n); printf "%s%s: %s", (i > 1 ? "; " : ""), n, seen[order[i]] } }')"
  next="$(fl_port_next_free_offset 2>/dev/null || printf 'N')"
  if [[ -n "$running" ]]; then
    chk__set warn "another running bench uses the same port:${running}" "$(fl_fix_cmd "$FL_SELF" service --port-offset "$next" --bench-dir "$FL_BENCH_DIR")   (or stop the other bench)"
  elif [[ -n "$configured" ]]; then
    chk__set warn "another bench is set up with the same ports (${configured}); only one of them can run at a time" "$(fl_fix_cmd "$FL_SELF" service --port-offset "$next" --bench-dir "$FL_BENCH_DIR")"
  else
    chk__set ok "no other benchbar bench uses ${FL_WEB_PORT}, ${FL_SOCKETIO_PORT}, ${FL_REDIS_QUEUE_PORT} or ${FL_REDIS_CACHE_PORT}"
  fi
}

# ------------------------------------------------------------- 0.4 checks

# Reported, never flagged: the scheduler is a choice. A Procfile that does
# not match the choice shows up as "Procfile.lean is outdated".
# share_scheduler: a share setup that stopped after it paused the scheduler of every site (its marker in
# the state folder) and did not resume it. A pause without the marker is the user's and is not flagged.
chk_share_scheduler() {
  if [[ -f "${FL_STATE_DIR}/share/scheduler-paused" ]] && fl_pull_common_paused; then
    chk__set warn "the scheduler of every site on this bench is paused: a share setup stopped before it could resume it" "$(fl_fix_cmd cd "$FL_BENCH_DIR" '&&' bench config remove-common-config pause_scheduler)" share_resume
  else
    chk__set ok "no share setup left the scheduler paused"
  fi
}

chk_scheduler() {
  if fl_scheduler_enabled; then
    chk__set ok "on: Procfile.lean runs bench schedule (off: benchbar service --without-schedule)"
  else
    chk__set ok "off, scheduled jobs do not run (on: benchbar service --with-schedule)"
  fi
}

# fl_login_mariadb_p: Homebrew's MariaDB service starts at login: its agent file is in
# ~/Library/LaunchAgents (brew services start writes it, brew services stop removes it). A file
# test, no brew. Linux: not looked at here (the apt service starts at boot on every machine).
fl_login_mariadb_p() {
  fl_is_linux && return 1
  [[ -e "$HOME/Library/LaunchAgents/homebrew.mxcl.${FL_MARIADB_FORMULA:-mariadb@10.11}.plist" ]]
}

# low_ram_autostart (issue 307): a Mac or Linux machine with 8 GB of RAM or less where the bench
# (its agent has RunAtLoad) or Homebrew's MariaDB starts at login. They use about 1 to 1.5 GB all
# day, whether or not anybody works on the bench. A WARN, never a FAIL, and acknowledged like any
# other. The RAM in the message is rounded to half a GB (an acknowledgement ends when the message
# changes); benchbar status --json has the exact figures. The only program it starts is one ps,
# and only when it warns, so doctor --quick keeps it.
chk_low_ram_autostart() {
  local total gb items="" verb bench_at_login=0 db_at_login=0 label f use root="" kb_bench kb_db kb_redis gbuse fix action="" formula
  fl_ram_total_bytes_v total
  if [[ -z "$total" ]]; then chk__set ok "the memory of this machine could not be read: nothing to compare"; return 0; fi
  fl_gb_text_v gb "$total"
  if ! fl_ram_is_low "$total"; then chk__set ok "${gb} of RAM: enough to let the bench start at login"; return 0; fi
  fl_agent_label_v label
  fl_agent_file_v f "$label"
  if [[ -f "$f" ]] && fl_autostart_enabled; then bench_at_login=1; fi
  if fl_login_mariadb_p; then db_at_login=1; fi
  if [[ "$bench_at_login$db_at_login" == "00" ]]; then
    chk__set ok "${gb} of RAM, and neither the bench nor MariaDB starts at login"
    return 0
  fi
  [[ "$bench_at_login" != "1" ]] || items="the bench"
  [[ "$db_at_login" != "1" ]] || items="${items}${items:+ and }MariaDB"
  verb=starts; [[ "$bench_at_login$db_at_login" != "11" ]] || verb=start
  # what they use now: the runner's tree (when it runs), MariaDB and a Redis nobody started with the bench
  fl_state_json_read
  if [[ "$SJ_PID" =~ ^[0-9]+$ ]] && fl_pid_alive "$SJ_PID"; then root="$SJ_PID"; fi
  fl_ram_use_v use "$root"
  if [[ -n "$use" ]]; then
    read -r kb_bench kb_db kb_redis <<<"$use"
    fl_gb_text_v gbuse "$(( (kb_bench + kb_db + kb_redis) * 1024 ))"
    [[ "$gbuse" == under* ]] || gbuse="about ${gbuse}"
    chk__set warn "${gb} of RAM, and ${items} ${verb} at login: they use ${gbuse} now, also when you do not use the bench"
  else
    chk__set warn "${gb} of RAM, and ${items} ${verb} at login: they use 1 GB or more, also when you do not use the bench"
  fi
  if [[ "$bench_at_login" == "1" ]]; then
    fix="$(fl_fix_cmd "$FL_SELF" autostart off --bench-dir "$FL_BENCH_DIR")"; action=autostart_off
  else
    formula="${FL_MARIADB_FORMULA:-mariadb@10.11}"
    fix="brew services stop ${formula}   (only if no other bench or tool needs it)"
  fi
  CHK_FIX="$fix"; CHK_ACTION="$action"
}

chk_full_disk_access() {
  # Full Disk Access belongs to the app that runs bench init (Terminal);
  # BenchBar never needs it, so its own answer would only mislead
  if [[ "${__CFBundleIdentifier:-}" == "$FL_APP_BUNDLE_ID" ]]; then
    chk__set ok "not checked from BenchBar (it matters for the Terminal that runs bench init)"
    return 0
  fi
  if fl_crontab_denied; then
    chk__set warn "crontab is not readable (Operation not permitted): bench init and bench setup backups fail without Full Disk Access" \
      "System Settings > Privacy & Security > Full Disk Access: add Terminal (or the app that runs benchbar), then open a new window"
  else
    chk__set ok "crontab is readable"
  fi
}

# The tools as the bench's processes see them: launchd's PATH, not the
# caller's. nvm's node lives in a shell PATH only, so bench never sees it.
fl_bench_which() {
  PATH="$(fl_launchd_path_value)" command -v "$1" 2>/dev/null || true
}

chk_toolchain_node() {
  local node where ver major
  if [[ -x "${FL_BENCH_DIR}/env/bin/node" ]]; then node="${FL_BENCH_DIR}/env/bin/node"; where="env/bin/node"
  else node="$(fl_bench_which node)"; where="$node"; fi
  if [[ -z "$node" ]]; then
    if [[ -d "$HOME/.nvm" ]]; then
      chk__set warn "no node on the bench's PATH (nvm's node is only on your shell's PATH, bench does not see it)" "brew install ${FL_NODE_FORMULA}" node_install
    else
      chk__set warn "no node on the bench's PATH" "brew install ${FL_NODE_FORMULA}" node_install
    fi
    return 0
  fi
  ver="$("$node" --version 2>/dev/null | tr -d 'v' || true)"
  major="${ver%%.*}"
  if [[ "$major" == "$FL_NODE_MAJOR" ]]; then
    chk__set ok "Node ${ver} at ${where}, profile ${FL_TEAM_PROFILE:-$FL_PROFILE} expects ${FL_NODE_MAJOR}"
  elif [[ "$where" == "env/bin/node" ]]; then
    # bench put it there; brew cannot change it
    chk__set warn "Node ${ver:-unknown} at ${where}, profile ${FL_TEAM_PROFILE:-$FL_PROFILE} expects ${FL_NODE_MAJOR}" "brew install ${FL_NODE_FORMULA}, then remove $(chk__q "${FL_BENCH_DIR}/env/bin/node") so the bench uses $(chk__q "${FL_BREW_PREFIX}/opt/${FL_NODE_FORMULA}/bin/node")"
  else
    # the profile's formula is not installed (a profile that moved to a
    # newer Node, or a formula Homebrew removed): repair installs it, and the
    # bench's PATH puts it first; the old formula stays until you remove it
    chk__set warn "Node ${ver:-unknown} at ${where}, profile ${FL_TEAM_PROFILE:-$FL_PROFILE} expects ${FL_NODE_MAJOR}" "brew install ${FL_NODE_FORMULA}   (the bench's PATH puts ${FL_BREW_PREFIX}/opt/${FL_NODE_FORMULA}/bin first)" node_install
  fi
}

chk_toolchain_yarn() {
  local yarn ver
  yarn="$(fl_bench_which yarn)"
  if [[ -z "$yarn" ]]; then
    chk__set warn "no yarn on the bench's PATH (bench build needs it)" "$(fl_npm_bin) install -g yarn@${FL_PIN_YARN}" yarn_install
    return 0
  fi
  ver="$("$yarn" --version 2>/dev/null || true)"
  chk__set ok "yarn ${ver:-found} at ${yarn}"
}

# uv: frappe-bench 5.31 and later make the bench env with "uv venv" and install
# into it with "uv pip install" (bench setup env, get-app, setup requirements),
# whoever installed the bench command itself. Phase 00 installs uv from 0.9.0;
# a Mac whose bench came from pipx before that has none, and found out when a
# repair had already moved the env aside (issue 188). Looked for where the CLI
# looks (PATH, Homebrew's bin, ~/.local/bin): the CLI runs those bench commands,
# not the bench's processes. No program is started, so --quick keeps it.
chk_toolchain_uv() {
  if fl_uv_on_path; then
    chk__set ok "uv at $(command -v uv)"
  else
    chk__set warn "uv is not installed: bench (frappe-bench 5.31 and later) needs it to rebuild the env, to add an app and to update one" "brew install uv" uv_install
  fi
}

# The version of the MariaDB server listening on 3306: its own binary when
# ps can name it, else the installed mariadb formula. Never logs in, so the
# Keychain is never read.
fl_mariadb_server_version() {
  local pid bin f
  pid="$(fl_port_listener_pid 3306)"
  if [[ -n "$pid" ]]; then
    bin="$(ps -o command= -p "$pid" 2>/dev/null | awk '{print $1}' || true)"
    if [[ "$bin" == */mariadbd && -x "$bin" ]]; then
      "$bin" --version 2>/dev/null | fl_parse_mariadb_version | awk 'NR==1'
      return 0
    fi
  fi
  for f in "$FL_MARIADB_FORMULA" mariadb@11.8 mariadb@11.4 mariadb@10.11 mariadb@10.6 mariadb; do
    if [[ -x "${FL_BREW_PREFIX}/opt/${f}/bin/mariadb" ]]; then
      "${FL_BREW_PREFIX}/opt/${f}/bin/mariadb" --version 2>/dev/null | fl_parse_mariadb_version | awk 'NR==1'
      return 0
    fi
  done
}

# The range each profile accepts (release-profiles.tsv): v16's is frappe's
# own check_compatible_versions (10.6 to 11.8); v15's code warns above 10.8,
# a stale bound, so its range ends at the 10.11 the v15 docs install.
# Outside the range is a warning, as it is in frappe.
fl_mm_num() { printf '%s' "$1" | awk -F. '{printf "%d%03d", $1, $2}'; }

chk_mariadb_version() {
  local ver mm
  if [[ -z "$(fl_port_listener_pid 3306)" ]]; then
    chk__set warn "nothing listens on 3306: MariaDB is not running" "brew services start ${FL_MARIADB_FORMULA}"
    return 0
  fi
  ver="$(fl_mariadb_server_version)"
  mm="$(fl_mm_num "$ver")"
  if [[ -z "$ver" ]]; then
    chk__set ok "MariaDB listens on 3306 (version not readable)"
  elif [[ "$mm" -lt "$(fl_mm_num "$FL_MARIADB_MIN")" ]]; then
    chk__set warn "MariaDB ${ver} is older than ${FL_MARIADB_MIN}, the oldest profile ${FL_PROFILE} supports" "brew install ${FL_MARIADB_FORMULA}"
  elif [[ "$mm" -gt "$(fl_mm_num "$FL_MARIADB_MAX")" ]]; then
    chk__set warn "MariaDB ${ver} is newer than ${FL_MARIADB_MAX}, the newest profile ${FL_PROFILE} is tested with" "brew install ${FL_MARIADB_FORMULA}"
  else
    chk__set ok "MariaDB ${ver} on 3306 (profile ${FL_PROFILE} accepts ${FL_MARIADB_MIN} to ${FL_MARIADB_MAX})"
  fi
}

chk_toolchain_pkgconfig() {
  local pc ver
  pc="$(fl_bench_which pkg-config)"
  if [[ -z "$pc" ]]; then
    chk__set warn "no pkg-config on the bench's PATH (mysqlclient for frappe v16 needs it)" "brew install pkgconf mariadb-connector-c"
    return 0
  fi
  ver="$("$pc" --version 2>/dev/null || true)"
  if PKG_CONFIG_PATH="${FL_BREW_PREFIX}/opt/mariadb-connector-c/lib/pkgconfig" "$pc" --exists libmariadb 2>/dev/null; then
    chk__set ok "pkg-config ${ver} finds mariadb-connector-c"
  else
    chk__set warn "pkg-config ${ver} does not find mariadb-connector-c (libmariadb)" "brew install mariadb-connector-c"
  fi
}

# The interpreter named in honcho's shebang, when it is a Python.
fl_honcho_python() {
  local line py
  [[ -n "$FL_HONCHO" && -f "$FL_HONCHO" ]] || return 0
  line="$(head -n1 "$FL_HONCHO" 2>/dev/null || true)"
  py="${line#\#!}"; py="${py%% *}"
  case "$py" in */python*) [[ -x "$py" ]] && printf '%s' "$py" ;; esac
  return 0
}

# honcho 1.x imports pkg_resources, which Python 3.12 and later only have
# with setuptools installed; honcho 2.0 no longer needs it.
chk_honcho_setuptools() {
  local py
  py="$(fl_honcho_python)"
  if [[ -z "$py" ]]; then
    chk__set ok "skipped: honcho is not a Python script here"
    return 0
  fi
  if "$py" -c 'import honcho.command' >/dev/null 2>&1; then
    chk__set ok "honcho imports cleanly with ${py}"
  elif "$py" -c 'import pkg_resources' >/dev/null 2>&1; then
    chk__set warn "honcho does not import with ${py}" "${py} -c 'import honcho.command'   (shows the error)"
  else
    chk__set warn "honcho needs pkg_resources, which ${py} lacks (No module named 'pkg_resources')" "${FL_SELF} repair (installs setuptools into honcho's venv only)" honcho_setuptools
  fi
}

# OBJC_DISABLE_INITIALIZE_FORK_SAFETY and NO_PROXY keep macOS from killing
# forked workers; the agent plist sets them and honcho's children inherit.
chk_fork_safety() {
  local plist missing="" after
  # the unit sets NO_PROXY itself and macOS' fork check does not exist on Linux
  if declare -F fl_is_linux >/dev/null && fl_is_linux; then chk__set ok "skipped: macOS only"; return 0; fi
  plist="$(fl_agent_plist_path)"
  if [[ ! -f "$plist" ]]; then
    chk__set ok "skipped: no agent plist yet"
    return 0
  fi
  # the key and the line after it, read whole: "grep | grep -q" under
  # pipefail failed when grep -q quit before the first grep finished writing
  after="$(grep -A1 -F '<key>OBJC_DISABLE_INITIALIZE_FORK_SAFETY</key>' "$plist" 2>/dev/null || true)"
  [[ "$after" == *'<string>YES</string>'* ]] || missing="${missing} OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES"
  after="$(grep -A1 -F '<key>NO_PROXY</key>' "$plist" 2>/dev/null || true)"
  [[ "$after" == *'<string>*</string>'* ]] || missing="${missing} NO_PROXY=*"
  if [[ -n "$missing" ]]; then
    chk__set warn "the agent does not pass${missing} to the workers" "${FL_SELF} repair" write_plist
  else
    chk__set ok "the agent passes OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES and NO_PROXY=* to every process"
  fi
}

# A killed "bench start" leaves redis, socketio or gunicorn on the bench's
# ports; the agent then cannot start. honcho running (benchfg or the agent)
# means the listeners are its own.
# Listeners on the bench's ports while nothing of the bench runs. Only a
# listener whose working folder is inside the bench is a leftover "down" may
# stop. One whose folder lsof cannot read is reported, not stopped: it may be
# another bench's or another program's, and benchbar never kills on a guess.
chk_orphans() {
  local port who pid cwd held="" redis_held="" unknown="" foreign="" first_unknown=""
  [[ "$(fl_agent_field state)" == "running" ]] && { chk__set ok "the agent runs this bench"; return 0; }
  if [[ -n "$(fl_bench_any_honcho_pids)" ]]; then
    chk__set ok "honcho is running (benchfg or bench start)"
    return 0
  fi
  for port in $(fl_bench_ports_csv | tr ',' ' '); do
    who="$(fl_port_listener_summary "$port")"
    [[ -n "$who" ]] || continue
    pid="${who% *}"
    cwd="$(fl_pid_cwd "$pid")"
    if [[ -z "$cwd" ]]; then
      unknown="${unknown}${unknown:+, }${port} (pid ${pid} ${who#* })"; first_unknown="${first_unknown:-$pid}"
    elif [[ "$cwd" == "$FL_BENCH_DIR" || "$cwd" == "$FL_BENCH_DIR"/* ]]; then
      if [[ "$port" == "$FL_REDIS_QUEUE_PORT" || "$port" == "$FL_REDIS_CACHE_PORT" ]]; then
        redis_held="${redis_held}${redis_held:+, }${port} (pid ${pid} ${who#* })"
      else
        held="${held}${held:+, }${port} (pid ${pid} ${who#* })"
      fi
    else
      foreign="${foreign}${foreign:+, }${port} (pid ${pid} ${who#* } in ${cwd})"
    fi
  done
  # every holder is named in one line, so a second doctor is not needed to
  # learn about the ones "down" will leave; the fix is for the first kind found
  if [[ -z "$held$unknown$foreign" && -n "$redis_held" ]]; then
    # the bench's own Redis and nothing else: up --services-only, which down stops
    chk__set ok "services only: the bench's Redis runs on ${redis_held}; ${FL_SELF} down stops it"
    return 0
  fi
  held="${held}${held:+${redis_held:+, }}${redis_held}"
  if [[ -z "$held$unknown$foreign" ]]; then
    chk__set ok "no stale process holds ${FL_WEB_PORT}, ${FL_SOCKETIO_PORT}, ${FL_REDIS_QUEUE_PORT} or ${FL_REDIS_CACHE_PORT}"
    return 0
  fi
  local msg="" fix=""
  [[ -z "$held" ]] || msg="stale processes hold this bench's ports: ${held}"
  [[ -z "$unknown" ]] || msg="${msg}${msg:+; }processes hold this bench's ports and their working folder cannot be read, so benchbar will not stop them: ${unknown}"
  [[ -z "$foreign" ]] || msg="${msg}${msg:+; }other programs hold this bench's ports (not this bench's to stop): ${foreign}"
  if [[ -n "$held" ]]; then fix="${FL_SELF} down   (or benchbar restart)"
  elif [[ -n "$unknown" ]]; then fix="$(fl_is_linux && printf 'ss -ltnp' || printf 'lsof -p %s' "$first_unknown")   (check whose it is; kill it yourself if it is this bench's leftover)"
  else fix="$(fl_fix_cmd "$FL_SELF" ports setup -- "$FL_BENCH_DIR")   (or stop that program)"; fi
  chk__set warn "$msg" "$fix"
}

# Apps: local reads only (apps.txt, the folders, git), never bench or the
# network. repair has no action for them: changing code is a person's call.
chk_apps_txt() {
  local app missing="" unlisted n=0
  while IFS= read -r app; do
    [[ -n "$app" ]] || continue
    n=$((n + 1))
    [[ -d "$(fl_app_path "$app")" ]] || missing="${missing}${missing:+ }${app}"
  done < <(fl_apps_txt)
  unlisted="$(fl_apps_unlisted | tr '\n' ' ')"; unlisted="${unlisted% }"
  if [[ -n "$missing" ]]; then
    chk__set fail "sites/apps.txt lists ${missing} but apps/ has no such folder (every bench command fails to import it)" "$(fl_fix_cmd benchbar app add "${missing%% *}" --bench-dir "$FL_BENCH_DIR")"
  elif [[ -n "$unlisted" ]]; then
    chk__set warn "apps/${unlisted// /, apps/} is a git app that is not in sites/apps.txt (a get-app that did not finish?)" "mv $(chk__q "${FL_BENCH_DIR}/apps/${unlisted%% *}") ~/$(chk__q "${unlisted%% *}.aside"), then: benchbar app add <its git URL>"
  else
    chk__set ok "${n} apps in sites/apps.txt, all present"
  fi
}

chk_app_branch_policy() {
  local app want cur off="" fix="" n=0
  fl_facts_wait_warm
  while IFS= read -r app; do
    if [[ -z "$app" ]] || ! fl_app_has_git "$app"; then continue; fi
    want="$(fl_app_policy_branch "$app")"
    [[ -n "$want" ]] || continue
    cur="$(fl_app_branch "$app")"
    [[ -n "$cur" ]] || continue
    n=$((n + 1))
    if [[ "$cur" != "$want" ]]; then
      off="${off}${off:+, }${app} is on ${cur} (policy ${want})"
      [[ -n "$fix" ]] || fix="$(fl_fix_cmd cd "${FL_BENCH_DIR}/apps/${app}" '&&' git fetch "$(fl_app_remote "$app")" "$want" '&&' git checkout "$want")   (only if you meant to follow the policy)"
    fi
  done < <(fl_apps_txt)
  if [[ -n "$off" ]]; then
    chk__set warn "${off}" "$fix"
  elif [[ "$n" == "0" ]]; then
    chk__set ok "no app with a branch policy is a git checkout"
  else
    chk__set ok "${n} app(s) on the branch config/apps.tsv names for ${FL_PROFILE}"
  fi
}

# An app update or app add that stopped half way leaves a record (apps.sh,
# "pending operations"); one row per record. Local reads only: the record
# itself, no git and no bench.
# fl__chk_pending OP WHAT COMMAND
fl__chk_pending() {
  local dir f n=0 kinds st kind msg
  dir="$(fl_pending_dir)"
  if [[ -d "$dir" ]]; then
    for f in "$dir"/*.json; do
      # the pattern itself when the folder holds no record (a temp file left
      # by a write that failed): nothing to report
      [[ -e "$f" ]] || continue
      if ! fl_pending_read "$f"; then
        # an unreadable record is reported once, by the update check
        [[ "$1" != "app_update" ]] || { n=$((n + 1)); msg="${f##*/}"; msg="${msg%.json}"; CHK_MORE+=("warn"$'\037'"the pending record of ${msg} cannot be read; no step runs from it"$'\037'"$(fl_fix_cmd benchbar app update "$msg" --discard-pending --bench-dir "$FL_BENCH_DIR")"$'\037'); }
        continue
      fi
      [[ "$PD_OP" == "$1" ]] || continue
      n=$((n + 1))
      kinds=""
      for st in ${PD_STEPS[@]+"${PD_STEPS[@]}"}; do kind="${st%%|*}"; kinds="${kinds}${kinds:+, }${kind}"; done
      msg="${2} of ${PD_APP} did not finish${PD_FAILED:+: stopped at ${PD_FAILED}}${PD_REASON:+ (${PD_REASON})}; ${#PD_STEPS[@]} step(s) left${kinds:+ (${kinds})}"
      # shellcheck disable=SC2086  # COMMAND is two words ("app update")
      CHK_MORE+=("warn"$'\037'"${msg}"$'\037'"$(fl_fix_cmd benchbar ${3} "$PD_APP" --bench-dir "$FL_BENCH_DIR")"$'\037')
    done
  fi
  [[ "$n" -gt 0 ]] || chk__set ok "no unfinished ${2}"
}

chk_app_update_pending() { fl__chk_pending app_update "app update" "app update"; }
chk_app_add_pending() { fl__chk_pending app_add "app add" "app add"; }
