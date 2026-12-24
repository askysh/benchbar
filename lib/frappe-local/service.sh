#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are shared with the other lib files
#
# service.sh: context for one bench (paths, profile, rendered templates) and
# the daily commands: up, down, restart, status, logs, fg, watch, autostart,
# uninstall-service.

FL_R_RUNNER=""
FL_R_PLIST=""
FL_PROFILE_SOURCE=""
FL_R_PROCFILE=""
FL_R_LISTEN_PY=""
FL_R_LISTEN_JS=""
FL_R_HELPERS=""
# 1 once fl_render_all filled the six variables above for the current context
FL_RENDERED=0
# 1 once the three of them that up and restart read (the Procfile and its two listen files) are filled
FL_RENDERED_PROCFILE=0
FL_CRASH_MAX_STARTS="${FL_CRASH_MAX_STARTS:-3}"
FL_CRASH_WINDOW="${FL_CRASH_WINDOW:-600}"
FL_UP_WAIT_SECS="${FL_UP_WAIT_SECS:-45}"

# fl_context_init [BENCH_DIR_FLAG] [SITE_FLAG] [PROFILE_FLAG]
#
# FL_CONTEXT_LIGHT=1 (status, list, ports check: they only read) stops after
# the bench, site, ports and label: no profile, team profile, brew, uname,
# honcho or rendered templates, which only the commands that write or check
# files use. Each file is read once, into the caches of state.sh and
# benchinfo.sh.
fl_context_init() {
  local profile="${3:-}"
  fl_bench_detect "${1:-}"
  fl_bench_hash_prime
  if [[ "${FL_CONTEXT_LIGHT:-0}" == "1" ]]; then
    fl_bstate_prime
    fl_site_config_prime
    fl_site_detect "${2:-}"
    fl_ports_detect
    fl_agent_label_prime
    FL_CONTEXT_READY=1
    return 0
  fi
  fl_site_detect "${2:-}"
  fl_ports_detect
  fl_known_benches_prime
  fl_agent_label_prime
  # a mutating run (it holds the state lock) also takes this bench's own
  # lock, so CLIs with different state folders meet on the bench
  fl_lock_bench_acquire
  # a bench set up from a team profile keeps following it while the file
  # exists and parses; otherwise its base (stored as PROFILE) takes over
  if [[ -z "$profile" ]] && declare -F fl_team_profile_file >/dev/null; then
    local team team_file
    team="$(fl_bstate_get TEAM_PROFILE 2>/dev/null || true)"
    if [[ -n "$team" ]] && team_file="$(fl_team_profile_file "$team")" && fl_team_profile_read "$team_file"; then profile="$team"; fi
  fi
  # FL_PROFILE_SOURCE says how the profile was chosen: flag, team, stored
  # (the bench's state), detected (apps/frappe's major matched a profile) or
  # default. "default" means no profile claims this bench: a Frappe major no
  # profile knows (develop, v17, v14), or no apps/frappe yet. The checks
  # that compare the env with the profile must not act on a default.
  FL_PROFILE_SOURCE="default"
  if [[ -n "$profile" ]]; then
    FL_PROFILE_SOURCE="flag"
    [[ -z "${3:-}" ]] && FL_PROFILE_SOURCE="team"
  fi
  if [[ -z "$profile" ]]; then
    profile="$(fl_bstate_get PROFILE 2>/dev/null || true)"
    [[ -n "$profile" ]] && FL_PROFILE_SOURCE="stored"
  fi
  if [[ -z "$profile" ]]; then
    profile="$(fl_profile_detect "$FL_BENCH_DIR")"
    [[ -n "$profile" ]] && FL_PROFILE_SOURCE="detected"
  fi
  [[ -n "$profile" ]] || profile="$(fl_default_profile)"
  fl_load_profile "$profile"
  # the MariaDB formula this bench was set up with; detection of the running
  # server happens only when a bench is set up (fl_remember_bench, phases 00
  # and 01), so daily commands never look at port 3306
  FL_MARIADB_FORMULA_PINNED="$(fl_bstate_get MARIADB_FORMULA 2>/dev/null || true)"
  [[ -n "$FL_MARIADB_FORMULA_PINNED" ]] && fl_mariadb_prefer_running
  if fl_is_linux; then
    # no Homebrew on Linux: the toolchain paths come from uv, fnm and apt
    FL_BREW_PREFIX=""
  elif command -v brew >/dev/null 2>&1; then
    FL_BREW_PREFIX="$(brew --prefix 2>/dev/null || fl_brew_default_prefix)"
  else
    FL_BREW_PREFIX="${FL_BREW_PREFIX:-$(fl_brew_default_prefix)}"
  fi
  FL_ARCH="$(uname -m)"
  fl_honcho_resolve || true
  # the service files are rendered when a command first reads them
  # (fl_render_ensure): most commands never do, and the render was two thirds
  # of what a down, a site list or an app command cost. Until then the six
  # variables are unset, so a reader that forgot fl_render_ensure stops the
  # run (set -u) and cannot compare or write an empty file.
  fl_render_forget
  FL_CONTEXT_READY=1
}

# The MariaDB formula of the default bench, when that is another bench than this one: the one it has on
# record, else its profile's, as that bench itself would write it. What this bench uses never counts.
# Nothing when this bench is the default (its own is loaded), or on Linux (apt's needs no PATH).
fl_rc_mariadb() {
  local def db row
  ! fl_is_linux || return 0
  def="$(fl_state_get BENCH_DIR 2>/dev/null || true)"
  [[ -n "$def" && -d "$def" && "${FL_MAKE_DEFAULT:-0}" != "1" ]] || return 0
  ! fl_same_path "$def" "$FL_BENCH_DIR" || return 0
  db="$(fl_bstate_get_for "$def" MARIADB_FORMULA)"
  if [[ -z "$db" ]]; then
    # (in steps: bash 3.2 mangles a here string with a quoted $( ) inside a quoted $( ))
    row="$(fl_rc_profile)"; row="$(fl_profile_toolchain "$row")"
    IFS='|' read -r _ _ _ _ db _ <<<"$row"
  fi
  printf '%s' "$db"
}

# The profile the shell block's PATH follows: the default bench's, so
# setting up a second bench never changes the Python and Node of the shell.
# A team profile by its own name: it may have a node or python of its own.
fl_rc_profile() {
  local def p="" file
  def="$(fl_state_get BENCH_DIR 2>/dev/null || true)"
  # --make-default: this bench is (or, in a dry run, would be) the default
  if [[ -z "$def" || ! -d "$def" || "${FL_MAKE_DEFAULT:-0}" == "1" ]] || fl_same_path "$def" "$FL_BENCH_DIR"; then
    printf '%s' "${FL_TEAM_PROFILE:-$FL_PROFILE}"
    return 0
  fi
  # the team profile while its file exists and parses, else its base, as in fl_context_init
  p="$(fl_bstate_get_for "$def" TEAM_PROFILE)"
  if [[ -n "$p" ]] && declare -F fl_team_profile_file >/dev/null && file="$(fl_team_profile_file "$p")" && ( fl_team_profile_read "$file" ); then
    printf '%s' "$p"
    return 0
  fi
  p="$(fl_bstate_get_for "$def" PROFILE)"
  [[ -n "$p" ]] || p="$(fl_profile_detect "$def")"
  printf '%s' "${p:-$FL_PROFILE}"
}

# The scheduler is opt in per bench (service --with-schedule). FL_SCHEDULER
# overrides the stored value while a plan is being made.
fl_scheduler_enabled() {
  local v="${FL_SCHEDULER:-}"
  [[ -n "$v" ]] || v="$(fl_bstate_get SCHEDULER 2>/dev/null || true)"
  [[ "$v" == "on" ]]
}

# Where the dev web server and socketio listen is per bench: "local" (the
# default, 127.0.0.1 only) or "all" (every interface, what frappe does on
# its own). benchbar listen local|all stores it; FL_LISTEN overrides the
# stored value while a plan is being made. Only "all" is ever written, so a
# bench with no value is local.
fl_listen_mode() {
  local v="${FL_LISTEN:-}"
  [[ -n "$v" ]] || v="$(fl_bstate_get LISTEN 2>/dev/null || true)"
  [[ "$v" == "all" ]] && printf all || printf local
}
fl_listen_is_all() { [[ "$(fl_listen_mode)" == "all" ]]; }

fl_autostart_enabled() {
  [[ "$(fl_bstate_get AUTOSTART 2>/dev/null || true)" != "off" ]]
}

# fl_render_forget: what was rendered no longer counts (a new context)
fl_render_forget() {
  FL_RENDERED=0
  FL_RENDERED_PROCFILE=0
  unset FL_R_RUNNER FL_R_PLIST FL_R_PROCFILE FL_R_LISTEN_PY FL_R_LISTEN_JS FL_R_HELPERS
}

# fl_render_ensure: FL_R_* hold the service files of this context. Every
# function that reads one calls this first, in its own shell and not inside
# a $( ), or each subshell would render again. The Procfile and the listen
# files are not rendered again when fl_render_procfile_ensure did them.
fl_render_ensure() {
  [[ "$FL_RENDERED" == "1" ]] && return 0
  fl_render_procfile_ensure
  fl_render_rest
  FL_RENDERED=1
}

# fl_render_procfile_ensure: FL_R_PROCFILE, FL_R_LISTEN_PY and FL_R_LISTEN_JS
# hold the Procfile and the listen files of this context. The functions that
# read only these (fl_listen_files_stale, act_write_procfile: what up and
# restart ask) call this and not fl_render_ensure: the runner (288 lines), the
# agent's plist and the shell helpers are half of a full render, and a hash
# program each. Same rule as above: not inside a $( ).
fl_render_procfile_ensure() {
  [[ "$FL_RENDERED_PROCFILE" == "1" ]] && return 0
  fl_render_procfile
  FL_RENDERED_PROCFILE=1
}

# fl_render_all: everything again. The commands that change what the files
# say (ports, site, scheduler, listen mode) call it after the change.
fl_render_all() {
  fl_render_procfile
  FL_RENDERED_PROCFILE=1
  fl_render_rest
  FL_RENDERED=1
}

# fl_render_rest: the runner, the agent's plist (or the systemd unit) and the
# shell helpers; the Procfile and the listen files are fl_render_procfile's
fl_render_rest() {
  local honcho="${FL_HONCHO:-${FL_BENCH_DIR}/env/bin/honcho}" run_at_load=true
  # a path or site the templates cannot carry renders escaped here (doctor
  # reports it as bench_path); the commands that write or start call
  # fl_require_plain_bench first and refuse
  fl_autostart_enabled || run_at_load=false
  fl_runner_extra_args
  FL_R_RUNNER="$(fl_template_render bench-run.sh \
    "BENCH_DIR=${FL_BENCH_DIR}" \
    "BENCH_NAME=${FL_BENCH_NAME}" \
    "HONCHO=${honcho}" \
    "PORTS=$(fl_bench_ports_csv)" \
    "SITE=${FL_SITE}" \
    "WEB_PORT=${FL_WEB_PORT}" \
    "CLI_VERSION=${FL_VERSION:-0}" \
    "LABEL=$(fl_agent_label)" \
    "MAX_STARTS=${FL_CRASH_MAX_STARTS}" \
    "WINDOW=${FL_CRASH_WINDOW}" \
    ${FL_RUNNER_EXTRA[@]+"${FL_RUNNER_EXTRA[@]}"})"
  # the agent's plist, or the systemd unit on Linux
  fl_render_agent "$run_at_load"
  FL_R_HELPERS="$(fl_rc_helpers_render "$(fl_rc_profile)" "$(fl_helpers_cli)" "$(fl_rc_mariadb)")"
}

# The Procfile and, for the default "local" listen mode, the two files its web
# and socketio lines start with (fl_listen_dir). In "all" mode the lines are
# plain "bench serve" and "bench socketio", as before 0.9.0, and no file is
# rendered. The tokens hold a $ and double quotes for the shell that honcho
# runs the line in. The paths start at $PWD, the bench folder (honcho starts
# the line there), and are absolute for a reason: "bench serve" changes into
# sites/ before it starts the dev server, and a relative PYTHONPATH entry would
# then point at sites/config/benchbar-listen, which does not exist. The
# quotes keep a bench path with spaces in one piece (node splits NODE_OPTIONS on spaces and
# reads a double quoted part as one word).
fl_render_procfile() {
  local web_env="" socketio_env=""
  FL_R_LISTEN_PY=""; FL_R_LISTEN_JS=""
  if ! fl_listen_is_all; then
    # shellcheck disable=SC2016  # the shell of the Procfile line expands these
    web_env='PYTHONPATH="$PWD/config/benchbar-listen${PYTHONPATH:+:$PYTHONPATH}" '
    # shellcheck disable=SC2016
    socketio_env='NODE_OPTIONS="--require \"$PWD/config/benchbar-listen/socketio.js\" ${NODE_OPTIONS:-}" '
    FL_R_LISTEN_PY="$(fl_template_render listen-sitecustomize.py)"
    FL_R_LISTEN_JS="$(fl_template_render listen-socketio.js)"
  fi
  FL_R_PROCFILE="$(fl_template_render Procfile.lean "WEB_PORT=${FL_WEB_PORT}" "WEB_ENV=${web_env}" "SOCKETIO_ENV=${socketio_env}" \
    "SCHEDULE=$(fl_scheduler_enabled && printf 'schedule: bench schedule')")"
}

# fl_helpers_cli: the benchbar the helper block runs. FL_SELF, except for
# the app's CLI, whose FL_SELF is the link BenchBar.app keeps in
# ~/.local/state/benchbar/bin: that link goes with the app (uninstalled, or
# dragged to the Trash), and every helper with it. So the block names
# Homebrew's or the installer's copy when one hands off to this CLI: it
# runs the app's CLI while the app is there, and itself once it is gone. A
# recorded copy that hands off is kept, whichever copy runs this (both lead
# here, and rewriting the block on every switch between them would only
# churn ~/.zshrc); with none recorded, the copy that handed off to this run
# comes first, then Homebrew's, then the installer's. The link is the last
# resort, when nothing else is installed.
# An app copy BenchBar.app did not register (a build in Xcode's folder, a
# second copy of the app) records its own path, which goes with that
# build. The block keeps what it names, unless that is gone or an app's
# own CLI, and otherwise names what benchbar in Terminal runs: Homebrew's
# copy, the installer's, or the app's link. Only with none of them does it
# name this copy.
fl_helpers_cli() {
  local recorded c
  if [[ "${FL_INSTALL_KIND:-}" == app ]]; then
    fl_rc_recorded_cli_v recorded "$(fl_rc_file)"
    if [[ "$FL_SELF" != "$FL_APP_CLI" ]]; then
      case "$recorded" in */BenchBar.app/Contents/Resources/cli/benchbar) recorded="" ;; esac
      for c in "$recorded" "$(fl_brew_cli)" "${FL_MANAGED_HOME}/benchbar" "$FL_APP_CLI"; do
        if [[ -n "$c" && -x "$c" ]]; then printf '%s' "$c"; return 0; fi
      done
      printf '%s' "$FL_SELF"
      return 0
    fi
    if [[ -n "$recorded" ]] && fl_cli_hands_off "$recorded"; then printf '%s' "$recorded"; return 0; fi
    for c in "${FL_HANDOFF_FROM:-}" "$(fl_brew_cli)" "${FL_MANAGED_HOME}/benchbar"; do
      [[ -n "$c" ]] || continue
      if fl_cli_hands_off "$c"; then printf '%s' "$c"; return 0; fi
    done
  fi
  printf '%s' "$FL_SELF"
}

fl_require_bench() {
  fl_is_bench_dir "$FL_BENCH_DIR" || fl_die "No bench at ${FL_BENCH_DIR}." "Run: ${FL_SELF} install, or pass --bench-dir <path>."
}

fl_require_service() {
  fl_require_bench
  [[ -f "$(fl_runner_path)" && -f "$(fl_agent_plist_path)" ]] && return 0
  # a bench set up before the rename still has its com.frappe-mac agent:
  # it is installed, it only needs the one time migration
  local list legacy more="" why="set up before BenchBar's own service"
  list="$(fl_legacy_agents_list)"
  legacy="${list%%$'\n'*}"; legacy="${legacy#*|}"; legacy="${legacy%%|*}"
  if [[ -n "$legacy" ]]; then
    [[ "$list" == *$'\n'* ]] && more=" and $(printf '%s\n' "$list" | awk 'NF' | awk 'END {print NR - 1}') more"
    [[ "$legacy" == com.frappe-mac.* ]] && why="from before the BenchBar rename"
    fl_die "${FL_BENCH_NAME} still uses the old agent ${legacy}${more}, ${why}." \
      "Run: ${FL_SELF} repair (moves the old agent aside and installs $(fl_agent_label); sites and data are not touched)."
  fi
  fl_die "The background service for ${FL_BENCH_NAME} is not installed." "Run: ${FL_SELF} service (or benchbar install)."
}

fl_site_url() { printf 'http://%s:%s' "$FL_SITE" "$FL_WEB_PORT"; }

# fl_wait_for_ping [SECS]: up and restart wait for the web part of the
# readiness contract (benchstate.sh): the site's ping answers 2xx or 3xx
fl_wait_for_ping() {
  local secs="${1:-$FL_UP_WAIT_SECS}" i=0 code
  while [[ "$i" -lt "$secs" ]]; do
    code="$(fl_site_ping_code)"
    ! fl_ready_web_ok "$code" || return 0
    sleep 1
    i=$((i + 1))
  done
  return 1
}

# fl_cmd_wait [--ready] [--for PART] [--timeout SECS]: block until the bench
# is ready (every part of the contract in benchstate.sh), or until one part
# is. Exit 0 when it is, 1 on a timeout or a bench that cannot get there on
# its own (paused, not managed), with what is not ready and the fix. It only
# reads: no lock, nothing is started.
fl_cmd_wait() {
  local arg prev="" timeout=60 part="" json="${OPT_JSON:-0}" start p elapsed=0 ok=0 waited_on="" code=0 doc j_ready j_w="" j_for
  for arg in "$@"; do
    if [[ "$prev" == "--timeout" ]]; then timeout="$arg"; prev=""; continue; fi
    if [[ "$prev" == "--for" ]]; then part="$arg"; prev=""; continue; fi
    case "$arg" in
      --ready) part="" ;;
      --timeout|--for) prev="$arg" ;;
      --timeout=*) timeout="${arg#*=}" ;;
      --for=*) part="${arg#*=}" ;;
      *) fl_die "Unknown argument for wait: $arg" "Use: ${FL_SELF} wait [--ready] [--for PART] [--timeout SECS] [--json]" ;;
    esac
  done
  [[ -z "$prev" ]] || fl_die "wait: $prev needs a value." "Use: ${FL_SELF} wait [--ready] [--for PART] [--timeout SECS] [--json]"
  [[ "$timeout" =~ ^[0-9]+$ && "$timeout" -le 3600 ]] || fl_die "wait: --timeout takes whole seconds, 0 to 3600 (got: ${timeout})." "Example: ${FL_SELF} wait --timeout 60"
  case "$part" in
    ""|agent|processes|web|socketio|redis|workers|stale) ;;
    *) fl_die "wait: unknown part ${part}." "The parts are agent, processes, web, socketio, redis, workers and stale; without --for it waits for all of them." ;;
  esac
  [[ "$json" != "1" ]] || fl_json_doc_begin
  fl_require_bench
  if [[ "$part" == "stale" ]]; then
    # stale is null (not known) for a bench that does not run or has no started_at, and
    # a null part counts as holding: waiting for it would end at once and say nothing
    FL_RD_REDIS_Q=""
    fl_status_compute
    fl_ready_compute 1
    [[ "$RD_STALE" != "null" ]] || fl_die "wait: --for stale cannot tell: ${FL_BENCH_NAME} is ${ST_STATE} and its start time is $([[ "$ST_PROCS" == "1" ]] && printf 'not known (no logs/.benchbar/state.json with started_at)' || printf 'not known while it does not run')." "Start it first (${FL_SELF} up), or wait for the whole bench: ${FL_SELF} wait"
  fi
  fl_daily_steps wait:"Wait for the bench"
  fl_step_begin 0
  [[ "$json" == "1" ]] || fl_spinner_start "waiting for ${part:-the bench} (${FL_BENCH_NAME})" "$(fl_bench_log_path)"
  start="$SECONDS"
  while :; do
    FL_RD_REDIS_Q=""
    fl_status_compute
    fl_ready_compute 1
    if [[ -n "$part" ]]; then fl_ready_part_ok "$part" && ok=1; else [[ "$RD_READY" == true ]] && ok=1; fi
    [[ "$ok" == "0" ]] || break
    # a bench that cannot start by itself (auto-restart paused, not managed)
    # will not become ready while we wait
    [[ "$ST_STATE" != "paused" && "$ST_STATE" != "not_adopted" ]] || break
    elapsed=$((SECONDS - start))
    [[ "$elapsed" -lt "$timeout" ]] || break
    if [[ -n "$part" ]]; then waited_on="$part"; else waited_on="${RD_WAITING// /, }"; fi
    fl_jsonl_progress "waiting on ${waited_on}" "$elapsed"
    sleep 1
  done
  fl_elapsed_v elapsed "$start"
  [[ "$json" == "1" ]] || fl_spinner_stop
  if [[ "$ok" == "1" ]]; then
    fl_step_end "done"
    fl_ok "${FL_BENCH_NAME} is ready: $(fl_site_url)"
  else
    code=1
    if [[ -n "$part" ]]; then waited_on="$part"; else waited_on="${RD_WAITING// /, }"; fi
    fl_step_end warning "not ready"
    if [[ "$ST_STATE" == "paused" || "$ST_STATE" == "not_adopted" ]]; then
      fl_warn "${FL_BENCH_NAME} is ${ST_STATE}${ST_REASON:+ (${ST_REASON})} and will not become ready by itself; not ready: ${waited_on}"
    else
      fl_warn "${FL_BENCH_NAME} is not ready after ${elapsed}s; waiting on: ${waited_on}${RD_STALE_FILE:+ (${RD_STALE_FILE} changed after the bench started)}"
    fi
    [[ -z "$RD_FIX" ]] || fl_fix "${RD_FIX#"${FL_SELF} "}"
  fi
  if [[ "$json" == "1" ]]; then
    fl_ready_json_v j_ready
    for p in ${waited_on//,/}; do j_w="${j_w}${j_w:+,}\"${p}\""; done
    [[ "$ok" == "1" ]] && j_w=""
    fl_json_str_v j_for "${part:-ready}"
    doc="$(printf '{"schema_version":%d,"cli_version":"%s","bench":%s,"name":%s,"site":%s,"for":%s,"satisfied":%s,"timed_out":%s,"waited_s":%d,"timeout_s":%d,"waiting_on":[%s],"ready":%s}' \
      "$FL_SCHEMA_VERSION" "${FL_VERSION:-0}" "$(fl_json_str "$FL_BENCH_DIR")" "$(fl_json_str "$FL_BENCH_NAME")" "$(fl_json_str "$FL_SITE")" "$j_for" \
      "$([[ "$ok" == "1" ]] && printf true || printf false)" "$([[ "$ok" == "0" && "$elapsed" -ge "$timeout" ]] && printf true || printf false)" "$elapsed" "$timeout" "$j_w" "$j_ready")"
    fl_doc_emit "$code" "$doc"
  fi
  return "$code"
}

# fl_stop_flag_reason_v VAR: the stop flag's word (manual, crash, broken, port_conflict),
# whitespace removed, or empty without a flag
fl_stop_flag_reason_v() {
  local __flag="${FL_BENCH_DIR}/logs/.bench-stopped" __v=""
  if [[ -f "$__flag" && -r "$__flag" ]]; then
    IFS= read -r -d '' __v <"$__flag" || true
    __v="${__v//[[:space:]]/}"
  fi
  printf -v "$1" '%s' "$__v"
}

fl_stop_flag_reason() {
  local reason
  fl_stop_flag_reason_v reason
  printf '%s' "$reason"
}

fl_arm_start() {
  # removes the stop flag and the crash history; keeps the tail of the old log
  # in bench.previous.log and the three copies before it in bench.previous.N.log,
  # so a crash is still there after two quick restarts that wrote little
  local flag hist log prev i
  flag="$(fl_stop_flag_path)"; hist="$(fl_starts_path)"; log="$(fl_bench_log_path)"
  prev="${FL_BENCH_DIR}/logs/bench.previous.log"
  if [[ "${FL_DRY_RUN:-0}" == "1" ]]; then
    fl_info "dry-run: would remove ${flag}, clear ${hist} and rotate ${log}"
    return 0
  fi
  mkdir -p "${FL_BENCH_DIR}/logs"
  rm -f "$flag"
  : >"$hist"
  if [[ -s "$log" ]]; then
    if [[ -s "$prev" ]]; then
      # previous.2 -> previous.3 (the oldest goes), previous.1 -> previous.2, previous -> previous.1
      i=3
      while [[ "$i" -gt 1 ]]; do
        [[ -e "${prev%.log}.$((i - 1)).log" ]] && mv -f "${prev%.log}.$((i - 1)).log" "${prev%.log}.${i}.log" 2>/dev/null
        i=$((i - 1))
      done
      mv -f "$prev" "${prev%.log}.1.log" 2>/dev/null || true
    fi
    tail -n 500 "$log" >"$prev" 2>/dev/null || true
    : >"$log"
  fi
}

fl_check_port_clash_or_confirm() {
  local line owner hard="" soft="" quoted
  fl_pm_check
  [[ -n "$PM_CONFLICTS" ]] || return 0
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    case "$line" in
      *' has a listener:'*) hard="${hard}${line}"$'\n' ;;
      *' reserved by '*)
        owner="${line#* reserved by }"
        if (fl_bench_load "$owner"; fl_pm_running); then hard="${hard}${line} (bench is running)"$'\n'
        else soft="${soft}${line}"$'\n'; fi ;;
    esac
  done <<<"$PM_CONFLICTS"
  printf -v quoted '%q' "$FL_BENCH_DIR"
  if [[ -n "$hard" ]]; then
    while IFS= read -r line; do [[ -z "$line" ]] || fl_fail "Cannot start: $line"; done <<<"$hard"
    fl_fix "$(fl_fix_cmd benchbar ports setup -- "$FL_BENCH_DIR")"
    return 1
  fi
  while IFS= read -r line; do [[ -z "$line" ]] || fl_warn "Stopped bench port conflict: $line"; done <<<"$soft"
  fl_fix "$(fl_fix_cmd benchbar ports setup -- "$FL_BENCH_DIR")"
  fl_confirm "Other stopped benches use these ports. Start this bench without changing its address?"
}

# up --services-only: the bench's Redis (queue and cache) and nothing else, for
# a restore or a migrate on a bench that is not running. No agent, runner, web
# process or stop flag is touched, and the service need not be installed.
# The Redis stays up after the command; down stops it (it stops every
# listener that runs in the bench).
fl_cmd_up_services_only() {
  local port i
  fl_require_bench
  if fl_pm_running; then
    fl_ok "bench ${FL_BENCH_NAME} is running; its Redis is up already"
    return 0
  fi
  if [[ "${FL_DRY_RUN:-0}" == "1" ]]; then
    fl_bench_redis_up "$FL_BENCH_DIR"
    return 0
  fi
  fl_daily_steps start_redis:"Start the bench's Redis"
  fl_step_begin 0
  FL_SETUP_REDIS_PORTS=""
  fl_bench_redis_up "$FL_BENCH_DIR"
  for port in "$FL_REDIS_QUEUE_PORT" "$FL_REDIS_CACHE_PORT"; do
    i=0
    until fl_port_listening "$port"; do
      i=$((i + 1))
      if [[ "$i" -gt 10 ]]; then
        # what this run started does not stay half up
        fl_bench_redis_down
        fl_step_end failed
        fl_fail "nothing listens on port ${port} after starting the Redis of ${FL_BENCH_NAME}"
        fl_fix "$(fl_fix_cmd cd "$FL_BENCH_DIR" '&&' redis-server config/redis_queue.conf --daemonize yes)   (and config/redis_cache.conf)"
        return 1
      fi
      sleep 0.5
    done
  done
  # it stays running: not the setup Redis of a command that stops it again
  FL_SETUP_REDIS_PORTS=""
  fl_step_end "done"
  fl_changed process "$FL_BENCH_NAME" "Redis started (queue ${FL_REDIS_QUEUE_PORT}, cache ${FL_REDIS_CACHE_PORT})"
  fl_ok "Redis of ${FL_BENCH_NAME} is up (queue ${FL_REDIS_QUEUE_PORT}, cache ${FL_REDIS_CACHE_PORT}); nothing else was started"
  fl_info "stop it with: ${FL_SELF} down --bench-dir ${FL_BENCH_DIR}"
}

# fl_daily_steps ID:LABEL...: the steps of up, down and restart for the
# stream (step lines with ids); the terminal keeps the one line each prints
fl_daily_steps() {
  local item labels=() ids=()
  for item in "$@"; do ids+=("${item%%:*}"); labels+=("${item#*:}"); done
  fl_steps_define "${labels[@]}"
  fl_steps_ids "${ids[@]}"
  FL_STEP_QUIET=1
}

# fl_listen_files_refresh: up and restart write Procfile.lean and its two listen
# files again when the bench's are not the current ones (issue 188). A bench set
# up before 0.9.0 has a Procfile.lean whose web and socketio lines bind every
# interface, and before this only repair or service replaced it: a person who
# updated and ran benchup kept the dev server and its debugger on the network.
# This is the write repair does (act_write_procfile: a backup first, no sudo, no
# question), on files that are benchbar's own. Not touched: a bench set to
# listen all (the person's choice, the lines would be the same as before 0.9.0),
# a Procfile.lean benchbar did not write, and a bench with none. A write that
# fails does not stop the start: the bench listens as it did before the update,
# and the line says so with the fix.
fl_listen_files_refresh() {
  local old=0 pf
  fl_listen_is_all && return 0
  fl_listen_files_stale || return 0
  pf="$(fl_procfile_path)"
  # the lines of before 0.9.0 name no listen file
  grep -q 'config/benchbar-listen' "$pf" 2>/dev/null || old=1
  if ! act_write_procfile; then
    fl_warn "Procfile.lean could not be written again: the web server and socketio of ${FL_BENCH_NAME} still listen on every interface"
    fl_fix "$(fl_fix_cmd benchbar repair --bench-dir "$FL_BENCH_DIR")"
    return 0
  fi
  [[ "${FL_DRY_RUN:-0}" != "1" ]] || return 0
  fl_changed service "$FL_BENCH_NAME" "Procfile.lean written again"
  [[ "$old" == "1" ]] || return 0
  fl_warn "Procfile.lean was the one of before 0.9.0 and is written again: the web server and socketio of ${FL_BENCH_NAME} now listen on 127.0.0.1 only (to open them to your network again: benchbar listen all)"
}

# fl_listen_running_note: up on a bench that runs changes nothing, but a bench
# that still runs the Procfile.lean of before 0.9.0 is on every interface, and
# the person who typed benchup should hear it (a bench that came back at login
# never went through up)
fl_listen_running_note() {
  fl_listen_is_all && return 0
  fl_listen_files_stale || return 0
  grep -q 'config/benchbar-listen' "$(fl_procfile_path)" 2>/dev/null && return 0
  fl_warn "the running bench was started with the Procfile.lean of before 0.9.0: its web server and socketio listen on every interface"
  fl_fix "$(fl_fix_cmd benchbar restart --bench-dir "$FL_BENCH_DIR")   (writes Procfile.lean again and starts the bench on 127.0.0.1)"
}

fl_cmd_up() {
  local a services_only=0
  for a in "$@"; do
    case "$a" in
      --services-only) services_only=1 ;;
      *) fl_die "Unknown option for up: $a" "Use: benchbar up [--services-only]" ;;
    esac
  done
  if [[ "$services_only" == "1" ]]; then fl_cmd_up_services_only; return; fi
  fl_require_plain_bench
  fl_require_service
  if fl_pm_running; then
    fl_ok "bench ${FL_BENCH_NAME} is already running at $(fl_site_url)"
    fl_listen_running_note
    return 0
  fi
  fl_check_port_clash_or_confirm || return 1
  fl_listen_files_refresh
  fl_daily_steps start_service:"Start the service" wait_site:"Wait for the site"
  fl_step_begin 0
  fl_arm_start
  if ! fl_agent_loaded; then
    ! fl_user_manager_down || fl_die "$(fl_user_manager_msg)" "$(fl_user_manager_fix)"
    fl_info "agent not loaded; loading $(fl_agent_plist_path)"
    fl_agent_bootstrap "$(fl_agent_plist_path)" || fl_die "${FL_AGENT_CTL} could not load the agent." "Run: ${FL_SELF} repair"
  fi
  fl_state_json_write starting "" "" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "" ""
  fl_agent_kickstart || fl_die "${FL_AGENT_CTL_START} failed." "Run: ${FL_SELF} doctor"
  fl_autostart_enabled && fl_linger_ensure
  fl_step_end "done"
  fl_changed process "$FL_BENCH_NAME" "started"
  [[ "${FL_DRY_RUN:-0}" == "1" ]] && return 0
  # the state is written and the agent kicked: the wait for the site only
  # reads, so other runs (another bench's repair, a site add) go ahead
  fl_lock_release
  fl_step_begin 1
  fl_spinner_start "starting bench ${FL_BENCH_NAME}" "$(fl_bench_log_path)"
  if fl_wait_for_ping "$FL_UP_WAIT_SECS"; then
    fl_spinner_stop
    fl_step_end "done"
    fl_ok "bench is up: $(fl_site_url)"
  else
    fl_spinner_stop
    fl_step_end warning "no 200 yet"
    fl_warn "no 200 from $(fl_site_url)/api/method/ping after ${FL_UP_WAIT_SECS}s; it may still be starting"
    fl_fix "${FL_SELF} logs"
    return 1
  fi
}

fl_cmd_down() {
  local flag
  fl_require_bench
  flag="$(fl_stop_flag_path)"
  if [[ "${FL_DRY_RUN:-0}" == "1" ]]; then
    fl_info "dry-run: would write 'manual' to ${flag}, send SIGTERM to the agent, then stop leftover bench processes"
    return 0
  fi
  fl_daily_steps stop_processes:"Stop the bench's processes"
  fl_step_begin 0
  # no bench process and no running agent: at most a Redis from up --services-only
  # is left (an installed agent stays loaded, so "loaded" says nothing). Stop that
  # one; an existing stop flag (crash, broken, port_conflict) and the state file
  # stay as they are, and there is nothing to wait for.
  if ! fl_pm_running && [[ "$(fl_agent_field state 2>/dev/null || true)" != "running" ]]; then
    # the flag first: a restart in the window between the signal and the flag would bring the bench back
    if [[ ! -s "$flag" ]]; then
      mkdir -p "$(dirname "$flag")"
      printf 'manual\n' >"$flag"
      fl_state_json_write stopped manual "" "$(fl_state_json_get started_at)" "$(fl_state_json_get last_exit_code)" ""
    fi
    if fl_agent_loaded; then fl_agent_signal SIGTERM || true; fi
    fl_bench_kill_processes TERM
    fl_bench_wait_stopped 3 || fl_bench_kill_processes KILL
    if fl_bench_is_running; then
      fl_step_end failed
      fl_fail "some bench processes are still alive: $(fl_bench_process_pids | tr '\n' ' ')"
      return 1
    fi
    fl_step_end "done"
    fl_changed process "$FL_BENCH_NAME" "stopped"
    fl_ok "bench ${FL_BENCH_NAME} is stopped (nothing but its Redis was running)"
    return 0
  fi
  mkdir -p "$(dirname "$flag")"
  printf 'manual\n' >"$flag"
  if fl_agent_loaded; then fl_agent_signal SIGTERM; fi
  if ! fl_bench_wait_stopped 8; then
    fl_bench_kill_processes TERM
    if ! fl_bench_wait_stopped 5; then
      fl_bench_kill_processes KILL
      sleep 1
    fi
  fi
  if fl_bench_is_running; then
    fl_step_end failed
    fl_fail "some bench processes are still alive: $(fl_bench_process_pids | tr '\n' ' ')"
    return 1
  fi
  fl_state_json_write stopped manual "" "$(fl_state_json_get started_at)" "$(fl_state_json_get last_exit_code)" ""
  fl_step_end "done"
  fl_changed process "$FL_BENCH_NAME" "stopped"
  fl_ok "bench ${FL_BENCH_NAME} stopped (auto-restart off until benchup)"
}

fl_cmd_restart() {
  fl_require_plain_bench
  fl_require_service
  fl_check_port_clash_or_confirm || return 1
  fl_listen_files_refresh
  fl_daily_steps restart_service:"Restart the service" wait_site:"Wait for the site"
  fl_step_begin 0
  fl_arm_start
  if ! fl_agent_loaded; then
    ! fl_user_manager_down || fl_die "$(fl_user_manager_msg)" "$(fl_user_manager_fix)"
    fl_agent_bootstrap "$(fl_agent_plist_path)" || fl_die "${FL_AGENT_CTL} could not load the agent."
  fi
  fl_state_json_write starting "" "" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "" ""
  fl_agent_kickstart -k || fl_die "${FL_AGENT_CTL_RESTART} failed."
  fl_autostart_enabled && fl_linger_ensure
  fl_step_end "done"
  fl_changed process "$FL_BENCH_NAME" "restarted"
  [[ "${FL_DRY_RUN:-0}" == "1" ]] && return 0
  fl_lock_release
  fl_step_begin 1
  fl_spinner_start "restarting bench ${FL_BENCH_NAME}" "$(fl_bench_log_path)"
  if fl_wait_for_ping "$FL_UP_WAIT_SECS"; then
    fl_spinner_stop
    fl_step_end "done"
    fl_ok "bench restarted: $(fl_site_url)"
  else
    fl_spinner_stop
    fl_step_end warning "no 200 yet"
    fl_warn "no 200 from $(fl_site_url)/api/method/ping after ${FL_UP_WAIT_SECS}s"
    fl_fix "${FL_SELF} logs"
    return 1
  fi
}

# the agent's cell of status: "loaded: no" is said only when systemd answered
# (a user manager that cannot be asked, FL_UMGR_DOWN from fl_agent_read, is unknown)
fl_status_agent_word() {
  if [[ "$ST_LOADED" != "1" ]] && fl_user_manager_down; then
    printf '(unknown (no user bus))'
    return 0
  fi
  printf '(loaded: %s%s)' "$([[ "$ST_LOADED" == "1" ]] && printf yes || printf no)" "${ST_AGENT_STATE:+, ${ST_AGENT_STATE}}"
}

fl_cmd_status() {
  local json="${1:-0}"
  fl_require_bench
  fl_status_compute
  if [[ "$json" != "1" ]]; then fl_ready_compute "${OPT_DEEP:-0}"; fi
  if [[ "$json" == "1" ]]; then
    # --ping asks every site; without it sites[].ping_code is null
    if [[ "${OPT_PING:-0}" == "1" ]]; then fl_status_print_json ask; else fl_status_print_json; fi
    return 0
  fi
  fl_table \
    "bench|${FL_BENCH_DIR}" \
    "site|$(fl_site_url)" \
    "state|${ST_STATE}${ST_PID:+, pid ${ST_PID}}${ST_REASON:+ (${ST_REASON})}${ST_EXIT:+, last exit code ${ST_EXIT}}" \
    "agent|$(fl_agent_label) $(fl_status_agent_word)" \
    "stop flag|${ST_FLAG:-none (auto-restart armed)}" \
    "processes|$([[ "$ST_PROCS" == "1" ]] && printf yes || printf no)" \
    "web ping|${ST_PING}" \
    "ready|$([[ "$RD_READY" == true ]] && printf yes || printf 'no, waiting on %s' "${RD_WAITING// /, }")" \
    "ports|web ${FL_WEB_PORT}, socketio ${FL_SOCKETIO_PORT}, redis ${FL_REDIS_QUEUE_PORT}/${FL_REDIS_CACHE_PORT}" \
    "log|$(fl_bench_log_path)"
  if [[ "$ST_LOADED" != "1" ]] && fl_user_manager_down; then
    fl_warn "$(fl_user_manager_msg)"
    fl_fix "$(fl_user_manager_fix)"
  fi
  if [[ "$ST_PING" == "200" ]]; then
    fl_ok "site responds"
  elif [[ "$ST_PROCS" == "1" ]]; then
    fl_warn "processes are running but the site does not respond (ping ${ST_PING}); see: ${FL_SELF} logs"
  elif [[ "$ST_STATE" == "not_adopted" ]]; then
    fl_info "benchbar does not manage this bench yet (no service, not remembered); register it with: ${FL_SELF} adopt ${FL_BENCH_DIR}"
  else
    case "$ST_FLAG" in
      crash) fl_warn "auto-restart paused after repeated crashes; run: ${FL_SELF} logs, fix, then benchup" ;;
      broken) fl_warn "auto-restart paused: run ${FL_SELF} repair, then benchup" ;;
      port_conflict) fl_warn "auto-restart paused: another process held this bench's ports; run ${FL_SELF} doctor, then benchup" ;;
      *) fl_info "bench is stopped; start with benchup" ;;
    esac
  fi
}

fl_cmd_logs() {
  local file lines=50 follow=1 arg process="" prev="" since="" since_restart=0 since_epoch=""
  fl_require_bench
  file="$(fl_bench_log_path)"
  for arg in "$@"; do
    if [[ "$prev" == "--process" ]]; then process="$arg"; prev=""; continue; fi
    if [[ "$prev" == "--since" ]]; then since="$arg"; prev=""; continue; fi
    case "$arg" in
      --since) prev="--since" ;;
      --since=*) since="${arg#*=}" ;;
      --since-restart) since_restart=1 ;;
      --worker) file="${FL_BENCH_DIR}/logs/worker.log" ;;
      --worker-error) file="${FL_BENCH_DIR}/logs/worker.error.log" ;;
      --previous) file="${FL_BENCH_DIR}/logs/bench.previous.log" ;;
      --no-follow) follow=0 ;;
      --process) prev="--process" ;;
      --process=*) process="${arg#*=}" ;;
      -n*) lines="${arg#-n}" ;;
      [0-9]*) lines="$arg" ;;
    esac
  done
  [[ "$lines" =~ ^[0-9]+$ ]] || fl_die "logs -n takes a number of lines"
  [[ -z "$process" || "$process" =~ ^[a-z_]+$ ]] || fl_die "--process takes a honcho process name: web, worker, socketio, schedule, redis_queue, redis_cache"
  # Procfile.lean sends the worker to logs/worker.log and logs/worker.error.log,
  # not to honcho's stream, so "--process worker" reads that file, unfiltered
  # (--worker-error keeps its file); the JSON's "file" says which one was read
  if [[ "$process" == "worker" ]]; then
    [[ "$file" != "${FL_BENCH_DIR}/logs/bench.previous.log" ]] || fl_die "--process worker reads logs/worker.log, which has no previous file." "Drop --previous, or use --worker."
    process=""
    [[ "$file" == "${FL_BENCH_DIR}/logs/worker.error.log" ]] || file="${FL_BENCH_DIR}/logs/worker.log"
  fi
  [[ "$prev" != "--since" ]] || fl_die "logs --since takes a time" "Example: benchbar logs --json --since 2026-10-29T10:00:00Z"
  if [[ -n "$since" || "$since_restart" == "1" ]]; then
    [[ "${OPT_JSON:-0}" == "1" ]] || fl_die "logs --since and --since-restart need --json: the lines carry their times there" "benchbar logs --json --since TIME"
    if [[ -n "$since" ]]; then
      fl_ts_epoch_v since_epoch "$since"
      [[ -n "$since_epoch" ]] || fl_die "Cannot read the time '${since}'." "Use ISO 8601 (2026-10-29T10:00:00Z, or without the Z for local time), 'YYYY-MM-DD HH:MM:SS', a date, or HH:MM:SS for today"
    else
      fl_ts_epoch_v since_epoch "$(fl_state_json_get started_at)"
      [[ -n "$since_epoch" ]] || fl_die "This bench has no recorded start (logs/.benchbar/state.json has no started_at)." "Use --since TIME instead"
    fi
  fi
  if [[ "${OPT_JSON:-0}" == "1" ]]; then
    fl_logs_json "$file" "$lines" "$process" "$since_epoch"
    return 0
  fi
  [[ -f "$file" ]] || { fl_warn "no log yet at ${file}"; return 0; }
  if [[ "$follow" == "1" && -t 1 ]]; then
    exec tail -n "$lines" -f "$file"
  fi
  tail -n "$lines" "$file"
}

# logs --json [-nN] [--process NAME] [--since TS] [--since-restart]: the last
# N lines of the log (after the process filter), for scripts and the MCP
# server. honcho prefixes each line with "HH:MM:SS <process>.<n> |"; lines
# without a prefix (tracebacks) stay with the process line above them. The
# lines go through fl_redact_stream (the report's rules: keys, URL
# credentials, token shapes, emails), since the reader is a script or an
# agent, not the person whose log it is. N is capped at FL_LOGS_JSON_MAX;
# "truncated_to" says so when it was.
#
# Time (0.9): "mtime" is the file's. "ts" has one entry per line, an ISO 8601
# UTC time where the line carries one (honcho's HH:MM:SS, with the day worked
# out backwards from the file's mtime, or a leading YYYY-MM-DD HH:MM:SS, both
# local time) and null where it does not; a line without a time inherits
# none. --since TS keeps the lines at or after it, and the untimed lines under
# a kept line; --since-restart is --since the bench's last start (state.json
# started_at). Only the newest FL_LOGS_SCAN_MAX lines are looked at.
FL_LOGS_JSON_MAX=2000
FL_LOGS_SCAN_MAX=20000

# fl_ts_epoch_v VAR TEXT: seconds since the epoch of an ISO 8601 time (Z or
# +HH:MM: that zone; none: local time), "YYYY-MM-DD HH:MM:SS", a date, or
# HH:MM:SS (today, local); empty when TEXT is none of them
fl_ts_epoch_v() {
  local __r __off __now
  __off="$(date +%z)"; __now="$(date +%s)"
  __r="$(awk -v t="$2" -v off="$__off" -v now="$__now" "$FL_AWK_CIVIL"'
    BEGIN {
      o = (substr(off, 1, 1) == "-" ? -1 : 1) * (substr(off, 2, 2) * 3600 + substr(off, 4, 2) * 60)
      if (match(t, /^[0-9][0-9]:[0-9][0-9]:[0-9][0-9]$/)) {
        d = int((now + o) / 86400); print d * 86400 + substr(t, 1, 2) * 3600 + substr(t, 4, 2) * 60 + substr(t, 7, 2) - o; exit
      }
      if (!match(t, /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/)) exit
      d = dfc(substr(t, 1, 4) + 0, substr(t, 6, 2) + 0, substr(t, 9, 2) + 0)
      rest = substr(t, 11); sod = 0; zone = o
      if (rest != "") {
        if (!match(rest, /^[T ][0-9][0-9]:[0-9][0-9]:[0-9][0-9]/)) exit
        sod = substr(rest, 2, 2) * 3600 + substr(rest, 5, 2) * 60 + substr(rest, 8, 2)
        z = substr(rest, 10)
        if (z == "Z") zone = 0
        else if (z ~ /^[+-][0-9][0-9]:?[0-9][0-9]$/) { zone = (substr(z, 1, 1) == "-" ? -1 : 1) * (substr(z, 2, 2) * 3600 + substr(z, length(z) - 1, 2) * 60) }
        else if (z != "") exit
      }
      print d * 86400 + sod - zone
    }')"
  printf -v "$1" '%s' "$__r"
}

# calendar arithmetic for the awk programs above and below (no strftime in BSD awk)
FL_AWK_CIVIL='
function dfc(y, m, d,   era, yoe, doy, doe) {
  y -= (m <= 2); era = int((y >= 0 ? y : y - 399) / 400); yoe = y - era * 400
  doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1
  doe = yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
  return era * 146097 + doe - 719468
}
function civil(z,   era, doe, yoe, y, doy, mp, d, m) {
  z += 719468; era = int((z >= 0 ? z : z - 146096) / 146097); doe = z - era * 146097
  yoe = int((doe - int(doe / 1460) + int(doe / 36524) - int(doe / 146096)) / 365)
  y = yoe + era * 400; doy = doe - (365 * yoe + int(yoe / 4) - int(yoe / 100))
  mp = int((5 * doy + 2) / 153); d = doy - int((153 * mp + 2) / 5) + 1; m = mp + (mp < 10 ? 3 : -9)
  return sprintf("%04d-%02d-%02d", y + (m <= 2), m, d)
}
function iso(e,   z) { z = int(e / 86400); e -= z * 86400; return sprintf("%sT%02d:%02d:%02dZ", civil(z), int(e / 3600), int((e % 3600) / 60), e % 60) }
'

fl_logs_json() {
  local file="$1" lines="$2" process="$3" since="${4:-}" sep="" line t truncated="" mtime="" mt_epoch="" off tmp since_json="null"
  if [[ "$lines" -gt "$FL_LOGS_JSON_MAX" ]]; then lines="$FL_LOGS_JSON_MAX"; truncated=",\"truncated_to\":${FL_LOGS_JSON_MAX}"; fi
  if [[ -f "$file" ]]; then
    mt_epoch="$(fl_file_mtime "$file" || true)"
    [[ -z "$mt_epoch" ]] || mtime="$(fl_iso_from_epoch "$mt_epoch")"
  fi
  [[ -z "$since" ]] || since_json="$(fl_json_str "$(fl_iso_from_epoch "$since")")"
  printf '{"schema_version":%d,"cli_version":"%s","bench":%s,"file":%s,"process":%s%s,"mtime":%s,"since":%s,"lines":[' \
    "$FL_SCHEMA_VERSION" "${FL_VERSION:-0}" "$(fl_json_str "$FL_BENCH_DIR")" "$(fl_json_str "$file")" "$(fl_json_str "$process")" "$truncated" \
    "$(fl_json_str "$mtime")" "$since_json"
  tmp=""
  if [[ -f "$file" ]]; then
    off="$(date +%z)"
    tmp="$(mktemp "${TMPDIR:-/tmp}/benchbar-logs.XXXXXX")"
    # the lines (redacted) to stdout, their times to $tmp, one per line, empty for none
    while IFS= read -r line; do
      printf '%s"%s"' "$sep" "$(fl_json_escape "$line")"
      sep=","
    done < <(awk -v p="$process" '
      p == "" { print; next }
      /^[0-9][0-9]:[0-9][0-9]:[0-9][0-9] [A-Za-z_]+(\.[0-9]+)? +\|/ { split($2, a, "."); keep = (a[1] == p) }
      keep { print }' "$file" | tail -n "$FL_LOGS_SCAN_MAX" | awk -v n="$lines" -v since="$since" -v mt="${mt_epoch:-0}" -v off="$off" -v tsfile="$tmp" "$FL_AWK_CIVIL"'
        { L[++cnt] = $0 }
        END {
          o = (substr(off, 1, 1) == "-" ? -1 : 1) * (substr(off, 2, 2) * 3600 + substr(off, 4, 2) * 60)
          day = int((mt + o) / 86400); msod = (mt + o) - day * 86400 + 2; prev = msod
          for (i = cnt; i >= 1; i--) {
            line = L[i]; E[i] = ""
            if (line ~ /^[0-9][0-9]:[0-9][0-9]:[0-9][0-9] [A-Za-z_]+(\.[0-9]+)? +\|/) {
              sod = substr(line, 1, 2) * 3600 + substr(line, 4, 2) * 60 + substr(line, 7, 2)
              if (sod > prev) day--
              E[i] = day * 86400 + sod - o; prev = sod
            } else if (line ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9][ T][0-9][0-9]:[0-9][0-9]:[0-9][0-9]/) {
              sod = substr(line, 12, 2) * 3600 + substr(line, 15, 2) * 60 + substr(line, 18, 2)
              day = dfc(substr(line, 1, 4) + 0, substr(line, 6, 2) + 0, substr(line, 9, 2) + 0)
              E[i] = day * 86400 + sod - o; prev = sod
            }
          }
          kept = 0; last = (since == "")
          for (i = 1; i <= cnt; i++) {
            if (E[i] != "") last = (since == "" || E[i] + 0 >= since + 0)
            if (last) K[++kept] = i
          }
          from = kept - n + 1; if (from < 1) from = 1
          for (k = from; k <= kept; k++) { i = K[k]; print L[i]; print (E[i] == "" ? "" : iso(E[i])) > tsfile }
        }' | fl_redact_stream)
  fi
  printf '],"ts":['
  if [[ -n "$tmp" ]]; then
    sep=""
    while IFS= read -r t || [[ -n "$t" ]]; do
      printf '%s%s' "$sep" "$(fl_json_str "$t")"; sep=","
    done <"$tmp"
    rm -f "$tmp"
  fi
  printf ']}\n'
}

fl_cmd_fg() {
  fl_require_bench
  [[ -n "$FL_HONCHO" ]] || fl_die "honcho not found." "Run: ${FL_SELF} repair"
  [[ -f "$(fl_procfile_path)" ]] || fl_die "Procfile.lean missing." "Run: ${FL_SELF} service"
  fl_check_port_clash_or_confirm || return 1
  # the background bench is stopped under the CLI lock (benchbar took it for
  # fg), so a site add or repair on this bench is never cut short
  fl_cmd_down >/dev/null 2>&1 || fl_die "Could not stop the background bench; not starting it in the foreground." "Run: ${FL_SELF} down --bench-dir ${FL_BENCH_DIR}, then ${FL_SELF} fg again"
  if [[ "${FL_DRY_RUN:-0}" == "1" ]]; then
    fl_info "dry-run: cd ${FL_BENCH_DIR} && ${FL_HONCHO} start -f Procfile.lean"
    return 0
  fi
  fl_info "running in the foreground; Ctrl+C stops it (benchup brings the background service back)"
  cd "$FL_BENCH_DIR" || exit 1
  # exec replaces this process and skips the EXIT trap: the lock goes now,
  # so other benchbar runs are not blocked while honcho runs in front
  fl_lock_release
  OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES NO_PROXY='*' exec "$FL_HONCHO" start -f Procfile.lean
}

fl_cmd_watch() {
  fl_require_bench
  fl_bench_env_exports
  if [[ "${FL_DRY_RUN:-0}" == "1" ]]; then
    fl_info "dry-run: cd ${FL_BENCH_DIR} && bench watch"
    return 0
  fi
  cd "$FL_BENCH_DIR" || exit 1
  exec bench watch
}

fl_cmd_autostart() {
  local mode="${1:-}" was
  case "$mode" in
    on|off) fl_require_plain_bench ;;
    "") fl_require_service; if fl_autostart_enabled; then fl_ok "autostart is on (bench returns after login if it was running)"; else fl_ok "autostart is off"; fi; return 0 ;;
    *) fl_die "Usage: benchbar autostart on|off" ;;
  esac
  fl_require_service
  was=off
  fl_autostart_enabled && was=on
  fl_bench_state_migrate "$FL_BENCH_DIR"
  fl_bstate_set AUTOSTART "$mode"
  fl_render_all
  act_write_plist || return 1
  [[ "$mode" == "on" ]] && fl_linger_ensure
  [[ "$was" == "$mode" ]] || fl_changed service "$FL_BENCH_NAME" "autostart ${mode}"
  fl_ok "autostart ${mode}"
}

# benchbar listen [local|all]: where the dev web server and socketio listen.
# local (the default) is 127.0.0.1 only; all is every interface, which is what
# frappe does on its own and what puts the dev server, with its debugger, on
# the network. The choice is per bench, kept in the bench's state file, and
# lands in Procfile.lean (and the two files it starts) the way the scheduler
# choice does. A running bench takes it at its next restart.
fl_cmd_listen() {
  local mode="${1:-}" running=0 was=local
  case "$mode" in
    local|all) fl_require_plain_bench ;;
    "")
      fl_require_bench
      if fl_listen_is_all; then
        fl_ok "listen is all: the web server and socketio listen on every interface (benchbar listen local goes back to 127.0.0.1)"
      else
        fl_ok "listen is local: the web server and socketio listen on 127.0.0.1 only (benchbar listen all opens them to the network)"
      fi
      return 0 ;;
    *) fl_die "Usage: benchbar listen [local|all]" ;;
  esac
  fl_require_service
  fl_listen_is_all && was=all
  if [[ "$mode" == "all" ]] && ! fl_listen_is_all; then
    # opening the dev server to the network is a person's decision, like the LAN guard and Open as
    fl_noninteractive && fl_die "benchbar listen all puts the dev web server and its debugger on the network, a person's decision, so nothing run without a terminal can do it." "Run it in a terminal: benchbar listen all"
    fl_warn "listen all: anyone on your network can reach http://<this computer>:${FL_WEB_PORT} and socketio on ${FL_SOCKETIO_PORT}; the dev server runs Frappe's debugger and developer mode"
    fl_confirm "Let the web server and socketio of ${FL_BENCH_NAME} listen on every interface?" || fl_die "listen stays local." "Run again and answer yes, or pass --yes"
  fi
  if [[ "${FL_DRY_RUN:-0}" == "1" ]]; then
    FL_LISTEN="$mode"
  else
    fl_bench_state_migrate "$FL_BENCH_DIR"
    if [[ "$mode" == "all" ]]; then fl_bstate_set LISTEN all; else fl_bstate_del LISTEN; fi
    FL_LISTEN=""
  fi
  fl_bench_is_running && running=1
  fl_render_all
  act_write_procfile || return 1
  [[ "$was" == "$mode" ]] || fl_changed service "$FL_BENCH_NAME" "listen ${mode}"
  fl_ok "listen ${mode}"
  if [[ "$running" == "1" && "${FL_DRY_RUN:-0}" != "1" ]]; then
    fl_warn "the running bench still listens as before; run: benchbar restart --bench-dir ${FL_BENCH_DIR}"
  fi
  return 0
}

# The bench folder is gone or emptied but its agent is still installed (and
# restarting every 20 seconds): boot out and move aside every com.benchbar
# agent whose WorkingDirectory is that path. Nothing else is touched.
# "confirmed": --all asked once already.
fl_uninstall_orphan_agents() {
  local list plist label code=0
  list="$(fl_agents_for_dir "$FL_BENCH_DIR")"
  [[ -n "$list" ]] || fl_die "No bench at ${FL_BENCH_DIR}, and no com.benchbar agent points at it." \
    "Check the path, or list the agents: $(fl_agent_list_hint)"
  fl_warn "${FL_BENCH_DIR} is not a bench (any more), but its agent is still installed."
  fl_info "This boots out and moves aside: $(printf '%s\n' "$list" | cut -d'|' -f2 | tr '\n' ' ')"
  [[ "${1:-}" == confirmed ]] || fl_confirm "Remove the agent for ${FL_BENCH_DIR}?" || { fl_warn "Cancelled."; return 1; }
  while IFS='|' read -r plist label; do
    [[ -n "$plist" ]] || continue
    fl_agent_retire "$plist" "$label" || code=1
  done <<<"$list"
  [[ "$code" == "0" ]] || return 1
  fl_ok "agent removed; nothing else in ${FL_BENCH_DIR} was touched"
}

# fl_agent_retire PLIST LABEL: boots the agent out and moves its plist aside
# (never deletes it). A job the manager still holds keeps its plist, or it
# would go on restarting with nothing left on disk to remove it by.
fl_agent_retire() {
  local plist="$1" label="$2" dest
  if [[ "${FL_DRY_RUN:-0}" == "1" ]]; then
    fl_info "dry-run: would boot out ${label} and move ${plist} to ${FL_LEGACY_DIR}/"
    return 0
  fi
  if fl_agent_listed "$(fl_launchd_domain)/${label}"; then
    if ! fl_agent_unload "$(fl_launchd_domain)/${label}" "$plist"; then
      fl_fail "${FL_AGENT_MANAGER} still runs ${label}; its plist stays at ${plist}"
      fl_fix "$(fl_agent_bootout_hint "$(fl_launchd_domain)/${label}"), then run this command again"
      return 1
    fi
    fl_ok "booted out ${label}"
  fi
  dest="${FL_LEGACY_DIR}/${label}-$(fl_backup_stamp)"
  if ! mkdir -p "$dest" 2>/dev/null || ! mv "$plist" "$dest/" 2>/dev/null; then
    fl_fail "could not move ${plist} to ${dest}/"; return 1
  fi
  fl_ok "moved ${plist} to ${dest}/"
  fl_agent_files_changed
}

# fl_cmd_uninstall_service [confirmed]: "confirmed" when --all asked once
# for every bench already
fl_cmd_uninstall_service() {
  local plist rc dest had=0 keep f others
  if ! fl_is_bench_dir "$FL_BENCH_DIR"; then
    fl_uninstall_orphan_agents "${1:-}"
    return $?
  fi
  fl_require_bench
  plist="$(fl_agent_plist_path)"
  rc="$(fl_rc_file)"
  fl_info "This removes the launchd agent, runner, Procfile.lean and, with the last service, the shell helper block."
  fl_info "The bench, its sites, apps and databases are not touched."
  [[ "${1:-}" == confirmed ]] || fl_confirm "Uninstall the background service for ${FL_BENCH_NAME}?" || { fl_warn "Cancelled."; return 1; }
  # a second run has nothing to stop or remove: changed[] stays empty then
  fl_bench_is_running && had=1
  fl_agent_loaded && had=1
  for f in "$plist" "$(fl_runner_path)" "$(fl_runner_path_legacy)" "$(fl_procfile_path)" "$(fl_listen_py_path)" "$(fl_listen_js_path)"; do
    [[ ! -f "$f" ]] || had=1
  done
  case "$(fl_rc_block_state "$rc")" in present|legacy) had=1 ;; esac
  keep="$FL_DONE_CHANGED"
  fl_cmd_down || true
  [[ "$had" == "1" ]] || FL_DONE_CHANGED="$keep"
  # a job launchd keeps must keep its plist too, or it would go on
  # restarting with nothing left on disk to remove it by (the orphan path
  # does the same)
  if fl_agent_loaded && ! fl_agent_bootout; then
    fl_fail "${FL_AGENT_MANAGER} still runs $(fl_agent_label); the plist and the runner stay"
    fl_fix "$(fl_agent_bootout_hint "$(fl_agent_target)"), then run this command again"
    return 1
  fi
  if [[ -f "$plist" ]]; then
    dest="${FL_LEGACY_DIR}/$(basename "${plist%.*}")-$(fl_backup_stamp)"
    if [[ "${FL_DRY_RUN:-0}" == "1" ]]; then fl_info "dry-run: would move ${plist} to ${dest}/"
    else
      if ! mkdir -p "$dest" 2>/dev/null || ! mv "$plist" "$dest/" 2>/dev/null; then
        fl_fail "could not move ${plist} to ${dest}/"; return 1
      fi
      fl_ok "moved ${plist} to ${dest}/"
      fl_agent_files_changed
    fi
  fi
  # nothing goes without its backup
  fl_backup_file "$(fl_runner_path)" || return 1
  [[ "${FL_DRY_RUN:-0}" == "1" || ! -f "$(fl_runner_path)" ]] || { rm -f "$(fl_runner_path)"; fl_ok "removed runner (backup: ${FL_LAST_BACKUP})"; }
  fl_backup_file "$(fl_runner_path_legacy)" || return 1
  [[ "${FL_DRY_RUN:-0}" == "1" || ! -f "$(fl_runner_path_legacy)" ]] || { rm -f "$(fl_runner_path_legacy)"; fl_ok "removed the old runner (backup: ${FL_LAST_BACKUP})"; }
  fl_backup_file "$(fl_procfile_path)" || return 1
  [[ "${FL_DRY_RUN:-0}" == "1" || ! -f "$(fl_procfile_path)" ]] || { rm -f "$(fl_procfile_path)"; fl_ok "removed Procfile.lean (backup: ${FL_LAST_BACKUP})"; }
  fl_uninstall_listen_files || return 1
  # the block is one for every bench: it goes with the last service, not the first
  others="$(fl_uninstall_other_services)"
  if [[ "$others" == "0" ]]; then fl_uninstall_helper_block "$rc"
  else fl_note "the shell helper block in ${rc} stays: ${others} other bench(es) still have a service; the last one removes it"; fi
  [[ "$had" == "0" ]] || fl_changed service "$FL_BENCH_NAME" "uninstalled"
  fl_ok "service uninstalled; start the bench by hand with: cd ${FL_BENCH_DIR} && bench start"
}

# fl_uninstall_other_services: how many agents point at a bench folder other than this one (a number)
fl_uninstall_other_services() {
  local f d n=0
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    d="$(fl_plist_working_dir "$f")"
    if [[ -n "$d" ]] && ! fl_same_path "$d" "$FL_BENCH_DIR"; then n=$((n + 1)); fi
  done < <(fl_agent_files all)
  printf '%s' "$n"
}

# the two files Procfile.lean's web and socketio lines start with, each backed
# up first; the folder goes only when nothing else is in it
fl_uninstall_listen_files() {
  local f
  for f in "$(fl_listen_py_path)" "$(fl_listen_js_path)"; do
    [[ -f "$f" ]] || continue
    fl_backup_file "$f" || return 1
    [[ "${FL_DRY_RUN:-0}" == "1" ]] || { rm -f "$f"; fl_ok "removed ${f} (backup: ${FL_LAST_BACKUP})"; }
  done
  [[ "${FL_DRY_RUN:-0}" == "1" ]] || rmdir "$(fl_listen_dir)" 2>/dev/null || true
  return 0
}

# fl_uninstall_helper_block RC: the benchbar block goes from RC (it is one
# for every bench), backed up first; says so only when there was one
fl_uninstall_helper_block() {
  case "$(fl_rc_block_state "$1")" in present|legacy) ;; *) return 0 ;; esac
  fl_rc_block_remove "$1"
  [[ "${FL_DRY_RUN:-0}" == "1" ]] || fl_ok "removed the helper block from ${1}"
}

# The benchbar block in /etc/hosts (a line per site) outlives the service:
# no command of benchbar removes it on its own, and it needs sudo. Offered
# once after uninstall-service --all, to a person at a terminal only; --yes,
# a mode that cannot ask and a dry run print the command instead, so a
# script never edits /etc/hosts. The sites stop resolving until
# benchbar repair writes the lines again. No hosts edit on Linux.
fl_uninstall_hosts_offer() {
  local n manual
  fl_is_linux && return 0
  [[ "$(fl_rc_markers_state "$FL_HOSTS_FILE" "$FL_HOSTS_START" "$FL_HOSTS_END")" == "present" ]] || return 0
  n="$(awk -v s="$FL_HOSTS_START" -v e="$FL_HOSTS_END" '$0 == s { inside = 1 } inside { c++ } $0 == e { inside = 0 } END { print c + 0 }' "$FL_HOSTS_FILE")"
  manual="sudo sed -i '' '/^${FL_HOSTS_START}\$/,/^${FL_HOSTS_END}\$/d' ${FL_HOSTS_FILE}"
  if [[ "${FL_DRY_RUN:-0}" == "1" ]]; then
    fl_info "dry-run: would offer to remove the benchbar block (${n} lines) from ${FL_HOSTS_FILE} (sudo, backup first)"
    return 0
  fi
  if [[ "${FL_ASSUME_YES:-0}" == "1" ]] || fl_noninteractive || [[ ! -t 0 ]] || fl_sudo_gui; then
    fl_note "the benchbar block in ${FL_HOSTS_FILE} stays; to remove it: ${manual}"
    return 0
  fi
  fl_info "${FL_HOSTS_FILE} still has benchbar's block (${n} lines). Without it the sites of your benches no longer resolve; benchbar repair writes it again."
  if ! fl_confirm "Remove the benchbar block from ${FL_HOSTS_FILE} with sudo?"; then
    fl_note "kept; to remove it later: ${manual}"
    return 0
  fi
  if ! fl_sudo_begin "remove the benchbar block from ${FL_HOSTS_FILE}"; then
    fl_warn "skipped without sudo; to remove it: ${manual}"
    return 0
  fi
  fl_backup_file "$FL_HOSTS_FILE" || return 1
  # shellcheck disable=SC2016  # an awk program
  fl_hosts_rewrite "$((-n))" '
    $0 == ENVIRON["S"] { inside = 1 }
    inside { if ($0 == ENVIRON["E"]) inside = 0; next }
    { print }' "S=${FL_HOSTS_START}" "E=${FL_HOSTS_END}" || { fl_note "to remove it: ${manual}"; return 1; }
  fl_ok "removed the benchbar block from ${FL_HOSTS_FILE} (backup: ${FL_LAST_BACKUP:-none})"
}

# benchbar uninstall-service --all: the same for every bench that has a
# com.benchbar agent in ~/Library/LaunchAgents (a folder that is no bench
# any more loses only its agent), one after the other, after one question.
# brew uninstall cannot do this itself: a formula has no uninstall hook.
fl_cmd_uninstall_service_all() {
  local plist dir dirs=() seen=$'\n' rc code=0 n=0 one
  while IFS= read -r plist; do
    [[ -n "$plist" ]] || continue
    dir="$(fl_plist_working_dir "$plist")"
    if [[ -z "$dir" ]]; then fl_warn "$(basename "$plist") names no bench folder; left alone"; continue; fi
    case "$seen" in *$'\n'"${dir}"$'\n'*) continue ;; esac
    seen="${seen}${dir}"$'\n'
    dirs+=("$dir")
  done < <(fl_agent_files)
  rc="$(fl_rc_file)"
  if [[ "${#dirs[@]}" == "0" ]]; then
    case "$(fl_rc_block_state "$rc")" in
      present|legacy) ;;
      *)
        fl_ok "nothing to uninstall: no benchbar agent in ~/Library/LaunchAgents and no helper block${rc:+ in ${rc}}"
        fl_uninstall_hosts_offer || true
        return 0 ;;
    esac
    fl_info "No benchbar agent is installed; the shell helper block in ${rc} is still there."
    fl_confirm "Remove the helper block from ${rc}?" || { fl_warn "Cancelled."; return 1; }
    fl_uninstall_helper_block "$rc"
    fl_uninstall_hosts_offer || true
    return 0
  fi
  fl_info "This removes the background service of ${#dirs[@]} bench(es), one after the other:"
  for dir in "${dirs[@]}"; do
    if fl_is_bench_dir "$dir"; then fl_note "$dir"; else fl_note "${dir}   (no bench there any more: only its agent goes)"; fi
  done
  fl_info "Each loses its launchd agent, runner and Procfile.lean, and the shell helper block goes."
  fl_info "The benches, their sites, apps and databases are not touched."
  fl_confirm "Uninstall the background service of these ${#dirs[@]} bench(es)?" || { fl_warn "Cancelled."; return 1; }
  # a subshell per bench: its own context, and a bench that fails (a job
  # launchd keeps) stops only itself. Not under if or ||, which would turn
  # errexit off inside it. The failure is collected under set +e, where
  # fl_on_error stays silent (errtrace hands it the subshell's exit status too).
  for dir in "${dirs[@]}"; do
    fl_section "$dir"
    set +e
    (set -e; fl_context_init "$dir" "" ""; fl_cmd_uninstall_service confirmed)
    one=$?
    set -e
    if [[ "$one" == "0" ]]; then n=$((n + 1)); else code=1; fi
  done
  # a folder that is no bench any more loses only its agent, so with no
  # bench left the block would stay and run a CLI that is about to go
  fl_uninstall_helper_block "$rc" || code=1
  fl_uninstall_hosts_offer || code=1
  printf '\n'
  if [[ "$code" == "0" ]]; then
    fl_ok "the background service of ${n} bench(es) is uninstalled"
  else
    fl_warn "${n} of ${#dirs[@]} bench(es) uninstalled; see above, then run this again"
  fi
  return "$code"
}
