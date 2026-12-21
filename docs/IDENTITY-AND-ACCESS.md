# Identity and access: who calls what, with which credential

How a request is authenticated and authorized from the user to the agents, the model and the private tool, as
deployed by this sample. Observed between 2026-12-15 and 2026-12-19 on the cluster stack; the experiments that show
each step are linked in the table.

## The sequence of one request

The user asks the order assistant about an order; the assistant calls the model, the private MCP tool and the order
desk over A2A.

```mermaid
sequenceDiagram
    autonumber
    actor User as User or app
    participant Entra as Entra ID
    participant Foundry as Foundry project endpoint
    participant A as Order assistant (session pod)
    participant Proxy as Egress proxy (in the cluster)
    participant Model as Model (Foundry account)
    participant MCP as MCP server (tools VNet)
    participant Desk as Order desk (session pod)
    User->>Entra: sign in, token for https://ai.azure.com
    User->>Foundry: POST the agent's Responses endpoint, Bearer token
    Note over Foundry: validates the token, then Azure RBAC on the project or the agent
    Foundry->>A: routes to the session's pod, with user ID and call ID headers
    A->>A: token for its agent identity, from the endpoint Foundry injects
    A->>Proxy: model call, agent token
    Proxy->>Model: egress rule allows /openai/*, then Azure RBAC on the account
    A->>Proxy: MCP call, no credential
    Proxy->>MCP: egress rule for the tool's host, then VNet peering and private endpoint
    A->>Foundry: A2A SendMessage to the order desk, agent token and forwarded call ID
    Note over Foundry: Azure RBAC on the project for the agent identity
    Foundry->>Desk: routes to the order desk's session pod
```

## Who acts on each call

| Steps | Call | Who calls | Credential | Checked by | Role or rule, and who sets it |
|---|---|---|---|---|---|
| 1–2 | User → the agent's endpoint | The user or app | Entra token, audience `https://ai.azure.com` | Foundry: the token, then Azure RBAC | Foundry Agent Consumer on the project or on one agent, the least-privilege role for callers ([hosted agent permissions](https://learn.microsoft.com/azure/foundry/agents/concepts/hosted-agent-permissions)); you grant it |
| 3 | Foundry → the session's pod | Foundry | Platform headers: the caller's user ID and a call ID | The agent server library, which rejects requests without them ([07](experiments/07-agent-to-agent.md)) | — |
| 4 | Agent code → its own token | The agent | `IDENTITY_ENDPOINT` and `IDENTITY_HEADER`, injected in the sandbox; `DefaultAzureCredential` uses them | — | Each agent has its own Entra agent identity; no secret in the code ([05](experiments/05-identity-telemetry.md)) |
| 5–6 | Agent → model | The agent identity | Entra token | Foundry's egress rules, then Azure RBAC on the account | Cognitive Services OpenAI User on the account (Foundry User also works), granted by the [postdeploy hook](../infra/hooks/postdeploy/10-grant-agent-model-access.sh) ([05](experiments/05-identity-telemetry.md), [07](experiments/07-agent-to-agent.md)) |
| 7–8 | Agent → MCP tool | The agent, without a credential | None: the tool's functions are anonymous | Foundry's egress rule for the tool's host; the function's public site denies all traffic and it answers only through its private endpoint | Tool rule `Allow` or `Deny` (`EGRESS_PRIVATE_TOOL_ACTION`), network in [infra/private-tool.tf](../infra/private-tool.tf) ([06](experiments/06-private-mcp-egress.md)) |
| 9–10 | Agent → order desk over A2A | The agent identity | Entra token, audience `https://ai.azure.com`, and the forwarded call ID | Foundry: Azure RBAC on the project | Foundry Agent Consumer on the project, granted by the postdeploy hook ([08](experiments/08-a2a.md)) |

Around the request:

| Call | Who calls | Credential | Role or setting (set by Terraform) |
|---|---|---|---|
| Telemetry → Application Insights | Foundry's OpenTelemetry collector in the cluster | The connection string | Local authentication on ([05](experiments/05-identity-telemetry.md)) |
| Cluster nodes → Container Registry | The kubelet identity | Managed identity | AcrPull |
| Foundry → the cluster | The hosting identity | Managed identity | Reader and Kubernetes Extension Contributor on the cluster; Managed Identity Federated Identity Credential Contributor on the workload identity |
| Foundry's pods → session snapshots | The workload identity (AKS workload identity) | Federated credential | Storage Blob Data Contributor on the snapshot account |
| You → `kubectl` | Your Entra identity | Entra token | Azure Kubernetes Service RBAC Reader on the cluster |

## Notes

- **Roles take effect after a few minutes:** about 5 minutes after a grant, up to about 15 minutes after a removal
  ([07](experiments/07-agent-to-agent.md)).
- **The A2A call needs Foundry Agent Consumer;** without it the call returns HTTP 200 with the JSON-RPC error
  `AGENT_NOT_FOUND` ([08](experiments/08-a2a.md)).
- **The session pod does not use AKS workload identity:** its tokens come from the endpoint Foundry injects; only
  Foundry's own pods use the workload identity ([05](experiments/05-identity-telemetry.md)).
- **The caller's Entra object ID** appears as `user.id` in the request telemetry
  ([05](experiments/05-identity-telemetry.md)).

## Not tested here

- Which role assignment let the deployer's own test calls through: the deployer was Owner of the subscription, and
  Terraform grants it no Foundry data-plane role.
- A user with only Foundry Agent Consumer calling the agent.
- On-behalf-of user tokens from the agent to a tool, and role assignments scoped to one agent.
