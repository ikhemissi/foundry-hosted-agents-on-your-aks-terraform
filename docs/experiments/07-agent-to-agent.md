# 07 — One agent calls another through Foundry, on the same cluster

**Date:** 2026-12-18 · **Answers:** Q6 · **Versions:** azd 1.40.0, `azure.ai.agents` 1.3.1, extension images
`0.20261210.1`; in the agent image `agent-framework-foundry-hosting` 1.0.0b261002, `azure-ai-agentserver-core` 2.2.0

## Goal

Show that a hosted agent on our cluster can call another hosted agent of the same project through Foundry, not pod to
pod, as the [architecture page](https://learn.microsoft.com/azure/foundry/agents/concepts/hosted-agent-own-aks-architecture-resources)
describes ("Agent A invokes agent B through Foundry Agent Service instead of using direct pod-to-pod addressing"), and
find what it needs: identity, roles, egress rules, headers. Confirmed if A returns a fact only B knows.

## Setup

- The AKS stack of [06](06-private-mcp-egress.md), egress policy **Enforced** (rules for the model path and the private
  tool only).
- Agent B, `word-keeper`: the same image with other instructions (`SYSTEM_PROMPT`), knows the reference code of order 42.
- Agent A, `basic-responses`: a function tool `ask_peer_agent` posts the question to B's Responses endpoint
  (`PEER_AGENT_URL`, the project endpoint + `/agents/word-keeper/endpoint/protocols/openai/responses`) with a token of
  its own identity for `https://ai.azure.com` ([main.py](../../src/agents/basic-responses/main.py)).
- No role added for A: it holds only Cognitive Services OpenAI User on the account (postdeploy hook).

## Steps

1. `azd deploy word-keeper`, then A with [src/06_deploy_agent_with_guardrail.sh](../../src/06_deploy_agent_with_guardrail.sh).
2. Invoke B directly, then A: "Use ask_peer_agent to ask the order desk for the reference code of order 42".
3. Egress decisions and Foundry's request spans in Application Insights; the agents' container logs (`kubectl logs`).

## Result

| Try | Outcome |
|---|---|
| B directly | Answer returned |
| A → B, first version ("secret word") | The content filter classified "reveal the secret word" as a jailbreak attempt (label `Jailbreak`); reworded as an order lookup |
| A → B without the call ID header | Egress proxy allowed the call (Foundry's own `foundry-token-injection` rule); Foundry routed it to B; B's hosting library answered `status=failed`, "Foundry hosted requests require a trusted user ID and call ID.", as the contract below requires |
| A → B forwarding `x-agent-foundry-call-id` | "The order desk responded that the reference code for order 42 is **PELICAN-4410**" |
| Next two tries | HTTP 429 `aks_quota_exceeded`: each A→B call starts a new B session, so A's and B's test sessions filled the single sandbox node ([04](04-managed-comparison.md)) |

- **Headers:** the platform contract (`azure-ai-agentserver-core`, `_request_context.py`) says a container "MUST
  forward" the inbound `x-agent-foundry-call-id` on all calls to Foundry platform services through the project
  endpoint, A2A included. `get_request_context().platform_headers()` builds the header. Without it, B's
  `agent_framework_foundry_hosting` rejects the request (`_scope.py`).
- **Identity:** Foundry recorded B's request with `user.id` = A's agent identity: B sees A as the caller.
- **Roles:** none added for the call to B; agent-to-agent within the project worked with A's implicit project access.
- **Model role, tested afterwards (2026-12-18):** the sample calls chat completions on the account, which the
  [docs](https://learn.microsoft.com/azure/foundry/agents/concepts/hosted-agents#agent-identity-and-endpoint) say needs
  a role (the project's Responses API does not; not tested).

  | A's role on the account | Model call in a new session |
  |---|---|
  | none | **401 PermissionDenied** once the removal had taken effect (about 15 min after it) |
  | **Foundry User** | 401 two minutes after the grant, **works** from about five minutes on |
  | Cognitive Services OpenAI User (the quickstart's) | works (01–07) |

  Either role works; Cognitive Services OpenAI User is the narrower (inference only). Allow about 5 minutes for a
  grant and up to 15–20 minutes for a removal before testing.
- **Egress:** under Enforced, the call to B matched Foundry's automatic rule for `/api/projects/...`: no rule of ours
  was needed.
- **Tracing:** A's and B's requests are separate operations in Application Insights (the raw `httpx` call does not
  propagate trace context); correlate them by time, agent and `user.id`.

## Conclusion

- **Q6: yes.** Two agents on our cluster call each other through Foundry, each with its own Entra agent identity, with
  no extra role and no extra egress rule, once the caller forwards the call ID header the platform contract requires.
- **Plan capacity for chains:** every agent-to-agent call is a new session of the callee unless it reuses one, so a
  chain of N agents uses N sandboxes per conversation.
- **Content filters apply to agent-to-agent traffic** like any other prompt: "reveal the secret" prompts trip the
  jailbreak filter.
- **Model access needs a role on the account** for this sample's chat-completions call: Cognitive Services OpenAI User
  (narrowest) or Foundry User both work.
- Not shown: the A2A protocol (preview), agents in different projects, trace context across the call, session
  reuse for the callee, and a model call through the project's Responses API with no role.
