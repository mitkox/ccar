#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

export CLAUDE_PROJECT_DIR="$TMP_DIR"

mkdir -p "$TMP_DIR/.claude"
cp -R "$ROOT_DIR/.claude/scripts" "$TMP_DIR/.claude/"
cp -R "$ROOT_DIR/.claude/hooks" "$TMP_DIR/.claude/"

chmod +x "$TMP_DIR/.claude/scripts/"*.sh
chmod +x "$TMP_DIR/.claude/hooks/"*.sh

git -C "$TMP_DIR" init -q
git -C "$TMP_DIR" config user.email test@example.com
git -C "$TMP_DIR" config user.name "Smoke Test"

cat > "$TMP_DIR/source.txt" <<'EOF'
10
EOF

cat > "$TMP_DIR/autoresearch.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
value="$(cat source.txt)"
echo "METRIC runtime_ms=${value}"
EOF
chmod +x "$TMP_DIR/autoresearch.sh"

git -C "$TMP_DIR" add source.txt autoresearch.sh
git -C "$TMP_DIR" commit -qm "baseline"

"$TMP_DIR/.claude/scripts/init-experiment.sh" \
    --name "smoke" \
    --metric-name "runtime_ms" \
    --metric-unit "ms" \
    --direction lower

"$TMP_DIR/.claude/scripts/run-experiment.sh" --command ./autoresearch.sh >/dev/null
"$TMP_DIR/.claude/scripts/log-experiment.sh" --status keep --description "baseline run" >/dev/null

printf '5\n' > "$TMP_DIR/source.txt"
"$TMP_DIR/.claude/scripts/run-experiment.sh" --command ./autoresearch.sh >/dev/null
"$TMP_DIR/.claude/scripts/log-experiment.sh" --status keep --description "improve metric" >/dev/null

printf '20\n' > "$TMP_DIR/source.txt"
"$TMP_DIR/.claude/scripts/run-experiment.sh" --command ./autoresearch.sh >/dev/null
"$TMP_DIR/.claude/scripts/log-experiment.sh" --status discard --description "regression" >/dev/null

summary="$("$TMP_DIR/.claude/scripts/summarize-session.sh" --json)"
best_metric="$(printf '%s' "$summary" | jq -r '.bestMetric')"
kept="$(printf '%s' "$summary" | jq -r '.kept')"
discarded="$(printf '%s' "$summary" | jq -r '.discarded')"

if [[ "$best_metric" != "5" ]]; then
    echo "expected best metric 5, got $best_metric" >&2
    exit 1
fi

if [[ "$kept" != "2" ]]; then
    echo "expected 2 kept runs, got $kept" >&2
    exit 1
fi

if [[ "$discarded" != "1" ]]; then
    echo "expected 1 discarded run, got $discarded" >&2
    exit 1
fi

cat > "$TMP_DIR/.claude/autoresearch-loop.local.md" <<'EOF'
---
active: true
iteration: 1
session_id: smoke-session
max_iterations: 2
started_at: "2026-03-13T00:00:00Z"
goal: "smoke"
---
Continue the loop.
EOF

hook_output="$(
    printf '%s' '{"session_id":"smoke-session"}' \
        | "$TMP_DIR/.claude/hooks/stop-hook.sh"
)"

decision="$(printf '%s' "$hook_output" | jq -r '.decision')"
if [[ "$decision" != "block" ]]; then
    echo "expected stop hook to block, got $decision" >&2
    exit 1
fi

echo "smoke test passed"
