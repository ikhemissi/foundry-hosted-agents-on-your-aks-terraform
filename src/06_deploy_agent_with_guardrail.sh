#!/usr/bin/env bash
# Deploys the agent with its guardrail (RAI policy) attached: policies[].raiPolicyName takes the full resource ID as
# written (azure.ai.agents 1.3.1), and the full ID holds the subscription ID, which must not be committed.
# Writes the ID into azure.yaml for this one deploy and always restores the file.
# Usage: src/06_deploy_agent_with_guardrail.sh <azd environment>
set -euo pipefail

environment="${1:?azd environment}"
cd "$(dirname "${BASH_SOURCE[0]}")/.."

azd env select "$environment" > /dev/null
rai_policy_id="$(azd env get-value RAI_POLICY_ID)"

backup="$(mktemp)"
cp azure.yaml "$backup"
trap 'cp "$backup" azure.yaml; rm -f "$backup"' EXIT

sed -i "s#raiPolicyName: \${RAI_POLICY_ID}#raiPolicyName: ${rai_policy_id}#" azure.yaml
azd deploy basic-responses --no-prompt
