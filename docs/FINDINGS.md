# Findings — Foundry hosted agents on your own AKS

**Date:** 2026-12-15 to 2026-12-18 · **Versions tested:** azd 1.40.0, `azure.ai.agents` 1.3.1, `aks-preview`
22.0.0b17, AKS 1.36.3, Foundry Kubernetes extension images `0.20261210.1` (preview)

## Summary

The documented quickstart for hosted agents on your own AKS cluster (preview) worked as published in westus2, and the
same setup can be built with azd and Terraform with no manual step. The agent's identity, tracing, private networking,
egress controls and agent-to-agent calls all work on the cluster, with a few settings to get right: local
authentication on the Application Insights resource, message content capture, an egress allow list that includes the
model path, and the platform's call ID header on agent-to-agent calls. Running agents on your own cluster also makes
you responsible for the sandbox pool's capacity (about 9 sessions of 0.5 vCPU per `Standard_D8as_v5` node) and for
clients starting new sessions after a cluster stop or node replacement.

**When to choose which** [Inference from the experiments]:

| Choose | When |
|---|---|
| Managed hosting | You want the platform to run, scale and size the sandboxes, and the managed regions and networking options fit |
| Your own AKS cluster (preview) | Agent code must run on your own nodes and network (private tools over your VNet, your network policy and egress, data location), and you can operate the cluster and size its sandbox pool |

Compare costs with your expected concurrency: managed hosting bills per session while it runs; your cluster's nodes
bill whatever the load ([04](experiments/04-managed-comparison.md)).

## Answers

### Q1 — Does the documented BYO-AKS path work in our subscription, and what does a session cost in latency?

Yes, in westus2 ([00](experiments/00-environment.md), [01](experiments/01-quickstart.md)); a subscription whose
policies modify public IPs needs the `AllowBringYourOwnPublicIpAddress` network feature first. `azd ai agent doctor`
passes and the agent keeps the context of a session. Observed 2026-12-15 to 2026-12-17, westus2, client in Europe:
first turn of a new session, response headers 9.2–13.3 s, of which infra (sandbox start) 8.7–10.4 s; warm turn,
0.43–1.06 s ([01](experiments/01-quickstart.md), [03](experiments/03-terraform.md)). Measure in your own region with
[src/04_compare_latency.sh](../src/04_compare_latency.sh).

### Q2 — Can the setup be reproduced with azd and Terraform?

Yes ([03](experiments/03-terraform.md)). Terraform (azurerm for AKS and the Kata pool, azapi for the preview Foundry
resources) creates the cluster, the supporting identities, storage and roles, and the Foundry account whose
`agentHostingConfigurations` property connects it to the cluster; Foundry then installs its extension. azd's
`azure.ai.agent` service deploys the agent on the Terraform outputs, and a postdeploy hook grants the agent's identity
access to the model. The Terraform is written by hand (azd exports Bicep for this mode) and follows a preview API
(`2026-07-15-preview`). Provisioning took about 16 min, deployment 2 min.

### Q3 — Can a hosted agent on our cluster reach a private MCP tool under egress controls?

Yes ([06](experiments/06-private-mcp-egress.md)). An MCP server on Azure Functions, reachable only through a private
endpoint in a separate VNet peered with the cluster's, answered the agent with no Foundry-specific network setup.
Foundry's egress controls (egress rules in the agent's RAI policy) behaved as documented: Audit logged would-be
denials, Enforce blocked the denied tool with 403, and each decision reached Application Insights with its matched
rule. Include the model path the agent uses (`/openai/*` on the account host) in an allow list: Foundry's automatic
rules cover the project APIs (`/api/projects/...`).

### Q4 — How do the agent's identity and telemetry work?

The same on our cluster as on managed hosting ([05](experiments/05-identity-telemetry.md)). The agent runs as an Entra
agent identity (one per agent) and gets tokens from an endpoint Foundry injects into the sandbox
(`IDENTITY_ENDPOINT`); AKS workload identity serves Foundry's own pods, for snapshot storage. Its traces join
Foundry's request span in one operation (the trace ID `azd` prints) in the project's Application Insights. Two
settings to choose: enable local authentication on that Application Insights resource (the exporters use the
connection string), and set `OTEL_INSTRUMENTATION_GENAI_CAPTURE_MESSAGE_CONTENT` according to whether prompts and
answers may be stored. For the sample's chat-completions call the agent identity needs Cognitive Services OpenAI User
or Foundry User on the account ([07](experiments/07-agent-to-agent.md)).

### Q5 — How do capacity, cost and operations compare with fully managed hosting?

- **Capacity:** one `Standard_D8as_v5` sandbox node held 9 sessions of 0.5 vCPU, 1 GiB; the next new session got
  HTTP 429 `aks_quota_exceeded` until sessions ended. About a dozen `foundry-system` pods share the pool (about 2 vCPU);
  the system pool carries only AKS components ([01](experiments/01-quickstart.md),
  [04](experiments/04-managed-comparison.md)). With the cluster autoscaler, sessions beyond a node's capacity waited
  as pending pods and a second node served them about 1 min 45 s later ([09](experiments/09-autoscaler.md)). Size the
  pool's maximum and the idle timeout for your concurrency.
- **Cost structure:** managed hosting bills vCPU-hours and GiB-hours per session while it runs ($0.0615 per hour for
  a 0.5 vCPU, 1 GiB session, West US); your cluster's nodes bill at AKS prices whatever the load ($0.57 per hour for
  the minimal cluster, westus2; retail prices of 2026-12-17). The minimal cluster costs about as much as 9 managed
  sessions running all the time, which is what its sandbox node holds [Inference] ([04](experiments/04-managed-comparison.md)).
- **Operations:** managed hosting provisioned in 4 min with 12 resources; the AKS stack in about 16 min with 23, plus
  the cluster to operate. After a cluster stop and start (about 6 min), sessions created before the stop did not
  continue and new sessions worked: have clients start a new session on failure, and keep agent-hosting clusters out
  of automatic stop schedules ([02](experiments/02-cluster-stop-start.md)).
- **Latency:** in the same 8-minute window, from Europe, a new session's response headers came after 3.9 s on managed
  hosting (West US) and 9.9 s on the cluster (westus2), medians; next turns 0.32 s and 0.49 s. The difference is the
  sandbox start ([04](experiments/04-managed-comparison.md)). Measure your region with
  [src/04_compare_latency.sh](../src/04_compare_latency.sh).
- Not measured: sustained concurrent load.

### Q6 — Do agent-to-agent calls through Foundry work between agents on the same cluster?

Yes ([07](experiments/07-agent-to-agent.md)). Agent A called agent B's Responses endpoint on the project with a token of
its own Entra agent identity; Foundry routed it to B's sandbox on our cluster and recorded A's identity as the caller.
No extra role and, under an Enforced egress policy, no extra rule were needed. The caller forwards the inbound
`x-agent-foundry-call-id` header (`get_request_context().platform_headers()` in `azure-ai-agentserver-core`), as the
platform contract requires. Each call opens a new session of B, so agent chains multiply sandbox use, and content
filters apply to agent-to-agent prompts too. Over the A2A protocol ([08](experiments/08-a2a.md)), a native A2A v1.0
agent runs on the cluster through Foundry's A2A passthrough (preview); the calling agent's identity needs Foundry Agent
Consumer on the project.

## What we would do differently

- Check your subscription's policies (public IPs, storage network access, automatic stop schedules) before the first
  provision, and set the tags they expect through `RESOURCE_TAGS` from the start.
- When comparing environments, select each one explicitly (`azd env select`) and check where each call ran (a session
  pod on the cluster, `user.id` in telemetry) ([04](experiments/04-managed-comparison.md)).
- Run egress policies in Audit first and read the decisions before enforcing ([06](experiments/06-private-mcp-egress.md)).
- Not covered: sustained load, agents across projects, custom DNS and Azure Firewall on the cluster's egress, and
  `azd down` of the hosting configuration.
