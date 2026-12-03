#!/usr/bin/env bash
#
# approvals.sh: the person's answer to an approval request of benchbar mcp (mcp.py, approve_outside).
#
#   benchbar approvals [--json]       the requests that wait (a read; never refused)
#   benchbar approve CODE [--json]    show the tool, the arguments and the plan, ask y/N, approve
#   benchbar reject CODE [--json]     refuse it
#
# A client that cannot ask the person (no MCP elicitation, or a client that cancels the question at once)
# does not get a yes for free: the server writes a request into <state>/mcp-approvals/ and the apply
# runs only after a person approves that request here, in the BenchBar app or in the tray. approve and
# reject are a person's decision, as lan-guard is: refused under BENCHBAR_NONINTERACTIVE (so --for-agent
# and mcp) and without a terminal, unless the app or the tray made the run (BENCHBAR_APPROVER, checked
# by fl_person_env_ok as for lan-guard). --yes never skips the question of approve.
#
# The limit is the one of lan-guard: an agent that owns a shell and a pseudo terminal can type the same
# command, because it is the same user. The refusal stops an honest agent and an agent run without a
# terminal; AGENTS.md says that approvals are the person's. The code only matches a request in the app
# with the one the agent names in the chat; it is not a secret.
#
# The records are JSON, written and read by mcp.py (one place for both sides): this file asks it.

# fl_approvals_run ARGS...: python3 mcp.py --approvals ARGS... on the state folder of this run
fl_approvals_run() {
  local py
  fl_mcp_python_v py || fl_die "python3 3.9 or newer is needed for benchbar approvals; found: ${FL_MCP_PY_FOUND:-no python3}." \
    "$(fl_is_linux && printf 'Install it: sudo apt-get install python3' || printf 'Install the Xcode Command Line Tools: xcode-select --install')"
  FL_STATE_DIR="$FL_STATE_DIR" BENCHBAR_VERSION="${FL_VERSION:-0}" "$py" -I "${SCRIPT_DIR}/lib/frappe-local/mcp.py" --approvals "$@"
}

fl_cmd_approvals() {
  local out
  [[ "$#" -eq 0 ]] || fl_die "benchbar approvals takes no argument: $1" "Use: benchbar approvals [--json]"
  if [[ "${OPT_JSON:-0}" == "1" ]]; then
    out="$(fl_approvals_run list)" || fl_die "Could not read the approval requests."
    printf '%s\n' "$out"
    return 0
  fi
  fl_approvals_run list --human || fl_die "Could not read the approval requests."
}

# fl_approval_by_v VAR: who answers: app or tray when that one made the run (the proof is fl_person_env_ok's),
# terminal otherwise. The refusal when nobody counts is here too.
fl_approval_by_v() {
  local __var="$1" verb="$2" want=app
  [[ "${BENCHBAR_APPROVER:-}" != "tray" ]] || want=tray
  if fl_noninteractive; then
    fl_die "benchbar ${verb} answers for the person, so nothing run without a terminal can do it." \
      "The person runs it in a terminal: benchbar ${verb} CODE (benchbar approvals lists the requests)."
  fi
  if fl_person_env_ok BENCHBAR_APPROVER "$want"; then
    printf -v "$__var" '%s' "$want"
    return 0
  fi
  [[ -t 0 ]] || fl_die "benchbar ${verb} needs a person at a terminal, and this run has none.${FL_PERSON_WHY:+ $FL_PERSON_WHY}" \
    "The person runs it in a terminal: benchbar ${verb} CODE"
  printf -v "$__var" '%s' terminal
}

# fl_approval_decide VERB STATE ARGS...: approve and reject
fl_approval_decide() {
  local verb="$1" state="$2" code="" by="" shown out rc answer
  shift 2
  while [[ "$#" -gt 0 ]]; do
    case "$1" in
      -*) fl_die "Unknown argument for ${verb}: $1" "Use: benchbar ${verb} CODE [--json]" ;;
      *) [[ -z "$code" ]] || fl_die "${verb} takes one code." "Use: benchbar ${verb} CODE [--json]"; code="$1"; shift ;;
    esac
  done
  [[ -n "$code" ]] || fl_die "${verb} needs the code of a request." "benchbar approvals lists the requests that wait; use: benchbar ${verb} CODE"
  fl_approval_by_v by "$verb"
  rc=0
  shown="$(fl_approvals_run show "$code" 2>&1)" || rc=$?
  if [[ "$rc" != 0 ]]; then fl_die "${shown:-Could not read the approval request.}"; fi
  # what the person decides on goes to stderr: stdout is the JSON of a --json run
  printf '\n%s\n\n' "$shown" >&2
  if [[ "$state" == approved && "$by" == terminal ]]; then
    # --yes never skips this question: a yes typed by an agent's command line is no answer of the person
    read -r -p "  Approve it and let the agent apply this plan? [y/N] " answer || answer=""
    case "$answer" in
      y|Y|yes|YES) ;;
      *) fl_die "Not approved. The request stays open until it runs out." "Refuse it with: benchbar reject CODE" ;;
    esac
  fi
  rc=0
  out="$(fl_approvals_run decide "$code" "$state" "$by" 2>&1)" || rc=$?
  if [[ "$rc" != 0 ]]; then fl_die "${out:-Could not record the answer.}"; fi
  fl_changed approval "$(printf '%s' "$code" | tr '[:lower:]' '[:upper:]')" "$state"
  if [[ "$state" == approved ]]; then
    fl_ok "approved: the agent's next call of the tool applies the plan, once"
  else
    fl_ok "rejected: the agent is told that nothing was changed"
  fi
  if [[ "${OPT_JSON:-0}" == "1" || "${FL_JSONL:-0}" == "1" ]]; then fl_doc_emit 0 "$out"; fi
}

fl_cmd_approve() { fl_approval_decide approve approved "$@"; }
fl_cmd_reject() { fl_approval_decide reject rejected "$@"; }
