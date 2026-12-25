#!/usr/bin/env bash
# A bench that starts at login on a Mac with 8 GB of RAM or less (issues 306, 307, 308):
#   install   asks "Start this bench when you log in?", off by default on a Mac of 8 GB or less,
#             the choice is in the plan (text and JSON), --autostart on|off chooses, --yes and
#             BENCHBAR_NONINTERACTIVE use the RAM based default, the summary says what starts at login
#   doctor    low_ram_autostart: a WARN on 8 GB or less when the bench or MariaDB starts at login,
#             never on 16 GB, with the RAM in use, a fix, an action, and acknowledged like any warning
#   status    memory: what the bench, MariaDB and Redis use now
# The RAM is the sysctl mock (MOCK_HW_MEMSIZE, 16 GB unless a test says otherwise); the processes
# are $MOCK_STATE/pscomm, which the ps mock answers "ps -axo pid=,ppid=,rss=,comm=" from.
# shellcheck source=tests/lib/harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"
# shellcheck source=tests/lib/install-stream.sh
. "$ROOT/tests/lib/install-stream.sh"

GB8=8589934592
GB16=17179869184
BENCH="$HOME/frappe-bench"
export MARIADB_ROOT_PASSWORD=rootpw ADMIN_PASSWORD=adminpw
stream_machine

# plan_of ARGS...: the plan line of "install --json --dry-run ARGS" (fields read with pl EXPR)
plan_of() { stream install --json --dry-run --bench-dir "$BENCH" --site macdev "$@"; }
pl() { sx "e[0]$1"; }

# ---- the install plan: the RAM based default
export MOCK_HW_MEMSIZE="$GB8"
plan_of
assert_eq "0" "$CODE" "$(cat "$STREAM.err")"
assert_eq "False default $GB8" "$(pl '["autostart"]') $(pl '["autostart_source"]') $(pl '["ram_bytes"]')" "(8 GB: off by default)"
export MOCK_HW_MEMSIZE="$GB16"
plan_of
assert_eq "True default $GB16" "$(pl '["autostart"]') $(pl '["autostart_source"]') $(pl '["ram_bytes"]')" "(16 GB: on by default)"
# the size exactly at the limit is low, one byte above it is not
MOCK_HW_MEMSIZE=$((GB8 + 1)) plan_of
assert_eq "True" "$(pl '["autostart"]')" "(more than 8 GB)"
MOCK_HW_MEMSIZE="$GB8" plan_of
assert_eq "False" "$(pl '["autostart"]')" "(exactly 8 GB)"
# a machine whose memory cannot be read keeps what every release did: on
MOCK_HW_MEMSIZE="unknown" plan_of
assert_eq "True default None" "$(pl '["autostart"]') $(pl '["autostart_source"]') $(pl '["ram_bytes"]')" "(unknown size: on)"

# ---- --autostart chooses, whatever the RAM
MOCK_HW_MEMSIZE="$GB8" plan_of --autostart on
assert_eq "True flag" "$(pl '["autostart"]') $(pl '["autostart_source"]')"
MOCK_HW_MEMSIZE="$GB16" plan_of --autostart off
assert_eq "False flag" "$(pl '["autostart"]') $(pl '["autostart_source"]')"
MOCK_HW_MEMSIZE="$GB16" plan_of --autostart=off
assert_eq "False flag" "$(pl '["autostart"]') $(pl '["autostart_source"]')" "(--autostart=off)"
plan_of --autostart maybe
assert_eq "1" "$CODE"
assert_contains "$(sx 'e[0]["error"]')" "--autostart takes on or off"
plan_of --autostart
assert_eq "64" "$CODE" "(a usage error: --autostart needs a value)"

# ---- the plan's token covers the choice: the token of a plan with autostart on is not the one of off
MOCK_HW_MEMSIZE="$GB16" plan_of --autostart on
tok_on="$(pl '["token"]')"
MOCK_HW_MEMSIZE="$GB16" plan_of --autostart off
tok_off="$(pl '["token"]')"
[[ "$tok_on" != "$tok_off" ]] || fail "the token ignores the autostart choice"

# ---- --yes and BENCHBAR_NONINTERACTIVE never ask: the RAM based default, shown in the plan
export MOCK_HW_MEMSIZE="$GB8"
run_fm_split install --dry-run --yes --bench-dir "$BENCH" --site macdev
assert_eq "0" "$CODE" "$ERR"
assert_contains "$OUT" "Start at login"
assert_contains "$OUT" "off"
assert_contains "$OUT" "8 GB"
assert_contains "$OUT" "benchbar autostart on"
assert_not_contains "$OUT" "Start this bench when you log in?"
set +e; OUT="$(BENCHBAR_NONINTERACTIVE=1 "$FM" install --dry-run --bench-dir "$BENCH" --site macdev 2>&1 </dev/null)"; CODE=$?; set -e
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "Start at login"
assert_not_contains "$OUT" "Start this bench when you log in?"
export MOCK_HW_MEMSIZE="$GB16"
run_fm_split install --dry-run --yes --bench-dir "$BENCH" --site macdev
assert_contains "$OUT" "Start at login"
assert_contains "$OUT" "on (this computer has 16 GB of RAM)"

# ---- a terminal is asked, with the RAM based default as the answer of a bare return
run_ask() { # INPUT ARGS...: benchbar ARGS with INPUT typed at its prompts, in a pty
  local answer="$1"; shift
  set +e
  OUT="$(python3 -c '
import os, pty, subprocess, sys
master, slave = pty.openpty()
os.write(master, sys.argv[1].encode())
p = subprocess.run(sys.argv[2:], stdin=slave, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
sys.stdout.buffer.write(p.stdout)
sys.exit(p.returncode)' "$answer" "$FM" "$@" 2>&1)"
  CODE=$?
  set -e
}
# a dry run shows the default and asks nothing; the real question is asked by a run that changes things
export MOCK_HW_MEMSIZE="$GB8"
run_ask $'\n' install --dry-run --bench-dir "$BENCH" --site macdev
assert_not_contains "$OUT" "Start this bench when you log in?" "(a dry run asks nothing)"
assert_contains "$OUT" "Start at login"

# ---- a real install: the choice is stored, the agent follows it, the summary says what starts at login
add_proc 900 "mariadbd --datadir=/x"
touch "$MOCK_STATE/wkhtml_installed"; rm -f "$MOCK_STATE/wkhtml_missing"
mkdir -p "$MOCK_STATE/keychain"
printf 'rootpw' >"$MOCK_STATE/mariadb_root_pw"; printf 'rootpw' >"$MOCK_STATE/keychain/benchbar-mariadb--root"
printf '# fresh\n' >"$HOME/.zshrc"
export MOCK_HW_MEMSIZE="$GB8"
run_fm install --yes --bench-dir "$BENCH" --site macdev
assert_eq "0" "$CODE" "$OUT"
inst="$OUT"
run_fm autostart --bench-dir "$BENCH"
assert_contains "$OUT" "autostart is off" "(8 GB: the choice is stored)"
assert_contains "$(cat "$HOME/Library/LaunchAgents/com.benchbar.frappe-bench.plist")" "<key>RunAtLoad</key><false/>"
assert_contains "$inst" "Starts at login"
assert_contains "$inst" "the bench   no"
assert_contains "$inst" "MariaDB     yes"
assert_contains "$inst" "1 to 1.5 GB"
assert_contains "$inst" "benchbar autostart on"
assert_contains "$inst" "brew services stop"
assert_contains "$inst" "Start at login: off (this computer has 8 GB of RAM)"
# a second install keeps the choice and writes nothing
snap_before="$(snapshot "$HOME" "$BENCH")"
sleep 1
run_fm install --yes --bench-dir "$BENCH" --site macdev
assert_eq "0" "$CODE" "$OUT"
assert_eq "$snap_before" "$(snapshot "$HOME" "$BENCH")" "(a second install changes nothing)"
# and --autostart on on a rerun changes it, nothing else
run_fm install --yes --autostart on --bench-dir "$BENCH" --site macdev
assert_eq "0" "$CODE" "$OUT"
assert_contains "$(cat "$HOME/Library/LaunchAgents/com.benchbar.frappe-bench.plist")" "<key>RunAtLoad</key><true/>"
assert_contains "$OUT" "the bench   yes"

# ---- 16 GB: on, as before
rm -rf "$BENCH" "$HOME/Library/LaunchAgents/com.benchbar.frappe-bench.plist"
: >"$FL_STATE_FILE"
export MOCK_HW_MEMSIZE="$GB16"
run_fm install --yes --bench-dir "$BENCH" --site macdev
assert_eq "0" "$CODE" "$OUT"
assert_contains "$(cat "$HOME/Library/LaunchAgents/com.benchbar.frappe-bench.plist")" "<key>RunAtLoad</key><true/>"
assert_contains "$OUT" "Starts at login"
assert_contains "$OUT" "the bench   yes"
assert_contains "$OUT" "benchbar autostart off"

# ---- doctor: low_ram_autostart
# the bench is up from here (autostart on), under 4241; MariaDB's agent file is Homebrew's
rm -f "$MOCK_PROCS"
dc() { # the low_ram_autostart row of doctor --json as "level | action | fix_command"
  { "$FM" doctor --json --bench-dir "$BENCH" 2>/dev/null || true; } |
    jget - '" | ".join("%s | %s | %s" % (c["level"], c["action"], c["fix_command"]) for c in d["checks"] if c["id"] == "low_ram_autostart")'
}
dmsg() {
  { "$FM" doctor --json --bench-dir "$BENCH" 2>/dev/null || true; } |
    jget - '[c["message"] for c in d["checks"] if c["id"] == "low_ram_autostart"][0]'
}
export MOCK_HW_MEMSIZE="$GB16"
assert_eq "ok | None | None" "$(dc)" "(16 GB: never a warning)"
export MOCK_HW_MEMSIZE="$GB8"
# processes: the runner 4241 with honcho 4242 and a worker 4243 below it (300 MB, 400 MB), MariaDB 500 MB
printf '{"state":"running","pid":4241}\n' >"$BENCH/logs/.benchbar/state.json"
add_proc 4241 "/bin/bash $BENCH/benchbar-run.sh" "$BENCH"
cat >"$MOCK_STATE/pscomm" <<EOF
1 0 4000 /sbin/launchd
4241 1 10240 /bin/bash
4242 4241 307200 /opt/homebrew/bin/python3.11
4243 4242 409600 /opt/homebrew/bin/python3.11
900 1 512000 /opt/homebrew/opt/mariadb@10.11/bin/mariadbd
901 1 51200 /opt/homebrew/opt/redis/bin/redis-server
EOF
assert_eq "warn | autostart_off | ${ROOT}/benchbar autostart off --bench-dir ${BENCH}" "$(dc)" "(8 GB, the bench starts at login)"
msg="$(dmsg)"
assert_contains "$msg" "8 GB of RAM"
assert_contains "$msg" "the bench starts at login"
assert_contains "$msg" "they use about 1 GB now"
# the message holds still while the figures move a little: an acknowledgement does not lapse at once
printf '1 0 4000 /sbin/launchd\n4241 1 10240 /bin/bash\n4242 4241 317200 /opt/homebrew/bin/python3.11\n4243 4242 419600 /opt/homebrew/bin/python3.11\n900 1 502000 /opt/homebrew/opt/mariadb@10.11/bin/mariadbd\n901 1 51200 /opt/homebrew/opt/redis/bin/redis-server\n' >"$MOCK_STATE/pscomm"
assert_eq "$msg" "$(dmsg)"
run_fm doctor --bench-dir "$BENCH"
assert_not_contains "$OUT" "[FAIL] Low RAM" "(a warning, never a failure)"
assert_contains "$OUT" "[WARN] Low RAM at login"
assert_contains "$OUT" "fix: ${ROOT}/benchbar autostart off"
# --quick keeps it, it is cheap
run_fm doctor --quick --bench-dir "$BENCH"
assert_contains "$OUT" "[WARN] Low RAM at login"
run_fm doctor --quick --json --bench-dir "$BENCH"
assert_not_contains "$(printf '%s' "$OUT" | jget - 'd["skipped_checks"]')" "low_ram_autostart"
# acknowledged: the row stays, flagged, and --fix-hints leaves it out
run_fm doctor --ack low_ram_autostart --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
assert_eq "True" "$({ "$FM" doctor --json --bench-dir "$BENCH" 2>/dev/null || true; } | jget - '[c["acked"] for c in d["checks"] if c["id"] == "low_ram_autostart"][0]')"
assert_not_contains "$("$FM" doctor --fix-hints --bench-dir "$BENCH" 2>/dev/null)" "autostart off"
run_fm doctor --unack low_ram_autostart --bench-dir "$BENCH"
# the action: repair under --yes does not turn autostart off on its own (it is a question)
run_fm repair --yes --bench-dir "$BENCH"
run_fm autostart --bench-dir "$BENCH"
assert_contains "$OUT" "autostart is on" "(repair --yes leaves autostart alone)"
# the fix: autostart off, and the warning is gone
run_fm autostart off --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
assert_eq "ok | None | None" "$(dc)" "(autostart off, MariaDB not at login)"
# MariaDB started at login by Homebrew alone: a warning with brew's own fix, no action
mkdir -p "$HOME/Library/LaunchAgents"
: >"$HOME/Library/LaunchAgents/homebrew.mxcl.mariadb@10.11.plist"
row="$(dc)"
assert_contains "$row" "warn | None | brew services stop mariadb@10.11"
assert_contains "$(dmsg)" "MariaDB"
assert_not_contains "$(dmsg)" "the bench starts"
rm -f "$HOME/Library/LaunchAgents/homebrew.mxcl.mariadb@10.11.plist"
# 16 GB with autostart on: ok
run_fm autostart on --bench-dir "$BENCH"
export MOCK_HW_MEMSIZE="$GB16"
assert_eq "ok | None | None" "$(dc)"

# ---- status --json: the memory the processes use now
export MOCK_HW_MEMSIZE="$GB8"
mem() { "$FM" status --json --bench-dir "$BENCH" 2>/dev/null | jget - "$1"; }
set_agent "$(printf '%s' "$("$FM" status --json --bench-dir "$BENCH" 2>/dev/null | jget - 'd["label"]')")" running 4241 0
assert_eq "True" "$(mem 'd["memory"]["bench_bytes"] == (10240 + 317200 + 419600) * 1024 and d["memory"]["mariadb_bytes"] == 502000 * 1024 and d["memory"]["redis_bytes"] == 51200 * 1024')"
assert_eq "$(( (10240 + 317200 + 419600 + 502000 + 51200) * 1024 ))" "$(mem 'd["memory"]["total_bytes"]')"
# a bench that does not run: no bench processes, the services still count
rm -f "$BENCH/logs/.benchbar/state.json"; : >"$MOCK_PROCS"
set_agent "$(printf '%s' "$("$FM" status --json --bench-dir "$BENCH" 2>/dev/null | jget - 'd["label"]')")" "not running" "" 0
assert_eq "0 True" "$(mem 'str(d["memory"]["bench_bytes"]) + " " + str(d["memory"]["mariadb_bytes"] > 0)')"
# ps says nothing (no table): null, not zeros
rm -f "$MOCK_STATE/pscomm"
assert_eq "None" "$(mem 'd["memory"]')"

# ---- a person at a terminal is asked; a bare return answers the default of the RAM
ASKB="$HOME/ask-bench"
ASKPLIST="$HOME/Library/LaunchAgents/com.benchbar.ask-bench.plist"
MORE=$'y\ny\ny\ny\ny\ny\ny\ny\n'
unset MARIADB_ROOT_PASSWORD
add_proc 900 "mariadbd --datadir=/x"
export MOCK_HW_MEMSIZE="$GB8"
run_ask $'\n'"$MORE" install --site askdev --bench-dir "$ASKB"
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "Start this bench when you log in?"
assert_contains "$OUT" "This Mac has 8 GB of RAM"
assert_contains "$(cat "$ASKPLIST")" "<key>RunAtLoad</key><false/>" "(a bare return on 8 GB: off)"
assert_contains "$OUT" "Start at login: off (your answer)"
rm -rf "$ASKB" "$ASKPLIST"
run_ask $'y\n'"$MORE" install --site askdev --bench-dir "$ASKB"
assert_eq "0" "$CODE" "$OUT"
assert_contains "$(cat "$ASKPLIST")" "<key>RunAtLoad</key><true/>" "(y on 8 GB: on)"
rm -rf "$ASKB" "$ASKPLIST"
export MOCK_HW_MEMSIZE="$GB16"
run_ask $'n\n'"$MORE" install --site askdev --bench-dir "$ASKB"
assert_eq "0" "$CODE" "$OUT"
assert_not_contains "$OUT" "This Mac has"
assert_contains "$(cat "$ASKPLIST")" "<key>RunAtLoad</key><false/>" "(n on 16 GB: off)"

printf 'ok\n'
