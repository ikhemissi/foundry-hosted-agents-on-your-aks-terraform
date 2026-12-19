# 00 — Environment

**Date:** 2026-12-15 · **Versions:** AKS 1.36.3 (available), Azure CLI with `aks-preview`, azd with `microsoft.foundry` (to pin in experiment 01)

## Goal

Record the environment every experiment runs in, so that results can be compared and retested, and check the
[BYO-AKS prerequisites](https://learn.microsoft.com/azure/foundry/agents/how-to/hosted-agent-own-aks-prerequisites)
before creating anything.

## Setup

| Item | Value |
|---|---|
| Region | westus2 (the region the documentation uses) |
| Identities | The operator (subscription Owner); Foundry creates a hosting identity, a workload identity and one instance identity per agent |
| Products and versions | Foundry hosted agents on your own AKS (preview), AKS Standard 1.36.3, model `gpt-oss-120b` (Global Standard) |

## Pre-flight

| Check | How | Result in westus2 |
|---|---|---|
| Role on the subscription (Owner, or Contributor and RBAC Administrator) | `az role assignment list --assignee <you>` | Owner |
| `Microsoft.KubernetesConfiguration` registered | `az provider show -n Microsoft.KubernetesConfiguration` | Registered during the pre-flight |
| AKS version offered | `az aks get-versions -l <region>` | 1.36.3 |
| VM sizes usable by the subscription: system pool `Standard_D4ds_v5`, sandbox pool `Standard_D8as_v5` | `az vm list-skus -l <region> --resource-type virtualMachines --all` (no `Location` restriction) | Yes |
| vCPU quota (DASv5, DDSv5) | `az vm list-usage -l <region>` | 100 each |
| `gpt-oss-120b` Global Standard quota | `az cognitiveservices usage list -l <region>` | 5,000 available |

Check VM size availability and quota per region before choosing one: availability differs between subscriptions and
regions.

## Result

The pre-flight passed in westus2. If your subscription has policies that modify public IP addresses (for example IP
tags), register `Microsoft.Network/AllowBringYourOwnPublicIpAddress`
(`az feature register --namespace Microsoft.Network --name AllowBringYourOwnPublicIpAddress`, then
`az provider register -n Microsoft.Network`) before creating the cluster, so that AKS can create its outbound public
IP. The Kata sandbox pool (`Standard_D8as_v5`, node image `AKSAzureLinux-V3katagen2-202612.10.0`) took 2.5 minutes.

Whether the subscription and region are enabled for the BYO-AKS preview is answered by the first `azd provision`
(experiment 01).
