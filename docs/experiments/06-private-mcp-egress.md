# 06 — A private MCP tool reached from our cluster, under Foundry's egress controls

**Date:** 2026-12-17 · **Answers:** Q3 · **Versions:** azd 1.40.0, `azure.ai.agents` 1.3.1, extension images
`0.20261210.1`, RAI policy API `2026-09-01`, MCP Python SDK 2.3.0 (server), 1.30.0 (agent), Azure Functions Flex
Consumption, Python 3.13

## Goal

Show that an agent on our cluster can call an MCP tool that is reachable only over our private network, and that
Foundry's network egress controls allow, audit and block that call as configured. Confirmed if the agent returns the
tool's private word with the egress rule set to Allow, is blocked with Deny, and the managed agent cannot reach the tool.

## Setup

- [infra/private-tool.tf](../../infra/private-tool.tf) (AKS stack only): a separate tools VNet (`10.100.0.0/24`)
  peered with the cluster's AKS-managed VNet; an MCP server on Azure Functions Flex Consumption (shared
  `function-app-flex` module, unchanged) with a private endpoint and a `privatelink.azurewebsites.net` zone linked to
  both VNets; the public site denies everything (deployment through the SCM site stays open).
- [src/tools/private-mcp](../../src/tools/private-mcp): one tool, `get_private_word`, returning `KESTREL-7781`.
- The agent gets an MCP tool when `MCP_SERVER_URL` is set ([main.py](../../src/agents/basic-responses/main.py)).
- [infra/egress-policy.tf](../../infra/egress-policy.tf): the agent's guardrail (RAI policy) with an optional
  `egressPolicy`: mode `none`, `Audit` or `Enforced`, default action Deny, rules for the model path and the tool's host
  ([network egress controls](https://learn.microsoft.com/azure/foundry/agents/how-to/add-hosted-agent-guardrails#network-egress-controls)).

## Steps

1. Read the network policies Foundry puts in the project namespace (`kubectl get networkpolicy`).
2. `azd provision`, `azd deploy private-mcp`, then the agent with
   [src/06_deploy_agent_with_guardrail.sh](../../src/06_deploy_agent_with_guardrail.sh).
3. For each mode, a new session: "Call your get_private_word tool and tell me exactly what it returned."
4. Egress decisions from Application Insights: `dependencies | where name startswith "Network egress decision"`.
5. Control: the managed agent ([04](04-managed-comparison.md)) with the same tool URL.

## Result

Without an egress policy, the session pods carry `agents.ai.azure.com/traffic-inspection: Partial` and a network
policy that allows egress to any IP except `100.64.0.0/10` and `169.254.0.0/16`: our private addresses are reachable
directly. With a policy, traffic goes through Foundry's egress proxy (TCP 80/443 only, per the docs).

| Run | Egress policy | Result |
|---|---|---|
| 1 | none | "The private word is KESTREL-7781": reached over the peering and the private endpoint |
| 2 | Audit, tool rule Deny | Answer returned; decisions `AuditWouldDeny` for the tool (rule `private-mcp-tool`) and for the model path |
| 3a | Enforced, tool rule Allow, no model rule | Model call denied by the allow list: 403 `egress_policy_denied` |
| 3b | Enforced, tool rule Allow, model rule Allow | "KESTREL-7781"; decisions: tool → `private-mcp-tool`, `/openai/v1/chat/completions` → `foundry-model`, project storage → Foundry's `foundry-token-injection` |
| 4 | Enforced, tool rule Deny | Tool call blocked: `403 Forbidden` from the egress proxy (decision: deny rule `private-mcp-tool`) |
| Control | Managed agent, same URL | `403 Ip Forbidden` from the function's public site: the tool is reachable only from our network |

Under an allow list, Foundry's own rule (`foundry-token-injection`) allows only `/api/projects/...` on the account
host. The agent's direct telemetry exports were denied too (`*.in.applicationinsights.azure.com`,
`settings.sdk.monitor.azure.com`, `agent365.svc.cloud.microsoft`); the in-cluster collector path of
[05](05-identity-telemetry.md) does not go through the proxy.

Notes for reproducing:

| Symptom | Cause | Fix |
|---|---|---|
| Agent deploy: "RAI policy name must be a fully qualified … ARM resource ID" | `policies[].raiPolicyName` takes the full resource ID as written (azure.ai.agents 1.3.1) | [src/06_deploy_agent_with_guardrail.sh](../../src/06_deploy_agent_with_guardrail.sh) writes the ID from the azd environment for one deploy and restores `azure.yaml` |
| `azd deploy private-mcp`: SCM 403 | Adding the private endpoint set the site's `publicNetworkAccess` to `Disabled` | Set it back to `Enabled`; the main site denies by default, the SCM site allows |
| Tool: 502, then MCP timeout | `python` of the custom handler did not find the remote build's packages (`No module named 'uvicorn'`) | `PYTHONPATH=/home/site/wwwroot/.python_packages/lib/site-packages`, as in Microsoft's sample |
| Plan never empty on the RAI policy | With Defender for AI enabled on the subscription, the policy also holds `DefenderForAI` content filters | `ignore_changes` on the content filters |

## Conclusion

- **Q3: yes.** An agent on our cluster reaches a tool that exists only on our private network (separate VNet, peering,
  private endpoint, private DNS), with no Foundry-specific network setup: the sandbox uses the cluster's DNS and
  routes. Managed hosting cannot reach it (without its own network injection, not tested).
- **Egress controls work on BYO-AKS as documented**: Audit logs what Enforce would block, Enforce blocks with 403,
  and every decision lands in the project's Application Insights with the matched rule.
- **An allow list must cover the model path the agent uses**: Foundry's rules cover the project APIs, not the
  account's `/openai/v1` path. Run Audit first and read the `AuditWouldDeny` decisions before enforcing.
- Not shown: name resolution through custom DNS servers, Azure Firewall on the cluster's egress, Transform rules, and
  managed hosting with network injection.
