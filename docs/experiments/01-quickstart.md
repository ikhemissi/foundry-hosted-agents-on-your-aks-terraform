# 01 — Official quickstart, unchanged

**Date:** 2026-12-15 · **Answers:** Q1 (baseline) · **Versions:** azd 1.40.0, `microsoft.foundry` 1.3.0,
`azure.ai.agents` 1.3.1, `aks-preview` 22.0.0b17, AKS 1.36.3, sample
[foundry-hosted-agents-on-your-aks](https://github.com/Azure-Samples/foundry-hosted-agents-on-your-aks) at `80fc99c`

## Goal

Run the [BYO-AKS quickstart](https://learn.microsoft.com/azure/foundry/agents/quickstarts/quickstart-hosted-agent-own-aks)
as published, to get a working baseline and first latency numbers. Confirmed if the agent answers through Foundry and
keeps the context of a session.

## Setup

The sample cloned outside this repository; region westus2 (see [00](00-environment.md)); resource group
`rg-byoaks-spike-wus2`.

## Steps

1. `provision_aks.sh` (preview, then `--apply`): AKS Standard 1.36.3, Azure CNI Overlay, network policy, Entra ID with
   Azure RBAC, OIDC and workload identity; system pool 1× `Standard_D4ds_v5`; sandbox pool 1× `Standard_D8as_v5`
   (Azure Linux, `KataVmIsolation`, label `agents.ai.azure.com/sandbox-node=true`).
2. `azd env new`, `azd env set AKS_RESOURCE_ID … AZURE_RESOURCE_GROUP … AZURE_SUBSCRIPTION_ID … AZURE_LOCATION westus2`,
   then `AZD_ALPHA_ENABLE_AGENTS_BYO_AKS=true azd provision` (in the foreground).
3. `azd deploy` (remote build in ACR).
4. Grant the agent's instance identity **Cognitive Services OpenAI User** on the Foundry account.
5. `azd ai agent doctor`, then `azd ai agent invoke --new-session "Remember the test word ORCHID…"` and
   `azd ai agent invoke "What test word did I ask you to remember?"`.

## Result

| Step | Outcome | Time |
|---|---|---|
| Cluster (`provision_aks.sh`) | `Succeeded`, after registering the public IP feature of [00](00-environment.md); a second run of the script reused the cluster | about 6 min after the feature registration |
| Sandbox pool | `Succeeded` | 2.5 min |
| `azd provision` (Foundry account, project, `gpt-oss-120b`, AKS hosting) | Succeeded: the subscription and region are enabled for the preview | 13.5 min |
| `azd deploy` | Agent version 1 active | 2 min |
| `azd ai agent doctor` | 12 passed, 0 failed, 3 skipped | — |
| Turn 1, new session (cold) | "Acknowledged: ORCHID." Client 15.0 s; response headers 13.1 s = preprocess 0.2 s, **infra 10.4 s**, readiness 0.03 s, container 2.4 s | — |
| Turn 2, same session (warm) | "ORCHID." Client 2.6 s; response headers 0.85 s = preprocess 0.26 s, container 0.59 s | — |

The Foundry Kubernetes extension is installed (`foundry-hosted-agents-…`, `Succeeded`, minor upgrades automatic).
With Azure RBAC on the cluster, Kubernetes reads need a Kubernetes role besides Owner on the subscription:
**Azure Kubernetes Service RBAC Reader** on the cluster for read-only checks.

## What runs in the cluster

Read-only look on 2026-12-16 with **Azure Kubernetes Service RBAC Reader** (extension images `0.20261210.1`). The role
reads namespaced objects and logs but not cluster-scoped ones (`nodes`, `runtimeclasses` are forbidden); node pools
come from `az aks nodepool list`.

| Namespace | What runs there |
|---|---|
| `foundry-system` | The extension's control plane: `foundry-controller` (2), `foundry-router` (3), `foundry-identity-proxy` (2), `foundry-certificate-manager` (2), `foundry-telemetry-controller` (2), `foundry-activity-service`; DaemonSets `foundry-egress-proxy`, `foundry-node-agent`, `foundry-system-log-collector`, `foundry-user-telemetry` |
| `foundry-<project>-<hash>` (one per Foundry project) | `foundry-project-…`: an OpenTelemetry collector for the project; `img-prewarm-…`: pulls the agent image ahead of sessions; `sbx-…`: one pod per session |

| Pool | Size | OS, runtime | Runs |
|---|---|---|---|
| `nodepool1` (System) | `Standard_D4ds_v5` | Ubuntu, `OCIContainer` | `kube-system` only (CoreDNS, metrics-server, konnectivity, workload identity webhook) |
| `sandbox` (User) | `Standard_D8as_v5` | Azure Linux, `KataVmIsolation`, label `agents.ai.azure.com/sandbox-node=true` | All of `foundry-system` and the project namespace |

A session pod (`sbx-…`) has `runtimeClassName: kata-vm-isolation`, the node selector
`agents.ai.azure.com/sandbox-node=true` + `kubernetes.azure.com/kata-vm-isolation=true`, the service account
`foundry-agent-sandbox`, label `agents.ai.azure.com/traffic-inspection: Partial`, and three containers:

| Container | Image | Requests / limits |
|---|---|---|
| `foundry-sandbox-agent` | `mcr.microsoft.com/foundryagent/kubernetes-extension/sandbox-agent` | 100m, 128Mi / 256Mi |
| `foundry-sandbox-ingress` (Envoy) | `…/sandbox-ingress` | 50m, 64Mi / 128Mi |
| `agent` (our image, from our ACR) | `…/agent-framework-agent-basic-responses-byoaks…` | 350m, 1Gi / 500m, 1Gi |

The session's HOME is a block volume served by the CSI driver `node.csi.agents.ai.azure.com`. The agent container
reports `azure-ai-agentserver-core/2.2.0`, `azure-ai-agentserver-responses/2.3.0`, Python 3.13, and sends telemetry to
the project collector (`…-otlp.foundry-system.svc.cluster.local:4318`); `appinsights_configured=False` in the
container itself.

## Conclusion

The documented path works in this subscription (with the public IP feature of [00](00-environment.md)). Observed on
2026-12-15: a new session's first request spent about 10 s starting the sandbox (infra); a warm request under 1 s of
platform time. Foundry's whole in-cluster
footprint runs on the Kata sandbox pool, so the system pool only carries AKS's own components: sizing the sandbox pool
must include about a dozen platform pods besides the sessions [Inference]. Hosting comparison: [04](04-managed-comparison.md).
