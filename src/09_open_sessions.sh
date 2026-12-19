#!/usr/bin/env bash
# Opens N new order-desk sessions at once (one A2A SendMessage each, no model call) and prints each HTTP status and
# answer, to fill the sandbox pool and watch the cluster autoscaler (docs/experiments/09-autoscaler.md).
# Usage: src/09_open_sessions.sh <number of sessions>
set -euo pipefail

session_count="${1:?number of sessions}"
project_endpoint="$(azd env get-value AZURE_AI_PROJECT_ENDPOINT)"
a2a_url="${project_endpoint}/agents/order-desk/endpoint/protocols/a2a"
token="$(az account get-access-token --resource https://ai.azure.com --query accessToken -o tsv)"

send_message() {
  local number="$1"
  local body
  body="{\"jsonrpc\":\"2.0\",\"id\":\"$number\",\"method\":\"SendMessage\",\"params\":{\"message\":{\"messageId\":\"m-$number-$RANDOM\",\"role\":\"ROLE_USER\",\"parts\":[{\"text\":\"reference code of order 42\"}]},\"configuration\":{\"returnImmediately\":false}}}"
  local result
  result="$(curl -s -m 300 -o "/tmp/session-$number.json" -w '%{http_code} %{time_total}' -X POST "$a2a_url" \
    -H "Authorization: Bearer $token" -H 'Content-Type: application/json' -H 'A2A-Version: 1.0' -d "$body")"
  echo "$(date -u +%T) session $number: HTTP $result $(grep -o -E 'PELICAN-4410|"code":[^,]*|aks_quota_exceeded' "/tmp/session-$number.json" | head -1)"
}

for number in $(seq 1 "$session_count"); do
  send_message "$number" &
done
wait
