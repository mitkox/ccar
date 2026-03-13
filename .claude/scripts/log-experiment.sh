#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=.claude/scripts/common.sh
source "${SCRIPT_DIR}/common.sh"

require_jq
PROJECT_DIR="$(project_dir)"

status=""
description=""
run_file="$(last_run_file)"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --status)
            status="${2:-}"
            shift 2
            ;;
        --description)
            description="${2:-}"
            shift 2
            ;;
        --run-file)
            run_file="${2:-}"
            shift 2
            ;;
        *)
            echo "unknown argument: $1" >&2
            exit 1
            ;;
    esac
done

if [[ "$status" != "keep" && "$status" != "discard" && "$status" != "crash" ]]; then
    echo "--status must be keep, discard, or crash" >&2
    exit 1
fi

if [[ -z "$description" ]]; then
    echo "--description is required" >&2
    exit 1
fi

jsonl="$(jsonl_file)"
if [[ ! -f "$jsonl" ]]; then
    echo "autoresearch.jsonl has not been initialized" >&2
    exit 1
fi

if [[ ! -f "$run_file" ]]; then
    echo "run file not found: $run_file" >&2
    exit 1
fi

summary_json="$("${SCRIPT_DIR}/summarize-session.sh" --json)"
metric_name="$(printf '%s' "$summary_json" | jq -r '.metricName // "metric"')"
metric_unit="$(printf '%s' "$summary_json" | jq -r '.metricUnit // ""')"
segment="$(printf '%s' "$summary_json" | jq -r '.segment // 0')"
run_number="$(printf '%s' "$summary_json" | jq -r '.totalRuns // 0')"
run_number=$((run_number + 1))

primary_metric="$(jq -r --arg name "$metric_name" '.metrics[$name] // empty' "$run_file")"
if [[ -z "$primary_metric" ]]; then
    if [[ "$status" == "crash" ]]; then
        primary_metric="0"
    else
        echo "run file does not contain primary metric '${metric_name}'" >&2
        exit 1
    fi
fi

secondary_metrics="$(jq --arg name "$metric_name" '.metrics // {} | del(.[$name])' "$run_file")"
run_command="$(jq -r '.command' "$run_file")"
exit_code="$(jq -r '.exitCode' "$run_file")"
duration_seconds="$(jq -r '.durationSeconds' "$run_file")"
passed="$(jq -r '.passed' "$run_file")"
timed_out="$(jq -r '.timedOut' "$run_file")"

commit_before="$(current_commit_short)"
commit="$commit_before"
git_note="git unavailable"

if [[ "$status" == "keep" ]]; then
    if is_git_repo; then
        trailer="$(jq -nc \
            --arg status "$status" \
            --arg metricName "$metric_name" \
            --argjson metric "$primary_metric" \
            --argjson metrics "$secondary_metrics" \
            '{status: $status} + {($metricName): $metric} + $metrics')"
        commit_msg="${description}

Result: ${trailer}"

        git -C "$PROJECT_DIR" add -A
        if git -C "$PROJECT_DIR" diff --cached --quiet; then
            git_note="nothing to commit"
        else
            git -C "$PROJECT_DIR" commit -m "$commit_msg" >/tmp/ccar-autoresearch-git-commit.log 2>&1 || true
            if [[ -s /tmp/ccar-autoresearch-git-commit.log ]]; then
                git_note="$(head -n 1 /tmp/ccar-autoresearch-git-commit.log)"
            else
                git_note="committed"
            fi
            rm -f /tmp/ccar-autoresearch-git-commit.log
            commit="$(current_commit_short)"
        fi
    fi
else
    restore_experiment_changes
    git_note="changes reverted except autoresearch session files"
    commit="$(current_commit_short)"
fi

entry="$(jq -nc \
    --argjson run "$run_number" \
    --arg commit "$commit" \
    --argjson metric "$primary_metric" \
    --argjson metrics "$secondary_metrics" \
    --arg status "$status" \
    --arg description "$description" \
    --argjson timestamp "$(date +%s%3N)" \
    --argjson segment "$segment" \
    --arg command "$run_command" \
    --argjson exitCode "$exit_code" \
    --argjson durationSeconds "$duration_seconds" \
    --argjson passed "$passed" \
    --argjson timedOut "$timed_out" \
    '{
      run: $run,
      commit: $commit,
      metric: $metric,
      metrics: $metrics,
      status: $status,
      description: $description,
      timestamp: $timestamp,
      segment: $segment,
      command: $command,
      exitCode: $exitCode,
      durationSeconds: $durationSeconds,
      passed: $passed,
      timedOut: $timedOut
    }')"

printf '%s\n' "$entry" >> "$jsonl"

new_summary="$("${SCRIPT_DIR}/summarize-session.sh" --json)"
baseline="$(printf '%s' "$new_summary" | jq -r '.baselineMetric // "null"')"
best_metric="$(printf '%s' "$new_summary" | jq -r '.bestMetric // "null"')"
compact="$("${SCRIPT_DIR}/summarize-session.sh" --compact)"

printf 'logged #%s: %s\n' "$run_number" "$description"
printf 'primary metric: %s%s\n' "$primary_metric" "$metric_unit"
printf 'baseline: %s%s\n' "$baseline" "$metric_unit"
printf 'best: %s%s\n' "$best_metric" "$metric_unit"
printf 'git: %s\n' "$git_note"
printf '%s\n' "$compact"
