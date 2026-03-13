#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLAUDE_HOME="${HOME}/.claude"
TARGET_ROOT="${CLAUDE_HOME}/autoresearch"
SETTINGS_PATH="${CLAUDE_HOME}/settings.json"
BACKUP_PATH="${CLAUDE_HOME}/settings.json.bak.$(date +%Y%m%d-%H%M%S)"

if ! command -v jq >/dev/null 2>&1; then
    echo "jq is required" >&2
    exit 1
fi

mkdir -p "${CLAUDE_HOME}/commands" "${TARGET_ROOT}/scripts" "${TARGET_ROOT}/hooks"

cp "${ROOT_DIR}/.claude/scripts/"*.sh "${TARGET_ROOT}/scripts/"
cp "${ROOT_DIR}/.claude/hooks/"*.sh "${TARGET_ROOT}/hooks/"
chmod +x "${TARGET_ROOT}/scripts/"*.sh "${TARGET_ROOT}/hooks/"*.sh

cat > "${CLAUDE_HOME}/commands/autoresearch.md" <<EOF
---
description: Start an autonomous autoresearch loop for any measurable optimization target
argument-hint: GOAL [--max-iterations N]
allowed-tools: ["Bash(${TARGET_ROOT}/scripts/setup-autoresearch.sh:*)"]
---

# Autoresearch

First, activate the global autoresearch loop state for the current project:

\`\`\`!
"${TARGET_ROOT}/scripts/setup-autoresearch.sh" \$ARGUMENTS
\`\`\`

Then execute the loop in this session.

User brief:

\$ARGUMENTS

## Workflow

1. If \`autoresearch.md\` and \`autoresearch.sh\` do not exist, gather or infer:
   - goal
   - benchmark command
   - primary metric name, unit, and direction
   - files in scope
   - constraints and off-limits areas
2. If this is a git repo and the worktree is clean, create an \`autoresearch/...\` branch unless already on one.
3. Write or refresh:
   - \`autoresearch.md\`
   - \`autoresearch.sh\`
   - \`autoresearch.ideas.md\` when needed
4. Initialize the session log with:
   - \`"${TARGET_ROOT}/scripts/init-experiment.sh" --name ... --metric-name ... --metric-unit ... --direction ...\`
5. Run the benchmark with:
   - \`"${TARGET_ROOT}/scripts/run-experiment.sh" --command ./autoresearch.sh\`
6. Log the result with:
   - \`"${TARGET_ROOT}/scripts/log-experiment.sh" --status keep|discard|crash --description "..."\`

## Rules

- \`autoresearch.sh\` must emit \`METRIC name=value\` lines.
- Use the configured primary metric to decide \`keep\` vs \`discard\`.
- \`keep\`: improvement on the primary metric, or same metric with meaningfully simpler code.
- \`discard\`: worse or equivalent result with no compensating simplification.
- \`crash\`: command failure, timeout, or invalid benchmark output.
- Never ask whether to continue. Finish the current experiment, log it, and move to the next one.
- Stay local. Do not add any cloud model or hosted API dependency.
- When blocked, update \`autoresearch.md\` and \`autoresearch.ideas.md\` before trying a structurally different idea.
EOF

cat > "${CLAUDE_HOME}/commands/cancel-autoresearch.md" <<EOF
---
description: Cancel the active autoresearch loop for the current project
allowed-tools: ["Bash(${TARGET_ROOT}/scripts/setup-autoresearch.sh:*)"]
---

# Cancel Autoresearch

\`\`\`!
"${TARGET_ROOT}/scripts/setup-autoresearch.sh" --cancel
\`\`\`

If an autoresearch session log exists, summarize the current best result and the latest dead ends for the user.
EOF

cat > "${CLAUDE_HOME}/commands/autoresearch-status.md" <<EOF
---
description: Summarize the current autoresearch session
allowed-tools: ["Bash(${TARGET_ROOT}/scripts/summarize-session.sh:*)"]
---

# Autoresearch Status

Run:

\`\`\`!
"${TARGET_ROOT}/scripts/summarize-session.sh"
\`\`\`

Then inspect the latest entries in \`autoresearch.jsonl\`, \`autoresearch.md\`, and \`autoresearch.ideas.md\` if they exist, and summarize:

- current objective
- baseline and best metric
- kept, discarded, crashed counts
- latest promising direction
- latest dead end
EOF

if [[ -f "${SETTINGS_PATH}" ]]; then
    cp "${SETTINGS_PATH}" "${BACKUP_PATH}"
else
    printf '{}\n' > "${SETTINGS_PATH}"
fi

tmp_settings="$(mktemp)"
jq '
  .hooks.SessionStart = [
    {
      "matcher": "startup|resume|clear|compact",
      "hooks": [
        {
          "type": "command",
          "command": "\"${HOME}/.claude/autoresearch/hooks/session-start.sh\"",
          "async": false
        }
      ]
    }
  ]
  | .hooks.Stop = [
    {
      "hooks": [
        {
          "type": "command",
          "command": "\"${HOME}/.claude/autoresearch/hooks/stop-hook.sh\""
        }
      ]
    }
  ]
  | .statusLine = {
      "type": "command",
      "command": "bash -lc '\''payload=$(cat); project_dir=$(printf \"%s\" \"$payload\" | jq -r \".workspace.project_dir // empty\"); if [ -n \"$project_dir\" ] && [ -x \"$HOME/.claude/autoresearch/scripts/statusline.sh\" ]; then printf \"%s\" \"$payload\" | \"$HOME/.claude/autoresearch/scripts/statusline.sh\"; fi'\''",
      "padding": 0
    }
' "${SETTINGS_PATH}" > "${tmp_settings}"
mv "${tmp_settings}" "${SETTINGS_PATH}"

cat <<EOF
Installed ccar globally into ${CLAUDE_HOME}

Commands:
- /autoresearch
- /autoresearch-status
- /cancel-autoresearch

Runtime:
- ${TARGET_ROOT}

Settings backup:
- ${BACKUP_PATH}
EOF
