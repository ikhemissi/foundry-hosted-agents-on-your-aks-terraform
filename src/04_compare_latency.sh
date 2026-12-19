#!/usr/bin/env bash
# Measures cold (new session) and warm (same session) latency of the same agent on several azd environments, interleaved,
# and appends one CSV row per turn: the platform's own breakdown as reported by `azd ai agent invoke`.
# Usage: src/04_compare_latency.sh <sessions per environment> <output.csv> <azd environment>...
set -euo pipefail

sessions_per_environment="${1:?number of sessions per environment}"
output_csv="${2:?output CSV path}"
shift 2
environments=("$@")
service="basic-responses"

[[ -f "$output_csv" ]] || echo "timestamp_utc,environment,session,turn,client_ms,headers_ms,preprocess_ms,infra_ms,readiness_ms,container_ms,answer_ok" > "$output_csv"

# Reads one invoke's output on stdin and prints "client,headers,preprocess,infra,readiness,container" in milliseconds.
extract_latencies() {
  python3 -c '
import re, sys
text = sys.stdin.read()
def number(pattern):
    match = re.search(pattern, text)
    return match.group(1) if match else ""
client_seconds = number(r"Client elapsed: ([0-9.]+)s")
client_ms = str(round(float(client_seconds) * 1000)) if client_seconds else ""
fields = [client_ms, number(r"response headers (\d+) ms"), number(r"preprocess (\d+) ms"),
          number(r"infra (\d+) ms"), number(r"readiness (\d+) ms"), number(r"container (\d+) ms")]
print(",".join(fields))'
}

invoke_turn() {
  local environment="$1" session_flag="$2" message="$3"
  # Agent commands target the selected environment (azure.ai.agents 1.3.1): select it before each call, and check
  # which endpoint is called (docs/experiments/04-managed-comparison.md).
  azd env select "$environment" > /dev/null
  # shellcheck disable=SC2086 # session_flag is empty or one flag
  timeout 300 azd ai agent invoke "$service" --no-prompt -t 240 $session_flag "$message" 2>&1 || true
}

for session_number in $(seq 1 "$sessions_per_environment"); do
  for environment in "${environments[@]}"; do
    test_word="WORD${session_number}X$RANDOM"
    cold_output="$(invoke_turn "$environment" --new-session "Remember the test word $test_word. Reply only: Acknowledged: $test_word.")"
    warm_output="$(invoke_turn "$environment" "" "What test word did I ask you to remember?")"
    answer_ok=$([[ "$warm_output" == *"$test_word"* ]] && echo true || echo false)
    now="$(date -u +%FT%TZ)"
    echo "$now,$environment,$session_number,cold,$(extract_latencies <<< "$cold_output"),$answer_ok" >> "$output_csv"
    echo "$now,$environment,$session_number,warm,$(extract_latencies <<< "$warm_output"),$answer_ok" >> "$output_csv"
    tail -n 2 "$output_csv"
  done
done
