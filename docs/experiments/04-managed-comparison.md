# 04 — Fully managed hosting next to our cluster: setup, capacity and operations

**Date:** 2026-12-17 · **Answers:** Q5 · **Versions:** azd 1.40.0, `azure.ai.agents` 1.3.1, Foundry API
`2026-07-15-preview`, extension images `0.20261210.1` (AKS side, preview), the infrastructure of [03](03-terraform.md)
with one switch added

## Goal

Run the same agent on Microsoft-managed hosting and on our AKS cluster, from the same code, and compare what each
takes to set up and run, the capacity of the cluster, and how the cost is built. Confirmed if one Terraform root and one
`azure.yaml` serve both.

## Setup

- One switch in the Terraform of [03](03-terraform.md): `agent_hosting` (`AGENT_HOSTING`), `"aks"` or `"managed"`.
  With `"managed"`, no cluster, no hosting or workload identity, no snapshot storage and no
  `agentHostingConfigurations`; the project identity gets AcrPull instead of the kubelet. `moved` blocks keep the
  existing AKS stack in place (its plan: 0 to add, 0 to change, 0 to destroy).
- Two azd environments, same `azure.yaml` and agent: `byoaks-tf` (AKS, westus2) and `managed-wus` (managed, West US,
  a [managed hosting region](https://learn.microsoft.com/azure/foundry/agents/concepts/hosted-agents#region-availability)
  with `gpt-oss-120b`).
- [src/04_compare_latency.sh](../../src/04_compare_latency.sh): new sessions and second turns on each environment,
  interleaved, with the breakdown that `azd ai agent invoke` reports, for measuring latency in your own region and
  window.

## Steps

1. `AGENT_HOSTING=managed` in a new azd environment, `azd provision --preview` (12 to add), `azd provision`,
   `azd deploy`.
2. `src/04_compare_latency.sh 10 <csv> managed-wus byoaks-tf`. The script runs `azd env select` before each call so
   that each call goes to the environment it names (`azd ai agent invoke` targets the selected environment with
   `azure.ai.agents` 1.3.1); check that a session pod appears on the cluster for each AKS call.
3. New sessions on the AKS stack until one is refused, to find the capacity of one sandbox node.
4. Requests on the sandbox node (`kubectl get pods -A`).

## Result

| Step | Managed (West US) | AKS (westus2, [03](03-terraform.md)) |
|---|---|---|
| `azd provision` | 4 min 14 s, 12 resources | about 16 min, 23 resources (cluster 5 min 47 s, account with hosting 5 min 10 s) |
| `azd deploy` | 2 min 5 s | 2 min |
| What to operate | The agent | The agent, the cluster (pools, upgrades, start/stop), the sandbox pool's capacity |

**Capacity of one sandbox node:** a `Standard_D8as_v5` node held 9 sessions of 0.5 vCPU, 1 GiB; the next new session
got HTTP 429 `aks_quota_exceeded` ("The AKS runtime does not have enough quota to provision the sandbox. Free runtime
capacity or increase the AKS quota, then try again") before any pod was created. Foundry's own pods use about
2.0 vCPU and 2.6 GiB of the node, AKS's about 1.2 vCPU and 1.3 GiB. Each session keeps its pod until its idle timeout
(default 15 min).

**Cost structure** ([Foundry Agent Service pricing](https://azure.microsoft.com/pricing/details/foundry-agent-service/),
[hosted agent costs](https://learn.microsoft.com/azure/foundry/agents/how-to/manage-hosted-agent-costs)): managed
hosting bills vCPU-hours and GiB-hours per session while it runs and until its idle timeout; on your own cluster, the
nodes bill at AKS prices whatever the load, and Foundry's pricing page lists the AKS option separately. Compare the
two with your expected concurrency and session length.

## Conclusion

- **One Terraform root and one `azure.yaml` serve both hostings**; the AKS option adds the cluster, two identities, a
  storage account and five roles.
- **Size the sandbox pool for your concurrency:** about 9 sessions of 0.5 vCPU per `Standard_D8as_v5` node after the
  platform's pods; beyond it, new sessions get HTTP 429 until sessions end or nodes are added (node count or cluster
  autoscaler).
- **Measure latency in your own region and window**, for both hostings at the same time, with the script; a cold start
  includes starting the session's sandbox.
- Not shown: behaviour under concurrent load and with the cluster autoscaler.
