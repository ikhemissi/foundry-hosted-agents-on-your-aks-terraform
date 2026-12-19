# Experiment code

One script per experiment when code helps, named after it (`03_call_with_obo.py`). Settings come from `.env` (git-ignored) or the environment; identities from `DefaultAzureCredential` (your Azure CLI sign-in locally).

`agents/basic-responses/`: the hosted agent that azd deploys (service `basic-responses` in `azure.yaml`), copied
unchanged from the BYO-AKS quickstart sample
([Azure-Samples/foundry-hosted-agents-on-your-aks](https://github.com/Azure-Samples/foundry-hosted-agents-on-your-aks),
MIT, commit `80fc99c`), plus an optional MCP tool for experiment 06.

`agents/order-desk/`: the A2A order desk of experiment 08 (service `order-desk`).

`tools/private-mcp/`: the private MCP tool of experiment 06 (Azure Functions, service `private-mcp`).

Scripts: `04_compare_latency.sh` (cold and warm turns on several environments), `06_deploy_agent_with_guardrail.sh`
(deploys the order assistant with its RAI policy), `09_open_sessions.sh` (N concurrent new order-desk sessions).
