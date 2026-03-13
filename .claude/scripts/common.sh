#!/usr/bin/env bash

set -euo pipefail

project_dir() {
    if [[ -n "${CLAUDE_PROJECT_DIR:-}" ]]; then
        printf '%s\n' "$CLAUDE_PROJECT_DIR"
    else
        pwd
    fi
}

require_jq() {
    if ! command -v jq >/dev/null 2>&1; then
        echo "jq is required" >&2
        exit 1
    fi
}

slugify() {
    printf '%s' "$1" \
        | tr '[:upper:]' '[:lower:]' \
        | sed 's/[^a-z0-9]\+/-/g; s/^-//; s/-$//; s/--*/-/g'
}

loop_state_file() {
    printf '%s/.claude/autoresearch-loop.local.md\n' "$(project_dir)"
}

last_run_file() {
    printf '%s/.claude/autoresearch-last-run.json\n' "$(project_dir)"
}

jsonl_file() {
    printf '%s/autoresearch.jsonl\n' "$(project_dir)"
}

session_files() {
    cat <<'EOF'
autoresearch.md
autoresearch.sh
autoresearch.jsonl
autoresearch.ideas.md
.claude/autoresearch-loop.local.md
.claude/autoresearch-last-run.json
EOF
}

is_git_repo() {
    git -C "$(project_dir)" rev-parse --is-inside-work-tree >/dev/null 2>&1
}

current_commit_short() {
    if is_git_repo; then
        git -C "$(project_dir)" rev-parse --short=7 HEAD 2>/dev/null || printf 'nogit\n'
    else
        printf 'nogit\n'
    fi
}

restore_experiment_changes() {
    if ! is_git_repo; then
        return 0
    fi

    local project
    project="$(project_dir)"

    mapfile -t dirty < <(
        {
            git -C "$project" diff --name-only
            git -C "$project" diff --cached --name-only
        } | awk 'NF' | sort -u
    )

    if [[ "${#dirty[@]}" -eq 0 ]]; then
        return 0
    fi

    local keep_list
    keep_list="$(session_files)"
    local restore_paths=()
    local path
    for path in "${dirty[@]}"; do
        if printf '%s\n' "$keep_list" | grep -Fxq "$path"; then
            continue
        fi
        restore_paths+=("$path")
    done

    if [[ "${#restore_paths[@]}" -gt 0 ]]; then
        git -C "$project" restore --staged --worktree --source=HEAD -- "${restore_paths[@]}"
    fi
}
