#!/usr/bin/env bash
# Approvals outside the client (layer 3 of benchbar mcp): a client that cannot ask the person, or that cancels the
# question at once, does not get a yes for free. The server records a request in <state>/mcp-approvals/, tells the
# agent the code, and the apply runs only after a person approves it with `benchbar approve CODE` (or the app).
#   - the layers: elicitation first (a decline or a slow cancel refuses), then the request outside the client
#     (no elicitation, or a cancel faster than BENCHBAR_MCP_ELICIT_FAST, or an error)
#   - BENCHBAR_MCP_APPROVAL=client keeps the 0.9.0 behaviour (no request, the client's own approval is the gate)
#   - the pending result, the recall of the same request, the code, the files' modes, one use, reject, expiry,
#     other arguments or another token = another request, a cancelled call leaves the request pending
#   - benchbar approvals (read only), approve and reject (a person's decision: a terminal, or the app's own run;
#     refused under --for-agent and BENCHBAR_NONINTERACTIVE; --yes never skips the question)
# The harness exports BENCHBAR_MCP_APPROVAL=client for every other MCP test; this one asks for layered itself.
# shellcheck source=tests/lib/harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib/harness.sh"

export FM
export BENCHBAR_MCP_APPLY_DELAY=0

# a fake CLI for the applies: it logs its words and answers a plan with a token
FAKE="$TMP_DIR/fake-benchbar"; FAKE_LOG="$TMP_DIR/fake-calls.log"
TOK64="$(printf 'a%.0s' $(seq 64))"
cat >"$FAKE" <<SH
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$FAKE_LOG"
case "\$*" in
  "list --json") printf '{"benches":[]}\n'; exit 0 ;;
esac
printf '{"state":"running","event":"plan","token":"$TOK64","apps":[],"sites":[],"benches":[]}\n'
SH
chmod +x "$FAKE"
: >"$FAKE_LOG"

cat >"$TMP_DIR/approvals.py" <<'PY'
import json, os, pty, re, signal, subprocess, sys, threading, time

signal.alarm(240)
FM, FAKE, LOG, TOK, ROOT = os.environ["FM"], sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
BASE = sys.argv[5]
URL = "https://example.com/x.git"
ARGS = {"url_or_name": URL, "token": TOK}
CODE_RE = re.compile(r"^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{6}$")


class Client:
    def __init__(self, state, env=None, caps=None):
        self.state = state
        e = dict(os.environ, BENCHBAR_MCP_CLI=FAKE, FL_STATE_DIR=state, BENCHBAR_MCP_APPROVAL="layered", BENCHBAR_MCP_APPROVAL_WAIT="2")
        e.update(env or {})
        self.p = subprocess.Popen([FM, "mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                  env=e, text=True, bufsize=1)
        self.n = 0
        self.requests = []
        self.notes = []
        self.send({"jsonrpc": "2.0", "id": 0, "method": "initialize", "params": {
            "protocolVersion": "2025-06-18", "capabilities": caps or {}, "clientInfo": {"name": "walker", "version": "9"}}})
        self.read(0, None)
        self.send({"jsonrpc": "2.0", "method": "notifications/initialized"})

    def send(self, m):
        self.p.stdin.write(json.dumps(m) + "\n")
        self.p.stdin.flush()

    def read(self, want, handler):
        while True:
            line = self.p.stdout.readline()
            if not line:
                raise SystemExit("server closed before the reply to %s" % want)
            m = json.loads(line)
            if "method" in m and m.get("id") is not None:
                self.requests.append(m)
                self.send({"jsonrpc": "2.0", "id": m["id"], "result": handler(m) if handler else {"action": "cancel"}})
            elif m.get("method") == "notifications/progress":
                self.notes.append(m)
            elif m.get("id") == want and "method" not in m:
                return m

    def call(self, name, args, handler=None, progress=None):
        self.n += 1
        params = {"name": name, "arguments": args}
        if progress:
            params["_meta"] = {"progressToken": progress}
        self.send({"jsonrpc": "2.0", "id": self.n, "method": "tools/call", "params": params})
        return self.read(self.n, handler)

    def plan(self, url=URL):
        self.call("benchbar_app_add_plan", {"url_or_name": url})

    def close(self):
        self.p.stdin.close()
        self.p.wait(timeout=60)


def text(r):
    return r["result"]["content"][0]["text"]


def applied():
    return sum(1 for l in open(LOG) if l.startswith("app add") and "--apply" in l)


def records(state):
    folder = os.path.join(state, "mcp-approvals")
    out = []
    if os.path.isdir(folder):
        for n in sorted(os.listdir(folder)):
            if n.endswith(".json"):
                out.append(json.load(open(os.path.join(folder, n))))
    return out


def cli(state, args, env=None, tty=None):
    """benchbar ARGS...: tty is the line a person types on a terminal (a pty); None: no terminal on stdin."""
    e = dict(os.environ, FL_STATE_DIR=state, **(env or {}))
    if tty is None:
        p = subprocess.run([FM] + args, stdin=subprocess.DEVNULL, capture_output=True, text=True, env=e, timeout=90)
        return p.returncode, p.stdout, p.stderr
    master, slave = pty.openpty()
    p = subprocess.Popen([FM] + args, stdin=slave, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=e, text=True)
    os.close(slave)
    os.write(master, tty.encode())
    out, err = p.communicate(timeout=90)
    os.close(master)
    return p.returncode, out, err


APP = {"BENCHBAR_APPROVER": "app"}   # the harness gives every test the app's process tree (BENCHBAR_APP_PID 4200)


def pending(r):
    """The approval of a pending result, after checking its shape."""
    res = r["result"]
    assert res["isError"] is True, r
    sc = res["structuredContent"]
    assert sc["exit"] == 1, sc
    ap = sc["approval"]
    assert ap["state"] == "pending" and CODE_RE.match(ap["code"]) and re.match(r"^[0-9a-f]{16}$", ap["id"]), ap
    assert re.match(r"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$", ap["expires"]), ap
    t = text(r)
    assert "has not answered yet" in t and ap["code"] in t and "benchbar approve %s" % ap["code"] in t, t
    assert "BenchBar app (Mac)" in t and "tray (Windows)" in t and "call benchbar_app_add again" in t, t
    return ap


# ---- A: a client that cannot ask: a request outside the client, a pending result, the recall, one use
S = os.path.join(BASE, "a")
c = Client(S)
c.plan()
r = c.call("benchbar_app_add", ARGS)
ap = pending(r)
assert applied() == 0 and c.requests == []
recs = records(S)
assert len(recs) == 1, recs
rec = recs[0]
assert rec["id"] == ap["id"] and rec["code"] == ap["code"] and rec["state"] == "pending", rec
assert rec["tool"] == "benchbar_app_add" and rec["plan_tool"] == "benchbar_app_add_plan", rec
assert rec["arguments"]["token"] == "***" and rec["arguments"]["url_or_name"] == URL, rec   # redacted as in the elicitation
assert TOK not in json.dumps(rec) and rec["client"] and rec["plan"], rec
assert rec["decided_at"] is None and rec["decided_by"] is None and rec["expires"] - rec["created"] == 600, rec
folder = os.path.join(S, "mcp-approvals")
assert oct(os.stat(folder).st_mode & 0o777) == "0o700", oct(os.stat(folder).st_mode)
assert oct(os.stat(os.path.join(folder, rec["id"] + ".json")).st_mode & 0o777) == "0o600"
# the request is listed, read only, in both forms, with the plan
code, out, err = cli(S, ["approvals", "--json"])
doc = json.loads(out)
assert code == 0 and doc["schema_version"] == 1 and len(doc["approvals"]) == 1, (code, out, err)
a0 = doc["approvals"][0]
assert a0["code"] == ap["code"] and a0["tool"] == "benchbar_app_add" and a0["state"] == "pending" and a0["plan"] and a0["expires_in"] > 500, a0
assert "key" not in a0, a0
code, out, err = cli(S, ["approvals"])
assert code == 0 and ap["code"] in out and "benchbar_app_add" in out, out
code, out, err = cli(S, ["approvals", "--for-agent"])      # a read is never refused, also to an agent
assert code == 0 and ap["code"] in out and '"exit":0' in out, (code, out)
# the same arguments, the same request: nothing is asked twice
r = c.call("benchbar_app_add", ARGS)
assert pending(r) == ap and len(records(S)) == 1
# other arguments, or another token, are another request
c.plan("https://example.com/y.git")
r = c.call("benchbar_app_add", dict(ARGS, url_or_name="https://example.com/y.git"))
other = pending(r)
assert other["code"] != ap["code"] and other["id"] != ap["id"] and len(records(S)) == 2
c.call("benchbar_app_add_plan", {"url_or_name": URL})
tok2 = "b" * 64
r = c.call("benchbar_app_add", dict(ARGS, token=tok2))
assert r["result"]["isError"] and "token" in text(r) and len(records(S)) == 2, r      # not a token this server returned: no request at all
# approving needs a person: not an agent's run, not a run without a terminal, not --yes alone
for argv, env, tty, why in (
    (["approve", ap["code"], "--for-agent"], {}, "y\n", "--for-agent"),
    (["approve", ap["code"]], {"BENCHBAR_NONINTERACTIVE": "1"}, "y\n", "BENCHBAR_NONINTERACTIVE"),
    (["approve", ap["code"], "--yes"], {}, None, "no terminal"),
    (["approve", ap["code"], "--yes"], {"BENCHBAR_APPROVER": "app", "BENCHBAR_APP_PID": "999"}, None, "an app that is not there"),
    (["reject", ap["code"]], {}, None, "reject without a terminal"),
    (["reject", ap["code"], "--for-agent"], {}, "y\n", "reject --for-agent"),
):
    code, out, err = cli(S, argv, env, tty)
    assert code != 0, (why, out, err)
    assert all(x["state"] == "pending" for x in records(S)), (why, records(S))
code, out, err = cli(S, ["approve", ap["code"]], {}, None)
assert code != 0 and "needs a person at a terminal" in out + err, (out, err)
# --yes never skips the question: on a terminal, "n" is an answer
code, out, err = cli(S, ["approve", ap["code"], "--yes"], {}, "n\n")
assert code == 1 and "Not approved" in out + err, (code, out, err)
assert all(x["state"] == "pending" for x in records(S))
# a code that is no request
code, out, err = cli(S, ["approve", "ZZZZZZ"], {}, "y\n")
assert code == 1 and "No approval request has the code ZZZZZZ" in out + err, (code, out, err)
# the person approves on a terminal: they see the tool, the arguments and the plan first
code, out, err = cli(S, ["approve", ap["code"].lower()], {}, "y\n")
assert code == 0, (code, out, err)
shown = out + err
assert "benchbar_app_add" in shown and URL in shown and "benchbar_app_add_plan" in shown, shown
done = next(r for r in records(S) if r["id"] == ap["id"])
assert done["state"] == "approved" and done["decided_by"] == "terminal" and done["decided_at"], done
code, out, err = cli(S, ["approvals", "--json"])
assert [a["code"] for a in json.loads(out)["approvals"]] == [other["code"]], out      # an answered request is not waiting
# the agent calls again: the same request is found, approved, and the apply runs once
r = c.call("benchbar_app_add", ARGS)
assert not r["result"]["isError"] and applied() == 1, r
assert next(x for x in records(S) if x["id"] == ap["id"])["state"] == "used"
# used once: the next apply with the same words is a new request, not a second run
r = c.call("benchbar_app_add", ARGS)
again = pending(r)
assert again["id"] != ap["id"] and again["code"] != ap["code"] and applied() == 1
# an approved request cannot be approved or rejected again
code, out, err = cli(S, ["reject", ap["code"]], APP)
assert code == 1 and "answered already" in out + err, (code, out, err)
c.close()

# ---- B: the person answers while the call waits: the same call goes on and applies (and says that it waits)
S = os.path.join(BASE, "b")
c = Client(S, {"BENCHBAR_MCP_APPROVAL_WAIT": "30"})
c.plan()
before = applied()
result = {}


def person():
    for _ in range(100):
        recs = records(S)
        if recs:
            result["cli"] = cli(S, ["approve", recs[0]["code"], "--json"], APP)
            return
        time.sleep(0.1)


t = threading.Thread(target=person)
t.start()
started = time.time()
r = c.call("benchbar_app_add", ARGS, progress="tok-1")
t.join()
assert result["cli"][0] == 0, result
doc = json.loads(result["cli"][1].strip().splitlines()[-1])
assert doc["event"] == "done" and doc["approval"]["state"] == "approved" and doc["approval"]["decided_by"] == "app", doc
assert "plan" not in doc["approval"] and "key" not in doc["approval"], doc
assert not r["result"]["isError"] and applied() - before == 1 and time.time() - started < 25, r
assert records(S)[0]["state"] == "used" and records(S)[0]["decided_by"] == "app"
assert c.notes and c.notes[0]["params"]["progressToken"] == "tok-1" and "code %s" % records(S)[0]["code"] in c.notes[0]["params"]["message"], c.notes
assert "Waiting for approval in BenchBar" in c.notes[0]["params"]["message"], c.notes
c.close()

# ---- C: a client that declares elicitation and cancels at once could not show it: layer 3 (and it was asked once)
S = os.path.join(BASE, "c")
c = Client(S, caps={"elicitation": {}})
c.plan()
r = c.call("benchbar_app_add", ARGS)          # the default handler cancels
ap = pending(r)
assert len(c.requests) == 1 and c.requests[0]["method"] == "elicitation/create" and applied() == 2, (c.requests, applied())
r = c.call("benchbar_app_add", ARGS)          # the same request is found, and the client is asked again (a new call), not a new record
assert pending(r) == ap and len(records(S)) == 1 and len(c.requests) == 2
# a client that answers yes through elicitation never reaches layer 3
S2 = os.path.join(BASE, "c2")
c2 = Client(S2, caps={"elicitation": {}})
c2.plan()
r = c2.call("benchbar_app_add", ARGS, lambda m: {"action": "accept", "content": {"approve": True}})
assert not r["result"]["isError"] and applied() == 3 and records(S2) == [], r
# a decline is the person's answer: a refusal, no request outside the client
r = c2.call("benchbar_app_add", ARGS, lambda m: {"action": "decline"})
assert r["result"]["isError"] and "The person declined benchbar_app_add" in text(r) and records(S2) == [] and applied() == 3, r
c2.close()
# a cancel that took its time can be the person: a refusal, no request
c3 = Client(os.path.join(BASE, "c3"), {"BENCHBAR_MCP_ELICIT_FAST": "0"}, {"elicitation": {}})
c3.plan()
r = c3.call("benchbar_app_add", ARGS, lambda m: {"action": "cancel"})
assert r["result"]["isError"] and "cancelled, by the person or by the client" in text(r) and records(os.path.join(BASE, "c3")) == [], r
c3.close()
# BENCHBAR_MCP_ELICIT=off: the client is not asked, and layer 3 is next
c4 = Client(os.path.join(BASE, "c4"), {"BENCHBAR_MCP_ELICIT": "off"}, {"elicitation": {}})
c4.plan()
r = c4.call("benchbar_app_add", ARGS)
pending(r)
assert c4.requests == [], c4.requests
c4.close()
# the person rejects it in BenchBar: the agent's next call is told so, and it stays so
code, out, err = cli(S, ["reject", ap["code"]], APP)
assert code == 0, (code, out, err)
assert records(S)[0]["state"] == "rejected" and records(S)[0]["decided_by"] == "app"
for _ in range(2):
    r = c.call("benchbar_app_add", ARGS, lambda m: {"action": "cancel"})
    assert r["result"]["isError"] and "The person rejected benchbar_app_add in BenchBar. Nothing was changed." in text(r), r
    assert "approval" not in r["result"]["structuredContent"] and applied() == 3, r
c.close()

# ---- D: BENCHBAR_MCP_APPROVAL=client keeps 0.9.0: no request, the client's own approval is the gate
S = os.path.join(BASE, "d")
c = Client(S, {"BENCHBAR_MCP_APPROVAL": "client"})
c.plan()
before = applied()
r = c.call("benchbar_app_add", ARGS)
assert not r["result"]["isError"] and applied() - before == 1 and records(S) == [], r
c.close()
c = Client(S, {"BENCHBAR_MCP_APPROVAL": "client"}, {"elicitation": {}})
c.plan()
r = c.call("benchbar_app_add", ARGS)          # a cancel at once: the refusal of 0.9.0, no request
t = text(r)
assert r["result"]["isError"] and "did not show the approval request" in t and "not the person's answer" in t, t
assert applied() - before == 1 and records(S) == [] and "approval" not in r["result"]["structuredContent"], r
c.close()

# ---- E: a request that ran out is refused, says so, and cannot be approved
S = os.path.join(BASE, "e")
c = Client(S, {"BENCHBAR_MCP_APPROVAL_TTL": "1", "BENCHBAR_MCP_APPROVAL_WAIT": "5"})
c.plan()
r = c.call("benchbar_app_add", ARGS)
t = text(r)
assert r["result"]["isError"] and "ran out before the person answered" in t and "benchbar_app_add_plan" in t, t
assert "approval" not in r["result"]["structuredContent"] and applied() == 4, r
rec = records(S)[0]
assert rec["state"] == "expired", rec
code, out, err = cli(S, ["approve", rec["code"]], APP)
assert code == 1 and "ran out" in out + err and records(S)[0]["state"] == "expired", (code, out, err)
code, out, err = cli(S, ["approvals", "--json"])
assert json.loads(out)["approvals"] == [], out
# the same call again finds the expired request: the agent makes the plan again
r = c.call("benchbar_app_add", ARGS)
assert "ran out" in text(r) and len(records(S)) == 1
c.close()

# ---- F: a call that is cancelled stops waiting; the request stays pending
S = os.path.join(BASE, "f")
c = Client(S, {"BENCHBAR_MCP_APPROVAL_WAIT": "60"})
c.plan()
c.n += 1
rid = c.n
c.send({"jsonrpc": "2.0", "id": rid, "method": "tools/call", "params": {"name": "benchbar_app_add", "arguments": ARGS}})
for _ in range(50):
    if records(S):
        break
    time.sleep(0.1)
assert records(S) and records(S)[0]["state"] == "pending"
started = time.time()
c.send({"jsonrpc": "2.0", "method": "notifications/cancelled", "params": {"requestId": rid}})
r = c.call("benchbar_status", {})       # the server answers the next call: the waiting one is gone
assert time.time() - started < 20 and records(S)[0]["state"] == "pending" and applied() == 4, r
c.close()

# ---- G: the plan must be one this server returned: no plan, no request
S = os.path.join(BASE, "g")
c = Client(S)
r = c.call("benchbar_app_add", ARGS)
assert r["result"]["isError"] and "benchbar_app_add_plan" in text(r) and records(S) == [], r
c.close()
print("ok")
PY
mkdir -p "$TMP_DIR/ap"
python3 "$TMP_DIR/approvals.py" "$FAKE" "$FAKE_LOG" "$TOK64" "$ROOT" "$TMP_DIR/ap" || fail "approvals outside the client (the layers, the request, the CLI)"

# ---- the commands are in the table: commands --json, help, and a refusal that names its way out
run_fm commands --json
assert_eq "0" "$CODE" "$OUT"
python3 -c '
import json, sys
names = dict((c["name"], c) for c in json.loads(sys.argv[1])["commands"])
assert names["approvals"]["mutating"] is False and names["approvals"]["json"] == "document", names["approvals"]
for k in ("approve", "reject"):
    assert names[k]["mutating"] is True and names[k]["json"] == "stream", names[k]
' "$OUT" || fail "commands --json lists approvals, approve and reject"
run_fm approve --help
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" "benchbar approve CODE"
assert_contains "$OUT" "An agent never runs it"
run_fm_split approve ABC234 --for-agent
assert_eq "1" "$CODE" "$OUT"
assert_contains "$OUT" '"event":"done"'
assert_contains "$OUT" "a person at a terminal"
run_fm_split approvals --for-agent
assert_eq "0" "$CODE" "$OUT"
assert_contains "$OUT" '"approvals"'

echo "test-mcp-approvals: ok"
