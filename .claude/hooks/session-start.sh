#!/usr/bin/env bash

set -euo pipefail

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(pwd)}"
SUMMARY_SCRIPT="${PROJECT_DIR}/.claude/scripts/summarize-session.sh"
LOOP_FILE="${PROJECT_DIR}/.claude/autoresearch-loop.local.md"
SESSION_FILE="${PROJECT_DIR}/autoresearch.md"
IDEAS_FILE="${PROJECT_DIR}/autoresearch.ideas.md"

escape_for_json() {
    local value="$1"
    value="${value//\\/\\\\}"
    value="${value//\"/\\\"}"
    value="${value//$'\n'/\\n}"
    value="${value//$'\r'/\\r}"
    value="${value//$'\t'/\\t}"
    printf '%s' "$value"
}

if [[ ! -f "$SESSION_FILE" ]]; then
    exit 0
fi

summary=""
if [[ -x "$SUMMARY_SCRIPT" ]]; then
    summary="$("$SUMMARY_SCRIPT" --compact 2>/dev/null || true)"
fi

extra="## Autoresearch Mode
An autoresearch session exists in this project.

- Read \`autoresearch.md\` at session start and after compaction.
- Use \`autoresearch.sh\` as the benchmark harness.
- Use \`.claude/scripts/init-experiment.sh\`, \`.claude/scripts/run-experiment.sh\`, and \`.claude/scripts/log-experiment.sh\` instead of ad-hoc bookkeeping.
- Preserve and update \`autoresearch.jsonl\`, \`autoresearch.md\`, and \`autoresearch.ideas.md\`.
- The primary metric decides keep vs discard unless a change is clearly simpler at equal performance.
- Stay local and use the currently configured Claude Code model routing only."

if [[ -n "$summary" ]]; then
    extra="${extra}

Current status: ${summary}"
fi

if [[ -f "$LOOP_FILE" ]]; then
    extra="${extra}

An active autoresearch loop is armed for this session. If you try to stop, the Stop hook will continue the loop until the state file is removed or the iteration cap is hit."
fi

if [[ -f "$IDEAS_FILE" ]]; then
    extra="${extra}

Review \`autoresearch.ideas.md\` for deferred promising ideas before repeating failed directions."
fi

escaped="$(escape_for_json "$extra")"

cat <<EOF
{
  "hookSpecificOutput": {
    "hookEventName": "SessionStart",
    "additionalContext": "${escaped}"
  }
}
EOF
