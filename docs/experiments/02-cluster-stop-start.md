# 02 — Cluster stopped and started: what happens to sessions

**Date:** 2026-12-16 and 2026-12-17 · **Answers:** Q1, Q5 (operations) · **Versions:** azd 1.40.0, `azure.ai.agents`
1.3.1, AKS 1.36.3, extension images `0.20261210.1` (preview)

## Goal

Clusters get stopped and started (cost-saving schedules, maintenance) and their nodes replaced. Observe how the agent
behaves while the cluster is stopped and whether sessions created before an `az aks stop` / `az aks start` continue
after it. Confirmed if a session created before the stop still answers with its context after the start.

## Setup

The deployment of [01](01-quickstart.md), with session A (the "ORCHID" session) created on 2026-12-15.

## Steps

1. Stop the cluster (`az aks stop`); while it is stopped, `azd ai agent invoke` on session A, then with `--new-session`.
2. `az aks start`, then session A again (same conversation, then `--new-conversation`), a new session B ("TULIP"),
   and a second turn on B.
3. `kubectl get pods,events` in the project namespace and the logs of A's sandbox pod.
4. The same stop and start on the stack of [03](03-terraform.md).

## Result

Observed on 2026-12-16 and 2026-12-17 with the versions above:

| Step | Outcome | Time |
|---|---|---|
| Invoke while stopped, session A | HTTP 500 `internal_error` | about 70 s |
| Invoke while stopped, new session | HTTP 500 `session_creation_failed` | about 70 s |
| `az aks start` | `Running`; the sandbox node is a new VM | about 6 min |
| Session A after the start (3 tries, same or new conversation) | HTTP 500 `internal_error` | — |
| New session B, turn 1 | "Acknowledged: TULIP." | — |
| Session B, turn 2 | "The test word was TULIP." | — |

In the cluster, A's sandbox pod was recreated on the new node; its events showed the session's HOME volume being
prepared again ("The sandbox HOME device could not be prepared" on the first attempt). On the stack of
[03](03-terraform.md) the result was the same: sessions from before the stop answered HTTP 503, new sessions worked.

## Conclusion

- **Plan for new sessions after a cluster stop and start:** in these tests, sessions created before the stop did not
  continue, while new sessions worked at once. Have clients start a new session when a call to an existing session
  fails, and treat node replacement (stop/start, node image upgrade, scale-in) the same way [Inference for upgrades
  and scale-in: only stop/start was tested].
- **Keep agent-hosting clusters out of automatic stop schedules**, or start them before use (about 6 minutes).
- Not shown: a node image upgrade, the loss of a single node, and whether an older session recovers after a longer
  wait (last try about 3 minutes after the start).
