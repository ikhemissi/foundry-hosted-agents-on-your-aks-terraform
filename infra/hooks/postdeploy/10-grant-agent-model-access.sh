#!/usr/bin/env bash
# Grants each deployed hosted agent's instance identity the roles the agents extension does not assign; the identities
# exist only after azd deploy:
# - "Cognitive Services OpenAI User" on the Foundry account, for the model's chat completions (the quickstart's step,
#   https://learn.microsoft.com/azure/foundry/agents/quickstarts/quickstart-hosted-agent-own-aks#grant-model-access);
# - "Foundry Agent Consumer" on the project, to call another agent over A2A (docs/experiments/08-a2a.md,
#   https://learn.microsoft.com/azure/foundry/agents/how-to/host-agent-to-agent-server#prerequisites).
# Role assignments can take about 5 minutes to apply.
set -euo pipefail

account_id="$(azd env get-value AZURE_AI_ACCOUNT_ID)"
project_id="$(azd env get-value AZURE_AI_PROJECT_ID)"

# azd writes AGENT_<SERVICE>_INSTANCE_IDENTITY_PRINCIPAL_ID after each agent deployment.
principal_ids="$(azd env get-values | sed -n 's/^AGENT_.*_INSTANCE_IDENTITY_PRINCIPAL_ID="\(.*\)"$/\1/p')"
if [[ -z "$principal_ids" ]]; then
  echo "No agent instance identity in the azd environment yet; nothing to grant."
  exit 0
fi

grant() {
  local principal_id="$1" role="$2" scope="$3"
  echo "Granting $role to agent identity ${principal_id:0:8}…"
  az role assignment create \
    --assignee-object-id "$principal_id" \
    --assignee-principal-type ServicePrincipal \
    --role "$role" \
    --scope "$scope" \
    --output none
}

for principal_id in $principal_ids; do
  grant "$principal_id" "Cognitive Services OpenAI User" "$account_id"
  grant "$principal_id" "Foundry Agent Consumer" "$project_id"
done
