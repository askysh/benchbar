#!/usr/bin/env bash

# fl_platform_load [service]: picks the platform once, at startup. FL_PLATFORM
# (macos or linux) wins; else the shell's OSTYPE decides (no uname process:
# status polls are cost tested). On Linux the Linux layer is sourced over this
# file: it redefines functions with the same names, so callers never branch.
# "service" also loads the systemd backend (benchbar and phase 02 only).
FL_PLATFORM="${FL_PLATFORM:-}"
fl_platform_load() {
  if [[ -z "$FL_PLATFORM" ]]; then
    case "${OSTYPE:-}" in
      darwin*) FL_PLATFORM=macos ;;
      linux*) FL_PLATFORM=linux ;;
      *) FL_PLATFORM=macos ;;
    esac
  fi
  [[ "$FL_PLATFORM" == "linux" ]] || return 0
  # shellcheck source=lib/frappe-local/platform-linux.sh
  . "${SCRIPT_DIR}/lib/frappe-local/platform-linux.sh"
  if [[ "${1:-}" == "service" && -f "${SCRIPT_DIR}/lib/frappe-local/systemd.sh" ]]; then
    # shellcheck source=lib/frappe-local/systemd.sh
    # shellcheck disable=SC1091  # written by the systemd backend
    . "${SCRIPT_DIR}/lib/frappe-local/systemd.sh"
  fi
  return 0
}

# true on Linux: for the rare place where a whole Mac-only feature is skipped
fl_is_linux() { [[ "${FL_PLATFORM:-}" == "linux" ]]; }

# the site name a fresh bench gets when nothing says otherwise
fl_default_site() { printf 'macdev'; }

# the phase 00 script of this platform (the hints name it)
fl_phase00_script() { printf '00-mac-system-deps.sh'; }

# fl_service_start_hint NAME: the command that starts a service by hand
fl_service_start_hint() { printf 'brew services start %s' "$1"; }

# fl_open_cmd: the program that opens a URL, by name (it may not be installed)
fl_open_cmd() { printf 'open'; }

# fl_open_url URL: opens it in the user's browser; 127 when there is no opener
fl_open_url() {
  command -v open >/dev/null 2>&1 || return 127
  open "$1"
}

# Homebrew's prefix when brew is not on PATH to ask: /opt/homebrew on Apple
# Silicon, /usr/local on an Intel Mac. Every "${FL_BREW_PREFIX:-...}"
# fallback uses it, so an Intel Mac never looks in the Apple Silicon place.
fl_brew_default_prefix() {
  if [[ "$(uname -m)" == "x86_64" ]]; then printf '/usr/local'; else printf '/opt/homebrew'; fi
}

FL_BREW_PREFIX="${FL_BREW_PREFIX:-}"
FL_ARCH="${FL_ARCH:-}"
FL_MIN_DISK_GB="${FL_MIN_DISK_GB:-10}"
FL_CONNECTIVITY_URL="${FL_CONNECTIVITY_URL:-https://1.1.1.1}"

fl_platform_init() {
  [[ "$(uname -s)" == "Darwin" ]] || fl_die "Not running on macOS." "This installer targets macOS."
  fl_require_cmd brew "Install Homebrew from https://brew.sh"
  FL_BREW_PREFIX="$(brew --prefix)"
  FL_ARCH="$(uname -m)"
}

# fl_refuse_root: benchbar never runs as root. A `sudo benchbar repair` (a common answer to
# "permission denied") keeps the user's HOME on macOS, so it would create root owned state
# files, logs, backups and bench locks that every later normal run then fails on. benchbar
# asks for sudo itself, for the steps that need it (/etc/hosts, wkhtmltopdf, the LAN guard).
# No override but the tests': FL_EFFECTIVE_UID counts only under FL_TESTING=1.
fl_refuse_root() {
  local effective_uid="$EUID" hint="Run benchbar as your normal user: it asks for sudo itself, only for the steps that need it."
  [[ "${FL_TESTING:-}" == "1" ]] && effective_uid="${FL_EFFECTIVE_UID:-$EUID}"
  [[ "$effective_uid" == "0" ]] || return 0
  if [[ -n "${SUDO_USER:-}" && "$SUDO_USER" != "root" ]]; then
    hint="${hint} If a run with sudo left root owned files behind, give them back: sudo chown -R ${SUDO_USER} ${FL_STATE_DIR:-~/.local/state/benchbar} (and the logs folder of the bench)."
  fi
  # A client that asked for JSON gets the refusal as JSON (error_id root_refused, exit 64 like
  # every refusal of the command line, which the Mac app, the tray and the shim already read
  # as a plain failure). Without the commands table loaded (the installer) it is the text.
  if declare -F fl_refuse_json >/dev/null; then
    local key=""
    if [[ -n "${COMMAND:-}" ]] && declare -F fl_cmd_key_for >/dev/null; then
      key="$(fl_cmd_key_for "$COMMAND" "${ARGS[0]:-}" 2>/dev/null)" || key=""
    fi
    fl_refuse_json root_refused "Do not run benchbar as root or with sudo." "$hint" "$key"
  fi
  fl_die "Do not run benchbar as root or with sudo." "$hint"
}

fl_preflight_not_root() {
  local effective_uid="$EUID"
  [[ "${FL_TESTING:-}" == "1" ]] && effective_uid="${FL_EFFECTIVE_UID:-$EUID}"
  [[ "$effective_uid" != "0" ]] || fl_die "Do not run this installer as root." "Run it as your normal macOS user; the scripts will ask for sudo only where macOS requires it."
  fl_ok "Running as a regular user"
}

fl_preflight_disk_space() {
  local min_gb="${1:-$FL_MIN_DISK_GB}" path="${2:-$HOME}" available_gb
  if [[ -n "${FL_DISK_AVAILABLE_GB:-}" ]]; then
    available_gb="$FL_DISK_AVAILABLE_GB"
  else
    available_gb="$(df -Pk "$path" | awk 'NR == 2 { print int($4 / 1024 / 1024) }')"
  fi
  [[ -n "$available_gb" ]] || fl_die "Could not determine free disk space." "Check disk availability and re-run."
  if [[ "$available_gb" -lt "$min_gb" ]]; then
    fl_die "At least ${min_gb} GB free disk space is required; found ${available_gb} GB." "Free disk space and re-run."
  fi
  fl_ok "${available_gb} GB free disk space available"
}

fl_preflight_internet() {
  local offline="${1:-0}"
  if [[ "$offline" == "1" || "$FL_DRY_RUN" == "1" ]]; then
    fl_warn "Skipping internet connectivity check."
    return 0
  fi
  fl_require_cmd curl "Install curl or check your macOS base tools."
  curl -fsSL --max-time 5 "$FL_CONNECTIVITY_URL" >/dev/null \
    || fl_die "No internet connection detected." "Connect to the internet, or re-run supported commands with --offline where available."
  fl_ok "Internet connectivity available"
}

fl_preflight_basics() {
  local offline="${1:-0}" min_gb="${2:-$FL_MIN_DISK_GB}" path="${3:-$HOME}"
  fl_preflight_not_root
  fl_preflight_disk_space "$min_gb" "$path"
  fl_preflight_internet "$offline"
}

# bench init writes a crontab (python-crontab). On macOS 14 and later a
# process without Full Disk Access gets "Operation not permitted", and bench
# offers to delete the new bench. "crontab -l" shows the same denial.
fl_crontab_denied() {
  local out
  out="$(crontab -l 2>&1 </dev/null || true)"
  case "$out" in *"Operation not permitted"*|*"not permitted"*) return 0 ;; esac
  return 1
}

# fl_uv_on_path: uv is runnable, after putting the folder of a uv that is not
# on PATH there (Homebrew's <prefix>/bin, or ~/.local/bin, where uv's own
# installer puts it). bench init needs uv: frappe-bench 5.31 and later make
# the env with "uv venv", whoever installed bench itself (issue 112).
fl_uv_on_path() {
  local d
  command -v uv >/dev/null 2>&1 && return 0
  for d in "${FL_BREW_PREFIX:-}/bin" "$HOME/.local/bin"; do
    [[ "$d" != /bin && -x "$d/uv" ]] || continue
    export PATH="${PATH}:${d}"
    return 0
  done
  return 1
}

fl_brew_ensure() {
  local formula="$1"
  if brew list --formula --versions "$formula" >/dev/null 2>&1; then
    fl_info "$formula already installed ($(brew list --versions "$formula" | awk 'NR==1'))"
  else
    fl_run_long "brew install ${formula}" brew install "$formula"
  fi
}

# fl_brew_formula_dates FORMULA: "deprecated disabled deprecation_date
# disable_date" from `brew info --json=v2` (local tap data, no network;
# "-" for an unknown or null value). Homebrew deprecates a formula a year
# before it disables it, and a disabled formula can no longer be installed:
# the profiles must move before that date, and doctor says how close it is.
# "missing - - -" when brew knows no such formula (removed from the tap,
# which Homebrew does about a year after disabling one).
fl_brew_formula_dates() {
  local json deprecated disabled dep_date dis_date
  json="$(HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1 brew info --json=v2 --formula "$1" 2>/dev/null | tr -d '\n')" || true
  [[ -n "$json" ]] || { printf 'missing - - -'; return 0; }
  # BSD sed has no alternation in a BRE: match the word, not true|false
  deprecated="$(printf '%s' "$json" | sed -n 's/.*"deprecated":[[:space:]]*\([a-z]*\).*/\1/p')"
  disabled="$(printf '%s' "$json" | sed -n 's/.*"disabled":[[:space:]]*\([a-z]*\).*/\1/p')"
  dep_date="$(printf '%s' "$json" | sed -n 's/.*"deprecation_date":[[:space:]]*"\([0-9-]*\)".*/\1/p')"
  dis_date="$(printf '%s' "$json" | sed -n 's/.*"disable_date":[[:space:]]*"\([0-9-]*\)".*/\1/p')"
  printf '%s %s %s %s' "${deprecated:--}" "${disabled:--}" "${dep_date:--}" "${dis_date:--}"
}

# fl_brew_formulae_dates FORMULA...: fl_brew_formula_dates for each formula,
# one line each, from ONE `brew info --json=v2 --formula F1 F2 F3` (brew takes
# 0.3 s or more to start, whatever it is asked). The document is long (28 KB
# for four formulae, and bash 3.2 matches patterns on a string in quadratic
# time), so one grep cuts it to the five keys that matter, in order, and the
# lines are read in bash. brew fails the whole call when it knows none of the
# formulae (one removed from the tap), and a name it answers under another
# one (an alias) is not found in the output: for any doubt each formula is
# asked on its own, as before.
fl_brew_formulae_dates() {
  local f n="$#" args=("$@") i=-1 line key val out="" row
  local r_dep=() r_dis=() r_depd=() r_disd=()
  while IFS= read -r line; do
    [[ "$line" =~ ^\"([a-z_]+)\":\ *(.*)$ ]] || continue
    key="${BASH_REMATCH[1]}"; val="${BASH_REMATCH[2]}"
    if [[ "$key" == "name" ]]; then
      # the next formula asked for starts here; any other "name" is not a formula
      if [[ "$((i + 1))" -lt "$n" && "$val" == "\"${args[$((i + 1))]}\"" ]]; then i=$((i + 1)); r_dep[i]="-"; r_dis[i]="-"; r_depd[i]="-"; r_disd[i]="-"; fi
      continue
    fi
    [[ "$i" -ge 0 ]] || continue
    # what the single call read with sed: the last field of that name in the formula
    val="${val//\"/}"
    case "$key" in
      deprecated) r_dep[i]="${val:--}" ;;
      disabled) r_dis[i]="${val:--}" ;;
      deprecation_date) [[ "$val" =~ ^[0-9-]+$ ]] && r_depd[i]="$val" || r_depd[i]="-" ;;
      disable_date) [[ "$val" =~ ^[0-9-]+$ ]] && r_disd[i]="$val" || r_disd[i]="-" ;;
    esac
  done < <(HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ANALYTICS=1 brew info --json=v2 --formula "$@" 2>/dev/null | grep -oE '"(name|deprecated|disabled|deprecation_date|disable_date)": *("[^"]*"|[a-z]+)')
  if [[ "$i" -ne "$((n - 1))" ]]; then
    for f in "$@"; do out="${out}${out:+$'\n'}$(fl_brew_formula_dates "$f")"; done
    printf '%s' "$out"
    return 0
  fi
  i=0
  while [[ "$i" -lt "$n" ]]; do
    row="${r_dep[i]} ${r_dis[i]} ${r_depd[i]} ${r_disd[i]}"
    out="${out}${out:+$'\n'}${row}"
    i=$((i + 1))
  done
  printf '%s' "$out"
}

# fl_date_epoch YYYY-MM-DD: seconds since the epoch at midnight UTC of that
# day (BSD date on macOS, GNU date elsewhere), nothing for a bad date.
fl_date_epoch() {
  [[ "$1" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || return 0
  TZ=UTC date -j -f '%Y-%m-%d %H:%M:%S' "$1 00:00:00" +%s 2>/dev/null || TZ=UTC date -d "$1 00:00:00" +%s 2>/dev/null || true
}

# fl_formula_disable_days_from DEPRECATED DISABLED DISABLE_DATE: how many
# days until Homebrew disables the formula (0 on the day itself, negative
# after; brew install fails from day 0), -1 for a formula that is disabled
# with no date or that brew no longer knows, nothing when no date is set.
FL_FORMULA_DISABLE_WARN_DAYS=90
fl_formula_disable_days_from() {
  local deprecated="$1" disabled="$2" dis_date="$3" at now
  if [[ "$deprecated" == "missing" ]] || [[ "$disabled" == "true" && "$dis_date" == "-" ]]; then printf -- '-1'; return 0; fi
  [[ "$dis_date" != "-" ]] || return 0
  at="$(fl_date_epoch "$dis_date")"
  [[ -n "$at" ]] || return 0
  # FL_NOW: the tests' clock, read only under FL_TESTING=1 (freshness.sh's fl_now too)
  now="$(date +%s)"
  [[ "${FL_TESTING:-}" == "1" ]] && now="${FL_NOW:-$now}"
  if [[ "$now" -ge "$at" ]]; then printf '%s' "$(( -((now - at) / 86400) - 1 ))"; else printf '%s' "$(( (at - now) / 86400 ))"; fi
}

fl_brew_formula_available() {
  local formula="$1"
  brew list --formula --versions "$formula" >/dev/null 2>&1 || brew info "$formula" >/dev/null 2>&1
}

# A bare name (mariadbd, redis-server) is the name of the process, so an
# editor or a tail with that word in its arguments does not count; anything
# else is a pattern for the whole command line.
# macOS matches -x against the title a process gave itself, and Redis runs as
# "redis-server 127.0.0.1:6379": no bare name equals that, so the install on a
# Mac stopped at "redis-server is not running" (found by the real install job,
# issue 139). A bare name is therefore also the first word of a command line,
# with or without its folder, which still leaves out an editor or a tail.
fl_process_running() {
  if [[ "$1" =~ ^[A-Za-z0-9._@-]+$ ]]; then
    pgrep -qx "$1" 2>/dev/null || pgrep -qf "^([^ ]*/)?${1//./\\.}( |\$)" 2>/dev/null
  else
    pgrep -qf "$1" 2>/dev/null
  fi
}

# fl_brew_services_list: brew services list with colour off. Homebrew colours piped output when
# HOMEBREW_COLOR is set, and the codes sit in front of the names and states the callers match; the
# environment is cleared of it and any code that is left is stripped.
fl_brew_services_list() {
  env -u HOMEBREW_COLOR HOMEBREW_NO_COLOR=1 NO_COLOR=1 brew services list 2>/dev/null | sed $'s/\x1b\\[[0-9;]*m//g'
}

fl_brew_service_running() {
  local svc="$1"
  local states
  states="$(fl_brew_services_list | awk -v s="$svc" '$1==s {print $2}' || true)"
  fl_has_line "$states" started
}

# lsof run by a normal user does not list a socket another user owns, so a
# root owned listener on a bench port would look free; netstat lists every
# listening socket (without the owner) and settles it.
fl_port_listening() {
  local port="$1"
  lsof -nP -iTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1 && return 0
  netstat -an -p tcp 2>/dev/null | awk -v p="$port" '$NF == "LISTEN" { n = split($4, a, /[.:]/); if (a[n] == p) f = 1 } END { exit !f }'
}

# The working folder of whatever listens on PORT (the bench's own Redis runs
# inside the bench), or nothing when nothing listens or it cannot be read.
fl_port_owner_cwd() {
  local pid
  pid="$(lsof -ti "tcp:$1" -sTCP:LISTEN 2>/dev/null | awk 'NR==1' || true)"
  [[ -n "$pid" ]] || return 0
  lsof -a -p "$pid" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' | awk 'NR==1'
}

# fl_install_port_blockers: lines "id|message|fix" for a port that another
# program holds and that this install needs. None on macOS: Homebrew's
# MariaDB and Redis cope with an existing server (see the safe mode note).
fl_install_port_blockers() { return 0; }

# The Linux layer (preflight-linux.sh) answers these; on macOS there is nothing
# to look at before the plan: no Windows side, no apt, no blockers but ports.
fl_port_outside_holder() { return 1; }
fl_install_preflight_load() { return 0; }
fl_install_env_blockers() { return 0; }
fl_install_env_warnings() { return 0; }
fl_bench_windows_fs_blocker() { return 0; }

# fl_mariadb_listener_is_own: what listens on 3306 is the profile's own
# Homebrew MariaDB, started by its brew service, and the root password the
# Keychain holds logs in: benchbar's own server, not "an existing MariaDB".
fl_mariadb_listener_is_own() {
  local pid bin pw formula="${FL_MARIADB_FORMULA:-}"
  [[ -n "$formula" ]] && fl_brew_service_running "$formula" || return 1
  pid="$(lsof -ti tcp:3306 -sTCP:LISTEN 2>/dev/null | awk 'NR==1' || true)"
  [[ -n "$pid" ]] || return 1
  bin="$(ps -o command= -p "$pid" 2>/dev/null | awk '{print $1}' || true)"
  # under Homebrew's own prefix, not any folder that has an opt/<formula> in its path
  [[ -n "${FL_BREW_PREFIX:-}" ]] || return 1
  case "$bin" in
    "${FL_BREW_PREFIX}"/opt/"${formula}"/*|"${FL_BREW_PREFIX}"/Cellar/"${formula}"/*) ;;
    *) return 1 ;;
  esac
  pw="$(fl_keychain_get 2>/dev/null || true)"
  [[ -n "$pw" ]] && fl_mariadb_root_verify "$pw"
}

fl_mariadb_safe_mode_note() {
  fl_warn "Existing MariaDB/MySQL may already be using port 3306."
  fl_info "Safe path: keep the existing database untouched, verify the root password, and let the bench script reuse it."
  fl_info "This installer does not delete MariaDB data or reset root auth automatically."
}

fl_ensure_service_started() {
  local formula="$1" proc_pattern="$2" tmpfile
  tmpfile="$(mktemp "${TMPDIR:-/tmp}/benchbar-brew.XXXXXX")"
  if fl_process_running "$proc_pattern" || fl_brew_service_running "$formula"; then
    fl_ok "${formula} is running"
    rm -f "$tmpfile"
    return 0
  fi
  fl_warn "${formula} is not running; starting now"
  if ! brew services start "$formula" >"$tmpfile" 2>&1; then
    if ! grep -q -E 'already (loaded|bootstrapped)|exited with 5' "$tmpfile"; then
      cat "$tmpfile"
      rm -f "$tmpfile"
      fl_die "brew services start ${formula} failed."
    fi
  fi
  rm -f "$tmpfile"
  sleep 2
  fl_process_running "$proc_pattern" || fl_brew_service_running "$formula" || fl_die "${formula} did not come up."
  fl_ok "${formula} is running"
}

fl_parse_mariadb_version() {
  sed -n -e 's/.*[^0-9]\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)-MariaDB.*/\1/p' \
         -e 's/.*Distrib \([0-9][0-9.]*\).*/\1/p'
}

fl_formula_prefix() {
  local formula="$1"
  printf '%s/opt/%s\n' "$FL_BREW_PREFIX" "$formula"
}

fl_python_bin() {
  printf '%s/bin/%s\n' "$(fl_formula_prefix "$FL_PYTHON_FORMULA")" "$FL_PYTHON_BIN_NAME"
}

fl_node_bin() {
  printf '%s/bin/node\n' "$(fl_formula_prefix "$FL_NODE_FORMULA")"
}

fl_npm_bin() {
  printf '%s/bin/npm\n' "$(fl_formula_prefix "$FL_NODE_FORMULA")"
}

fl_mariadb_bin() {
  printf '%s/bin/mariadb\n' "$(fl_formula_prefix "$FL_MARIADB_FORMULA")"
}

# fl_profile_path_exports [PROFILE [MARIADB_FORMULA]]: the shell block's exports, for
# the loaded profile or the one named (the block follows the default bench), with
# the MariaDB that bench has on record: one server serves every bench, and it is
# often not the one a profile names (a v16 bench on the 10.11 of a v15 one).
fl_profile_path_exports() {
  local py="$FL_PYTHON_FORMULA" node="$FL_NODE_FORMULA" db="$FL_MARIADB_FORMULA" row base table_db
  if ! fl_profile_is_loaded "${1:-}"; then
    row="$(fl_profile_toolchain "$1")"
    if [[ -n "$row" ]]; then
      IFS='|' read -r py _ node _ table_db base <<<"$row"
      # a profile on the loaded one's base: the MariaDB in use stays (a bench's pin, a running server)
      [[ "$base" == "$FL_PROFILE" ]] || db="$table_db"
    fi
  fi
  # the default bench's own, also when both benches are on one profile and only one has a record
  [[ -z "${2:-}" ]] || db="$2"
  cat <<EOF
export PATH="${FL_BREW_PREFIX}/opt/${py}/bin:\$PATH"
export PATH="${FL_BREW_PREFIX}/opt/${node}/bin:\$PATH"
export PATH="${FL_BREW_PREFIX}/opt/${db}/bin:\$PATH"
export LDFLAGS="-L${FL_BREW_PREFIX}/opt/openssl@3/lib -L${FL_BREW_PREFIX}/opt/libffi/lib -L${FL_BREW_PREFIX}/opt/zlib/lib"
export CPPFLAGS="-I${FL_BREW_PREFIX}/opt/openssl@3/include -I${FL_BREW_PREFIX}/opt/libffi/include -I${FL_BREW_PREFIX}/opt/zlib/include"
export PKG_CONFIG_PATH="${FL_BREW_PREFIX}/opt/openssl@3/lib/pkgconfig:${FL_BREW_PREFIX}/opt/libffi/lib/pkgconfig:${FL_BREW_PREFIX}/opt/zlib/lib/pkgconfig:${FL_BREW_PREFIX}/opt/mariadb-connector-c/lib/pkgconfig"
EOF
}

# ------------------------------------------------------------- process table (stats)

# fl_proc_table_v VAR: every process as "PID PPID" lines, for the bench's
# process tree. One ps call; its CPU and memory columns stay in FL_PS_SNAP for
# fl_proc_measure_v, so the whole read is one process.
FL_PS_SNAP=""
fl_proc_table_v() {
  local pid ppid out=""
  FL_PS_SNAP="$(ps -axo pid=,ppid=,%cpu=,rss= 2>/dev/null || true)"
  while read -r pid ppid _; do
    [[ "$pid" =~ ^[0-9]+$ && "$ppid" =~ ^[0-9]+$ ]] || continue
    out="${out}${pid} ${ppid}"$'\n'
  done <<<"$FL_PS_SNAP"
  printf -v "$1" '%s' "$out"
}

# fl_proc_measure_v VAR PID...: "PID CPU_TENTHS RSS_KB" per live pid. CPU is
# ps's own %cpu (the system's decaying average, no second sample), in tenths
# of a percent of one core; RSS is ps's, in KiB.
fl_proc_measure_v() {
  local var="$1" want=" ${*:2} " pid cpu rss int frac out=""
  FL_PROC_CPU_SOURCE="ps"; FL_PROC_WINDOW_MS=""
  while read -r pid _ cpu rss; do
    [[ "$want" == *" ${pid} "* && "$rss" =~ ^[0-9]+$ ]] || continue
    cpu="${cpu//,/.}"; int="${cpu%%.*}"; frac="0"
    [[ "$cpu" != *.* ]] || frac="${cpu#*.}"
    [[ "$int" =~ ^[0-9]+$ && "$frac" =~ ^[0-9]*$ ]] || continue
    frac="${frac}0"
    out="${out}${pid} $((10#${int} * 10 + 10#${frac:0:1})) ${rss}"$'\n'
  done <<<"$FL_PS_SNAP"
  printf -v "$var" '%s' "$out"
}

# ------------------------------------------------------------- memory (low RAM Macs)

# A Mac or a Linux machine with this much memory or less is a "low RAM" machine: a bench that
# starts at login, with MariaDB, takes a large part of it for nothing (issues 306, 307, 308).
FL_LOW_RAM_BYTES=8589934592

# fl_ram_total_bytes_v VAR: the memory of this machine in bytes (sysctl hw.memsize on a Mac,
# MemTotal of /proc/meminfo on Linux), empty when it cannot be read
fl_ram_total_bytes_v() {
  local __v="" __k __n __rest
  if fl_is_linux; then
    while read -r __k __n __rest; do
      if [[ "$__k" == "MemTotal:" && "$__n" =~ ^[0-9]+$ ]]; then __v=$((__n * 1024)); break; fi
    done <"${FL_MEMINFO:-/proc/meminfo}" 2>/dev/null || true
  else
    __v="$(sysctl -n hw.memsize 2>/dev/null || true)"
    [[ "$__v" =~ ^[0-9]+$ ]] || __v=""
  fi
  printf -v "$1" '%s' "$__v"
}

# fl_ram_is_low BYTES: 0 when BYTES is a known size of 8 GB or less
fl_ram_is_low() { [[ "$1" =~ ^[0-9]+$ && "$1" -le "$FL_LOW_RAM_BYTES" ]]; }

# fl_autostart_default_v VAR [BYTES]: "off" on a low RAM machine, else "on" (also when the size is
# unknown: the default of every release before this one). BYTES is read when it is not given.
fl_autostart_default_v() {
  local __b="${2-}"
  [[ -n "$__b" ]] || fl_ram_total_bytes_v __b
  if fl_ram_is_low "$__b"; then printf -v "$1" '%s' off; else printf -v "$1" '%s' on; fi
}

# fl_gb_text_v VAR BYTES: BYTES in GB (1024 MiB) rounded to the nearest half, "8 GB", "1.5 GB", "under 0.5 GB".
# Coarse on purpose: doctor acknowledges a warning by its message, and a figure that moved with every
# megabyte would end the acknowledgement at once.
fl_gb_text_v() {
  local halves=$(( ($2 * 2 + 536870912) / 1073741824 ))
  if [[ "$halves" -le 0 ]]; then printf -v "$1" '%s' "under 0.5 GB"
  elif [[ $((halves % 2)) -eq 0 ]]; then printf -v "$1" '%s' "$((halves / 2)) GB"
  else printf -v "$1" '%s' "$((halves / 2)).5 GB"; fi
}

# fl_ram_use_v VAR ROOT_PID: what the processes use right now, "BENCH_KB MARIADB_KB REDIS_KB"
# (resident memory, one ps): BENCH_KB is ROOT_PID (the bench's runner) and everything below it,
# its own Redis and the workers included; MARIADB_KB every mariadbd or mysqld; REDIS_KB the
# redis-server processes that are not part of the bench's tree (Homebrew's, another bench's).
# ROOT_PID may be empty (a bench that does not run: BENCH_KB is 0). Empty when ps says nothing.
fl_ram_use_v() {
  local var="$1" root="${2:-}" snap table="" pid ppid rss comm name closure=" " ram_closure
  local bench=0 db=0 redis=0
  snap="$(ps -axo pid=,ppid=,rss=,comm= 2>/dev/null || true)"
  if [[ -z "$snap" ]]; then printf -v "$var" '%s' ""; return 0; fi
  if [[ "$root" =~ ^[0-9]+$ ]]; then
    while read -r pid ppid _; do
      [[ "$pid" =~ ^[0-9]+$ && "$ppid" =~ ^[0-9]+$ ]] && table="${table}${pid} ${ppid}"$'\n'
    done <<<"$snap"
    fl_proc_closure_v ram_closure "$table" "$root"
    closure=" ${ram_closure//$'\n'/ } "
  fi
  while read -r pid ppid rss comm; do
    [[ "$pid" =~ ^[0-9]+$ && "$rss" =~ ^[0-9]+$ ]] || continue
    name="${comm##*/}"
    if [[ "$closure" == *" ${pid} "* ]]; then bench=$((bench + rss))
    else
      case "$name" in
        mariadbd|mysqld) db=$((db + rss)) ;;
        redis-server) redis=$((redis + rss)) ;;
      esac
    fi
  done <<<"$snap"
  printf -v "$var" '%s' "${bench} ${db} ${redis}"
}
