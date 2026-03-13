#!/usr/bin/env bash

set -euo pipefail

PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(pwd)}"
STATE_FILE="${PROJECT_DIR}/.claude/autoresearch-loop.local.md"

if [[ ! -f "$STATE_FILE" ]]; then
    exit 0
fi

if ! command -v jq >/dev/null 2>&1; then
    echo "autoresearch stop hook requires jq" >&2
    exit 0
fi

HOOK_INPUT="$(cat)"

frontmatter() {
    sed -n '/^---$/,/^---$/{ /^---$/d; p; }' "$STATE_FILE"
}

STATE="$(frontmatter)"
ITERATION="$(printf '%s\n' "$STATE" | awk -F': *' '/^iteration:/{print $2; exit}')"
MAX_ITERATIONS="$(printf '%s\n' "$STATE" | awk -F': *' '/^max_iterations:/{print $2; exit}')"
STATE_SESSION="$(printf '%s\n' "$STATE" | awk -F': *' '/^session_id:/{print $2; exit}')"
HOOK_SESSION="$(printf '%s' "$HOOK_INPUT" | jq -r '.session_id // ""')"

if [[ -n "$STATE_SESSION" ]] && [[ "$STATE_SESSION" != "$HOOK_SESSION" ]]; then
    exit 0
fi

if [[ ! "$ITERATION" =~ ^[0-9]+$ ]]; then
    rm -f "$STATE_FILE"
    exit 0
fi

if [[ ! "$MAX_ITERATIONS" =~ ^[0-9]+$ ]]; then
    rm -f "$STATE_FILE"
    exit 0
fi

if [[ "$MAX_ITERATIONS" -gt 0 ]] && [[ "$ITERATION" -ge "$MAX_ITERATIONS" ]]; then
    echo "autoresearch loop reached max iterations (${MAX_ITERATIONS})"
    rm -f "$STATE_FILE"
    exit 0
fi

PROMPT_TEXT="$(awk '/^---$/{count++; next} count>=2{print}' "$STATE_FILE")"
if [[ -z "$PROMPT_TEXT" ]]; then
    rm -f "$STATE_FILE"
    exit 0
fi

NEXT_ITERATION=$((ITERATION + 1))
TMP_FILE="${STATE_FILE}.tmp.$$"
sed "s/^iteration: .*/iteration: ${NEXT_ITERATION}/" "$STATE_FILE" > "$TMP_FILE"
mv "$TMP_FILE" "$STATE_FILE"

SYSTEM_MESSAGE="autoresearch iteration ${NEXT_ITERATION}: continue the loop, log the result, and only stop if /cancel-autoresearch removes the state file or the iteration cap is reached."

jq -n \
  --arg prompt "$PROMPT_TEXT" \
  --arg msg "$SYSTEM_MESSAGE" \
  '{
    "decision": "block",
    "reason": $prompt,
    "systemMessage": $msg
  }'
