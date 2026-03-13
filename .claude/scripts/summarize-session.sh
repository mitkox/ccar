#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=.claude/scripts/common.sh
source "${SCRIPT_DIR}/common.sh"

require_jq

format="text"
if [[ "${1:-}" == "--json" ]]; then
    format="json"
elif [[ "${1:-}" == "--compact" ]]; then
    format="compact"
fi

jsonl="$(jsonl_file)"
if [[ ! -f "$jsonl" ]] || [[ ! -s "$jsonl" ]]; then
    case "$format" in
        json)
            printf '{"active":false,"totalRuns":0,"segmentRuns":0,"segment":0,"metricName":"metric","metricUnit":"","direction":"lower"}\n'
            ;;
        compact)
            printf 'no autoresearch session\n'
            ;;
        *)
            printf 'No autoresearch session\n'
            ;;
    esac
    exit 0
fi

summary="$(
    jq -s '
        def better($direction; $candidate; $best):
            if $best == null then true
            elif $direction == "higher" then ($candidate > $best)
            else ($candidate < $best)
            end;
        def segments:
            reduce .[] as $item (
                {segments: []};
                if ($item.type // "") == "config" then
                    .segments += [{
                        config: {
                            name: ($item.name // null),
                            metricName: ($item.metricName // "metric"),
                            metricUnit: ($item.metricUnit // ""),
                            bestDirection: ($item.bestDirection // "lower")
                        },
                        runs: []
                    }]
                else
                    if (.segments | length) == 0 then
                        .segments += [{
                            config: {
                                name: null,
                                metricName: "metric",
                                metricUnit: "",
                                bestDirection: "lower"
                            },
                            runs: [$item]
                        }]
                    else
                        .segments[-1].runs += [$item]
                    end
                end
            ) | .segments;
        segments as $segments
        | if ($segments | length) == 0 then
            {
                active: false,
                totalRuns: 0,
                segmentRuns: 0,
                segment: 0,
                metricName: "metric",
                metricUnit: "",
                direction: "lower"
            }
          else
            ($segments[-1]) as $current
            | ($current.config.bestDirection // "lower") as $direction
            | ($current.runs[0].metric // null) as $baseline
            | (
                reduce range(0; ($current.runs | length)) as $i (
                    {bestMetric: null, bestRun: null};
                    ($current.runs[$i]) as $run
                    | if $run.status == "keep" and ($run.metric | type) == "number" and ($run.metric != 0) then
                        if better($direction; $run.metric; .bestMetric) then
                            .bestMetric = $run.metric | .bestRun = ($i + 1)
                        else
                            .
                        end
                      else
                        .
                      end
                )
              ) as $best
            | {
                active: true,
                name: $current.config.name,
                totalRuns: ([ $segments[].runs[] ] | length),
                segmentRuns: ($current.runs | length),
                segment: (($segments | length) - 1),
                kept: ($current.runs | map(select(.status == "keep")) | length),
                discarded: ($current.runs | map(select(.status == "discard")) | length),
                crashed: ($current.runs | map(select(.status == "crash")) | length),
                baselineMetric: $baseline,
                bestMetric: ($best.bestMetric // $baseline),
                bestRun: $best.bestRun,
                metricName: $current.config.metricName,
                metricUnit: $current.config.metricUnit,
                direction: $direction
            }
          end
    ' "$jsonl"
)"

if [[ "$format" == "json" ]]; then
    printf '%s\n' "$summary"
    exit 0
fi

name="$(printf '%s' "$summary" | jq -r '.name // empty')"
metric_name="$(printf '%s' "$summary" | jq -r '.metricName')"
metric_unit="$(printf '%s' "$summary" | jq -r '.metricUnit')"
total_runs="$(printf '%s' "$summary" | jq -r '.totalRuns')"
segment_runs="$(printf '%s' "$summary" | jq -r '.segmentRuns')"
kept="$(printf '%s' "$summary" | jq -r '.kept // 0')"
discarded="$(printf '%s' "$summary" | jq -r '.discarded // 0')"
crashed="$(printf '%s' "$summary" | jq -r '.crashed // 0')"
baseline="$(printf '%s' "$summary" | jq -r '.baselineMetric // "n/a"')"
best="$(printf '%s' "$summary" | jq -r '.bestMetric // "n/a"')"
best_run="$(printf '%s' "$summary" | jq -r '.bestRun // "n/a"')"

compact="autoresearch ${segment_runs} runs ${kept} kept"
if [[ "$discarded" -gt 0 ]]; then
    compact="${compact} ${discarded} discarded"
fi
if [[ "$crashed" -gt 0 ]]; then
    compact="${compact} ${crashed} crashed"
fi
compact="${compact} | ${metric_name} baseline ${baseline}${metric_unit}"
compact="${compact} best ${best}${metric_unit}"
if [[ "$best_run" != "n/a" ]]; then
    compact="${compact} #${best_run}"
fi
if [[ -n "$name" ]]; then
    compact="${compact} | ${name}"
fi

if [[ "$format" == "compact" ]]; then
    printf '%s\n' "$compact"
    exit 0
fi

cat <<EOF
Autoresearch summary
name: ${name:-unnamed}
metric: ${metric_name} (${metric_unit:-unitless})
total runs: ${total_runs}
current segment runs: ${segment_runs}
kept: ${kept}
discarded: ${discarded}
crashed: ${crashed}
baseline: ${baseline}${metric_unit}
best: ${best}${metric_unit}
best run: ${best_run}
EOF
