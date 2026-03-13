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

cp "${ROOT_DIR}/.claude/commands/"*.md "${CLAUDE_HOME}/commands/"
cp "${ROOT_DIR}/.claude/scripts/"*.sh "${TARGET_ROOT}/scripts/"
cp "${ROOT_DIR}/.claude/hooks/"*.sh "${TARGET_ROOT}/hooks/"
chmod +x "${TARGET_ROOT}/scripts/"*.sh "${TARGET_ROOT}/hooks/"*.sh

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
