# 03 — The same setup with azd and Terraform

**Date:** 2026-12-17 · **Answers:** Q2, Q1 (more samples), Q5 (operations) · **Versions:** azd 1.40.0,
`azure.ai.agents` 1.3.1, Terraform 1.15.8, azurerm ~> 4.81, azapi 2.14.0, AKS (region default, 1.36), Foundry
`Microsoft.CognitiveServices` API `2026-07-15-preview`, extension `foundry-hosted-agents-…` (auto-upgrade on)

## Goal

Rebuild the quickstart ([01](01-quickstart.md)) from this repository with **azd and Terraform**: Terraform for the
cluster, the supporting resources and the Foundry account with its AKS hosting configuration; azd for the agent.
Confirmed if `azd provision` (Terraform) then `azd deploy` produce an agent that answers through Foundry and keeps its
session context, with no manual step.

## Setup

- What azd's `microsoft.foundry` provider creates, read from the quickstart's ARM deployment history
  (`az deployment group export`): the account at API `2026-07-15-preview` with one property,
  `agentHostingConfigurations`, a project, the model, a registry and its project connection, the snapshot storage,
  two identities and five role assignments. The roles match
  [Manually prepare resources](https://learn.microsoft.com/azure/foundry/agents/how-to/manually-prepare-hosted-agent-own-aks-resources).
- [azure.ai.projects README](https://github.com/Azure/azure-dev/blob/main/cli/azd/extensions/azure.ai.projects/README.md)
  (read 2026-12-17): for AKS hosting, azd provisions through `microsoft.foundry` and exports Bicep. The Terraform here
  is written by hand.
- [azurerm 4.x](https://github.com/hashicorp/terraform-provider-azurerm/blob/main/CHANGELOG-v4.md) supports
  `workload_runtime = "KataVmIsolation"` on node pools; azapi is needed only for the preview Foundry resources.
- New resource group in westus2, next to the quickstart; azd environment `byoaks-tf`.

## Steps

1. [infra/aks.tf](../../infra/aks.tf): AKS (Azure CNI Overlay, network policy, Entra ID with Azure RBAC, OIDC and
   workload identity, NodeImage channel), system pool `Standard_D4ds_v5`, sandbox pool `Standard_D8as_v5` (Azure Linux,
   `KataVmIsolation`, label `agents.ai.azure.com/sandbox-node=true`), AKS RBAC Reader for the deployer.
2. [infra/foundry.tf](../../infra/foundry.tf): hosting and workload identities, snapshot storage, the five roles, a 60 s
   wait for role propagation, then (azapi) the account with `agentHostingConfigurations`, the project, `gpt-oss-120b`,
   ACR (AcrPull for the kubelet identity) with its project connection, and an Application Insights connection (with local authentication enabled: [05](05-identity-telemetry.md)).
   Outputs use the provider's names (`AZURE_AI_PROJECT_ID`, `AZURE_CONTAINER_REGISTRY_ENDPOINT`, …).
3. [azure.yaml](../../azure.yaml): `infra.provider: terraform`; one `azure.ai.agent` service (the quickstart's agent,
   copied to `src/agents/basic-responses`), no `azure.ai.project` service.
4. [postdeploy hook](../../infra/hooks/postdeploy/10-grant-agent-model-access.sh): grants the agent's instance
   identity **Cognitive Services OpenAI User** on the account (the quickstart's manual step).
5. `azd hooks run preprovision`, `azd provision --preview`, `azd provision`, `azd deploy`; three new sessions with two
   turns each; then `az aks stop` / `az aks start` and the old and new sessions again.

## Result

| Step | Outcome | Time |
|---|---|---|
| `azd provision --preview` | 23 to add, 0 to change, 0 to destroy | — |
| `azd provision`, first run | 20 of 23 created: AKS 5 min 47 s, sandbox pool 1 min 32 s, **account with AKS hosting 5 min 10 s**; the project, created in parallel with the model deployment, got HTTP 409 `RequestConflict` (the account takes one change at a time) | 14 min |
| Fix and second run | Model deployment made to wait for the project; `upgrade_settings` declared (AKS defaults showed as drift); plan 3 to add; succeeded | 1 min 18 s |
| Foundry extension | Installed by Foundry on the cluster: `foundry-hosted-agents-…`, `Succeeded` | — |
| `azd deploy` | Remote build, agent version 1 active; the postdeploy hook granted the model role | 2 min |

| Session | Turn 1, new session (cold): headers = infra + container | Turn 2 (warm): headers |
|---|---|---|
| TULIP | 13.3 s = infra 10.2 s + container 2.7 s | 0.45 s |
| CEDAR | 9.2 s = infra 8.7 s + container 0.3 s | 0.43 s |
| MAPLE | 9.7 s = infra 8.8 s + container 0.8 s | 0.43 s |

Every turn 2 returned the session's word. After `az aks stop` (1 min 38 s) and `az aks start` (4 min 43 s), TULIP did
not continue (HTTP 503) and a new session worked, as in [02](02-cluster-stop-start.md).

## Conclusion

- **Q2: yes.** azd with Terraform reproduces the BYO-AKS setup with no manual step, in about 16 min of provisioning and
  2 min of deployment. The Terraform is written by hand and follows a preview API (`2026-07-15-preview`, through azapi
  with schema validation off): retest it when the API version changes. azd's
  `azure.ai.agent` service deploys on Terraform outputs alone; azd's preview flag
  (`AZD_ALPHA_ENABLE_AGENTS_BYO_AKS=true`) was set in the shell throughout and was not tested without it.
- Two Terraform-specific fixes: serialize changes on the Foundry account (project before model deployment), and
  declare AKS's `upgrade_settings` to keep the plan empty.
- Latency on this stack matches [01](01-quickstart.md): infra 8.7–10.2 s for a new session, warm turns 0.43–0.45 s of
  platform time (five cold and five warm samples across 01–03).
- After a stop and start, use new sessions on this stack too: see [02](02-cluster-stop-start.md).
- Not shown: `terraform destroy` / `azd down` of the hosting configuration (what happens to the extension), and
  upgrading the API version.
