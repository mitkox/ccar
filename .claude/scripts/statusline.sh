#!/usr/bin/env bash

set -euo pipefail

payload="$(cat)"
project_dir="$(printf '%s' "$payload" | jq -r '.workspace.project_dir // empty')"
if [[ -z "$project_dir" ]]; then
    exit 0
fi

summary_script="${project_dir}/.claude/scripts/summarize-session.sh"
loop_file="${project_dir}/.claude/autoresearch-loop.local.md"

if [[ ! -x "$summary_script" ]]; then
    exit 0
fi

summary="$("$summary_script" --compact 2>/dev/null || true)"
if [[ -z "$summary" || "$summary" == "no autoresearch session" ]]; then
    exit 0
fi

if [[ -f "$loop_file" ]]; then
    printf 'ACTIVE | %s\n' "$summary"
else
    printf '%s\n' "$summary"
fi
