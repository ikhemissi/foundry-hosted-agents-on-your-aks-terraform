# 05 — The agent's identity and telemetry, on our cluster and on managed hosting

**Date:** 2026-12-17 · **Answers:** Q4 · **Versions:** azd 1.40.0, `azure.ai.agents` 1.3.1, extension images
`0.20261210.1`; in the agent image: `azure-ai-agentserver-core` 2.2.0, `agent-framework-core` 1.21.0,
`microsoft-opentelemetry` 1.4.0

## Goal

Find out which identity the agent runs as, how its code gets tokens on our cluster, and whether its traces reach our
Application Insights correlated with Foundry's own spans; compare with managed hosting ([04](04-managed-comparison.md)).
Confirmed if one call can be followed end to end in Application Insights on both stacks.

## Setup

The two stacks of [04](04-managed-comparison.md); each project has an Application Insights connection
([infra/foundry.tf](../../infra/foundry.tf)). Application Insights came from the shared monitoring module, which
disables local authentication (Entra-only ingestion).

## Steps

1. Query both Application Insights resources after the calls of [04](04-managed-comparison.md).
2. Read the project's OpenTelemetry collector configuration in the cluster (`kubectl get cm -n foundry-<project>`).
3. Enable local authentication on both (out of band, then in [infra/monitoring.tf](../../infra/monitoring.tf)), call
   both agents, follow one operation.
4. Read the agent identity in Microsoft Graph, the session pod's environment variable names and service account.
5. Look for prompt content in the telemetry; find what turns it on; switch it off in [azure.yaml](../../azure.yaml) and
   check again.

## Result

**Ingestion uses the connection string.** The project collector in the cluster receives the agent's OTLP over mutual
TLS and exports with the `azuremonitor` exporter and `APPLICATIONINSIGHTS_CONNECTION_STRING` (instrumentation key).
Our Application Insights resources started with local authentication disabled (Entra-only ingestion, the shared
module's default) and showed no hosted-agent telemetry; with `DisableLocalAuth=false`, telemetry arrived on both
stacks within minutes. Terraform sets `local_authentication_enabled = true`.

**One trace end to end.** The trace ID that `azd ai agent invoke` prints is the operation ID. Foundry's request span
(`invoke_agent`, role `agentsv2`) is the parent of the agent's spans (role `basic-responses`): the Agent Framework
`invoke_agent` and `chat gpt-oss-120b` spans, HTTP calls to the project endpoint (conversation storage) and the model,
and the token calls. Same shape on managed hosting, where the model call appears as
`POST /openai/v1/chat/completions`.

**Identity.**

| | Our cluster | Managed |
|---|---|---|
| Agent identity | Entra **agent identity** (`#microsoft.graph.agentIdentity`), one per agent, tagged with agent, project, account, region | Same |
| How the code gets a token | `IDENTITY_ENDPOINT` / `IDENTITY_HEADER` injected in the sandbox: `GET http://100.64.100.2/msi/token` (App Service-style; `DefaultAzureCredential` → `ManagedIdentityCredential`) | Same log lines ("will use App Service managed identity") |
| AKS workload identity | **Not** used by the session pod (service account `foundry-agent-sandbox`, no workload identity label); used only by `foundry-system` (`foundry-node-agent`, `foundry-controller`, `foundry-telemetry-controller`) on the workload identity, for snapshot storage | — |
| Model access | **Cognitive Services OpenAI User** on the account, granted by the postdeploy hook as the quickstart describes; Foundry User also works ([07](07-agent-to-agent.md)) | Same |

The sandbox also gets `REQUESTS_CA_BUNDLE`, `SSL_CERT_FILE` and `NODE_EXTRA_CA_CERTS` (an extra CA for outbound TLS)
and `FOUNDRY_AGENT_TOOLSET_ENDPOINT`: for Q3.

**Message content capture is a setting.** With the defaults, the telemetry included the system prompt, the user's
message and the model's answer (`genAIContent` records with `inputMessages` / `outputMessages`). In
`azure-ai-agentserver-core` 2.2.0 the setting is `OTEL_INSTRUMENTATION_GENAI_CAPTURE_MESSAGE_CONTENT` (default
`"true"`); with `OTEL_INSTRUMENTATION_GENAI_CAPTURE_MESSAGE_CONTENT: "false"` in the agent's environment, the next call
produced no content records. The caller's Entra object ID (`user.id`) is part of the request telemetry.

## Conclusion

- **Q4: the agent's identity and telemetry work the same on our cluster as on managed hosting.** The agent runs as an
  Entra agent identity, gets tokens from a Foundry-injected endpoint rather than AKS workload identity, and its traces
  join Foundry's in one operation in our Application Insights.
- **Enable local authentication on the Application Insights resource the project connects to**, for hosted-agent
  telemetry on both hostings (use a dedicated resource if other workloads must stay Entra-only).
- **Choose message content capture explicitly** with `OTEL_INSTRUMENTATION_GENAI_CAPTURE_MESSAGE_CONTENT`, according to
  whether prompts and answers may be stored in Application Insights.
- Not shown: Foundry portal tracing views, the agent calling our own Azure resources with its identity, and
  on-behalf-of user tokens.
