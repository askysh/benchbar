### Agents and MCP

- An apply tool no longer says that the person did not approve when the client cancelled the approval request itself. Only a decline is reported as the person's answer. A cancel within a second is reported as a client that could not show the question, with the next steps. Set `BENCHBAR_MCP_ELICIT=off` in the server's environment for a client that declares elicitation but cannot show it (#452).
