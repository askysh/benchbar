### Agents and MCP

- An apply tool no longer depends on the client's own approval when the client cannot ask you. A client without MCP elicitation, or one that cancels the question at once, now gets an approval request: the call tells the agent a six character code, and the apply runs only after you approve that request in BenchBar. The call waits up to 45 seconds (`BENCHBAR_MCP_APPROVAL_WAIT`) for your answer. If you have not answered, the agent calls the tool again later and the same request is found. A request is open for 10 minutes (`BENCHBAR_MCP_APPROVAL_TTL`) and is used once. `BENCHBAR_MCP_APPROVAL=client` in the server's environment keeps the behaviour of 0.9.0 (#452).

### Command line

- `benchbar approvals` lists the approval requests that wait for you (`--json` too). `benchbar approve CODE` shows the tool, the arguments and the plan, asks y/N, and lets the agent apply that plan once. `benchbar reject CODE` refuses it. Both are a person's decision, as `lan-guard` is: they refuse `--for-agent`, `benchbar mcp`, `BENCHBAR_NONINTERACTIVE` and a run without a terminal, and `--yes` never skips the question of `approve` (#452).
