#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=.claude/scripts/common.sh
source "${SCRIPT_DIR}/common.sh"

require_jq
PROJECT_DIR="$(project_dir)"

command=""
timeout_seconds=600
output_json="$(last_run_file)"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --command)
            command="${2:-}"
            shift 2
            ;;
        --timeout)
            timeout_seconds="${2:-}"
            shift 2
            ;;
        --output-json)
            output_json="${2:-}"
            shift 2
            ;;
        *)
            echo "unknown argument: $1" >&2
            exit 1
            ;;
    esac
done

if [[ -z "$command" ]]; then
    echo "--command is required" >&2
    exit 1
fi

mkdir -p "$(dirname "$output_json")"

stdout_file="$(mktemp)"
stderr_file="$(mktemp)"
combined_file="$(mktemp)"

cleanup() {
    rm -f "$stdout_file" "$stderr_file" "$combined_file"
}
trap cleanup EXIT

start_ns="$(date +%s%N)"
exit_code=0
timed_out=false

if command -v timeout >/dev/null 2>&1; then
    set +e
    (
        cd "$PROJECT_DIR"
        timeout --signal=TERM "${timeout_seconds}s" bash -lc "$command"
    ) >"$stdout_file" 2>"$stderr_file"
    exit_code=$?
    set -e
    if [[ "$exit_code" -eq 124 ]]; then
        timed_out=true
    fi
else
    set +e
    (
        cd "$PROJECT_DIR"
        bash -lc "$command"
    ) >"$stdout_file" 2>"$stderr_file"
    exit_code=$?
    set -e
fi

end_ns="$(date +%s%N)"
duration="$(awk -v s="$start_ns" -v e="$end_ns" 'BEGIN { printf "%.3f", (e - s) / 1000000000 }')"

cat "$stdout_file" "$stderr_file" > "$combined_file"
tail_output="$(tail -n 80 "$combined_file" 2>/dev/null || true)"

metrics_json="$(
    awk '
        /^METRIC[[:space:]]+/ {
            line=$0
            sub(/^METRIC[[:space:]]+/, "", line)
            split(line, parts, "=")
            if (parts[1] != "" && parts[2] ~ /^-?[0-9]+(\.[0-9]+)?$/) {
                print parts[1] "\t" parts[2]
            }
        }
    ' "$stdout_file" \
    | jq -Rn '
        reduce inputs as $line ({};
            ($line | split("\t")) as $parts
            | . + { ($parts[0]): ($parts[1] | tonumber) }
        )
    '
)"

passed=false
crashed=true
if [[ "$exit_code" -eq 0 && "$timed_out" == "false" ]]; then
    passed=true
    crashed=false
fi

jq -n \
    --arg command "$command" \
    --argjson exitCode "$exit_code" \
    --argjson durationSeconds "$duration" \
    --argjson passed "$passed" \
    --argjson crashed "$crashed" \
    --argjson timedOut "$timed_out" \
    --arg tailOutput "$tail_output" \
    --argjson metrics "$metrics_json" \
    '{
      command: $command,
      exitCode: $exitCode,
      durationSeconds: $durationSeconds,
      passed: $passed,
      crashed: $crashed,
      timedOut: $timedOut,
      tailOutput: $tailOutput,
      metrics: $metrics
    }' > "$output_json"

if [[ "$timed_out" == "true" ]]; then
    printf 'TIMEOUT after %ss\n' "$duration"
elif [[ "$passed" == "true" ]]; then
    printf 'PASSED in %ss\n' "$duration"
else
    printf 'FAILED (exit %s) in %ss\n' "$exit_code" "$duration"
fi

printf 'run_json: %s\n' "$output_json"
printf '%s\n' "$tail_output"
