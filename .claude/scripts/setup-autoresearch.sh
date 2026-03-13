#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=.claude/scripts/common.sh
source "${SCRIPT_DIR}/common.sh"

PROJECT_DIR="$(project_dir)"
STATE_FILE="$(loop_state_file)"

cancel=0
max_iterations=0
goal_parts=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        --cancel)
            cancel=1
            shift
            ;;
        --max-iterations)
            if [[ -z "${2:-}" ]] || [[ ! "${2}" =~ ^[0-9]+$ ]]; then
                echo "--max-iterations requires a non-negative integer" >&2
                exit 1
            fi
            max_iterations="$2"
            shift 2
            ;;
        *)
            goal_parts+=("$1")
            shift
            ;;
    esac
done

if [[ "$cancel" -eq 1 ]]; then
    rm -f "$STATE_FILE"
    echo "autoresearch loop cancelled"
    exit 0
fi

goal="${goal_parts[*]}"
if [[ -z "$goal" ]]; then
    echo "usage: setup-autoresearch.sh GOAL [--max-iterations N]" >&2
    exit 1
fi

mkdir -p "${PROJECT_DIR}/.claude"

if is_git_repo; then
    current_branch="$(git -C "$PROJECT_DIR" branch --show-current 2>/dev/null || true)"
    if [[ ! "$current_branch" =~ ^autoresearch/ ]]; then
        if [[ -z "$(git -C "$PROJECT_DIR" status --porcelain)" ]]; then
            stamp="$(date +%Y%m%d-%H%M%S)"
            slug="$(slugify "$goal")"
            slug="${slug:0:48}"
            branch="autoresearch/${slug:-session}-${stamp}"
            git -C "$PROJECT_DIR" switch -c "$branch" >/dev/null 2>&1 || true
        fi
    fi
fi

cat > "$STATE_FILE" <<EOF
---
active: true
iteration: 1
session_id: ${CLAUDE_CODE_SESSION_ID:-}
max_iterations: ${max_iterations}
started_at: "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
goal: "${goal}"
---
Continue the active autoresearch loop for this project.

Goal: ${goal}

Mandatory behavior:
- If \`autoresearch.md\` is missing or stale, update it before the next experiment.
- If \`autoresearch.sh\` is missing, create it. It must run fast and emit \`METRIC name=value\` lines.
- If \`autoresearch.jsonl\` has not been initialized for this target, run:
  \`$CLAUDE_PROJECT_DIR/.claude/scripts/init-experiment.sh --name "<name>" --metric-name "<metric>" --metric-unit "<unit>" --direction lower|higher\`
- Run experiments with:
  \`$CLAUDE_PROJECT_DIR/.claude/scripts/run-experiment.sh --command ./autoresearch.sh\`
- Log each experiment with:
  \`$CLAUDE_PROJECT_DIR/.claude/scripts/log-experiment.sh --status keep|discard|crash --description "<what changed>"\`
- Update \`autoresearch.md\` with wins, dead ends, and scope changes.
- Write deferred promising ideas to \`autoresearch.ideas.md\`.
- Stay local. Do not add hosted LLM or cloud API dependencies.
- Never ask whether to continue. Finish one experiment and move to the next.

Keep iterating until the loop is cancelled or the max iteration cap is reached.
EOF

cat <<EOF
autoresearch loop armed
goal: ${goal}
max_iterations: $(if [[ "$max_iterations" -gt 0 ]]; then printf '%s\n' "$max_iterations"; else printf 'unlimited\n'; fi)
state_file: ${STATE_FILE}
EOF
