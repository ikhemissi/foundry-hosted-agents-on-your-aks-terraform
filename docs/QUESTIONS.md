# Questions

| # | Question | Experiments | Status |
|---|---|---|---|
| Q1 | Does the documented BYO-AKS path work in our subscription, and what does a session cost in latency? | [00](experiments/00-environment.md), [01](experiments/01-quickstart.md), [02](experiments/02-cluster-stop-start.md), [03](experiments/03-terraform.md), [04](experiments/04-managed-comparison.md) | answered |
| Q2 | Can the setup be reproduced with azd and Terraform (fallback: azd, Terraform and scripts)? | [03](experiments/03-terraform.md) | answered |
| Q3 | Can a hosted agent on our cluster reach a private MCP tool over our network, under egress controls? | [06](experiments/06-private-mcp-egress.md) | answered |
| Q4 | How do the agent's identity and telemetry work (workload identity, Application Insights, correlation with Foundry's traces)? | [05](experiments/05-identity-telemetry.md) | answered |
| Q5 | How do capacity, cost and operations compare with fully managed hosting? | [01](experiments/01-quickstart.md), [02](experiments/02-cluster-stop-start.md), [03](experiments/03-terraform.md), [04](experiments/04-managed-comparison.md), [09](experiments/09-autoscaler.md) | answered (capacity, cost structure, operations; not under sustained load) |
| Q6 | Do agent-to-agent calls through Foundry work between agents on the same cluster? | [07](experiments/07-agent-to-agent.md), [08](experiments/08-a2a.md) | answered |

Status: `open`, `answered`, `partly answered`, `unanswered` (with what blocked it).
