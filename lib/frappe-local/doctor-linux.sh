#!/usr/bin/env bash
# shellcheck disable=SC2034  # globals are shared with the other lib files
#
# doctor-linux.sh: doctor, repair and report on Linux (Ubuntu and Debian, WSL
# too). Sourced at the end of platform-linux.sh, after checks.sh, repair.sh and
# report.sh, so each function here replaces the Mac one of the same name.
#
# Checks that only make sense on a Mac are left out of the list (not emitted):
# formula_dates, python_leaves, legacy_agents, cleanmymac, mole, app_copies,
# full_disk_access, fork_safety and redis_6379 (the apt redis-server on 6379
# is expected here). The ids that stay keep their ids and action ids, so
# doctor --json and repair --json keep their shape.
#
# wsl_time_sync is added to the list only inside WSL (below), so elsewhere it
# is left out like the Mac checks.
#
# Doctor stays read only and never reads the MariaDB password file.

FL_CHECK_ORDER="brew mariadb_bind mariadb_utf8 pdf_engine env_python env_setuptools bench_version toolchain_node toolchain_yarn toolchain_uv mariadb_version toolchain_pkgconfig socketio assets apps_txt app_branch_policy app_update_pending app_add_pending dependency_behind apps_behind lock_parse lock_drift profile_outdated logs kept_backups bench_path honcho honcho_setuptools procfile bench_listen runner agent runner_heartbeat scheduler stop_flag low_ram_autostart helpers cli_link cli_duplicate dead_agents hosts port_clash orphans ping site_not_served"

# WSL only: the Windows host and NTP in the distro both set its clock
if fl_is_wsl; then FL_CHECK_ORDER="${FL_CHECK_ORDER/ mariadb_bind/ wsl_time_sync mariadb_bind}"; fi

# repair: no python_leaves, legacy_migrate, hosts_entry or redis_stop. The sudo
# steps come first: the credential is dropped right after them
# (fl_sudo_phase_done), before pip, npm and bench run
FL_ACTION_ORDER="mariadb_bind mariadb_utf8 wkhtmltopdf_install node_install yarn_install env_rebuild env_setuptools honcho_install honcho_setuptools node_requirements build clear_cache dead_agents port_block write_procfile write_runner write_plist write_helpers write_cli_link kept_backups rotate_logs autostart_off"
FL_OPTIONAL_ACTIONS="wkhtmltopdf_install autostart_off"

# the apt packages a bench needs: the first two groups fail, the build ones warn
# (mysqlclient for Frappe v16 compiles against them; v15 does not)
FL_LINUX_PKGS_REQUIRED="mariadb-server mariadb-client redis-server"
FL_LINUX_PKGS_BUILD="pkg-config libmariadb-dev"

# the files and tools the checks read, overridable for the tests
# the same folder the install writes to (platform-linux.sh), one override for both
FL_MARIADB_CONF_DIR="${FL_MARIADB_CONF_DIR:-${FL_MYSQL_CONF_DIR:-/etc/mysql/mariadb.conf.d}}"
FL_MYSQL_CNF="${FL_MYSQL_CNF:-/etc/mysql/my.cnf}"
FL_MARIADBD_BIN="${FL_MARIADBD_BIN:-/usr/sbin/mariadbd}"
FL_CPUINFO="${FL_CPUINFO:-/proc/cpuinfo}"

# ------------------------------------------------------------- helpers

fl__apt_installed() {
  local st
  st="$(dpkg-query -W -f='${Status}' "$1" 2>/dev/null || true)"
  [[ "$st" == *"install ok installed"* ]]
}

# fl__apt_missing PACKAGES...: the ones dpkg does not have, space separated
fl__apt_missing() {
  local p out=""
  for p in "$@"; do
    fl__apt_installed "$p" || out="${out}${out:+ }${p}"
  done
  printf '%s' "$out"
}

# fl_bench_which is the shared one (checks.sh): it reads the unit's own PATH
# (fl_launchd_path_value in systemd.sh), the PATH the bench's processes run with.

fl__mariadb_conf_dir() { printf '%s' "${FL_MARIADB_CONF_DIR%/}"; }

# true when /etc/mysql/my.cnf pulls the drop-in folder in
fl__mariadb_includedir_present() {
  local dir
  dir="$(fl__mariadb_conf_dir)"
  [[ -f "$FL_MYSQL_CNF" ]] || return 1
  grep -Eq "^[[:space:]]*!includedir[[:space:]]+${dir}/?[[:space:]]*$" "$FL_MYSQL_CNF" 2>/dev/null
}

# ------------------------------------------------------------- system packages

# Same id as on the Mac (brew): apt packages, the profile's uv Python and
# fnm Node. The fix line names the exact command.
chk_brew() {
  local missing build py node pyver major fixes="" msgs="" only_node=1
  pyver="${FL_PYTHON_BIN_NAME#python}"; major="$FL_NODE_MAJOR"
  # shellcheck disable=SC2086  # the lists are words on purpose
  missing="$(fl__apt_missing $FL_LINUX_PKGS_REQUIRED)"
  if [[ -n "$missing" ]]; then
    msgs="missing apt packages: ${missing}"
    fixes="sudo apt-get install -y ${missing}"
    only_node=0
  fi
  py="$(fl_python_bin)"
  if [[ ! -x "$py" ]]; then
    msgs="${msgs}${msgs:+; }Python ${pyver} (uv) not found"
    fixes="${fixes}${fixes:+ && }uv python install ${pyver}"
    only_node=0
  fi
  node="$(fl_node_bin)"
  if [[ ! -x "$node" ]]; then
    if [[ "$only_node" == "1" ]] && [[ -x "$(fl_fnm_bin)" ]] && [[ -d "${FL_BENCH_DIR}/apps/frappe" ]]; then
      # only Node: a profile that moved to a newer one; the bench still runs on the old
      msgs="Node ${major} (fnm) not found (the profile's Node moved; the bench still runs on the old one)"
    else
      msgs="${msgs}${msgs:+; }Node ${major} (fnm) not found"
    fi
    if [[ -x "$(fl_fnm_bin)" ]]; then
      fixes="${fixes}${fixes:+ && }$(fl_fnm_cmd) install ${major}"
    else
      fixes="${fixes}${fixes:+ && }${FL_SELF_DIR}/00-linux-system-deps.sh --profile ${FL_TEAM_PROFILE:-$FL_PROFILE}   (installs fnm)"
      only_node=0
    fi
  else
    only_node=0
  fi
  if [[ -n "$msgs" ]]; then
    if [[ "$only_node" == "1" ]]; then
      chk__set fail "$msgs" "$(fl_fnm_cmd) install ${major}" node_install
    else
      chk__set fail "$msgs" "$fixes"
    fi
    return 0
  fi
  # shellcheck disable=SC2086
  build="$(fl__apt_missing $FL_LINUX_PKGS_BUILD)"
  if [[ -n "$build" ]]; then
    chk__set warn "${FL_LINUX_PKGS_REQUIRED// /, } installed; missing build packages: ${build} (needed to build mysqlclient for frappe v16)" "sudo apt-get install -y ${build}"
  else
    chk__set ok "${FL_LINUX_PKGS_REQUIRED// /, }, ${FL_LINUX_PKGS_BUILD// /, }, Python ${pyver} (uv) and Node ${major} (fnm) installed"
  fi
}

# ------------------------------------------------------------- toolchain

chk_toolchain_node() {
  local node where ver major bindir
  bindir="$(fl__node_bindir_for "$FL_NODE_MAJOR")"
  if [[ -x "${FL_BENCH_DIR}/env/bin/node" ]]; then node="${FL_BENCH_DIR}/env/bin/node"; where="env/bin/node"
  else node="$(fl_bench_which node)"; where="$node"; fi
  if [[ -z "$node" ]]; then
    if [[ -d "$HOME/.nvm" ]]; then
      chk__set warn "no node on the bench's PATH (nvm's node is only on your shell's PATH, bench does not see it)" "$(fl_fnm_cmd) install ${FL_NODE_MAJOR}" node_install
    else
      chk__set warn "no node on the bench's PATH" "$(fl_fnm_cmd) install ${FL_NODE_MAJOR}" node_install
    fi
    return 0
  fi
  ver="$("$node" --version 2>/dev/null | tr -d 'v' || true)"
  major="${ver%%.*}"
  if [[ "$major" == "$FL_NODE_MAJOR" ]]; then
    chk__set ok "Node ${ver} at ${where}, profile ${FL_TEAM_PROFILE:-$FL_PROFILE} expects ${FL_NODE_MAJOR}"
  elif [[ "$where" == "env/bin/node" ]]; then
    # bench put it there; fnm cannot change it
    chk__set warn "Node ${ver:-unknown} at ${where}, profile ${FL_TEAM_PROFILE:-$FL_PROFILE} expects ${FL_NODE_MAJOR}" "$(fl_fnm_cmd) install ${FL_NODE_MAJOR}, then remove $(printf '%q' "${FL_BENCH_DIR}/env/bin/node") so the bench uses $(printf '%q' "${bindir}/node")"
  else
    chk__set warn "Node ${ver:-unknown} at ${where}, profile ${FL_TEAM_PROFILE:-$FL_PROFILE} expects ${FL_NODE_MAJOR}" "$(fl_fnm_cmd) install ${FL_NODE_MAJOR}   (the bench's PATH puts ${bindir} first)" node_install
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

# As on the Mac, with the phase 00 script as the fix: it runs the pinned uv
# installer after checking its sum, and repair has no action that downloads one.
chk_toolchain_uv() {
  if fl_uv_on_path; then
    chk__set ok "uv at $(command -v uv)"
  else
    chk__set warn "uv is not installed: bench (frappe-bench 5.31 and later) needs it to rebuild the env, to add an app and to update one" "$(fl_uv_install_hint)"
  fi
}

chk_toolchain_pkgconfig() {
  local pc ver
  pc="$(fl_bench_which pkg-config)"
  if [[ -z "$pc" ]]; then
    chk__set warn "no pkg-config on the bench's PATH (mysqlclient for frappe v16 needs it)" "sudo apt-get install -y pkg-config libmariadb-dev"
    return 0
  fi
  ver="$("$pc" --version 2>/dev/null || true)"
  if "$pc" --exists libmariadb 2>/dev/null; then
    chk__set ok "pkg-config ${ver} finds libmariadb"
  else
    chk__set warn "pkg-config ${ver} does not find libmariadb" "sudo apt-get install -y libmariadb-dev"
  fi
}

# ------------------------------------------------------------- MariaDB

# The version of the server listening on 3306: the binary behind the
# listener (/proc/PID/exe), else /usr/sbin/mariadbd. Never logs in, so the
# password file is never read.
fl_mariadb_server_version() {
  local pid exe bin=""
  pid="$(fl_port_listener_pid 3306)"
  if [[ "$pid" =~ ^[1-9][0-9]*$ ]]; then
    exe="$(readlink "${FL_PROC_DIR}/${pid}/exe" 2>/dev/null || true)"
    exe="${exe% (deleted)}"
    [[ "$exe" == */mariadbd && -x "$exe" ]] && bin="$exe"
  fi
  [[ -n "$bin" ]] || bin="$FL_MARIADBD_BIN"
  [[ -x "$bin" ]] || return 0
  "$bin" --version 2>/dev/null | fl_parse_mariadb_version | awk 'NR==1'
}

# "formula version" of the server on 3306, the formula being the profile's
# name for that series (mariadb@10.11), so the policy comparison works
fl_mariadb_running_formula_linux() {
  local ver
  # fl_port_listening, not the owner pid: ss hides the owner of the apt mariadbd (user mysql) from a regular user
  fl_port_listening 3306 || return 0
  ver="$(fl_mariadb_server_version)"
  [[ -n "$ver" ]] || return 0
  printf 'mariadb@%s %s' "$(printf '%s' "$ver" | awk -F. '{print $1 "." $2}')" "$ver"
}

# shellcheck disable=SC2153  # FL_MARIADB_MIN is set by the profile
chk_mariadb_version() {
  local ver mm
  if ! fl_port_listening 3306; then
    chk__set warn "nothing listens on 3306: MariaDB is not running" "sudo systemctl start mariadb"
    return 0
  fi
  ver="$(fl_mariadb_server_version)"
  mm="$(fl_mm_num "$ver")"
  if [[ -z "$ver" ]]; then
    chk__set ok "MariaDB listens on 3306 (version not readable)"
  elif [[ "$mm" -lt "$(fl_mm_num "$FL_MARIADB_MIN")" ]]; then
    chk__set warn "MariaDB ${ver} is older than ${FL_MARIADB_MIN}, the oldest profile ${FL_PROFILE} supports" "sudo apt-get install -y mariadb-server   (or MariaDB's own apt repository: https://mariadb.org/download/?t=repo-config)"
  elif [[ "$mm" -gt "$(fl_mm_num "$FL_MARIADB_MAX")" ]]; then
    chk__set warn "MariaDB ${ver} is newer than ${FL_MARIADB_MAX}, the newest profile ${FL_PROFILE} is tested with" "sudo apt-get install -y mariadb-server   (or MariaDB's own apt repository: https://mariadb.org/download/?t=repo-config)"
  else
    chk__set ok "MariaDB ${ver} on 3306 (profile ${FL_PROFILE} accepts ${FL_MARIADB_MIN} to ${FL_MARIADB_MAX})"
  fi
}

fl_mariadb_dropin_path() {
  printf '%s/99-benchbar-local-only.cnf' "$(fl__mariadb_conf_dir)"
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
      chk__set warn "MariaDB listens on${exposed} (reachable from the network)" "${FL_SELF} repair (writes ${dropin} with sudo and restarts MariaDB)" mariadb_bind
    else
      chk__set ok "MariaDB listens on 127.0.0.1 only"
    fi
    return 0
  fi
  if [[ -f "$dropin" ]] || grep -qs 'bind-address[[:space:]]*=[[:space:]]*127\.0\.0\.1' "$(fl__mariadb_conf_dir)"/*.cnf 2>/dev/null; then
    chk__set ok "MariaDB is not running; bind-address drop-in present"
  else
    chk__set warn "MariaDB is not running and no bind-address drop-in exists" "${FL_SELF} repair (writes ${dropin} with sudo)" mariadb_bind
  fi
}

chk_mariadb_utf8() {
  local dropin status
  dropin="$(fl__mariadb_conf_dir)/99-frappe.cnf"
  status="$(fl_template_status "$dropin" "$(fl_template_render mariadb-frappe.cnf)")"
  case "$status" in
    current) chk__set ok "utf8mb4 drop-in ${dropin} is current" ;;
    foreign)
      if grep -q 'character-set-server[[:space:]]*=[[:space:]]*utf8mb4' "$dropin" 2>/dev/null; then
        chk__set ok "${dropin} sets utf8mb4 (not written by benchbar, left alone)"
      else
        chk__set warn "${dropin} exists but does not set utf8mb4" "${FL_SELF} repair (writes it with sudo and restarts MariaDB)" mariadb_utf8
        return 0
      fi ;;
    *) chk__set warn "utf8mb4 drop-in is ${status} (${dropin}); Frappe needs utf8mb4 server wide" "${FL_SELF} repair (writes it with sudo and restarts MariaDB)" mariadb_utf8; return 0 ;;
  esac
  # the drop-in only counts when my.cnf pulls the folder in. The server's
  # live charset is not queried: doctor is read only and must never read the
  # password file (the app runs it on a timer).
  if ! fl__mariadb_includedir_present; then
    chk__set warn "${FL_MYSQL_CNF} is missing or has no '!includedir ${FL_MARIADB_CONF_DIR}', so the utf8mb4 drop-in is ignored" "add the line '!includedir ${FL_MARIADB_CONF_DIR}/' to ${FL_MYSQL_CNF} (sudo), then: sudo systemctl restart mariadb   (Ubuntu's own my.cnf has it; benchbar does not edit that file)"
  fi
}

# ------------------------------------------------------------- service unit, hosts

# agent: the bench's systemd user unit. fl_agent_* read systemd (systemd.sh).
chk_agent() {
  fl_render_ensure
  local unit state pid code
  unit="$(fl_agent_plist_path)"
  chk__template "systemd unit" "$unit" "$FL_R_PLIST" write_plist
  [[ "$CHK_STATUS" == "ok" ]] || return 0
  if ! fl_agent_loaded; then
    if fl_user_manager_down; then
      # not "not loaded": nothing could be asked. Repairing the unit file cannot help
      chk__set warn "$(fl_user_manager_msg)" "$(fl_user_manager_fix)"
    else
      chk__set warn "unit $(fl_agent_label) is written but not loaded" "$(fl_agent_load_hint "$unit")" write_plist
    fi
    return 0
  fi
  state="$(fl_agent_field state)"; pid="$(fl_agent_field pid)"; code="$(fl_agent_field 'last exit code')"
  if [[ "$state" == "running" ]]; then
    chk__set ok "unit $(fl_agent_label) loaded, running (pid ${pid:-?})"
  elif [[ -n "$code" && "$code" != "0" && "$code" != "(never exited)" ]]; then
    chk__set warn "unit loaded, ${state:-not running}, last exit code ${code}" "${FL_SELF} logs"
  else
    chk__set ok "unit $(fl_agent_label) loaded, ${state:-not running}"
  fi
}

# No /etc/hosts edit on Linux: *.localhost resolves to loopback by itself.
# The name has to resolve to 127.0.0.1 or ::1, whichever way (nss-myhostname,
# systemd-resolved, a hosts line the user made).
# the fix for a site name that does not resolve: *.localhost needs
# nss-myhostname (the install adds it); any other name needs a hosts line
fl_linux_hosts_fix() {
  case "$FL_SITE" in
    *.localhost) printf "sudo apt-get install -y libnss-myhostname (it adds 'myhostname' to the hosts line of /etc/nsswitch.conf; check that line if the package is already there)" ;;
    *) printf "use a *.localhost site name (%s site default <name>.localhost), or map this one yourself: echo '127.0.0.1 %s' | sudo tee -a /etc/hosts" "$FL_SELF" "$FL_SITE" ;;
  esac
}

chk_hosts() {
  local first
  first="$(getent hosts "$FL_SITE" 2>/dev/null | awk 'NR == 1 {print $1}')"
  case "$first" in
    127.0.0.1|::1) chk__set ok "${FL_SITE} resolves to ${first}" ;;
    "") chk__set fail "${FL_SITE} does not resolve (getent hosts finds nothing)" "$(fl_linux_hosts_fix)" ;;
    *) chk__set fail "${FL_SITE} resolves to ${first}, not to 127.0.0.1 or ::1" "$(fl_linux_hosts_fix)" ;;
  esac
}

# wsl_time_sync: Hyper-V sets the clock of a WSL distro from Windows. When
# systemd-timesyncd also runs NTP there, a Windows clock that has drifted is
# stepped back by every NTP poll (about every 32 s), and one step can stop a
# blocking Redis wait in the worker, which ends the whole bench. One time
# source is the guidance and the host one cannot be turned off from the guest.
# No repair action: it needs sudo, which this tool keeps for apt and MariaDB.
chk_wsl_time_sync() {
  local ntp=""
  command -v timedatectl >/dev/null 2>&1 && ntp="$(timedatectl show -p NTP --value 2>/dev/null || true)"
  if [[ "$ntp" == "yes" ]]; then
    chk__set warn "two clocks set this distro's time: the Windows host and NTP (systemd-timesyncd); when Windows drifts, each NTP poll steps the clock, and a step can stop a bench's worker" "sudo timedatectl set-ntp false"
  else
    chk__set ok "NTP is off in this distro; the Windows host sets the clock"
  fi
}

# Homebrew and the installer's app hand-off do not exist here; only the
# bashrc block and ~/.local/bin links matter (chk_helpers, chk_cli_link)
chk_cli_duplicate() {
  chk__set ok "no other copy: Homebrew and the app are not part of a Linux install"
}

# ------------------------------------------------------------- repair

# apt, the .deb and the MariaDB config and restart need root; nothing else does
fl_action_needs_sudo() {
  case "$1" in mariadb_bind|mariadb_utf8|wkhtmltopdf_install) return 0 ;; esac
  return 1
}

# the bench's tools by the uv Python and fnm Node folders; the apt -dev
# packages put headers and pkg-config files where the compiler looks
fl_bench_env_exports() {
  local py node
  py="$(fl_python_bin)"; node="$(fl_node_bin)"
  export PATH="${py%/*}:${node%/*}:$HOME/.local/bin:$PATH"
}

# Only Node: the old one stays for whatever else uses it, and the bench's
# PATH (shell block, unit) puts the profile's first.
act_node_install() {
  if [[ -x "$(fl_node_bin)" ]]; then
    fl_info "Node ${FL_NODE_MAJOR} is already installed"
    return 0
  fi
  [[ -x "$(fl_fnm_bin)" ]] || { fl_fail "fnm is not installed; run ${FL_SELF_DIR}/00-linux-system-deps.sh --profile ${FL_TEAM_PROFILE:-$FL_PROFILE}"; return 1; }
  FNM_DIR="$(fl__fnm_dir)" fl_run_long "fnm install ${FL_NODE_MAJOR}" "$(fl_fnm_bin)" install "$FL_NODE_MAJOR" || return 1
  [[ -x "$(fl_node_bin)" || "${FL_DRY_RUN:-0}" == "1" ]] || { fl_fail "Node ${FL_NODE_MAJOR} installed, but $(fl_node_bin) is missing"; return 1; }
  # fnm names the folder after the full version (v24.24.0), which nobody knew before the install: the
  # unit and the helper block rendered at the start name a folder that does not exist
  fl_render_all
}

# yarn is global to a Node: a new Node needs its own.
act_yarn_install() {
  local npm
  npm="$(fl_npm_bin)"
  [[ -x "$npm" || "${FL_DRY_RUN:-0}" == "1" ]] || { fl_fail "no npm at ${npm}; install Node ${FL_NODE_MAJOR} first ($(fl_fnm_cmd) install ${FL_NODE_MAJOR})"; return 1; }
  fl_run_long "npm install -g yarn@${FL_PIN_YARN} (Node ${FL_NODE_MAJOR})" "$npm" install -g "yarn@${FL_PIN_YARN}" || return 1
  return 0
}

# ------------------------------------------------------------- report

# a WSL Desktop can be a Windows folder: the reports live in the state folder
fl_report_default_out() { printf '%s/reports' "$FL_STATE_DIR"; }

fl_report_platform_versions() {
  local f="$1"
  fl_report_cmd "$f" "OS (os-release)" cat "$FL_OS_RELEASE"
  fl_report_cmd "$f" "kernel" uname -r
  fl_report_cmd "$f" "arch" uname -m
  fl_report_cmd "$f" "WSL" printf '%s\n' "$(fl_is_wsl && printf yes || printf no)"
  # shellcheck disable=SC2016  # an awk program
  fl_report_cmd "$f" "cpu" awk -F': *' '/^model name/ {print $2; exit}' "$FL_CPUINFO"
  # shellcheck disable=SC2016  # dpkg-query's own format string
  fl_report_cmd "$f" "apt packages" dpkg-query -W -f='${Package} ${Version}\n' mariadb-server redis-server pkg-config libmariadb-dev
  fl_report_cmd "$f" "uv" uv --version
  fl_report_cmd "$f" "fnm" "$(fl_fnm_bin)" --version
}

# the systemd user unit instead of the launchd agent
fl_report_agent() {
  local unit
  unit="$(fl_agent_label).service"
  : >"${FL_REPORT_DIR}/systemd.txt"
  fl_report_cmd systemd.txt "systemctl --user status ${unit}" systemctl --user status "$unit" --no-pager
  : >"${FL_REPORT_DIR}/journal.txt"
  fl_report_cmd journal.txt "journalctl --user -u ${unit} -n ${FL_REPORT_TAIL_LINES}" journalctl --user -u "$unit" -n "$FL_REPORT_TAIL_LINES" --no-pager
  fl_report_copy "$(fl_agent_plist_path)" agent.service
}

# The names this machine goes by: what "hostname" prints, its short form and
# /etc/hostname. One per line, longest first, nothing shorter than three
# characters, never localhost.
fl_report_host_names() {
  local h
  h="$(hostname 2>/dev/null || true)"
  {
    printf '%s\n' "$h"
    printf '%s\n' "${h%%.*}"
    head -n1 /etc/hostname 2>/dev/null || true
  } | awk 'length($0) >= 3 && $0 != "localhost" && !seen[$0]++ { print length($0) "\t" $0 }' | sort -rn | cut -f2-
}

# ------------------------------------------------------------- doctor --prerequisites

# What Ubuntu 24.04 (WSL or not) needs before "benchbar install": no bench,
# read only, no sudo. The same ids and levels as the Mac list, plus the Linux
# ones; the first group is fl_prereq_platform_first, the MariaDB one the
# "extra" slot after the bench folder (doctor.sh).
# overridable for the tests
FL_MEMINFO="${FL_MEMINFO:-/proc/meminfo}"
FL_APT_DIR="${FL_APT_DIR:-/etc/apt}"
# total memory (MB) from which the memory check is ok, and from which it only warns
FL_PREREQ_MEM_OK_MB="${FL_PREREQ_MEM_OK_MB:-3500}"
FL_PREREQ_MEM_WARN_MB="${FL_PREREQ_MEM_WARN_MB:-1800}"

fl__prereq_user() { printf '%s' "${FL_OS_USER:-${USER:-$(id -un 2>/dev/null || true)}}"; }

# the os-release field NAME without quotes
fl__os_release_field() {
  local line
  [[ -r "$FL_OS_RELEASE" ]] || return 0
  while IFS= read -r line; do
    case "$line" in "$1="*) line="${line#*=}"; line="${line//\"/}"; printf '%s' "$line"; return 0 ;; esac
  done <"$FL_OS_RELEASE"
}

# the first archive URL apt is set up with: Ubuntu 24.04's deb822 file, then
# the classic sources.list, else the Ubuntu archive
fl__apt_mirror_url() {
  local f url=""
  for f in "$FL_APT_DIR"/sources.list.d/*.sources; do
    [[ -f "$f" ]] || continue
    url="$(sed -n 's/^URIs:[[:space:]]*\([^[:space:]]*\).*/\1/p' "$f" | awk 'NR==1')"
    [[ -z "$url" ]] || break
  done
  if [[ -z "$url" && -f "$FL_APT_DIR/sources.list" ]]; then
    url="$(awk '/^deb[[:space:]]/ { for (i = 2; i <= NF; i++) if ($i ~ /^https?:/) { print $i; exit } }' "$FL_APT_DIR/sources.list")"
  fi
  printf '%s' "${url:-http://archive.ubuntu.com/ubuntu/}"
}

# true when a request to URL gets an answer (curl, else a TCP connect)
fl__url_reachable() {
  local url="$1" host port=80
  if command -v curl >/dev/null 2>&1; then
    curl -fsS -I -o /dev/null --max-time 6 "$url" >/dev/null 2>&1
    return
  fi
  host="${url#*://}"; host="${host%%/*}"
  case "$url" in https:*) port=443 ;; esac
  (exec 3<>"/dev/tcp/${host}/${port}") >/dev/null 2>&1
}

fl_prereq_platform_first() {
  local id ver arch uid user groups mem_kb mb level apt_url linger_now fix ok_mb watches
  # Windows' listening ports, for the default ports check that follows (WSL)
  fl_wsl_windows_load

  # the distribution: Ubuntu 24.04 is what is tested
  id="$(fl__os_release_field ID)"; ver="$(fl__os_release_field VERSION_ID)"
  if [[ "$id" == "ubuntu" && "$ver" == "24.04" ]]; then
    fl_prereq_add linux_distro ok "$(fl_linux_os_summary)"
  else
    fl_prereq_add linux_distro warn "$(fl_linux_os_summary); BenchBar is tested on Ubuntu 24.04" "use Ubuntu 24.04 (in WSL: wsl --install -d Ubuntu-24.04)"
  fi

  # the patched wkhtmltopdf package is built for x86_64 and arm64 only
  arch="${FL_ARCH:-$(uname -m)}"
  if [[ -n "$(fl_wkhtmltopdf_deb_arch)" ]]; then fl_prereq_add architecture ok "$arch"
  else fl_prereq_add architecture warn "PDF printing is not set up on ${arch}: the patched wkhtmltopdf package is built for x86_64 and arm64 only" "use an x86_64 or arm64 machine to print PDFs from Frappe"; fi

  # the installer refuses root and asks for sudo itself
  uid="$EUID"
  [[ "${FL_TESTING:-}" == "1" ]] && uid="${FL_EFFECTIVE_UID:-$EUID}"
  user="$(fl__prereq_user)"
  if [[ "$uid" == "0" ]]; then
    fl_prereq_add regular_user fail "running as root; benchbar must run as your own user" "log in as a normal user (in WSL: wsl -u <user>)"
  else
    fl_prereq_add regular_user ok "$user"
  fi

  # sudo: installed, and the user may use it (the sudo or admin group). Nothing
  # is run as root here and no password is read.
  groups="${FL_PREREQ_GROUPS:-$(id -nG 2>/dev/null || true)}"
  if ! command -v sudo >/dev/null 2>&1; then
    fl_prereq_add sudo fail "sudo is not installed" "install it as root: apt-get install -y sudo"
  elif [[ " $groups " == *" sudo "* || " $groups " == *" admin "* ]]; then
    fl_prereq_add sudo ok "${user} is in the sudo group; sudo asks for its password (BENCHBAR_SUDO=env passes it without a terminal)"
  else
    # a sudoers rule can still allow it (nothing here runs sudo to find out)
    fl_prereq_add sudo warn "${user} is not in the sudo or admin group; apt and MariaDB can be set up only if a sudoers rule allows ${user}" "if sudo is refused, add the user as root: usermod -aG sudo ${user}"
  fi

  # apt: the program, and a reachable archive (a warning: a mirror or a proxy may differ)
  if ! command -v apt-get >/dev/null 2>&1; then
    fl_prereq_add apt fail "apt-get was not found" "BenchBar needs an apt based system (Ubuntu or Debian)"
  else
    apt_url="$(fl__apt_mirror_url)"
    if fl__url_reachable "$apt_url"; then fl_prereq_add apt ok "${apt_url} is reachable"
    else fl_prereq_add apt warn "${apt_url} did not answer; the install downloads its packages from there" "check the network and any proxy, then: sudo apt-get update"; fi
  fi

  # systemd as PID 1 (a WSL distro needs it switched on): bench services are user units
  if fl_linux_systemd_booted || [[ "$(cat "${FL_PROC_DIR}/1/comm" 2>/dev/null || true)" == "systemd" ]]; then
    fl_prereq_add systemd ok "systemd runs as PID 1" "" ",\"enabled\":true"
  else
    if fl_is_wsl; then fix="add systemd=true under [boot] in /etc/wsl.conf (sudo), then in Windows: wsl --terminate ${WSL_DISTRO_NAME:-<distro>}"
    else fix="boot this system with systemd as its init"; fi
    fl_prereq_add systemd fail "systemd is not running as PID 1; bench services run as systemd user units" "$fix" ",\"enabled\":false"
  fi

  # lingering lets the bench come back after a reboot without a login (install turns it on)
  linger_now="$(loginctl show-user "$user" -p Linger --value 2>/dev/null || true)"
  if [[ "$linger_now" == "yes" ]]; then
    fl_prereq_add linger ok "lingering is on for ${user}" "" ",\"enabled\":true"
  else
    fl_prereq_add linger warn "lingering is off for ${user}; a bench returns after a reboot only once you log in (install turns it on)" "sudo loginctl enable-linger ${user}" ",\"enabled\":false"
  fi

  # the user manager the bench unit runs under: sudo -iu, su - and cron have no login
  # session, so systemctl --user finds no bus (the fix of issue 115)
  if fl_user_manager_reachable; then
    fl_prereq_add user_bus ok "the systemd user manager answers for ${user}"
  else
    fl_prereq_add user_bus warn "$(fl_user_manager_msg)" "$(fl_user_manager_fix)"
  fi

  # memory: MariaDB, Redis, the web server, workers and the asset build
  mem_kb="$(awk '/^MemTotal:/ { print $2; exit }' "$FL_MEMINFO" 2>/dev/null || true)"
  if [[ "$mem_kb" =~ ^[0-9]+$ ]]; then
    mb=$((mem_kb / 1024))
    level=ok
    # WSL: bench build can be killed below about 6 GB, so that is where it stops being ok
    ok_mb="$FL_PREREQ_MEM_OK_MB"
    fl_is_wsl && [[ "$FL_WSL_MEM_WARN_MB" -gt "$ok_mb" ]] && ok_mb="$FL_WSL_MEM_WARN_MB"
    [[ "$mb" -ge "$ok_mb" ]] || level=warn
    [[ "$mb" -ge "$FL_PREREQ_MEM_WARN_MB" ]] || level=fail
    if fl_is_wsl; then fix='give WSL more memory: memory=8GB under [wsl2] in %UserProfile%\.wslconfig (BenchBar never edits that file), then wsl.exe --shutdown in Windows'
    else fix="add memory to this machine"; fi
    fl_prereq_add memory "$level" "${mb} MB of memory" "$([[ "$level" == ok ]] || printf '%s' "$fix")" ",\"total_mb\":${mb}"
  else
    fl_prereq_add memory warn "could not read the memory size" "" ",\"total_mb\":null"
  fi

  # file watchers: benchwatch and bench build --watch use inotify; the Ubuntu default is too low for a bench
  watches="$(cat "${FL_INOTIFY_FILE:-/proc/sys/fs/inotify/max_user_watches}" 2>/dev/null || true)"
  if [[ "$watches" =~ ^[0-9]+$ ]]; then
    if [[ "$watches" -ge 524288 ]]; then
      fl_prereq_add inotify_watches ok "fs.inotify.max_user_watches is ${watches}" "" ",\"max_user_watches\":${watches}"
    else
      fl_prereq_add inotify_watches warn "fs.inotify.max_user_watches is ${watches}, below 524288; benchwatch and bench build --watch can run out of file watchers" \
        "echo 'fs.inotify.max_user_watches=524288' | sudo tee /etc/sysctl.d/60-benchbar.conf && sudo sysctl --system" ",\"max_user_watches\":${watches}"
    fi
  else
    # always in the list, so the prerequisites have the same ids on every Linux
    fl_prereq_add inotify_watches ok "could not read fs.inotify.max_user_watches" "" ",\"max_user_watches\":null"
  fi
}

# an apt MariaDB that is running with a root password benchbar does not know
# (a fresh one logs in over the socket and is secured by the install)
fl_prereq_platform_extra() {
  local pw
  if ! fl_linux_pkg_installed mariadb-server; then
    fl_prereq_add mariadb_password ok "MariaDB is not installed yet; the install sets it up and keeps its root password in $(fl__secret_file)" "" ",\"needs_password\":false"
    return 0
  fi
  if ! fl_linux_unit_active mariadb; then
    fl_prereq_add mariadb_password ok "MariaDB is installed and not running; the install starts it" "" ",\"needs_password\":false"
    return 0
  fi
  if [[ -n "${MARIADB_ROOT_PASSWORD:-}" ]] && fl_mariadb_root_verify "$MARIADB_ROOT_PASSWORD"; then
    fl_prereq_add mariadb_password ok "MARIADB_ROOT_PASSWORD logs in" "" ",\"needs_password\":false"
    return 0
  fi
  pw="$(fl_keychain_get || true)"
  if [[ -n "$pw" ]] && fl_mariadb_root_verify "$pw"; then
    fl_prereq_add mariadb_password ok "the password file ($(fl__secret_file)) logs in" "" ",\"needs_password\":false"
    return 0
  fi
  if fl_mariadb_root_open; then
    fl_prereq_add mariadb_password ok "MariaDB root has no password; the install secures it" "" ",\"needs_password\":false"
    return 0
  fi
  fl_prereq_add mariadb_password warn "MariaDB is already running and benchbar has no root password for it. A fresh apt install needs nothing (the install secures it with sudo); a root password you set yourself must be passed" "pass MARIADB_ROOT_PASSWORD='...' to benchbar install" ",\"needs_password\":true"
}
