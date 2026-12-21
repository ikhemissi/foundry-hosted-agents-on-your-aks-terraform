<div align="center">

# Foundry hosted agents on your own AKS cluster, with Terraform

**Run Microsoft Foundry hosted agents in VM-isolated pods on your own AKS cluster, next to your private network: a private MCP tool under Foundry's egress rules, agent-to-agent calls over A2A and one trace per request, all deployed with Terraform and azd.**

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg?style=flat-square)](LICENSE)
[![IaC: Terraform](https://img.shields.io/badge/IaC-Terraform-623CE4?style=flat-square&logo=terraform)](infra)
[![Deploy: azd](https://img.shields.io/badge/deploy-azd-0078D4?style=flat-square)](azure.yaml)
[![Hosting on AKS: preview](https://img.shields.io/badge/hosting%20on%20AKS-preview-E3A008?style=flat-square)](https://learn.microsoft.com/azure/foundry/agents/quickstarts/quickstart-hosted-agent-own-aks)
[![Validated: December 2026](https://img.shields.io/badge/validated-December%202026-2EA44F?style=flat-square)](#how-it-was-validated)
[![CI](https://img.shields.io/github/actions/workflow/status/ikhemissi/foundry-hosted-agents-on-your-aks-terraform/ci.yml?branch=main&style=flat-square&label=CI)](https://github.com/ikhemissi/foundry-hosted-agents-on-your-aks-terraform/actions/workflows/ci.yml)

[**Why**](#why-this-sample) · [**AKS or managed**](#your-own-aks-cluster-or-managed-hosting) · [**Architecture**](#architecture) · [**Quick start**](#quick-start) · [**Cost**](#cost) · [**Documentation**](#documentation)

</div>

> **Status:** sample, deployed and tested end to end between 2026-12-15 and 2026-12-19 ([how it was validated](#how-it-was-validated)).
> Hosting on your own AKS cluster and A2A passthrough are in preview ([versions and preview notes](#versions-and-preview-notes)).

![Foundry hosted agents on your own AKS cluster. A user or app calls the Microsoft Foundry project endpoint with an Entra token; Foundry routes each session to a pod in the Kata VM-isolated, autoscaled sandbox pool of your AKS cluster. The order assistant calls the order desk over A2A through the endpoint, with its agent identity and the call ID. Its outbound calls go through Foundry's egress proxy, which applies the egress rules: to the model gpt-oss-120b with the agent identity, and to a private MCP server on Azure Functions Flex in a peered tools VNet through a private endpoint. The project's OpenTelemetry collector sends traces to Application Insights; the cluster pulls agent images from Container Registry.](docs/overview.svg)

## Why this sample

[Foundry hosted agents](https://learn.microsoft.com/azure/foundry/agents/concepts/hosted-agents) run your agent code in a per-session sandbox that Microsoft operates. Some teams need
that code to run on compute they control: next to systems reachable only from their own network, under their own
network policy and firewall, or on capacity they already have. The option to host the sessions on
[your own AKS cluster](https://learn.microsoft.com/azure/foundry/agents/quickstarts/quickstart-hosted-agent-own-aks) (preview) keeps Foundry's endpoint, agent identities, guardrails and tracing, and runs the
sessions on your nodes. This sample builds that option end to end with Terraform and azd, and shows what changes
compared with managed hosting.

## What it shows

- the cluster, its Kata VM-isolated sandbox pool (autoscaled), the identities, storage and roles, and the Foundry
  account connected to the cluster, in one Terraform root;
- an agent that calls a **private MCP tool** over your own network (VNet peering, private endpoint), under Foundry's
  **network egress rules**;
- the same agent calling a second agent over **A2A** through Foundry, each with its own Entra agent identity;
- one trace per request in **Application Insights**, from Foundry's request to the tool and model calls;
- a switch to run the same agent on **managed hosting**, and a [comparison of the two options](#your-own-aks-cluster-or-managed-hosting).

The scenario is a fictional order desk with fictional data: an order assistant reads an order from the private MCP tool
and asks a second agent, the order desk, for the order's reference code over A2A.

## What you'll see

```text
> What is the status of order 42, and what is its reference code?

Status: order 42 has 3 items, shipped on 2026-12-16 (from get_order_details).
Reference code: PELICAN-4410 (from ask_order_desk).
```

The answer, shortened, from a new session on the cluster ([08](docs/experiments/08-a2a.md)); each part comes from a
different tool call. The MCP and model calls appear in the request's trace in Application Insights; the order desk's
A2A request is its own operation there.

## Your own AKS cluster or managed hosting

Both options run the same agent image behind the same Foundry project endpoint; this repository deploys either with
`AGENT_HOSTING=aks` or `AGENT_HOSTING=managed`. Observed with the versions in [FINDINGS](docs/FINDINGS.md), December
2026; latency measured from Europe in the same 8-minute window (managed hosting in West US, the cluster in westus2),
prices are retail list prices of 2026-12-17.

| | Your own AKS cluster (`aks`) | Managed hosting (`managed`) |
|---|---|---|
| Status | Preview ([quickstart](https://learn.microsoft.com/azure/foundry/agents/quickstarts/quickstart-hosted-agent-own-aks)) | Generally available ([hosted agents](https://learn.microsoft.com/azure/foundry/agents/concepts/hosted-agents)) |
| Where agent code runs | One Kata VM-isolated pod per session, on your cluster's sandbox node pool | A per-session VM-isolated sandbox on Microsoft's infrastructure |
| Who operates the compute | You: cluster, node pools, upgrades, capacity, start/stop | Microsoft |
| Regions | Where your cluster runs and the preview is enabled | The [hosted agent regions](https://learn.microsoft.com/azure/foundry/agents/concepts/hosted-agents#region-availability) |
| Network path to your private resources | Your cluster's network: VNet peering, private endpoints, private DNS ([06](docs/experiments/06-private-mcp-egress.md)) | Through the managed options for private networking (network injection in supported regions; not tested here) |
| Egress control | Foundry's egress rules (Audit or Enforce), plus your own network policy and firewall | Foundry's egress rules |
| Capacity | The sandbox pool's size: about 9 sessions of 0.5 vCPU per `Standard_D8as_v5` node, and the cluster autoscaler adds nodes for pending sessions (about 1 min 45 s); with a fixed pool, new sessions get HTTP 429 until capacity frees up ([04](docs/experiments/04-managed-comparison.md), [09](docs/experiments/09-autoscaler.md)) | Managed by the platform, within regional session quotas |
| Sessions after node replacement | Clients start a new session after a cluster stop/start ([02](docs/experiments/02-cluster-stop-start.md)) | Managed by the platform (state of `$HOME` and `/files` persisted) |
| Agent identity, tracing, model access | Entra agent identity; traces in the project's Application Insights; a model role for chat completions ([05](docs/experiments/05-identity-telemetry.md)) | Same |
| Agent-to-agent through Foundry | Responses endpoint or A2A v1.0 (preview), with each agent's identity ([07](docs/experiments/07-agent-to-agent.md), [08](docs/experiments/08-a2a.md)) | Same platform contract (not tested here) |
| Cost structure | Your cluster's nodes at AKS prices, whatever the load: $0.57 per hour for the minimal cluster, whose sandbox node holds about 9 sessions; plus Foundry's listed charges for the AKS option ([pricing](https://azure.microsoft.com/pricing/details/foundry-agent-service/), [04](docs/experiments/04-managed-comparison.md)) | vCPU-hours and GiB-hours per session while it runs and until its idle timeout: $0.0615 per hour for a 0.5 vCPU, 1 GiB session ([pricing](https://azure.microsoft.com/pricing/details/foundry-agent-service/)) |
| Infrastructure in this repository (without the private tool) | 23 resources, about 16 min to provision | 12 resources, about 4 min to provision |
| New session (cold start), response headers, median | 9.9 s, mostly starting the session's pod on your nodes; next turns 0.49 s ([04](docs/experiments/04-managed-comparison.md)) | 3.9 s; next turns 0.32 s ([04](docs/experiments/04-managed-comparison.md)) |

## Architecture

```mermaid
flowchart LR
    user(["User (Entra ID)"]) -->|"Responses request"| foundry["Foundry project endpoint"]
    subgraph aks["Your AKS cluster: sandbox pool (Kata VM isolation, autoscaled)"]
        router["Foundry router (foundry-system)"]
        agent["Session pod: order assistant (basic-responses)"]
        desk["Session pod: order desk (A2A v1.0)"]
        proxy["Foundry egress proxy (egress rules)"]
        collector["Project OpenTelemetry collector"]
        router --> agent
        router --> desk
        agent --> proxy
        agent -->|"OTLP"| collector
    end
    foundry -->|"routes each session"| router
    proxy -->|"agent identity, /openai/*"| model["Model gpt-oss-120b (Foundry)"]
    proxy -->|"VNet peering, private endpoint"| tool["MCP server: order details (Functions Flex, tools VNet)"]
    proxy -->|"A2A SendMessage, agent identity + call ID"| foundry
    collector -->|"connection string"| appi["Application Insights"]
    acr["Container Registry"] -->|"images"| agent
```

### What runs where

| Path | What it is |
|---|---|
| [infra/aks.tf](infra/aks.tf) | AKS (Azure CNI Overlay, network policy, Entra ID with Azure RBAC, workload identity), system pool, Kata sandbox pool with the cluster autoscaler |
| [infra/foundry.tf](infra/foundry.tf) | Hosting and workload identities, session snapshot storage, roles, the Foundry account with `agentHostingConfigurations`, project, model, registry |
| [infra/private-tool.tf](infra/private-tool.tf) | Tools VNet peered with the cluster's, MCP server on Azure Functions Flex Consumption behind a private endpoint |
| [infra/egress-policy.tf](infra/egress-policy.tf) | The agent's guardrail (RAI policy) with egress rules: none, Audit or Enforced |
| [src/agents/basic-responses](src/agents/basic-responses) | The order assistant: Agent Framework, Responses protocol, tools `get_order_details` (MCP) and `ask_order_desk` (A2A) |
| [src/agents/order-desk](src/agents/order-desk) | The order desk: a native A2A v1.0 agent |
| [src/tools/private-mcp](src/tools/private-mcp) | The MCP server |
| [infra/hooks/postdeploy](infra/hooks/postdeploy) | Grants each agent identity its model role and Foundry Agent Consumer |

## Quick start

### Prerequisites

- Azure CLI, [azd](https://learn.microsoft.com/azure/developer/azure-developer-cli/install-azd) 1.40 or later with the
  `azure.ai.agents` extension 1.3.1 or later, Terraform 1.15, Python with [uv](https://docs.astral.sh/uv/).
- On the subscription: Owner (or Contributor and Role Based Access Control Administrator); `Microsoft.KubernetesConfiguration`
  registered; quota for `Standard_D4ds_v5` and `Standard_D8as_v5` (DDSv5, DASv5) and for `gpt-oss-120b` Global Standard
  in the region; a region where the preview and these VM sizes are available. Pre-flight commands: [00](docs/experiments/00-environment.md).
- If your subscription's policies modify public IP addresses, register `Microsoft.Network/AllowBringYourOwnPublicIpAddress`
  before the first provision; if they change storage network settings, set the tags they expect in `RESOURCE_TAGS`.

### Deploy

```bash
az login                                            # azd uses your Azure CLI sign-in
export AZD_ALPHA_ENABLE_AGENTS_BYO_AKS=true         # preview switches, in the shell
export AZD_ALPHA_ENABLE_AGENTS_A2A=true

azd env new my-agents --location westus2
azd env set EGRESS_POLICY_MODE Enforced             # none | Audit | Enforced
azd env set RESOURCE_TAGS "key=value"               # only if your policies require tags

azd hooks run preprovision                          # Terraform state backend
azd provision --preview                             # read the plan: about 43 resources to add
azd provision                                       # about 20 minutes
azd deploy private-mcp
azd deploy order-desk
src/06_deploy_agent_with_guardrail.sh my-agents     # the order assistant, with its guardrail attached
```

The postdeploy hook grants the agents their roles; allow about five minutes before the first call.

### Try it

1. **Ask the order assistant.** It reads the order from the private MCP tool and asks the order desk over A2A:

   ```bash
   azd ai agent invoke basic-responses --new-session "What is the status of order 42, and what is its reference code?"
   ```

   Expected: the status (3 items, shipped) from `get_order_details`, and the reference code `PELICAN-4410` from
   `ask_order_desk`. The first turn of a new session includes starting its sandbox.

2. **Call the order desk directly over A2A:**

   ```bash
   azd ai agent invoke order-desk -p a2a "What is the reference code of order 42?"
   ```

3. **Block the private tool with an egress rule**, then ask again in a new session:

   ```bash
   azd env set EGRESS_PRIVATE_TOOL_ACTION Deny && azd provision
   azd ai agent invoke basic-responses --new-session "What is the status of order 42?"
   ```

   The tool call gets 403 from the egress proxy; set the action back to `Allow` afterwards. `Audit` logs what
   `Enforced` would block.

4. **Follow the request in Application Insights** (the trace ID that `azd ai agent invoke` prints is the operation ID):

   ```kusto
   union requests, dependencies
   | where operation_Id == "<trace ID>"
   | project timestamp, itemType, cloud_RoleName, name, resultCode

   dependencies
   | where name startswith "Network egress decision"
   | project timestamp, name, tostring(customDimensions.matchedRule), tostring(customDimensions.effectiveDecision)
   ```

5. **Look at the sessions on your cluster** (Azure Kubernetes Service RBAC Reader is granted to the deployer):

   ```bash
   az aks get-credentials -g rg-my-agents -n aks-my-agents && kubelogin convert-kubeconfig -l azurecli
   kubectl get pods -n foundry-system
   kubectl get pods -A -l app.kubernetes.io/component=sandbox
   ```

## Operate it

- **Capacity:** a `Standard_D8as_v5` sandbox node holds about 9 sessions of 0.5 vCPU, 1 GiB, after Foundry's own pods.
  The cluster autoscaler (`AKS_SANDBOX_MAX_NODES`, default 3) adds a node for pending sessions in under two minutes;
  each session keeps its pod until its idle timeout (default 15 minutes) ([04](docs/experiments/04-managed-comparison.md),
  [09](docs/experiments/09-autoscaler.md)).
- **Cluster stop, start and node replacement:** start a new session when a call to an existing session fails, and keep
  agent-hosting clusters out of automatic stop schedules ([02](docs/experiments/02-cluster-stop-start.md)).
- **Roles:** each agent identity needs a model role on the account for chat completions, and Foundry Agent Consumer
  on the project to call another agent over A2A; the postdeploy hook grants both. Users and apps that call an agent
  need a role such as Foundry Agent Consumer. The whole sequence: [IDENTITY-AND-ACCESS](docs/IDENTITY-AND-ACCESS.md)
  ([07](docs/experiments/07-agent-to-agent.md), [08](docs/experiments/08-a2a.md)).
- **Telemetry:** the project's Application Insights resource accepts local authentication; set
  `OTEL_INSTRUMENTATION_GENAI_CAPTURE_MESSAGE_CONTENT` according to whether prompts and answers may be stored
  ([05](docs/experiments/05-identity-telemetry.md)).
- **Egress allow lists:** allow the model path (`/openai/*` on the account host); Foundry's own rules cover the project
  APIs, including calls to other agents ([06](docs/experiments/06-private-mcp-egress.md)).
- **Recreating an environment with the same names:** delete the project's agents first, or use new names
  ([08](docs/experiments/08-a2a.md)).

## Options

| Setting (azd environment) | Values | Effect |
|---|---|---|
| `AGENT_HOSTING` | `aks` (default), `managed` | `managed`: no cluster; Foundry runs the order assistant on managed hosting (deploy it alone with `src/06_deploy_agent_with_guardrail.sh`). The private tool and the order desk scenario are deployed on `aks` only |
| `EGRESS_POLICY_MODE` | `none` (default), `Audit`, `Enforced` | Foundry's egress rules for the order assistant (new sessions) |
| `EGRESS_PRIVATE_TOOL_ACTION` | `Allow` (default), `Deny` | The rule for the private MCP tool's host |
| `AKS_SANDBOX_MAX_NODES` | number (default 3) | Upper bound of the sandbox pool's autoscaler |
| `AKS_SYSTEM_VM_SIZE`, `AKS_SANDBOX_VM_SIZE` | VM sizes | Pools' sizes (the sandbox size needs nested virtualization) |

## Tech stack

Versions deployed and tested in December 2026.

| Technology | Role | Version |
|---|---|---|
| Foundry hosted agents on your own AKS cluster | Agent hosting | Preview; Foundry Kubernetes extension images `0.20261210.1` |
| Azure Kubernetes Service | Cluster: system pool, Kata VM-isolated sandbox pool with the cluster autoscaler | Kubernetes 1.36.3, Free tier |
| Terraform with `azurerm` and `azapi` | Infrastructure, one root | Terraform 1.15.8, `azurerm` ~> 4.81, `azapi` ~> 2.13 |
| Azure Developer CLI with the `azure.ai.agents` extension | Provision, deploy, invoke agents | azd 1.40.0, extension 1.3.1 |
| Microsoft Agent Framework | The order assistant (Responses protocol) | `agent-framework-core` 1.21.0, `agent-framework-foundry-hosting` 1.0.0b261002 |
| `azure-ai-agentserver-a2a` | The order desk (A2A v1.0) | 1.0.0b1 |
| MCP Python SDK on Azure Functions Flex Consumption | The private tool | `mcp` 2.3.0, Python 3.13 |
| `gpt-oss-120b` | The model, Global Standard deployment | Version 1 |
| Application Insights | Traces of every request | Workspace-based |

## Documentation

| Document | What it holds |
|---|---|
| [docs/IDENTITY-AND-ACCESS.md](docs/IDENTITY-AND-ACCESS.md) | Who calls what with which credential, and who checks it: sequence diagram and table |
| [docs/FINDINGS.md](docs/FINDINGS.md) | The answers to the [questions](docs/QUESTIONS.md), with the versions involved |
| [docs/experiments/](docs/experiments/README.md) | One page per experiment: commands, versions, date, results |
| [docs/RETEST-PLAN.md](docs/RETEST-PLAN.md) | What to run again when a product or a version changes |
| [src/README.md](src/README.md) | The agents, the tool and the helper scripts |
| [AGENTS.md](AGENTS.md) | Conventions and known pitfalls, for contributors and coding agents |

### How it was validated

The sample grew out of a time-boxed spike. Each claim above comes from an experiment with its commands, versions and
date; [FINDINGS](docs/FINDINGS.md) answers the [questions](docs/QUESTIONS.md), and the [retest plan](docs/RETEST-PLAN.md)
lists what to run again when a product changes.

| # | Experiment | Result |
|---|---|---|
| [00](docs/experiments/00-environment.md) | Pre-flight | Checks for roles, providers, VM sizes, quota |
| [01](docs/experiments/01-quickstart.md) | Official quickstart | Works; what Foundry runs in the cluster |
| [02](docs/experiments/02-cluster-stop-start.md) | Cluster stop and start | New sessions after a restart |
| [03](docs/experiments/03-terraform.md) | Terraform and azd | The whole setup, no manual step |
| [04](docs/experiments/04-managed-comparison.md) | Managed hosting next to the cluster | One switch; capacity of a sandbox node |
| [05](docs/experiments/05-identity-telemetry.md) | Identity and telemetry | Agent identity; one trace end to end |
| [06](docs/experiments/06-private-mcp-egress.md) | Private MCP tool and egress rules | Private path; Audit and Enforce |
| [07](docs/experiments/07-agent-to-agent.md) | Agent to agent, Responses endpoint | Works with the platform's call ID header |
| [08](docs/experiments/08-a2a.md) | Agent to agent, A2A | Works with Foundry Agent Consumer |
| [09](docs/experiments/09-autoscaler.md) | Sandbox pool autoscaler | A second node for pending sessions |

CI ([.github/workflows/ci.yml](.github/workflows/ci.yml)) runs offline on every push: ruff, `terraform fmt`, `validate`
(no backend) and the modules' mock-provider tests, shellcheck.

## Versions and preview notes

- Hosting on your own AKS cluster is in [preview](https://learn.microsoft.com/azure/foundry/agents/quickstarts/quickstart-hosted-agent-own-aks); azd needs `AZD_ALPHA_ENABLE_AGENTS_BYO_AKS=true`.
- A2A passthrough to a hosted agent is in [preview](https://learn.microsoft.com/azure/foundry/agents/concepts/hosted-agents); azd needs `AZD_ALPHA_ENABLE_AGENTS_A2A=true`.
- `agent-framework-foundry-hosting` and `azure-ai-agentserver-a2a` are pre-release packages, pinned in the lock and
  requirements files.
- Tested in `westus2`. The VM sizes, the model's quota and the preview's availability depend on your subscription and
  region: run the pre-flight checks of [00](docs/experiments/00-environment.md) first.
- Not tested here: A2A and private networking on managed hosting, and the autoscaler at its maximum node count.

## Clean up

```bash
azd down --force --purge
```

The predown hook deletes the resource group; `--purge` purges the soft-deleted Foundry account and Key Vault.

## Cost

The cluster is what costs while the sample is deployed, whatever the load. Linux pay-as-you-go retail prices in West US 2
([Azure Retail Prices API](https://learn.microsoft.com/rest/api/cost-management/retail-prices/azure-retail-prices)),
checked on 2026-12-19:

| Item | Size | Per hour | Per day | Per month (730 h) |
|---|---|---|---|---|
| System pool | 1 × `Standard_D4ds_v5` | $0.226 | $5.42 | $165 |
| Sandbox pool, at its minimum | 1 × `Standard_D8as_v5` | $0.344 | $8.26 | $251 |
| **Cluster compute** | | **$0.570** | **$13.68** | **$416** |

- Each extra sandbox node, while the autoscaler keeps it: $0.344 per hour.
- The AKS Free tier has no cluster management fee.
- By use, not measured here: Foundry's charges for the AKS option and the model's tokens
  ([pricing](https://azure.microsoft.com/pricing/details/foundry-agent-service/)), Functions Flex Consumption, Container Registry, storage and Application Insights.
- Run `azd down --force --purge` when you are done; the cluster is the main cost.
