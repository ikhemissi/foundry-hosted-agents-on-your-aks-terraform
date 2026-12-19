# 09 — The sandbox pool's cluster autoscaler

**Date:** 2026-12-19 · **Answers:** Q5 (capacity) · **Versions:** AKS 1.36 (cluster autoscaler, default profile),
extension images `0.20261210.1` (preview), `azure-ai-agentserver-a2a` 1.0.0b1

## Goal

[04](04-managed-comparison.md) showed that one `Standard_D8as_v5` sandbox node holds about 9 sessions and that, with a
fixed pool, the next new session gets HTTP 429 before any pod is created. Show what happens with the cluster autoscaler
on the sandbox pool: whether Foundry creates the extra session pods, whether a node is added, how long the waiting
sessions take, and when the pool scales back. Confirmed if more sessions than one node holds all get an answer.

## Setup

- [infra/aks.tf](../../infra/aks.tf): sandbox pool with `auto_scaling_enabled = true`, `min_count = 1`,
  `max_count = AKS_SANDBOX_MAX_NODES` (3); autoscaler profile at AKS's defaults (`scale-down-unneeded-time` and
  `scale-down-delay-after-add` 10 min).
- The order desk of [08](08-a2a.md): 0.5 vCPU, 1 GiB per session, no model call, so the test measures the platform only.
- [src/09_open_sessions.sh](../../src/09_open_sessions.sh): N concurrent A2A `SendMessage` calls, each a new session.

## Steps

1. With one sandbox node and one session pod running, `src/09_open_sessions.sh 14` at 09:27:52 UTC.
2. Every 30 s: the pool's node count (`az aks nodepool show … --query count`) and the session pods' states
   (`kubectl get pods -l app.kubernetes.io/component=sandbox`).
3. After the sessions' idle timeout, the node count until the pool returns to one node.

## Result

| Time (UTC) | Nodes | Session pods | Calls |
|---|---|---|---|
| 09:27:51 | 1 | 8 pending (starting) | 14 sent |
| 09:28:26 | 2 (requested) | 10 running, 4 pending | 10 answered at 09:28:10, about 18 s each |
| 09:29:36 | 2 | 14 running | the 4 others answered, about 103 s each |
| 09:58:14 | 1 | 0 (sessions ended after their idle timeout) | — |

All 14 calls returned HTTP 200 with the order desk's answer. With the autoscaler, Foundry created all 14 session pods;
the 4 that did not fit waited as pending pods until the second node was ready. After the sessions ended, the second
node held only Foundry's DaemonSet pods (egress proxy, node agent, log collector, user telemetry), which do not block
scale-down, and the pool returned to one node about 30 minutes after the burst.

## Conclusion

- **Turn on the cluster autoscaler on the sandbox pool:** sessions beyond the current nodes wait as pending pods and are
  served when a node joins (about 1 min 45 s here), instead of being refused.
- **Set `max_count` from your peak concurrency** (about 9 sessions of 0.5 vCPU per `Standard_D8as_v5`), and expect extra
  nodes to stay for the sessions' idle timeout (default 15 min) plus the autoscaler's unneeded time (default 10 min).
- Not shown: the behaviour at `max_count` (refused or queued), a sustained load, and tuning the autoscaler profile.
