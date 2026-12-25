#!/usr/bin/env bash
# A person at a terminal sees the question they are asked. From 0.9.0 to 0.9.1-rc.1 "repair" and
# "adopt" asked "Apply N change(s)? [y/N]" on a stderr that the doctor run before it had sent to
# /dev/null, so the terminal showed nothing and the next key was a No. Here stdin, stdout and stderr
# are all a pty: run_fm_tty gives a terminal on stdin only, and could not see it.
# Also what the same person met next: a repair that restarted the bench checks it once it answers, a
# cancelled adopt is no "Command failed", and a beat during a long doctor run is not in the future.
# shellcheck disable=SC2016  # the single quoted programs expand in the shells they are for
# shellcheck source=tests/lib/harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"

# ask ANSWER ARGS...: runs benchbar on a full terminal, sends ANSWER once the output has rested for a
# second after the plan's last line, and prints everything the terminal showed
cat >"$TMP_DIR/ask.py" <<'PY'
import os, pty, select, sys, time
answer, cmd = sys.argv[1].encode() + b"\n", sys.argv[2:]
pid, fd = pty.fork()
if pid == 0:
    os.environ["TERM"] = "dumb"
    os.execvp(cmd[0], cmd)
out, sent, last, start = b"", False, time.time(), time.time()
while time.time() - start < 240:
    if select.select([fd], [], [], 0.2)[0]:
        try:
            data = os.read(fd, 65536)
        except OSError:
            break
        if not data:
            break
        out, last = out + data, time.time()
    elif not sent and b"to update" in out and time.time() - last > 1:
        os.write(fd, answer)
        sent = True
sys.stdout.write(out.decode("utf-8", "replace").replace("\r\n", "\n"))
code = os.waitpid(pid, 0)[1]
sys.exit(code >> 8 if os.WIFEXITED(code) else 1)
PY
ask() {
  local answer="$1"
  shift
  set +e
  OUT="$(python3 -I "$TMP_DIR/ask.py" "$answer" "$BASH" "$FM" "$@")"
  CODE="$?"
  set -e
}

BENCH="$HOME/frappe-bench"
make_fake_bench "$BENCH"
mkdir -p "$HOME/Library/LaunchAgents"
printf '127.0.0.1 macdev\n' >>"$FL_HOSTS_FILE"
run_fm service --yes --bench-dir "$BENCH"
assert_eq "0" "$CODE" "$OUT"
RUNNER="$BENCH/benchbar-run.sh"
cp "$RUNNER" "$TMP_DIR/runner.good"
outdate() { sed 's/benchbar-template: bench-run.sh v[0-9]* [0-9a-f]*/benchbar-template: bench-run.sh v0 000000000000/' "$TMP_DIR/runner.good" >"$RUNNER"; }

# ---- repair: the question is on the terminal, n changes nothing, y applies
outdate
ask n repair --bench-dir "$BENCH"
assert_contains "$OUT" "Apply 1 change(s)? [y/N]"
assert_contains "$OUT" "Cancelled. Nothing was changed."
assert_not_contains "$OUT" "Command failed"
assert_eq "1" "$CODE" "(a cancelled repair)"
cmp -s "$RUNNER" "$TMP_DIR/runner.good" && fail "a No must not write the runner"
ask y repair --bench-dir "$BENCH"
assert_contains "$OUT" "Apply 1 change(s)? [y/N] y"
assert_eq "0" "$CODE" "$OUT"
cmp -s "$RUNNER" "$TMP_DIR/runner.good" || fail "a Yes writes the runner"

# ---- adopt: the same question; a No is the person's, not a command that failed
outdate
ask n adopt "$BENCH"
assert_contains "$OUT" "Apply 1 change(s)? [y/N]"
assert_contains "$OUT" "Cancelled. Nothing was changed."
assert_not_contains "$OUT" "Command failed"
assert_eq "1" "$CODE" "(a cancelled adopt)"
cp "$TMP_DIR/runner.good" "$RUNNER"

# ---- no "exec" that only redirects carries a "2>" of its own outside braces: it would be for good
if grep -nE '(^|[;&|(!]|then|do|else|if)[[:space:]]*exec [0-9]+[<>][^};|&]*2>[^&]' "$ROOT/benchbar" "$ROOT"/lib/frappe-local/*.sh "$ROOT"/0*.sh "$ROOT/install.sh" |
  grep -vE '^[^:]*:[0-9]+:[[:space:]]*(#|\()' ; then
  fail "exec with only redirections and 2>/dev/null silences the whole run; write { exec ...; } 2>/dev/null"
fi

# ---- gum that cannot ask is not a No: the plain question follows; its own No and Ctrl+C are
mkdir -p "$TMP_DIR/gumbin"
printf '#!/bin/bash\nexit "${GUM_CODE:-0}"\n' >"$TMP_DIR/gumbin/gum"; chmod +x "$TMP_DIR/gumbin/gum"
confirm() { # GUM_CODE ANSWER
  GUM_CODE="$1" PATH="$TMP_DIR/gumbin:$PATH" python3 -I "$TMP_DIR/ask.py" "$2" "$BASH" -c \
    '. "$1/lib/frappe-local/ui.sh"; FL_TTY=1; FL_ASSUME_YES=0; printf "to update\n"; if fl_confirm "Go on?"; then printf "said yes\n"; else printf "said no\n"; fi; read -r -t 5 _ || true' _ "$ROOT" || true
}
assert_contains "$(confirm 0 '')" "said yes"
assert_contains "$(confirm 1 '')" "said no"
assert_contains "$(confirm 130 '')" "said no"
out="$(confirm 2 y)"
assert_contains "$out" "Go on? [y/N]"
assert_contains "$out" "said yes" "(gum failed, the person answered the plain question)"

# ---- the heartbeat: doctor's "now" is from its start, and a beat after that is a healthy one
hb="$TMP_DIR/hb/logs/.benchbar/heartbeat"
mkdir -p "${hb%/*}"; touch "$hb"
beat() { # SECONDS doctor started before the beat
  FL_TESTING="" bash -c '. "$1/lib/frappe-local/ui.sh"; . "$1/lib/frappe-local/checks.sh"
    fl_render_ensure() { :; }; fl_fix_cmd() { :; }; fl_runner_path() { :; }; fl_template_status() { printf current; }
    fl_state_json_read() { SJ_STATE=running; SJ_PID=1; }; fl_pid_alive() { return 0; }
    fl_file_mtime() { if stat --version >/dev/null 2>&1; then stat -c %Y "$1"; else stat -f %m "$1"; fi; }
    fl_now() { printf %s "$(( $(date +%s) - BEFORE ))"; }; chk__set() { printf "%s: %s\n" "$1" "$2"; }
    FL_HEARTBEAT_FUTURE_SECS=10; FL_HEARTBEAT_STALE_SECS=120; FL_BENCH_DIR="$2"; chk_runner_heartbeat' _ "$ROOT" "$TMP_DIR/hb"
}
export BEFORE=30
assert_contains "$(beat)" "ok: runner heartbeat" "(a run that began 30 s before the beat)"

printf 'test-terminal-question: ok\n'
