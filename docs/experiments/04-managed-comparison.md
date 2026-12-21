# 04 — Fully managed hosting next to our cluster: latency, cost, capacity and operations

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
2. `src/04_compare_latency.sh 10 docs/experiments/assets/04-latency.csv managed-wus byoaks-tf` (15:52–16:00 UTC,
   client: a laptop in Europe). The script runs `azd env select` before each call so
   that each call goes to the environment it names (`azd ai agent invoke` targets the selected environment with
   `azure.ai.agents` 1.3.1); check that a session pod appears on the cluster for each AKS call.
3. New sessions on the AKS stack until one is refused, to find the capacity of one sandbox node.
4. Requests on the sandbox node (`kubectl get pods -A`), prices from the
   [Retail Prices API](https://learn.microsoft.com/rest/api/cost-management/retail-prices/azure-retail-prices).

## Result

| Step | Managed (West US) | AKS (westus2, [03](03-terraform.md)) |
|---|---|---|
| `azd provision` | 4 min 14 s, 12 resources | about 16 min, 23 resources (cluster 5 min 47 s, account with hosting 5 min 10 s) |
| `azd deploy` | 2 min 5 s | 2 min |
| What to operate | The agent | The agent, the cluster (pools, upgrades, start/stop), the sandbox pool's capacity |

**Latency**, median [min–max], milliseconds, same agent and sandbox size (0.5 vCPU, 1 GiB), interleaved calls in the
same 8-minute window ([raw data](assets/04-latency.csv)); 10 sessions on managed hosting (West US), 8 on the cluster
(westus2; sessions 9 and 10 found the node full, see capacity below):

| | Managed (West US) | AKS (westus2) |
|---|---|---|
| New session: response headers | 3,858 [3,726–4,619] | 9,894 [9,064–10,257] |
| New session: infra / readiness / container | 990 / 2,370 / 342 | 9,322 / 18 / 336 |
| New session: client total | 5,249 | 11,612 |
| Next turn: response headers | 316 [275–614] | 486 [375–613] |
| Next turn: container | 198 | 286 |
| Next turn: client total | 2,002 | 2,725 |

"Infra" is the time to start the session's sandbox; on the cluster it includes scheduling and starting the Kata pod.
The cluster's figures match [01](01-quickstart.md) and [03](03-terraform.md) (infra 8.6–10.4 s on other days).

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

Retail prices, Linux pay-as-you-go, read 2026-12-17:

| Item | Price |
|---|---|
| Managed hosting: vCPU-hour / GiB-hour (West US) | $0.0994 / $0.0118, so $0.0615 per hour for one 0.5 vCPU, 1 GiB session, billed while it runs and until its idle timeout |
| AKS: system node `Standard_D4ds_v5` / sandbox node `Standard_D8as_v5` (westus2) | $0.226 / $0.344 per hour, always on: $0.57 per hour, about $13.7 a day, for the minimal cluster |
| Foundry meter "Hosted on AKS" (general purpose, westus2) | $0.0065 per hour; the unit it counts was not established in this test |

## Conclusion

- **One Terraform root and one `azure.yaml` serve both hostings**; the AKS option adds the cluster, two identities, a
  storage account and five roles.
- **Size the sandbox pool for your concurrency:** about 9 sessions of 0.5 vCPU per `Standard_D8as_v5` node after the
  platform's pods; beyond it, new sessions get HTTP 429 until sessions end or nodes are added (node count or cluster
  autoscaler).
- **New sessions start in about 4 s on managed hosting and about 10 s on the cluster** (response headers, medians),
  the difference being the sandbox start; next turns are close (0.32 s and 0.49 s). Measured from Europe, in two
  neighbouring US regions; measure your own region with the script.
- **Cost depends on steady concurrency** [Inference, from the prices above]: the minimal cluster costs $0.57 an hour
  whatever the load, the price of about 9 managed sessions running all the time, and its sandbox node holds 9. Each
  extra node costs $0.344 an hour for 9 more sessions ($0.038 per session-hour against $0.0615 managed). Not included:
  the "Hosted on AKS" meter, reservations or savings plans, and the effort of running the cluster.
- Not shown here: behaviour under sustained concurrent load; the autoscaler is covered in [09](09-autoscaler.md).
