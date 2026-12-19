# Experiments

Numbered in the order they run; never renumbered. Copy [TEMPLATE.md](TEMPLATE.md) to `NN-<slug>.md`.

| # | Experiment | Questions | Result |
|---|---|---|---|
| 00 | [Environment](00-environment.md) | — | westus2; pre-flight checks |
| 01 | [Official quickstart, unchanged](01-quickstart.md) | Q1 | Works; agent keeps session context |
| 02 | [Cluster stopped and started](02-cluster-stop-start.md) | Q1, Q5 | New sessions work after a stop and start; older sessions did not continue |
| 03 | [The same setup with azd and Terraform](03-terraform.md) | Q2, Q1, Q5 | Works with no manual step; Terraform written by hand (azd exports Bicep for this mode) |
| 04 | [Fully managed hosting next to our cluster](04-managed-comparison.md) | Q5 | One Terraform switch for both; one sandbox node held 9 sessions (429 beyond) |
| 05 | [The agent's identity and telemetry](05-identity-telemetry.md) | Q4 | Same on both: Entra agent identity, Foundry-injected token endpoint, one trace end to end; App Insights local auth; content capture setting |
| 06 | [A private MCP tool under egress controls](06-private-mcp-egress.md) | Q3 | Private tool reached over peering + private endpoint; Audit/Enforce allow and block as configured; include the model path in an allow list |
| 07 | [One agent calls another through Foundry](07-agent-to-agent.md) | Q6 | Works with each agent's identity, no extra role or egress rule; caller must forward `x-agent-foundry-call-id`; one callee session per call |
| 08 | [One agent calls another over A2A](08-a2a.md) | Q6 | Native A2A v1.0 agent on the cluster, called through Foundry; caller needs Foundry Agent Consumer on the project |
| 09 | [The sandbox pool's cluster autoscaler](09-autoscaler.md) | Q5 | 14 sessions on a 9-session node: a second node joined, all answered; back to one node about 30 min later |
