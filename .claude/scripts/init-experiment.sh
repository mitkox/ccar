#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=.claude/scripts/common.sh
source "${SCRIPT_DIR}/common.sh"

require_jq

name=""
metric_name=""
metric_unit=""
direction="lower"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --name)
            name="${2:-}"
            shift 2
            ;;
        --metric-name)
            metric_name="${2:-}"
            shift 2
            ;;
        --metric-unit)
            metric_unit="${2:-}"
            shift 2
            ;;
        --direction)
            direction="${2:-}"
            shift 2
            ;;
        *)
            echo "unknown argument: $1" >&2
            exit 1
            ;;
    esac
done

if [[ -z "$name" || -z "$metric_name" ]]; then
    echo "--name and --metric-name are required" >&2
    exit 1
fi

if [[ "$direction" != "lower" && "$direction" != "higher" ]]; then
    echo "--direction must be lower or higher" >&2
    exit 1
fi

jsonl="$(jsonl_file)"
touch "$jsonl"

jq -nc \
    --arg name "$name" \
    --arg metricName "$metric_name" \
    --arg metricUnit "$metric_unit" \
    --arg bestDirection "$direction" \
    '{
      type: "config",
      name: $name,
      metricName: $metricName,
      metricUnit: $metricUnit,
      bestDirection: $bestDirection
    }' >> "$jsonl"
printf '\n' >> "$jsonl"

printf 'initialized autoresearch: %s (%s, %s is better)\n' "$name" "$metric_name" "$direction"
