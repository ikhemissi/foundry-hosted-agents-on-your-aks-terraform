# AGENTS.md — Foundry hosted agents on your own AKS

This repository is a **sample**: Foundry hosted agents on your own AKS cluster (preview), deployed with Terraform and
azd, with the experiments that validated it. Read [README.md](README.md) first.

## How the repository works

- **The sample:** `infra/` (one Terraform root), `azure.yaml` (azd services), `src/agents/` (the agents), `src/tools/`
  (the private MCP tool). The README's "Deploy" and "Try it" sections must keep working end to end.
- **Validation:** each claim in the README comes from an experiment, `docs/experiments/NN-<slug>.md` from
  [the template](docs/experiments/TEMPLATE.md), with the date and the versions involved; [docs/FINDINGS.md](docs/FINDINGS.md)
  answers the questions of [docs/QUESTIONS.md](docs/QUESTIONS.md). Add an experiment when a change adds a claim;
  number them in order and never renumber.
- **Retest plan:** [docs/RETEST-PLAN.md](docs/RETEST-PLAN.md) lists what to run again when a product or a version changes.
- **Neutral, dated statements:** describe what was observed, with the date and versions, as guidance; link the source of
  every product fact (feature, region, limit, version) and mark what was not checked as an assumption.
- **Keep the README's diagram and comparison table in step** with the infrastructure and the experiments.

## Rules

- **Never commit secrets**, keys, tokens, tenant or subscription IDs, or real user data. Use your own Entra identity (Azure CLI) and managed identities; local settings go to `.env` (git-ignored).
- **Generalize what you write:** the findings may be shared; customer, employer-internal and personal details stay out.
- Code stays readable by another developer: small scripts in `src/`, named after their experiment (`src/04_compare_latency.sh`), each with a one-line purpose at the top, explicit names, no clever tricks, settings from the environment.
- **Commits:** conventional commits (`docs(experiment): 03 …`, `feat(sample): …`), ending with the trailer `Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>`.

## Infrastructure

- **One Terraform root** (`infra/`, one state), one file per part of the architecture. The files from shared building blocks (`key-vault.tf`, `monitoring.tf`, `main.tf`, `providers.tf`, …), the modules in `infra/modules/` and the hook steps in `infra/hooks/<event>/` stay as they are, so that their improvements can be merged in later. Put the sample's own resources in a new file of `infra/` (calling a module of `infra/modules/` where one fits), its settings as variables mapped in `infra/main.tfvars.json`, its outputs as azd values, and its steps in `infra/hooks/<event>/NN-<name>.sh`.
- **Before every `azd provision`:** `azd provision --preview` (one plan for the whole root) and read it: only expected adds and changes, no unexpected destroy. Module tests: `terraform init -backend=false && terraform test` in `infra/modules/<module>`.

## Code humans can maintain

Everything here must be maintainable by human developers, whoever (or whatever) wrote it. A developer new to the project understands a module in minutes and changes it with confidence.

- **Simple and explicit over clever:** no metaprogramming, hidden magic or generic frameworks; an abstraction only when a second real use exists.
- **One role per unit:** a module states its role in one or two lines at the top; a function does one thing and fits on a screen (about 40 lines), otherwise split it into named steps.
- **Names carry meaning:** domain words, full words, booleans that read as questions; no single letters except short loop indices.
- **Flat control flow:** early returns, named intermediate values, no dense one-liners or formatter opt-outs.
- **Comments explain why** (the decision, the constraint, a link to the design or ADR), never what the code already says.
- **Consistency beats preference:** follow the patterns already in the repository before introducing a new one.
- **Few dependencies:** ask before adding one; prefer the standard library and what is already used.
- **Tests read as documentation:** named after the behaviour or spec scenario they check; arrange, act, assert.
- **Read your diff as a reviewer before calling a change done;** if a piece cannot be explained simply, rewrite it.

## Known pitfalls

- AKS found `Stopped`: a subscription schedule may stop clusters; `az aks start` (about 6 min), then use a new agent session.
- Storage `publicNetworkAccess` changed to `Disabled` (Terraform state unreachable): your subscription's policies may expect tags; set them in `RESOURCE_TAGS` (azd environment) before the first provision.
- `RequestConflict` (409) on a Foundry project or deployment: one change at a time per account; chain them with `depends_on`.
- Agent commands on several azd environments: run `azd env select <env>` before `azd ai agent invoke/show`, and check a session pod appears for AKS calls.
- HTTP 429 `aks_quota_exceeded` on a new session: the sandbox pool is full (about 9 sessions of 0.5 vCPU per `Standard_D8as_v5`); wait for idle sessions to end or add nodes.
- No hosted-agent telemetry in Application Insights: the exporters use the connection string; keep `local_authentication_enabled = true`.
- Message content in Application Insights: set `OTEL_INSTRUMENTATION_GENAI_CAPTURE_MESSAGE_CONTENT` as needed (`azure-ai-agentserver-core` default `true`).
- Agent deploy "RAI policy name must be a fully qualified … ARM resource ID": `raiPolicyName` takes the full ID as written; deploy with `src/06_deploy_agent_with_guardrail.sh <env>`.
- Model call 403 `egress_policy_denied` under an egress allow list: allow the account's `/openai/*` path; Foundry's rules cover `/api/projects/...`.
- Flex Consumption MCP server 502, `No module named …`: set `PYTHONPATH` to `.python_packages/lib/site-packages`; a private endpoint also switches public access off (SCM deploy 403).
- Agent-to-agent call answered "Foundry hosted requests require a trusted user ID and call ID": forward `get_request_context().platform_headers()` on the call.
- Agent deploy "Environment variable … is reserved": `AGENT_*` and `FOUNDRY_*` names are the platform's; pick another name.
- `kubectl get nodes` or `runtimeclasses` forbidden with AKS RBAC Reader: cluster-scoped reads need more; use `az aks nodepool list`.

Add a pitfall here every time something bites you, in one line: the symptom, then what to do.
