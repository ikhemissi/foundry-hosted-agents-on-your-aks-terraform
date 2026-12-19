# Retest plan

What to run again when a product, an SDK or a policy changes, so that the findings stay true.

| Experiment | Retest when | How | Last run |
|---|---|---|---|
| [01](experiments/01-quickstart.md) | New azd or `azure.ai.agents` version, new extension images, AKS version | Quickstart as published; doctor; two invokes (new session, same session) | 2026-12-15 |
| [02](experiments/02-cluster-stop-start.md) | New extension images | `az aks stop`, `az aks start`, invoke an old session and a new one | 2026-12-17 |
| [03](experiments/03-terraform.md) | New Foundry API version (`agentHostingConfigurations` leaves preview), azd or extension version, azurerm major version | `azd provision --preview`, `azd up` in a new environment, two invokes | 2026-12-17 |
| [04](experiments/04-managed-comparison.md) | Any change of either hosting; measure both at the same time | `src/04_compare_latency.sh 10 <csv> managed-wus byoaks-tf` | 2026-12-17 |
| [05](experiments/05-identity-telemetry.md) | New `azure-ai-agentserver-core` (content-capture setting), new extension images, Application Insights ingestion changes | Local auth off then on; one call; query the operation and `genAIContent` | 2026-12-17 |
| [06](experiments/06-private-mcp-egress.md) | New extension images, RAI policy API, azd agents extension | Set `EGRESS_POLICY_MODE` / `EGRESS_PRIVATE_TOOL_ACTION`, `azd provision`, new session, query egress decisions | 2026-12-17 |
| [07](experiments/07-agent-to-agent.md) | New `azure-ai-agentserver-core` or hosting package (header contract), A2A protocol GA | Deploy both agents, invoke A with the order-desk question, check `user.id` on B's request | 2026-12-18 |
| [08](experiments/08-a2a.md) | `azure-ai-agentserver-a2a` or A2A passthrough leaves preview, new extension images | Deploy `order-desk` and agent A, invoke the order-42 question in a new session | 2026-12-19 |
| [09](experiments/09-autoscaler.md) | New extension images, AKS autoscaler changes, a new sandbox VM size | `src/09_open_sessions.sh 14` with one node; watch nodes and session pods | 2026-12-19 |
